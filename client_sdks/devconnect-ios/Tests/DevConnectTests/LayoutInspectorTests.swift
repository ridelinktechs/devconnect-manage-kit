#if canImport(UIKit)
@testable import DevConnect
import UIKit
import XCTest

/// UIKit only: run on a simulator (`xcodebuild test`).
final class LayoutInspectorTests: XCTestCase {
    func testTreeFramesTextAndSecureFields() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 300))
        window.isHidden = false
        let container = UIView(frame: CGRect(x: 10, y: 20, width: 150, height: 100))
        let label = UILabel(frame: CGRect(x: 5, y: 5, width: 50, height: 20))
        label.text = "Hello"
        label.accessibilityIdentifier = "greeting"
        let password = UITextField(frame: CGRect(x: 5, y: 40, width: 120, height: 30))
        password.isSecureTextEntry = true
        password.text = "hunter2"
        password.accessibilityLabel = "hunter2"
        let hidden = UILabel()
        hidden.text = "gone"
        hidden.isHidden = true
        container.addSubview(label)
        container.addSubview(password)
        window.addSubview(container)
        window.addSubview(hidden)
        window.layoutIfNeeded()

        let snapshot = LayoutInspector.snapshot(of: window)
        let json = try XCTUnwrap(encodeJSON(jsonValue(snapshot)))
        XCTAssertFalse(json.contains("hunter2"), "secure text never leaves the device")
        XCTAssertFalse(json.contains("gone"), "hidden views are left out")
        XCTAssertEqual(snapshot["width"] as? Double, 200)

        let screenshot = try XCTUnwrap(Data(base64Encoded: snapshot["screenshot"] as? String ?? ""))
        XCTAssertEqual(Array(screenshot.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "a PNG")

        let root = try XCTUnwrap(snapshot["root"] as? [String: Any])
        let children = try XCTUnwrap(root["children"] as? [[String: Any]])
        XCTAssertEqual(children.count, 1)
        let nodes = try XCTUnwrap(children[0]["children"] as? [[String: Any]])
        let labelNode = try XCTUnwrap(nodes.first { $0["name"] as? String == "UILabel" })
        XCTAssertEqual(labelNode["x"] as? Double, 15)
        XCTAssertEqual(labelNode["y"] as? Double, 25)
        XCTAssertEqual(labelNode["props"] as? [String: String], ["text": "Hello", "accessibilityIdentifier": "greeting"])
        let fieldNode = try XCTUnwrap(nodes.first { $0["name"] as? String == "UITextField" })
        XCTAssertEqual((fieldNode["props"] as? [String: Any])?["text"] as? String, "••••")
    }
}
#endif
