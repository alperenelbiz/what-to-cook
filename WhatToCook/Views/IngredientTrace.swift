import SwiftUI

/// The signature component (DESIGN.md): one dot per recipe ingredient, haves first.
/// Filled zeytin = have, hollow sumak ring = missing (colour and shape together).
struct IngredientTrace: View {
    let dots: [TraceDot]

    /// Above this many ingredients the dots stop being readable: a count is shown instead.
    static let maxDots = 12
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 8
    @ScaledMetric(relativeTo: .caption) private var countSize: CGFloat = 12

    private var have: Int { dots.filter(\.present).count }

    var body: some View {
        Group {
            if dots.count > Self.maxDots {
                HStack(spacing: 5) {
                    Circle().fill(have > 0 ? Palette.zeytin : .clear)
                        .overlay(Circle().strokeBorder(have > 0 ? .clear : Palette.sumak, lineWidth: 1.5))
                        .frame(width: size, height: size)
                    Text("\(have)/\(dots.count) evde")
                        .font(.system(size: countSize, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 4) {
                    ForEach(Array(dots.sorted { $0.present && !$1.present }.enumerated()), id: \.offset) { _, dot in
                        if dot.present {
                            Circle().fill(Palette.zeytin).frame(width: size, height: size)
                        } else {
                            Circle().strokeBorder(Palette.sumak, lineWidth: 1.5).frame(width: size, height: size)
                        }
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(dots.count) malzemenin \(have) tanesi evde")
    }
}
