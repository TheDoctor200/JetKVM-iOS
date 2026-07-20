import SwiftUI

struct ContentView: View {
  @State private var store = DeviceStore()
  @State private var showAddDevice = false
  @State private var activeSession: KVMSession?
  @State private var navigateToSession = false

  var body: some View {
    NavigationStack {
      ScrollView {
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
          if store.devices.isEmpty {
            emptyState
          } else {
            deviceSections
          }
        }
      }
      .navigationTitle("JetKVM")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("Add Device", systemImage: "plus") {
            showAddDevice = true
          }
        }
      }
      .navigationDestination(isPresented: $navigateToSession) {
        if let session = activeSession {
          KVMSessionView(session: session)
        }
      }
    }
    .sheet(isPresented: $showAddDevice) {
      AddDeviceView(store: store)
    }
  }

  // MARK: - Subviews

  private var emptyState: some View {
    VStack(spacing: 20) {
      Spacer(minLength: 80)
      Image(systemName: "display")
        .font(.system(size: 72))
        .foregroundStyle(.secondary)

      VStack(spacing: 8) {
        Text("No KVM Devices")
          .font(.title2.weight(.semibold))
        Text("Add a local device by scanning your network, or connect via JetKVM Cloud.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.horizontal)
      }

      Button("Add Device", systemImage: "plus") {
        showAddDevice = true
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
    }
    .padding()
    .frame(maxWidth: .infinity)
  }

  @ViewBuilder
  private var deviceSections: some View {
    if !store.localDevices.isEmpty {
      DeviceSectionView(
        title: "Local",
        systemImage: "wifi",
        devices: store.localDevices,
        store: store,
        onSelect: startSession
      )
    }

    if !store.cloudDevices.isEmpty {
      DeviceSectionView(
        title: "Cloud",
        systemImage: "cloud",
        devices: store.cloudDevices,
        store: store,
        onSelect: startSession
      )
    }

    if !store.tailscaleDevices.isEmpty {
      DeviceSectionView(
        title: "Tailscale",
        systemImage: "network.badge.shield.half.filled",
        devices: store.tailscaleDevices,
        store: store,
        onSelect: startSession
      )
    }
  }

  private func startSession(device: KVMDevice) {
    activeSession = KVMSession(device: device)
    navigateToSession = true
  }
}

struct DeviceSectionView: View {
  let title: String
  let systemImage: String
  let devices: [KVMDevice]
  let store: DeviceStore
  let onSelect: (KVMDevice) -> Void

  var body: some View {
    Section {
      VStack(spacing: 1) {
        ForEach(devices) { device in
          Button {
            onSelect(device)
          } label: {
            DeviceRowView(device: device, showType: false)
              .padding(.horizontal, 20)
              .padding(.vertical, 12)
              .frame(maxWidth: .infinity)
              .background(Color(uiColor: .secondarySystemGroupedBackground))
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) {
              store.remove(device)
            }
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .padding(.horizontal, 16)
      .padding(.bottom, 8)
    } header: {
      HStack(spacing: 6) {
        Image(systemName: systemImage)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
        Text(title.uppercased())
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
        Spacer()
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 8)
      .background(Color(uiColor: .systemGroupedBackground))
    }
  }
}
