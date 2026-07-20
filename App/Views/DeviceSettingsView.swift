import SwiftUI

struct DeviceSettingsView: View {
  let session: KVMSession
  @State private var qualityFactor: Double = 1.0
  @State private var videoCodec = "auto"
  @State private var displayRotation = 0
  @State private var audioEnabled = false
  @State private var usbEmulationEnabled = true
  @State private var devModeEnabled = false
  @State private var sshKey = ""
  @State private var autoUpdateEnabled = true
  @State private var tlsEnabled = false
  @State private var tlsCertExpiry: String?
  @State private var backlightSettings = BacklightSettings(maxBrightness: 100, dimAfter: 120, offAfter: 600)
  @State private var massStorageMode = "cdrom"
  @State private var isLoading = true
  @State private var editingSSHKey = false
  @State private var sshKeyInput = ""
  @State private var edid = ""
  @State private var updatePending = false

  var body: some View {
    List {
      Section("Video") {
        VStack(alignment: .leading, spacing: 4) {
          Text("Stream Quality")
            .font(.subheadline)
          Slider(value: $qualityFactor, in: 0.1...1.0, step: 0.1) {
            Text("Quality")
          } minimumValueLabel: {
            Image(systemName: "photo")
          } maximumValueLabel: {
            Image(systemName: "photo.fill")
          }
          .onChange(of: qualityFactor) { _, v in
            Task { try? await session.manager.rpc.setStreamQualityFactor(v) }
          }
          Text("\(Int(qualityFactor * 100))%")
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Picker("Codec", selection: $videoCodec) {
          Text("Auto").tag("auto")
          Text("H.264").tag("h264")
          Text("H.265").tag("h265")
        }
        .onChange(of: videoCodec) { _, v in
          Task { try? await session.manager.rpc.setVideoCodecPreference(v) }
        }

        Picker("Rotation", selection: $displayRotation) {
          Text("0°").tag(0)
          Text("90°").tag(90)
          Text("180°").tag(180)
          Text("270°").tag(270)
        }
        .onChange(of: displayRotation) { _, v in
          Task { try? await session.manager.rpc.setDisplayRotation(v) }
        }
      }

      Section("Backlight") {
        HStack {
          Text("Max Brightness")
          Spacer()
          Text("\(backlightSettings.maxBrightness)%")
            .foregroundStyle(.secondary)
        }
        Stepper("", value: $backlightSettings.maxBrightness, in: 0...100, step: 10)
          .onChange(of: backlightSettings.maxBrightness) { _, _ in saveBacklight() }

        HStack {
          Text("Dim After")
          Spacer()
          Text(formatSeconds(backlightSettings.dimAfter))
            .foregroundStyle(.secondary)
        }
        Stepper("", value: $backlightSettings.dimAfter, in: 0...3600, step: 30)
          .onChange(of: backlightSettings.dimAfter) { _, _ in saveBacklight() }

        HStack {
          Text("Off After")
          Spacer()
          Text(formatSeconds(backlightSettings.offAfter))
            .foregroundStyle(.secondary)
        }
        Stepper("", value: $backlightSettings.offAfter, in: 0...3600, step: 60)
          .onChange(of: backlightSettings.offAfter) { _, _ in saveBacklight() }
      }

      Section("USB") {
        Toggle(isOn: $usbEmulationEnabled) {
          Label("USB Emulation", systemImage: "cable.connector")
        }
        .onChange(of: usbEmulationEnabled) { _, v in
          Task { try? await session.manager.rpc.setUSBEmulationState(v) }
        }

        Picker("Mass Storage Mode", selection: $massStorageMode) {
          Text("CD-ROM").tag("cdrom")
          Text("File").tag("file")
        }
        .onChange(of: massStorageMode) { _, v in
          Task { try? await session.manager.rpc.setMassStorageMode(v) }
        }
      }

      Section("Audio") {
        Toggle(isOn: $audioEnabled) {
          Label("Audio", systemImage: "speaker.wave.2")
        }
        .onChange(of: audioEnabled) { _, v in
          Task { try? await session.manager.rpc.setAudioConfig(enabled: v) }
        }
      }

      Section("Network") {
        Toggle(isOn: $tlsEnabled) {
          Label("TLS / HTTPS", systemImage: "lock.shield")
        }
        .onChange(of: tlsEnabled) { _, v in
          Task { try? await session.manager.rpc.setTLSState(enabled: v) }
        }

        if let expiry = tlsCertExpiry {
          LabeledContent("Certificate Expires", value: expiry)
            .font(.caption)
        }
      }

      Section("Developer") {
        Toggle(isOn: $devModeEnabled) {
          Label("Dev Mode", systemImage: "terminal")
        }
        .onChange(of: devModeEnabled) { _, v in
          Task { try? await session.manager.rpc.setDevModeState(v) }
        }

        Button("Set SSH Public Key") {
          sshKeyInput = sshKey
          editingSSHKey = true
        }
        .foregroundStyle(.primary)
      }

      Section("Updates") {
        Toggle(isOn: $autoUpdateEnabled) {
          Label("Auto Update", systemImage: "arrow.down.circle")
        }
        .onChange(of: autoUpdateEnabled) { _, v in
          Task { try? await session.manager.rpc.setAutoUpdateState(v) }
        }

        if updatePending {
          Label("Update Available", systemImage: "exclamationmark.circle.fill")
            .foregroundStyle(.orange)
        }
      }

      Section("EDID") {
        VStack(alignment: .leading, spacing: 4) {
          Text("Current EDID")
            .font(.caption)
            .foregroundStyle(.secondary)
          Text(edid.isEmpty ? "Default" : String(edid.prefix(40)) + "…")
            .font(.caption)
            .monospaced()
            .foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle("Device Settings")
    .navigationBarTitleDisplayMode(.inline)
    .task { await loadSettings() }
    .refreshable { await loadSettings() }
    .sheet(isPresented: $editingSSHKey) {
      SSHKeyEditorView(key: $sshKeyInput) {
        Task { try? await session.manager.rpc.setSSHKeyState(sshKeyInput) }
        sshKey = sshKeyInput
        editingSSHKey = false
      }
    }
    .overlay {
      if isLoading {
        ProgressView()
      }
    }
  }

  private func loadSettings() async {
    isLoading = true
    async let quality = session.manager.rpc.getStreamQualityFactor()
    async let codec = session.manager.rpc.getVideoCodecPreference()
    async let rotation = session.manager.rpc.getDisplayRotation()
    async let audio = session.manager.rpc.getAudioConfig()
    async let usb = session.manager.rpc.getUSBEmulationState()
    async let dev = session.manager.rpc.getDevModeState()
    async let ssh = session.manager.rpc.getSSHKeyState()
    async let autoUpdate = session.manager.rpc.getAutoUpdateState()
    async let tls = session.manager.rpc.getTLSState()
    async let backlight = session.manager.rpc.getBacklightSettings()
    async let storage = session.manager.rpc.getMassStorageMode()
    async let edidData = session.manager.rpc.getEDID()
    async let update = session.manager.rpc.isUpdatePending()

    qualityFactor = (try? await quality) ?? 1.0
    videoCodec = (try? await codec) ?? "auto"
    displayRotation = (try? await rotation) ?? 0
    audioEnabled = (try? await audio) ?? false
    usbEmulationEnabled = (try? await usb) ?? true
    devModeEnabled = (try? await dev) ?? false
    sshKey = (try? await ssh) ?? ""
    autoUpdateEnabled = (try? await autoUpdate) ?? true
    let tlsResult = try? await tls
    tlsEnabled = tlsResult?.enabled ?? false
    tlsCertExpiry = tlsResult?.certExpiry
    backlightSettings = (try? await backlight) ?? BacklightSettings(maxBrightness: 100, dimAfter: 120, offAfter: 600)
    massStorageMode = (try? await storage) ?? "cdrom"
    edid = (try? await edidData) ?? ""
    updatePending = (try? await update) ?? false
    isLoading = false
  }

  private func saveBacklight() {
    let settings = backlightSettings
    Task { try? await session.manager.rpc.setBacklightSettings(settings) }
  }

  private func formatSeconds(_ seconds: Int) -> String {
    if seconds == 0 { return "Never" }
    if seconds < 60 { return "\(seconds)s" }
    return "\(seconds / 60)m"
  }
}

struct SSHKeyEditorView: View {
  @Binding var key: String
  let onSave: () -> Void

  var body: some View {
    NavigationStack {
      TextEditor(text: $key)
        .monospaced()
        .padding()
        .navigationTitle("SSH Public Key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { key = "" }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { onSave() }
          }
        }
    }
  }
}
