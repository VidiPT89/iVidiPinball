import Foundation

/// SplitMix64: the same seed gives the same board on every device.
struct PuzzleRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Written out rather than borrowed from the standard library, whose way
    /// of picking from a range is free to change between versions.
    mutating func pick(_ count: Int) -> Int { Int(next() % UInt64(count)) }
    mutating func pick<T>(_ items: [T]) -> T { items[pick(items.count)] }
    mutating func chance(_ percent: Int) -> Bool { pick(100) < percent }
}

/// What a family of boards is about.
enum PuzzleTheme: String, CaseIterable, Codable, Sendable {
    case targets, bumpers, drops, doors, warps
    /// The long boards: `full` fills an open table with goals, and `vault`
    /// puts the key to a door where only a warp can reach it.
    case full, vault

    /// The themes the board of the day goes through. A list of its own, in
    /// this order for good: a theme added above must not change the board
    /// that belongs to a date.
    static let daily: [PuzzleTheme] = [.targets, .bumpers, .drops, .doors, .warps]
}

/// Lays out boards and keeps only the ones the solver can finish in the
/// number of flips asked for.
enum PuzzleGenerator {

    static func board(id: String, theme: PuzzleTheme, goals: Int,
                      par: ClosedRange<Int>, seed: UInt64, maxTries: Int = 400,
                      maxStates: Int = 400) -> PuzzleBoard? {
        search(id: id, theme: theme, goals: goals, par: par, seed: seed,
               maxTries: maxTries, maxStates: maxStates)?.board
    }

    /// `board`, and how many layouts were thrown away before it.
    static func search(id: String, theme: PuzzleTheme, goals: Int, par: ClosedRange<Int>,
                       seed: UInt64, maxTries: Int = 400,
                       maxStates: Int = 400) -> (board: PuzzleBoard, rejected: Int)? {
        var random = PuzzleRandom(seed: seed)
        for attempt in 0..<maxTries {
            if Task.isCancelled { return nil }
            var board = layout(id: id, theme: theme, goals: goals, random: &random)
            guard board.goalIndices.count == goals else { continue }
            let solver = PuzzleSolver(board: board)
            guard let solution = solver
                .solve(from: board.initialState, maxFlips: par.upperBound, maxStates: maxStates),
                  par.contains(solution.flips.count), solution.finishers >= 3,
                  solver.flipsByAimingLine(limit: solution.flips.count + 4) != nil
            else { continue }
            board.par = solution.flips.count
            return (board, attempt)
        }
        return nil
    }

    /// The board of the day: the same for everyone on that date, with no
    /// server involved. Finding it takes seconds on a phone, so the app asks
    /// `DailyTable` first, which remembers where the search ended.
    static func daily(_ day: PuzzleDay) -> PuzzleBoard? {
        dailySearch(day)?.board
            // Should a date ever run out of tries, it still gets a board.
            ?? board(id: day.id, theme: .targets, goals: 4, par: 1...4, seed: UInt64(day.number))
    }

    static func dailySearch(_ day: PuzzleDay) -> (board: PuzzleBoard, rejected: Int)? {
        let shape = dailyShape(day)
        return search(id: day.id, theme: dailyTheme(day), goals: shape.goals, par: shape.par,
                      seed: dailySeed(day))
    }

    /// The same board without the search, given where the search ended.
    static func daily(_ day: PuzzleDay, rejected: Int, par: Int) -> PuzzleBoard {
        var random = PuzzleRandom(seed: dailySeed(day))
        let theme = dailyTheme(day), goals = dailyShape(day).goals
        for _ in 0..<rejected { _ = layout(id: day.id, theme: theme, goals: goals, random: &random) }
        var board = layout(id: day.id, theme: theme, goals: goals, random: &random)
        board.par = par
        return board
    }

    private static func dailySeed(_ day: PuzzleDay) -> UInt64 {
        UInt64(day.number) &* 0x2545F4914F6CDD1D
    }

    private static func dailyTheme(_ day: PuzzleDay) -> PuzzleTheme {
        PuzzleTheme.daily[day.number % PuzzleTheme.daily.count]
    }

    /// The first day of the weekly rhythm, a Monday. Boards before it stay as
    /// version 1.0 drew them.
    static let rhythmStart = PuzzleDay(year: 2027, month: 1, day: 4)

    /// The week starts gently and ends with a board worth a Sunday.
    static func dailyShape(_ day: PuzzleDay) -> (goals: Int, par: ClosedRange<Int>) {
        let since = day.number - rhythmStart.number
        guard since >= 0 else { return (4, 2...4) }
        switch since % 7 {
        case 0, 1: return (4, 2...3)
        case 2, 3, 4: return (5, 3...4)
        default: return (6, 3...5)
        }
    }

    // MARK: - Layout

    /// Boards are built in mirrored pairs on a grid wide enough that the ball
    /// can pass between any two pieces.
    private static let columns = [1.7, 3.35, 5.0]
    private static let rows = [5.4, 7.3, 9.2, 11.1, 13.0]

    private static func layout(id: String, theme: PuzzleTheme, goals: Int,
                               random: inout PuzzleRandom) -> PuzzleBoard {
        var pieces: [PuzzlePiece] = []
        var free = Set<Int>(0..<(columns.count * rows.count))
        let split = theme == .doors || theme == .warps || theme == .vault
        var splitRow = 0

        func occupy(_ cell: Int) {
            let column = cell % columns.count, row = cell / columns.count
            free.remove(cell)
            if column > 0 { free.remove(cell - 1) }
            if column < columns.count - 1 { free.remove(cell + 1) }
            if row > 0 { free.remove(cell - columns.count) }
            if row < rows.count - 1 { free.remove(cell + columns.count) }
        }

        func take(where fits: (Int, Int) -> Bool = { _, _ in true }) -> (Vec, Bool)? {
            let options = free.sorted().filter { fits($0 % columns.count, $0 / columns.count) }
            guard !options.isEmpty else { return nil }
            let cell = random.pick(options)
            occupy(cell)
            let column = cell % columns.count
            return (Vec(columns[column], rows[cell / columns.count]), column == 2)
        }

        func bar(at c: Vec, degrees: Double, half: Double = 0.55) -> (Vec, Vec) {
            let dx = cos(degrees * .pi / 180) * half, dy = sin(degrees * .pi / 180) * half
            let tidy = { (v: Double) in (v * 1000).rounded() / 1000 }
            return (Vec(tidy(c.x - dx), tidy(c.y - dy)), Vec(tidy(c.x + dx), tidy(c.y + dy)))
        }

        func mirror(_ v: Vec) -> Vec { Vec(PuzzleBoard.width - v.x, v.y) }

        func add(_ kind: PuzzlePiece.Kind, at c: Vec, degrees: Double?, mirrored: Bool) {
            if let degrees {
                let (a, b) = bar(at: c, degrees: degrees)
                pieces.append(PuzzlePiece(kind: kind, a: a, b: b))
                if mirrored { pieces.append(PuzzlePiece(kind: kind, a: mirror(b), b: mirror(a))) }
            } else {
                pieces.append(PuzzlePiece(kind: kind, a: c, b: nil))
                if mirrored { pieces.append(PuzzlePiece(kind: kind, a: mirror(c), b: nil)) }
            }
        }

        // A deck across the table, with one opening.
        if split {
            splitRow = 2
            for column in columns.indices { free.remove(splitRow * columns.count + column) }
        }
        if theme == .vault {
            // One long slope: a ball above it rolls over the shut door and
            // down to the gate instead of coming to rest on top.
            let flipped = random.chance(50)
            let slope = { (x: Double) in 8.5 + 0.2 * abs(7.4 - x) }
            let deck: [(PuzzlePiece.Kind, Double, Double)] = [
                (.wall, 0, 1.5), (.door, 1.5, 3.7), (.wall, 3.7, 6.3), (.oneWay, 6.3, 8.5), (.wall, 8.5, 10),
            ]
            for (kind, from, to) in deck {
                let a = Vec(from, kind == .oneWay ? 8.5 : slope(from))
                let b = Vec(to, kind == .oneWay ? 8.5 : slope(to))
                pieces.append(flipped ? PuzzlePiece(kind: kind, a: mirror(b), b: mirror(a))
                                      : PuzzlePiece(kind: kind, a: a, b: b))
            }
            for (kind, above) in [(PuzzlePiece.Kind.warp, false), (.warp, true), (.key, true)] {
                if let (c, centre) = take(where: { _, row in above ? row > splitRow : row < splitRow }) {
                    pieces.append(PuzzlePiece(kind: kind, a: !centre && random.chance(50) ? mirror(c) : c))
                }
            }
        } else if split {
            let gap = random.pick([3.0, 5.0, 7.0])
            let y = 8.9
            let slope = 0.22
            pieces.append(PuzzlePiece(kind: .wall, a: Vec(0, y + slope * (gap - 1.1)), b: Vec(gap - 1.1, y)))
            pieces.append(PuzzlePiece(kind: .wall, a: Vec(gap + 1.1, y),
                                      b: Vec(10, y + slope * (8.9 - gap))))
            pieces.append(PuzzlePiece(kind: theme == .doors ? .door : .oneWay,
                                      a: Vec(gap - 1.1, y), b: Vec(gap + 1.1, y)))
            if theme == .doors {
                if let (c, centre) = take(where: { _, row in row < splitRow }) {
                    pieces.append(PuzzlePiece(kind: .key, a: !centre && random.chance(50) ? mirror(c) : c))
                }
            } else {
                if let (c, centre) = take(where: { _, row in row < splitRow }) {
                    pieces.append(PuzzlePiece(kind: .warp, a: !centre && random.chance(50) ? mirror(c) : c))
                }
                if let (c, centre) = take(where: { _, row in row > splitRow }) {
                    pieces.append(PuzzlePiece(kind: .warp, a: !centre && random.chance(50) ? mirror(c) : c))
                }
            }
        }

        // Scenery.
        let scenery: [PuzzlePiece.Kind]
        switch theme {
        case .targets: scenery = [.post]
        case .bumpers: scenery = [.bumper, random.pick([.bumper, .rubber])]
        case .drops:   scenery = [random.pick([.bumper, .rubber])]
        case .doors:   scenery = [random.pick([.bumper, .post])]
        case .warps:   scenery = [random.pick([.bumper, .rubber])]
        case .full:    scenery = [.bumper, random.pick([.rubber, .post])]
        case .vault:   scenery = [random.pick([.bumper, .rubber, .post])]
        }
        for kind in scenery {
            guard let (c, centre) = take() else { break }
            let degrees: Double? = kind == .rubber ? random.pick([-50, -35, 35, 50]) : nil
            add(kind, at: c, degrees: degrees, mirrored: !centre)
        }

        // Goals: some on the side walls and the ceiling, the rest on the field.
        var left = goals
        let mounts: [(Vec, Double)] = [
            (Vec(0.16, 5.6), 90), (Vec(0.16, 7.6), 90), (Vec(0.16, 11.8), 90),
            (Vec(0.16, 13.4), 90), (Vec(2.9, 15.84), 0),
        ]
        var openMounts = Array(mounts.indices)
        while left > 0 {
            let kind: PuzzlePiece.Kind
            switch theme {
            case .drops: kind = random.pick([.drop, .drop, .target])
            case .targets: kind = random.pick([.target, .target, .lane])
            default: kind = random.pick([.target, .lane, .drop])
            }
            if kind == .target, !openMounts.isEmpty, random.chance(65) {
                let slot = openMounts.remove(at: random.pick(openMounts.count))
                let (c, degrees) = mounts[slot]
                let pair = left >= 2 && random.chance(60)
                if pair {
                    add(.target, at: c, degrees: degrees, mirrored: true)
                    left -= 2
                } else {
                    add(.target, at: random.chance(50) ? mirror(c) : c, degrees: degrees, mirrored: false)
                    left -= 1
                }
                continue
            }
            guard let (c, centre) = take() else { break }
            let degrees: Double? = kind == .lane ? nil : random.pick([-40, -25, 25, 40])
            let pair = !centre && left >= 2
            add(kind, at: !centre && !pair && random.chance(50) ? mirror(c) : c,
                degrees: degrees, mirrored: pair)
            left -= pair ? 2 : 1
        }

        return PuzzleBoard(id: id, pieces: pieces, outlanes: random.chance(35),
                           start: random.chance(50) ? .left : .right)
    }
}

/// A calendar day, as the player's own calendar has it.
struct PuzzleDay: Hashable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// From a board's id, "daily-2026-12-16".
    init?(id: String) {
        let parts = id.split(separator: "-")
        guard parts.count == 4, parts[0] == "daily",
              let year = Int(parts[1]), let month = Int(parts[2]), let day = Int(parts[3])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    init(date: Date = Date(), timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2026, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// The day `offset` days later, or earlier when it is negative.
    func advanced(by offset: Int) -> PuzzleDay {
        PuzzleDay(date: Date(timeIntervalSince1970: Double(number + offset) * 86_400),
                  timeZone: TimeZone(identifier: "GMT") ?? .current)
    }

    func formatted(_ locale: Locale, withYear: Bool = true) -> String {
        var style = Date.FormatStyle(locale: locale).day().month(.wide)
        if withYear { style = style.year() }
        style.timeZone = TimeZone(identifier: "GMT") ?? .current
        return Date(timeIntervalSince1970: Double(number) * 86_400).formatted(style)
    }

    var id: String { String(format: "daily-%04d-%02d-%02d", year, month, day) }

    /// Days since 1970, so consecutive days are consecutive numbers.
    var number: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT") ?? .current
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }
}
