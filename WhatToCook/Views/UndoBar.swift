import SwiftUI

/// The floating "Geri al" capsule shown for a few seconds after a check (mockup iPhone screen 4).
struct UndoBar: View {
    let text: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(text)
                .font(.callout)
                .lineLimit(1)
            Button("Geri al", action: undo)
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
                .foregroundStyle(Palette.pulbiber)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}
