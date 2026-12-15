import AppKit

@main
enum VibeRemoteMain {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--check-engine") {
            let ver = LocalASREngine.engineVersion()
            let probe = LocalASREngine.detectedAcceleratorSummary()
            print("VibeRemoteCompanion OK | transcribe.cpp v\(ver) | gpu=\(probe.gpuAvailable) | \(probe.summary)")
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
