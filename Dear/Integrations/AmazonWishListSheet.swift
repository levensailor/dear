import SwiftUI
import WebKit

/// Visible, user-driven Amazon Wish List import sheet (Option D2, macOS and iOS only).
/// Uses a non-persistent `WKWebsiteDataStore` with WebKit's stock user agent and discards it on close.
struct AmazonWishListSheet: View {
    let initialURL: String
    let list: String
    let currency: String
    var onImport: ([Gifts.Fields]) -> Void
    var onAddManual: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var urlText: String
    @State private var activeURL: URL?
    @State private var loadedItems: [AmazonWishListImport.Item] = []
    @State private var statusMessage: String = ""
    @State private var isError: Bool = false
    @State private var isCaptcha: Bool = false
    @State private var isImporting: Bool = false
    @State private var controller = AmazonWishListWebController()

    init(
        initialURL: String = "",
        list: String,
        currency: String,
        onImport: @escaping ([Gifts.Fields]) -> Void,
        onAddManual: @escaping () -> Void
    ) {
        self.initialURL = initialURL
        self.list = list
        self.currency = currency
        self.onImport = onImport
        self.onAddManual = onAddManual
        _urlText = State(initialValue: initialURL)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    TextField("https://www.amazon.com/hz/wishlist/ls/…", text: $urlText)
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        #endif
                        .onSubmit { loadURL() }
                    Button("Load") { loadURL() }
                        .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                }

                if !statusMessage.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: isCaptcha ? "hand.raised" : (isError ? "exclamationmark.triangle" : "info.circle"))
                            .foregroundStyle(isError ? .red : .secondary)
                        Text(statusMessage)
                            .font(.callout)
                            .foregroundStyle(isError ? .red : .secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }

                if activeURL != nil {
                    AmazonWishListWebView(controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Color.secondary.opacity(0.2))
                        )
                } else {
                    VStack(spacing: 10) {
                        Spacer()
                        Text("Paste a public or shared Amazon Wish List link above, then scroll the list to load all items you want to import.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                        Button("Add manually instead") {
                            dismiss()
                            onAddManual()
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack {
                    Text(AmazonWishListImport.disclaimer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if activeURL != nil && !isCaptcha {
                        Button("Refresh count") { scanVisiblePage() }
                            .disabled(isImporting)
                    }
                }
            }
            .padding()
            .navigationTitle("Import from Amazon")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Button(importButtonTitle) { importVisibleItems() }
                            .disabled(activeURL == nil || isCaptcha || loadedItems.isEmpty)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 680, minHeight: 560)
        #endif
        .onAppear {
            controller.onSignInRequired = {
                isCaptcha = false
                isError = true
                loadedItems = []
                statusMessage = AmazonWishListImport.signInMessage
            }
            controller.onOpenExternally = { url in
                openURL(url)
            }
            controller.onPageFinished = {
                scanVisiblePage()
            }
            if !initialURL.isEmpty {
                loadURL()
            }
        }
        .onDisappear {
            controller.teardown()
        }
    }

    private var importButtonTitle: String {
        loadedItems.isEmpty ? "Import" : "Import \(loadedItems.count) \(loadedItems.count == 1 ? "item" : "items")"
    }

    private func loadURL() {
        let cleaned = Gifts.cleanAmazonListURL(urlText)
        guard !cleaned.isEmpty, let url = URL(string: cleaned) else {
            isError = true
            isCaptcha = false
            statusMessage = "Paste a public or shared Amazon Wish List link that starts with https://."
            return
        }
        let decision = AmazonWishListImport.navigationDecision(for: url)
        switch decision {
        case .allow:
            isError = false
            isCaptcha = false
            statusMessage = "Scroll the list below to load more items, then tap Import."
            loadedItems = []
            activeURL = url
            controller.load(url)
        case .signInRequired:
            isError = true
            isCaptcha = false
            loadedItems = []
            statusMessage = AmazonWishListImport.signInMessage
        case .openExternally, .block:
            isError = true
            isCaptcha = false
            loadedItems = []
            statusMessage = "That link isn't an Amazon Wish List. Paste a public or shared list link."
        }
    }

    private func scanVisiblePage() {
        controller.extractHTML { html, currentURL in
            guard let html else { return }
            let result = AmazonWishListImport.parseHTML(html, baseURL: currentURL?.absoluteString ?? "https://www.amazon.com")
            if result.captchaDetected {
                isCaptcha = true
                isError = false
                loadedItems = []
                statusMessage = "Amazon is asking for a quick check. Complete it above, or cancel to add items manually or with a photo."
                return
            }
            isCaptcha = false
            loadedItems = result.items
            if result.items.isEmpty {
                isError = false
                statusMessage = "No unpurchased items found yet. Scroll the list if it's still loading, or cancel to add items manually."
            } else {
                isError = false
                statusMessage = "Found \(result.items.count) unpurchased \(result.items.count == 1 ? "item" : "items"). Scroll to load more, or tap Import."
            }
        }
    }

    private func importVisibleItems() {
        isImporting = true
        controller.extractHTML { html, currentURL in
            guard let html else {
                isImporting = false
                return
            }
            let result = AmazonWishListImport.parseHTML(html, baseURL: currentURL?.absoluteString ?? "https://www.amazon.com")
            if result.captchaDetected {
                isImporting = false
                isCaptcha = true
                statusMessage = "Amazon is asking for a quick check. Complete it above, or cancel to add items manually or with a photo."
                return
            }
            let items = result.items
            guard !items.isEmpty else {
                isImporting = false
                statusMessage = "No unpurchased items found to import. You can cancel and add items manually or with a photo."
                return
            }
            Task {
                let thumbnails = await AmazonWishListImport.downloadThumbnails(for: items)
                let fields = AmazonWishListImport.toGiftFields(items, list: list, currency: currency, thumbnails: thumbnails)
                await MainActor.run {
                    isImporting = false
                    onImport(fields)
                    dismiss()
                }
            }
        }
    }
}

@MainActor
private final class AmazonWishListWebController: NSObject, WKNavigationDelegate {
    var onSignInRequired: (() -> Void)?
    var onOpenExternally: ((URL) -> Void)?
    var onPageFinished: (() -> Void)?

    private let dataStore = WKWebsiteDataStore.nonPersistent()
    private let contentWorld = WKContentWorld.world(name: AmazonWishListImport.contentWorldName)
    private(set) lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        let view = WKWebView(frame: .zero, configuration: config)
        // Stock WebKit user agent — never set customUserAgent or spoof headers.
        view.navigationDelegate = self
        return view
    }()

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func extractHTML(completion: @escaping (String?, URL?) -> Void) {
        let currentURL = webView.url
        webView.evaluateJavaScript(AmazonWishListImport.domExtractionScript, in: nil, in: contentWorld) { result in
            switch result {
            case .success(let value):
                completion(value as? String, currentURL)
            case .failure:
                completion(nil, currentURL)
            }
        }
    }

    func teardown() {
        webView.stopLoading()
        webView.navigationDelegate = nil
        dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        // Only restrict top-level frame navigations; subresources stay under WebKit defaults.
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }
        switch AmazonWishListImport.navigationDecision(for: url) {
        case .allow:
            decisionHandler(.allow)
        case .signInRequired:
            decisionHandler(.cancel)
            onSignInRequired?()
        case .openExternally:
            decisionHandler(.cancel)
            onOpenExternally?(url)
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onPageFinished?()
    }
}

#if os(macOS)
private struct AmazonWishListWebView: NSViewRepresentable {
    let controller: AmazonWishListWebController

    func makeNSView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#else
private struct AmazonWishListWebView: UIViewRepresentable {
    let controller: AmazonWishListWebController

    func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#endif
