import SwiftUI

/// The pill that drops in from the top of the remote screen to say what just
/// happened, then slips away on its own.
struct SessionToastView: View {
  let toast: SessionToast
  var onDismiss: () -> Void = {}

  var body: some View {
    Button(action: onDismiss) {
      content
    }
    .buttonStyle(.plain)
    .simultaneousGesture(
      DragGesture(minimumDistance: 8).onEnded { value in
        if value.translation.height < -6 { onDismiss() }
      }
    )
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.updatesFrequently)
    .accessibilityHint("Dismisses this message")
  }

  private var content: some View {
    HStack(spacing: 10) {
      Image(systemName: toast.systemImage)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(iconStyle)
        .symbolEffect(.bounce, value: toast.id)
        .frame(width: 22)

      VStack(alignment: .leading, spacing: 1) {
        Text(toast.title)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.white)
        if let detail = toast.detail {
          Text(detail)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.72))
            .contentTransition(.numericText())
        }
      }
      .lineLimit(1)
    }
    .padding(.leading, 12)
    .padding(.trailing, 16)
    .padding(.vertical, 9)
    .floatingGlass(in: Capsule())
    .environment(\.colorScheme, .dark)
    .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    .contentShape(Capsule())
  }

  private var iconStyle: AnyShapeStyle {
    switch toast.style {
    case .neutral: return AnyShapeStyle(.tint)
    case .success: return AnyShapeStyle(Color.green)
    case .warning: return AnyShapeStyle(Color.orange)
    case .failure: return AnyShapeStyle(Color.red)
    }
  }
}
