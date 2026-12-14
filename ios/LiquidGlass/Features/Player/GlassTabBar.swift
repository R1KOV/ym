import SwiftUI

/// Floating Liquid Glass navigation. Selected pill is a matched-geometry
/// capsule, the whole bar is a frosted slab with a gradient hairline.
struct GlassTabBar: View {
    let tabs: [AppTab]
    @Binding var selection: AppTab
    @EnvironmentObject private var settings: AppSettings
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { item in
                itemButton(item)
            }
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: Metrics.barRadius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: Metrics.barRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.16), .white.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .opacity(0.35 + 0.65 * settings.blurIntensity)
                .shadow(color: .black.opacity(0.35), radius: 26, y: 14)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.barRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.barRadius, style: .continuous))
    }

    private func itemButton(_ item: AppTab) -> some View {
        let selected = selection == item
        return Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                selection = item
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.icon)
                    .font(.system(size: 18, weight: selected ? .semibold : .regular))
                    .symbolVariant(selected ? .fill : .none)
                    .frame(height: 22)
                Text(item.title)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    settings.accent.opacity(0.95),
                                    settings.accent.opacity(0.55),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(.white.opacity(0.35), lineWidth: 0.7)
                        }
                        .shadow(color: settings.accent.opacity(0.55), radius: 12, y: 4)
                        .matchedGeometryEffect(id: "pill", in: pill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
