import CloudKit
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A one-time public link, plus a markdown file for Mail, Messages, and AirDrop.
enum NoteShare {
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    static let recordType = "DearShare"
    /// The web app, which opens a link once through its share endpoint.
    static let appOrigin = "https://my.dearnotes.app"
    private static var database: CKDatabase { CKContainer(identifier: CloudSync.containerID).publicCloudDatabase }

    static func present(title: String, body: String, noteID: UUID? = nil) {
        let body = FrontMatter.shareBody(body)
        let token = UUID().uuidString
        let file = writeFile(title: title, body: body)
        Task {
            let link = try? await publish(token: token, title: title, body: body, noteID: noteID)
            await MainActor.run { show(link: link, file: file, title: title) }
        }
    }

    static func publish(token: String, title: String, body: String, noteID: UUID? = nil) async throws -> URL {
        let id = CKRecord.ID(recordName: token)
        let record = CKRecord(recordType: recordType, recordID: id)
        record["title"] = title as CKRecordValue
        record["body"] = FrontMatter.shareBody(body) as CKRecordValue
        record["expires"] = Date().addingTimeInterval(lifetime) as CKRecordValue
        record["used"] = 0 as CKRecordValue
        if let noteID { record["note"] = noteID.uuidString as CKRecordValue }
        _ = try await database.modifyRecords(saving: [record], deleting: [])
        return URL(string: "\(appOrigin)/?share=\(token)")!
    }

    private static func writeFile(title: String, body: String) -> URL {
        let name = title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name.isEmpty ? "Note" : name).md")
        try? body.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor private static func show(link: URL?, file: URL, title: String) {
        var items: [Any] = [file]
        if let link { items.insert(link, at: 0) }
        #if os(macOS)
        let picker = NSSharingServicePicker(items: items)
        if let view = NSApp.keyWindow?.contentView { picker.show(relativeTo: .zero, of: view, preferredEdge: .minY) }
        #else
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.setValue(title, forKey: "subject")
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let host = scene?.keyWindow?.rootViewController
        host?.present(controller, animated: true)
        #endif
    }
}
