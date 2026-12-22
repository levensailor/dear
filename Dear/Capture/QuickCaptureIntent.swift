import AppIntents
import Foundation

/// Something outside the window asked the app to do: a control, a widget, a Shortcut, or a dear:// link.
/// Compiled into the widget extension too, where it only names the request; the app acts on it.
enum AppRequest: Equatable {
    case capture
    case open(UUID)

    static let scheme = "dear"
    static let captureHost = "capture"
    static let noteHost = "note"
    static let captureURL = URL(string: "\(scheme)://\(captureHost)")!
    static let notification = Notification.Name("DearAppRequest")

    @MainActor private static var pending: AppRequest?

    @MainActor static func send(_ request: AppRequest) {
        pending = request
        NotificationCenter.default.post(name: notification, object: nil)
    }

    /// The request waiting for the window, once. A launch from a control arrives before the window exists.
    @MainActor static func take() -> AppRequest? {
        defer { pending = nil }
        return pending
    }

    /// dear://capture and dear://note/<id>.
    @MainActor @discardableResult
    static func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == scheme else { return false }
        switch url.host?.lowercased() {
        case captureHost:
            send(.capture)
        case noteHost:
            guard let id = UUID(uuidString: url.lastPathComponent) else { return false }
            send(.open(id))
        default:
            return false
        }
        return true
    }
}

/// Opens Dear to a blank capture sheet. The Control Center, Lock Screen, and Action button controls run this.
struct QuickCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick Capture"
    static let description: IntentDescription? = IntentDescription("Opens Dear to a blank note that saves to Inbox. Apple Intelligence names it when it's on.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRequest.send(.capture)
        return .result()
    }
}
