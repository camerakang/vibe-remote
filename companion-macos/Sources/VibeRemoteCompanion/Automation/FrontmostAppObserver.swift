import AppKit
import Foundation

/// Pure OS notification observer for frontmost application switches (0% idle CPU).
@MainActor
final class FrontmostAppObserver {
    var onFrontmostAppChanged: ((String, String) -> Void)?
    private var token: NSObjectProtocol?

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier else { return }
            let name = app.localizedName ?? bundleID
            Task { @MainActor [weak self] in
                self?.onFrontmostAppChanged?(bundleID, name)
            }
        }

        if let current = NSWorkspace.shared.frontmostApplication,
           let bundleID = current.bundleIdentifier {
            onFrontmostAppChanged?(bundleID, current.localizedName ?? bundleID)
        }
    }

    func stop() {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            self.token = nil
        }
    }
}
