import SwiftUI

/// Animated dashed circle based on Lucide's CircleDashedIcon
struct CircleDashedIcon: View {
    var lineWidth: CGFloat = 2
    @State private var isAnimating = false
    
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Circle()
                    .trim(from: 0, to: 0.0608)
                    .rotation(.degrees(Double(i) * 45 - 10.95))
                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    .opacity(isAnimating ? 1 : 0)
                    .animation(
                        .easeInOut(duration: 0.6)
                        .delay(Double(i) * 0.08)
                        .repeatForever(autoreverses: true),
                        value: isAnimating
                    )
            }
        }
        .padding(lineWidth / 2) // Account for stroke bleeding outside bounds
        .aspectRatio(1, contentMode: .fit)
        .onAppear { isAnimating = true }
    }
}

/// Animated spinning circle based on Lucide's LoaderCircleIcon
struct LoaderCircleIcon: View {
    var lineWidth: CGFloat = 2
    @State private var isAnimating = false
    
    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .rotationEffect(.degrees(isAnimating ? 360 : 0))
            .animation(
                .linear(duration: 0.8).repeatForever(autoreverses: false),
                value: isAnimating
            )
            .padding(lineWidth / 2)
            .aspectRatio(1, contentMode: .fit)
            .onAppear { isAnimating = true }
    }
}
