import SwiftUI

struct DeviceSettingsView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  @State private var qualityFactor: Double = 1
  @State private var videoInput = VideoInputState()
  @State private var displayRotation = "270"
  @State private var backlight = BacklightSettings(maxBrightness: 64, dimAfter: 120, offAfter: 1800)
  @State private var usbEmulationEnabled = true
  @State private var jigglerEnabled = false
  @State private var massStorageMode = "cdrom"
  @State private var devModeEnabled = false
  @State private var autoUpdateEnabled = true
  @State private var updatePending = false
  @State private var version: DeviceVersion?
  @State private var edid = ""
  @State private var sshKey = ""
  @State private var editingSSHKey = false
  @State private var editingEDID = false
  @State private var isLoading = true
  @State private var status: StatusMessage?

  private let rotations = ["0", "90", "180", "270"]

  var body: some View {
    Form {
      Section {
        LabeledContent("HDMI input", value: videoInput.errorMessage ?? videoInput.resolutionLabel)

        VStack(alignment: .leading, spacing: 6) {
          Slider(value: $qualityFactor, in: 0.1...1) {
            Text("Stream quality")
          } minimumValueLabel: {
            Image(systemName: "dial.low")
              .accessibilityLabel("Lower quality")
          } maximumValueLabel: {
            Image(systemName: "dial.high")
              .accessibilityLabel("Higher quality")
          }
          .onChange(of: qualityFactor) { _, value in
            Task { try? await session.manager.rpc.setStreamQualityFactor(value) }
          }
          Text("\(Int(qualityFactor * 100))% — lower this if the picture stutters over a slow link.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      } header: {
        Text("Video")
      } footer: {
        Text("To rotate what you see in this app, use the rotate button on the session screen. It does not change anything on the computer.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Toggle(isOn: $usbEmulationEnabled) {
          Label("USB emulation", systemImage: "cable.connector").symbolEffect(.bounce, value: usbEmulationEnabled)
        }
        .onChange(of: usbEmulationEnabled) { _, value in
          perform("USB emulation updated") {
            try await session.manager.rpc.setUSBEmulationState(value)
          }
        }

        Toggle(isOn: $jigglerEnabled) {
          Label("Mouse jiggler", systemImage: "cursorarrow.motionlines").symbolEffect(.bounce, value: jigglerEnabled)
        }
        .onChange(of: jigglerEnabled) { _, value in
          perform("Jiggler updated") {
            try await session.manager.rpc.setJigglerState(value)
          }
        }

        Picker("Mass storage mode", selection: $massStorageMode) {
          Text("CD-ROM").tag("cdrom")
          Text("Disk").tag("file")
        }
        .onChange(of: massStorageMode) { _, value in
          perform("Mass storage mode updated") {
            try await session.manager.rpc.setMassStorageMode(value)
          }
        }
      } header: {
        Text("USB")
      } footer: {
        Text("Turning off USB emulation disconnects the emulated keyboard, mouse, and drive from the computer.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Picker("Front display rotation", selection: $displayRotation) {
          ForEach(rotations, id: \.self) { Text("\($0)°").tag($0) }
        }
        .onChange(of: displayRotation) { _, value in
          perform("Display rotation updated") {
            try await session.manager.rpc.setDisplayRotation(value)
          }
        }

        Stepper(value: $backlight.maxBrightness, in: 0...255, step: 8) {
          LabeledContent("Brightness", value: "\(backlight.maxBrightness)")
        }
        Stepper(value: $backlight.dimAfter, in: 0...3600, step: 30) {
          LabeledContent("Dim after", value: duration(backlight.dimAfter))
        }
        Stepper(value: $backlight.offAfter, in: 0...3600, step: 60) {
          LabeledContent("Turn off after", value: duration(backlight.offAfter))
        }
        Button("Apply display settings", systemImage: "checkmark.circle") {
          perform("Display settings applied") {
            try await session.manager.rpc.setBacklightSettings(backlight)
          }
        }
      } header: {
        Text("JetKVM's own screen")
      } footer: {
        Text("These settings control the small display on the JetKVM itself.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Maintenance") {
        if let version {
          LabeledContent("App version", value: version.appVersion)
          LabeledContent("System version", value: version.systemVersion)
        }
        Toggle(isOn: $autoUpdateEnabled) {
          Label("Automatic updates", systemImage: "arrow.down.circle").symbolEffect(.bounce, value: autoUpdateEnabled)
        }
        .onChange(of: autoUpdateEnabled) { _, value in
          perform("Auto update updated") {
            try await session.manager.rpc.setAutoUpdateState(value)
          }
        }
        if updatePending {
          Button("Install pending update", systemImage: "arrow.down.app") {
            perform("Update started") { try await session.manager.rpc.tryUpdate() }
          }
          .foregroundStyle(.orange)
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Developer") {
        Toggle(isOn: $devModeEnabled) {
          Label("Developer mode", systemImage: "hammer").symbolEffect(.bounce, value: devModeEnabled)
        }
        .onChange(of: devModeEnabled) { _, value in
          perform("Developer mode updated") {
            try await session.manager.rpc.setDevModeState(value)
          }
        }
        Button("SSH public key", systemImage: "key") { editingSSHKey = true }
        Button {
          editingEDID = true
        } label: {
          LabeledContent("EDID") {
            Text(edid.isEmpty ? "Default" : (edid.prefix(24) + "…"))
              .font(.caption.monospaced())
              .foregroundStyle(.secondary)
          }
        }
        .buttonStyle(.plain)
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .statusMessage($status)
    .overlay {
      if isLoading { LoaderCircleIcon().frame(width: 24, height: 24).foregroundStyle(.secondary) }
    }
    .task { await load() }
    .refreshable { await load() }
    .sheet(isPresented: $editingSSHKey) {
      SSHKeyEditorView(key: $sshKey) {
        perform("SSH key saved") { try await session.manager.rpc.setSSHKeyState(sshKey) }
        editingSSHKey = false
      }
    }
    .sheet(isPresented: $editingEDID) {
      EDIDEditorView(edid: $edid) {
        perform("EDID saved") { try await session.manager.rpc.setEDID(edid) }
        editingEDID = false
      }
    }
  }

  private func duration(_ seconds: Int) -> String {
    if seconds == 0 { return "Never" }
    if seconds < 60 { return "\(seconds)s" }
    return "\(seconds / 60) min"
  }

  private func load() async {
    isLoading = true
    defer { isLoading = false }

    // Requests go out together; each falls back to its current value on failure so
    // one unsupported call cannot blank the whole screen.
    async let quality = session.manager.rpc.getStreamQualityFactor()
    async let video = session.manager.rpc.getVideoState()
    async let rotation = session.manager.rpc.getDisplayRotation()
    async let backlightSettings = session.manager.rpc.getBacklightSettings()
    async let usb = session.manager.rpc.getUSBEmulationState()
    async let jiggler = session.manager.rpc.getJigglerState()
    async let storage = session.manager.rpc.getMassStorageMode()
    async let dev = session.manager.rpc.getDevModeState()
    async let autoUpdate = session.manager.rpc.getAutoUpdateState()
    async let pending = session.manager.rpc.isUpdatePending()
    async let localVersion = session.manager.rpc.getLocalVersion()
    async let edidValue = session.manager.rpc.getEDID()
    async let ssh = session.manager.rpc.getSSHKeyState()

    qualityFactor = (try? await quality) ?? qualityFactor
    videoInput = (try? await video) ?? session.manager.videoState
    displayRotation = (try? await rotation) ?? displayRotation
    backlight = (try? await backlightSettings) ?? backlight
    usbEmulationEnabled = (try? await usb) ?? usbEmulationEnabled
    jigglerEnabled = (try? await jiggler) ?? jigglerEnabled
    massStorageMode = (try? await storage) ?? massStorageMode
    devModeEnabled = (try? await dev) ?? devModeEnabled
    autoUpdateEnabled = (try? await autoUpdate) ?? autoUpdateEnabled
    updatePending = (try? await pending) ?? false
    version = try? await localVersion
    edid = (try? await edidValue) ?? ""
    sshKey = (try? await ssh) ?? ""
  }

  private func perform(_ successMessage: String, _ operation: @escaping () async throws -> Void) {
    Task {
      do {
        try await operation()
        status = .success(successMessage)
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }
}

struct SSHKeyEditorView: View {
  @Binding var key: String
  let onSave: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      TextEditor(text: $key)
        .font(.system(.footnote, design: .monospaced))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .padding()
        .navigationTitle("SSH Public Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { onSave() }
          }
        }
    }
  }
}


struct EDIDEditorView: View {
  @Binding var edid: String
  let onSave: () -> Void
  @Environment(\.dismiss) private var dismiss

  private let presets: [(String, String)] = [
    ("Default (Empty)", ""),
    ("1080p 60Hz", "00FFFFFFFFFFFF002CB0000000000000001A010380301B78EAE435A3544AA9260F5054A54B00714F8180A9C0A940D1C0010101010101023A801871382D40582C4500DD0C1100001E000000FD00324B1E5311000A202020202020000000FC004A65744B564D2031303830700A000000FF0030303030303030310A202020200049"),
    ("720p 60Hz", "00FFFFFFFFFFFF002CB0000000000000001A010380301B78EAE435A3544AA9260F5054A54B00714F8180A9C0A940D1C0010101010101011D007251D01E206E285500DD0C1100001E000000FD00324B1E5311000A202020202020000000FC004A65744B564D20373230700A000000FF0030303030303030310A202020200078")
  ]

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(presets, id: \.0) { preset in
              Button(preset.0) {
                edid = preset.1
              }
              .buttonStyle(.bordered)
            }
          }
          .padding()
        }
        
        TextEditor(text: $edid)
          .font(.system(.footnote, design: .monospaced))
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .padding()
      }
      .navigationTitle("EDID")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { onSave() }
        }
      }
    }
  }
}
