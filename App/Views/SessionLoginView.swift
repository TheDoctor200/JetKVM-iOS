import SwiftUI

/// Asks for a local JetKVM's password right in the session, instead of sending
/// you off to the device settings, and connects as soon as it's accepted.
struct SessionLoginView: View {
  let device: KVMDevice
  let prompt: PasswordPrompt
  /// Bumps each time the device turns a password down.
  let rejections: Int
  let isSigningIn: Bool
  let theme: AppTheme
  let onSignIn: (_ password: String, _ remember: Bool) -> Void
  let onCancel: () -> Void

  @AppStorage("jetkvm_remember_device_passwords") private var remember = true
  @State private var password = ""
  @State private var isRevealed = false
  @FocusState private var isFieldFocused: Bool

  private var canSubmit: Bool { !password.isEmpty && !isSigningIn }

  private var isRejected: Bool {
    if case .rejected = prompt { return true }
    return false
  }

  var body: some View {
    VStack(spacing: 22) {
      header
      passwordField
      // Quick Connect devices aren't saved, so there's nothing to remember it for.
      if !device.isQuickConnect {
        rememberToggle
      }
      actions
    }
    .padding(26)
    .frame(maxWidth: 380)
    .background {
      RoundedRectangle(cornerRadius: 30, style: .continuous)
        .fill(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
        .overlay {
          RoundedRectangle(cornerRadius: 30, style: .continuous)
            .strokeBorder(
              LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
              lineWidth: 1
            )
        }
        .shadow(color: .black.opacity(0.35), radius: 40, y: 20)
    }
    .keyframeAnimator(initialValue: CGFloat.zero, trigger: rejections) { content, offset in
      content.offset(x: offset)
    } keyframes: { _ in
      KeyframeTrack {
        CubicKeyframe(-14, duration: 0.07)
        CubicKeyframe(12, duration: 0.08)
        CubicKeyframe(-8, duration: 0.08)
        CubicKeyframe(5, duration: 0.07)
        SpringKeyframe(0, duration: 0.25, spring: .snappy)
      }
    }
    .sensoryFeedback(.error, trigger: rejections)
    .animation(.snappy, value: prompt)
    .animation(.snappy, value: isSigningIn)
    .onChange(of: rejections) {
      password = ""
    }
    .onChange(of: isSigningIn) { _, signingIn in
      // The field is disabled while a password is tried; bring the keyboard
      // back once it's turned down.
      if !signingIn, isRejected { isFieldFocused = true }
    }
    .task {
      // Give the overlay's transition a moment, then bring up the keyboard.
      try? await Task.sleep(for: .milliseconds(450))
      isFieldFocused = true
    }
  }

  // MARK: Parts

  private var header: some View {
    VStack(spacing: 14) {
      DeviceIconTile(device: device, theme: theme, size: 64)
        .overlay(alignment: .bottomTrailing) {
          Image(systemName: isRejected ? "exclamationmark.lock.fill" : "lock.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(isRejected ? AnyShapeStyle(Color.red.gradient) : AnyShapeStyle(theme.accent.gradient), in: Circle())
            .overlay { Circle().strokeBorder(.black.opacity(0.35), lineWidth: 2) }
            .offset(x: 8, y: 8)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: rejections)
        }
        .padding(.bottom, 4)

      VStack(spacing: 6) {
        Text("Sign In to \(device.name)")
          .font(.title3.weight(.bold))
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
        Text(message)
          .font(.subheadline)
          .foregroundStyle(isRejected ? Color(red: 1, green: 0.6, blue: 0.58) : .white.opacity(0.7))
          .multilineTextAlignment(.center)
          .contentTransition(.opacity)
          .fixedSize(horizontal: false, vertical: true)
      }

      Label(device.host, systemImage: device.connectionType.systemImage)
        .font(.caption.monospaced())
        .foregroundStyle(.white.opacity(0.55))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.white.opacity(0.08), in: Capsule())
    }
  }

  private var message: String {
    switch prompt {
    case .required:
      return "This JetKVM is protected with a password."
    case .rejected(let wasSaved):
      return wasSaved
        ? "The saved password didn't work. It may have changed on the device."
        : "That password didn't work. Try again."
    }
  }

  private var passwordField: some View {
    HStack(spacing: 12) {
      Image(systemName: "key.fill")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(isFieldFocused ? theme.controlTint(for: .dark) : .white.opacity(0.5))
        .frame(width: 20)

      Group {
        if isRevealed {
          TextField("Password", text: $password)
        } else {
          SecureField("Password", text: $password)
        }
      }
      .textContentType(.password)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .submitLabel(.go)
      .focused($isFieldFocused)
      .onSubmit(submit)
      .foregroundStyle(.white)
      .tint(theme.controlTint(for: .dark))
      .disabled(isSigningIn)

      Button(isRevealed ? "Hide Password" : "Show Password", systemImage: isRevealed ? "eye.slash.fill" : "eye.fill") {
        isRevealed.toggle()
        isFieldFocused = true
      }
      .labelStyle(.iconOnly)
      .font(.system(size: 15))
      .foregroundStyle(.white.opacity(0.6))
      .contentTransition(.symbolEffect(.replace))
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 16)
    .frame(height: 54)
    .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(fieldBorder, lineWidth: isFieldFocused || isRejected ? 1.5 : 1)
    }
    .animation(.snappy, value: isFieldFocused)
  }

  private var fieldBorder: Color {
    if isRejected, password.isEmpty { return .red.opacity(0.8) }
    return isFieldFocused ? theme.controlTint(for: .dark).opacity(0.9) : .white.opacity(0.15)
  }

  private var rememberToggle: some View {
    Toggle(isOn: $remember) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Remember Password")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.white)
        Text("Saved in your Keychain on this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")")
          .font(.caption)
          .foregroundStyle(.white.opacity(0.55))
      }
    }
    .tint(theme.prominentFill)
    .padding(.horizontal, 4)
  }

  private var actions: some View {
    VStack(spacing: 12) {
      Button(action: submit) {
        ZStack {
          if isSigningIn {
            HStack(spacing: 10) {
              ProgressView().tint(.white)
              Text("Signing In…")
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
          } else {
            Label("Sign In", systemImage: "arrow.right")
              .labelStyle(TrailingIconLabelStyle())
              .transition(.opacity.combined(with: .scale(scale: 0.9)))
          }
        }
        .font(.headline)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .foregroundStyle(.white)
        .background(theme.prominentFill.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(canSubmit || isSigningIn ? 1 : 0.45)
      }
      .buttonStyle(.plain)
      .disabled(!canSubmit)

      Button("Back to Devices", action: onCancel)
        .font(.subheadline)
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.7))
    }
  }

  private func submit() {
    guard canSubmit else { return }
    isFieldFocused = false
    onSignIn(password, remember && !device.isQuickConnect)
  }
}

/// Puts a label's icon after its title, like a "continue" arrow.
private struct TrailingIconLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 8) {
      configuration.title
      configuration.icon
    }
  }
}
