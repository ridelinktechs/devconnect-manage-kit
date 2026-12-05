import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// The desktop's `server:*` commands for a trusted session (§7). Results echo
/// the command's correlationId; commands with no result of their own answer
/// `client:command_ack`, or `client:command_rejected` with a reason.
extension Core {
    func handle(_ type: String, _ payload: [String: Any], _ correlationId: String?) {
        func ack() { send("client:command_ack", ["command": type], correlationId: correlationId) }
        func reject(_ reason: String) {
            send("client:command_rejected", ["command": type, "reason": reason], correlationId: correlationId)
        }
        func reply(_ replyType: String, _ body: [String: Any]) { send(replyType, body, correlationId: correlationId) }

        switch type {
        case "server:mock_rules_update":
            MockRules.shared.update(payload)
            ack()
        case "server:breakpoints:update":
            Breakpoints.shared.update(payload)
            ack()
        case "server:breakpoint:resume":
            if Breakpoints.shared.resume(payload["hitId"] as? String ?? "", with: payload) { ack() } else { reject("error: no such hit") }
        case "server:network:throttle":
            NetworkCapture.conditions = ((payload["latencyMs"] as? NSNumber)?.intValue ?? 0, payload["offline"] as? Bool ?? false)
            ack()
        case "server:network:replay":
            switch Replay.plan(payload) {
            case .send(let request):
                Replay.send(request, replayOf: payload["requestId"] as? String ?? "")
                ack()
            case .bodyUnavailable:
                reject("body_unavailable")
            case .invalid:
                reject("error: invalid request")
            }
        case "server:state:restore":
            runAppHandler(DevConnect.onStateRestore, payload["state"], ack: ack, reject: reject)
        case "server:redux:dispatch":
            runAppHandler(DevConnect.onDispatch, payload["action"], ack: ack, reject: reject)
        case "server:custom:command":
            let name = payload["command"] as? String ?? ""
            guard let command = Registry.command(name) else {
                reject("no_handler")
                return
            }
            DispatchQueue.main.async {
                do {
                    let result = try command(payload["args"] as? [String: Any])
                    reply("client:custom:command_result", ["command": name, "status": "ok", "result": jsonValue(result)])
                } catch {
                    reply("client:custom:command_result", ["command": name, "status": "error", "error": "\(error)"])
                }
            }
        case "server:storage:request_all", "server:storage:write", "server:storage:delete", "server:storage:clear":
            DispatchQueue.global(qos: .userInitiated).async {
                self.storageCommand(type, payload, reply: reply, ack: ack, reject: reject)
            }
        case "server:database:request_schema":
            DispatchQueue.global(qos: .userInitiated).async {
                reply("client:database:schema", ["databases": Registry.databaseList().map(SQLiteDatabase.schema)])
            }
        case "server:database:query":
            DispatchQueue.global(qos: .userInitiated).async {
                reply("client:database:query_result", SQLiteDatabase.query(
                    database: payload["database"] as? String ?? "", sql: payload["sql"] as? String ?? ""
                ))
            }
        case "server:layout:capture":
            DispatchQueue.main.async { reply("client:layout:snapshot", LayoutInspector.capture()) }
        case "server:open_url":
            openURL(payload["url"] as? String ?? "", ack: ack, reject: reject)
        default:
            // server:reload, server:hot_restart and server:dev_menu have no iOS
            // equivalent; neither do commands this SDK doesn't know.
            reject("unsupported")
        }
    }

    /// Runs the app's handler on the main thread with [value] (a JSON object).
    private func runAppHandler(_ handler: (([String: Any]) -> Void)?, _ value: Any?,
                               ack: @escaping () -> Void, reject: @escaping (String) -> Void) {
        guard let handler else {
            reject("no_handler")
            return
        }
        guard let object = value as? [String: Any] else {
            reject("error: missing payload")
            return
        }
        DispatchQueue.main.async {
            handler(object)
            ack()
        }
    }

    private func storageCommand(_ type: String, _ payload: [String: Any], reply: (String, [String: Any]) -> Void,
                                ack: () -> Void, reject: (String) -> Void) {
        let only = payload["storageType"] as? String
        let targets = Registry.storageList().filter { only == nil || only == "" || $0.0 == only }
        guard !targets.isEmpty else {
            reject("no_handler")
            return
        }
        var failure: String?
        for (name, adapter) in targets {
            var result: [String: Any] = ["storageType": name]
            do {
                let key = payload["key"] as? String ?? ""
                switch type {
                case "server:storage:write": try adapter.set(key, value: payload["value"])
                case "server:storage:delete": try adapter.remove(key)
                case "server:storage:clear": try adapter.clear()
                default: break
                }
                let entries = try adapter.all()
                result["entries"] = DevConnect.isSecureStorage(name) ? entries.mapValues { _ in "***" } : jsonValue(entries)
            } catch {
                failure = "\(error)"
                result["entries"] = [String: Any]()
                result["error"] = "\(error)"
            }
            reply("client:storage:all_data", result)
        }
        guard type != "server:storage:request_all" else { return }
        if let failure { reject("error: \(failure)") } else { ack() }
    }

    /// Opens [text] as a tap on one of the app's own links would: a URL scheme
    /// the app declares, or an http(s) universal link (never Safari).
    private func openURL(_ text: String, ack: @escaping () -> Void, reject: @escaping (String) -> Void) {
        #if canImport(UIKit) && !os(watchOS)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else {
            reject("error: invalid URL")
            return
        }
        let declared = (Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? [])
            .flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            .map { $0.lowercased() }
        let web = scheme == "http" || scheme == "https"
        guard web || declared.contains(scheme) else {
            reject("unsupported")
            return
        }
        DispatchQueue.main.async {
            UIApplication.shared.open(url, options: web ? [.universalLinksOnly: true] : [:]) { opened in
                if opened { ack() } else { reject("error: no app handles \(text)") }
            }
        }
        #else
        reject("unsupported")
        #endif
    }
}
