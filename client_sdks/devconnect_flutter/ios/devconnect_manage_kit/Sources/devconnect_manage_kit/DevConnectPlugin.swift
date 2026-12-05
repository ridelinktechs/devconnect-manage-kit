import Flutter
import MetricKit
import UIKit

/// DevConnect's iOS side: the crash diagnostics MetricKit delivers for this
/// app (iOS 14+), passed on to Dart as they come. It subscribes only when
/// the Dart side asks, which only happens while DevConnect runs.
public class DevConnectPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var subscribed = false

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "devconnect_manage_kit", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(DevConnectPlugin(channel: channel), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "crashes" else {
      result(FlutterMethodNotImplemented)
      return
    }
    if #available(iOS 14.0, *), !subscribed {
      subscribed = true
      MXMetricManager.shared.add(self)
    }
    // MetricKit hands its reports over on its own schedule (as "crash").
    result([])
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    if #available(iOS 14.0, *), subscribed {
      MXMetricManager.shared.remove(self)
    }
  }
}

@available(iOS 14.0, *)
extension DevConnectPlugin: MXMetricManagerSubscriber {
  public func didReceive(_ payloads: [MXDiagnosticPayload]) {
    let crashes = payloads.flatMap { payload in
      (payload.crashDiagnostics ?? []).map { DevConnectPlugin.crash($0, at: payload.timeStampEnd) }
    }
    guard !crashes.isEmpty else { return }
    DispatchQueue.main.async {
      for crash in crashes {
        self.channel.invokeMethod("crash", arguments: crash)
      }
    }
  }

  /// A crash diagnostic as a client:crash payload.
  static func crash(_ diagnostic: MXCrashDiagnostic, at time: Date) -> [String: Any] {
    var metadata: [String: Any] = [
      "timestamp": Int(time.timeIntervalSince1970 * 1000),
      "appVersion": diagnostic.applicationVersion,
      "osVersion": diagnostic.metaData.osVersion,
    ]
    if let signal = diagnostic.signal { metadata["signal"] = signal }
    if let type = diagnostic.exceptionType { metadata["exceptionType"] = type }
    if let code = diagnostic.exceptionCode { metadata["exceptionCode"] = code }
    if let reason = diagnostic.terminationReason { metadata["terminationReason"] = reason }
    let why = diagnostic.terminationReason
      ?? diagnostic.signal.map { "signal \($0)" }
      ?? diagnostic.exceptionType.map { "exception type \($0)" }
    return [
      "platform": "ios",
      "source": "ios.metrickit",
      "message": "App crashed" + (why.map { ": \($0)" } ?? ""),
      "stackTrace": String(data: diagnostic.callStackTree.jsonRepresentation(), encoding: .utf8)
        ?? "",
      "metadata": metadata,
    ]
  }
}
