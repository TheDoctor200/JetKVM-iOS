import Foundation

/// Encoding and decoding for the WebRTC signaling socket.
///
/// The firmware (`web.go` / `cloud.go`) and the cloud relay both speak the same
/// envelope over `/webrtc/signaling/client`:
///
/// - the peer opens with `{"type":"device-metadata","data":{…}}`
/// - the client offers with `{"type":"offer","data":{"sd":"<base64 description>"}}`
/// - the peer answers with `{"type":"answer","data":"<base64 description>"}`
/// - both sides trade `{"type":"new-ice-candidate","data":{candidate,sdpMid,sdpMLineIndex}}`
///
/// The asymmetry matters: the offer nests the description under `sd` because the
/// device decodes it into a `WebRTCSessionRequest`, while the answer is a bare
/// base64 string. A plain base64 string in the offer is silently ignored.
enum SignalingMessage {
  enum Incoming: Equatable {
    case deviceMetadata(version: String?)
    case answer(sdp: String)
    case candidate(sdp: String, sdpMid: String?, sdpMLineIndex: Int32)
    case failure(String)
    /// Reply to the literal `ping` keep-alive frame.
    case pong
    case unknown
  }

  /// Wraps a local offer in the envelope the device expects.
  static func offerEnvelope(sdp: String) -> [String: Any]? {
    let description: [String: Any] = ["type": "offer", "sdp": sdp]
    guard let data = try? JSONSerialization.data(withJSONObject: description) else { return nil }
    return ["type": "offer", "data": ["sd": data.base64EncodedString()]]
  }

  static func candidateEnvelope(sdp: String, sdpMid: String?, sdpMLineIndex: Int32) -> [String: Any] {
    [
      "type": "new-ice-candidate",
      "data": [
        "candidate": sdp,
        "sdpMid": sdpMid ?? "",
        "sdpMLineIndex": sdpMLineIndex
      ]
    ]
  }

  static func parse(text: String) -> Incoming {
    if text == "pong" { return .pong }
    return parse(data: Data(text.utf8))
  }

  static func parse(data: Data) -> Incoming {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return .unknown
    }

    if let error = json["error"] {
      if let dictionary = error as? [String: Any], let message = dictionary["message"] as? String {
        return .failure(message)
      }
      return .failure(String(describing: error))
    }

    switch json["type"] as? String {
    case "device-metadata":
      let payload = json["data"] as? [String: Any]
      return .deviceMetadata(version: payload?["deviceVersion"] as? String)

    case "answer":
      guard let encoded = json["data"] as? String,
            let sdp = decodeSessionDescription(encoded) else {
        return .failure("The device sent a session answer this app could not read.")
      }
      return .answer(sdp: sdp)

    case "new-ice-candidate":
      guard let payload = json["data"] as? [String: Any],
            let sdp = payload["candidate"] as? String,
            !sdp.isEmpty else { return .unknown }
      let sdpMid = payload["sdpMid"] as? String
      return .candidate(
        sdp: sdp,
        sdpMid: (sdpMid?.isEmpty ?? true) ? nil : sdpMid,
        sdpMLineIndex: Int32(payload["sdpMLineIndex"] as? Int ?? 0)
      )

    default:
      return .unknown
    }
  }

  /// Unwraps the base64 JSON session description the device sends back.
  static func decodeSessionDescription(_ encoded: String) -> String? {
    guard let data = Data(base64Encoded: encoded),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let sdp = json["sdp"] as? String,
          !sdp.isEmpty else { return nil }
    return sdp
  }

  /// Reads how the peer treated the video section of the answer.
  ///
  /// A peer with no codec in common answers with the m-line port set to zero,
  /// which is the difference between "the device is not sending video yet" and
  /// "the device will never send video on this session".
  static func videoDirection(inAnswer sdp: String) -> String? {
    let lines = sdp
      .replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)

    var inVideoSection = false
    var direction: String?

    for line in lines {
      if line.hasPrefix("m=") {
        if inVideoSection { break }
        guard line.hasPrefix("m=video") else { continue }
        inVideoSection = true
        // "m=video <port> <proto> <formats...>"
        let fields = line.dropFirst("m=".count).split(separator: " ")
        if fields.count > 1, fields[1] == "0" { return "rejected" }
        continue
      }
      guard inVideoSection else { continue }
      for candidate in ["a=sendonly", "a=recvonly", "a=sendrecv", "a=inactive"]
      where line.hasPrefix(candidate) {
        direction = String(candidate.dropFirst("a=".count))
      }
    }

    return inVideoSection ? (direction ?? "unspecified") : nil
  }

  /// Codec names offered or answered for video, in the order they appear.
  ///
  /// Useful for spotting the case where the two ends never agreed on a codec:
  /// the device only ever encodes H.264, so an answer without it means no picture.
  static func videoCodecs(inSDP sdp: String) -> [String] {
    let lines = sdp
      .replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)

    var inVideoSection = false
    var codecs: [String] = []

    for line in lines {
      if line.hasPrefix("m=") {
        if inVideoSection { break }
        inVideoSection = line.hasPrefix("m=video")
        continue
      }
      guard inVideoSection, line.hasPrefix("a=rtpmap:") else { continue }
      // "a=rtpmap:106 H264/90000"
      guard let encoding = line.split(separator: " ").dropFirst().first,
            let name = encoding.split(separator: "/").first else { continue }
      let codec = String(name)
      // rtx/red/ulpfec are repair streams, not something a viewer cares about.
      guard !["rtx", "red", "ulpfec", "flexfec-03"].contains(codec.lowercased()) else { continue }
      if !codecs.contains(codec) { codecs.append(codec) }
    }

    return codecs
  }
}
