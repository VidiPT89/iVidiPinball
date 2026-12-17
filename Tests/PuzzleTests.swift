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

    func testThereAreSevenChaptersOfSix() {
        XCTAssertEqual(PuzzleLibrary.boards.count, 42)
        XCTAssertEqual(Set(PuzzleLibrary.boards.map(\.id)).count, 42)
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

    func testTheLastTwoChaptersAreTheLongOnes() {
        for chapter in [PuzzleTheme.full, .vault] {
            let pars = PuzzleLibrary.boards(in: chapter).map(\.par)
            XCTAssertTrue(pars.allSatisfy { $0 >= 4 }, "\(chapter) \(pars)")
            XCTAssertEqual(pars, pars.sorted(), "\(chapter)")
        }
    }

    /// The table is only a shortcut: it has to give what the search gives.
    func testTheDailyTableAgreesWithTheSearch() throws {
        let table = try XCTUnwrap(DailyTable.shared)
        for day in [PuzzleDay(year: 2026, month: 12, day: 16), PuzzleDay(year: 2027, month: 1, day: 4),
                    PuzzleDay(year: 2027, month: 6, day: 1)] {
            XCTAssertEqual(table.board(for: day), PuzzleGenerator.daily(day), day.id)
        }
        for offset in 0..<table.days.count {
            let day = PuzzleDay(year: 2026, month: 12, day: 1).advanced(by: offset)
            let board = try XCTUnwrap(table.board(for: day), day.id)
            let shape = PuzzleGenerator.dailyShape(day)
            XCTAssertEqual(board.goalIndices.count, shape.goals, day.id)
            XCTAssertTrue(shape.par.contains(board.par), day.id)
        }
        XCTAssertNil(table.board(for: PuzzleDay(year: 2026, month: 11, day: 30)))
    }

    func testTheWeekGetsHarder() {
        let monday = PuzzleGenerator.rhythmStart
        XCTAssertEqual(PuzzleGenerator.dailyShape(monday.advanced(by: -1)).par, 2...4)
        XCTAssertEqual(PuzzleGenerator.dailyShape(monday).par, 2...3)
        XCTAssertEqual(PuzzleGenerator.dailyShape(monday.advanced(by: 6)).goals, 6)
        XCTAssertEqual(PuzzleGenerator.dailyShape(monday.advanced(by: 7)).goals, 4)
    }

    func testDaysReadBackFromTheirIdAndCrossMonths() {
        let day = PuzzleDay(year: 2027, month: 3, day: 1)
        XCTAssertEqual(PuzzleDay(id: day.id), day)
        XCTAssertEqual(day.advanced(by: -1), PuzzleDay(year: 2027, month: 2, day: 28))
        XCTAssertNil(PuzzleDay(id: "drops-4"))
        XCTAssertEqual(day.formatted(Locale(identifier: "pt_PT")), "1 de março de 2027")
    }

    func testTheArchiveIsTheLastThirtyDaysAndNeverToday() {
        let today = PuzzleDay(year: 2027, month: 2, day: 1)
        let days = PuzzleLibrary.archive(before: today)
        XCTAssertEqual(days.count, 30)
        XCTAssertEqual(days.first, PuzzleDay(year: 2027, month: 1, day: 31))
        XCTAssertEqual(PuzzleLibrary.archive(before: PuzzleDay(year: 2026, month: 12, day: 3)).count, 2)
    }

    func testTheSharedResultShowsEachFlip() {
        XCTAssertEqual(PuzzleShare.marks([2, 0, PuzzleProgress.lost, 1]), "🟡🟡 · ⚪️ · 🔴 · 🟡")
        XCTAssertEqual(PuzzleShare.stars(2, usedHint: true), "⭐️⭐️ 💡")
    }

    // MARK: Records

    private func settings() throws -> AppSettings {
        let name = "PuzzleTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return AppSettings(store: GameStore(defaults: defaults))
    }

    func testADailyBoardSolvedLateDoesNotMendTheStreak() throws {
        let settings = try settings()
        let today = PuzzleDay()
        let record = PuzzleRecord(bestFlips: 2, stars: 3, perfect: true)
        settings.recordPuzzle(today.id, record)
        settings.recordPuzzle(today.advanced(by: -1).id, record, late: true)
        XCTAssertEqual(settings.dailyStreak, 1)
        XCTAssertEqual(settings.puzzleRecord(today.advanced(by: -1).id), record)
        // Playing a board again later takes nothing away.
        settings.recordPuzzle(today.id, record, late: true)
        XCTAssertEqual(settings.dailyStreak, 1)
    }

    func testABoardInPlaySurvivesARelaunchUntilItIsSolved() throws {
        let name = "PuzzleTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let board = PuzzleLibrary.boards[5]
        let progress = PuzzleProgress(state: PuzzleState(side: .right, lit: 2, doorsOpen: true),
                                      history: [board.initialState], flips: 1, usedHint: true, log: [1])
        AppSettings(store: GameStore(defaults: defaults)).keepPuzzle(board.id, progress)
        let relaunched = AppSettings(store: GameStore(defaults: defaults))
        XCTAssertEqual(relaunched.puzzleInPlay(board.id), progress)
        relaunched.recordPuzzle(board.id, PuzzleRecord(bestFlips: 3, stars: 2, perfect: false))
        XCTAssertNil(AppSettings(store: GameStore(defaults: defaults)).puzzleInPlay(board.id))
    }

    func testTheReminderSkipsADayAlreadySolvedAndAnHourGoneBy() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Lisbon"))
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)))
        var reminder = DailyReminder(isEnabled: true, minutes: 19 * 60 + 30, solvedToday: false,
                                     title: "", body: "")
        XCTAssertEqual(reminder.dates(from: noon, calendar: calendar).first,
                       DateComponents(year: 2026, month: 12, day: 16, hour: 19, minute: 30))
        XCTAssertEqual(reminder.dates(from: noon, calendar: calendar).count, 14)
        reminder.solvedToday = true
        XCTAssertEqual(reminder.dates(from: noon, calendar: calendar).first?.day, 17)
        reminder.solvedToday = false
        reminder.minutes = 9 * 60
        XCTAssertEqual(reminder.dates(from: noon, calendar: calendar).first?.day, 17)
        reminder.isEnabled = false
        XCTAssertEqual(reminder.dates(from: noon, calendar: calendar), [])
    }

    func testStars() {
        var board = PuzzleLibrary.boards[0]
        board.par = 3
        XCTAssertEqual(board.stars(flips: 3, usedHint: false), 3)
        XCTAssertEqual(board.stars(flips: 3, usedHint: true), 2)
        XCTAssertEqual(board.stars(flips: 4, usedHint: false), 2)
        XCTAssertEqual(board.stars(flips: 5, usedHint: false), 2)
        XCTAssertEqual(board.stars(flips: 6, usedHint: false), 1)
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

    /// A hint is for the position it was asked in. Undoing meanwhile used to
    /// save that old position over the new one when the answer arrived.
    func testUndoingForgetsAHintStillBeingWorkedOut() async throws {
        let board = PuzzleLibrary.boards[5]
        let simulator = PuzzleSimulator(board: board)
        let model = PuzzleModel(board: board)
        var kept: PuzzleProgress?
        model.onProgress = { kept = $0 }
        model.flip = try XCTUnwrap(Flip.all.first {
            let result = simulator.play($0, from: board.initialState)
            return result.end != .drained && result.state.lit != 0 && !board.isSolved(result.state)
        })
        model.play()
        try await waitForTheBall(model)
        let flip = model.flip
        model.hint()
        model.undo()
        XCTAssertFalse(model.isThinking)
        try await Task.sleep(for: .seconds(2))
        XCTAssertFalse(model.usedHint)
        XCTAssertEqual(model.flip, flip)
        XCTAssertEqual(kept?.state, board.initialState)
        XCTAssertEqual(kept?.history, [])
    }

    /// Leaving while the ball rolls keeps the flip, and coming back starts
    /// from where the ball was going to stop.
    func testLeavingMidFlipKeepsTheFlip() throws {
        let board = PuzzleLibrary.boards[5]
        let simulator = PuzzleSimulator(board: board)
        let model = PuzzleModel(board: board)
        var kept: PuzzleProgress?
        model.onProgress = { kept = $0 }
        model.flip = try XCTUnwrap(Flip.all.first {
            let result = simulator.play($0, from: board.initialState)
            return result.end != .drained && result.state.lit != 0 && !board.isSolved(result.state)
        })
        let expected = simulator.play(model.flip, from: board.initialState).state
        model.play()
        model.stop()
        let back = PuzzleModel(board: board, resuming: try XCTUnwrap(kept))
        XCTAssertEqual(back.state, expected)
        XCTAssertEqual(back.flips, 1)
        XCTAssertTrue(back.canUndo)
        back.onProgress = { kept = $0 }
        back.restart()
        XCTAssertNil(kept)
    }

    func testHurryingShowsTheSameEndSooner() async throws {
        let board = PuzzleLibrary.boards[5]
        let simulator = PuzzleSimulator(board: board)
        let model = PuzzleModel(board: board)
        model.hurry()
        XCTAssertFalse(model.isHurried, "nothing is rolling yet")
        model.flip = try XCTUnwrap(Flip.all.first {
            let result = simulator.play($0, from: board.initialState)
            return result.path.count > 180 && !board.isSolved(result.state)
        })
        let expected = simulator.play(model.flip, from: board.initialState)
        let began = Date()
        model.play()
        model.hurry()
        try await waitForTheBall(model)
        XCTAssertEqual(model.state, expected.state)
        XCTAssertLessThan(Date().timeIntervalSince(began), Double(expected.path.count) / 60 * 0.6)
    }

    func testALostBallCountsButLeavesNothingToUndo() throws {
        let board = PuzzleLibrary.boards[5]
        let simulator = PuzzleSimulator(board: board)
        let model = PuzzleModel(board: board)
        var kept: PuzzleProgress?
        model.onProgress = { kept = $0 }
        model.flip = try XCTUnwrap(Flip.all.first { simulator.play($0, from: board.initialState).end == .drained })
        model.play()
        model.stop()
        XCTAssertEqual(kept, PuzzleProgress(state: board.initialState, flips: 1, log: [PuzzleProgress.lost]))
    }
}
