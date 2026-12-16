import SwiftUI

/// The board of the day, the days before it and the chapters, each board shown as a small
/// drawing of itself. Nothing is locked.
struct PuzzleListView: View {

    let onBoard: (PuzzleBoard) -> Void
    let onBack: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @State private var daily: PuzzleBoard?
    @State private var archive: [PuzzleBoard] = []
    @State private var day = PuzzleDay()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Label(settings.t("academy.back"), systemImage: "chevron.left")
                        .font(Typography.label(15))
                        .foregroundStyle(palette.textColor)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(palette.surfaceRaisedColor))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Label("\(settings.puzzleStars)/\(PuzzleLibrary.boards.count * 3)", systemImage: "star.fill")
                    .font(Typography.mono(14))
                    .foregroundStyle(palette.accentColor)
                    .accessibilityLabel(Text(settings.t("academy.stars", settings.puzzleStars,
                                                        PuzzleLibrary.boards.count * 3)))
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(settings.t("puzzle.title"))
                        .font(Typography.display(30))
                        .foregroundStyle(palette.textColor)
                        .accessibilityAddTraits(.isHeader)
                    Text(settings.t("puzzle.intro"))
                        .font(Typography.body(14))
                        .foregroundStyle(palette.dimColor)
                        .fixedSize(horizontal: false, vertical: true)
                    dailyCard
                    if !archive.isEmpty { archiveStrip }
                    ForEach(PuzzleLibrary.chapters, id: \.self) { chapter($0) }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: day) {
            let day = day
            let made = await Task.detached(priority: .userInitiated) {
                PuzzleLibrary.daily(day)
            }.value
            if Task.isCancelled { return }
            daily = made
            let earlier = await Task.detached(priority: .userInitiated) {
                PuzzleLibrary.archive(before: day).compactMap { PuzzleLibrary.daily($0) }
            }.value
            if !Task.isCancelled { archive = earlier }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, PuzzleDay() != day {
                daily = nil
                day = PuzzleDay()
            }
        }
    }

    private var dailyCard: some View {
        Button { if let daily { onBoard(daily) } } label: {
            GlowCard(padding: 14) {
                HStack(spacing: 16) {
                    Group {
                        if let daily {
                            thumbnail(daily)
                        } else {
                            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 75, height: 120)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(settings.t("puzzle.daily"))
                            .font(Typography.title(20))
                            .foregroundStyle(palette.textColor)
                        Text(settings.t("puzzle.dailyBody"))
                            .font(Typography.body(13))
                            .foregroundStyle(palette.dimColor)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(settings.t("puzzle.streak", settings.dailyStreak))
                            .font(Typography.label(13))
                            .foregroundStyle(palette.accentColor)
                        if let record = settings.puzzleRecord(day.id) {
                            StarRow(stars: record.stars, size: 13)
                        } else if settings.puzzleInPlay(day.id) != nil {
                            Text(settings.t("puzzle.inPlay"))
                                .font(Typography.label(13))
                                .foregroundStyle(palette.dimColor)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(daily == nil)
    }

    private var archiveStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.t("puzzle.archive"))
                .font(Typography.title(16))
                .foregroundStyle(palette.textColor)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(archive, id: \.id) { board in
                        if let day = PuzzleDay(id: board.id) { archiveCell(board, day) }
                    }
                }
            }
            .frame(height: 148)
        }
    }

    private func archiveCell(_ board: PuzzleBoard, _ day: PuzzleDay) -> some View {
        let stars = settings.puzzleRecord(board.id)?.stars ?? 0
        return Button { onBoard(board) } label: {
            VStack(spacing: 5) {
                thumbnail(board)
                    .overlay(alignment: .topTrailing) { inPlayBadge(board) }
                    .frame(width: 66, height: 106)
                Text(verbatim: String(format: "%02d/%02d", day.day, day.month))
                    .font(Typography.mono(11))
                    .foregroundStyle(palette.dimColor)
                StarRow(stars: stars, size: 9)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(day.formatted(settings.locale)))
        .accessibilityValue(Text(status(board)))
    }

    @ViewBuilder
    private func inPlayBadge(_ board: PuzzleBoard) -> some View {
        if settings.puzzleInPlay(board.id) != nil {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Blueprint.goal, Blueprint.paperDeep)
                .padding(5)
        }
    }

    /// What VoiceOver says about a board: its stars, and if it is half played.
    private func status(_ board: PuzzleBoard) -> String {
        let stars = settings.t("academy.stars", settings.puzzleRecord(board.id)?.stars ?? 0, 3)
        return settings.puzzleInPlay(board.id) == nil ? stars : "\(stars), \(settings.t("puzzle.inPlay"))"
    }

    private func chapter(_ theme: PuzzleTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(settings.t("puzzle.chapter.\(theme.rawValue)"))
                .font(Typography.title(20))
                .foregroundStyle(palette.textColor)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                      spacing: 12) {
                ForEach(PuzzleLibrary.boards(in: theme), id: \.id) { board in
                    cell(board, theme)
                }
            }
        }
        .padding(.top, 8)
    }

    private func cell(_ board: PuzzleBoard, _ theme: PuzzleTheme) -> some View {
        let record = settings.puzzleRecord(board.id)
        return Button { onBoard(board) } label: {
            VStack(spacing: 6) {
                thumbnail(board)
                    .overlay(alignment: .topLeading) {
                        Text("\(board.number)")
                            .font(Typography.title(13))
                            .foregroundStyle(Blueprint.paperDeep)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(record?.perfect == true ? Blueprint.goal
                                                                             : Blueprint.chalk))
                            .padding(6)
                    }
                    .overlay(alignment: .topTrailing) { inPlayBadge(board) }
                StarRow(stars: record?.stars ?? 0, size: 12)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("\(settings.t("puzzle.chapter.\(theme.rawValue)")) \(board.number)"))
        .accessibilityValue(Text(status(board)))
    }

    private func thumbnail(_ board: PuzzleBoard) -> some View {
        PuzzleBoardCanvas(board: board, state: board.initialState, isThumbnail: true)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Blueprint.chalk.opacity(0.3), lineWidth: 1))
    }
}
