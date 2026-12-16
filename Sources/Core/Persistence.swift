import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case pt
    case en

    var displayName: String {
        switch self {
        case .pt: return "PT"
        case .en: return "EN"
        }
    }

    static var systemDefault: AppLanguage {
        let code = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return code.hasPrefix("pt") ? .pt : .en
    }
}

enum AppTheme: String, Codable, CaseIterable {
    case system
    case light
    case dark
}

struct GameSettings: Codable, Equatable {
    var language: AppLanguage = .systemDefault
    var theme: AppTheme = .system
    var soundEnabled = true
    var musicEnabled = true
    var hapticsEnabled = true
    var autoPlunge = false
    var ballCount = 3
    /// A daily notification about the board of the day, off until asked for.
    var reminderEnabled = false
    /// Minutes after midnight.
    var reminderMinutes = 19 * 60
}

struct HighScore: Codable, Equatable, Identifiable {
    /// What goes on the table when the player leaves without typing any, as
    /// a real machine does when the time for initials runs out.
    static let defaultInitials = "AAA"

    var id = UUID()
    var initials: String
    var score: Int
    var date: Date
    var missionsCompleted: Int

    init(initials: String, score: Int, date: Date = Date(), missionsCompleted: Int) {
        self.initials = String(initials.prefix(3)).uppercased()
        self.score = score
        self.date = date
        self.missionsCompleted = missionsCompleted
    }
}

struct LifetimeStats: Codable, Equatable {
    var gamesPlayed = 0
    var ballsPlayed = 0
    var jackpots = 0
    var bestCombo = 1
    var totalScore = 0
    var playTime: TimeInterval = 0
}

struct SavedData: Codable, Equatable {
    static let currentVersion = 1

    var version = SavedData.currentVersion
    var settings = GameSettings()
    var highScores: [HighScore] = []
    var lifetime = LifetimeStats()
    /// Flipper Academy progress, keyed by `DrillID.rawValue`.
    var academy: [String: DrillRecord] = [:]
    /// Solved Stop-Time boards, keyed by `PuzzleBoard.id`.
    var puzzles: [String: PuzzleRecord] = [:]
    /// Boards left half played, with the same keys.
    var puzzlesInPlay: [String: PuzzleProgress] = [:]
    /// Daily boards first solved after their day was over. They keep their
    /// stars but do not count towards the streak.
    var lateDailies: Set<String> = []

    static let highScoreCount = 10

    /// Returns the rank (0-based) if the score makes the table.
    func rank(for score: Int) -> Int? {
        guard score > 0 else { return nil }
        let better = highScores.filter { $0.score >= score }.count
        return better < SavedData.highScoreCount ? better : nil
    }

    mutating func insert(_ entry: HighScore) {
        highScores.append(entry)
        highScores.sort { $0.score > $1.score }
        if highScores.count > SavedData.highScoreCount {
            highScores.removeLast(highScores.count - SavedData.highScoreCount)
        }
    }
}

// MARK: - Tolerant decoding
//
// Every field falls back to its default when the save does not carry it. With
// the synthesised decoders one setting added in an update made the whole old
// save unreadable, and `load()` started again from nothing: high scores,
// lifetime stats and preferences all gone.

extension GameSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GameSettings()
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? d.language
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? d.theme
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? d.soundEnabled
        musicEnabled = try c.decodeIfPresent(Bool.self, forKey: .musicEnabled) ?? d.musicEnabled
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? d.hapticsEnabled
        autoPlunge = try c.decodeIfPresent(Bool.self, forKey: .autoPlunge) ?? d.autoPlunge
        ballCount = try c.decodeIfPresent(Int.self, forKey: .ballCount) ?? d.ballCount
        reminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? d.reminderEnabled
        reminderMinutes = try c.decodeIfPresent(Int.self, forKey: .reminderMinutes) ?? d.reminderMinutes
    }
}

extension LifetimeStats {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gamesPlayed = try c.decodeIfPresent(Int.self, forKey: .gamesPlayed) ?? 0
        ballsPlayed = try c.decodeIfPresent(Int.self, forKey: .ballsPlayed) ?? 0
        jackpots = try c.decodeIfPresent(Int.self, forKey: .jackpots) ?? 0
        bestCombo = try c.decodeIfPresent(Int.self, forKey: .bestCombo) ?? 1
        totalScore = try c.decodeIfPresent(Int.self, forKey: .totalScore) ?? 0
        playTime = try c.decodeIfPresent(TimeInterval.self, forKey: .playTime) ?? 0
    }
}

extension SavedData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? SavedData.currentVersion
        settings = try c.decodeIfPresent(GameSettings.self, forKey: .settings) ?? GameSettings()
        highScores = try c.decodeIfPresent([HighScore].self, forKey: .highScores) ?? []
        lifetime = try c.decodeIfPresent(LifetimeStats.self, forKey: .lifetime) ?? LifetimeStats()
        academy = (try? c.decodeIfPresent([String: DrillRecord].self, forKey: .academy)) ?? [:]
        puzzles = (try? c.decodeIfPresent([String: PuzzleRecord].self, forKey: .puzzles)) ?? [:]
        puzzlesInPlay = (try? c.decodeIfPresent([String: PuzzleProgress].self, forKey: .puzzlesInPlay)) ?? [:]
        lateDailies = (try? c.decodeIfPresent(Set<String>.self, forKey: .lateDailies)) ?? []
    }
}

/// Codable round-trip on top of `UserDefaults`, with a version field so old
/// payloads can be migrated instead of thrown away.
final class GameStore {

    private let key = "dev.ividi.ividipinball.save"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> SavedData {
        guard let data = defaults.data(forKey: key) else { return SavedData() }
        guard var decoded = try? JSONDecoder().decode(SavedData.self, from: data) else {
            return SavedData()
        }
        decoded = migrate(decoded)
        return decoded
    }

    func save(_ value: SavedData) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private func migrate(_ value: SavedData) -> SavedData {
        var result = value
        if result.version < SavedData.currentVersion {
            result.version = SavedData.currentVersion
        }
        return result
    }
}
