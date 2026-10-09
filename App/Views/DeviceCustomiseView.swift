import PhotosUI
import SwiftUI

/// Rename a device and give it an icon, reached by long-pressing its card.
struct DeviceCustomiseView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  let store: DeviceStore
  @State private var draft: KVMDevice
  @State private var photoSelection: PhotosPickerItem?
  @State private var isProcessingPhoto = false
  @State private var status: StatusMessage?

  init(device: KVMDevice, store: DeviceStore) {
    self.store = store
    _draft = State(initialValue: device)
  }

  private var trimmedName: String {
    draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // Adaptive rather than a fixed six: six 44pt buttons plus spacing overflow the
  // content width of a Form on a small phone, and spread into large empty gaps
  // on an iPad sheet.
  private let columns = [GridItem(.adaptive(minimum: 46, maximum: 64), spacing: 10)]

  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: 16) {
            DeviceIconTile(device: draft, theme: theme, size: 64)
            VStack(alignment: .leading, spacing: 4) {
              Text(trimmedName.isEmpty ? "Unnamed device" : trimmedName)
                .font(.headline)
                .lineLimit(1)
              Text(draft.subtitle.isEmpty ? draft.authority : draft.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
          }
          .padding(.vertical, 4)
        }

        Section("Name") {
          TextField("Name", text: $draft.name)
            .autocorrectionDisabled()
        }

        Section {
          PhotosPicker(selection: $photoSelection, matching: .images) {
            Label(
              draft.iconImageData == nil ? "Choose a photo" : "Choose a different photo",
              systemImage: "photo.on.rectangle"
            )
          }
          if draft.iconImageData != nil {
            Button("Remove photo", systemImage: "trash", role: .destructive) {
              withAnimation(.bouncy) { draft.iconImageData = nil }
            }
          }
          if isProcessingPhoto {
            HStack(spacing: 8) { LoaderCircleIcon().frame(width: 16, height: 16); Text("Preparing photo…").foregroundStyle(.secondary) }
          }
        } header: {
          Text("Custom image")
        } footer: {
          Text("A photo replaces the symbol. It is scaled down and stored with the device.")
        }

        ForEach(DeviceIcon.groups) { group in
          Section(group.name) {
            LazyVGrid(columns: columns, spacing: 10) {
              ForEach(group.symbols, id: \.self) { symbol in
                symbolButton(symbol)
              }
            }
            .padding(.vertical, 4)
          }
        }
      }
      .statusMessage($status)
      .navigationTitle("Customise")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { save() }
            .disabled(trimmedName.isEmpty)
        }
      }
      .onChange(of: photoSelection) { _, item in
        guard let item else { return }
        loadPhoto(item)
      }
    }
  }

  private func symbolButton(_ symbol: String) -> some View {
    // A photo overrides the symbol, so the selection ring only makes sense
    // while no photo is set.
    let isSelected = draft.iconImageData == nil && draft.effectiveSymbol == symbol

    return Button {
      withAnimation(.bouncy) {
        draft.iconSymbol = symbol
        draft.iconImageData = nil
      }
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 18))
        .frame(width: 44, height: 44)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
        .background {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isSelected ? AnyShapeStyle(theme.prominentFill) : AnyShapeStyle(theme.controlTint(for: colorScheme).opacity(0.12)))
        }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(symbol)
    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
  }

  private func loadPhoto(_ item: PhotosPickerItem) {
    isProcessingPhoto = true
    Task {
      // Clearing the selection lets the same photo be picked again after it is
      // removed; left set, `onChange` sees no new value and nothing happens.
      defer {
        isProcessingPhoto = false
        photoSelection = nil
      }
      guard let data = try? await item.loadTransferable(type: Data.self),
            let image = UIImage(data: data),
            let scaled = image.squareThumbnail(side: 256) else {
        status = .failure("That photo could not be loaded.")
        return
      }
      withAnimation(.bouncy) { draft.iconImageData = scaled }
    }
  }

  private func save() {
    var device = draft
    device.name = trimmedName
    store.update(device)
    dismiss()
  }
}

extension UIImage {
  /// Centre-cropped square thumbnail, small enough to store alongside the device.
  func squareThumbnail(side: CGFloat) -> Data? {
    let shortest = min(size.width, size.height)
    let cropRect = CGRect(
      x: (size.width - shortest) / 2,
      y: (size.height - shortest) / 2,
      width: shortest,
      height: shortest
    )
    guard let cropped = cgImage?.cropping(to: cropRect) else { return nil }

    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
    let resized = renderer.image { _ in
      UIImage(cgImage: cropped, scale: 1, orientation: imageOrientation)
        .draw(in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return resized.jpegData(compressionQuality: 0.8)
  }
}
