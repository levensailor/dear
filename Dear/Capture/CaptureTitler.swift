import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Names a quick capture with Apple Intelligence, on device. Nil when the model is off, missing, or has no answer.
enum CaptureTitler {
    static let maxInput = 1_500
    static let maxTitle = 60

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static func title(for text: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            guard let raw = await CaptureModelTitler.title(for: String(text.prefix(maxInput))) else { return nil }
            return clean(raw)
        }
        #endif
        return nil
    }

    static func clean(_ raw: String) -> String? {
        var t = raw.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’#*`.:; ").union(.whitespaces))
        if t.count > maxTitle { t = String(t.prefix(maxTitle)).trimmingCharacters(in: .whitespaces) }
        return t.isEmpty ? nil : t
    }
}

#if canImport(FoundationModels)
@available(macOS 26, iOS 26, *)
@Generable
struct CaptureAITitle {
    @Guide(description: "A specific title of 2 to 6 words saying what the note is about")
    var title: String
}

@available(macOS 26, iOS 26, *)
enum CaptureModelTitler {
    static func title(for text: String) async -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(instructions: """
            You title notes in a person's private notes app. Give a short, specific title of 2 to 6 words \
            that says what the note is about. Use the note's own language. No quotes and no ending punctuation.
            """)
        guard let reply = try? await session.respond(to: "Note:\n\(text)", generating: CaptureAITitle.self) else { return nil }
        return reply.content.title
    }
}
#endif
