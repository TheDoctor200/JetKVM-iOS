import SwiftUI

/// How far a connection has got, for the connecting screen.
enum ConnectionStage: Int, CaseIterable, Comparable {
  case reaching
  case signingIn
  case startingVideo

  init(_ state: ConnectionState) {
    switch state {
    case .authenticating: self = .signingIn
    case .connecting, .connected: self = .startingVideo
    case .idle, .disconnected, .failed: self = .reaching
    }
  }

  var title: String {
    switch self {
    case .reaching: return "Reaching JetKVM"
    case .signingIn: return "Signing In"
    case .startingVideo: return "Starting Video"
    }
  }

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The connecting screen's centerpiece: the device's last screen, blurred and
/// coming into focus as the connection gets further, with light sweeping
/// around its frame, and a track below showing the path from this phone
/// through the JetKVM to the computer.
struct ConnectionAnimationView: View {
  let device: KVMDevice
  let stage: ConnectionStage
  let theme: AppTheme

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var snapshot: UIImage?

  private static let cardSize = CGSize(width: 288, height: 180)
  private static let cornerRadius: CGFloat = 24

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let time = reduceMotion ? 0.6 : context.date.timeIntervalSinceReferenceDate
      VStack(spacing: 28) {
        screenCard(time: time)
        StageTrack(device: device, stage: stage, theme: theme, time: time, animated: !reduceMotion)
      }
    }
    .animation(.spring(duration: 0.6, bounce: 0.25), value: stage)
    .task(id: device.id) { await loadSnapshot() }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Connecting to \(device.name)")
    .accessibilityValue(stage.title)
  }

  // MARK: Screen card

  private func screenCard(time: TimeInterval) -> some View {
    let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    let size = Self.cardSize
    return ZStack {
      shape.fill(.black.opacity(0.4))

      if let snapshot {
        Image(uiImage: snapshot)
          .resizable()
          .scaledToFill()
          .frame(width: size.width, height: size.height)
          .blur(radius: blurRadius)
          .saturation(0.55 + 0.15 * Double(stage.rawValue))
          .opacity(0.5 + 0.12 * Double(stage.rawValue))
          .transition(.opacity)
      } else {
        LinearGradient(
          colors: [theme.accent.opacity(0.45), theme.accent.opacity(0.08)],
          startPoint: .topLeading, endPoint: .bottomTrailing
        )
        DotGridPattern(color: .white, opacity: 0.18)
      }

      scanBeam(time: time, height: size.height)

      deviceBadge(time: time)
    }
    .frame(width: size.width, height: size.height)
    .clipShape(shape)
    .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
    .overlay { cometBorder(shape: shape, time: time, lineWidth: 2.5) }
    // The same light, blurred, glows past the edge.
    .background { cometBorder(shape: shape, time: time, lineWidth: 8).blur(radius: 14).opacity(0.9) }
    .shadow(color: theme.accent.opacity(0.35), radius: 34, y: 14)
  }

  /// The picture sharpens with each stage, so the screen seems to arrive.
  private var blurRadius: CGFloat {
    switch stage {
    case .reaching: return 22
    case .signingIn: return 14
    case .startingVideo: return 7
    }
  }

  private func scanBeam(time: TimeInterval, height: CGFloat) -> some View {
    let cycle = 2.6
    let progress = (time / cycle).truncatingRemainder(dividingBy: 1)
    // Eased so the beam lingers a moment at each end.
    let eased = 0.5 - 0.5 * cos(progress * .pi * 2)
    let beam: CGFloat = 70
    return LinearGradient(
      stops: [
        .init(color: .clear, location: 0),
        .init(color: theme.accent.opacity(0.22), location: 0.7),
        .init(color: .white.opacity(0.45), location: 0.96),
        .init(color: .clear, location: 1),
      ],
      startPoint: progress < 0.5 ? .top : .bottom,
      endPoint: progress < 0.5 ? .bottom : .top
    )
    .frame(height: beam)
    .offset(y: -height / 2 - beam / 2 + CGFloat(eased) * (height + beam))
    .blendMode(.plusLighter)
    .opacity(reduceMotion ? 0 : 1)
  }

  private func deviceBadge(time: TimeInterval) -> some View {
    let pulse = (time / 1.8).truncatingRemainder(dividingBy: 1)
    return ZStack {
      Circle()
        .stroke(.white.opacity(0.35 * (1 - pulse)), lineWidth: 1.5)
        .frame(width: 70, height: 70)
        .scaleEffect(1 + pulse * 0.7)
        .opacity(reduceMotion ? 0 : 1)
      Circle()
        .fill(.ultraThinMaterial)
        .environment(\.colorScheme, .dark)
        .frame(width: 76, height: 76)
        .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
      DeviceIconTile(device: device, theme: theme, size: 50)
    }
  }

  private func cometBorder(
    shape: RoundedRectangle, time: TimeInterval, lineWidth: CGFloat
  ) -> some View {
    let angle = (time / 2.4).truncatingRemainder(dividingBy: 1) * 360
    return shape.strokeBorder(
      AngularGradient(
        stops: [
          .init(color: .clear, location: 0),
          .init(color: .clear, location: 0.5),
          .init(color: theme.accent.opacity(0.9), location: 0.84),
          .init(color: .white, location: 0.97),
          .init(color: .clear, location: 1),
        ],
        center: .center,
        angle: .degrees(angle)
      ),
      lineWidth: lineWidth
    )
  }

  private func loadSnapshot() async {
    let id = device.id
    let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
      guard let data = WidgetSnapshotStore.previewData(for: id) else { return nil }
      return UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 576, height: 360))
    }.value
    withAnimation(.easeOut(duration: 0.4)) { snapshot = image }
  }
}

/// iPhone → JetKVM → computer, lighting up as each hop is made.
private struct StageTrack: View {
  let device: KVMDevice
  let stage: ConnectionStage
  let theme: AppTheme
  let time: TimeInterval
  let animated: Bool

  private enum NodeState { case done, active, pending }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      node(
        symbol: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone",
        label: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone",
        state: .done
      )
      connector(state: stage < .startingVideo ? .active : .done)
      node(
        symbol: "server.rack",
        label: "JetKVM",
        state: stage < .startingVideo ? .active : .done
      )
      connector(state: stage == .startingVideo ? .active : .pending)
      node(
        symbol: "desktopcomputer",
        label: "Computer",
        state: stage == .startingVideo ? .active : .pending
      )
    }
    .frame(width: 288)
  }

  private func node(symbol: String, label: String, state: NodeState) -> some View {
    let pulse = (time / 1.4).truncatingRemainder(dividingBy: 1)
    return VStack(spacing: 8) {
      ZStack {
        if state == .active, animated {
          Circle()
            .stroke(theme.accent.opacity(0.6 * (1 - pulse)), lineWidth: 2)
            .scaleEffect(1 + pulse * 0.55)
        }
        Circle()
          .fill(state == .done ? AnyShapeStyle(theme.accent.gradient) : AnyShapeStyle(.white.opacity(state == .active ? 0.16 : 0.07)))
        Circle()
          .strokeBorder(.white.opacity(state == .pending ? 0.1 : 0.28), lineWidth: 1)
        Image(systemName: symbol)
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(.white.opacity(state == .pending ? 0.35 : 1))
          .symbolEffect(.bounce, value: state == .done)
      }
      .frame(width: 44, height: 44)

      Text(label)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white.opacity(state == .pending ? 0.4 : 0.75))
    }
    .frame(width: 64)
  }

  private func connector(state: NodeState) -> some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.1))
        if state == .done {
          Capsule().fill(theme.accent.gradient)
            .transition(.scale(scale: 0, anchor: .leading))
        } else if state == .active {
          // Packets travelling toward the next hop.
          ForEach(0..<3, id: \.self) { index in
            let progress = animated
              ? (time / 1.1 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
              : Double(index + 1) / 4
            Capsule()
              .fill(LinearGradient(colors: [theme.accent.opacity(0), .white], startPoint: .leading, endPoint: .trailing))
              .frame(width: 16)
              .offset(x: CGFloat(progress) * (width + 16) - 16)
              .opacity(sin(progress * .pi))
          }
        }
      }
      .clipShape(Capsule())
    }
    .frame(height: 3)
    .padding(.top, 20.5)
    .padding(.horizontal, -4)
  }
}
