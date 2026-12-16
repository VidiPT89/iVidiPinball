import SwiftUI

/// The colours of a board: a workshop drawing on blue paper, in both themes.
enum Blueprint {
    static let paper = Color(platform: .hex(0x0F2C4D))
    static let paperDeep = Color(platform: .hex(0x0A1F38))
    static let chalk = Color(platform: .hex(0xDCEBFA))
    static let goal = Color(platform: .hex(0xFCBB00))
    static let bumper = Color(platform: .hex(0x5CD6E8))
    static let rubber = Color(platform: .hex(0xFF7A90))
    static let key = Color(platform: .hex(0x6EE7A0))
    static let warp = Color(platform: .hex(0xC39BFF))
    static let danger = Color(platform: .hex(0xFF5C5C))
}

/// Board units, y up, to canvas points.
struct BoardPen {
    let scale: Double
    let origin: CGPoint

    init(size: CGSize) {
        scale = min(size.width / PuzzleBoard.width, size.height / PuzzleBoard.height)
        origin = CGPoint(x: (size.width - PuzzleBoard.width * scale) / 2,
                         y: (size.height + PuzzleBoard.height * scale) / 2)
    }

    func point(_ v: Vec) -> CGPoint {
        CGPoint(x: origin.x + v.x * scale, y: origin.y - v.y * scale)
    }

    func circle(_ c: Vec, _ r: Double) -> Path {
        let p = point(c)
        return Path(ellipseIn: CGRect(x: p.x - r * scale, y: p.y - r * scale,
                                      width: r * 2 * scale, height: r * 2 * scale))
    }

    func path(_ points: [Vec]) -> Path {
        var path = Path()
        path.addLines(points.map(point))
        return path
    }
}

/// Draws a board. Used full size to play on and small as a picture of itself.
struct PuzzleBoardCanvas: View {

    let board: PuzzleBoard
    var state: PuzzleState
    var ball: Vec?
    var trail: [Vec] = []
    var aim: FlipOutcome?
    var raised: FlipperSide?
    var flashing: Int?
    var isThumbnail = false

    var body: some View {
        Canvas { context, size in
            let pen = BoardPen(size: size)
            drawPaper(context, pen)
            drawDrains(context, pen)
            for piece in PuzzleBoard.frame { line(context, pen, piece, Blueprint.chalk, 0.16) }
            for index in board.pieces.indices { draw(index, context, pen) }
            drawAim(context, pen)
            drawFlippers(context, pen)
            drawBall(context, pen)
        }
        .aspectRatio(PuzzleBoard.width / PuzzleBoard.height, contentMode: .fit)
        .background(Blueprint.paperDeep)
    }

    // MARK: - Paper

    private func drawPaper(_ context: GraphicsContext, _ pen: BoardPen) {
        let sheet = CGRect(x: pen.origin.x, y: pen.origin.y - PuzzleBoard.height * pen.scale,
                           width: PuzzleBoard.width * pen.scale, height: PuzzleBoard.height * pen.scale)
        context.fill(Path(sheet), with: .linearGradient(
            Gradient(colors: [Blueprint.paper, Blueprint.paperDeep]),
            startPoint: CGPoint(x: sheet.midX, y: sheet.minY),
            endPoint: CGPoint(x: sheet.midX, y: sheet.maxY)))
        guard !isThumbnail else { return }
        for x in 1..<Int(PuzzleBoard.width) {
            context.stroke(pen.path([Vec(Double(x), 0), Vec(Double(x), 16)]),
                           with: .color(Blueprint.chalk.opacity(x == 5 ? 0.12 : 0.06)), lineWidth: 1)
        }
        for y in 1..<Int(PuzzleBoard.height) {
            context.stroke(pen.path([Vec(0, Double(y)), Vec(10, Double(y))]),
                           with: .color(Blueprint.chalk.opacity(0.06)), lineWidth: 1)
        }
    }

    /// Where the ball is lost, hatched in red.
    private func drawDrains(_ context: GraphicsContext, _ pen: BoardPen) {
        let middle = PuzzleBoard.width / 2
        var gaps = [(middle - PuzzleBoard.drainHalfWidth, middle + PuzzleBoard.drainHalfWidth)]
        if board.outlanes {
            gaps.append((0, PuzzleBoard.outlaneWidth))
            gaps.append((PuzzleBoard.width - PuzzleBoard.outlaneWidth, PuzzleBoard.width))
        }
        for (from, to) in gaps {
            var hatch = context
            let top = 0.95
            hatch.clip(to: pen.path([Vec(from, 0), Vec(from, top), Vec(to, top), Vec(to, 0)]))
            var x = from - top
            while x < to {
                hatch.stroke(pen.path([Vec(x, 0), Vec(x + top, top)]),
                             with: .color(Blueprint.danger.opacity(0.8)),
                             lineWidth: max(1, pen.scale * 0.07))
                x += 0.3
            }
        }
        let inner = board.outlanes ? PuzzleBoard.outlaneWidth : 0
        for side in [FlipperSide.left, .right] {
            let edge = side == .left ? inner : PuzzleBoard.width - inner
            let floor = [Vec(edge, 2.3), side.pivot]
            context.stroke(pen.path(floor), with: .color(Blueprint.chalk),
                           style: StrokeStyle(lineWidth: pen.scale * 0.14, lineCap: .round))
            if board.outlanes {
                context.stroke(pen.path([Vec(edge, 0), Vec(edge, 2.3)]), with: .color(Blueprint.chalk),
                               style: StrokeStyle(lineWidth: pen.scale * 0.14, lineCap: .round))
            }
        }
    }

    // MARK: - Pieces

    private func line(_ context: GraphicsContext, _ pen: BoardPen, _ piece: PuzzlePiece,
                      _ color: Color, _ width: Double, dash: [CGFloat] = []) {
        guard let b = piece.b else { return }
        context.stroke(pen.path([piece.a, b]), with: .color(color),
                       style: StrokeStyle(lineWidth: width * pen.scale, lineCap: .round, dash: dash))
    }

    private func draw(_ index: Int, _ context: GraphicsContext, _ pen: BoardPen) {
        let piece = board.pieces[index]
        let lit = state.isLit(index)
        let flash = flashing == index
        let hair = max(1, pen.scale * 0.07)

        switch piece.kind {
        case .wall:
            line(context, pen, piece, Blueprint.chalk, 0.16)

        case .rubber:
            line(context, pen, piece, Blueprint.rubber.opacity(0.35), flash ? 0.62 : 0.4)
            line(context, pen, piece, Blueprint.rubber, 0.18)

        case .post:
            context.fill(pen.circle(piece.a, piece.radius), with: .color(Blueprint.chalk))

        case .bumper:
            context.fill(pen.circle(piece.a, piece.radius),
                         with: .color(Blueprint.bumper.opacity(flash ? 0.75 : 0.22)))
            context.stroke(pen.circle(piece.a, piece.radius), with: .color(Blueprint.bumper),
                           lineWidth: hair * 1.6)
            context.stroke(pen.circle(piece.a, piece.radius * 0.5), with: .color(Blueprint.bumper),
                           lineWidth: hair)

        case .target:
            if lit {
                line(context, pen, piece, Blueprint.goal.opacity(0.16), 1.0)
                line(context, pen, piece, Blueprint.goal.opacity(0.35), 0.6)
            }
            line(context, pen, piece, Blueprint.goal, 0.26)
            if !lit { line(context, pen, piece, Blueprint.paperDeep, 0.13) }

        case .drop:
            if lit {
                line(context, pen, piece, Blueprint.goal.opacity(0.45), 0.08,
                     dash: [pen.scale * 0.12, pen.scale * 0.2])
            } else {
                line(context, pen, piece, Blueprint.goal, 0.3)
                line(context, pen, piece, Blueprint.paperDeep, 0.15)
                context.fill(pen.circle(piece.centre, 0.13), with: .color(Blueprint.goal))
            }

        case .lane:
            if lit {
                context.fill(pen.circle(piece.a, piece.radius * 1.45),
                             with: .color(Blueprint.goal.opacity(0.28)))
                context.fill(pen.circle(piece.a, piece.radius), with: .color(Blueprint.goal))
            } else {
                context.stroke(pen.circle(piece.a, piece.radius), with: .color(Blueprint.goal),
                               style: StrokeStyle(lineWidth: hair * 1.5))
                context.fill(pen.circle(piece.a, 0.09), with: .color(Blueprint.goal))
            }

        case .key:
            let color = Blueprint.key.opacity(state.doorsOpen ? 0.35 : 1)
            context.stroke(pen.circle(piece.a, piece.radius), with: .color(color), lineWidth: hair * 1.5)
            symbol("key.fill", at: piece.a, size: 0.42, color: color, context, pen)

        case .door:
            if state.doorsOpen {
                line(context, pen, piece, Blueprint.key.opacity(0.3), 0.06,
                     dash: [pen.scale * 0.1, pen.scale * 0.25])
            } else {
                line(context, pen, piece, Blueprint.key, 0.22)
                symbol("lock.fill", at: piece.centre + Vec(0, 0.5), size: 0.42,
                       color: Blueprint.key, context, pen)
            }

        case .oneWay:
            line(context, pen, piece, Blueprint.chalk.opacity(0.8), 0.1,
                 dash: [pen.scale * 0.25, pen.scale * 0.2])
            for offset in [-0.6, 0, 0.6] {
                let c = piece.centre + Vec(offset, 0.12)
                context.stroke(pen.path([c + Vec(-0.16, 0.36), c + Vec(0, 0.18), c + Vec(0.16, 0.36)]),
                               with: .color(Blueprint.chalk.opacity(0.8)), lineWidth: hair)
            }

        case .warp:
            for (ring, opacity) in [(1.0, 1.0), (0.66, 0.7), (0.33, 0.9)] {
                context.stroke(pen.circle(piece.a, piece.radius * ring),
                               with: .color(Blueprint.warp.opacity(opacity)),
                               lineWidth: hair * (flash ? 2 : 1.2))
            }
        }
    }

    private func symbol(_ name: String, at centre: Vec, size: Double, color: Color,
                        _ context: GraphicsContext, _ pen: BoardPen) {
        let text = Text(Image(systemName: name))
            .font(.system(size: size * pen.scale, weight: .bold))
            .foregroundStyle(color)
        context.draw(text, at: pen.point(centre))
    }

    // MARK: - The flip

    private func drawAim(_ context: GraphicsContext, _ pen: BoardPen) {
        guard let aim, aim.path.count > 1 else { return }
        // A warp breaks the line: in at one end, out at the other.
        var runs: [[Vec]] = [[]]
        for point in aim.path {
            if let last = runs[runs.count - 1].last, (point - last).length > 0.8 { runs.append([]) }
            runs[runs.count - 1].append(point)
        }
        for run in runs {
            context.stroke(pen.path(run), with: .color(Blueprint.chalk.opacity(0.85)),
                           style: StrokeStyle(lineWidth: max(1.5, pen.scale * 0.08), lineCap: .round,
                                              dash: [0.1, pen.scale * 0.26]))
        }
        if let end = aim.path.last {
            context.stroke(pen.circle(end, PuzzleBoard.ballRadius),
                           with: .color(Blueprint.chalk.opacity(0.7)), lineWidth: 1.2)
        }
    }

    private func drawFlippers(_ context: GraphicsContext, _ pen: BoardPen) {
        for side in [FlipperSide.left, .right] {
            let tip = raised == side ? Vec(side.tip.x, side.pivot.y + 0.62) : side.tip
            let active = !isThumbnail && state.side == side
            context.stroke(pen.path([side.pivot, tip]),
                           with: .color(active ? Blueprint.goal : Blueprint.chalk),
                           style: StrokeStyle(lineWidth: pen.scale * 0.3, lineCap: .round))
            context.fill(pen.circle(side.pivot, 0.09), with: .color(Blueprint.paperDeep))
        }
    }

    private func drawBall(_ context: GraphicsContext, _ pen: BoardPen) {
        for (index, point) in trail.enumerated() {
            let age = Double(index + 1) / Double(trail.count + 1)
            context.fill(pen.circle(point, PuzzleBoard.ballRadius * age * 0.7),
                         with: .color(Blueprint.chalk.opacity(age * 0.25)))
        }
        guard let ball else { return }
        let r = PuzzleBoard.ballRadius * pen.scale
        let p = pen.point(ball)
        context.fill(pen.circle(ball, PuzzleBoard.ballRadius), with: .radialGradient(
            Gradient(colors: [.white, Color(platform: .hex(0xB8C4D2)), Color(platform: .hex(0x5E6B7C))]),
            center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.35), startRadius: 0, endRadius: r * 1.5))
    }
}
