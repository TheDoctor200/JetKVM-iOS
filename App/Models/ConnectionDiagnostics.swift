import Foundation

/// One entry from a WebRTC statistics report, flattened so it can be built in tests
/// without a live peer connection.
struct StatisticEntry {
  var id: String
  var type: String
  var values: [String: Any]

  init(id: String, type: String, values: [String: Any]) {
    self.id = id
    self.type = type
    self.values = values
  }
}

/// A plain-language read on what the media connection is actually doing.
///
/// Black video has several very different causes that look identical on screen:
/// the video stream was never negotiated, packets are not arriving, or frames
/// arrive but cannot be decoded. These stats tell them apart.
struct ConnectionDiagnostics: Equatable {
  var hasVideoTrack = false
  var negotiatedDirection: String?

  var videoCodec: String?
  var decoderImplementation: String?

  var bytesReceived: Int64 = 0
  var packetsReceived: Int64 = 0
  var packetsLost: Int64 = 0
  var framesDecoded: Int = 0
  var keyFramesDecoded: Int = 0
  var framesPerSecond: Double = 0
  var frameWidth: Int = 0
  var frameHeight: Int = 0

  var roundTripMs: Int?
  var localCandidateType: String?
  var remoteCandidateType: String?

  /// True when an inbound video stream exists in the report at all.
  var hasInboundVideoStream = false

  /// What is wrong, if anything, in words a person can act on.
  enum Verdict: Equatable {
    case healthy
    case waiting
    case notNegotiated
    case noPackets
    case notDecoding
    case notDrawing

    var title: String {
      switch self {
      case .healthy: return "Video is playing"
      case .waiting: return "Waiting for video"
      case .notNegotiated: return "No video stream was negotiated"
      case .noPackets: return "No video is arriving"
      case .notDecoding: return "Video is arriving but will not decode"
      case .notDrawing: return "Video decodes but nothing is drawn"
      }
    }

    var detail: String {
      switch self {
      case .healthy:
        return "Frames are being decoded normally."
      case .waiting:
        return "The connection is up and the first frames have not arrived yet."
      case .notNegotiated:
        return "The device and this app did not agree on a video codec, so the device is not sending anything. The data channels still work, which is why input responds."
      case .noPackets:
        return "The video stream was accepted, but no video packets have arrived. Reconnect, then compare video in the JetKVM web interface. Connection details show the route and the device's capture status."
      case .notDecoding:
        return "Video packets are arriving, but the decoder has not produced a frame. Reconnect to request a fresh stream and key frame."
      case .notDrawing:
        return "The decoder is producing frames but none reach the view, which points at the app's own rendering rather than the connection."
      }
    }
  }

  /// `renderedFrames` counts frames that reached the view, which is what separates
  /// a decoding fault from a drawing fault.
  func verdict(
    isConnected: Bool,
    secondsSinceConnected: TimeInterval,
    renderedFrames: Int = 0
  ) -> Verdict {
    guard isConnected else { return .waiting }
    // Frames reaching the view is the ground truth: there's a picture, even if
    // the once-a-second statistics haven't caught up with it yet.
    if renderedFrames > 0 { return .healthy }
    if framesDecoded > 0 {
      if renderedFrames > 0 { return .healthy }
      return secondsSinceConnected < 5 ? .waiting : .notDrawing
    }
    // Give the pipeline a moment before calling anything a fault.
    if secondsSinceConnected < 5 { return .waiting }
    let acceptedVideo = hasVideoTrack
      && (negotiatedDirection == "sendonly" || negotiatedDirection == "sendrecv")
    if !hasInboundVideoStream && !acceptedVideo { return .notNegotiated }
    if bytesReceived == 0 { return .noPackets }
    return .notDecoding
  }

  var resolutionLabel: String? {
    guard frameWidth > 0, frameHeight > 0 else { return nil }
    return "\(frameWidth)×\(frameHeight)"
  }

  var routeLabel: String? {
    guard let local = localCandidateType, let remote = remoteCandidateType else { return nil }
    if local == "relay" || remote == "relay" { return "Relayed (TURN)" }
    if local == "host" && remote == "host" { return "Direct (local network)" }
    return "Direct (NAT traversal)"
  }

  /// Short route name for compact displays such as the performance overlay.
  var shortRouteLabel: String? {
    guard let local = localCandidateType, let remote = remoteCandidateType else { return nil }
    if local == "relay" || remote == "relay" { return "Relay" }
    if local == "host" && remote == "host" { return "Local" }
    return "Direct"
  }

  /// Share of video packets lost, from 0 to 1.
  var packetLossRatio: Double {
    let total = packetsReceived + max(packetsLost, 0)
    guard total > 0 else { return 0 }
    return Double(max(packetsLost, 0)) / Double(total)
  }

  /// Builds a snapshot from a statistics report.
  static func make(from entries: [StatisticEntry]) -> ConnectionDiagnostics {
    var diagnostics = ConnectionDiagnostics()

    let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    let videoStreams = entries.filter {
      $0.type == "inbound-rtp"
        && (($0.values["kind"] ?? $0.values["mediaType"]) as? String) == "video"
    }
    // A receiver can retain an idle SSRC after a stream replacement. Read the
    // stream with the most received data instead of depending on dictionary order.
    if let inbound = videoStreams.max(by: {
      number($0.values["bytesReceived"]) < number($1.values["bytesReceived"])
    }) {
      diagnostics.hasInboundVideoStream = true
      diagnostics.bytesReceived = number(inbound.values["bytesReceived"])
      diagnostics.packetsReceived = number(inbound.values["packetsReceived"])
      diagnostics.packetsLost = number(inbound.values["packetsLost"])
      diagnostics.framesDecoded = Int(number(inbound.values["framesDecoded"]))
      diagnostics.keyFramesDecoded = Int(number(inbound.values["keyFramesDecoded"]))
      diagnostics.frameWidth = Int(number(inbound.values["frameWidth"]))
      diagnostics.frameHeight = Int(number(inbound.values["frameHeight"]))
      diagnostics.framesPerSecond = double(inbound.values["framesPerSecond"])
      diagnostics.decoderImplementation = inbound.values["decoderImplementation"] as? String

      if let codecID = inbound.values["codecId"] as? String,
         let codec = byID[codecID],
         let mimeType = codec.values["mimeType"] as? String {
        // "video/H264" reads better as just the codec name.
        diagnostics.videoCodec = mimeType.split(separator: "/").last.map(String.init) ?? mimeType
      }
    }

    if let pair = entries.first(where: {
      $0.type == "candidate-pair"
        && (($0.values["state"] as? String) == "succeeded" || ($0.values["nominated"] as? Bool) == true)
    }) {
      let rtt = double(pair.values["currentRoundTripTime"])
      if rtt > 0 { diagnostics.roundTripMs = Int((rtt * 1000).rounded()) }
      if let localID = pair.values["localCandidateId"] as? String {
        diagnostics.localCandidateType = byID[localID]?.values["candidateType"] as? String
      }
      if let remoteID = pair.values["remoteCandidateId"] as? String {
        diagnostics.remoteCandidateType = byID[remoteID]?.values["candidateType"] as? String
      }
    }

    return diagnostics
  }

  private static func number(_ value: Any?) -> Int64 {
    if let number = value as? NSNumber { return number.int64Value }
    if let int = value as? Int { return Int64(int) }
    return 0
  }

  private static func double(_ value: Any?) -> Double {
    if let number = value as? NSNumber { return number.doubleValue }
    if let double = value as? Double { return double }
    return 0
  }
}

extension ConnectionDiagnostics {
  static func == (lhs: ConnectionDiagnostics, rhs: ConnectionDiagnostics) -> Bool {
    lhs.hasVideoTrack == rhs.hasVideoTrack
      && lhs.negotiatedDirection == rhs.negotiatedDirection
      && lhs.videoCodec == rhs.videoCodec
      && lhs.decoderImplementation == rhs.decoderImplementation
      && lhs.bytesReceived == rhs.bytesReceived
      && lhs.packetsReceived == rhs.packetsReceived
      && lhs.packetsLost == rhs.packetsLost
      && lhs.framesDecoded == rhs.framesDecoded
      && lhs.keyFramesDecoded == rhs.keyFramesDecoded
      && lhs.frameWidth == rhs.frameWidth
      && lhs.frameHeight == rhs.frameHeight
      && lhs.roundTripMs == rhs.roundTripMs
      && lhs.localCandidateType == rhs.localCandidateType
      && lhs.remoteCandidateType == rhs.remoteCandidateType
      && lhs.hasInboundVideoStream == rhs.hasInboundVideoStream
  }
}
