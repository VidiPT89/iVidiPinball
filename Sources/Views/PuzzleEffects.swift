import SwiftUI

/// Sparks where the ball struck something.
struct PuzzleBurst: Identifiable {
    static let lifetime: TimeInterval = 0.7

    let id = UUID()
    let point: Vec
    let kind: PuzzlePiece.Kind
    /// A goal lighting up, rather than a bounce.
    let isBig: Bool
    let start = Date()

    var color: Color {
        switch kind {
        case .target, .drop, .lane: return Blueprint.goal
        case .bumper: return Blueprint.bumper
        case .rubber: return Blueprint.rubber
        case .key, .door: return Blueprint.key
        case .warp: return Blueprint.warp
        default: return Blueprint.chalk
        }
    }
}

/// Draws the sparks over the board. Where each one is follows from its age
/// alone, so nothing has to be stepped, and the clock stops when there are none.
struct PuzzleSparks: View {
    let bursts: [PuzzleBurst]

    var body: some View {
        TimelineView(.animation(paused: bursts.isEmpty)) { timeline in
            Canvas { context, size in
                let pen = BoardPen(size: size)
                for burst in bursts {
                    let age = timeline.date.timeIntervalSince(burst.start) / PuzzleBurst.lifetime
                    if (0..<1).contains(age) { draw(burst, age, context, pen) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ burst: PuzzleBurst, _ age: Double, _ context: GraphicsContext, _ pen: BoardPen) {
        let out = 1 - (1 - age) * (1 - age)
        let reach = burst.isBig ? 1.9 : 0.85
        let count = burst.isBig ? 14 : 7
        context.stroke(pen.circle(burst.point, 0.25 + out * reach * 0.7),
                       with: .color(burst.color.opacity((1 - age) * 0.6)),
                       lineWidth: pen.scale * 0.1 * (1 - age))
        for index in 0..<count {
            let angle = (Double(index) + 0.35) / Double(count) * 2 * .pi
            let far = reach * (index.isMultiple(of: 2) ? 1 : 0.68) * out
            let spot = burst.point + Vec(cos(angle) * far, sin(angle) * far - age * age * 0.5)
            context.fill(pen.circle(spot, 0.1 * (1 - age)), with: .color(burst.color.opacity(1 - age * 0.6)))
        }
    }
}

/// Falling paper for a board solved in the fewest flips there are.
struct PuzzleConfetti: View {
    @State private var start = Date()
    @State private var isOver = false
    private static let duration: TimeInterval = 3.2
    private static let colors = [Blueprint.goal, Blueprint.bumper, Blueprint.rubber, Blueprint.key, Blueprint.warp]

    var body: some View {
        TimelineView(.animation(paused: isOver)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSince(start)
                guard time < Self.duration else { return }
                var random = PuzzleRandom(seed: 7)
                for index in 0..<70 {
                    let x = Double(random.pick(1000)) / 1000
                    let delay = Double(random.pick(700)) / 1000
                    let speed = 0.45 + Double(random.pick(400)) / 1000
                    let sway = Double(random.pick(628)) / 100
                    let age = time - delay
                    guard age > 0 else { continue }
                    var piece = context
                    piece.opacity = min(1, max(0, (Self.duration - time) / 0.6))
                    piece.translateBy(x: x * size.width + sin(age * 3 + sway) * 14,
                                      y: (age * speed) * size.height - 12)
                    piece.rotate(by: .radians(age * 4 + sway))
                    piece.fill(Path(CGRect(x: -4, y: -2.5, width: 8, height: 5)),
                               with: .color(Self.colors[index % Self.colors.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            start = Date()
            try? await Task.sleep(for: .seconds(Self.duration))
            isOver = true
        }
    }
}
