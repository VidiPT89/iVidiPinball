import Observation
import SwiftUI

/// Single source of truth for preferences, saved data and translation.
/// Injected once at the root and read by every screen.
@Observable
final class AppSettings {

    private let store: GameStore
    private(set) var saved: SavedData

    init(store: GameStore = GameStore()) {
        self.store = store
        self.saved = store.load()
    }

    // MARK: - Preferences

    var language: AppLanguage {
        get { saved.settings.language }
        set { saved.settings.language = newValue; persist() }
    }

    var theme: AppTheme {
        get { saved.settings.theme }
        set { saved.settings.theme = newValue; persist() }
    }

    var soundEnabled: Bool {
        get { saved.settings.soundEnabled }
        set { saved.settings.soundEnabled = newValue; persist() }
    }

    var musicEnabled: Bool {
        get { saved.settings.musicEnabled }
        set { saved.settings.musicEnabled = newValue; persist() }
    }

    var hapticsEnabled: Bool {
        get { saved.settings.hapticsEnabled }
        set { saved.settings.hapticsEnabled = newValue; persist() }
    }

    var autoPlunge: Bool {
        get { saved.settings.autoPlunge }
        set { saved.settings.autoPlunge = newValue; persist() }
    }

    var ballCount: Int {
        get { saved.settings.ballCount }
        set { saved.settings.ballCount = max(1, newValue); persist() }
    }

    var reminderEnabled: Bool {
        get { saved.settings.reminderEnabled }
        set { saved.settings.reminderEnabled = newValue; persist() }
    }

    var reminderMinutes: Int {
        get { saved.settings.reminderMinutes }
        set { saved.settings.reminderMinutes = newValue; persist() }
    }

    var locale: Locale { Locale(identifier: language == .pt ? "pt_PT" : "en_GB") }

    var colorScheme: ColorScheme? {
        switch theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var bestScore: Int { saved.highScores.first?.score ?? 0 }

    // MARK: - Translation

    /// Looks a key up in the active language. Unknown keys return the key
    /// itself, which makes a missing string obvious during development.
    func t(_ key: String) -> String {
        guard let pair = Strings.all[key] else { return key }
        return language == .pt ? pair.pt : pair.en
    }

    func t(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), arguments: arguments)
    }

    func toggleLanguage() {
        language = language == .pt ? .en : .pt
    }

    // MARK: - Records

    func rank(for score: Int) -> Int? { saved.rank(for: score) }

    /// Writes a finished game down the moment it ends, so that closing the
    /// app on the game-over screen does not lose it. A score that makes the
    /// table goes on it under the default initials until it is signed.
    ///
    /// - Returns: the new entry on the table, if the score made it.
    @discardableResult
    func recordGame(score: Int, missionsCompleted: Int, ballsPlayed: Int, jackpots: Int,
                    bestCombo: Int, duration: TimeInterval) -> HighScore.ID? {
        var entry: HighScore?
        if saved.rank(for: score) != nil {
            let new = HighScore(initials: HighScore.defaultInitials, score: score,
                                missionsCompleted: missionsCompleted)
            saved.insert(new)
            entry = new
        }
        saved.lifetime.gamesPlayed += 1
        saved.lifetime.ballsPlayed += ballsPlayed
        saved.lifetime.jackpots += jackpots
        saved.lifetime.bestCombo = max(saved.lifetime.bestCombo, bestCombo)
        saved.lifetime.totalScore += score
        saved.lifetime.playTime += duration
        persist()
        return entry?.id
    }

    /// Puts the player's initials on an entry already on the table.
    func sign(_ id: HighScore.ID, initials: String) {
        guard !initials.isEmpty,
              let index = saved.highScores.firstIndex(where: { $0.id == id }) else { return }
        saved.highScores[index].initials = HighScore.tidy(initials)
        persist()
    }

    // MARK: - Academy

    func record(for drill: DrillID) -> DrillRecord {
        saved.academy[drill.rawValue] ?? DrillRecord()
    }

    func recordDrill(_ run: DrillRun) {
        guard run.isFinished else { return }
        var record = record(for: run.drill)
        record.absorb(run)
        saved.academy[run.drill.rawValue] = record
        persist()
    }

    /// Stars earned across the whole Academy, out of three per drill.
    var academyStars: Int {
        DrillID.allCases.reduce(0) { $0 + record(for: $1).stars }
    }

    // MARK: - Stop-Time

    func puzzleRecord(_ id: String) -> PuzzleRecord? { saved.puzzles[id] }

    /// - Parameter late: a daily board opened after its day was over.
    func recordPuzzle(_ id: String, _ record: PuzzleRecord, late: Bool = false) {
        saved.puzzlesInPlay[id] = nil
        if saved.puzzles[id] == nil {
            saved.puzzles[id] = record
            if late { saved.lateDailies.insert(id) }
        } else {
            saved.puzzles[id]?.improve(with: record)
        }
        persist()
    }

    func puzzleInPlay(_ id: String) -> PuzzleProgress? { saved.puzzlesInPlay[id] }

    /// Remembers a board left half played, or forgets it when nil.
    func keepPuzzle(_ id: String, _ progress: PuzzleProgress?) {
        guard saved.puzzlesInPlay[id] != progress else { return }
        saved.puzzlesInPlay[id] = progress
        persist()
    }

    /// Stars on the boards that ship with the game; daily boards are extra.
    var puzzleStars: Int {
        PuzzleLibrary.boards.reduce(0) { $0 + (saved.puzzles[$1.id]?.stars ?? 0) }
    }

    /// How many boards of the day have been solved, on the day or later.
    var dailiesSolved: Int { saved.puzzles.keys.filter { PuzzleDay(id: $0) != nil }.count }

    var perfectPuzzles: Int { saved.puzzles.values.filter(\.perfect).count }

    var dailyStreak: Int {
        DailyStreak.length(solved: Set(saved.puzzles.keys).subtracting(saved.lateDailies), today: Date())
    }

    func clearRecords() {
        saved.highScores.removeAll()
        saved.lifetime = LifetimeStats()
        saved.academy.removeAll()
        saved.puzzles.removeAll()
        saved.puzzlesInPlay.removeAll()
        saved.lateDailies.removeAll()
        persist()
    }

    private func persist() {
        store.save(saved)
    }
}
