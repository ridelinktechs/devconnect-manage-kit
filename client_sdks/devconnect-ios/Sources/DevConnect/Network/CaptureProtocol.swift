import Foundation

/// Captures URLSession traffic: reports each request (§6), answers it from a
/// mock rule, applies the desktop's throttling and breakpoints (§9), and
/// forwards the rest through [NetworkCapture.forwarder(for:)]. Upload tasks are
/// left alone (their body isn't in the request a protocol sees). [NetworkCapture]
/// subclasses it at runtime, one class per configuration it installs into.
final class CaptureProtocol: URLProtocol {
    static let handledKey = "com.devconnect.handled"
    static let replayOfKey = "com.devconnect.replayOf"
    static let abortMessage = "Aborted by DevConnect breakpoint"

    override class func canInit(with request: URLRequest) -> Bool {
        guard Core.shared != nil, let scheme = request.url?.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        return property(forKey: handledKey, in: request) == nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard !(task is URLSessionUploadTask), let request = task.currentRequest else { return false }
        return canInit(with: request)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    // Client thread only.
    private var clientThread: Thread?
    private var runLoopModes: [String] = []
    private var clientStopped = false

    // NetworkCapture.queue only.
    private var core: Core?
    private var outgoing = URLRequest(url: URL(fileURLWithPath: "/"))
    private var requestId = ""
    private var replayOf: String?
    private var startTime: Int64 = 0
    private var requestBody = CapturedBody(nil, contentType: nil, maxTextBytes: 0)
    private var forwardTask: URLSessionDataTask?
    private var response: URLResponse?
    private var body = Data()
    private var bodyBytes = 0
    private var holdResponse = false
    private var stopped = false
    private var reported = false

    private var method: String { outgoing.httpMethod ?? "GET" }
    private var url: String { outgoing.url?.absoluteString ?? "" }
    private var maxTextBytes: Int { core?.options.maxBodyBytes ?? 256 * 1024 }

    override func startLoading() {
        clientThread = Thread.current
        let current = RunLoop.current.currentMode?.rawValue
        runLoopModes = [RunLoop.Mode.default.rawValue] + (current.map { $0 == RunLoop.Mode.default.rawValue ? [] : [$0] } ?? [])
        let data = request.httpBody ?? Self.readAll(request.httpBodyStream)
        NetworkCapture.queue.async { self.begin(body: data) }
    }

    override func stopLoading() {
        clientStopped = true
        NetworkCapture.queue.async {
            self.stopped = true
            // A forwarded load reports its cancellation when the task ends.
            if let task = self.forwardTask {
                task.cancel()
            } else {
                self.reportComplete(self.response, error: URLError(.cancelled))
            }
        }
    }

    private func begin(body data: Data?) {
        core = Core.shared
        guard let copy = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return }
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: copy)
        copy.httpBody = data
        outgoing = copy as URLRequest
        requestId = UUID().uuidString
        replayOf = URLProtocol.property(forKey: Self.replayOfKey, in: request) as? String
        startTime = nowMs()
        capture(requestBody: data)
        report("client:network:request_start", [:])
        let conditions = NetworkCapture.conditions
        if conditions.offline {
            fail(URLError(.notConnectedToInternet))
            return
        }
        NetworkCapture.queue.asyncAfter(deadline: .now() + .milliseconds(conditions.latencyMs)) { self.route() }
    }

    private func capture(requestBody data: Data?) {
        requestBody = CapturedBody(data, contentType: outgoing.value(forHTTPHeaderField: "Content-Type"), maxTextBytes: maxTextBytes)
        if let target = outgoing.url {
            let raw = RawRequest(method: method, url: target, headers: outgoing.allHTTPHeaderFields ?? [:], body: data)
            RequestCache.shared.store(requestId, raw, replayable: requestBody.replayable)
        }
    }

    private func route() {
        guard !stopped else { return }
        let headers = outgoing.allHTTPHeaderFields ?? [:]
        if let rule = MockRules.shared.match(method: method, url: url, headers: headers, deviceIds: core?.deviceIds ?? []) {
            NetworkCapture.queue.asyncAfter(deadline: .now() + .milliseconds(rule.delayMs)) { self.answer(with: rule) }
        } else if let core, core.sessionTrusted, let rule = Breakpoints.shared.rule(method: method, url: url, stage: .request) {
            pause(core, rule, stage: .request, response: nil) { resume in
                if let edits = resume?["request"] as? [String: Any] { self.applyRequestEdits(edits) }
                self.forward()
            }
        } else {
            forward()
        }
    }

    private func forward() {
        guard !stopped else { return }
        holdResponse = core?.sessionTrusted == true && Breakpoints.shared.rule(method: method, url: url, stage: .response) != nil
        forwardTask = NetworkCapture.forwarder(for: self).start(outgoing, for: self)
    }

    private func answer(with rule: MockRule) {
        guard !stopped, let target = outgoing.url else { return }
        var headers = rule.responseHeaders
        if !headers.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
            headers["Content-Type"] = "application/json"
        }
        guard let mocked = HTTPURLResponse(url: target, statusCode: rule.status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        core?.send("client:mocked_request", [
            "ruleId": rule.id, "url": url, "method": method, "status": rule.status, "requestId": requestId,
        ])
        deliver(mocked, Data(rule.body.utf8))
    }

    // MARK: Forwarder callbacks (NetworkCapture.queue)

    func received(_ response: URLResponse) {
        self.response = response
        guard !holdResponse else { return }
        toClient { $0.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
    }

    func received(_ data: Data) {
        bodyBytes += data.count
        if holdResponse {
            body.append(data)
            return
        }
        let room = CapturedBody.keepBytes(maxTextBytes: maxTextBytes) - body.count
        if room > 0 { body.append(data.prefix(room)) }
        toClient { $0.urlProtocol(self, didLoad: data) }
    }

    func redirected(to request: URLRequest, by redirect: HTTPURLResponse) {
        reportComplete(redirect, error: nil)
        guard let next = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return }
        URLProtocol.removeProperty(forKey: Self.handledKey, in: next)
        toClient {
            // The app's task follows the redirect itself; this load ends here.
            $0.urlProtocol(self, wasRedirectedTo: next as URLRequest, redirectResponse: redirect)
            $0.urlProtocol(self, didFailWithError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
        }
    }

    /// The app's session answers (pinning, client certificates, credentials), as if it made the request.
    func challenged(_ challenge: URLAuthenticationChallenge,
                    _ completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let forwarded = URLAuthenticationChallenge(authenticationChallenge: challenge, sender: ChallengeSender(completion))
        toClient { $0.urlProtocol(self, didReceive: forwarded) }
    }

    func completed(_ error: Error?) {
        if let error {
            fail(error)
            return
        }
        guard holdResponse, let http = response as? HTTPURLResponse else {
            reportComplete(response, error: nil)
            toClient { $0.urlProtocolDidFinishLoading(self) }
            return
        }
        guard let core, core.sessionTrusted,
              let rule = Breakpoints.shared.rule(method: method, url: url, stage: .response) else {
            deliver(http, body)
            return
        }
        pause(core, rule, stage: .response, response: http) { resume in
            guard let edits = resume?["response"] as? [String: Any] else {
                self.deliver(http, self.body)
                return
            }
            self.deliverEdited(http, edits)
        }
    }

    // MARK: Breakpoints

    /// Sends the hit and waits for the desktop: abort fails the request, a
    /// timeout or a lost session goes on unmodified, else [proceed] gets the resume.
    private func pause(_ core: Core, _ rule: Breakpoints.Rule, stage: Breakpoints.Stage, response: HTTPURLResponse?,
                       proceed: @escaping ([String: Any]?) -> Void) {
        let hitId = UUID().uuidString
        var hit: [String: Any] = [
            "hitId": hitId, "ruleId": rule.id, "stage": stage.rawValue, "requestId": requestId,
            "request": [
                "method": method, "url": url, "headers": outgoing.allHTTPHeaderFields ?? [:],
                "body": requestBody.value ?? NSNull(),
            ] as [String: Any],
        ]
        if let response {
            let captured = CapturedBody(body, contentType: response.value(forHTTPHeaderField: "Content-Type"), maxTextBytes: maxTextBytes)
            hit["response"] = ["status": response.statusCode, "headers": Self.headers(of: response), "body": captured.value ?? NSNull()] as [String: Any]
        }
        core.send("client:breakpoint:hit", hit)
        Breakpoints.shared.hold(hitId, timeoutMs: core.options.breakpointTimeoutMs, onTimeout: {
            core.send("client:breakpoint:timeout", ["hitId": hitId])
        }) { resume in
            NetworkCapture.queue.async {
                guard !self.stopped else { return }
                if resume?["action"] as? String == "abort" {
                    self.fail(NSError(domain: "DevConnect", code: 1, userInfo: [NSLocalizedDescriptionKey: Self.abortMessage]))
                } else {
                    proceed(resume)
                }
            }
        }
    }

    private func applyRequestEdits(_ edits: [String: Any]) {
        if let method = edits["method"] as? String, !method.isEmpty { outgoing.httpMethod = method.uppercased() }
        if let text = edits["url"] as? String, let target = URL(string: text), target.scheme != nil { outgoing.url = target }
        if let headers = edits["headers"] as? [String: Any] { outgoing.allHTTPHeaderFields = headers.mapValues { "\($0)" } }
        // A cut or placeholder body can't be edited: the original bytes go.
        if requestBody.replayable, let text = edits["body"] as? String { outgoing.httpBody = Data(text.utf8) }
        capture(requestBody: outgoing.httpBody)
    }

    private func deliverEdited(_ original: HTTPURLResponse, _ edits: [String: Any]) {
        let status = (edits["status"] as? NSNumber)?.intValue ?? original.statusCode
        let headers = (edits["headers"] as? [String: Any])?.mapValues { "\($0)" } ?? Self.headers(of: original)
        let captured = CapturedBody(body, contentType: original.value(forHTTPHeaderField: "Content-Type"), maxTextBytes: maxTextBytes)
        var data = body
        if captured.replayable, let text = edits["body"] as? String { data = Data(text.utf8) }
        guard let target = original.url,
              let edited = HTTPURLResponse(url: target, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            deliver(original, body)
            return
        }
        deliver(edited, data)
    }

    // MARK: Endings

    private func deliver(_ response: HTTPURLResponse, _ data: Data) {
        body = data
        bodyBytes = data.count
        reportComplete(response, error: nil)
        toClient {
            $0.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !data.isEmpty { $0.urlProtocol(self, didLoad: data) }
            $0.urlProtocolDidFinishLoading(self)
        }
    }

    private func fail(_ error: Error) {
        reportComplete(response, error: error)
        toClient { $0.urlProtocol(self, didFailWithError: error) }
    }

    private func report(_ type: String, _ extra: [String: Any]) {
        var payload: [String: Any] = [
            "requestId": requestId,
            "method": method,
            "url": url,
            "startTime": startTime,
            "requestHeaders": outgoing.allHTTPHeaderFields ?? [:],
            "bodyReplayable": requestBody.replayable,
        ]
        if let value = requestBody.value { payload["requestBody"] = value }
        if requestBody.truncated { payload["bodyTruncated"] = true }
        if let replayOf { payload["replayOf"] = replayOf }
        payload.merge(extra) { $1 }
        core?.send(type, payload)
    }

    private func reportComplete(_ response: URLResponse?, error: Error?) {
        guard !reported else { return }
        reported = true
        let http = response as? HTTPURLResponse
        let end = nowMs()
        var extra: [String: Any] = ["statusCode": http?.statusCode ?? 0, "endTime": end, "duration": end - startTime]
        if let http {
            extra["responseHeaders"] = Self.headers(of: http)
            let captured = CapturedBody(prefix: body, totalBytes: bodyBytes,
                                        contentType: http.value(forHTTPHeaderField: "Content-Type"), maxTextBytes: maxTextBytes)
            if let value = captured.value { extra["responseBody"] = value }
            if captured.truncated { extra["bodyTruncated"] = true }
        }
        if let error { extra["error"] = error.localizedDescription }
        report("client:network:request_complete", extra)
    }

    // MARK: Helpers

    private static func headers(of response: HTTPURLResponse) -> [String: String] {
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields { headers["\(name)"] = "\(value)" }
        return headers
    }

    private static func readAll(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    /// Runs [call] on the thread that started this load, as URLProtocol expects.
    private func toClient(_ call: @escaping (URLProtocolClient) -> Void) {
        guard !stopped, let thread = clientThread else { return }
        let box = ClientCall { [weak self] in
            guard let self, !self.clientStopped, let client = self.client else { return }
            call(client)
        }
        perform(#selector(runClientCall(_:)), on: thread, with: box, waitUntilDone: false, modes: runLoopModes)
    }

    @objc private func runClientCall(_ box: ClientCall) {
        box.run()
    }

    private final class ClientCall: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    /// Hands the app session's answer to a challenge back to the forwarding session.
    private final class ChallengeSender: NSObject, URLAuthenticationChallengeSender {
        private let completion: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void

        init(_ completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            self.completion = completion
        }

        func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {
            completion(.useCredential, credential)
        }

        func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {
            completion(.useCredential, nil)
        }

        func cancel(_ challenge: URLAuthenticationChallenge) {
            completion(.cancelAuthenticationChallenge, nil)
        }

        func performDefaultHandling(for challenge: URLAuthenticationChallenge) {
            completion(.performDefaultHandling, nil)
        }

        func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) {
            completion(.rejectProtectionSpace, nil)
        }
    }
}
