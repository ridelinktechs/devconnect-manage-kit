import Foundation

/// Installs [CaptureProtocol] and holds what the desktop set for the app's
/// traffic (throttling); also owns the sessions captured requests really go out on.
enum NetworkCapture {
    /// Every capture callback runs here, one at a time.
    static let queue = DispatchQueue(label: "com.devconnect.network")

    private static let lock = NSLock()
    private static var _latencyMs = 0
    private static var _offline = false
    private static var installed = false
    /// The forwarder of each capture class [install] made, by class.
    private static var forwarders: [ObjectIdentifier: Forwarder] = [:]

    /// `server:network:throttle`: added latency and a simulated offline state.
    static var conditions: (latencyMs: Int, offline: Bool) {
        get { lock.lock(); defer { lock.unlock() }; return (_latencyMs, _offline) }
        set { lock.lock(); _latencyMs = max(0, newValue.latencyMs); _offline = newValue.offline; lock.unlock() }
    }

    /// Captures `URLSession.shared` and every session created afterwards from
    /// `URLSessionConfiguration.default` or `.ephemeral`. Idempotent.
    static func enable() {
        lock.lock()
        defer { lock.unlock() }
        guard !installed else { return }
        installed = true
        URLProtocol.registerClass(CaptureProtocol.self)
        swizzle(#selector(getter: URLSessionConfiguration.default), with: #selector(URLSessionConfiguration.dc_default))
        swizzle(#selector(getter: URLSessionConfiguration.ephemeral), with: #selector(URLSessionConfiguration.dc_ephemeral))
    }

    /// Puts a [CaptureProtocol] subclass of [configuration]'s own first in it,
    /// once: the class takes its requests to a forwarder made from [configuration].
    static func install(in configuration: URLSessionConfiguration) {
        lock.lock()
        defer { lock.unlock() }
        let classes = configuration.protocolClasses ?? []
        let own: AnyClass? = classes.first { forwarders[ObjectIdentifier($0)]?.configuration === configuration }
        configuration.protocolClasses = [own ?? captureClass(for: configuration)] + classes.filter { !($0 is CaptureProtocol.Type) }
    }

    /// A configuration DevConnect's own traffic uses: never captured.
    static func internalConfiguration() -> URLSessionConfiguration {
        lock.lock()
        let swapped = installed
        lock.unlock()
        let configuration = swapped ? URLSessionConfiguration.dc_ephemeral() : URLSessionConfiguration.ephemeral
        configuration.protocolClasses = configuration.protocolClasses?.filter { !($0 is CaptureProtocol.Type) }
        return configuration
    }

    /// Where [owner]'s request goes out: the forwarder of the configuration its
    /// class was made for, else (caught through `registerClass`) one like
    /// `URLSession.shared`. `object_getClass`: optimized builds fold `type(of:)`.
    static func forwarder(for owner: CaptureProtocol) -> Forwarder {
        lock.lock()
        let forwarder = object_getClass(owner).flatMap { forwarders[ObjectIdentifier($0)] }
        lock.unlock()
        return forwarder ?? shared
    }

    private static let shared = Forwarder(URLSession.shared.configuration)

    /// A new [CaptureProtocol] subclass whose requests go out like [configuration]'s; call holding [lock].
    private static func captureClass(for configuration: URLSessionConfiguration) -> AnyClass {
        guard let capture = objc_allocateClassPair(CaptureProtocol.self, "DevConnectCapture\(forwarders.count + 1)", 0) else {
            return CaptureProtocol.self
        }
        objc_registerClassPair(capture)
        forwarders[ObjectIdentifier(capture)] = Forwarder(configuration)
        return capture
    }

    private static func swizzle(_ original: Selector, with replacement: Selector) {
        let type: AnyClass = URLSessionConfiguration.self
        guard let a = class_getClassMethod(type, original), let b = class_getClassMethod(type, replacement) else { return }
        method_exchangeImplementations(a, b)
    }

    /// Where the requests one configuration's capture class took really go out.
    final class Forwarder: NSObject, URLSessionDataDelegate {
        let configuration: URLSessionConfiguration
        private var exchanges: [Int: CaptureProtocol] = [:]

        /// Sends like a session made from [configuration]: its cookie storage, cache,
        /// credentials and settings, with connections of its own. Copied at the first
        /// request, so what the app set after `install` counts, without capture and
        /// without the extra headers the captured request already carries.
        init(_ configuration: URLSessionConfiguration) {
            self.configuration = configuration
        }

        private lazy var session: URLSession = {
            let configuration = self.configuration.copy() as! URLSessionConfiguration
            configuration.protocolClasses = configuration.protocolClasses?.filter { !($0 is CaptureProtocol.Type) }
            configuration.httpAdditionalHeaders = nil
            let operations = OperationQueue()
            operations.underlyingQueue = NetworkCapture.queue
            operations.maxConcurrentOperationCount = 1
            return URLSession(configuration: configuration, delegate: self, delegateQueue: operations)
        }()

        /// Starts [request] for [owner]; call on [NetworkCapture.queue].
        func start(_ request: URLRequest, for owner: CaptureProtocol) -> URLSessionDataTask {
            let task = session.dataTask(with: request)
            exchanges[task.taskIdentifier] = owner
            task.resume()
            return task
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            exchanges[dataTask.taskIdentifier]?.received(response)
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            exchanges[dataTask.taskIdentifier]?.received(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            // The app's own task follows the redirect, through capture again.
            exchanges.removeValue(forKey: task.taskIdentifier)?.redirected(to: request, by: response)
            completionHandler(nil)
            task.cancel()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard let owner = exchanges[task.taskIdentifier] else { return completionHandler(.performDefaultHandling, nil) }
            owner.challenged(challenge, completionHandler)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            exchanges.removeValue(forKey: task.taskIdentifier)?.completed(error)
        }
    }
}

extension URLSessionConfiguration {
    // After the swap these names run the original getters.
    @objc class func dc_default() -> URLSessionConfiguration {
        let configuration = dc_default()
        NetworkCapture.install(in: configuration)
        return configuration
    }

    @objc class func dc_ephemeral() -> URLSessionConfiguration {
        let configuration = dc_ephemeral()
        NetworkCapture.install(in: configuration)
        return configuration
    }
}
