import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Changes the tone of a text with Apple's model on the phone (iOS 26, Apple Intelligence): no
/// network, and it runs outside the keyboard's small memory. Polish is not on Apple's list of
/// its languages, so every answer goes through `TextStyle.accepted`.
@MainActor
enum TextRewriter {
    enum Failure: Error {
        case unavailable
        case rejected
        case timedOut
    }

    private static let timeout: Duration = .seconds(20)

    /// False on phones without Apple Intelligence: the style button is not shown there.
    static var isSupported: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            return SystemLanguageModel.default.availability != .unavailable(.deviceNotEligible)
        }
        #endif
        return false
    }

    /// Why a supported phone cannot rewrite right now; nil when it can.
    static var hint: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.appleIntelligenceNotEnabled):
                return String(localized: "Włącz Apple Intelligence w Ustawieniach, aby zmieniać styl.")
            default:
                return String(localized: "Model stylu jeszcze się pobiera. Spróbuj później.")
            }
        }
        #endif
        return String(localized: "Ten iPhone nie obsługuje stylów tekstu.")
    }

    /// The text in the style, or nil when it has to stay as it is.
    static func rewritten(_ text: String, style: TextStyle) async -> String? {
        do {
            return try await rewrite(text, style: style)
        } catch {
            // The error's kind only: its description may quote the text.
            Log.enhancement.error("Text style failed: \(String(describing: type(of: error)), privacy: .public) \((error as NSError).code, privacy: .public)")
            return nil
        }
    }

    private static func rewrite(_ text: String, style: TextStyle) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            guard hint == nil else { throw Failure.unavailable }
            guard text.count <= TextStyle.maxLength, let instructions = style.instructions(for: text) else { throw Failure.rejected }
            let answer = try await withThrowingTaskGroup(of: String.self) { group in
                group.addTask {
                    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
                    let session = LanguageModelSession(model: model, instructions: instructions)
                    return try await session.respond(to: text, options: GenerationOptions(sampling: .greedy)).content
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw Failure.timedOut
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw Failure.rejected }
                return first
            }
            guard let accepted = TextStyle.accepted(answer, for: text) else { throw Failure.rejected }
            return accepted
        }
        #endif
        throw Failure.unavailable
    }
}
