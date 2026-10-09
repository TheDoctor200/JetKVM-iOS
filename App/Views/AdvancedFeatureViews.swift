import SwiftUI

// MARK: - Virtual media

struct VirtualMediaView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @State private var url = ""
  @State private var mode = "CDROM"
  @State private var state: VirtualMediaState?
  @State private var storageFiles: [String] = []
  @State private var status: StatusMessage?
  @State private var isWorking = false

  var body: some View {
    Form {
      Section("Mounted image") {
        if let state {
          LabeledContent("Source", value: state.source)
          LabeledContent("Location", value: state.location)
          LabeledContent("Mode", value: state.mode)
          if state.size > 0 {
            LabeledContent(
              "Size",
              value: ByteCountFormatter.string(fromByteCount: state.size, countStyle: .file)
            )
          }
          Button("Unmount", systemImage: "eject", role: .destructive) {
            run { try await session.manager.rpc.unmountImage() }
          }
        } else {
          ContentUnavailableView(
            "Nothing mounted",
            systemImage: "opticaldisc",
            description: Text("Mount an ISO over HTTP or from the device's own storage.")
          )
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        TextField("https://example.com/installer.iso", text: $url)
          .keyboardType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Picker("Mode", selection: $mode) {
          Text("CD-ROM").tag("CDROM")
          Text("Disk").tag("Disk")
        }
        Button("Mount from URL", systemImage: "arrow.down.circle") {
          run { try await session.manager.rpc.mountWithHTTP(url: url, mode: mode) }
        }
        .disabled(!isValidURL || state != nil)
      } header: {
        Text("Mount over HTTP")
      } footer: {
        Text("The device streams the image directly, so the server must support range requests.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      if !storageFiles.isEmpty {
        Section("On-device storage") {
          ForEach(storageFiles, id: \.self) { filename in
            HStack {
              Label(filename, systemImage: "doc")
                .lineLimit(1)
              Spacer()
              Button("Mount") {
                run { try await session.manager.rpc.mountWithStorage(filename: filename, mode: mode) }
              }
              .buttonStyle(.bordered)
            }
            .swipeActions {
              Button("Delete", systemImage: "trash", role: .destructive) {
                run { try await session.manager.rpc.deleteStorageFile(filename) }
              }
            }
          }
        }
        .listRowBackground(theme.cardBackground(for: colorScheme))
      }
    }
    .disabled(isWorking)
    .statusMessage($status)
    .task { await refresh() }
    .refreshable { await refresh() }
  }

  private var isValidURL: Bool {
    guard let parsed = URL(string: url) else { return false }
    return parsed.scheme == "http" || parsed.scheme == "https"
  }

  private func refresh() async {
    state = try? await session.manager.rpc.getVirtualMediaState()
    storageFiles = (try? await session.manager.rpc.listStorageFiles()) ?? []
  }

  private func run(_ operation: @escaping () async throws -> Void) {
    Task {
      isWorking = true
      defer { isWorking = false }
      do {
        try await operation()
        status = .success("Done")
      } catch {
        status = .failure(error.localizedDescription)
      }
      await refresh()
    }
  }
}

// MARK: - Serial console

struct SerialConsoleView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @State private var settings = SerialSettings(baudRate: "115200", dataBits: "8", stopBits: "1", parity: "none")
  @State private var command = ""
  @State private var status: StatusMessage?

  private let baudRates = ["9600", "19200", "38400", "57600", "115200"]

  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          Text(session.terminalOutput.isEmpty ? "No serial output yet…" : session.terminalOutput)
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(
              session.terminalOutput.isEmpty
                ? AnyShapeStyle(.secondary)
                : AnyShapeStyle(Color.green)
            )
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .id("end")
        }
        .background(Color.black)
        .frame(minHeight: 140)
        .onChange(of: session.terminalOutput) { _, _ in
          withAnimation { proxy.scrollTo("end", anchor: .bottom) }
        }
      }

      HStack(spacing: 8) {
        TextField("Send to serial port…", text: $command)
          .textFieldStyle(.roundedBorder)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .onSubmit(send)
        Button("Send", systemImage: "arrow.up.circle.fill", action: send)
          .labelStyle(.iconOnly)
          .disabled(command.isEmpty)
      }
      .padding(12)

      Form {
        Section("Port settings") {
          Picker("Baud rate", selection: $settings.baudRate) {
            ForEach(baudRates, id: \.self) { Text($0).tag($0) }
          }
          Picker("Data bits", selection: $settings.dataBits) {
            Text("7").tag("7")
            Text("8").tag("8")
          }
          Picker("Stop bits", selection: $settings.stopBits) {
            Text("1").tag("1")
            Text("2").tag("2")
          }
          Picker("Parity", selection: $settings.parity) {
            Text("None").tag("none")
            Text("Even").tag("even")
            Text("Odd").tag("odd")
          }
          Button("Apply", systemImage: "checkmark.circle") {
            Task {
              do {
                try await session.manager.rpc.setSerialSettings(settings)
                status = .success("Serial settings applied")
              } catch {
                status = .failure(error.localizedDescription)
              }
            }
          }
        }
        .listRowBackground(theme.cardBackground(for: colorScheme))
      }
    }
    .statusMessage($status)
    .task {
      settings = (try? await session.manager.rpc.getSerialSettings()) ?? settings
    }
  }

  private func send() {
    guard !command.isEmpty else { return }
    session.manager.sendToTerminal(command + "\n")
    command = ""
  }
}

// MARK: - Network

struct NetworkManagementView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @State private var state: NetworkState?
  @State private var settings = NetworkSettings(
    hostname: "jetkvm", ipv4Mode: "dhcp", address: "", netmask: "", gateway: "", dns: []
  )
  @State private var showWarning = false
  @State private var status: StatusMessage?

  var body: some View {
    Form {
      Section("Current") {
        if let state {
          LabeledContent("Interface", value: state.interfaceName)
          LabeledContent("Hostname", value: state.hostname)
          LabeledContent("IPv4", value: state.ipv4Address)
          LabeledContent("MAC", value: state.macAddress)
          Label(
            state.online ? "Online" : "Offline",
            systemImage: state.online ? "checkmark.circle.fill" : "xmark.circle"
          )
          .foregroundStyle(state.online ? Color.green : Color.secondary)
        } else {
          LoaderCircleIcon().frame(width: 24, height: 24).foregroundStyle(.secondary)
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Configuration") {
        TextField("Hostname", text: $settings.hostname)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
        Picker("IPv4", selection: $settings.ipv4Mode) {
          Text("DHCP").tag("dhcp")
          Text("Static").tag("static")
        }
        if settings.ipv4Mode == "static" {
          TextField("Address", text: $settings.address).keyboardType(.decimalPad)
          TextField("Netmask", text: $settings.netmask).keyboardType(.decimalPad)
          TextField("Gateway", text: $settings.gateway).keyboardType(.decimalPad)
          TextField("DNS servers", text: dnsBinding)
            .keyboardType(.decimalPad)
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section {
        Button("Apply network settings", systemImage: "arrow.triangle.2.circlepath") {
          showWarning = true
        }
        Button("Renew DHCP lease", systemImage: "arrow.clockwise") {
          Task {
            try? await session.manager.rpc.renewDHCPLease()
            await refresh()
          }
        }
        .disabled(settings.ipv4Mode != "dhcp")
      } footer: {
        Text("Changing these settings can move the device to a different address and end this session.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .statusMessage($status)
    .task { await refresh() }
    .alert("Apply network changes?", isPresented: $showWarning) {
      Button("Cancel", role: .cancel) {}
      Button("Apply", role: .destructive) { apply() }
    } message: {
      Text("JetKVM may become unreachable at its current address.")
    }
  }

  private var dnsBinding: Binding<String> {
    Binding(
      get: { settings.dns.joined(separator: ", ") },
      set: {
        settings.dns = $0
          .split(separator: ",")
          .map { $0.trimmingCharacters(in: .whitespaces) }
          .filter { !$0.isEmpty }
      }
    )
  }

  private func refresh() async {
    state = try? await session.manager.rpc.getNetworkState()
    if let loaded = try? await session.manager.rpc.getNetworkSettings() {
      settings = loaded
    }
  }

  private func apply() {
    Task {
      do {
        try await session.manager.rpc.setNetworkSettings(settings)
        status = .success("Applied. The device may change address.")
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }
}

// MARK: - Macros

struct KeyboardMacro: Codable, Identifiable, Hashable {
  var id = UUID()
  var name: String
  var text: String
}

@Observable
final class MacroStore {
  var macros: [KeyboardMacro] = []
  private let key = "jetkvm_keyboard_macros"

  init() {
    if let data = UserDefaults.standard.data(forKey: key) {
      macros = (try? JSONDecoder().decode([KeyboardMacro].self, from: data)) ?? []
    }
  }

  func save(_ macro: KeyboardMacro) {
    if let index = macros.firstIndex(where: { $0.id == macro.id }) {
      macros[index] = macro
    } else {
      macros.append(macro)
    }
    persist()
  }

  func remove(_ macro: KeyboardMacro) {
    macros.removeAll { $0.id == macro.id }
    persist()
  }

  private func persist() {
    UserDefaults.standard.set(try? JSONEncoder().encode(macros), forKey: key)
  }
}

struct MacroView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @State private var store = MacroStore()
  @State private var name = ""
  @State private var text = ""
  @State private var status: StatusMessage?

  var body: some View {
    Form {
      Section("New macro") {
        TextField("Name", text: $name)
        TextField("Text to type", text: $text, axis: .vertical)
          .lineLimit(1...4)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
        Button("Save macro", systemImage: "plus.circle") {
          guard !name.isEmpty, !text.isEmpty else { return }
          store.save(KeyboardMacro(name: name, text: text))
          name = ""
          text = ""
        }
        .disabled(name.isEmpty || text.isEmpty)
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("Saved macros") {
        if store.macros.isEmpty {
          Text("No macros yet.")
            .foregroundStyle(.secondary)
        }
        ForEach(store.macros) { macro in
          Button {
            play(macro.text)
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(macro.name)
                Text(macro.text)
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              Spacer()
              Image(systemName: "play.fill")
                .foregroundStyle(.tint)
            }
          }
          .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { store.remove(macro) }
          }
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .statusMessage($status)
    .overlay(alignment: .bottom) {
      if !session.canSendInput {
        Text("Keyboard input becomes available once the device's HID channel is ready.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding()
      }
    }
  }

  private func play(_ text: String) {
    guard session.canSendInput else {
      status = .failure("The device is not accepting input yet.")
      return
    }
    Task { await KeyboardSender.type(text, using: session.manager) }
  }
}

// MARK: - Status message helper

enum StatusMessage: Equatable {
  case success(String)
  case failure(String)

  var text: String {
    switch self {
    case .success(let message), .failure(let message): return message
    }
  }

  var isFailure: Bool {
    if case .failure = self { return true }
    return false
  }
}

private struct StatusMessageModifier: ViewModifier {
  @Binding var message: StatusMessage?

  func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .bottom) {
        if let message {
          Label(message.text, systemImage: message.isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.footnote)
            .foregroundStyle(message.isFailure ? Color.red : Color.green)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task {
              try? await Task.sleep(for: .seconds(4))
              withAnimation { self.message = nil }
            }
        }
      }
      .animation(.smooth, value: message)
  }
}

extension View {
  /// Shows a transient success or failure line pinned under the content.
  func statusMessage(_ message: Binding<StatusMessage?>) -> some View {
    modifier(StatusMessageModifier(message: message))
  }
}
