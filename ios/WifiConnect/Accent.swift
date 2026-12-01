import SwiftUI

/// The app's main colour, chosen in Settings › Appearance.
enum AccentChoice: String, CaseIterable, Identifiable {
    case blue, green, purple, orange, pink

    static let storageKey = "accentColor"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .purple: return .purple
        case .orange: return .orange
        case .pink: return .pink
        }
    }

    var title: String {
        switch self {
        case .blue: return String(localized: "Blue")
        case .green: return String(localized: "Green")
        case .purple: return String(localized: "Purple")
        case .orange: return String(localized: "Orange")
        case .pink: return String(localized: "Pink")
        }
    }
}

/// A row of colour dots; the chosen one has a ring and a tick.
struct AccentPicker: View {
    @Binding var selection: AccentChoice

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AccentChoice.allCases) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = option }
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(option.color, lineWidth: isSelected ? 2.5 : 0)
                            .frame(width: 40, height: 40)
                        Circle()
                            .fill(option.color.gradient)
                            .frame(width: 30, height: 30)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}
