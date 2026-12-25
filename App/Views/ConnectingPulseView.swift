import SwiftUI

/// The device photo with rings radiating out from it while a connection is made,
/// like a signal going out and looking for an answer.
struct ConnectingPulseView: View {
  var tint: Color
  var isActive: Bool = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let ringCount = 3
  private static let cycle: TimeInterval = 2.4

  var body: some View {
    TimelineView(.animation(paused: !isActive || reduceMotion)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      ZStack {
        ForEach(0..<Self.ringCount, id: \.self) { index in
          let progress = ringProgress(time: time, index: index)
          Circle()
            .stroke(tint.opacity(0.5 * (1 - progress)), lineWidth: 1.5)
            .frame(width: 84, height: 84)
            .scaleEffect(1 + progress * 1.4)
        }

        Image("JetKVMDevice")
          .resizable()
          .scaledToFill()
          .frame(width: 84, height: 84)
          .clipShape(Circle())
          .overlay { Circle().stroke(tint.opacity(0.5), lineWidth: 2) }
          .scaleEffect(breath(time: time))
          .shadow(color: tint.opacity(0.45), radius: 18)
      }
    }
    .frame(width: 210, height: 210)
    .accessibilityHidden(true)
  }

  private func ringProgress(time: TimeInterval, index: Int) -> Double {
    guard isActive, !reduceMotion else { return 0.35 + Double(index) * 0.2 }
    let offset = Double(index) / Double(Self.ringCount)
    return (time / Self.cycle + offset).truncatingRemainder(dividingBy: 1)
  }

  private func breath(time: TimeInterval) -> CGFloat {
    guard isActive, !reduceMotion else { return 1 }
    return 1 + 0.03 * CGFloat(sin(time * 2 * .pi / Self.cycle))
  }
}
