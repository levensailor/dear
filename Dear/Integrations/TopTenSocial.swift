import CloudKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Publishes `DearTopTenChallenge` records to CloudKit's public database, fetches `DearTopTenResponse` records,
/// and revokes live challenges. Stored snapshots stay in local UserDefaults and are never indexed by Spotlight or Siri.
enum TopTenChallengeService {
    private static var database: CKDatabase { CKContainer(identifier: CloudSync.containerID).publicCloudDatabase }
    private static let activeKey = "dear.topten.activeChallenges"
    private static let ownerNameKey = "dear.topten.ownerName"

    static var savedOwnerName: String {
        get { UserDefaults.standard.string(forKey: ownerNameKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: ownerNameKey) }
    }

    static func activeChallenge(for listID: String) -> TopTenChallengeSnapshot? {
        guard let all = loadAll()[listID], !all.revoked, all.expires > Date() else { return nil }
        return all
    }

    static func saveActive(_ snapshot: TopTenChallengeSnapshot) {
        var all = loadAll()
        all[snapshot.listID] = snapshot
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: activeKey)
        }
    }

    static func clearActive(for listID: String) {
        var all = loadAll()
        all.removeValue(forKey: listID)
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: activeKey)
        }
    }

    private static func loadAll() -> [String: TopTenChallengeSnapshot] {
        guard let data = UserDefaults.standard.data(forKey: activeKey),
              let map = try? JSONDecoder().decode([String: TopTenChallengeSnapshot].self, from: data) else { return [:] }
        return map
    }

    static func publish(
        listID: String,
        topic: String,
        items: [String],
        mode: TopTenChallengeMode,
        ownerName: String
    ) async throws -> TopTenChallengeSnapshot {
        let token = UUID().uuidString
        let expires = Date().addingTimeInterval(TopTenSocial.lifetime)
        let cleanTitle = TopTenSocial.cleanTopic(topic)
        let cleanOwner = String(TopTenSocial.cleanDisplayName(ownerName).prefix(TopTenSocial.maxNameLength))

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

        let (saveResults, _) = try await database.modifyRecords(saving: [record], deleting: [])
        try TopTenSocial.requireSaved(saveResults, id: id)
        let snapshot = TopTenChallengeSnapshot(
            token: token,
            listID: listID,
            title: cleanTitle,
            items: items,
            mode: mode,
            ownerName: cleanOwner,
            expires: expires,
            revoked: false
        )
        saveActive(snapshot)
        return snapshot
    }

    static func fetchResponses(token: String) async throws -> [TopTenResponseItem] {
        let predicate = NSPredicate(format: "challenge == %@", token)
        let query = CKQuery(recordType: TopTenSocial.responseRecordType, predicate: predicate)
        let (results, _) = try await database.records(matching: query, resultsLimit: TopTenSocial.maxResponses)
        return results.compactMap { id, outcome in
            guard case .success(let record) = outcome else { return nil }
            return TopTenResponseItem.parse(
                id: id.recordName,
                challenge: record["challenge"] as? String,
                displayName: record["displayName"] as? String,
                order: record["order"] as? [String],
                score: record["score"] as? Int,
                created: record["created"] as? Date
            )
        }.sorted { $0.created > $1.created }
    }

    static func revoke(snapshot: TopTenChallengeSnapshot) async throws {
        let id = CKRecord.ID(recordName: snapshot.token)
        let record = try await database.record(for: id)
        record["revoked"] = 1 as CKRecordValue
        let (saveResults, _) = try await database.modifyRecords(saving: [record], deleting: [])
        try TopTenSocial.requireSaved(saveResults, id: id)
        clearActive(for: snapshot.listID)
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
    @State private var mode: TopTenChallengeMode = .guessMine
    @State private var ownerName: String = TopTenChallengeService.savedOwnerName
    @State private var live: TopTenChallengeSnapshot?
    @State private var responses: [TopTenResponseItem] = []
    @State private var selectedTasteMatch: TopTenResponseItem?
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
            if let live {
                liveView(live)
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
        .onAppear {
            live = TopTenChallengeService.activeChallenge(for: note.id.uuidString)
            if let live {
                Task {
                    responses = (try? await TopTenChallengeService.fetchResponses(token: live.token)) ?? []
                }
            }
        }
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
            Picker("How should friends play?", selection: $mode) {
                Text("Guess my order").tag(TopTenChallengeMode.guessMine)
                Text("Rank them your way").tag(TopTenChallengeMode.rankYours)
            }
            #if os(macOS)
            .pickerStyle(.radioGroup)
            #else
            .pickerStyle(.segmented)
            #endif
            Text(mode == .guessMine
                 ? "They put your \(filledEntries.count) in the order they think you ranked them."
                 : "They order your \(filledEntries.count) by their own taste. You get a Taste Match.")
                .font(.caption)
                .foregroundStyle(theme.secondaryColor)

            TextField("Your name (optional)", text: $ownerName)
                .textFieldStyle(.roundedBorder)
                .onChange(of: ownerName) { _, val in
                    if val.count > TopTenSocial.maxNameLength {
                        ownerName = String(val.prefix(TopTenSocial.maxNameLength))
                    }
                }

            Text("Friends see the title, these \(filledEntries.count) items, and your name if you add one. Nothing else. The link works for 7 days, for up to 20 friends. Edits you make later won't change this Rank-Off.")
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

    private func liveView(_ snapshot: TopTenChallengeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rank-Off · \(snapshot.title)").font(.headline)
            Text(responses.isEmpty ? "Waiting for friends to play." : "\(responses.count) played")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryColor)

            HStack(spacing: 10) {
                Button("Share link") { TopTenChallengeService.presentShare(snapshot: snapshot) }
                Button("End Rank-Off", role: .destructive) {
                    Task { await revoke(snapshot) }
                }
                .disabled(busy)
            }

            if !responses.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(responses) { resp in
                            let ro = TopTenSocial.computeRankOff(owner: snapshot.items, friend: resp.order)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(resp.displayName).fontWeight(.semibold)
                                    Spacer()
                                    Text("\(resp.score)/100").monospacedDigit()
                                }
                                Text(ro.emojiGrid)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("Score \(resp.score) out of 100.")
                                if snapshot.mode == .rankYours {
                                    Button("Taste Match") { selectedTasteMatch = resp }
                                        .font(.caption)
                                }
                            }
                            .padding(8)
                            .background(theme.backgroundColor.opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            if let tm = selectedTasteMatch {
                let match = TopTenSocial.computeTasteMatch(owner: snapshot.items, friend: tm.order, p: 0.9)
                VStack(alignment: .leading, spacing: 4) {
                    Text("TASTE MATCH · \(snapshot.title.uppercased())").font(.caption2).fontWeight(.bold)
                    Text("\(match.percent)% — You & \(tm.displayName)").font(.title3).fontWeight(.bold)
                    if !match.sharedTop3.isEmpty {
                        Text("★ Both top 3: \(match.sharedTop3.joined(separator: ", "))").font(.caption)
                    }
                    if let gap = match.biggestGap {
                        Text("↕ Biggest gap: \(gap.item) — your #\(gap.ownerRank), their #\(gap.friendRank)").font(.caption)
                    }
                    if let hot = match.hotTake {
                        Text("🔥 Hot take: \(tm.displayName) has \(hot.item) at #\(hot.friendRank).").font(.caption)
                    }
                }
                .padding(10)
                .background(theme.backgroundColor.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if !errorMessage.isEmpty {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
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
                mode: mode,
                ownerName: ownerName
            )
            live = snapshot
            TopTenChallengeService.presentShare(snapshot: snapshot)
        } catch {
            errorMessage = "Sign in to iCloud and check your connection to send a Rank-Off."
        }
    }

    private func revoke(_ snapshot: TopTenChallengeSnapshot) async {
        busy = true
        errorMessage = ""
        defer { busy = false }
        do {
            try await TopTenChallengeService.revoke(snapshot: snapshot)
            live = nil
            responses = []
            selectedTasteMatch = nil
        } catch {
            errorMessage = "Couldn't end this Rank-Off. Try again."
        }
    }
}
