import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// `client:layout:snapshot`: the key window as a PNG at one pixel per point
/// and its view tree, frames in window points. Secure text entry never leaves
/// the device: its text (and its subviews') reads `••••` and its area is
/// painted over in the picture.
enum LayoutInspector {
    static let maxNodes = 3000
    static let maskedText = "••••"

    /// Call on the main thread.
    static func capture() -> [String: Any] {
        #if canImport(UIKit) && !os(watchOS)
        guard let window = keyWindow() else { return failure("No key window to capture") }
        return snapshot(of: window)
        #else
        return failure("Layout inspection needs UIKit")
        #endif
    }

    private static func failure(_ error: String) -> [String: Any] {
        ["width": 0, "height": 0, "screenshot": NSNull(), "root": NSNull(), "error": error]
    }

    #if canImport(UIKit) && !os(watchOS)
    static func snapshot(of window: UIWindow) -> [String: Any] {
        var count = 0
        var truncated = false
        var secureFrames: [CGRect] = []

        func node(_ view: UIView, insideSecure: Bool) -> [String: Any]? {
            if view.isHidden { return nil }
            guard count < maxNodes else {
                truncated = true
                return nil
            }
            count += 1
            let secure = insideSecure || isSecure(view)
            let frame = view.convert(view.bounds, to: window)
            if secure, !insideSecure { secureFrames.append(frame) }
            return [
                "id": "\(Unmanaged.passUnretained(view).toOpaque())",
                "name": String(describing: type(of: view)),
                "x": Double(frame.minX),
                "y": Double(frame.minY),
                "w": Double(frame.width),
                "h": Double(frame.height),
                "props": props(of: view, secure: secure),
                "children": view.subviews.compactMap { node($0, insideSecure: secure) },
            ]
        }

        let root = node(window, insideSecure: false)
        var snapshot: [String: Any] = [
            "width": Double(window.bounds.width),
            "height": Double(window.bounds.height),
            "screenshot": screenshot(of: window, covering: secureFrames) ?? NSNull(),
            "root": root ?? NSNull(),
        ]
        if truncated { snapshot["truncated"] = true }
        return snapshot
    }

    private static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    private static func isSecure(_ view: UIView) -> Bool {
        (view as? UITextField)?.isSecureTextEntry == true || (view as? UITextView)?.isSecureTextEntry == true
    }

    private static func props(of view: UIView, secure: Bool) -> [String: Any] {
        var props: [String: Any] = [:]
        if let id = view.accessibilityIdentifier, !id.isEmpty { props["accessibilityIdentifier"] = id }
        if let label = view.accessibilityLabel, !label.isEmpty {
            props["accessibilityLabel"] = secure ? maskedText : String(label.prefix(200))
        }
        if let text = text(of: view), !text.isEmpty { props["text"] = secure ? maskedText : String(text.prefix(200)) }
        if view.alpha < 1 { props["alpha"] = Double(view.alpha) }
        if let control = view as? UIControl, !control.isEnabled { props["enabled"] = false }
        return props
    }

    private static func text(of view: UIView) -> String? {
        switch view {
        case let label as UILabel: return label.text
        case let button as UIButton: return button.currentTitle
        case let field as UITextField: return field.text
        case let textView as UITextView: return textView.text
        default: return nil
        }
    }

    /// The window drawn at one pixel per point, secure fields painted over, as base64 PNG.
    private static func screenshot(of window: UIWindow, covering secureFrames: [CGRect]) -> String? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            UIColor.darkGray.setFill()
            secureFrames.forEach(context.fill)
        }
        return image.pngData()?.base64EncodedString()
    }
    #endif
}
