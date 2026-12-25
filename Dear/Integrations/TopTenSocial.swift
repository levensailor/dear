import CloudKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Publishes `DearTopTenChallenge` records to CloudKit's public database, reads responses through `/api/topten/owner`
/// with the owner key, and revokes live challenges. Responses are not readable from CloudKit by any signed-in user.
/// Stored snapshots (including owner keys) stay in local UserDefaults and are never indexed by Spotlight or Siri.
enum TopTenChallengeService {
    private static var database: CKDatabase { CKContainer(identifier: CloudSync.containerID).publicCloudDatabase }
    private static let activeKey = "dear.topten.activeChallenges"
    private static let historyKey = "dear.topten.challengeHistory"
    private static let ownerNameKey = "dear.topten.ownerName"

    static var savedOwnerName: String {
        get { UserDefaults.standard.string(forKey: ownerNameKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: ownerNameKey) }
    }

    static func history(for listID: String) -> [TopTenChallengeSnapshot] {
        loadAllHistory()[listID] ?? []
    }

    static func activeChallenge(for listID: String) -> TopTenChallengeSnapshot? {
        history(for: listID).first(where: \.isActive)
    }

    static func saveSnapshot(_ snapshot: TopTenChallengeSnapshot) {
        var all = loadAllHistory()
        var list = all[snapshot.listID] ?? []
        if let idx = list.firstIndex(where: { $0.token == snapshot.token }) {
            list[idx] = snapshot
        } else {
            list.insert(snapshot, at: 0)
        }
        all[snapshot.listID] = list
        persistHistory(all)
    }

    static func markRevoked(token: String, listID: String) {
        var all = loadAllHistory()
        var list = all[listID] ?? []
        if let idx = list.firstIndex(where: { $0.token == token }) {
            list[idx].revoked = true
            all[listID] = list
            persistHistory(all)
        }
    }

    private static func persistHistory(_ map: [String: [TopTenChallengeSnapshot]]) {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    private static func loadAllHistory() -> [String: [TopTenChallengeSnapshot]] {
        var map: [String: [TopTenChallengeSnapshot]] = [:]
        if let data = UserDefaults.standard.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([String: [TopTenChallengeSnapshot]].self, from: data) {
            map = decoded
        }
        // Migrate legacy single-entry active challenges (including guess_mine records) without losing them.
        if let legacyData = UserDefaults.standard.data(forKey: activeKey),
           let legacy = try? JSONDecoder().decode([String: TopTenChallengeSnapshot].self, from: legacyData) {
            for (listID, snap) in legacy {
                var list = map[listID] ?? []
                if !list.contains(where: { $0.token == snap.token }) {
                    list.insert(snap, at: 0)
                    map[listID] = list
                }
            }
        }
        return map
    }

    static func publish(
        listID: String,
        topic: String,
        items: [String],
        mode: TopTenChallengeMode = .rankYours,
        ownerName: String
    ) async throws -> TopTenChallengeSnapshot {
        let token = UUID().uuidString
        let now = Date()
        let expires = now.addingTimeInterval(TopTenSocial.lifetime)
        let cleanTitle = TopTenSocial.cleanTopic(topic)
        let cleanOwner = String(TopTenSocial.cleanDisplayName(ownerName).prefix(TopTenSocial.maxNameLength))
        let ownerKey = TopTenSocial.generateOwnerKey()

        let id = CKRecord.ID(recordName: token)
        let record = CKRecord(recordType: TopTenSocial.challengeRecordType, recordID: id)
        record["title"] = cleanTitle as CKRecordValue
        record["items"] = items as CKRecordValue
        record["mode"] = mode.rawValue as CKRecordValue
        if !cleanOwner.isEmpty { record["ownerName"] = cleanOwner as CKRecordValue }
        record["expires"] = expires as CKRecordValue
        record["maxResponses"] = TopTenSocial.maxResponses as CKRecordValue
        record["revoked"] = 0 as CKRecordValue
        record["listID"] = listID as CKRecordValue
        record["ownerKeyHash"] = TopTenSocial.hashKey(ownerKey) as CKRecordValue

        let (saveResults, _) = try await database.modifyRecords(saving: [record], deleting: [])
        try TopTenSocial.requireSaved(saveResults, id: id)
        let snapshot = TopTenChallengeSnapshot(
            token: token,
            listID: listID,
            title: cleanTitle,
            items: items,
            mode: mode,
            ownerName: cleanOwner,
            created: now,
            expires: expires,
            revoked: false,
            ownerKey: ownerKey
        )
        saveSnapshot(snapshot)
        return snapshot
    }

    static func fetchResponses(snapshot: TopTenChallengeSnapshot) async throws -> [TopTenResponseItem] {
        guard let ownerKey = snapshot.ownerKey else { return [] }
        let request = TopTenSocial.ownerResponsesRequest(token: snapshot.token, ownerKey: ownerKey)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let items = TopTenSocial.parseOwnerResponses(data, token: snapshot.token) else {
            throw URLError(.badServerResponse)
        }
        return items
    }

    static func revoke(snapshot: TopTenChallengeSnapshot) async throws {
        let id = CKRecord.ID(recordName: snapshot.token)
        let record = try await database.record(for: id)
        record["revoked"] = 1 as CKRecordValue
        let (saveResults, _) = try await database.modifyRecords(saving: [record], deleting: [])
        try TopTenSocial.requireSaved(saveResults, id: id)
        markRevoked(token: snapshot.token, listID: snapshot.listID)
    }

    @MainActor static func presentShare(snapshot: TopTenChallengeSnapshot) {
        let url = TopTenSocial.challengeURL(token: snapshot.token)
        let text = TopTenSocial.shareInviteText(topic: snapshot.title, count: snapshot.items.count, mode: snapshot.mode)
        #if os(macOS)
        let picker = NSSharingServicePicker(items: [text, url])
        if let view = NSApp.keyWindow?.contentView {
            picker.show(relativeTo: .zero, of: view, preferredEdge: .minY)
        }
        #else
        let controller = UIActivityViewController(activityItems: [text, url], applicationActivities: nil)
        controller.setValue("Rank-Off: \(snapshot.title)", forKey: "subject")
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.keyWindow?.rootViewController?.present(controller, animated: true)
        #endif
    }
}

struct TopTenRankOffSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let note: Note
    @State private var ownerName: String = TopTenChallengeService.savedOwnerName
    @State private var busy = false
    @State private var errorMessage = ""

    private var filledEntries: [String] {
        TopTen.entries(note.body).filter { !$0.isEmpty }
    }

    private var duplicate: (String, String)? {
        TopTenSocial.detectDuplicate(filledEntries)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if filledEntries.count < TopTenSocial.minItems {
                notEnoughView
            } else if let dup = duplicate {
                duplicateView(dup)
            } else {
                startView
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 420)
        #endif
    }

    private var notEnoughView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Almost there").font(.headline)
            Text("Rank at least \(TopTenSocial.minItems) to start a Rank-Off. You've got \(filledEntries.count).")
                .foregroundStyle(theme.secondaryColor)
            HStack {
                Spacer()
                Button("Keep ranking") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func duplicateView(_ dup: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start a Rank-Off").font(.headline)
            Text("Two slots look the same: \(dup.0) and \(dup.1). Change one to start.")
                .foregroundStyle(.red)
            HStack {
                Spacer()
                Button("Back to list") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var startView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start a Rank-Off").font(.headline)
            Text("Friends see only the topic title first, build their own Top 10, and then see your list and Taste Match.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryColor)

            TextField("Your name (optional)", text: $ownerName)
                .textFieldStyle(.roundedBorder)
                .onChange(of: ownerName) { _, val in
                    if val.count > TopTenSocial.maxNameLength {
                        ownerName = String(val.prefix(TopTenSocial.maxNameLength))
                    }
                }

            Text("Your list stays hidden until a friend submits theirs. Everyone who submits to this Rank-Off can see each other's lists. The link works for 7 days, for up to 20 friends.")
                .font(.caption)
                .foregroundStyle(theme.secondaryColor)

            if !errorMessage.isEmpty {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(busy ? "Making link…" : "Create link") {
                    Task { await createChallenge() }
                }
                .disabled(busy)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func createChallenge() async {
        busy = true
        errorMessage = ""
        defer { busy = false }
        TopTenChallengeService.savedOwnerName = ownerName
        do {
            let snapshot = try await TopTenChallengeService.publish(
                listID: note.id.uuidString,
                topic: note.title,
                items: filledEntries,
                mode: .rankYours,
                ownerName: ownerName
            )
            TopTenChallengeService.presentShare(snapshot: snapshot)
            dismiss()
        } catch {
            errorMessage = "Couldn't create link. Sign in to iCloud and check your connection."
        }
    }
}

struct TopTenHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let note: Note
    @State private var history: [TopTenChallengeSnapshot] = []
    @State private var responsesByToken: [String: [TopTenResponseItem]] = [:]
    @State private var busy = false
    @State private var errorMessage = ""

    private var active: [TopTenChallengeSnapshot] { history.filter(\.isActive) }
    private var past: [TopTenChallengeSnapshot] { history.filter { !$0.isActive } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rank Offs · \(TopTen.heading(note.title))").font(.headline)

            if history.isEmpty {
                Text("No Rank Offs yet for this topic.")
                    .foregroundStyle(theme.secondaryColor)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !active.isEmpty {
                            Text("CURRENT").font(.caption).fontWeight(.bold).foregroundStyle(theme.secondaryColor)
                            ForEach(active) { snap in
                                challengeCard(snap, isActive: true)
                            }
                        }
                        if !past.isEmpty {
                            Text("PAST").font(.caption).fontWeight(.bold).foregroundStyle(theme.secondaryColor)
                            ForEach(past) { snap in
                                challengeCard(snap, isActive: false)
                            }
                        }
                    }
                }
                .frame(maxHeight: 420)
            }

            if !errorMessage.isEmpty {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 460)
        #endif
        .onAppear { reload() }
    }

    private func reload() {
        let list = TopTenChallengeService.history(for: note.id.uuidString)
        history = list
        for snap in list {
            Task {
                let fetched = (try? await TopTenChallengeService.fetchResponses(snapshot: snap)) ?? []
                responsesByToken[snap.token] = fetched
            }
        }
    }

    private func challengeCard(_ snapshot: TopTenChallengeSnapshot, isActive: Bool) -> some View {
        let responses = responsesByToken[snapshot.token] ?? []
        let statusText = isActive ? "Active" : (snapshot.revoked ? "Revoked" : "Expired")
        let badge = snapshot.mode == .guessMine ? "\(statusText) · Legacy (Guess mode)" : statusText

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(snapshot.title).fontWeight(.semibold)
                Spacer()
                Text(badge).font(.caption).foregroundStyle(theme.secondaryColor)
            }

            if isActive {
                HStack(spacing: 10) {
                    Button("Share link") { TopTenChallengeService.presentShare(snapshot: snapshot) }
                    Button("End Rank-Off", role: .destructive) {
                        Task { await revoke(snapshot) }
                    }
                    .disabled(busy)
                }
            }

            if snapshot.ownerKey == nil {
                Text("Responses for this older Rank-Off are no longer available.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryColor)
            } else if responses.isEmpty {
                Text("No responses yet.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryColor)
            } else {
                ForEach(responses) { resp in
                    let match = TopTenSocial.computeTasteMatch(owner: snapshot.items, friend: resp.order, p: 0.9)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(resp.displayName).fontWeight(.semibold)
                            Spacer()
                            Text("\(match.percent)% Taste Match").monospacedDigit().font(.subheadline)
                        }
                        Text(resp.created, style: .date)
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryColor)
                        ForEach(Array(resp.order.enumerated()), id: \.offset) { idx, item in
                            HStack(spacing: 6) {
                                Text("\(idx + 1).").monospacedDigit().foregroundStyle(theme.secondaryColor)
                                Text(item)
                            }
                            .font(.caption)
                        }
                    }
                    .padding(8)
                    .background(theme.backgroundColor.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(10)
        .background(theme.backgroundColor.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func revoke(_ snapshot: TopTenChallengeSnapshot) async {
        busy = true
        errorMessage = ""
        defer { busy = false }
        do {
            try await TopTenChallengeService.revoke(snapshot: snapshot)
            reload()
        } catch {
            errorMessage = "Couldn't end this Rank-Off. Try again."
        }
    }
}
