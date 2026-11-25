import Foundation

private let isoFormatter = ISO8601DateFormatter()

/// Epoch milliseconds, the protocol's timestamp unit.
func nowMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}

/// [value] as something JSONSerialization accepts: dates as ISO-8601, data as
/// its size, errors as `{name, message}`, non-finite numbers as null,
/// Encodable values encoded, anything else as its description.
func jsonValue(_ value: Any?) -> Any {
    guard let value = unwrapped(value) else { return NSNull() }
    switch value {
    case is NSNull:
        return value
    case let text as String:
        return text
    case let number as NSNumber:
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue }
        if CFNumberIsFloatType(number), !number.doubleValue.isFinite { return NSNull() }
        return number
    case let date as Date:
        return isoFormatter.string(from: date)
    case let data as Data:
        return "<\(data.count) bytes>"
    case let url as URL:
        return url.absoluteString
    case let list as [Any]:
        return list.map(jsonValue)
    case let map as [AnyHashable: Any]:
        var object: [String: Any] = [:]
        for (key, item) in map { object["\(key.base)"] = jsonValue(item) }
        return object
    case let error as Error:
        return ["name": "\(type(of: error))", "message": error.localizedDescription]
    case let encodable as Encodable:
        if let data = try? encode(encodable),
           let object = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) {
            return object
        }
        return "\(value)"
    default:
        return "\(value)"
    }
}

private func encode<T: Encodable>(_ value: T) throws -> Data {
    try JSONEncoder().encode(value)
}

/// [value] without the optional layers `Any` can hide; nil when one is empty.
private func unwrapped(_ value: Any?) -> Any? {
    guard let value else { return nil }
    let mirror = Mirror(reflecting: value)
    guard mirror.displayStyle == .optional else { return value }
    guard let child = mirror.children.first else { return nil }
    return unwrapped(child.value)
}

/// [object] as JSON text, or nil when it can't be encoded.
func encodeJSON(_ object: Any) -> String? {
    guard JSONSerialization.isValidJSONObject(object),
          let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
    return String(data: data, encoding: .utf8)
}

/// A JSON object from the desktop, or nil when [text] isn't one.
func decodeJSON(_ text: String) -> [String: Any]? {
    guard let data = text.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

/// A protocol message: `{id, type, deviceId, timestamp, payload, correlationId?}`.
func envelope(
    type: String,
    deviceId: String,
    payload: [String: Any],
    correlationId: String? = nil
) -> String? {
    var message: [String: Any] = [
        "id": UUID().uuidString,
        "type": type,
        "deviceId": deviceId,
        "timestamp": nowMs(),
        "payload": jsonValue(payload),
    ]
    if let correlationId { message["correlationId"] = correlationId }
    return encodeJSON(message)
}
