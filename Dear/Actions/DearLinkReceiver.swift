import SwiftUI

/// Receives `dear://` links in the main window and shows why a link was refused.
struct DearLinkReceiver: ViewModifier {
    let store: NoteStore
    let route: (DearActions.Outcome) -> Void
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.scheme?.lowercased() == DearLink.scheme, !DearLink.isPlaidCallback(url), !AppRequest.handle(url) else { return }
                Task { @MainActor in
                    switch await DearLinkHandler.handle(url, store: store) {
                    case .success(let outcome): route(outcome)
                    case .failure(let failure): problem = failure.message
                    }
                }
            }
            #if os(macOS)
            // Deliver links to the open window instead of opening another one.
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            #endif
            .alert("Dear link", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
    }
}
