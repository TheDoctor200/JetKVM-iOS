import SwiftUI

struct PowerControlView: View {
  let session: KVMSession
  @State private var atxState: ATXState?
  @State private var dcPowerEnabled = false
  @State private var wolDevices: [WakeOnLanDevice] = []
  @State private var isLoading = false
  @State private var error: String?
  @State private var showConfirm: ATXAction?

  var body: some View {
    List {
      Section("ATX Power Control") {
        if let state = atxState {
          HStack {
            Label("Power", systemImage: "power")
            Spacer()
            Circle()
              .fill(state.power ? Color.green : Color.red)
              .frame(width: 10, height: 10)
            Text(state.power ? "On" : "Off")
              .foregroundStyle(.secondary)
          }

          HStack {
            Label("HDD Activity", systemImage: "internaldrive")
            Spacer()
            Circle()
              .fill(state.hdd ? Color.orange : Color.secondary.opacity(0.3))
              .frame(width: 10, height: 10)
          }
        }

        Button {
          showConfirm = .powerShort
        } label: {
          Label("Power (Short Press)", systemImage: "power.circle")
        }

        Button(role: .destructive) {
          showConfirm = .powerLong
        } label: {
          Label("Force Power Off (Long Press)", systemImage: "power.circle.fill")
        }

        Button(role: .destructive) {
          showConfirm = .reset
        } label: {
          Label("Reset", systemImage: "restart.circle")
        }
      }

      Section("DC Power") {
        Toggle(isOn: $dcPowerEnabled) {
          Label("DC Power", systemImage: "bolt.circle")
        }
        .onChange(of: dcPowerEnabled) { _, enabled in
          Task { try? await session.manager.rpc.setDCPowerState(enabled) }
        }
      }

      if !wolDevices.isEmpty {
        Section("Wake on LAN") {
          ForEach(wolDevices) { device in
            Button {
              sendWOL(device)
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(device.name).foregroundStyle(.primary)
                Text(device.macAddress)
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .monospaced()
              }
            }
          }
        }
      }

      Section("Device") {
        Button(role: .destructive) {
          Task { try? await session.manager.rpc.reboot() }
        } label: {
          Label("Reboot KVM Device", systemImage: "restart")
        }
      }
    }
    .navigationTitle("Power Control")
    .navigationBarTitleDisplayMode(.inline)
    .task { await loadState() }
    .refreshable { await loadState() }
    .alert("Confirm Action", isPresented: .constant(showConfirm != nil)) {
      Button("Cancel", role: .cancel) { showConfirm = nil }
      Button("Confirm", role: .destructive) {
        if let action = showConfirm {
          executeATX(action)
        }
        showConfirm = nil
      }
    } message: {
      if let action = showConfirm {
        Text(confirmMessage(for: action))
      }
    }
  }

  private func confirmMessage(for action: ATXAction) -> String {
    switch action {
    case .powerShort: return "Send a short power button press to the connected computer?"
    case .powerLong: return "Hold the power button to force shutdown the connected computer?"
    case .reset: return "Send a reset signal to the connected computer?"
    }
  }

  private func loadState() async {
    isLoading = true
    atxState = try? await session.manager.rpc.getATXState()
    dcPowerEnabled = (try? await session.manager.rpc.getDCPowerState()) ?? false
    wolDevices = (try? await session.manager.rpc.getWakeOnLanDevices()) ?? []
    isLoading = false
  }

  private func executeATX(_ action: ATXAction) {
    Task { try? await session.manager.rpc.setATXPowerAction(action) }
  }

  private func sendWOL(_ device: WakeOnLanDevice) {
    // WOL is triggered via ATX/network—shown as user feedback
  }
}
