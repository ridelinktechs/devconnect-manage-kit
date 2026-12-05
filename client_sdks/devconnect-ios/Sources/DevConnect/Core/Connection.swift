import Foundation

/// Keeps a socket to the desktop open: picks the host (explicit, last good or
/// discovered), connects, watches the heartbeat and reconnects with backoff.
/// Everything runs on [queue].
final class Connection: NSObject, URLSessionWebSocketDelegate {
    private let queue: DispatchQueue
    private let client: Client
    private let port: Int
    private let explicitHost: String?
    private let discovery = Discovery()

    /// The session came up on this host.
    var onEstablished: ((String) -> Void)?
    /// The socket went away (whatever state it reached).
    var onClosed: (() -> Void)?
    /// The app is in the background: no discovery scans then.
    var isBackground: () -> Bool = { false }

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var heartbeat: DispatchSourceTimer?
    private var retry: DispatchWorkItem?
    private var backoff = Backoff()
    private var lastGoodHost: String?
    private var lastDiscovery: Date?
    private var discovering = false
    private var stopped = false

    init(queue: DispatchQueue, client: Client, host: String?, port: Int) {
        self.queue = queue
        self.client = client
        self.port = port
        explicitHost = host
        super.init()
    }

    func start() {
        queue.async { self.connectNext() }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.retry?.cancel()
            if let task = self.task { self.closed(task) }
        }
    }

    private func connectNext() {
        guard !stopped, task == nil, !discovering else { return }
        if let host = explicitHost {
            open(host)
            return
        }
        let recent = lastDiscovery.map { Date().timeIntervalSince($0) < 60 } ?? false
        if recent || isBackground() {
            // Between discoveries (at most one a minute) the last good host is retried.
            if let host = lastGoodHost { open(host) } else { scheduleRetry() }
            return
        }
        discovering = true
        lastDiscovery = Date()
        discovery.find(port: port, rejected: client.rejected) { [weak self] host in
            guard let self else { return }
            self.queue.async {
                self.discovering = false
                guard !self.stopped else { return }
                if let host {
                    self.lastGoodHost = host
                    self.open(host)
                } else {
                    self.scheduleRetry()
                }
            }
        }
    }

    private func open(_ host: String) {
        let bracketed = host.contains(":") ? "[\(host)]" : host
        guard let url = URL(string: "ws://\(bracketed):\(port)") else { return }
        let operations = OperationQueue()
        operations.underlyingQueue = queue
        operations.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: NetworkCapture.internalConfiguration(), delegate: self, delegateQueue: operations)
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        self.session = session
        self.task = task
        client.attach(TaskSocket(task: task, connection: self), host: host)
        task.resume()
        receive(on: task)
        // Something that never says hello isn't the desktop.
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.task === task, self.client.phase != .established else { return }
            self.closed(task)
        }
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard self.task === task else { return }
                switch result {
                case .success(.string(let text)):
                    self.handle(text, on: task)
                case .success(.data(let data)):
                    self.handle(String(decoding: data, as: UTF8.self), on: task)
                case .success:
                    self.receive(on: task)
                case .failure:
                    self.closed(task)
                }
            }
        }
    }

    private func handle(_ text: String, on task: URLSessionWebSocketTask) {
        let wasEstablished = client.phase == .established
        client.receive(text)
        guard self.task === task else { return }
        if !wasEstablished, client.phase == .established { established(task) }
        receive(on: task)
    }

    private func established(_ task: URLSessionWebSocketTask) {
        backoff.reset()
        lastGoodHost = client.host
        if explicitHost == nil, let machineId = client.machineId {
            Discovery.saveCache(host: client.host, port: port, machineId: machineId)
        }
        if let ms = client.heartbeatMs {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .milliseconds(ms), repeating: .milliseconds(ms))
            timer.setEventHandler { [weak self] in
                guard let self, self.task === task, self.client.isSilent() else { return }
                self.closed(task)
            }
            timer.resume()
            heartbeat = timer
        }
        onEstablished?(client.host)
    }

    /// Tears [task] down (once) and plans the next attempt.
    fileprivate func closed(_ task: URLSessionWebSocketTask) {
        guard self.task === task else { return }
        self.task = nil
        task.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        session = nil
        heartbeat?.cancel()
        heartbeat = nil
        client.detach()
        onClosed?()
        scheduleRetry()
    }

    private func scheduleRetry() {
        guard !stopped else { return }
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.connectNext() }
        retry = work
        queue.asyncAfter(deadline: .now() + backoff.next(), execute: work)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        queue.async { self.closed(webSocketTask) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let socket = task as? URLSessionWebSocketTask else { return }
        queue.async { self.closed(socket) }
    }

    /// [Client]'s view of one task; closing goes through the connection.
    private final class TaskSocket: Socket {
        let task: URLSessionWebSocketTask
        weak var connection: Connection?

        init(task: URLSessionWebSocketTask, connection: Connection) {
            self.task = task
            self.connection = connection
        }

        func send(_ text: String) {
            task.send(.string(text)) { [weak self] error in
                guard error != nil, let self, let connection = self.connection else { return }
                connection.queue.async { connection.closed(self.task) }
            }
        }

        func close() {
            // Client calls this from the queue, mid-receive: finish after it returns.
            guard let connection else { return }
            connection.queue.async { connection.closed(self.task) }
        }
    }
}

/// Reconnect delays: 1 s, 2 s, 4 s … capped at 30 s, each ±20 %.
struct Backoff {
    private var attempt = 0

    mutating func next() -> TimeInterval {
        let base = min(30, pow(2, Double(attempt)))
        attempt = min(attempt + 1, 10)
        return base * Double.random(in: 0.8...1.2)
    }

    mutating func reset() {
        attempt = 0
    }
}
