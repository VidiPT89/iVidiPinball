import Foundation

/// What a flip did, from the strike until the ball was caught or lost.
struct FlipOutcome: Sendable {
    enum End: Hashable, Sendable {
        case caught(FlipperSide)
        case drained
        /// The ball found somewhere to rest. It goes back to the flipper it
        /// came from; a board should never make this useful.
        case stalled
    }

    struct Hit: Hashable, Sendable {
        /// Index in `PuzzleBoard.pieces`, or nil for the cabinet walls.
        let piece: Int?
        let frame: Int
        let point: Vec
    }

    var end: End
    var state: PuzzleState
    /// The ball's centre, `PuzzleSimulator.framesPerSecond` times a second.
    var path: [Vec] = []
    var hits: [Hit] = []
}

/// A small fixed-step ball simulation, kept apart from SpriteKit on purpose:
/// SpriteKit's solver depends on the frame rate and the screen size, and a
/// puzzle whose answer changes with the phone is not a puzzle.
struct PuzzleSimulator: Sendable {

    static let framesPerSecond = 60
    static let stepsPerFrame = 5
    /// How many bounces ahead the aiming line shows.
    static let aimingBounces = 3
    private static let dt = 1 / Double(framesPerSecond * stepsPerFrame)
    private static let gravity = 9.0
    private static let wallBounce = 0.58
    private static let grip = 0.985
    private static let maxFrames = framesPerSecond * 14
    private static let maxSpeed = 21.0

    let board: PuzzleBoard
    private let pieces: [PuzzlePiece]
    private let goals: [Bool]
    private let warps: [Int]

    init(board: PuzzleBoard) {
        self.board = board
        pieces = board.pieces + PuzzleBoard.frame
        goals = pieces.map(\.isGoal)
        warps = board.pieces.indices.filter { board.pieces[$0].kind == .warp }
    }

    /// Plays `flip` from `state`.
    ///
    /// - Parameters:
    ///   - recording: keep the path and the hits, for the screen. The solver
    ///     only wants the result.
    ///   - bounceLimit: stop at this many bounces, for the aiming line.
    func play(_ flip: Flip, from state: PuzzleState,
              recording: Bool = true, bounceLimit: Int = .max) -> FlipOutcome {
        var p = flip.origin(on: state.side)
        var v = flip.velocity(on: state.side)
        var now = state
        var outcome = FlipOutcome(end: .stalled, state: state)
        var touching: UInt64 = 0
        var fallingThrough = false
        var warpLock: Int?
        var bounces = 0
        if recording { outcome.path.append(p) }

        let r = PuzzleBoard.ballRadius
        let boardCount = board.pieces.count

        for frame in 1...Self.maxFrames {
            for _ in 0..<Self.stepsPerFrame {
                v.y -= Self.gravity * Self.dt
                let speed = v.length
                if speed > Self.maxSpeed { v = v * (Self.maxSpeed / speed) }
                p.x += v.x * Self.dt
                p.y += v.y * Self.dt

                if v.y < 0, p.y < PuzzleBoard.catchY {
                    if recording { outcome.path.append(p) }
                    let lost = abs(p.x - PuzzleBoard.width / 2) < PuzzleBoard.drainHalfWidth
                        || (board.outlanes && (p.x < PuzzleBoard.outlaneWidth
                            || p.x > PuzzleBoard.width - PuzzleBoard.outlaneWidth))
                    if lost {
                        // A lost ball undoes the flip. It still counts.
                        outcome.end = .drained
                        outcome.state = state
                        // Unless it had already finished the job.
                        if board.isSolved(now) { outcome.state = now }
                    } else {
                        now.side = p.x < PuzzleBoard.width / 2 ? .left : .right
                        outcome.end = .caught(now.side)
                        outcome.state = now
                    }
                    return outcome
                }

                var stillTouching: UInt64 = 0
                for index in pieces.indices {
                    let piece = pieces[index]
                    if piece.kind == .door, now.doorsOpen { continue }
                    if piece.kind == .drop, now.isLit(index) { continue }

                    // The nearest point of the piece to the ball.
                    var near = piece.a
                    if let b = piece.b {
                        let edge = Vec(b.x - near.x, b.y - near.y)
                        let t = ((p.x - near.x) * edge.x + (p.y - near.y) * edge.y)
                            / (edge.x * edge.x + edge.y * edge.y)
                        let k = t < 0 ? 0 : (t > 1 ? 1 : t)
                        near = Vec(near.x + edge.x * k, near.y + edge.y * k)
                    }
                    let dx = p.x - near.x, dy = p.y - near.y
                    let d2 = dx * dx + dy * dy
                    let sensor = piece.kind == .lane || piece.kind == .key || piece.kind == .warp
                    // A sensor fires when the middle of the ball is over it.
                    let reach = sensor ? piece.radius : piece.radius + r
                    if d2 >= reach * reach {
                        if piece.kind == .oneWay { fallingThrough = false }
                        if warpLock == index { warpLock = nil }
                        continue
                    }

                    if sensor {
                        switch piece.kind {
                        case .lane where !now.isLit(index):
                            now.lit |= 1 << UInt64(index)
                            if recording { outcome.hits.append(.init(piece: index, frame: frame, point: p)) }
                        case .key where !now.doorsOpen:
                            now.doorsOpen = true
                            if recording { outcome.hits.append(.init(piece: index, frame: frame, point: p)) }
                        case .warp where warpLock != index:
                            guard let exit = warps.first(where: { $0 != index }) else { break }
                            if recording { outcome.hits.append(.init(piece: index, frame: frame, point: p)) }
                            p = pieces[exit].a
                            warpLock = exit
                            bounces += 1
                        default:
                            break
                        }
                        continue
                    }

                    if piece.kind == .oneWay {
                        if fallingThrough { continue }
                        if dy > 0 { fallingThrough = true; continue }
                    }

                    let d = max(d2.squareRoot(), 1e-9)
                    let n = Vec(dx / d, dy / d)
                    p.x = near.x + n.x * reach
                    p.y = near.y + n.y * reach
                    let into = v.dot(n)
                    if into < 0 {
                        var out = -into * Self.wallBounce
                        if into < -0.8 {
                            if piece.kind == .bumper { out = max(out, 10.5) }
                            if piece.kind == .rubber { out = max(out, 8) }
                        }
                        let slide = Vec(v.x - n.x * into, v.y - n.y * into)
                        v = Vec(slide.x * Self.grip + n.x * out, slide.y * Self.grip + n.y * out)
                    }

                    // Rolling along a wall is one touch, not one per step.
                    let bit: UInt64 = 1 << UInt64(index)
                    stillTouching |= bit
                    guard touching & bit == 0 else { continue }
                    if recording {
                        outcome.hits.append(.init(piece: index < boardCount ? index : nil,
                                                  frame: frame, point: near))
                    }
                    if goals[index] { now.lit |= bit }
                    bounces += 1
                }
                touching = stillTouching
                if bounces >= bounceLimit {
                    outcome.path.append(p)
                    outcome.state = now
                    return outcome
                }
            }
            if recording { outcome.path.append(p) }
        }

        outcome.state = now
        outcome.state.side = state.side
        return outcome
    }
}
