import Observation
import SwiftUI

/// One board being played. Time only moves while a flip is being played out;
/// the rest of the time the player is thinking and nothing changes.
@MainActor
@Observable
final class PuzzleModel {

    enum Phase: Equatable { case aiming, rolling, solved }

    enum Notice: Equatable { case drained, stalled, noHint }

    let board: PuzzleBoard
    private let simulator: PuzzleSimulator

    private(set) var phase = Phase.aiming
    /// The position the flip is made from.
    private(set) var state: PuzzleState
    /// What the board shows: runs ahead of `state` while the ball is rolling.
    private(set) var shown: PuzzleState
    private(set) var flips = 0
    private(set) var usedHint = false
    private(set) var isThinking = false
    private(set) var notice: Notice?
    private(set) var ball: Vec
    /// The last moments of the ball's path, drawn as a trail.
    private(set) var trail: [Vec] = []
    private(set) var aim: FlipOutcome
    /// The rest of the roll is being shown faster.
    private(set) var isHurried = false
    private(set) var raisedFlipper: FlipperSide?
    /// The piece struck most recently, to flash it.
    private(set) var flashing: Int?
    /// Sparks still in the air.
    private(set) var bursts: [PuzzleBurst] = []
    /// How each flip went, in the form `PuzzleProgress.log` keeps it.
    private(set) var log: [Int] = []

    /// Aimed well across the table to begin with, so that no board opens
    /// with its answer already lined up.
    static let openingFlip = Flip(notch: 37, power: .half)

    var flip = PuzzleModel.openingFlip {
        didSet { if flip != oldValue { refreshAim() } }
    }

    private var history: [PuzzleState] = []
    private var rolling: Task<Void, Never>?
    private var thinking: Task<Void, Never>?

    @ObservationIgnored var audio: AudioEngine?
    @ObservationIgnored var haptics: HapticsEngine?
    @ObservationIgnored var onSolved: ((PuzzleRecord) -> Void)?
    /// Called with what to remember whenever it changes, nil for nothing.
    @ObservationIgnored var onProgress: ((PuzzleProgress?) -> Void)?

    init(board: PuzzleBoard, resuming progress: PuzzleProgress? = nil) {
        self.board = board
        simulator = PuzzleSimulator(board: board)
        let start = progress?.state ?? board.initialState
        if let progress {
            history = progress.history
            flips = progress.flips
            usedHint = progress.usedHint
            log = progress.log
        }
        state = start
        shown = start
        let first = Self.openingFlip
        aim = simulator.play(first, from: start, bounceLimit: PuzzleSimulator.aimingBounces)
        ball = first.origin(on: start.side)
    }

    var goalCount: Int { board.goalIndices.count }
    var litCount: Int { (shown.lit & board.goalMask).nonzeroBitCount }
    var canUndo: Bool { phase == .aiming && !history.isEmpty }
    var stars: Int { board.stars(flips: flips, usedHint: usedHint) }
    var isPerfect: Bool { flips == board.par && !usedHint }

    // MARK: - Moves

    func step(notches: Int) {
        guard phase == .aiming else { return }
        flip.notch = max(0, min(Flip.notches - 1, flip.notch + notches))
    }

    func step(power: Int) {
        guard phase == .aiming else { return }
        flip.power = FlipPower(rawValue: flip.power.rawValue + power) ?? flip.power
    }

    func play() {
        guard phase == .aiming else { return }
        stopThinking()
        let outcome = simulator.play(flip, from: state)
        let solved = board.isSolved(outcome.state)
        let lost = outcome.end == .drained && !solved
        // A lost ball leaves the position as it was: nothing to undo.
        if !lost { history.append(state) }
        flips += 1
        log.append(lost ? PuzzleProgress.lost
                        : (outcome.state.lit & ~state.lit & board.goalMask).nonzeroBitCount)
        // The result is known already. Kept now rather than when the ball
        // stops, so leaving while it rolls neither loses it nor dodges it.
        if solved {
            onSolved?(PuzzleRecord(bestFlips: flips, stars: stars, perfect: isPerfect))
        } else {
            keep(outcome.state)
        }
        notice = nil
        phase = .rolling
        isHurried = false
        raisedFlipper = state.side
        audio?.play(.flipper)
        haptics?.tap(.medium)
        rolling = Task { [weak self] in await self?.roll(outcome) }
    }

    /// Shows the rest of the roll faster. Some shots rattle about for ten
    /// seconds, and how they end was settled at the flip.
    func hurry() {
        if phase == .rolling { isHurried = true }
    }

    /// Puts the ball and the lights back as they were before the last flip.
    /// The flip still counts: otherwise every board could be solved by trying.
    func undo() {
        guard canUndo, let previous = history.popLast() else { return }
        // A hint still being worked out is for the position being left.
        stopThinking()
        notice = nil
        settle(in: previous)
        keep(previous)
    }

    func restart() {
        stop()
        history.removeAll()
        flips = 0
        usedHint = false
        log = []
        notice = nil
        phase = .aiming
        settle(in: board.initialState)
        onProgress?(nil)
    }

    private func keep(_ state: PuzzleState) {
        onProgress?(PuzzleProgress(state: state, history: history, flips: flips,
                                   usedHint: usedHint, log: log))
    }

    /// Sets the aim to the first flip of a shortest solution from here.
    func hint() {
        guard phase == .aiming, !isThinking else { return }
        isThinking = true
        notice = nil
        let board = board, state = state
        thinking = Task { [weak self] in
            let search = Task.detached(priority: .userInitiated) {
                PuzzleSolver(board: board).solve(from: state)?.flips.first
            }
            let answer = await withTaskCancellationHandler {
                await search.value
            } onCancel: {
                search.cancel()
            }
            guard let self, !Task.isCancelled else { return }
            self.isThinking = false
            if let answer {
                self.usedHint = true
                self.keep(state)
                self.flip = answer
                self.audio?.play(.lane)
            } else {
                self.notice = .noHint
            }
        }
    }

    private func stopThinking() {
        thinking?.cancel()
        isThinking = false
    }

    func stop() {
        rolling?.cancel()
        stopThinking()
        raisedFlipper = nil
        flashing = nil
        trail = []
        bursts = []
    }

    // MARK: - Playing a flip out

    private func roll(_ outcome: FlipOutcome) async {
        let clock = ContinuousClock()
        var last = clock.now
        var elapsed = 0.0
        var nextHit = 0
        var frame = 0

        while frame < outcome.path.count - 1 {
            try? await Task.sleep(for: .milliseconds(8))
            if Task.isCancelled { return }
            let now = clock.now
            elapsed += last.duration(to: now) / .seconds(1) * (isHurried ? 5 : 1)
            last = now
            frame = min(outcome.path.count - 1,
                        Int(elapsed * Double(PuzzleSimulator.framesPerSecond)))
            ball = outcome.path[frame]
            trail = Array(outcome.path[max(0, frame - 16)...frame])
            if frame > 12 { raisedFlipper = nil }
            while nextHit < outcome.hits.count, outcome.hits[nextHit].frame <= frame {
                show(outcome.hits[nextHit])
                nextHit += 1
            }
        }
        while nextHit < outcome.hits.count {
            show(outcome.hits[nextHit])
            nextHit += 1
        }
        finish(outcome)
    }

    private func show(_ hit: FlipOutcome.Hit) {
        guard let index = hit.piece else { return }
        let piece = board.pieces[index]
        flashing = index
        burst(PuzzleBurst(point: hit.point, kind: piece.kind,
                          isBig: piece.isGoal && !shown.isLit(index)))
        switch piece.kind {
        case .target, .lane, .drop:
            if !shown.isLit(index) {
                shown.lit |= 1 << UInt64(index)
                audio?.play(piece.kind == .drop ? .dropTarget : .target)
                haptics?.tap(.medium)
            }
        case .key:
            shown.doorsOpen = true
            audio?.play(.bankClear)
            haptics?.tap(.medium)
        case .bumper: audio?.play(.bumper); haptics?.tap(.light)
        case .rubber: audio?.play(.slingshot); haptics?.tap(.light)
        case .warp:   audio?.play(.ramp)
        default:      break
        }
    }

    private func burst(_ burst: PuzzleBurst) {
        bursts.append(burst)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(PuzzleBurst.lifetime))
            self?.bursts.removeAll { $0.id == burst.id }
        }
    }

    private func finish(_ outcome: FlipOutcome) {
        flashing = nil
        trail = []
        raisedFlipper = nil
        if board.isSolved(outcome.state) {
            state = outcome.state
            shown = outcome.state
            phase = .solved
            audio?.play(isPerfect ? .superJackpot : .jackpot)
            haptics?.tap(.medium)
            return
        }
        phase = .aiming
        switch outcome.end {
        case .caught:
            audio?.play(.lane)
        case .drained:
            notice = .drained
            audio?.play(.drain)
        case .stalled:
            notice = .stalled
        }
        settle(in: outcome.state)
    }

    private func settle(in next: PuzzleState) {
        state = next
        shown = next
        refreshAim()
    }

    private func refreshAim() {
        aim = simulator.play(flip, from: state, bounceLimit: PuzzleSimulator.aimingBounces)
        ball = flip.origin(on: state.side)
    }
}
