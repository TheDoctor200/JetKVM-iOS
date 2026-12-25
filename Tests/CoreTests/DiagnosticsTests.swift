import Foundation
import Testing
@testable import JetKVMCore

/// Black video has several causes that look identical on screen. These pin down
/// which set of statistics maps to which explanation.
@Suite("Connection diagnostics")
struct DiagnosticsTests {
  private func inbound(_ values: [String: Any]) -> StatisticEntry {
    var merged: [String: Any] = ["kind": "video"]
    merged.merge(values) { _, new in new }
    return StatisticEntry(id: "IT01V", type: "inbound-rtp", values: merged)
  }

  private var codecEntry: StatisticEntry {
    StatisticEntry(id: "COD1", type: "codec", values: ["mimeType": "video/H264", "payloadType": 106])
  }

  private func candidatePair(local: String, remote: String, rtt: Double) -> [StatisticEntry] {
    [
      StatisticEntry(id: "CP1", type: "candidate-pair", values: [
        "state": "succeeded",
        "currentRoundTripTime": rtt,
        "localCandidateId": "LC1",
        "remoteCandidateId": "RC1"
      ]),
      StatisticEntry(id: "LC1", type: "local-candidate", values: ["candidateType": local]),
      StatisticEntry(id: "RC1", type: "remote-candidate", values: ["candidateType": remote])
    ]
  }

  @Test("A healthy stream reports its codec, size and frame rate")
  func healthyStream() {
    let diagnostics = ConnectionDiagnostics.make(from: [
      inbound([
        "codecId": "COD1",
        "bytesReceived": 1_500_000,
        "packetsReceived": 2400,
        "framesDecoded": 300,
        "keyFramesDecoded": 3,
        "framesPerSecond": 30.0,
        "frameWidth": 1920,
        "frameHeight": 1080,
        "decoderImplementation": "VideoToolbox"
      ]),
      codecEntry
    ])

    #expect(diagnostics.videoCodec == "H264")
    #expect(diagnostics.framesDecoded == 300)
    #expect(diagnostics.resolutionLabel == "1920×1080")
    #expect(diagnostics.decoderImplementation == "VideoToolbox")
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30, renderedFrames: 300) == .healthy)
  }

  @Test("Frames decoded but never rendered points at drawing, not the connection")
  func decodedButNotDrawn() {
    let diagnostics = ConnectionDiagnostics.make(from: [
      inbound(["bytesReceived": 900_000, "packetsReceived": 1200, "framesDecoded": 150])
    ])
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 10, renderedFrames: 0) == .notDrawing)
  }

  @Test("A few seconds of decoded-but-not-yet-rendered frames is still just waiting")
  func decodedButNotYetDrawnIsWaiting() {
    let diagnostics = ConnectionDiagnostics.make(from: [
      inbound(["bytesReceived": 900_000, "packetsReceived": 1200, "framesDecoded": 5])
    ])
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 1, renderedFrames: 0) == .waiting)
  }

  @Test("No inbound video stream at all means the codec was never agreed")
  func noNegotiatedStream() {
    let diagnostics = ConnectionDiagnostics.make(from: candidatePair(local: "host", remote: "host", rtt: 0.004))
    #expect(!diagnostics.hasInboundVideoStream)
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30) == .notNegotiated)
  }

  @Test("A negotiated stream with no bytes means nothing is arriving")
  func noPacketsArriving() {
    let diagnostics = ConnectionDiagnostics.make(from: [inbound(["bytesReceived": 0, "framesDecoded": 0])])
    #expect(diagnostics.hasInboundVideoStream)
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30) == .noPackets)
  }

  @Test("Bytes arriving with no decoded frames points at the decoder")
  func notDecoding() {
    let diagnostics = ConnectionDiagnostics.make(from: [
      inbound(["bytesReceived": 900_000, "packetsReceived": 1200, "framesDecoded": 0])
    ])
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30) == .notDecoding)
  }

  @Test("An accepted video answer without RTP statistics is waiting for packets")
  func acceptedButNoStatistics() {
    var diagnostics = ConnectionDiagnostics()
    diagnostics.hasVideoTrack = true
    diagnostics.negotiatedDirection = "sendonly"
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30) == .noPackets)
    diagnostics.negotiatedDirection = "rejected"
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30) == .notNegotiated)
  }

  @Test("An idle SSRC does not hide the active video stream")
  func streamReplacement() {
    let idle = inbound(["bytesReceived": 0, "framesDecoded": 0])
    let active = StatisticEntry(id: "replacement", type: "inbound-rtp", values: [
      "mediaType": "video", "bytesReceived": 10_000, "framesDecoded": 10
    ])
    for entries in [[idle, active], [active, idle]] {
      let diagnostics = ConnectionDiagnostics.make(from: entries)
      #expect(diagnostics.bytesReceived == 10_000)
      #expect(diagnostics.framesDecoded == 10)
      #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 30, renderedFrames: 10) == .healthy)
    }
  }

  @Test("Nothing is called a fault during the first few seconds")
  func earlySecondsAreWaiting() {
    let diagnostics = ConnectionDiagnostics.make(from: [inbound(["bytesReceived": 0])])
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 1) == .waiting)
  }

  @Test("A disconnected session is never described as broken video")
  func disconnectedIsWaiting() {
    let diagnostics = ConnectionDiagnostics()
    #expect(diagnostics.verdict(isConnected: false, secondsSinceConnected: 60) == .waiting)
  }

  @Test("Candidate types describe the route in words")
  func routeDescription() {
    let direct = ConnectionDiagnostics.make(from: candidatePair(local: "host", remote: "host", rtt: 0.004))
    #expect(direct.routeLabel == "Direct (local network)")
    #expect(direct.roundTripMs == 4)

    let relayed = ConnectionDiagnostics.make(from: candidatePair(local: "relay", remote: "srflx", rtt: 0.08))
    #expect(relayed.routeLabel == "Relayed (TURN)")
    #expect(relayed.roundTripMs == 80)

    let traversed = ConnectionDiagnostics.make(from: candidatePair(local: "srflx", remote: "srflx", rtt: 0.02))
    #expect(traversed.routeLabel == "Direct (NAT traversal)")
  }

  @Test("A report with nothing useful in it does not crash or invent values")
  func emptyReport() {
    let diagnostics = ConnectionDiagnostics.make(from: [])
    #expect(diagnostics.bytesReceived == 0)
    #expect(diagnostics.videoCodec == nil)
    #expect(diagnostics.routeLabel == nil)
    #expect(diagnostics.resolutionLabel == nil)
  }

  @Test("Audio inbound stats are not mistaken for the video stream")
  func ignoresAudioStream() {
    let audio = StatisticEntry(id: "IT01A", type: "inbound-rtp", values: [
      "kind": "audio", "bytesReceived": 5000
    ])
    let diagnostics = ConnectionDiagnostics.make(from: [audio])
    #expect(!diagnostics.hasInboundVideoStream)
  }
}

@Suite("Answer SDP inspection")
struct AnswerSDPTests {
  private func answer(videoLine: String, direction: String?) -> String {
    var sdp = "v=0\r\no=- 1 1 IN IP4 0.0.0.0\r\ns=-\r\nt=0 0\r\n"
    sdp += videoLine + "\r\nc=IN IP4 0.0.0.0\r\na=mid:0\r\n"
    if let direction { sdp += "a=\(direction)\r\n" }
    sdp += "a=rtpmap:106 H264/90000\r\n"
    sdp += "m=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=mid:1\r\n"
    return sdp
  }

  @Test("A device that will send video answers sendonly")
  func sendonlyAnswer() {
    let sdp = answer(videoLine: "m=video 9 UDP/TLS/RTP/SAVPF 106", direction: "sendonly")
    #expect(SignalingMessage.videoDirection(inAnswer: sdp) == "sendonly")
  }

  @Test("A rejected video section shows up as port zero, not as a direction")
  func rejectedAnswer() {
    let sdp = answer(videoLine: "m=video 0 UDP/TLS/RTP/SAVPF 106", direction: "inactive")
    #expect(SignalingMessage.videoDirection(inAnswer: sdp) == "rejected")
  }

  @Test("An answer with no video section at all reports nothing")
  func noVideoSection() {
    let sdp = "v=0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=mid:0\r\n"
    #expect(SignalingMessage.videoDirection(inAnswer: sdp) == nil)
  }

  @Test("Directions belonging to a later section are not picked up")
  func doesNotLeakIntoNextSection() {
    var sdp = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 106\r\na=mid:0\r\n"
    sdp += "m=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=sendrecv\r\n"
    #expect(SignalingMessage.videoDirection(inAnswer: sdp) == "unspecified")
  }

  @Test("Line endings with bare newlines still parse")
  func bareNewlines() {
    let sdp = "v=0\nm=video 9 UDP/TLS/RTP/SAVPF 106\na=sendonly\n"
    #expect(SignalingMessage.videoDirection(inAnswer: sdp) == "sendonly")
  }
}

@Suite("SDP codec extraction")
struct SDPCodecTests {
  private func sdp(videoLines: [String]) -> String {
    var lines = ["v=0", "o=- 1 1 IN IP4 0.0.0.0", "s=-", "t=0 0"]
    lines.append(contentsOf: videoLines)
    lines.append(contentsOf: ["m=application 9 UDP/DTLS/SCTP webrtc-datachannel", "a=mid:1"])
    return lines.joined(separator: "\r\n")
  }

  @Test("H.264 alone is read back as offered")
  func singleCodec() {
    let offer = sdp(videoLines: [
      "m=video 9 UDP/TLS/RTP/SAVPF 106",
      "a=mid:0",
      "a=rtpmap:106 H264/90000"
    ])
    #expect(SignalingMessage.videoCodecs(inSDP: offer) == ["H264"])
  }

  @Test("Multiple offered codecs keep their order and drop duplicates")
  func multipleCodecs() {
    let offer = sdp(videoLines: [
      "m=video 9 UDP/TLS/RTP/SAVPF 106 108 96",
      "a=mid:0",
      "a=rtpmap:106 H264/90000",
      "a=rtpmap:108 H264/90000",
      "a=rtpmap:96 VP8/90000"
    ])
    #expect(SignalingMessage.videoCodecs(inSDP: offer) == ["H264", "VP8"])
  }

  @Test("Repair-stream codecs are not reported as video codecs")
  func ignoresRepairCodecs() {
    let offer = sdp(videoLines: [
      "m=video 9 UDP/TLS/RTP/SAVPF 106 107",
      "a=mid:0",
      "a=rtpmap:106 H264/90000",
      "a=rtpmap:107 rtx/90000"
    ])
    #expect(SignalingMessage.videoCodecs(inSDP: offer) == ["H264"])
  }

  @Test("An SDP with no video section yields no codecs")
  func noVideoSection() {
    let audioOnly = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\n"
    #expect(SignalingMessage.videoCodecs(inSDP: audioOnly).isEmpty)
  }

  @Test("Codecs from a later section are not attributed to video")
  func stopsAtNextSection() {
    let sdpText = sdp(videoLines: ["m=video 9 UDP/TLS/RTP/SAVPF 106", "a=mid:0", "a=rtpmap:106 H264/90000"])
      + "\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\n"
    #expect(SignalingMessage.videoCodecs(inSDP: sdpText) == ["H264"])
  }
}

@Suite("Picture verdict")
struct PictureVerdictTests {
  @Test("Frames reaching the view count as a picture before the statistics catch up")
  func renderedFramesWin() {
    let diagnostics = ConnectionDiagnostics()
    #expect(diagnostics.verdict(isConnected: true, secondsSinceConnected: 1, renderedFrames: 1) == .healthy)
  }
}
