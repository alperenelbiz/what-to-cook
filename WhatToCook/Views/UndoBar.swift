import SwiftUI

/// The floating "Geri al" capsule shown for a few seconds after a check (mockup iPhone screen 4).
struct UndoBar: View {
    let text: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(Palette.zeytin)
            Text(text)
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.tail)
            Button(action: undo) {
                Text("Geri al")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.pulbiber)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.fill, in: Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .layoutPriority(1)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 12)
        .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
}
