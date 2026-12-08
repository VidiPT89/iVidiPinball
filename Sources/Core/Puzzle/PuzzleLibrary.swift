import Foundation

/// The boards that ship with the game, five chapters of six.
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

    static let chapters: [PuzzleTheme] = [.targets, .drops, .bumpers, .doors, .warps]

    static func boards(in chapter: PuzzleTheme) -> [PuzzleBoard] {
        boards.filter { $0.id.hasPrefix(chapter.rawValue + "-") }
    }

    static func next(after board: PuzzleBoard) -> PuzzleBoard? {
        guard let index = boards.firstIndex(where: { $0.id == board.id }),
              index + 1 < boards.count else { return nil }
        return boards[index + 1]
    }
}

extension PuzzleBoard {
    var isDaily: Bool { id.hasPrefix("daily-") }
    /// "drops-4" is chapter `drops`, number 4.
    var chapter: PuzzleTheme? { PuzzleTheme(rawValue: String(id.prefix { $0 != "-" })) }
    var number: Int { Int(id.drop { $0 != "-" }.dropFirst()) ?? 0 }

    /// Three stars within one flip of the fewest possible, two within three.
    /// A hint costs the third star.
    func stars(flips: Int, usedHint: Bool) -> Int {
        let earned = flips <= par + 1 ? 3 : (flips <= par + 3 ? 2 : 1)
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
