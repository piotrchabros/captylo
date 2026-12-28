import SwiftUI

/// "Powiedz to lepiej": what the user said in recent conversations and a better way to say it.
@MainActor
struct SpeechTipsPanel: View {
    /// Conversations with tips, newest first.
    let conversations: [SpokenConversation]

    static let conversationLimit = 3

    var body: some View {
        GlassPanel(spacing: 16) {
            GlassSectionHeader("Powiedz to lepiej", systemImage: "quote.bubble")
            ForEach(conversations.prefix(Self.conversationLimit)) { conversation in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(verbatim: conversation.title)
                            .font(GlassFont.bodyMedium)
                            .foregroundStyle(GlassColor.textPrimary)
                            .lineLimit(1)
                        Text(conversation.date, format: .dateTime.day().month().locale(AppLocale.current))
                            .font(GlassFont.caption)
                            .foregroundStyle(GlassColor.textSecondary)
                    }
                    ForEach(conversation.tips ?? []) { tip in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "„\(tip.said)”")
                                .font(GlassFont.body)
                                .foregroundStyle(GlassColor.textSecondary)
                            Text(verbatim: tip.better)
                                .font(GlassFont.bodyMedium)
                                .foregroundStyle(GlassColor.textPrimary)
                            Text(verbatim: tip.why)
                                .font(GlassFont.caption)
                                .foregroundStyle(GlassColor.textSecondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    }
                }
            }
        }
    }
}
