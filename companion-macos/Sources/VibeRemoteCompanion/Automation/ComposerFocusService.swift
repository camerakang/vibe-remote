import AppKit
import ApplicationServices
import Foundation

/// Non-intrusive Accessibility composer locator.
/// Only reads control roles/focus metadata — never reads message contents or sends text.
enum ComposerFocusService {
    private static let editableRoles: Set<String> = [
        kAXTextAreaRole as String,
        kAXTextFieldRole as String,
        kAXComboBoxRole as String,
    ]

    /// Returns true if an editable composer is already focused or was successfully focused.
    @discardableResult
    static func ensureComposerFocusedIfNeeded() -> Bool {
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication else {
            return false
        }
        let appElem = AXUIElementCreateApplication(app.processIdentifier)

        // 1. Respect existing editable focus.
        if let focused = copyElementAttribute(appElem, kAXFocusedUIElementAttribute as String),
           editableScore(of: focused) > 0 {
            return true
        }

        // 2. Locate composer in focused window (bounded BFS to keep latency < 15ms and RAM tiny).
        guard let window = copyElementAttribute(appElem, kAXFocusedWindowAttribute as String) else {
            return false
        }
        if let candidate = findBestComposer(in: window, maxNodes: 180) {
            AXUIElementSetAttributeValue(candidate, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            return true
        }
        return false
    }

    private static func findBestComposer(in root: AXUIElement, maxNodes: Int) -> AXUIElement? {
        var queue: [AXUIElement] = [root]
        var head = 0
        var visited = 0
        var bestCandidate: AXUIElement?
        var bestScore = 0

        while head < queue.count && visited < maxNodes {
            let node = queue[head]
            head += 1
            visited += 1

            let score = editableScore(of: node)
            // Prefer higher-score controls (AXTextArea over search/single-line fields);
            // ties go to later nodes because chat/AI composers sit near the bottom of the hierarchy.
            if score > 0 && score >= bestScore {
                bestScore = score
                bestCandidate = node
            }

            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &value) == .success,
               let children = value as? [AXUIElement] {
                for child in children.prefix(32) {
                    queue.append(child)
                }
            }
        }
        return bestCandidate
    }

    /// Scores how likely an AX element is an active AI/chat composer (0 = not editable).
    private static func editableScore(of element: AXUIElement) -> Int {
        // Skip explicitly disabled elements.
        var enabledRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enabledRef) == .success,
           let enabled = enabledRef as? Bool, !enabled {
            return 0
        }

        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String else {
            return 0
        }

        var subroleRef: CFTypeRef?
        let subrole: String? = (AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success)
            ? (subroleRef as? String)
            : nil

        if role == (kAXTextAreaRole as String) {
            return 3 // Multi-line chat/AI composer (highest priority)
        }
        if editableRoles.contains(role) {
            // Deprioritize search bars so we never steal focus into Cmd+F / sidebar search when a composer exists.
            if subrole == (kAXSearchFieldSubrole as String) {
                return 1
            }
            return 2
        }

        var editableRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableRef) == .success,
           let editable = editableRef as? Bool, editable {
            return 3 // Web/Electron contenteditable composer
        }
        return 0
    }

    private static func copyElementAttribute(_ element: AXUIElement, _ attr: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }
}
