import Foundation

// Stop-Time: pinball played one flip at a time.
//
// The ball is always caught on a flipper, time stops, and the player decides
// where along the blade to strike it and how hard. Nothing here is random and
// nothing depends on the screen, so the same flip from the same position
// always ends the same way. That is what makes it a puzzle: a board can be
// reasoned about, and `PuzzleSolver` can prove the fewest flips it takes.

struct Vec: Codable, Hashable, Sendable {
    var x: Double
    var y: Double

    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    /// Two numbers in the level file, not a keyed object.
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        x = try c.decode(Double.self)
        y = try c.decode(Double.self)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x)
        try c.encode(y)
    }

    var length: Double { (x * x + y * y).squareRoot() }
    static func + (a: Vec, b: Vec) -> Vec { Vec(a.x + b.x, a.y + b.y) }
    static func - (a: Vec, b: Vec) -> Vec { Vec(a.x - b.x, a.y - b.y) }
    static func * (a: Vec, k: Double) -> Vec { Vec(a.x * k, a.y * k) }
    func dot(_ o: Vec) -> Double { x * o.x + y * o.y }
}

/// One thing on a board. `a` and `b` are the ends of a straight piece; round
/// pieces only use `a`.
struct PuzzlePiece: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case wall, rubber, post, bumper
        /// Goals: every one of them has to be lit.
        case target, drop, lane
        /// Rolling over a key opens the doors for good.
        case key, door
        /// Lets the ball down, never up.
        case oneWay
        /// Two of these on a board: in at one, out at the other.
        case warp
    }

    var kind: Kind
    var a: Vec
    var b: Vec?

    var isGoal: Bool { kind == .target || kind == .drop || kind == .lane }

    var radius: Double {
        switch kind {
        case .post:   return 0.22
        case .bumper: return 0.62
        case .lane:   return 0.42
        case .key:    return 0.42
        case .warp:   return 0.46
        default:      return PuzzleBoard.pieceHalfWidth
        }
    }

    var centre: Vec { b.map { (a + $0) * 0.5 } ?? a }
}

struct PuzzleBoard: Codable, Hashable, Sendable {

    static let width = 10.0
    static let height = 16.0
    static let ballRadius = 0.28
    static let pieceHalfWidth = 0.07
    /// Below this, on the way down, the ball has reached the flippers.
    static let catchY = 2.15
    /// Half the width of the gap between the flipper tips.
    static let drainHalfWidth = 0.62
    /// The outlanes, on boards that have them.
    static let outlaneWidth = 0.95

    var id: String
    var pieces: [PuzzlePiece]
    /// Whether the two edges drain the ball as well as the middle.
    var outlanes = false
    var start: FlipperSide = .left
    /// The fewest flips that light everything, proved by `PuzzleSolver`.
    var par = 0

    var goalIndices: [Int] { pieces.indices.filter { pieces[$0].isGoal } }

    /// The cabinet itself, the same on every board.
    static let frame: [PuzzlePiece] = [
        PuzzlePiece(kind: .wall, a: Vec(0, 0), b: Vec(0, 14.6)),
        PuzzlePiece(kind: .wall, a: Vec(0, 14.6), b: Vec(1.4, 16)),
        PuzzlePiece(kind: .wall, a: Vec(1.4, 16), b: Vec(8.6, 16)),
        PuzzlePiece(kind: .wall, a: Vec(8.6, 16), b: Vec(10, 14.6)),
        PuzzlePiece(kind: .wall, a: Vec(10, 14.6), b: Vec(10, 0)),
    ]
}

enum FlipperSide: String, Codable, Hashable, Sendable {
    case left, right

    /// The pivot and the tip of the resting blade.
    var pivot: Vec { self == .left ? Vec(2.55, 1.95) : Vec(7.45, 1.95) }
    var tip: Vec { self == .left ? Vec(4.2, 1.3) : Vec(5.8, 1.3) }
    var other: FlipperSide { self == .left ? .right : .left }
}

enum FlipPower: Int, CaseIterable, Codable, Hashable, Sendable {
    case tap, half, full

    var speed: Double {
        switch self {
        case .tap:  return 9.5
        case .half: return 14
        case .full: return 19
        }
    }
}

/// The player's whole move. The blade is divided into notches rather than
/// being continuous, so the solver looks at exactly the flips a player has.
struct Flip: Codable, Hashable, Sendable {
    static let notches = 41

    var notch: Int
    var power: FlipPower

    static let all: [Flip] = FlipPower.allCases.flatMap { power in
        (0..<notches).map { Flip(notch: $0, power: power) }
    }

    /// 0 at the pivot, 1 at the tip.
    var blade: Double { Double(notch) / Double(Flip.notches - 1) }

    func origin(on side: FlipperSide) -> Vec {
        let along = side.tip - side.pivot
        let unit = along * (1 / along.length)
        let up = side == .left ? Vec(-unit.y, unit.x) : Vec(unit.y, -unit.x)
        return side.pivot + along * blade + up * (PuzzleBoard.ballRadius + 0.14)
    }

    /// As on a real flipper: struck near the pivot the ball goes up its own
    /// side (a backhand), struck near the tip it goes right across.
    func velocity(on side: FlipperSide) -> Vec {
        let degrees = 112 - 76 * blade
        // Rounded, so a last-digit difference between maths libraries cannot
        // grow into a different shot.
        let round = { (v: Double) in (v * 1e9).rounded() / 1e9 }
        let x = round(cos(degrees * .pi / 180)) * power.speed
        let y = round(sin(degrees * .pi / 180)) * power.speed
        return Vec(side == .left ? x : -x, y)
    }
}

/// Everything that can change between two flips.
struct PuzzleState: Codable, Hashable, Sendable {
    var side: FlipperSide
    /// One bit per piece: goals that are lit.
    var lit: UInt64 = 0
    var doorsOpen = false

    func isLit(_ index: Int) -> Bool { lit & (1 << UInt64(index)) != 0 }
}

extension PuzzleBoard {
    var initialState: PuzzleState { PuzzleState(side: start) }

    var goalMask: UInt64 { goalIndices.reduce(0) { $0 | (1 << UInt64($1)) } }

    func isSolved(_ state: PuzzleState) -> Bool { state.lit & goalMask == goalMask }
}
