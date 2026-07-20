import SwiftUI
import WebKit

enum AddDeviceTab: String, CaseIterable, Identifiable {
  case scan = "Scan"
  case manual = "Manual"
  case cloud = "Cloud"

  var id: String { rawValue }
  var systemImage: String {
    switch self {
    case .scan: return "wifi.router"
    case .manual: return "network"
    case .cloud: return "cloud"
    }
  }
}

struct AddDeviceView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.theme) private var theme
  let store: DeviceStore

  @State private var activeTab: AddDeviceTab = .scan
  @State private var scanner = MDNSScanner()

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
        case .scan: ScanTabView(scanner: scanner, store: store, dismiss: dismiss)
        case .manual: ManualTabView(store: store, dismiss: dismiss)
        case .cloud: CloudTabView(store: store, dismiss: dismiss)
        }
      }
      .navigationTitle("Add KVM Device")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
      .onAppear {
        if activeTab == .scan { scanner.startScan() }
      }
      .onDisappear { scanner.stopScan() }
      .onChange(of: activeTab) { _, tab in
        if tab == .scan { scanner.startScan() } else { scanner.stopScan() }
      }
    }
  }
}

// MARK: - Scan Tab

struct ScanTabView: View {
  @Bindable var scanner: MDNSScanner
  let store: DeviceStore
  let dismiss: DismissAction

  var body: some View {
    List {
      if scanner.isScanning {
        Section {
          HStack {
            ProgressView()
            Text("Scanning local network…")
              .foregroundStyle(.secondary)
          }
        }
      }

      if scanner.discoveredDevices.isEmpty && !scanner.isScanning {
        Section {
          ContentUnavailableView(
            "No Devices Found",
            systemImage: "wifi.router",
            description: Text("Make sure your JetKVM is on the same network.")
          )
        }
      } else {
        Section("Discovered Devices") {
          ForEach(scanner.discoveredDevices) { device in
            Button {
              store.add(device)
              dismiss()
            } label: {
              DeviceRowView(device: device, showType: false)
            }
            .foregroundStyle(.primary)
          }
        }
      }
    }
    .overlay(alignment: .bottom) {
      Button {
        scanner.stopScan()
        scanner.startScan()
      } label: {
        Label("Scan Again", systemImage: "arrow.clockwise")
      }
      .buttonStyle(.borderedProminent)
      .padding()
    }
  }
}

// MARK: - Manual Tab

struct ManualTabView: View {
  let store: DeviceStore
  let dismiss: DismissAction

  @State private var name = ""
  @State private var host = ""
  @State private var port = "80"
  @State private var connectionType: ConnectionType = .local

  private var canAdd: Bool { !name.isEmpty && !host.isEmpty }

  var body: some View {
    Form {
      Section("Device Info") {
        TextField("Name (e.g. Home Server)", text: $name)
        TextField("Host / IP Address", text: $host)
          .keyboardType(.URL)
          .autocorrectionDisabled()
          .autocapitalization(.none)
        TextField("Port", text: $port)
          .keyboardType(.numberPad)
      }

      Section("Connection Type") {
        Picker("Type", selection: $connectionType) {
          ForEach([ConnectionType.local, .tailscale]) { type in
            Label(type.displayName, systemImage: type.systemImage).tag(type)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      }

      if connectionType == .tailscale {
        Section {
          Text("Enter the Tailscale IP or hostname of your JetKVM device.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      Section {
        Button("Add Device") { addDevice() }
          .frame(maxWidth: .infinity)
          .disabled(!canAdd)
      }
    }
  }

  private func addDevice() {
    let device = KVMDevice(
      name: name,
      host: host,
      port: Int(port) ?? 80,
      connectionType: connectionType
    )
    store.add(device)
    dismiss()
  }
}

// MARK: - Cloud Tab

struct CloudTabView: View {
  let store: DeviceStore
  let dismiss: DismissAction

  @State private var isSignedIn = false
  @State private var cloudDevices: [CloudDevice] = []
  @State private var isLoading = false
  @State private var showWebLogin = false

  var body: some View {
    Group {
      if !isSignedIn {
        cloudSignInView
      } else {
        cloudDeviceListView
      }
    }
    .sheet(isPresented: $showWebLogin) {
      CloudLoginWebView(isSignedIn: $isSignedIn)
        .onDisappear {
          if isSignedIn { Task { await loadCloudDevices() } }
        }
    }
    .task {
      isSignedIn = checkCloudSession()
      if isSignedIn { await loadCloudDevices() }
    }
  }

  private var cloudSignInView: some View {
    VStack(spacing: 24) {
      Spacer()
      Image(systemName: "cloud")
        .font(.system(size: 64))
        .foregroundStyle(.secondary)
      VStack(spacing: 8) {
        Text("Sign in to JetKVM Cloud")
          .font(.headline)
        Text("Access your KVM devices from anywhere via the JetKVM cloud service.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
      Button("Sign in with Google") { showWebLogin = true }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
      Spacer()
    }
    .padding()
  }

  private var cloudDeviceListView: some View {
    List {
      if isLoading {
        ProgressView()
      } else if cloudDevices.isEmpty {
        ContentUnavailableView(
          "No Cloud Devices",
          systemImage: "cloud",
          description: Text("Register a JetKVM device at cloud.jetkvm.com to see it here.")
        )
      } else {
        ForEach(cloudDevices, id: \.id) { device in
          Button {
            addCloudDevice(device)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(device.name)
                .foregroundStyle(.primary)
              Text(device.id)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospaced()
            }
          }
        }
      }

      Section {
        Button("Sign Out", role: .destructive) {
          signOut()
        }
      }
    }
    .refreshable { await loadCloudDevices() }
  }

  private func checkCloudSession() -> Bool {
    HTTPCookieStorage.shared.cookies(for: URL(string: "https://cloud.jetkvm.com")!)?.isEmpty == false
  }

  private func loadCloudDevices() async {
    isLoading = true
    guard let url = URL(string: "https://cloud.jetkvm.com/api/devices") else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    if let cookies = HTTPCookieStorage.shared.cookies(for: url) {
      let headers = HTTPCookie.requestHeaderFields(with: cookies)
      for (key, value) in headers {
        request.setValue(value, forHTTPHeaderField: key)
      }
    }
    if let (data, _) = try? await URLSession.shared.data(for: request),
       let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      cloudDevices = json.compactMap { dict in
        guard let id = dict["id"] as? String,
              let name = (dict["name"] as? String) ?? (dict["hostname"] as? String) else { return nil }
        return CloudDevice(id: id, name: name)
      }
    }
    isLoading = false
  }

  private func addCloudDevice(_ device: CloudDevice) {
    let kvmDevice = KVMDevice(
      name: device.name,
      host: "cloud.jetkvm.com",
      port: 443,
      connectionType: .cloud,
      cloudDeviceId: device.id
    )
    store.add(kvmDevice)
    dismiss()
  }

  private func signOut() {
    let storage = HTTPCookieStorage.shared
    if let cookies = storage.cookies(for: URL(string: "https://cloud.jetkvm.com")!) {
      cookies.forEach { storage.deleteCookie($0) }
    }
    isSignedIn = false
    cloudDevices = []
  }
}

struct CloudDevice {
  let id: String
  let name: String
}

struct CloudLoginWebView: UIViewRepresentable {
  @Binding var isSignedIn: Bool

  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    let webView = WKWebView(frame: .zero, configuration: config)
    webView.navigationDelegate = context.coordinator
    if let url = URL(string: "https://cloud.jetkvm.com") {
      webView.load(URLRequest(url: url))
    }
    return webView
  }

  func updateUIView(_ uiView: WKWebView, context: Context) {}

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  class Coordinator: NSObject, WKNavigationDelegate {
    let parent: CloudLoginWebView

    init(_ parent: CloudLoginWebView) { self.parent = parent }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      // Detect successful login by checking for a known post-login URL or cookie
      guard let url = webView.url?.absoluteString else { return }
      if url.contains("cloud.jetkvm.com") && !url.contains("/login") && !url.contains("/auth") {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
          let sessionCookie = cookies.first { $0.domain.contains("jetkvm.com") && $0.name.contains("session") }
          if sessionCookie != nil {
            HTTPCookieStorage.shared.setCookies(cookies, for: URL(string: "https://cloud.jetkvm.com"), mainDocumentURL: nil)
            DispatchQueue.main.async { self.parent.isSignedIn = true }
          }
        }
      }
    }
  }
}

struct DeviceRowView: View {
  let device: KVMDevice
  var showType: Bool = true

  var body: some View {
    HStack {
      Image(systemName: "display")
        .font(.title2)
        .foregroundStyle(.tint)
        .frame(width: 40)

      VStack(alignment: .leading, spacing: 2) {
        Text(device.name)
          .font(.headline)
        Text(device.connectionType == .cloud ? "cloud.jetkvm.com" : "\(device.host):\(device.port)")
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
