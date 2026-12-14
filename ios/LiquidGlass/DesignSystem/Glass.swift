import SwiftUI

/// The whole visual language is one modifier: frosted material, soft inner
/// light, hairline gradient rim. `intensity` is user controlled (blur slider).
struct GlassSurface: ViewModifier {
    var radius: CGFloat = Metrics.cardRadius
    var intensity: Double = 0.7
    var rim: Bool = true
    var shadow: Bool = true

    private var clamped: Double { min(max(intensity, 0.15), 1) }

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0.18 * clamped),
                                        .white.opacity(0.02),
                                        .black.opacity(0.10 * clamped),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .opacity(0.55 + 0.45 * clamped)
                    .shadow(
                        color: .black.opacity(shadow ? 0.22 : 0),
                        radius: shadow ? 22 : 0,
                        y: shadow ? 10 : 0
                    )
            }
            .overlay {
                if rim {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.55),
                                    .white.opacity(0.08),
                                    .white.opacity(0.28),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                        .blendMode(.plusLighter)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func glass(
        radius: CGFloat = Metrics.cardRadius,
        intensity: Double = 0.7,
        rim: Bool = true,
        shadow: Bool = true
    ) -> some View {
        modifier(GlassSurface(radius: radius, intensity: intensity, rim: rim, shadow: shadow))
    }
}

/// Round translucent control used for transport buttons.
struct GlassIconButton: View {
    let system: String
    var size: CGFloat = 44
    var tint: Color = .primary
    var filled: Bool = false
    let action: () -> Void

    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background {
                    if filled {
                        Circle().fill(tint.opacity(0.92))
                    } else {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(.white.opacity(0.06))
                        Circle().strokeBorder(.white.opacity(0.30), lineWidth: 0.8)
                    }
                }
                .scaleEffect(pressed ? 0.92 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: pressed)
    }
}

/// Hairline gradient rim used for the floating bars.
struct GradientRim: View {
    var radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.6), .white.opacity(0.05), .white.opacity(0.35)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
    }
}
