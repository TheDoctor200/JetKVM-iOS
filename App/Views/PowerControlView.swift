import SwiftUI

struct PowerControlView: View {
  let session: KVMSession
  @Environment(\.theme) private var theme
  @Environment(\.colorScheme) private var colorScheme
  @State private var atxState: ATXState?
  @State private var dcState: DCPowerState?
  @State private var wolDevices: [WakeOnLanDevice] = []
  @State private var confirmAction: ATXAction?
  @State private var status: StatusMessage?
  @State private var isLoading = true

  var body: some View {
    Form {
      Section {
        if let atxState {
          LabeledContent("Power LED") {
            Label(
              atxState.power ? "On" : "Off",
              systemImage: atxState.power ? "circle.fill" : "circle"
            )
            .symbolEffect(.pulse, isActive: atxState.power)
            .foregroundStyle(atxState.power ? Color.green : Color.secondary)
            .labelStyle(.titleAndIcon)
          }
          LabeledContent("Drive activity") {
            Image(systemName: atxState.hdd ? "circle.fill" : "circle")
              .foregroundStyle(atxState.hdd ? Color.orange : Color.secondary)
              .accessibilityLabel(atxState.hdd ? "Active" : "Idle")
          }
        } else if isLoading {
          LoaderCircleIcon().frame(width: 24, height: 24).foregroundStyle(.secondary)
        } else {
          Text("The ATX extension is not connected.")
            .foregroundStyle(.secondary)
        }

        Button("Press power button", systemImage: "power") {
          confirmAction = .powerShort
        }
        Button("Hold power button", systemImage: "power.dotted", role: .destructive) {
          confirmAction = .powerLong
        }
        Button("Reset", systemImage: "arrow.clockwise.circle", role: .destructive) {
          confirmAction = .reset
        }
      } header: {
        Text("ATX control")
      } footer: {
        Text("These require the JetKVM ATX or DC power extension wired to the computer.")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      if let dcState {
        Section("DC power") {
          Toggle(isOn: dcBinding) {
            Label("Output enabled", systemImage: "bolt.fill").symbolEffect(.bounce, value: dcBinding.wrappedValue)
          }
          if dcState.voltage > 0 {
            LabeledContent("Voltage", value: String(format: "%.1f V", dcState.voltage))
            LabeledContent("Current", value: String(format: "%.2f A", dcState.current))
            LabeledContent("Power", value: String(format: "%.1f W", dcState.power))
          }
        }
        .listRowBackground(theme.cardBackground(for: colorScheme))
      }

      Section {
        if wolDevices.isEmpty {
          Text("No Wake-on-LAN devices are saved on this JetKVM.")
            .foregroundStyle(.secondary)
        }
        ForEach(wolDevices) { device in
          Button {
            wake(device)
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                  .foregroundStyle(.primary)
                Text(device.macAddress)
                  .font(.caption.monospaced())
                  .foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: "sunrise.fill")
                .foregroundStyle(.tint)
            }
          }
        }
        if let mac = session.device.macAddress, !mac.isEmpty {
          Button("Wake \(session.device.name)", systemImage: "sunrise") {
            wake(WakeOnLanDevice(name: session.device.name, macAddress: mac))
          }
        }
      } header: {
        Text("Wake on LAN")
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))

      Section("JetKVM device") {
        Button("Reboot JetKVM", systemImage: "arrow.triangle.2.circlepath", role: .destructive) {
          Task {
            do {
              try await session.manager.rpc.reboot()
              status = .success("Reboot requested. The session will drop.")
            } catch {
              status = .failure(error.localizedDescription)
            }
          }
        }
      }
      .listRowBackground(theme.cardBackground(for: colorScheme))
    }
    .statusMessage($status)
    .task { await load() }
    .refreshable { await load() }
    .alert("Confirm", isPresented: confirmBinding) {
      Button("Cancel", role: .cancel) { confirmAction = nil }
      Button("Confirm", role: .destructive) {
        if let action = confirmAction { execute(action) }
        confirmAction = nil
      }
    } message: {
      Text(confirmAction.map(message(for:)) ?? "")
    }
  }

  private var confirmBinding: Binding<Bool> {
    Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } })
  }

  private var dcBinding: Binding<Bool> {
    Binding(
      get: { dcState?.isOn ?? false },
      set: { isOn in
        Task {
          do {
            try await session.manager.rpc.setDCPowerState(isOn)
            await load()
          } catch {
            status = .failure(error.localizedDescription)
          }
        }
      }
    )
  }

  private func message(for action: ATXAction) -> String {
    switch action {
    case .powerShort: return "Send a short power-button press to the connected computer?"
    case .powerLong: return "Hold the power button to force the computer off?"
    case .reset: return "Send a hardware reset to the connected computer?"
    }
  }

  private func load() async {
    isLoading = true
    defer { isLoading = false }
    atxState = try? await session.manager.rpc.getATXState()
    dcState = try? await session.manager.rpc.getDCPowerState()
    wolDevices = (try? await session.manager.rpc.getWakeOnLanDevices()) ?? []
  }

  private func execute(_ action: ATXAction) {
    Task {
      do {
        try await session.manager.rpc.setATXPowerAction(action)
        status = .success("Sent")
        await load()
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }

  private func wake(_ device: WakeOnLanDevice) {
    Task {
      do {
        try await session.manager.rpc.wakeOnLan(macAddress: device.macAddress)
        status = .success("Magic packet sent to \(device.name).")
      } catch {
        status = .failure(error.localizedDescription)
      }
    }
  }
}
