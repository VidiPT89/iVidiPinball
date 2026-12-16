import Foundation

/// Where the search for each date's board ended, worked out in advance, so
/// the board of the day and the days before it open at once.
///
/// Nothing here decides what a board looks like: leaving the table out gives
/// the same boards, only slower. Dates after its last one are searched for.
struct DailyTable: Codable {
    /// `PuzzleDay.number` of the first entry.
    var first: Int
    /// For each day: layouts rejected before the board, then its par.
    var days: [[Int]]

    static let shared: DailyTable? = {
        guard let url = Bundle.main.url(forResource: "Daily", withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(DailyTable.self, from: data)
    }()

    func board(for day: PuzzleDay) -> PuzzleBoard? {
        let index = day.number - first
        guard days.indices.contains(index), days[index].count == 2 else { return nil }
        return PuzzleGenerator.daily(day, rejected: days[index][0], par: days[index][1])
    }
}
