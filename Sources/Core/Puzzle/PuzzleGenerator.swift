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
}

/// Lays out boards and keeps only the ones the solver can finish in the
/// number of flips asked for.
enum PuzzleGenerator {

    static func board(id: String, theme: PuzzleTheme, goals: Int,
                      par: ClosedRange<Int>, seed: UInt64, maxTries: Int = 400) -> PuzzleBoard? {
        var random = PuzzleRandom(seed: seed)
        for _ in 0..<maxTries {
            if Task.isCancelled { return nil }
            var board = layout(id: id, theme: theme, goals: goals, random: &random)
            guard board.goalIndices.count == goals else { continue }
            let solver = PuzzleSolver(board: board)
            guard let solution = solver
                .solve(from: board.initialState, maxFlips: par.upperBound, maxStates: 400),
                  par.contains(solution.flips.count), solution.finishers >= 3,
                  solver.flipsByAimingLine(limit: solution.flips.count + 4) != nil
            else { continue }
            board.par = solution.flips.count
            return board
        }
        return nil
    }

    /// The board of the day: the same for everyone on that date, with no
    /// server involved.
    static func daily(_ day: PuzzleDay) -> PuzzleBoard? {
        let seed = UInt64(day.number)
        let theme = PuzzleTheme.allCases[day.number % PuzzleTheme.allCases.count]
        return board(id: day.id, theme: theme, goals: 4, par: 2...4,
                     seed: seed &* 0x2545F4914F6CDD1D)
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
        let split = theme == .doors || theme == .warps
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

    init(date: Date = Date(), timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2026, month: parts.month ?? 1, day: parts.day ?? 1)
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
