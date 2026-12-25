import Foundation
import Testing
@testable import JetKVMCore

/// The offer envelope is the piece that decides whether a session starts at all,
/// so these lock its exact shape to what the firmware parses.
@Suite("WebRTC signaling envelope")
struct SignalingTests {
  @Test("An offer nests the base64 description under `sd`, not at the top level")
  func offerEnvelopeShape() throws {
    let envelope = try #require(SignalingMessage.offerEnvelope(sdp: "v=0\r\na=test\r\n"))
    #expect(envelope["type"] as? String == "offer")

    let payload = try #require(envelope["data"] as? [String: Any])
    let encoded = try #require(payload["sd"] as? String)

    let decoded = try #require(Data(base64Encoded: encoded))
    let description = try #require(
      try JSONSerialization.jsonObject(with: decoded) as? [String: Any]
    )
    #expect(description["type"] as? String == "offer")
    #expect(description["sdp"] as? String == "v=0\r\na=test\r\n")
  }

  @Test("The offer payload is an object, never a bare base64 string")
  func offerPayloadIsNotAString() throws {
    let envelope = try #require(SignalingMessage.offerEnvelope(sdp: "v=0"))
    #expect(envelope["data"] as? String == nil)
  }

  @Test("An answer arrives as a bare base64 string and decodes to its SDP")
  func parsesAnswer() throws {
    let description = try JSONSerialization.data(
      withJSONObject: ["type": "answer", "sdp": "v=0\r\na=answer\r\n"]
    )
    let message = ["type": "answer", "data": description.base64EncodedString()]
    let data = try JSONSerialization.data(withJSONObject: message)

    #expect(SignalingMessage.parse(data: data) == .answer(sdp: "v=0\r\na=answer\r\n"))
  }

  @Test("A malformed answer is reported rather than silently dropped")
  func malformedAnswer() throws {
    let data = try JSONSerialization.data(withJSONObject: ["type": "answer", "data": "not base64!"])
    guard case .failure = SignalingMessage.parse(data: data) else {
      Issue.record("expected a failure")
      return
    }
  }

  @Test("Device metadata carries the firmware version and triggers the offer")
  func parsesDeviceMetadata() throws {
    let data = try JSONSerialization.data(withJSONObject: [
      "type": "device-metadata",
      "data": ["deviceVersion": "0.4.7"]
    ])
    #expect(SignalingMessage.parse(data: data) == .deviceMetadata(version: "0.4.7"))
  }

  @Test("ICE candidates round-trip through the envelope")
  func candidateRoundTrip() throws {
    let envelope = SignalingMessage.candidateEnvelope(
      sdp: "candidate:1 1 udp 2130706431 192.168.1.9 50000 typ host",
      sdpMid: "0",
      sdpMLineIndex: 0
    )
    let data = try JSONSerialization.data(withJSONObject: envelope)

    #expect(SignalingMessage.parse(data: data) == .candidate(
      sdp: "candidate:1 1 udp 2130706431 192.168.1.9 50000 typ host",
      sdpMid: "0",
      sdpMLineIndex: 0
    ))
  }

  @Test("An empty sdpMid comes back as nil rather than an empty string")
  func emptySdpMid() throws {
    let data = try JSONSerialization.data(withJSONObject: [
      "type": "new-ice-candidate",
      "data": ["candidate": "candidate:1 1 udp 1 10.0.0.1 1 typ host", "sdpMid": "", "sdpMLineIndex": 1]
    ])
    #expect(SignalingMessage.parse(data: data) == .candidate(
      sdp: "candidate:1 1 udp 1 10.0.0.1 1 typ host",
      sdpMid: nil,
      sdpMLineIndex: 1
    ))
  }

  @Test("An end-of-candidates marker is ignored instead of being added")
  func emptyCandidateIgnored() throws {
    let data = try JSONSerialization.data(withJSONObject: [
      "type": "new-ice-candidate",
      "data": ["candidate": "", "sdpMid": "0", "sdpMLineIndex": 0]
    ])
    #expect(SignalingMessage.parse(data: data) == .unknown)
  }

  @Test("An error from the device surfaces its message")
  func parsesError() throws {
    let data = try JSONSerialization.data(withJSONObject: ["error": ["message": "Unauthorized"]])
    #expect(SignalingMessage.parse(data: data) == .failure("Unauthorized"))
  }

  @Test("The keep-alive reply is recognised and not treated as JSON")
  func parsesPong() {
    #expect(SignalingMessage.parse(text: "pong") == .pong)
  }

  @Test("Junk on the socket does not crash the parser")
  func parsesGarbage() {
    #expect(SignalingMessage.parse(text: "<html>nope</html>") == .unknown)
    #expect(SignalingMessage.parse(data: Data([0xFF, 0x00])) == .unknown)
  }
}
