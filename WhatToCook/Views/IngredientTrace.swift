import SwiftUI

/// The signature component (DESIGN.md): one dot per recipe ingredient, haves first.
/// Filled zeytin = have, hollow sumak ring = missing (colour and shape together).
struct IngredientTrace: View {
    let dots: [TraceDot]

    #if os(macOS)
    private let size: CGFloat = 6
    #else
    private let size: CGFloat = 7
    #endif

    private var have: Int { dots.filter(\.present).count }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(dots.sorted { $0.present && !$1.present }.enumerated()), id: \.offset) { _, dot in
                if dot.present {
                    Circle().fill(Palette.zeytin).frame(width: size, height: size)
                } else {
                    Circle().strokeBorder(Palette.sumak, lineWidth: 1.5).frame(width: size, height: size)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(dots.count) malzemenin \(have) tanesi evde")
    }
}
