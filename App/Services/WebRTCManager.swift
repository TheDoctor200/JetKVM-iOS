import Foundation
import WebRTC

/// Why a local device is asking for its password.
enum PasswordPrompt: Equatable {
  /// No password is saved, and the device has one.
  case required
  /// A password was tried and the device turned it down.
  case rejected(wasSaved: Bool)
}

enum ConnectionState: Equatable {
  case idle
  case authenticating
  case connecting
  case connected
  case disconnected
  case failed(String)

  var isActive: Bool {
    switch self {
    case .authenticating, .connecting, .connected: return true
    case .idle, .disconnected, .failed: return false
    }
  }
}

/// Owns the WebRTC peer connection to one JetKVM and the signaling socket that sets it up.
///
/// Signaling matches the firmware's `/webrtc/signaling/client` endpoint: the device
/// opens with `device-metadata`, this side offers, the device answers, and both
/// trade ICE candidates. See `SignalingMessage` for the exact envelope.
@Observable
final class WebRTCManager: NSObject {
  private(set) var connectionState: ConnectionState = .idle
  /// Set when a local device needs a password before it will connect, until
  /// one is accepted.
  private(set) var passwordPrompt: PasswordPrompt?
  /// Counts passwords turned down this session, so the sign-in screen can
  /// react to each one, even the same one twice.
  private(set) var passwordRejections = 0
  /// A password typed into the sign-in screen, tried before the saved one.
  @ObservationIgnored private var typedPassword: String?
  /// Whether to save `typedPassword` to the keychain once the device accepts it.
  @ObservationIgnored private var remembersTypedPassword = false
  private(set) var videoTrack: RTCVideoTrack?
  private(set) var isHIDReady = false
  private(set) var latencyMs: Int = 0
  private(set) var videoState = VideoInputState()
  private(set) var diagnostics = ConnectionDiagnostics()
  /// Set when the device reports that another client took over the session.
  private(set) var wasTakenOver = false
  /// How the media is routed, once ICE settles: direct or relayed.
  private(set) var connectedAt: Date?

  let rpc = JSONRPCService()
  /// Ordered record of what happened during setup, for the diagnostics panel.
  let log = SessionLog()
  /// Frames actually handed to the renderer, as opposed to frames the decoder made.
  private(set) var renderedFrameCount = 0
  /// Incoming video bitrate, measured between statistics polls.
  private(set) var receiveBitrateKbps: Double = 0
  @ObservationIgnored private var previousBytesSample: (bytes: Int64, at: Date)?
  /// The mouse buttons in the last pointer report, to spot a release.
  @ObservationIgnored private var lastPointerButtons: UInt8 = 0
  /// Holds back pointer moves while a channel is backed up, so only the
  /// newest goes out and the pointer never trails behind a queue.
  @ObservationIgnored private var pointerPacer = PointerPacer()
  @ObservationIgnored private var hasLoggedPointerPacing = false
  @ObservationIgnored private var hasLoggedFirstInput = false
  /// The computer's view of the JetKVM's USB devices, as the kernel reports it:
  /// "configured" when input can arrive; "default", "addressed", "suspended" or
  /// "not attached" when it can't. Nil until read.
  private(set) var usbState: String?

  /// True when the computer is known not to have set up the USB keyboard and
  /// mouse, so input can't arrive however it's sent.
  var isUSBLinkDown: Bool {
    guard let usbState else { return false }
    return usbState != "configured"
  }

  /// The computer's keyboard layout, from the JetKVM's own setting, used to
  /// type text with the right keys.
  private(set) var keyboardLayout: KeyboardLayout = .usEnglish

  /// The device answered the HID handshake. Input doesn't wait for this.
  @ObservationIgnored private var hasHandshakeReply = false
  @ObservationIgnored private var lastLoggedVideoInput: String?
  @ObservationIgnored private var loggedInputDropReasons: Set<String> = []
  private(set) var firstFrameSize: CGSize?

  private var device: KVMDevice?
  private var peerConnection: RTCPeerConnection?
  private var videoTransceiver: RTCRtpTransceiver?
  private var webSocketTask: URLSessionWebSocketTask?
  private var signalingSession: URLSession?
  private var hidChannel: RTCDataChannel?
  private var hidUnreliableChannel: RTCDataChannel?
  private var terminalChannel: RTCDataChannel?

  private static let factory: RTCPeerConnectionFactory = {
    RTCInitializeSSL()
    return RTCPeerConnectionFactory(
      encoderFactory: RTCDefaultVideoEncoderFactory(),
      decoderFactory: RTCDefaultVideoDecoderFactory()
    )
  }()

  private var onTerminalData: ((String) -> Void)?
  private var pingTimer: Timer?
  private var statsTimer: Timer?
  private var socketKeepAliveTimer: Timer?
  private var hidHandshakeTimer: Timer?
  private var offerSent = false
  private var hasRemoteDescription = false
  private var pendingRemoteCandidates: [RTCIceCandidate] = []
  private var connectTask: Task<Void, Never>?
  private var hasLoggedMediaStatistics = false

  /// What the connection needs before the peer connection can be built.
  private struct Preflight {
    var cookie: String?
    var iceServers: [ICEServerConfig]
  }

  // MARK: - Lifecycle

  func connect(to device: KVMDevice, onTerminalData: @escaping (String) -> Void) {
    disconnect()

    self.device = device
    self.onTerminalData = onTerminalData

    guard let signalingURL = device.signalingURL else {
      setState(.failed(device.isCloud
        ? "This cloud device has no device ID. Re-add it from the cloud device list."
        : "The device address could not be turned into a valid URL."))
      return
    }

    setOnMain {
      self.log.clear()
      self.log.record(.signaling, "Connecting to \(device.name) over \(device.connectionType.displayName)")
    }

    setState(.authenticating)
    let typed = typedPassword.map { (password: $0, remember: remembersTypedPassword) }
    connectTask = Task { [weak self] in
      guard let self else { return }
      do {
        let preflight = try await self.preflight(for: device, typed: typed)
        guard !Task.isCancelled else { return }
        self.logEvent(.signaling, preflight.iceServers.isEmpty
          ? "Authenticated. Direct connection, no relay needed."
          : "Authenticated. \(preflight.iceServers.count) ICE server set(s) from the cloud.")
        await MainActor.run {
          self.setupPeerConnection(for: device, iceServers: preflight.iceServers)
          self.setState(.connecting)
          self.openSignaling(url: signalingURL, cookie: preflight.cookie)
        }
      } catch {
        guard !Task.isCancelled else { return }
        self.setState(.failed(error.localizedDescription))
      }
    }
  }

  func disconnect() {
    connectTask?.cancel()
    connectTask = nil
    for timer in [pingTimer, statsTimer, socketKeepAliveTimer, hidHandshakeTimer] {
      timer?.invalidate()
    }
    pingTimer = nil
    statsTimer = nil
    socketKeepAliveTimer = nil
    hidHandshakeTimer = nil

    webSocketTask?.cancel(with: .goingAway, reason: nil)
    webSocketTask = nil
    signalingSession?.invalidateAndCancel()
    signalingSession = nil

    rpc.reset()
    hidChannel = nil
    hidUnreliableChannel = nil
    terminalChannel = nil
    videoTransceiver = nil
    peerConnection?.close()
    peerConnection = nil

    offerSent = false
    lastPointerButtons = 0
    hasLoggedFirstInput = false
    hasHandshakeReply = false
    lastLoggedVideoInput = nil
    loggedInputDropReasons = []
    hasRemoteDescription = false
    pendingRemoteCandidates = []
    hasLoggedMediaStatistics = false

    setState(.idle)
    setOnMain {
      self.videoTrack = nil
      self.isHIDReady = false
      self.latencyMs = 0
      self.videoState = VideoInputState()
      self.diagnostics = ConnectionDiagnostics()
      self.connectedAt = nil
      self.wasTakenOver = false
      self.renderedFrameCount = 0
      self.firstFrameSize = nil
      self.receiveBitrateKbps = 0
      self.previousBytesSample = nil
      self.usbState = nil
    }
  }

  /// Clears the takeover flag once the user has acknowledged it.
  func acknowledgeTakeover() {
    setOnMain { self.wasTakenOver = false }
  }

  func retry() {
    guard let device, let onTerminalData else { return }
    connect(to: device, onTerminalData: onTerminalData)
  }

  /// Connects again with a password typed into the sign-in screen. It's only
  /// saved to the keychain after the device accepts it, so a typo never
  /// replaces a working password.
  func signIn(password: String, remember: Bool) {
    typedPassword = password
    remembersTypedPassword = remember
    retry()
  }

  // MARK: - Preflight

  /// Verifies credentials and collects the ICE servers needed for this route.
  private func preflight(
    for device: KVMDevice,
    typed: (password: String, remember: Bool)?
  ) async throws -> Preflight {
    guard !device.isCloud else {
      let cloud = CloudAPI(provider: device.cloudProvider)
      guard let cookie = cloud.cookieHeader() else {
        throw CloudAPIError.notSignedIn
      }
      // Relay credentials are what make a connection work from outside the
      // device's own network. Without them only same-network routes succeed.
      let iceServers = (try? await cloud.iceServers()) ?? []
      if iceServers.isEmpty {
        // Without relay credentials only same-network routes will succeed, so a
        // later failure is much easier to read if this is on the record.
        logEvent(.problem, "The cloud issued no relay credentials; falling back to public STUN. Connections across networks may fail.")
      }
      return Preflight(
        cookie: cookie,
        iceServers: iceServers.isEmpty ? [.publicSTUN] : iceServers
      )
    }

    let api = DeviceAPI(device: device)
    let status = try await api.status()
    guard status.isSetup else { throw DeviceAPIError.notSetUp }

    let saved = DeviceCredentials.password(for: device.id)
    let password = typed?.password ?? saved
    do {
      let cookie = try await api.authenticateIfNeeded(password: password)
      if let typed, typed.remember, typed.password != saved {
        DeviceCredentials.setPassword(typed.password, for: device.id)
        logEvent(.signaling, "Password accepted and saved to the keychain.")
      }
      setOnMain { self.passwordPrompt = nil }
      return Preflight(cookie: cookie, iceServers: [])
    } catch DeviceAPIError.unauthorized {
      let prompt: PasswordPrompt = (password ?? "").isEmpty
        ? .required
        : .rejected(wasSaved: typed == nil)
      setOnMain {
        // A typed password that failed is no use for the next try.
        if typed != nil { self.typedPassword = nil }
        if case .rejected = prompt { self.passwordRejections += 1 }
        self.passwordPrompt = prompt
      }
      logEvent(.problem, prompt == .required
        ? "This JetKVM is password protected and no password is saved."
        : "The device rejected the password.")
      throw DeviceAPIError.transport(prompt == .required
        ? "This JetKVM is password protected."
        : "The device rejected the password.")
    }
  }

  // MARK: - HID output

  func sendHIDData(_ data: Data, reliable: Bool = true) {
    guard isHIDReady else {
      noteInputDropped("Input dropped: the keyboard and mouse channel isn't open yet.")
      return
    }
    // Prefer the lossy channel for plain moves, but never lose input because it
    // isn't open: fall back to the reliable channel, which always carries input.
    let preferred = reliable ? hidChannel : hidUnreliableChannel
    guard let channel = [preferred, hidChannel].compactMap({ $0 }).first(where: { $0.readyState == .open }) else {
      noteInputDropped("Input dropped: no keyboard and mouse channel is open.")
      return
    }
    channel.sendData(RTCDataBuffer(data: data, isBinary: true))
    if !hasLoggedFirstInput {
      hasLoggedFirstInput = true
      logEvent(.input, "First input report sent on \(channel.label) (\(data.count) bytes, type 0x\(String(format: "%02X", data.first ?? 0)))")
    }
  }

  /// Records why input isn't reaching the device, once per reason, so a dead
  /// mouse can be explained from Connection Info without flooding the log.
  private func noteInputDropped(_ reason: String) {
    guard !loggedInputDropReasons.contains(reason) else { return }
    loggedInputDropReasons.insert(reason)
    logEvent(.problem, reason)
  }

  /// Absolute pointer position in the emulated tablet's 0...32767 coordinate space.
  func sendPointer(x: Int32, y: Int32, buttons: HIDService.MouseButton) {
    let clampedX = min(max(x, 0), 32767)
    let clampedY = min(max(y, 0), 32767)
    let changesButtons = buttons.rawValue != lastPointerButtons
    let reliable = changesButtons || !buttons.isEmpty
    let move = PointerPacer.Move(x: clampedX, y: clampedY, buttons: buttons.rawValue)
    guard pointerPacer.shouldSend(move, changesButtons: changesButtons, backlog: backlog(reliable: reliable)) else {
      if !hasLoggedPointerPacing {
        hasLoggedPointerPacing = true
        logEvent(.input, "The link is backed up: sending only the newest pointer position until it clears.")
      }
      return
    }
    lastPointerButtons = buttons.rawValue
    sendHIDData(HIDService.pointerReport(x: clampedX, y: clampedY, buttons: buttons), reliable: reliable)
  }

  /// Bytes queued on the channel a report would take.
  private func backlog(reliable: Bool) -> UInt64 {
    let preferred = reliable ? hidChannel : hidUnreliableChannel
    let channel = [preferred, hidChannel].compactMap { $0 }.first { $0.readyState == .open }
    return channel?.bufferedAmount ?? 0
  }

  /// Sends the move held back while the link was busy, once its queue drains.
  fileprivate func sendHeldPointerMove() {
    guard let held = pointerPacer.held else { return }
    let reliable = held.buttons != 0
    guard let move = pointerPacer.release(backlog: backlog(reliable: reliable)) else { return }
    sendHIDData(
      HIDService.pointerReport(x: move.x, y: move.y, buttons: HIDService.MouseButton(rawValue: move.buttons)),
      reliable: reliable
    )
  }

  func sendMouse(dx: Int8, dy: Int8, buttons: HIDService.MouseButton) {
    sendHIDData(
      HIDService.mouseReport(dx: dx, dy: dy, buttons: buttons),
      reliable: needsReliableDelivery(buttons)
    )
  }

  /// Plain moves can go on the lossy channel, where a dropped one is soon
  /// replaced by the next. A report that presses *or releases* a button must
  /// not be lost, and must arrive after the press it follows, so any report
  /// while a button is down, plus the release itself, takes the reliable
  /// channel. A release sent on the lossy channel could overtake its press on
  /// the other channel and leave the click unfinished on the computer.
  private func needsReliableDelivery(_ buttons: HIDService.MouseButton) -> Bool {
    let changed = buttons.rawValue != lastPointerButtons
    lastPointerButtons = buttons.rawValue
    return changed || !buttons.isEmpty
  }

  /// Scroll. Goes over JSON-RPC because the firmware's HID channel ignores wheel messages.
  /// Scroll. Current firmware takes a binary wheel report on the HID channel;
  /// older firmware only had the `wheelReport` JSON-RPC method. Each firmware
  /// understands exactly one of the two and ignores the other, so sending both
  /// scrolls once on either.
  func sendWheel(_ clicks: Int) {
    guard clicks != 0 else { return }
    let clamped = min(max(clicks, -127), 127)
    sendHIDData(HIDService.wheelReport(deltaY: Int8(clamped)), reliable: true)
    Task { try? await rpc.wheelReport(wheelY: clamped) }
  }

  func sendKeyboard(modifier: HIDService.ModifierKey, keys: [UInt8]) {
    sendHIDData(HIDService.keyboardReport(modifier: modifier, keys: keys))
  }

  func sendKeyboardRelease() {
    sendHIDData(HIDService.keyboardRelease())
  }

  func sendKeypress(_ key: HIDKeyCode, pressed: Bool) {
    sendHIDData(HIDService.keypressReport(key: key, pressed: pressed))
  }

  func sendToTerminal(_ text: String) {
    guard let channel = terminalChannel, channel.readyState == .open else { return }
    let payload: [String: Any] = ["type": "serial", "data": text]
    guard let encoded = try? JSONSerialization.data(withJSONObject: payload) else { return }
    channel.sendData(RTCDataBuffer(data: encoded, isBinary: false))
  }

  // MARK: - Peer connection

  private func setupPeerConnection(for device: KVMDevice, iceServers: [ICEServerConfig]) {
    let config = RTCConfiguration()
    config.sdpSemantics = .unifiedPlan
    config.continualGatheringPolicy = .gatherContinually
    config.iceServers = iceServers.map {
      RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential)
    }

    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    peerConnection = WebRTCManager.factory.peerConnection(
      with: config,
      constraints: constraints,
      delegate: self
    )

    // The device adds the video track, so this side only receives.
    let transceiverInit = RTCRtpTransceiverInit()
    transceiverInit.direction = .recvOnly
    videoTransceiver = peerConnection?.addTransceiver(of: .video, init: transceiverInit)
    if let videoTransceiver {
      videoTransceiver.receiver.delegate = self
      preferH264(on: videoTransceiver)
      // A recvonly transceiver has its receiver track from the moment it exists, so
      // the renderer can be attached before a single packet arrives.
      adoptRemoteVideoTrack()
    }

    // All data channels must exist before the offer is created; the firmware never
    // renegotiates and only reacts to channels it sees in the initial SDP.
    if let rpcChannel = peerConnection?.dataChannel(
      forLabel: "rpc", configuration: RTCDataChannelConfiguration()
    ) {
      rpcChannel.delegate = self
      rpc.setChannel(rpcChannel) { [weak self] method, params in
        self?.handleRPCNotification(method: method, params: params)
      }
    }

    hidChannel = peerConnection?.dataChannel(
      forLabel: "hidrpc", configuration: RTCDataChannelConfiguration()
    )
    hidChannel?.delegate = self

    let unreliableConfig = RTCDataChannelConfiguration()
    unreliableConfig.isOrdered = true
    unreliableConfig.maxRetransmits = 0
    hidUnreliableChannel = peerConnection?.dataChannel(
      forLabel: "hidrpc-unreliable-ordered", configuration: unreliableConfig
    )
    // Its delegate only hears when its queue drains, to send a held pointer move.
    hidUnreliableChannel?.delegate = self
    pointerPacer.reset()
    hasLoggedPointerPacing = false

    terminalChannel = peerConnection?.dataChannel(
      forLabel: "terminal", configuration: RTCDataChannelConfiguration()
    )
    terminalChannel?.delegate = self
  }

  /// Match JetKVM's H.264 stream, including its non-interleaved RTP packetization.
  private func preferH264(on transceiver: RTCRtpTransceiver) {
    let capabilities = WebRTCManager.factory.rtpReceiverCapabilities(
      forKind: kRTCMediaStreamTrackKindVideo
    )
    let codecs = capabilities.codecs
    let h264 = codecs.filter { $0.name.caseInsensitiveCompare("H264") == .orderedSame }
    let packetized = h264.filter { $0.parameters["packetization-mode"] == "1" }
    let baseline = packetized.first {
      $0.parameters["profile-level-id"]?.lowercased().hasPrefix("42") == true
    }
    guard let codec = baseline ?? packetized.first ?? h264.first else {
      logEvent(.problem, "This WebRTC build provides no H.264 receiver codec.")
      return
    }
    transceiver.setCodecPreferences([codec])
    logEvent(.negotiation, "Receiving H.264: profile \(codec.parameters["profile-level-id"] ?? "default"), packetization \(codec.parameters["packetization-mode"] ?? "0")")
  }

  /// Picks the remote video track up from the transceiver rather than waiting on an
  /// optional delegate callback that may never fire.
  private func adoptRemoteVideoTrack() {
    guard let peerConnection else { return }

    var found: RTCVideoTrack?
    if let track = videoTransceiver?.receiver.track as? RTCVideoTrack {
      found = track
    } else {
      for receiver in peerConnection.receivers {
        if let track = receiver.track as? RTCVideoTrack {
          found = track
          break
        }
      }
    }

    guard let found else { return }
    found.isEnabled = true
    setOnMain {
      // Every read of `receiver.track` hands back a fresh Objective-C wrapper
      // around the same underlying track, so comparing object identity makes
      // this look like a new track each time and tears the renderer down and
      // rebuilds it on every call. There is only ever one video track here.
      guard self.videoTrack?.isEqual(found) != true else { return }
      self.videoTrack = found
      self.log.record(.media, "Remote video track attached to the renderer")
    }
  }

  // MARK: - Signaling

  private func openSignaling(url: URL, cookie: String?) {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    if let cookie {
      request.setValue(cookie, forHTTPHeaderField: "Cookie")
    }
    if let device, device.isCloud {
      // The cloud checks Origin on the upgrade request.
      request.setValue(device.cloudProvider.appURL, forHTTPHeaderField: "Origin")
    }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.waitsForConnectivity = false
    let session = URLSession(
      configuration: configuration,
      delegate: SignalingTrustDelegate(device: device),
      delegateQueue: nil
    )
    signalingSession = session

    let task = session.webSocketTask(with: request)
    webSocketTask = task
    task.resume()
    receiveSignalingMessage()

    // The firmware answers a literal "ping" text frame with "pong"; keeping the
    // socket warm stops cloud relays from dropping an idle connection.
    socketKeepAliveTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
      self?.webSocketTask?.send(.string("ping")) { _ in }
    }
  }

  private func createAndSendOffer() async {
    guard let peerConnection, !offerSent else { return }
    offerSent = true
    do {
      let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
      let offer = try await peerConnection.offer(for: constraints)
      try await peerConnection.setLocalDescription(offer)

      guard let envelope = SignalingMessage.offerEnvelope(sdp: offer.sdp) else {
        throw RPCError.encodingFailed
      }
      let offered = SignalingMessage.videoCodecs(inSDP: offer.sdp)
      logEvent(.negotiation, "Offered video codecs: \(offered.joined(separator: ", "))")
      logVideoDescription(offer.sdp, label: "Offer")
      sendSignalingMessage(envelope)
    } catch {
      offerSent = false
      setState(.failed("Could not create the WebRTC offer: \(error.localizedDescription)"))
    }
  }

  private func receiveSignalingMessage() {
    webSocketTask?.receive { [weak self] result in
      guard let self else { return }
      switch result {
      case .success(let message):
        self.handleSignalingMessage(message)
        self.receiveSignalingMessage()
      case .failure(let error):
        // A socket error after the peer connection is up is harmless: signaling is
        // only needed to negotiate, and the media path keeps running without it.
        if self.connectionState != .connected {
          self.setState(.failed(self.describeSignalingFailure(error)))
        }
      }
    }
  }

  private func describeSignalingFailure(_ error: Error) -> String {
    let nsError = error as NSError
    if nsError.domain == NSURLErrorDomain {
      switch nsError.code {
      case NSURLErrorUserAuthenticationRequired, NSURLErrorUserCancelledAuthentication:
        return device?.isCloud == true
          ? "The cloud rejected this session. Sign in again."
          : "The device rejected the session. Check the device password."
      case NSURLErrorCannotConnectToHost, NSURLErrorTimedOut:
        return device?.isCloud == true
          ? "Could not reach the cloud, or the device is offline there."
          : "Could not reach the device. Check that it is powered on and on this network."
      case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
        return "The device's HTTPS certificate was rejected."
      case NSURLErrorBadServerResponse:
        return device?.isCloud == true
          ? "The cloud says this device is not connected right now."
          : "The device refused the connection."
      default: break
      }
    }
    return error.localizedDescription
  }

  private func handleSignalingMessage(_ message: URLSessionWebSocketTask.Message) {
    let incoming: SignalingMessage.Incoming
    switch message {
    case .string(let string): incoming = SignalingMessage.parse(text: string)
    case .data(let data): incoming = SignalingMessage.parse(data: data)
    @unknown default: incoming = .unknown
    }

    switch incoming {
    case .deviceMetadata:
      Task { await createAndSendOffer() }

    case .answer(let sdp):
      logVideoDescription(sdp, label: "Answer")
      let answer = RTCSessionDescription(type: .answer, sdp: sdp)
      peerConnection?.setRemoteDescription(answer) { [weak self] error in
        guard let self else { return }
        if let error {
          self.setState(.failed("Could not apply the device's answer: \(error.localizedDescription)"))
          return
        }
        self.flushPendingCandidates()
        self.adoptRemoteVideoTrack()
        self.recordNegotiatedDirection(answerSDP: sdp)

        let answered = SignalingMessage.videoCodecs(inSDP: sdp)
        let direction = SignalingMessage.videoDirection(inAnswer: sdp) ?? "no video section"
        self.logEvent(.negotiation, "Device answered video: \(direction); codecs: \(answered.isEmpty ? "none" : answered.joined(separator: ", "))")
        if direction == "rejected" || answered.isEmpty {
          self.logEvent(.problem, "The device rejected the video stream. No picture is possible on this session.")
        }
      }

    case .candidate(let sdp, let sdpMid, let sdpMLineIndex):
      addRemoteCandidate(
        RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
      )

    case .failure(let message):
      setState(.failed("The device refused the session: \(message)"))

    case .pong, .unknown:
      break
    }
  }

  /// Notes whether the device actually accepted the video section of the offer.
  private func recordNegotiatedDirection(answerSDP: String) {
    let direction = SignalingMessage.videoDirection(inAnswer: answerSDP)
    let codec = SignalingMessage.videoCodecs(inSDP: answerSDP).first
    setOnMain {
      self.diagnostics.negotiatedDirection = direction
      self.diagnostics.hasVideoTrack = self.videoTrack != nil
      self.diagnostics.videoCodec = codec
    }
  }

  /// Reads capture status without changing the device's encoder settings.
  func recordDeviceVideoStatus() async {
    guard rpc.isReady else { return }
    do {
      if let status = try await rpc.call("getVideoLogStatus") as? String, !status.isEmpty {
        logEvent(.media, "Device video status:\n\(status)")
      }
    } catch {
      logEvent(.media, "Device video status is unavailable: \(error.localizedDescription)")
    }
  }

  private func logVideoDescription(_ sdp: String, label: String) {
    var inVideo = false
    let lines = sdp.components(separatedBy: .newlines).compactMap { line -> String? in
      let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.hasPrefix("m=") { inVideo = line.hasPrefix("m=video ") }
      guard inVideo else { return nil }
      guard line.hasPrefix("m="), !line.isEmpty else {
        return line.hasPrefix("a=rtpmap:") || line.hasPrefix("a=fmtp:")
          || line.hasPrefix("a=ssrc:") || line.hasPrefix("a=mid:") ? line : nil
      }
      return line
    }
    logEvent(.negotiation, "\(label) video configuration:\n\(lines.joined(separator: "\n"))")
  }

  /// Candidates can arrive before the answer is applied; WebRTC rejects those, so
  /// they are held until the remote description exists.
  private func addRemoteCandidate(_ candidate: RTCIceCandidate) {
    guard hasRemoteDescription else {
      pendingRemoteCandidates.append(candidate)
      return
    }
    peerConnection?.add(candidate) { _ in }
  }

  private func flushPendingCandidates() {
    hasRemoteDescription = true
    let queued = pendingRemoteCandidates
    pendingRemoteCandidates = []
    for candidate in queued {
      peerConnection?.add(candidate) { _ in }
    }
  }

  private func sendSignalingMessage(_ message: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: message),
          let string = String(data: data, encoding: .utf8) else { return }
    webSocketTask?.send(.string(string)) { _ in }
  }

  // MARK: - Device notifications

  /// The device repeats its HDMI status every few seconds; only a change is
  /// worth a log entry, or it crowds out everything else.
  private func logVideoInputIfChanged(_ state: VideoInputState) {
    let summary = state.hasSignal ? state.resolutionLabel : (state.errorMessage ?? "no signal")
    guard summary != lastLoggedVideoInput else { return }
    lastLoggedVideoInput = summary
    log.record(.media, "HDMI input: \(summary)")
  }

  private func handleRPCNotification(method: String, params: Any?) {
    switch method {
    case "videoInputState":
      guard let params = params as? [String: Any] else { return }
      let state = VideoInputState(from: params)
      setOnMain {
        self.videoState = state
        self.logVideoInputIfChanged(state)
      }

    case "otherSessionConnected":
      setOnMain { self.wasTakenOver = true }

    case "usbState":
      if let state = params as? String {
        applyUSBState(state)
      } else if let state = (params as? [String: Any])?["state"] as? String {
        applyUSBState(state)
      }

    default:
      break
    }
  }

  /// Writes the device's USB input setup to the log, since input that reaches
  /// the JetKVM but never moves the computer's cursor almost always comes down
  /// to USB emulation, a disabled device, or the USB link to the computer.
  private func recordInputDeviceStatus() {
    Task { [weak self] in
      guard let self else { return }
      // The control channel opens a moment after the media connection.
      for _ in 0..<20 where !self.rpc.isReady {
        try? await Task.sleep(for: .milliseconds(250))
      }
      for method in ["getUsbEmulationState", "getUsbDevices", "getKeyboardLayout"] {
        do {
          let result = try await self.rpc.call(method)
          let text: String
          if let object = result, JSONSerialization.isValidJSONObject(object),
             let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
            text = String(decoding: data, as: UTF8.self)
          } else {
            text = String(describing: result ?? "nil")
          }
          self.logEvent(.input, "Device \(method): \(text)")
          if method == "getKeyboardLayout", let code = result as? String {
            let layout = KeyboardLayout(deviceCode: code)
            self.setOnMain { self.keyboardLayout = layout }
          }
        } catch {
          self.logEvent(.input, "Device \(method) unavailable: \(error.localizedDescription)")
        }
      }
    }
  }

  /// Reads the USB link state, which says whether the computer has set up the
  /// JetKVM's keyboard and mouse. The firmware announces later changes itself.
  func refreshUSBState() {
    Task { [weak self] in
      guard let self else { return }
      for _ in 0..<20 where !self.rpc.isReady {
        try? await Task.sleep(for: .milliseconds(250))
      }
      guard let state = try? await self.rpc.getUSBState() else { return }
      self.applyUSBState(state)
    }
  }

  private func applyUSBState(_ state: String) {
    setOnMain {
      guard self.usbState != state else { return }
      self.usbState = state
      self.log.record(
        state == "configured" ? .input : .problem,
        state == "configured"
          ? "USB link to the computer is configured; keyboard and mouse input will arrive."
          : "USB link to the computer is '\(state)': the computer hasn't set up the JetKVM's keyboard and mouse, so input can't reach it."
      )
    }
  }

  /// Unplugs and replugs the JetKVM's USB devices in software, which makes the
  /// computer enumerate them again — the fix for a link stuck short of
  /// "configured".
  func reconnectUSB() async throws {
    try await rpc.setUSBEmulationState(false)
    try await Task.sleep(for: .seconds(1.5))
    try await rpc.setUSBEmulationState(true)
    try await Task.sleep(for: .seconds(2))
    refreshUSBState()
  }

  private func startTelemetry() {
    recordInputDeviceStatus()
    refreshUSBState()
    Task { [weak self] in
      guard let self, let state = try? await self.rpc.getVideoState() else { return }
      self.setOnMain {
        self.videoState = state
        self.logVideoInputIfChanged(state)
      }
    }

    pingTimer?.invalidate()
    pingTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
      self?.measureLatency()
    }
    measureLatency()

    statsTimer?.invalidate()
    statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      self?.collectStatistics()
    }
    collectStatistics()
  }

  private func measureLatency() {
    Task { [weak self] in
      guard let self else { return }
      let start = Date()
      guard (try? await self.rpc.ping()) != nil else { return }
      let elapsed = Int(Date().timeIntervalSince(start) * 1000)
      self.setOnMain { self.latencyMs = elapsed }
    }
  }

  /// Polls WebRTC's own statistics so the UI can say why a picture is missing.
  private func collectStatistics() {
    guard let peerConnection else { return }
    peerConnection.statistics { [weak self] report in
      guard let self else { return }
      let entries = report.statistics.map { key, value in
        StatisticEntry(id: key, type: value.type, values: value.values)
      }
      var snapshot = ConnectionDiagnostics.make(from: entries)
      self.setOnMain {
        if !self.hasLoggedMediaStatistics, entries.contains(where: { $0.type == "inbound-rtp" }) {
          self.hasLoggedMediaStatistics = true
          for entry in entries where entry.type == "inbound-rtp" {
            let values = entry.values
            self.log.record(.media, "Inbound \(entry.id): kind \(values["kind"] ?? values["mediaType"] ?? "unknown"), bytes \(values["bytesReceived"] ?? 0), packets \(values["packetsReceived"] ?? 0), decoded \(values["framesDecoded"] ?? 0), codec \(values["codecId"] ?? "none")")
          }
        }
        snapshot.hasVideoTrack = self.videoTrack != nil
        snapshot.negotiatedDirection = self.diagnostics.negotiatedDirection
        snapshot.videoCodec = snapshot.videoCodec ?? self.diagnostics.videoCodec

        let now = Date()
        if let previous = self.previousBytesSample, snapshot.bytesReceived >= previous.bytes {
          let seconds = now.timeIntervalSince(previous.at)
          if seconds > 0.2 {
            self.receiveBitrateKbps = Double(snapshot.bytesReceived - previous.bytes) * 8 / 1000 / seconds
          }
        }
        self.previousBytesSample = (snapshot.bytesReceived, now)
        self.diagnostics = snapshot
      }
    }
  }

  // MARK: - State helpers

  private func setState(_ state: ConnectionState) {
    setOnMain {
      guard self.connectionState != state else { return }
      self.connectionState = state
      if state == .connected, self.connectedAt == nil {
        self.connectedAt = Date()
      } else if state != .connected {
        self.connectedAt = nil
      }
    }
  }

  private func logEvent(_ stage: SessionLog.Stage, _ message: String) {
    setOnMain { self.log.record(stage, message) }
  }

  /// Called by the renderer so the diagnostics can distinguish "no frames decoded"
  /// from "frames decoded but nothing drawn".
  func noteRenderedFrame(count: Int, size: CGSize?) {
    setOnMain {
      self.renderedFrameCount = count
      if let size, self.firstFrameSize == nil {
        self.firstFrameSize = size
        self.log.record(.media, "First frame rendered at \(Int(size.width))×\(Int(size.height))")
      }
    }
  }

  private func setOnMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }
}

extension WebRTCManager: RTCRtpReceiverDelegate {
  func rtpReceiver(_ rtpReceiver: RTCRtpReceiver, didReceiveFirstPacketFor mediaType: RTCRtpMediaType) {
    guard mediaType == .video else { return }
    logEvent(.media, "First video RTP packet received")
  }
}

/// Accepts the device's self-signed certificate for the signaling socket, using the
/// same narrow rule as `DeviceAPI`: only for the configured HTTPS host.
private final class SignalingTrustDelegate: NSObject, URLSessionDelegate {
  private let device: KVMDevice?

  init(device: KVMDevice?) {
    self.device = device
  }

  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard let device,
          !device.isCloud,
          device.useTLS,
          challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
          challenge.protectionSpace.host == device.host.trimmingCharacters(in: .whitespacesAndNewlines),
          let trust = challenge.protectionSpace.serverTrust
    else {
      completionHandler(.performDefaultHandling, nil)
      return
    }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
}

// MARK: - RTCPeerConnectionDelegate

extension WebRTCManager: RTCPeerConnectionDelegate {
  func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
    adoptRemoteVideoTrack()
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}

  func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

  func peerConnection(
    _ peerConnection: RTCPeerConnection,
    didAdd rtpReceiver: RTCRtpReceiver,
    streams mediaStreams: [RTCMediaStream]
  ) {
    adoptRemoteVideoTrack()
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) {
    adoptRemoteVideoTrack()
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
    switch newState {
    case .connected, .completed:
      setState(.connected)
      logEvent(.media, "Media connection established")
      setOnMain {
        self.adoptRemoteVideoTrack()
        self.startTelemetry()
      }
    case .failed:
      logEvent(.problem, "ICE failed; no media path could be established")
      setState(.failed(device?.isCloud == true
        ? "The media connection could not be established, even through a relay."
        : "The media connection could not be established. If the device is on another network, connect through the cloud or Tailscale."))
    case .disconnected:
      setState(.disconnected)
    case .closed:
      if connectionState == .connected { setState(.disconnected) }
    default:
      break
    }
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
    sendSignalingMessage(SignalingMessage.candidateEnvelope(
      sdp: candidate.sdp,
      sdpMid: candidate.sdpMid,
      sdpMLineIndex: candidate.sdpMLineIndex
    ))
  }

  func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

  func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

// MARK: - RTCDataChannelDelegate

extension WebRTCManager: RTCDataChannelDelegate {
  func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
    guard dataChannel.label == "hidrpc", dataChannel.readyState == .open else { return }
    // The firmware takes input as soon as the channel is open; the handshake
    // only switches its own status reports (keyboard LEDs, held keys) over to
    // this channel. So input is allowed right away rather than held hostage to
    // a reply that a dropped first handshake would never produce.
    //
    // WebRTC calls this on its own thread, which has no run loop, so the retry
    // timer has to be scheduled on the main one or it never fires — which used
    // to leave a lost first handshake unanswered for the whole session.
    setOnMain { [weak self, weak dataChannel] in
      guard let self, let dataChannel else { return }
      if !self.isHIDReady {
        self.isHIDReady = true
        self.log.record(.input, "Keyboard and mouse channel open")
      }
      self.sendHandshake(on: dataChannel)
      self.hidHandshakeTimer?.invalidate()
      var attempts = 0
      self.hidHandshakeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak dataChannel] timer in
        attempts += 1
        guard let self, let dataChannel, dataChannel.readyState == .open,
              !self.hasHandshakeReply, attempts <= 10 else {
          timer.invalidate()
          return
        }
        self.sendHandshake(on: dataChannel)
      }
    }
  }

  func dataChannel(_ dataChannel: RTCDataChannel, didChangeBufferedAmount amount: UInt64) {
    // Only a drained queue matters, and only to a held move, checked on main.
    guard dataChannel.label.hasPrefix("hidrpc"), amount <= PointerPacer.backlogLimit else { return }
    setOnMain { [weak self] in self?.sendHeldPointerMove() }
  }

  private func sendHandshake(on channel: RTCDataChannel) {
    channel.sendData(RTCDataBuffer(data: HIDService.handshake(), isBinary: true))
  }

  func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
    switch dataChannel.label {
    case "rpc":
      rpc.receive(data: buffer.data)

    case "hidrpc":
      guard let type = buffer.data.first,
            type == HIDService.MessageType.handshake.rawValue else { return }
      setOnMain {
        self.hidHandshakeTimer?.invalidate()
        self.hidHandshakeTimer = nil
        guard !self.hasHandshakeReply else { return }
        self.hasHandshakeReply = true
        self.isHIDReady = true
        self.log.record(.input, "Keyboard and mouse handshake answered by the device")
      }

    case "terminal":
      let text: String?
      if let message = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any],
         let serialData = message["data"] as? String {
        text = serialData
      } else {
        text = String(data: buffer.data, encoding: .utf8)
      }
      if let text {
        setOnMain { self.onTerminalData?(text) }
      }

    default:
      break
    }
  }
}

// MARK: - HIDDataSender

extension WebRTCManager: HIDDataSender {}

