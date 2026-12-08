import Foundation

/// Finds the fewest flips that light a whole board, by trying every flip a
/// player could make, breadth first. The answer is the board's par, and the
/// first flip of it is the hint.
struct PuzzleSolver: Sendable {

    let simulator: PuzzleSimulator

    init(board: PuzzleBoard) { simulator = PuzzleSimulator(board: board) }

    struct Solution: Sendable {
        var flips: [Flip]
        /// How many different flips finish the board from the last position,
        /// a rough measure of how forgiving it is.
        var finishers: Int
    }

    /// The shortest solution from `start`, or nil when there is none within
    /// `maxFlips`, the search was cancelled, or it outgrew `maxStates`.
    func solve(from start: PuzzleState, maxFlips: Int = 8, maxStates: Int = 4000) -> Solution? {
        let board = simulator.board
        if board.isSolved(start) { return Solution(flips: [], finishers: 0) }

        var cameFrom: [PuzzleState: (PuzzleState, Flip)] = [:]
        var seen: Set<PuzzleState> = [start]
        var frontier = [start]

        for _ in 0..<maxFlips {
            var next: [PuzzleState] = []
            for state in frontier {
                if Task.isCancelled { return nil }
                var winners: [Flip] = []
                for flip in Flip.all {
                    let result = simulator.play(flip, from: state, recording: false)
                    if board.isSolved(result.state) {
                        winners.append(flip)
                        continue
                    }
                    guard result.end != .drained, seen.insert(result.state).inserted else { continue }
                    cameFrom[result.state] = (state, flip)
                    next.append(result.state)
                }
                if !winners.isEmpty {
                    var flips = [Self.steadiest(winners)]
                    var step = state
                    while let (previous, flip) = cameFrom[step] {
                        flips.insert(flip, at: 0)
                        step = previous
                    }
                    return Solution(flips: flips, finishers: winners.count)
                }
                if seen.count > maxStates { return nil }
            }
            // Try the positions with most already lit first.
            frontier = next.sorted { $0.lit.nonzeroBitCount > $1.lit.nonzeroBitCount }
            if frontier.isEmpty { return nil }
        }
        return nil
    }

    /// The winner in the middle of the longest run of neighbouring notches.
    private static func steadiest(_ flips: [Flip]) -> Flip {
        var best = flips[0], bestRun = 0, run: [Flip] = []
        for flip in flips {
            if let last = run.last, last.power == flip.power, last.notch + 1 == flip.notch {
                run.append(flip)
            } else {
                run = [flip]
            }
            if run.count > bestRun {
                bestRun = run.count
                best = run[run.count / 2]
            }
        }
        return best
    }

    /// How many flips a player takes who only believes the aiming line:
    /// always the flip that shows most, never one already tried from the same
    /// position. The solver sees every bounce to the end and a person does
    /// not, so a board this player cannot finish is luck rather than planning.
    func flipsByAimingLine(limit: Int) -> Int? {
        let board = simulator.board
        var state = board.initialState
        var tried: [PuzzleState: Set<Flip>] = [:]

        for count in 1...limit {
            var best: (score: Int, run: [Flip]) = (.min, [])
            var run: [Flip] = []
            var runScore = Int.min
            for flip in Flip.all where !(tried[state]?.contains(flip) ?? false) {
                let seen = simulator.play(flip, from: state, bounceLimit: PuzzleSimulator.aimingBounces)
                var score = (seen.state.lit & ~state.lit).nonzeroBitCount * 10
                if seen.state.doorsOpen, !state.doorsOpen { score += 8 }
                if seen.hits.contains(where: { $0.piece.map { board.pieces[$0].kind == .warp } ?? false }) {
                    score += 3
                }
                if seen.end == .drained { score -= 20 }
                if case .caught(let side) = seen.end, side != state.side { score += 1 }
                if score == runScore, let last = run.last, last.notch + 1 == flip.notch {
                    run.append(flip)
                } else {
                    run = [flip]
                    runScore = score
                }
                if score > best.score || (score == best.score && run.count > best.run.count) {
                    best = (score, run)
                }
            }
            guard !best.run.isEmpty else { return nil }
            let flip = best.run[best.run.count / 2]
            tried[state, default: []].insert(flip)
            state = simulator.play(flip, from: state, recording: false).state
            if board.isSolved(state) { return count }
        }
        return nil
    }
}
