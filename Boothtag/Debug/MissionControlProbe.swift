#if DEBUG
import AppKit
import ApplicationServices

/// Feasibility probe: can we see Mission Control's Spaces bar through the Dock's
/// accessibility tree? Dumps the tree whenever it changes for 15 seconds.
@MainActor
enum MissionControlProbe {
    static let outputURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Boothtag/mission-control-probe.txt")

    private static var timer: Timer?

    static func run() {
        timer?.invalidate()
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            NSLog("Boothtag probe: Dock not running")
            return
        }
        try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var log = "Mission Control probe \(Date())\nAX trusted: \(AXIsProcessTrusted())\n"
        var lastCount = -1
        var dumps = 0
        let start = Date()

        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            MainActor.assumeIsolated {
                var lines: [String] = []
                dump(app, depth: 0, into: &lines)
                if lines.count != lastCount, dumps < 6 {
                    lastCount = lines.count
                    dumps += 1
                    log += "\n=== t=\(String(format: "%.1f", Date().timeIntervalSince(start)))s, \(lines.count) elements ===\n"
                    log += lines.joined(separator: "\n") + "\n"
                    try? log.write(to: outputURL, atomically: true, encoding: .utf8)
                }
                if Date().timeIntervalSince(start) > 15 {
                    timer?.invalidate()
                    timer = nil
                    log += "\nDone.\n"
                    try? log.write(to: outputURL, atomically: true, encoding: .utf8)
                    NSSound(named: "Glass")?.play()
                }
            }
        }
    }

    private static func dump(_ element: AXUIElement, depth: Int, into lines: inout [String]) {
        guard depth < 14, lines.count < 4000 else { return }
        func attr(_ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        var parts: [String] = []
        for name in ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXIdentifier", "AXValue"] {
            if let v = attr(name) {
                let s = "\(v)"
                if !s.isEmpty { parts.append("\(name.dropFirst(2))=\(s.prefix(60))") }
            }
        }
        var point = CGPoint.zero, size = CGSize.zero
        if let p = attr("AXPosition"), CFGetTypeID(p) == AXValueGetTypeID() { AXValueGetValue(p as! AXValue, .cgPoint, &point) }
        if let s = attr("AXSize"), CFGetTypeID(s) == AXValueGetTypeID() { AXValueGetValue(s as! AXValue, .cgSize, &size) }
        parts.append("frame=(\(Int(point.x)),\(Int(point.y)) \(Int(size.width))x\(Int(size.height)))")
        lines.append(String(repeating: "  ", count: depth) + parts.joined(separator: " "))
        for child in (attr("AXChildren") as? [AXUIElement]) ?? [] {
            dump(child, depth: depth + 1, into: &lines)
        }
    }
}
#endif
