import Foundation

@main
enum QuickLookPolicyTests {
    static func main() {
        for name in ["a.png", "a.svg", "a.pdf", "a.SWIFT", "a.json", "a.docx", "a.mp4", "a.mp3"] {
            precondition(QuickLookPolicy.supports(file(name)), "Expected a preview for \(name)")
        }
        for name in ["a.ts", "a.zip", "a.unknownextension", "Makefile", ".gitignore"] {
            precondition(!QuickLookPolicy.supports(file(name)), "Unexpected preview for \(name)")
        }
        precondition(!QuickLookPolicy.supports(file("a.pdf"), isDirectory: true))
    }

    private static func file(_ name: String) -> URL {
        URL(filePath: "/tmp/\(name)", directoryHint: .notDirectory)
    }
}
