import SwiftUI

/// Every integration as a tile across the two right panes, the way a board fills them. Add opens the setup sheet for
/// that integration; one that allows a single copy and is already added opens instead.
struct MarketplaceBoard: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    var onAdd: (IntegrationKind) -> Void
    var onOpen: (UUID) -> Void

    private static let allPlatforms = ["Mac", "iPhone", "Web"]
    private let columns = [GridItem(.adaptive(minimum: 240), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Marketplace")
                        .font(.system(size: 30, weight: .heavy))
                        .foregroundStyle(theme.textColor)
                    Text("Integrations bring boards, chores, bills, and repositories into your notes. Each one syncs through your own iCloud account, on the Mac, iPhone, and web.")
                        .foregroundStyle(theme.secondaryColor)
                        .frame(maxWidth: 620, alignment: .leading)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(IntegrationKind.marketplaceOrder) { kind in tile(kind) }
                }
            }
            .padding(24)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }

    private func tile(_ kind: IntegrationKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                FolderIconView(iconID: kind.icon, size: 24, lineWidth: chrome == .nike ? 2.5 : 1.75)
                    .foregroundStyle(chrome.flat ? theme.accentInk : theme.accentColor)
                    .accessibilityHidden(true)
                Text(kind.title).font(.headline).foregroundStyle(theme.textColor)
            }
            Text(kind.tagline)
                .font(.subheadline)
                .foregroundStyle(theme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ForEach(Self.allPlatforms, id: \.self) { platform in
                    let on = kind.platforms.contains(platform)
                    Text(platform)
                        .font(.caption)
                        .strikethrough(!on)
                        .foregroundStyle(on ? theme.textColor : theme.secondaryColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.field : 100)
                            .strokeBorder(theme.textColor.opacity(chrome == .huggingface ? 0.45 : 0.12), lineWidth: chrome.ruleWidth))
                        .accessibilityHidden(!on)
                }
            }
            action(kind)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .paperPlate()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func action(_ kind: IntegrationKind) -> some View {
        if !kind.isAvailable {
            Text("Add it in the Mac app.").font(.footnote).foregroundStyle(theme.secondaryColor)
        } else if !kind.allowsMultiple, let config = integrations.configs.first(where: { $0.kind == kind }) {
            Button("Open \(kind.title)") { onOpen(config.id) }
                .designSecondaryButton()
        } else {
            Button(kind.allowsMultiple && integrations.isAdded(kind) ? "Add Another" : "Add \(kind.title)") { onAdd(kind) }
                .designPrimaryButton()
        }
    }
}
