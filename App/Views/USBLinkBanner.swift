import SwiftUI

/// Warns that the computer hasn't set up the JetKVM's USB keyboard and mouse,
/// so taps, clicks, and keys can't reach it, and offers to replug the USB link
/// in software.
struct USBLinkBanner: View {
  let state: String
  var onReconnect: () async -> Bool

  @State private var isReconnecting = false
  @State private var showsHelp = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(.orange)
          .symbolEffect(.pulse)
        VStack(alignment: .leading, spacing: 2) {
          Text("Mouse and keyboard aren't reaching the computer")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
          Text("The computer hasn't set up the JetKVM's USB connection (state: \(state)).")
            .font(.caption)
            .foregroundStyle(.white.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      if showsHelp {
        VStack(alignment: .leading, spacing: 4) {
          Label("Plug the JetKVM's USB cable into a data port on the computer, not a charge-only port or hub.", systemImage: "1.circle")
          Label("Try a different cable: some USB cables only carry power.", systemImage: "2.circle")
          Label("Wake the computer if it's asleep, then tap Reconnect USB.", systemImage: "3.circle")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.85))
        .transition(.opacity.combined(with: .move(edge: .top)))
      }

      HStack(spacing: 8) {
        Button {
          Task {
            isReconnecting = true
            _ = await onReconnect()
            isReconnecting = false
          }
        } label: {
          HStack(spacing: 6) {
            if isReconnecting {
              ProgressView().controlSize(.small).tint(.black)
            } else {
              Image(systemName: "arrow.triangle.2.circlepath")
            }
            Text(isReconnecting ? "Reconnecting…" : "Reconnect USB")
          }
          .font(.footnote.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
        .disabled(isReconnecting)

        Button(showsHelp ? "Hide Tips" : "What to Check") {
          withAnimation(.snappy) { showsHelp.toggle() }
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.bordered)
        .tint(.white)
      }
    }
    .padding(14)
    .frame(maxWidth: 420, alignment: .leading)
    .floatingGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .strokeBorder(.orange.opacity(0.5), lineWidth: 1)
    }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
  }
}
