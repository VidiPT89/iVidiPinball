import SwiftUI

/// A Stop-Time board: aim along the flipper, choose how hard, flip, watch.
struct PuzzleView: View {

    let audio: AudioEngine
    let haptics: HapticsEngine
    let onNext: (PuzzleBoard) -> Void
    let onBack: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: PuzzleModel
    @State private var dragStart: Int?
    @FocusState private var hasKeyboard: Bool
    /// The day the board was opened, which is the day it counts for even if
    /// midnight passes before it is solved.
    @State private var openedOn = PuzzleDay()

    init(board: PuzzleBoard, resuming progress: PuzzleProgress?, audio: AudioEngine, haptics: HapticsEngine,
         onNext: @escaping (PuzzleBoard) -> Void, onBack: @escaping () -> Void) {
        self.audio = audio
        self.haptics = haptics
        self.onNext = onNext
        self.onBack = onBack
        _model = State(initialValue: PuzzleModel(board: board, resuming: progress))
    }

    var body: some View {
        VStack(spacing: 10) {
            topBar
            coachLine
            boardView
            controls
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hudTypeSize()
        .overlay { if model.phase == .solved { solvedCard } }
        .animation(Motion.respectingReduceMotion(Motion.standard, reduceMotion: reduceMotion),
                   value: model.phase)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboard)
        .onKeyPress(phases: [.down, .repeat], action: key)
        .onAppear {
            model.audio = audio
            model.haptics = haptics
            let settings = settings, id = model.board.id
            let late = model.board.isDaily && id != openedOn.id
            model.onSolved = { settings.recordPuzzle(id, $0, late: late) }
            model.onProgress = { settings.keepPuzzle(id, $0) }
            hasKeyboard = true
            #if DEBUG
            runForQA()
            #endif
        }
        .onDisappear { model.stop() }
    }

    // MARK: - Top

    private var title: String {
        if model.board.isDaily {
            guard let day = PuzzleDay(id: model.board.id), day != openedOn else {
                return settings.t("puzzle.daily")
            }
            return day.formatted(settings.locale, withYear: false)
        }
        guard let chapter = model.board.chapter else { return "" }
        return "\(settings.t("puzzle.chapter.\(chapter.rawValue)")) \(model.board.number)"
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            roundButton("chevron.left", label: "academy.back", action: onBack)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Typography.title(19))
                    .foregroundStyle(palette.textColor)
                Text(settings.t("puzzle.fewest", model.board.par))
                    .font(Typography.label(12))
                    .foregroundStyle(palette.dimColor)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            counter(value: "\(model.litCount)/\(model.goalCount)", label: "puzzle.lit")
            counter(value: "\(model.flips)", label: "puzzle.flips")
        }
    }

    private func counter(value: String, label: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(Typography.score(20))
                .foregroundStyle(palette.accentColor)
                .contentTransition(.numericText())
            Text(settings.t(label))
                .font(Typography.label(10))
                .foregroundStyle(palette.dimColor)
        }
        .frame(minWidth: 52)
        .accessibilityElement(children: .combine)
    }

    /// One line that always says something useful: what went wrong, what this
    /// chapter's new piece does, or where the ball is heading.
    private var coachLine: some View {
        Text(coachText)
            .font(Typography.body(13))
            .foregroundStyle(model.notice == nil ? palette.dimColor : palette.dangerColor)
            .multilineTextAlignment(.center)
            .lineLimit(2, reservesSpace: true)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
    }

    private var coachText: String {
        switch model.notice {
        case .drained: return settings.t("puzzle.notice.drained")
        case .stalled: return settings.t("puzzle.notice.stalled")
        case .noHint:  return settings.t("puzzle.notice.noHint")
        case nil: break
        }
        if model.flips == 0, !model.board.isDaily, model.board.number <= 2,
           let chapter = model.board.chapter {
            return settings.t("puzzle.lesson.\(chapter.rawValue).\(model.board.number)")
        }
        return aimDescription
    }

    /// The aiming line in words, which is also what VoiceOver reads.
    private var aimDescription: String {
        let names = model.aim.hits.map { hit in
            settings.t("puzzle.piece.\(hit.piece.map { model.board.pieces[$0].kind.rawValue } ?? "wall")")
        }
        guard !names.isEmpty else { return settings.t("puzzle.aim.nothing") }
        return settings.t("puzzle.aim", names.joined(separator: " → "))
    }

    // MARK: - Board

    private var boardView: some View {
        PuzzleBoardCanvas(board: model.board, state: model.shown,
                          ball: model.ball, trail: reduceMotion ? [] : model.trail,
                          aim: model.phase == .aiming ? model.aim : nil,
                          raised: model.raisedFlipper, flashing: model.flashing)
            .overlay { if !reduceMotion { PuzzleSparks(bursts: model.bursts) } }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Blueprint.chalk.opacity(0.35), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(aimDrag)
            .simultaneousGesture(TapGesture().onEnded { model.hurry() })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel(Text(settings.t("puzzle.a11y.board", model.litCount, model.goalCount)))
            .accessibilityValue(Text(aimDescription))
    }

    /// Dragging anywhere on the board slides the ball along the blade, in the
    /// direction the finger moves.
    private var aimDrag: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { drag in
                guard model.phase == .aiming else { return }
                let start = dragStart ?? model.flip.notch
                dragStart = start
                let direction: Double = model.state.side == .left ? 1 : -1
                let notch = Double(start) + drag.translation.width * direction / 6
                model.flip.notch = max(0, min(Flip.notches - 1, Int(notch.rounded())))
            }
            .onEnded { _ in dragStart = nil }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                stepButton(model.state.side == .left ? -1 : 1, icon: "chevron.left")
                bladeSlider
                stepButton(model.state.side == .left ? 1 : -1, icon: "chevron.right")
            }
            NeonSegmented(options: FlipPower.allCases.map {
                ($0, settings.t("puzzle.power.\($0.rawValue)"))
            }, selection: Binding(get: { model.flip.power },
                                  set: { if model.phase == .aiming { model.flip.power = $0 } }))

            HStack(spacing: 10) {
                roundButton("arrow.uturn.backward", label: "puzzle.undo", size: 50, action: model.undo)
                    .disabled(!model.canUndo)
                    .opacity(model.canUndo ? 1 : 0.4)
                flipButton
                roundButton(model.isThinking ? "hourglass" : "lightbulb.fill",
                            label: "puzzle.hint", size: 50, action: model.hint)
                roundButton("arrow.counterclockwise", label: "puzzle.restart", size: 50,
                            action: model.restart)
            }
        }
        .frame(maxWidth: 520)
    }

    /// While the ball rolls the same button hurries it along.
    private var flipButton: some View {
        let rolling = model.phase == .rolling
        let enabled = model.phase == .aiming || (rolling && !model.isHurried)
        return NeonButton(title: settings.t(rolling ? "puzzle.hurry" : "puzzle.flip"),
                          systemImage: rolling ? "forward.fill" : "bolt.fill",
                          kind: rolling ? .secondary : .primary,
                          action: rolling ? model.hurry : model.play)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
    }

    /// Laid out like the blade it stands for: the pivot is on the outside.
    private var bladeSlider: some View {
        let left = model.state.side == .left
        let top = Double(Flip.notches - 1)
        return VStack(spacing: 0) {
            Slider(value: Binding(
                get: { left ? Double(model.flip.notch) : top - Double(model.flip.notch) },
                set: { value in
                    guard model.phase == .aiming else { return }
                    model.flip.notch = Int((left ? value : top - value).rounded())
                }), in: 0...top)
                .accessibilityLabel(Text(settings.t("puzzle.a11y.blade")))
                .accessibilityValue(Text(aimDescription))
                .accessibilityAdjustableAction { direction in
                    model.step(notches: direction == .increment ? 1 : -1)
                }
            HStack {
                Text(settings.t(left ? "academy.bladeBase" : "academy.bladeTip"))
                Spacer()
                Text(settings.t(left ? "academy.bladeTip" : "academy.bladeBase"))
            }
            .font(Typography.label(10))
            .foregroundStyle(palette.dimColor)
            .accessibilityHidden(true)
        }
    }

    private func stepButton(_ notches: Int, icon: String) -> some View {
        Button { model.step(notches: notches) } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(palette.textColor)
                .frame(width: 44, height: 40)
                .background(Capsule().fill(palette.surfaceRaisedColor))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityHidden(true)
    }

    private func roundButton(_ icon: String, label: String, size: CGFloat = 40,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(palette.textColor)
                .frame(width: size, height: size)
                .background(Circle().fill(palette.surfaceRaisedColor))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(settings.t(label)))
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        let outwards = model.state.side == .left ? 1 : -1
        switch press.key {
        case .leftArrow:  model.step(notches: -outwards)
        case .rightArrow: model.step(notches: outwards)
        case .upArrow:    model.step(power: 1)
        case .downArrow:  model.step(power: -1)
        case .space, .return:
            guard press.phase == .down else { return .handled }
            switch model.phase {
            case .solved:  advance()
            case .aiming:  model.play()
            case .rolling: model.hurry()
            }
        case .escape:     onBack()
        default:
            switch press.characters.lowercased() {
            case "z": model.undo()
            case "h": model.hint()
            case "r": model.restart()
            default: return .ignored
            }
        }
        return .handled
    }

    // MARK: - Solved

    private var nextBoard: PuzzleBoard? {
        model.board.isDaily ? nil : PuzzleLibrary.next(after: model.board)
    }

    private func advance() {
        if let nextBoard { onNext(nextBoard) } else { onBack() }
    }

    private var shareText: String {
        let day = PuzzleDay(id: model.board.id) ?? openedOn
        return settings.t("puzzle.shareText", day.formatted(settings.locale),
                          PuzzleShare.stars(model.stars, usedHint: model.usedHint),
                          model.flips, model.board.par, PuzzleShare.marks(model.log))
    }

    private var solvedCard: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 14) {
                StarRow(stars: model.stars, size: 34)
                Text(settings.t(model.isPerfect ? "puzzle.perfect" : "puzzle.solved"))
                    .font(Typography.display(28))
                    .foregroundStyle(palette.textColor)
                Text(settings.t("puzzle.result", model.flips, model.board.par))
                    .font(Typography.body(15))
                    .foregroundStyle(palette.dimColor)
                    .multilineTextAlignment(.center)
                if model.board.id == openedOn.id {
                    Text(settings.t("puzzle.streak", settings.dailyStreak))
                        .font(Typography.title(17))
                        .foregroundStyle(palette.accentColor)
                }
                if model.board.isDaily {
                    ShareLink(item: shareText) {
                        Label(settings.t("gameover.share"), systemImage: "square.and.arrow.up")
                            .font(Typography.title(17))
                            .foregroundStyle(palette.accentColor)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
                if nextBoard != nil {
                    NeonButton(title: settings.t("puzzle.next"), systemImage: "arrow.right",
                               kind: .primary, action: advance)
                }
                NeonButton(title: settings.t("academy.again"), systemImage: "arrow.counterclockwise",
                           kind: .secondary, action: model.restart)
                NeonButton(title: settings.t("puzzle.toList"), systemImage: "square.grid.2x2.fill",
                           kind: .ghost, action: onBack)
            }
            .padding(22)
            .frame(maxWidth: 380)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(palette.surfaceColor))
            .padding(20)
            if model.isPerfect, !reduceMotion { PuzzleConfetti().ignoresSafeArea() }
        }
        .accessibilityAddTraits(.isModal)
        .transition(.opacity)
    }

    #if DEBUG
    /// `IVIDIPINBALL_PUZZLE_STEP` sets the board up for a screenshot:
    /// `aim` takes a hint, `roll` plays it, `solve` plays to the end,
    /// `perfect` does the same without the hints.
    private func runForQA() {
        guard let step = ProcessInfo.processInfo.environment["IVIDIPINBALL_PUZZLE_STEP"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            if step == "perfect" {
                let board = model.board
                let best = await Task.detached { PuzzleSolver(board: board).solve(from: board.initialState) }.value
                for flip in best?.flips ?? [] {
                    model.flip = flip
                    model.play()
                    while model.phase == .rolling { try? await Task.sleep(for: .milliseconds(50)) }
                }
                return
            }
            repeat {
                model.hint()
                while model.isThinking { try? await Task.sleep(for: .milliseconds(50)) }
                if step == "aim" { return }
                try? await Task.sleep(for: .milliseconds(600))
                model.play()
                while model.phase == .rolling { try? await Task.sleep(for: .milliseconds(50)) }
            } while step == "solve" && model.phase != .solved
        }
    }
    #endif
}
