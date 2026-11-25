import Foundation

/// Installs [CaptureProtocol] and holds what the desktop set for the app's
/// traffic (throttling); also owns the session captured requests really go out on.
enum NetworkCapture {
    /// Every capture callback runs here, one at a time.
    static let queue = DispatchQueue(label: "com.devconnect.network")

    private static let lock = NSLock()
    private static var _latencyMs = 0
    private static var _offline = false
    private static var installed = false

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

    /// Puts [CaptureProtocol] first in [configuration], once.
    static func install(in configuration: URLSessionConfiguration) {
        let others = (configuration.protocolClasses ?? []).filter { $0 != CaptureProtocol.self }
        configuration.protocolClasses = [CaptureProtocol.self] + others
    }

    /// A configuration DevConnect's own traffic uses: never captured.
    static func internalConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = configuration.protocolClasses?.filter { $0 != CaptureProtocol.self }
        return configuration
    }

    private static func swizzle(_ original: Selector, with replacement: Selector) {
        let type: AnyClass = URLSessionConfiguration.self
        guard let a = class_getClassMethod(type, original), let b = class_getClassMethod(type, replacement) else { return }
        method_exchangeImplementations(a, b)
    }

    /// Where captured requests really go out (without [CaptureProtocol]).
    static let forwarder = Forwarder()

    final class Forwarder: NSObject, URLSessionDataDelegate {
        private var exchanges: [Int: CaptureProtocol] = [:]

        private(set) lazy var session: URLSession = {
            let configuration = URLSessionConfiguration.default
            configuration.protocolClasses = configuration.protocolClasses?.filter { $0 != CaptureProtocol.self }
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
