import Foundation

/// The boards that ship with the game, seven chapters of six.
enum PuzzleLibrary {

    static let boards: [PuzzleBoard] = {
        guard let url = Bundle.main.url(forResource: "Levels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let boards = try? JSONDecoder().decode([PuzzleBoard].self, from: data)
        else {
            assertionFailure("Levels.json is missing or unreadable")
            return []
        }
        return boards
    }()

    static let chapters: [PuzzleTheme] = [.targets, .drops, .bumpers, .doors, .warps, .full, .vault]

    static func boards(in chapter: PuzzleTheme) -> [PuzzleBoard] {
        boards.filter { $0.id.hasPrefix(chapter.rawValue + "-") }
    }

    static func next(after board: PuzzleBoard) -> PuzzleBoard? {
        guard let index = boards.firstIndex(where: { $0.id == board.id }),
              index + 1 < boards.count else { return nil }
        return boards[index + 1]
    }

    /// Slow for a date outside the table, so never on the main thread.
    static func daily(_ day: PuzzleDay) -> PuzzleBoard? {
        DailyTable.shared?.board(for: day) ?? PuzzleGenerator.daily(day)
    }

    /// The days before `today` whose boards can still be played, newest first.
    static func archive(before today: PuzzleDay) -> [PuzzleDay] {
        let opening = PuzzleDay(year: 2026, month: 12, day: 1)
        return (1...30).map { today.advanced(by: -$0) }.filter { $0.number >= opening.number }
    }
}

extension PuzzleBoard {
    var isDaily: Bool { id.hasPrefix("daily-") }
    /// "drops-4" is chapter `drops`, number 4.
    var chapter: PuzzleTheme? { PuzzleTheme(rawValue: String(id.prefix { $0 != "-" })) }
    var number: Int { Int(id.drop { $0 != "-" }.dropFirst()) ?? 0 }

    /// Three stars for the fewest flips possible, two within two of it.
    /// A hint costs the third star.
    func stars(flips: Int, usedHint: Bool) -> Int {
        let earned = flips <= par ? 3 : (flips <= par + 2 ? 2 : 1)
        return usedHint ? min(2, earned) : earned
    }
}

/// What is remembered about a board once it has been solved.
struct PuzzleRecord: Codable, Equatable {
    var bestFlips: Int
    var stars: Int
    /// Solved in the fewest flips there are, without a hint.
    var perfect: Bool

    mutating func improve(with other: PuzzleRecord) {
        bestFlips = min(bestFlips, other.bestFlips)
        stars = max(stars, other.stars)
        perfect = perfect || other.perfect
    }
}

/// A board left half played, so that it can be picked up again.
struct PuzzleProgress: Codable, Equatable {
    var state: PuzzleState
    var history: [PuzzleState] = []
    var flips = 0
    var usedHint = false
    /// For every flip, how many goals it lit, or `lost` if the ball drained.
    var log: [Int] = []

    static let lost = -1
}

/// The result of a daily board as text to send to somebody. It shows how it
/// went flip by flip without saying anything about how the board is solved.
enum PuzzleShare {
    static func marks(_ log: [Int]) -> String {
        log.map { lit in
            switch lit {
            case PuzzleProgress.lost: return "🔴"
            case 0: return "⚪️"
            default: return String(repeating: "🟡", count: lit)
            }
        }.joined(separator: " · ")
    }

    static func stars(_ stars: Int, usedHint: Bool) -> String {
        String(repeating: "⭐️", count: stars) + (usedHint ? " 💡" : "")
    }
}

enum DailyStreak {
    /// Days in a row solved, up to today, or up to yesterday while today's
    /// board is still waiting.
    static func length(solved: Set<String>, today: Date, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var day = today
        if !solved.contains(PuzzleDay(date: day, timeZone: timeZone).id) {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while solved.contains(PuzzleDay(date: day, timeZone: timeZone).id) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}
