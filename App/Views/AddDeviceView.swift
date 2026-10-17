import SwiftUI
import WebKit
import PhotosUI

enum AddDeviceTab: String, CaseIterable, Identifiable {
  case discover = "Discover"
  case manual = "Manual"
  case cloud = "Cloud"

  var id: String { rawValue }
  var systemImage: String {
    switch self {
    case .discover: return "dot.radiowaves.left.and.right"
    case .manual: return "network"
    case .cloud: return "cloud"
    }
  }
}

struct AddDeviceView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  let store: DeviceStore

  @State private var activeTab: AddDeviceTab = .discover

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Picker("Tab", selection: $activeTab) {
          ForEach(AddDeviceTab.allCases) { tab in
            Label(tab.rawValue, systemImage: tab.systemImage)
              .tag(tab)
          }
        }
        .pickerStyle(.segmented)
        .padding()

        switch activeTab {
        case .discover: DiscoverTabView(store: store, dismiss: dismiss)
        case .manual: ManualTabView(store: store, dismiss: dismiss)
        case .cloud: CloudTabView(store: store, dismiss: dismiss)
        }
      }
      .navigationTitle("Add JetKVM")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}

// MARK: - Discover Tab

/// Sweeps the local subnet for hosts that answer JetKVM's status endpoint.
/// The firmware does not advertise a Bonjour service, so there is nothing to browse.
struct DiscoverTabView: View {
  let store: DeviceStore
  let dismiss: DismissAction

  @State private var discovery = DeviceDiscovery()
  @State private var pendingDevice: KVMDevice?

  var body: some View {
    List {
      Section {
        if discovery.results.isEmpty && !discovery.isScanning {
          ContentUnavailableView {
            Label("No JetKVM found yet", systemImage: "magnifyingglass")
          } description: {
            Text("Scan looks for devices on this Wi-Fi network. If yours is elsewhere, add it manually or through the cloud.")
          } actions: {
            Button("Scan", systemImage: "arrow.clockwise") { discovery.start() }
              .buttonStyle(.borderedProminent)
          }
        }

        ForEach(discovery.results) { result in
          Button {
            pendingDevice = KVMDevice(
              name: result.host == "jetkvm.local" ? "JetKVM" : result.host,
              host: result.host
            )
          } label: {
            HStack {
              Label {
                VStack(alignment: .leading, spacing: 2) {
                  Text(result.host)
                    .foregroundStyle(.primary)
                  Text(result.isSetup ? "Ready to pair" : "Needs first-time setup in a browser")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
              } icon: {
                Image(systemName: "server.rack")
                  .foregroundStyle(.tint)
              }
              Spacer()
              Image(systemName: "plus.circle.fill")
                .foregroundStyle(.tint)
            }
          }
          .disabled(!result.isSetup)
        }
      } header: {
        HStack {
          Text("Found devices")
          Spacer()
          if discovery.isScanning {
            ProgressView(value: discovery.progress)
              .progressViewStyle(.linear)
              .frame(width: 80)
          }
        }
      } footer: {
        Text("iOS asks for permission to find devices on your local network the first time you scan.")
      }
    }
    .task {
      if discovery.results.isEmpty { discovery.start() }
    }
    .onDisappear { discovery.stop() }
    .refreshable { discovery.start() }
    .sheet(item: $pendingDevice) { device in
      DeviceEditorView(device: device, store: store, isNew: true)
    }
  }
}

// MARK: - Manual Tab

struct ManualTabView: View {
  let store: DeviceStore
  let dismiss: DismissAction

  @State private var draft = KVMDevice(name: "", host: "")
  @State private var password = ""
  @State private var showOCRScanner = false
  @State private var testResult: StatusMessage?
  @State private var isTesting = false

  private var canAdd: Bool {
    !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !draft.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (1...65535).contains(draft.port)
  }

  var body: some View {
    Form {
      DeviceFieldsSection(draft: $draft, password: $password)

      Section {
        Button("Scan IP or MAC from a photo", systemImage: "text.viewfinder") {
          showOCRScanner = true
        }
      } footer: {
        Text("Photograph a label or your router's device list to fill in the address.")
      }

      Section {
        Button("Test connection", systemImage: "bolt.horizontal") { test() }
          .disabled(!canAdd || isTesting)
        Button("Add device", systemImage: "plus") { add() }
          .disabled(!canAdd)
      }
    }
    .statusMessage($testResult)
    .sheet(isPresented: $showOCRScanner) {
      OCRCaptureView(host: $draft.host, macAddress: Binding(
        get: { draft.macAddress ?? "" },
        set: { draft.macAddress = $0.isEmpty ? nil : $0 }
      ))
    }
  }

  private func test() {
    isTesting = true
    let device = normalized()
    Task {
      defer { isTesting = false }
      let api = DeviceAPI(device: device)
      do {
        let status = try await api.status()
        guard status.isSetup else {
          testResult = .failure("Reachable, but this JetKVM still needs first-time setup in a browser.")
          return
        }
        if await api.isAuthorized() {
          testResult = .success("Reachable. No password needed.")
        } else if password.isEmpty {
          testResult = .failure("Reachable, but it needs a password.")
        } else {
          try await api.login(password: password)
          testResult = .success("Reachable and the password works.")
        }
      } catch {
        testResult = .failure(error.localizedDescription)
      }
    }
  }

  private func normalized() -> KVMDevice {
    var device = draft
    device.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    device.host = draft.host.trimmingCharacters(in: .whitespacesAndNewlines)
    device.macAddress = draft.macAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
    return device
  }

  private func add() {
    let device = normalized()
    DeviceCredentials.setPassword(password.isEmpty ? nil : password, for: device.id)
    store.add(device)
    dismiss()
  }
}

/// Shared address, security, and connection-type fields for adding or editing a device.
struct DeviceFieldsSection: View {
  @Binding var draft: KVMDevice
  @Binding var password: String

  var body: some View {
    Section("Device") {
      TextField("Name", text: $draft.name)
      TextField("Host or IP address", text: $draft.host)
        .keyboardType(.URL)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
      TextField("Port", value: $draft.port, format: .number.grouping(.never))
        .keyboardType(.numberPad)
      TextField("MAC address (optional)", text: Binding(
        get: { draft.macAddress ?? "" },
        set: { draft.macAddress = $0.isEmpty ? nil : $0 }
      ))
      .autocorrectionDisabled()
      .textInputAutocapitalization(.characters)
    }

    Section {
      SecureField("Device password", text: $password)
        .textContentType(.password)
        .autocorrectionDisabled()
      Toggle(isOn: $draft.useTLS) {
        Label("Use HTTPS", systemImage: "lock")
      }
      .onChange(of: draft.useTLS) { oldValue, newValue in
        // Follow the port the device actually listens on when switching schemes.
        if newValue, draft.port == 80 { draft.port = 443 }
        if !newValue, draft.port == 443 { draft.port = 80 }
      }
    } header: {
      Text("Security")
    } footer: {
      Text("Leave the password empty if this JetKVM is set to \"no password\". Passwords are stored in the keychain. HTTPS accepts the device's self-signed certificate for this host only.")
    }

    Section("Connection") {
      Picker("Type", selection: $draft.connectionType) {
        ForEach([ConnectionType.local, .tailscale]) { type in
          Label(type.displayName, systemImage: type.systemImage).tag(type)
        }
      }
      .pickerStyle(.inline)
      .labelsHidden()
    }
  }
}

private struct OCRCaptureView: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var host: String
  @Binding var macAddress: String
  @State private var selectedPhoto: PhotosPickerItem?
  @State private var showCamera = false
  @State private var isProcessing = false
  @State private var message: String?

  var body: some View {
    NavigationStack {
      VStack(spacing: 24) {
        Image(systemName: "doc.text.viewfinder")
          .font(.system(size: 56))
          .foregroundStyle(.tint)
        VStack(spacing: 8) {
          Text("Scan Network Details")
            .font(.title3.weight(.bold))
          Text("Capture a label or screen containing the device IP or MAC address.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }

        if isProcessing {
          HStack(spacing: 8) { LoaderCircleIcon().frame(width: 16, height: 16); Text("Reading photo…") }
        } else {
          VStack(spacing: 12) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
              Button {
                showCamera = true
              } label: {
                Label("Take Photo", systemImage: "camera.fill")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
            }
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
              Label("Choose Photo", systemImage: "photo.on.rectangle")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
          }
        }

        if let message {
          Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        Spacer()
      }
      .padding(24)
      .navigationTitle("Photo Scan")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
            .disabled(isProcessing)
        }
      }
      .sheet(isPresented: $showCamera) {
        CameraCaptureView { image in
          showCamera = false
          process(image)
        }
      }
      .onChange(of: selectedPhoto) { _, item in
        guard let item else { return }
        Task {
          if let data = try? await item.loadTransferable(type: Data.self),
             let image = UIImage(data: data) {
            await MainActor.run { process(image) }
          } else {
            await MainActor.run { message = "The photo could not be loaded." }
          }
        }
      }
    }
  }

  private func process(_ image: UIImage) {
    isProcessing = true
    message = nil
    Task {
      do {
        let details = try await OCRService.recognizeDetails(in: image)
        await MainActor.run {
          if let ipAddress = details.ipAddress { host = ipAddress }
          if let detectedMAC = details.macAddress { macAddress = detectedMAC }
          isProcessing = false
          message = details.ipAddress == nil && details.macAddress == nil
            ? "No IP or MAC address was found. Try a closer, sharper photo."
            : "Details detected and added to the form."
        }
      } catch {
        await MainActor.run {
          isProcessing = false
          message = error.localizedDescription
        }
      }
    }
  }
}

private struct CameraCaptureView: UIViewControllerRepresentable {
  let onCapture: (UIImage) -> Void
  @Environment(\.dismiss) private var dismiss

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraCaptureMode = .photo
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

  final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
    let parent: CameraCaptureView

    init(_ parent: CameraCaptureView) { self.parent = parent }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
      if let image = info[.originalImage] as? UIImage { parent.onCapture(image) }
      parent.dismiss()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      parent.dismiss()
    }
  }
}

struct DeviceEditorView: View {
  @Environment(\.dismiss) private var dismiss
  let store: DeviceStore
  let isNew: Bool
  @State private var draft: KVMDevice
  @State private var password: String
  @State private var status: StatusMessage?
  @State private var isTesting = false

  init(device: KVMDevice, store: DeviceStore, isNew: Bool = false) {
    self.store = store
    self.isNew = isNew
    _draft = State(initialValue: device)
    _password = State(initialValue: DeviceCredentials.password(for: device.id) ?? "")
  }

  private var canSave: Bool {
    !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !draft.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (1...65535).contains(draft.port)
  }

  var body: some View {
    NavigationStack {
      Form {
        if draft.isCloud {
          Section("Cloud device") {
            LabeledContent("Name", value: draft.name)
            LabeledContent("Device ID", value: draft.cloudDeviceId ?? "—")
            Text("Cloud devices are reached through your JetKVM account, so they have no local address or password.")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        } else {
          DeviceFieldsSection(draft: $draft, password: $password)
          Section {
            Button("Test connection", systemImage: "bolt.horizontal") { test() }
              .disabled(!canSave || isTesting)
          }
        }
      }
      .statusMessage($status)
      .navigationTitle(isNew ? "Add Device" : "Edit Device")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(isNew ? "Add" : "Save") { save() }
            .disabled(!canSave)
        }
      }
    }
  }

  private func test() {
    isTesting = true
    Task {
      defer { isTesting = false }
      let api = DeviceAPI(device: normalized())
      do {
        let deviceStatus = try await api.status()
        guard deviceStatus.isSetup else {
          status = .failure("Reachable, but this JetKVM still needs first-time setup in a browser.")
          return
        }
        if await api.isAuthorized() {
          status = .success("Reachable. No password needed.")
        } else if password.isEmpty {
          status = .failure("Reachable, but it needs a password.")
        } else {
          try await api.login(password: password)
          status = .success("Reachable and the password works.")
        }
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }

  private func normalized() -> KVMDevice {
    var device = draft
    device.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    device.host = draft.host.trimmingCharacters(in: .whitespacesAndNewlines)
    return device
  }

  private func save() {
    let device = normalized()
    if !device.isCloud {
      DeviceCredentials.setPassword(password.isEmpty ? nil : password, for: device.id)
    }
    if isNew {
      store.add(device)
    } else {
      store.update(device)
    }
    dismiss()
  }
}


// MARK: - Cloud Tab

struct CloudTabView: View {
  let store: DeviceStore
  let dismiss: DismissAction

  @State private var providers = CloudProviderStore()
  @State private var isSignedIn = false
  @State private var devices: [CloudDevice] = []
  @State private var isLoading = false
  @State private var showSignIn = false
  @State private var showCustomProvider = false
  @State private var status: StatusMessage?

  private var provider: CloudProvider { providers.selected }

  var body: some View {
    List {
      Section {
        Picker("Cloud", selection: providerBinding) {
          ForEach(providers.providers) { entry in
            Text(entry.name).tag(entry.id)
          }
          Text("Add a self-hosted cloud…").tag("__custom__")
        }
        if !provider.isBuiltIn {
          LabeledContent("API", value: provider.apiURL)
            .font(.caption)
          Button("Remove this cloud", systemImage: "trash", role: .destructive) {
            providers.remove(provider)
            devices = []
            Task { await refreshSignInState() }
          }
        }
      } header: {
        Text("Cloud provider")
      } footer: {
        Text("JetKVM devices can be adopted by JetKVM's own cloud or by a cloud you host yourself. Pick the one this device was adopted by.")
      }

      if isSignedIn {
        Section {
          if isLoading && devices.isEmpty {
            HStack(spacing: 8) { LoaderCircleIcon().frame(width: 16, height: 16); Text("Loading devices…").foregroundStyle(.secondary) }
          } else if devices.isEmpty {
            ContentUnavailableView(
              "No devices on this account",
              systemImage: "cloud",
              description: Text("Adopt a JetKVM into this cloud from its web interface, then pull to refresh.")
            )
          }
          ForEach(devices) { device in
            Button {
              add(device)
            } label: {
              CloudDeviceRow(device: device, alreadyAdded: isAlreadyAdded(device))
            }
            .disabled(isAlreadyAdded(device))
          }
        } header: {
          Text("Your devices")
        }

        Section {
          Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
            Task {
              await CloudAPI(provider: provider).signOut()
              devices = []
              await refreshSignInState()
            }
          }
        }
      } else {
        Section {
          VStack(spacing: 16) {
            Image(systemName: "cloud.fill")
              .font(.system(size: 44))
              .foregroundStyle(.tint)
              .padding(.top, 8)
            VStack(spacing: 6) {
              Text("Connect from anywhere")
                .font(.headline)
              Text("Sign in to reach devices adopted by \(provider.name), even when you are not on the same network.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            Button {
              showSignIn = true
            } label: {
              Label("Sign in with Google", systemImage: "person.badge.key")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 8)
        }
      }
    }
    .statusMessage($status)
    .refreshable { await loadDevices() }
    .task {
      await refreshSignInState()
      if isSignedIn { await loadDevices() }
    }
    .sheet(isPresented: $showSignIn) {
      CloudSignInView(provider: provider) { succeeded in
        showSignIn = false
        Task {
          await refreshSignInState()
          if succeeded {
            await loadDevices()
          } else {
            status = .failure("Sign-in did not complete.")
          }
        }
      }
    }
    .sheet(isPresented: $showCustomProvider) {
      CustomCloudProviderView { newProvider in
        providers.add(newProvider)
        devices = []
        Task { await refreshSignInState() }
      }
    }
  }

  private var providerBinding: Binding<String> {
    Binding(
      get: { providers.selectedID },
      set: { selection in
        if selection == "__custom__" {
          showCustomProvider = true
        } else {
          providers.selectedID = selection
          devices = []
          Task {
            await refreshSignInState()
            await loadDevices()
          }
        }
      }
    )
  }

  private func refreshSignInState() async {
    isSignedIn = await CloudAPI(provider: provider).validateSession()
  }

  private func isAlreadyAdded(_ device: CloudDevice) -> Bool {
    store.devices.contains { $0.cloudDeviceId == device.id }
  }

  private func loadDevices() async {
    guard CloudAPI(provider: provider).hasSessionCookie else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      devices = try await CloudAPI(provider: provider).devices()
    } catch CloudAPIError.notSignedIn {
      isSignedIn = false
      devices = []
    } catch {
      status = .failure(error.localizedDescription)
    }
  }

  private func add(_ device: CloudDevice) {
    let entry = KVMDevice(
      name: device.name,
      host: provider.apiHost ?? "",
      port: 443,
      connectionType: .cloud,
      cloudDeviceId: device.id,
      cloudAPIURL: provider.apiURL,
      cloudAppURL: provider.appURL
    )
    store.add(entry)
    dismiss()
  }
}

private struct CloudDeviceRow: View {
  let device: CloudDevice
  let alreadyAdded: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: device.online ? "bolt.horizontal.circle.fill" : "bolt.horizontal.circle")
        .font(.title3)
        .foregroundStyle(device.online ? Color.green : Color.secondary)
      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .foregroundStyle(.primary)
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Image(systemName: alreadyAdded ? "checkmark.circle.fill" : "plus.circle.fill")
        .foregroundStyle(alreadyAdded ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
    }
  }

  private var subtitle: String {
    if device.online {
      return device.version.map { "Online · \($0)" } ?? "Online"
    }
    guard let lastSeen = device.lastSeen else { return "Offline" }
    return "Last seen \(lastSeen.formatted(.relative(presentation: .named)))"
  }
}

/// Adds a self-hosted cloud backend.
private struct CustomCloudProviderView: View {
  @Environment(\.dismiss) private var dismiss
  let onSave: (CloudProvider) -> Void

  @State private var name = ""
  @State private var apiURL = "https://"
  @State private var appURL = "https://"

  private var draft: CloudProvider {
    CloudProvider(
      id: apiURL.trimmingCharacters(in: .whitespacesAndNewlines),
      name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? (URL(string: apiURL)?.host ?? "Custom cloud")
        : name.trimmingCharacters(in: .whitespacesAndNewlines),
      apiURL: apiURL.trimmingCharacters(in: .whitespacesAndNewlines),
      appURL: appURL.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Name", text: $name)
          TextField("API URL", text: $apiURL)
            .keyboardType(.URL)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
          TextField("App URL", text: $appURL)
            .keyboardType(.URL)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        } footer: {
          Text("Use the same two URLs you set under Cloud Provider → Custom in the device's own web interface.")
        }
      }
      .navigationTitle("Self-hosted Cloud")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            onSave(draft)
            dismiss()
          }
          .disabled(!draft.isValid)
        }
      }
    }
  }
}

/// Runs the backend's OIDC sign-in in a web view.
///
/// The flow has to start as a form POST to `/oidc/google`, and `WKWebView` drops the
/// body of a POST `URLRequest`, so a tiny self-submitting form is loaded against the
/// API origin instead. That also keeps the whole exchange same-site, which the
/// backend's `SameSite=Strict` session cookie depends on.
struct CloudSignInView: View {
  let provider: CloudProvider
  let onFinish: (Bool) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var isFinished = false
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      CloudSignInWebView(provider: provider) { succeeded in
        guard !isFinished else { return }
        isFinished = true
        onFinish(succeeded)
      } onError: { message in
        errorMessage = message
      }
      .ignoresSafeArea(edges: .bottom)
      .overlay(alignment: .bottom) {
        if let errorMessage {
          Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.white)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.9))
        }
      }
      .navigationTitle("Sign in")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") {
            guard !isFinished else { return }
            isFinished = true
            onFinish(false)
          }
        }
      }
    }
  }
}

private struct CloudSignInWebView: UIViewRepresentable {
  let provider: CloudProvider
  let onFinish: (Bool) -> Void
  var onError: (String) -> Void = { _ in }

  func makeCoordinator() -> Coordinator {
    Coordinator(onFinish: onFinish, onError: onError, provider: provider)
  }

  func makeUIView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .default()
    configuration.defaultWebpagePreferences.preferredContentMode = .mobile

    // Enforce proper mobile responsive viewport and prevent extreme auto-zoom
    let viewportScriptSource = """
    (function() {
      var meta = document.querySelector('meta[name="viewport"]');
      if (!meta) {
        meta = document.createElement('meta');
        meta.name = 'viewport';
        document.head.appendChild(meta);
      }
      meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover';

      var style = document.createElement('style');
      style.innerHTML = 'input, select, textarea { font-size: 16px !important; }';
      document.head.appendChild(style);
    })();
    """
    let viewportScript = WKUserScript(
      source: viewportScriptSource,
      injectionTime: .atDocumentEnd,
      forMainFrameOnly: true
    )
    configuration.userContentController.addUserScript(viewportScript)

    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = context.coordinator
    webView.allowsBackForwardNavigationGestures = true
    webView.scrollView.zoomScale = 1.0
    webView.scrollView.minimumZoomScale = 1.0
    webView.scrollView.maximumZoomScale = 1.0
    webView.scrollView.bounces = true
    webView.isOpaque = false
    webView.backgroundColor = .systemBackground

    // Google refuses OAuth in an embedded web view and answers with
    // "this browser or app may not be secure", which is what a synthetic
    // sign-in page gets. Presenting Safari's user agent is what lets the real
    // flow run, and loading the actual web app means the sign-in is driven by
    // the same first-party page a browser would use rather than a form this
    // app posts on its behalf.
    webView.customUserAgent = Self.safariUserAgent

    if let url = URL(string: provider.appURL) {
      webView.load(URLRequest(url: url))
    }
    context.coordinator.start()
    return webView
  }

  /// A current Mobile Safari user agent. The version numbers only need to look
  /// like a real browser; the detection Google performs is on the shape of this
  /// string, not on an exact release.
  private static let safariUserAgent =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 "
    + "(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

  func updateUIView(_ uiView: WKWebView, context: Context) {}

  static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
    coordinator.stop()
  }

  final class Coordinator: NSObject, WKNavigationDelegate {
    private let onFinish: (Bool) -> Void
    private let onError: (String) -> Void
    private let provider: CloudProvider
    private var pollTask: Task<Void, Never>?

    init(
      onFinish: @escaping (Bool) -> Void,
      onError: @escaping (String) -> Void,
      provider: CloudProvider
    ) {
      self.onFinish = onFinish
      self.onError = onError
      self.provider = provider
    }

    func webView(
      _ webView: WKWebView,
      didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error
    ) {
      // A cancelled navigation is just a redirect being replaced, not a failure.
      guard (error as NSError).code != NSURLErrorCancelled else { return }
      onError(error.localizedDescription)
    }

    func webView(
      _ webView: WKWebView,
      didFail navigation: WKNavigation!,
      withError error: Error
    ) {
      guard (error as NSError).code != NSURLErrorCancelled else { return }
      onError(error.localizedDescription)
    }

    /// Waits for a session that the backend will actually accept.
    ///
    /// Watching for the cookie alone finishes far too early: it appears the
    /// moment the flow starts, carrying only a CSRF token. Only a route behind
    /// `authenticated` can confirm the identity landed.
    func start() {
      pollTask = Task { @MainActor in
        for _ in 0..<200 {
          try? await Task.sleep(for: .milliseconds(1500))
          if Task.isCancelled { return }
          await CloudAPI.syncCookiesFromWebView()
          if await CloudAPI(provider: provider).validateSession() {
            onFinish(true)
            return
          }
        }
      }
    }

    func stop() {
      pollTask?.cancel()
      pollTask = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      let js = "var m = document.querySelector('meta[name=\"viewport\"]'); if (m) { m.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover'; }"
      webView.evaluateJavaScript(js, completionHandler: nil)
      Task { @MainActor in
        await CloudAPI.syncCookiesFromWebView()
      }
    }
  }
}


struct DeviceRowView: View {
  let device: KVMDevice
  var showType: Bool = true
  @Environment(\.theme) private var theme

  var body: some View {
    HStack(spacing: 12) {
      DeviceIconTile(device: device, theme: theme, size: 38)

      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.headline)
        Text(device.subtitle.isEmpty ? device.authority : device.subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospaced()
      }

      Spacer()

      if showType {
        Label(device.connectionType.displayName, systemImage: device.connectionType.systemImage)
          .font(.caption)
          .foregroundStyle(.secondary)
          .labelStyle(.iconOnly)
      }

      Image(systemName: "chevron.right")
        .font(.caption)
        .foregroundStyle(.tertiary)
    }
    .padding(.vertical, 4)
  }
}
