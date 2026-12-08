import XCTest
@testable import iVidiPinball

final class PuzzleTests: XCTestCase {

    private func solver(_ board: PuzzleBoard) -> PuzzleSolver { PuzzleSolver(board: board) }

    private func board(_ pieces: [PuzzlePiece], start: FlipperSide = .left) -> PuzzleBoard {
        PuzzleBoard(id: "test", pieces: pieces, start: start)
    }

    // MARK: Simulation

    func testTheSameFlipAlwaysEndsTheSameWay() {
        let simulator = PuzzleSimulator(board: PuzzleLibrary.boards[16])
        let start = PuzzleLibrary.boards[16].initialState
        for flip in [Flip(notch: 7, power: .full), Flip(notch: 30, power: .half)] {
            let one = simulator.play(flip, from: start)
            let two = simulator.play(flip, from: start)
            XCTAssertEqual(one.path, two.path)
            XCTAssertEqual(one.state, two.state)
            // What the solver sees is what the player gets.
            XCTAssertEqual(simulator.play(flip, from: start, recording: false).state, one.state)
        }
    }

    func testTheAimingLineIsTheStartOfTheRealShot() {
        for board in PuzzleLibrary.boards {
            let simulator = PuzzleSimulator(board: board)
            let flip = Flip(notch: 12, power: .full)
            let aim = simulator.play(flip, from: board.initialState,
                                     bounceLimit: PuzzleSimulator.aimingBounces)
            let real = simulator.play(flip, from: board.initialState)
            XCTAssertEqual(Array(aim.path.dropLast()), Array(real.path.prefix(aim.path.count - 1)), board.id)
        }
    }

    /// Near the pivot the ball goes up its own side, near the tip it crosses.
    func testTheBladeAimsLikeARealFlipper() {
        XCTAssertLessThan(Flip(notch: 0, power: .full).velocity(on: .left).x, 0)
        XCTAssertGreaterThan(Flip(notch: 40, power: .full).velocity(on: .left).x, 0)
        let left = Flip(notch: 9, power: .half).velocity(on: .left)
        let right = Flip(notch: 9, power: .half).velocity(on: .right)
        XCTAssertEqual(left.x, -right.x)
        XCTAssertEqual(left.y, right.y)
    }

    func testTheBallNeverLeavesTheBoard() {
        for board in PuzzleLibrary.boards {
            let simulator = PuzzleSimulator(board: board)
            for notch in stride(from: 0, to: Flip.notches, by: 8) {
                let path = simulator.play(Flip(notch: notch, power: .full), from: board.initialState).path
                XCTAssertTrue(path.allSatisfy { $0.x > 0 && $0.x < 10 && $0.y > 0 && $0.y < 16 },
                              "\(board.id) notch \(notch)")
            }
        }
    }

    func testADoorStaysShutUntilTheKeyIsRolledOver() {
        let door = PuzzlePiece(kind: .door, a: Vec(0, 8), b: Vec(10, 8))
        let simulator = PuzzleSimulator(board: board([door]))
        let flip = Flip(notch: 15, power: .full)
        var state = PuzzleState(side: .left)
        XCTAssertLessThan(simulator.play(flip, from: state).path.map(\.y).max()!, 8)
        state.doorsOpen = true
        XCTAssertGreaterThan(simulator.play(flip, from: state).path.map(\.y).max()!, 8)
    }

    func testAOneWayGateStopsTheBallGoingUpAndLetsItDown() {
        let gate = PuzzlePiece(kind: .oneWay, a: Vec(0, 8), b: Vec(10, 8))
        let up = PuzzleSimulator(board: board([gate]))
            .play(Flip(notch: 15, power: .full), from: PuzzleState(side: .left))
        XCTAssertLessThan(up.path.map(\.y).max()!, 8)

        // In at a warp under the gate, out above it, and back down through.
        let flip = Flip(notch: 15, power: .full)
        let origin = flip.origin(on: .left), aim = flip.velocity(on: .left)
        let mouth = origin + aim * (3 / aim.length)
        let through = PuzzleSimulator(board: board([
            gate, PuzzlePiece(kind: .warp, a: mouth), PuzzlePiece(kind: .warp, a: Vec(5, 12)),
        ])).play(flip, from: PuzzleState(side: .left))
        XCTAssertGreaterThan(through.path.map(\.y).max()!, 11)
        XCTAssertNotEqual(through.end, .stalled)
    }

    func testALostBallUndoesWhatTheFlipLit() {
        for board in PuzzleLibrary.boards {
            let simulator = PuzzleSimulator(board: board)
            for flip in Flip.all where flip.notch % 5 == 0 {
                let result = simulator.play(flip, from: board.initialState)
                if result.end == .drained, !board.isSolved(result.state) {
                    XCTAssertEqual(result.state, board.initialState)
                }
            }
        }
    }

    // MARK: Boards

    func testThereAreFiveChaptersOfSix() {
        XCTAssertEqual(PuzzleLibrary.boards.count, 30)
        XCTAssertEqual(Set(PuzzleLibrary.boards.map(\.id)).count, 30)
        for chapter in PuzzleLibrary.chapters {
            XCTAssertEqual(PuzzleLibrary.boards(in: chapter).map(\.number), Array(1...6))
        }
    }

    /// The screen calls par the fewest possible, so it has to be.
    func testEveryParIsTheFewestFlipsThereAre() async throws {
        await withTaskGroup(of: (String, Int, [Flip]?, Bool).self) { group in
            for board in PuzzleLibrary.boards {
                group.addTask {
                    let solution = PuzzleSolver(board: board).solve(from: board.initialState)
                    var state = board.initialState
                    for flip in solution?.flips ?? [] {
                        state = PuzzleSimulator(board: board).play(flip, from: state).state
                    }
                    return (board.id, board.par, solution?.flips, board.isSolved(state))
                }
            }
            for await (id, par, flips, solved) in group {
                XCTAssertEqual(flips?.count, par, id)
                XCTAssertTrue(solved, "\(id): the solution does not solve it")
            }
        }
    }

    func testTheBoardOfTheDayIsTheSameForEveryoneAndChangesDaily() throws {
        let day = PuzzleDay(year: 2026, month: 12, day: 9)
        let one = try XCTUnwrap(PuzzleGenerator.daily(day))
        XCTAssertEqual(one, PuzzleGenerator.daily(day))
        XCTAssertEqual(one.id, "daily-2026-12-09")
        XCTAssertTrue((2...4).contains(one.par))
        let next = try XCTUnwrap(PuzzleGenerator.daily(PuzzleDay(year: 2026, month: 12, day: 10)))
        XCTAssertNotEqual(one.pieces, next.pieces)
    }

    // MARK: Records

    func testStars() {
        var board = PuzzleLibrary.boards[0]
        board.par = 3
        XCTAssertEqual(board.stars(flips: 4, usedHint: false), 3)
        XCTAssertEqual(board.stars(flips: 4, usedHint: true), 2)
        XCTAssertEqual(board.stars(flips: 6, usedHint: false), 2)
        XCTAssertEqual(board.stars(flips: 12, usedHint: false), 1)
    }

    func testAWorseResultNeverReplacesABetterOne() {
        var record = PuzzleRecord(bestFlips: 3, stars: 3, perfect: true)
        record.improve(with: PuzzleRecord(bestFlips: 9, stars: 1, perfect: false))
        XCTAssertEqual(record, PuzzleRecord(bestFlips: 3, stars: 3, perfect: true))
    }

    func testTheStreakSurvivesUntilTodayIsOver() {
        let gmt = TimeZone(identifier: "GMT")!
        let today = Date(timeIntervalSince1970: 1_796_731_200)   // 2026-12-08
        let solved: Set = ["daily-2026-12-07", "daily-2026-12-06", "daily-2026-12-04"]
        XCTAssertEqual(DailyStreak.length(solved: solved, today: today, timeZone: gmt), 2)
        XCTAssertEqual(DailyStreak.length(solved: solved.union(["daily-2026-12-08"]),
                                          today: today, timeZone: gmt), 3)
        XCTAssertEqual(DailyStreak.length(solved: [], today: today, timeZone: gmt), 0)
    }

    func testASaveFromBeforeStopTimeStillLoads() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(SavedData())) as? [String: Any])
        object["puzzles"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)
        XCTAssertEqual(try JSONDecoder().decode(SavedData.self, from: old).puzzles, [:])
    }

    func testEveryPieceChapterAndLessonHasText() {
        for board in PuzzleLibrary.boards {
            for piece in board.pieces {
                XCTAssertNotNil(Strings.all["puzzle.piece.\(piece.kind.rawValue)"])
            }
        }
        for chapter in PuzzleLibrary.chapters {
            XCTAssertNotNil(Strings.all["puzzle.chapter.\(chapter.rawValue)"])
            for number in 1...2 {
                XCTAssertNotNil(Strings.all["puzzle.lesson.\(chapter.rawValue).\(number)"])
            }
        }
    }
}

@MainActor
final class PuzzleModelTests: XCTestCase {

    private func waitForTheBall(_ model: PuzzleModel) async throws {
        for _ in 0..<2000 where model.phase == .rolling { try await Task.sleep(for: .milliseconds(10)) }
    }

    func testPlayingTheSolutionSolvesTheBoardAndRecordsIt() async throws {
        let board = PuzzleLibrary.boards[0]
        let model = PuzzleModel(board: board)
        var recorded: PuzzleRecord?
        model.onSolved = { recorded = $0 }
        model.flip = try XCTUnwrap(PuzzleSolver(board: board).solve(from: board.initialState)?.flips.first)
        model.play()
        XCTAssertEqual(model.phase, .rolling)
        try await waitForTheBall(model)
        XCTAssertEqual(model.phase, .solved)
        XCTAssertEqual(recorded, PuzzleRecord(bestFlips: 1, stars: 3, perfect: true))
    }

    func testNoBoardOpensWithItsAnswerLinedUp() {
        for board in PuzzleLibrary.boards {
            let result = PuzzleSimulator(board: board).play(PuzzleModel.openingFlip, from: board.initialState)
            XCTAssertFalse(board.isSolved(result.state), board.id)
        }
    }

    func testUndoRestoresThePositionButNotTheCount() async throws {
        let board = PuzzleLibrary.boards[5]
        let simulator = PuzzleSimulator(board: board)
        let model = PuzzleModel(board: board)
        model.flip = try XCTUnwrap(Flip.all.first {
            let result = simulator.play($0, from: board.initialState)
            return result.end != .drained && result.state.lit != 0 && !board.isSolved(result.state)
        })
        model.play()
        try await waitForTheBall(model)
        XCTAssertNotEqual(model.state, board.initialState)
        model.undo()
        XCTAssertEqual(model.state, board.initialState)
        XCTAssertEqual(model.flips, 1)
        XCTAssertFalse(model.canUndo)
    }
}
