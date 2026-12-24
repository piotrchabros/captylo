import Foundation

/// Changes the tone of a text in the cloud with the user's own key (`AIKey`, `StyleService`).
/// Only the text being changed leaves the phone, and only when the user picked a style. The
/// keyboard calls the cloud itself: iOS limits what the app may do in the background.
enum TextRewriter {
    /// The text in the style, or why it stays as it is.
    static func rewritten(_ text: String, style: TextStyle) async -> Result<String, StyleService.Failure> {
        do {
            guard let key = AIKey.read() else { throw StyleService.Failure.noKey }
            guard text.count <= TextStyle.maxLength, let instructions = style.instructions(for: text) else {
                throw StyleService.Failure.rejected
            }
            let request = StyleService.request(text: text, instructions: instructions, key: key)
            let (data, response) = try await StyleService.session.data(for: request)
            let answer = try StyleService.answer(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
            guard let accepted = TextStyle.accepted(answer, for: text) else { throw StyleService.Failure.rejected }
            return .success(accepted)
        } catch {
            let failure = StyleService.Failure(error)
            // The kind only: never the text, the key or the server's words.
            Log.enhancement.error("Text style failed: \(String(describing: failure), privacy: .public)")
            return .failure(failure)
        }
    }
}
