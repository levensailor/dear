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
        if !items.isEmpty { record["items"] = items as CKRecordValue }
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
        controller.setValue("\(snapshot.mode == .group ? "Group list" : "Rank-Off"): \(snapshot.title)", forKey: "subject")
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.keyWindow?.rootViewController?.present(controller, animated: true)
        #endif
    }
}

struct TopTenRankOffSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let note: Note
    var mode: TopTenChallengeMode = .rankYours
    @State private var ownerName: String = TopTenChallengeService.savedOwnerName
    @State private var busy = false
    @State private var errorMessage = ""

    private var filledEntries: [String] {
        TopTen.entries(note.body).filter { !$0.isEmpty }
    }

    private var duplicate: (String, String)? {
        TopTenSocial.detectDuplicate(filledEntries)
    }

    private var ownerListCounts: Bool { filledEntries.count >= TopTenSocial.minItems }

    private var groupPrivacyNote: String {
        let vote = ownerListCounts
            ? "Your list counts as one vote."
            : "Your list isn't included until you rank at least \(TopTenSocial.minItems)."
        return vote + " Everyone who adds a list can see the others. The link works for 7 days, for up to 20 people."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if mode == .group, let dup = duplicate, ownerListCounts {
                duplicateView(dup)
            } else if mode == .group {
                groupStartView
            } else if filledEntries.count < TopTenSocial.minItems {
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
            Text(mode == .group ? "Start a group list" : "Start a Rank-Off").font(.headline)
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

    private var groupStartView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start a group list").font(.headline)
            Text("Everyone adds their own Top 10 through the link. Dear ranks the group's consensus: #1 is worth 10 points, #10 is worth 1.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryColor)

            TextField("Your name (optional)", text: $ownerName)
                .textFieldStyle(.roundedBorder)
                .onChange(of: ownerName) { _, val in
                    if val.count > TopTenSocial.maxNameLength {
                        ownerName = String(val.prefix(TopTenSocial.maxNameLength))
                    }
                }

            Text(groupPrivacyNote)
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
                items: mode == .group && !ownerListCounts ? [] : filledEntries,
                mode: mode,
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
        let isGroup = snapshot.mode == .group
        let badge = snapshot.mode == .guessMine ? "\(statusText) · Legacy (Guess mode)" : (isGroup ? "\(statusText) · Group list" : statusText)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(snapshot.title).fontWeight(.semibold)
                Spacer()
                Text(badge).font(.caption).foregroundStyle(theme.secondaryColor)
            }

            if isGroup {
                TopTenGroupConsensusView(
                    topic: snapshot.title,
                    members: TopTenSocial.groupMembers(ownerName: snapshot.ownerName, ownerItems: snapshot.items, responses: responses),
                    selfOrder: snapshot.items.count >= TopTenSocial.minItems ? snapshot.items : nil
                )
            }

            if isActive {
                HStack(spacing: 10) {
                    Button("Share link") { TopTenChallengeService.presentShare(snapshot: snapshot) }
                    Button(isGroup ? "End group list" : "End Rank-Off", role: .destructive) {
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
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(resp.displayName).fontWeight(.semibold)
                            Spacer()
                            if !snapshot.items.isEmpty {
                                let match = TopTenSocial.computeTasteMatch(owner: snapshot.items, friend: resp.order, p: 0.9)
                                Text("\(match.percent)% Taste Match").monospacedDigit().font(.subheadline)
                            }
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
            errorMessage = "Couldn't end this link. Try again."
        }
    }
}

/// Borda consensus Top 10 and fun stats for a group list. Matches `GroupConsensusCard` in `web/src/TopTenSocialPage.tsx`.
struct TopTenGroupConsensusView: View {
    @Environment(\.dearTheme) private var theme
    let topic: String
    private let result: TopTenGroupConsensusResult
    private let selfPercent: Int?
    @State private var copied = false

    init(topic: String, members: [TopTenGroupMember], selfOrder: [String]?) {
        self.topic = topic
        let result = TopTenSocial.computeGroupConsensus(members)
        self.result = result
        selfPercent = selfOrder.map { max(0, min(100, Int((TopTenSocial.computeRBOExt($0, result.consensus) * 100.0).rounded()))) }
    }

    private func pointsLabel(_ item: String) -> String {
        guard let entry = result.ranking.first(where: { $0.item == item }) else { return "" }
        return "\(entry.points) pts · \(entry.count) \(entry.count == 1 ? "list" : "lists")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GROUP TOP 10 · \(topic.uppercased())")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(theme.accentColor)
            if let selfPercent {
                Text("\(selfPercent)% in sync").font(.title2).fontWeight(.black).monospacedDigit()
            }
            Text("\(result.memberCount) \(result.memberCount == 1 ? "list" : "lists") · #1 is worth 10 points, #10 is worth 1")
                .font(.caption)
                .foregroundStyle(theme.secondaryColor)
            if result.consensus.isEmpty {
                Text("No lists yet.").font(.caption).foregroundStyle(theme.secondaryColor)
            } else {
                ForEach(Array(result.consensus.enumerated()), id: \.offset) { idx, item in
                    HStack(spacing: 6) {
                        Text("\(idx + 1).").monospacedDigit().foregroundStyle(theme.secondaryColor)
                        Text(item)
                        Spacer()
                        Text(pointsLabel(item)).monospacedDigit().foregroundStyle(theme.secondaryColor)
                    }
                    .font(.caption)
                }
            }
            Divider()
            if result.memberCount < 2 {
                Text("Fun stats show up once two people have added a list.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryColor)
            } else {
                if let c = result.controversial {
                    Text("🔥 Most controversial: \(c.item): #\(c.highRank) for \(c.highBy), #\(c.lowRank) for \(c.lowBy)").font(.caption)
                }
                if let closest = result.closest {
                    Text("🎯 Closest to the group: \(closest.name) (\(closest.percent)%)").font(.caption)
                }
                if let outlier = result.outlier {
                    Text("🦄 The outlier: \(outlier.name) (\(outlier.percent)%)").font(.caption)
                }
            }
            if let selfPercent {
                Button(copied ? "Copied" : "Copy result") {
                    copy(TopTenSocial.groupShareText(topic: topic, memberCount: result.memberCount, percent: selfPercent))
                }
                .font(.caption)
            }
        }
        .padding(10)
        .background(theme.backgroundColor.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Group Top 10 from \(result.memberCount) lists")
    }

    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
    }
}
