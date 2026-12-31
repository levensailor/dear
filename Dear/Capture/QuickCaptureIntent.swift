import AppIntents
import Foundation

/// Something outside the window asked the app to do: a control, a widget, a Shortcut, or a capture link.
/// Compiled into the widget extension too, where it only names the request; the app acts on it.
/// Other `dear://v1` routes belong to `DearLink`.
enum AppRequest: Equatable {
    case capture
    case open(UUID)

    static let scheme = "dear"
    static let version = "v1"
    static let captureRoute = "capture"
    static let captureURL = URL(string: "\(scheme)://\(version)/\(captureRoute)")!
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

    /// Takes `dear://v1/capture`. Any other link is left for `DearLink`.
    @MainActor @discardableResult
    static func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == version,
              url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() == captureRoute
        else { return false }
        send(.capture)
        return true
    }
}

/// Opens Dear to a blank capture sheet. The Control Center, Lock Screen, and Action button controls run this.
struct QuickCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick Capture"
    static let description: IntentDescription? = IntentDescription("Opens Dear to a blank note that saves to Inbox. On-device intelligence names it when that is on.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRequest.send(.capture)
        return .result()
    }
}
