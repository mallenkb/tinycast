import AppKit

final class Fixture: NSApplication {
    override var accessibilityFocusedUIElement: Any? { fixtureWindow }
    override func accessibilityRole() -> NSAccessibility.Role? {
        CommandLine.arguments.contains("--application") ? .application : .window
    }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        CommandLine.arguments.contains("--secure") ? .secureTextField : nil
    }
    override func accessibilityDocument() -> String? { "file:///PrivateDirectory/GraphKit.tsx" }
    override func accessibilityTitle() -> String? { "Tools for Qdrant and k8s" }
    override func accessibilityChildren() -> [Any]? { fixtureWindow?.contentView?.subviews }
    var fixtureWindow: NSWindow?
    override func accessibilityFocusedWindow() -> Any? { fixtureWindow }
    override func accessibilityMainWindow() -> Any? { fixtureWindow }
}

guard let app = Fixture.shared as? Fixture else { exit(2) }
app.setActivationPolicy(.prohibited)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 180, height: 90),
                      styleMask: .titled, backing: .buffered, defer: false)
window.title = "Tools for Qdrant and k8s"
window.representedURL = URL(filePath: "/PrivateDirectory/GraphKit.tsx")
let text = NSTextField(labelWithString: "Qdrant and k8s")
let secret = NSSecureTextField()
secret.stringValue = "ForbiddenPassword"
window.contentView?.addSubview(text)
window.contentView?.addSubview(secret)
app.fixtureWindow = window
FileHandle.standardOutput.write(Data([1]))
app.run()
