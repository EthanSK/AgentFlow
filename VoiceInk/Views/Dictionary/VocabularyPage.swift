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
                    .background(AppCardBackground())
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 600, minHeight: 500)
    }
}
