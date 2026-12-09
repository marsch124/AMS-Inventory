import SwiftUI

/// A plain search box. Apple's `.searchable` crashed the app on the Mac (iPhone app on Mac, 0.4, 9 Dec 2026:
/// UIKit's search presentation asks for the main screen's focus and aborts), so both search places use this instead.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var id: String = "search-field"

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier(id)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    }
}
