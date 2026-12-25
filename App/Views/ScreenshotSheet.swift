import Photos
import SwiftUI

/// A captured frame of the remote screen, ready to share or save.
struct ScreenshotSheet: View {
  let image: UIImage
  let deviceName: String
  @Environment(\.dismiss) private var dismiss
  @State private var saveState: SaveState = .idle

  private enum SaveState: Equatable {
    case idle, saving, saved, failed(String)
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 20) {
        Image(uiImage: image)
          .resizable()
          .scaledToFit()
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(.white.opacity(0.12))
          }
          .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
          .padding(.horizontal)
          .accessibilityLabel("Screenshot of \(deviceName)")

        Text("\(Int(image.size.width)) × \(Int(image.size.height))")
          .font(.footnote.monospacedDigit())
          .foregroundStyle(.secondary)

        HStack(spacing: 12) {
          ShareLink(
            item: Image(uiImage: image),
            preview: SharePreview("\(deviceName) screenshot", image: Image(uiImage: image))
          ) {
            Label("Share", systemImage: "square.and.arrow.up")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .controlSize(.large)

          Button(action: save) {
            Label(saveTitle, systemImage: saveSymbol)
              .frame(maxWidth: .infinity)
              .contentTransition(.symbolEffect(.replace))
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .disabled(saveState == .saving || saveState == .saved)
        }
        .padding(.horizontal)

        if case .failed(let message) = saveState {
          Text(message)
            .font(.footnote)
            .foregroundStyle(.red)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
        }

        Spacer(minLength: 0)
      }
      .padding(.top, 12)
      .navigationTitle("Screenshot")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .sensoryFeedback(.success, trigger: saveState == .saved)
    }
  }

  private var saveTitle: String {
    switch saveState {
    case .saved: return "Saved"
    case .saving: return "Saving…"
    default: return "Save to Photos"
    }
  }

  private var saveSymbol: String {
    saveState == .saved ? "checkmark.circle.fill" : "square.and.arrow.down"
  }

  private func save() {
    saveState = .saving
    Task {
      let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
      guard status == .authorized || status == .limited else {
        saveState = .failed("Allow JetKVM to add photos in Settings to save screenshots.")
        return
      }
      do {
        try await PHPhotoLibrary.shared().performChanges {
          PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
        withAnimation(.snappy) { saveState = .saved }
      } catch {
        saveState = .failed(error.localizedDescription)
      }
    }
  }
}

/// A screenshot taken from the session, identifiable so it can drive a sheet.
struct CapturedScreenshot: Identifiable {
  let id = UUID()
  let image: UIImage
}
