import WidgetKit
import SwiftUI
import ActivityKit

@main
struct JetKVMWidgetBundle: WidgetBundle {
  var body: some Widget {
    KVMConnectionLiveActivity()
  }
}

struct KVMConnectionLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: KVMConnectionAttributes.self) { context in
      LockScreenActivityView(context: context)
        .containerBackground(.fill.tertiary, for: .widget)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label {
            Text(context.attributes.deviceName)
              .font(.headline)
              .lineLimit(1)
          } icon: {
            Image(systemName: "display")
              .foregroundStyle(.tint)
              .symbolEffect(.pulse, isActive: context.state.isConnected)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
              Circle()
                .fill(context.state.isConnected ? Color.green : Color.red)
                .frame(width: 8, height: 8)
              Text(context.state.isConnected ? "Connected" : "Disconnected")
                .font(.caption)
            }
            if context.state.isConnected && context.state.latencyMs > 0 {
              Text("\(context.state.latencyMs) ms")
                .contentTransition(.numericText())
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            Label(context.state.connectionTypeName, systemImage: connectionIcon(context.state.connectionTypeName))
              .font(.caption)
              .foregroundStyle(.secondary)
            Spacer()
            Text(context.state.statusMessage)
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      } compactLeading: {
        Image(systemName: "display")
          .foregroundStyle(.tint)
              .symbolEffect(.pulse, isActive: context.state.isConnected)
      } compactTrailing: {
        HStack(spacing: 4) {
          Circle()
            .fill(context.state.isConnected ? Color.green : Color.red)
            .frame(width: 6, height: 6)
          if context.state.latencyMs > 0 {
            Text("\(context.state.latencyMs)ms")
              .contentTransition(.numericText())
              .font(.caption2)
          }
        }
      } minimal: {
        Image(systemName: context.state.isConnected ? "display" : "display.slash")
          .foregroundStyle(context.state.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
      }
      .widgetURL(URL(string: "jetkvm://session/\(context.attributes.deviceId)"))
      .keylineTint(context.state.isConnected ? .green : .red)
    }
  }

  private func connectionIcon(_ type: String) -> String {
    switch type.lowercased() {
    case "local": return "wifi"
    case "cloud": return "cloud"
    case "tailscale": return "network.badge.shield.half.filled"
    default: return "network"
    }
  }
}

struct LockScreenActivityView: View {
  let context: ActivityViewContext<KVMConnectionAttributes>

  var body: some View {
    HStack(spacing: 16) {
      Image(systemName: "display")
        .font(.title)
        .foregroundStyle(context.state.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .symbolEffect(.pulse, isActive: context.state.isConnected)

      VStack(alignment: .leading, spacing: 4) {
        Text(context.attributes.deviceName)
          .font(.headline)
          .lineLimit(1)
        Text(context.state.statusMessage)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .contentTransition(.opacity)
      }

      Spacer()

      VStack(alignment: .trailing, spacing: 4) {
        HStack(spacing: 6) {
          Circle()
            .fill(context.state.isConnected ? Color.green : Color.red)
            .frame(width: 10, height: 10)
            .shadow(color: context.state.isConnected ? .green.opacity(0.6) : .clear, radius: 4)
          Text(context.state.isConnected ? "Live" : "Off")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(context.state.isConnected ? .green : .secondary)
        }
        if context.state.isConnected && context.state.latencyMs > 0 {
          Text("\(context.state.latencyMs) ms")
                .contentTransition(.numericText())
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 14)
    .widgetGlassEffect()
  }
}


extension View {
  @ViewBuilder
  func widgetGlassEffect() -> some View {
    if #available(iOS 26.0, *) {
      self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    } else {
      self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
  }
}
