import SwiftUI

struct VocabularyPage: View {
    var body: some View {
        VStack(spacing: 0) {
            AppScreenHeader(
                title: "Vocabulary",
                infoMessage: "Vocabulary passes hints to supported transcription providers and can also help AI enhancement preserve important names, technical terms, and unique spellings. Not every transcription provider supports vocabulary hints."
            )

            ScrollView(.vertical) {
                VocabularyView()
                    .padding(16)
                    .background(AppTheme.Surface.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(AppTheme.Border.control.opacity(0.16), lineWidth: 1)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 600, minHeight: 500)
    }
}
