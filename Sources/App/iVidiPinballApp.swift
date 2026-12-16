import SwiftUI

@main
struct iVidiPinballApp: App {

    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .preferredColorScheme(settings.colorScheme)
        }
        #if os(macOS)
        .defaultSize(width: 560, height: 940)
        .windowResizability(.contentMinSize)
        .commands {
            // The cabinet is the whole point, so nothing here should let the
            // player open a second one or tile it away.
            CommandGroup(replacing: .newItem) {}
        }
        #endif
    }
}

/// Where the player is. Deliberately a small, flat set: a pinball machine has
/// one screen and a few panels, not a navigation stack.
enum Screen: Equatable {
    case splash
    case menu
    case puzzles
    case puzzle(PuzzleBoard)
    case game
    case academy
    case drill(DrillID)
}

enum Panel: String, Identifiable {
    case settings, highScores, howToPlay, about
    var id: String { rawValue }
}

struct RootView: View {

    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var screen: Screen = RootView.firstScreen
    @State private var panel: Panel? = QAFlags.panel
    @State private var audio = AudioEngine()
    @State private var haptics = HapticsEngine()

    private var palette: Palette {
        Palette.resolve(settings.colorScheme ?? systemScheme)
    }

    var body: some View {
        ZStack {
            palette.backgroundColor.ignoresSafeArea()
            palette.backdropGradient.ignoresSafeArea()

            switch screen {
            case .splash:
                SplashView { advance(to: .menu) }
                    .transition(.opacity)

            case .menu:
                MenuView(
                    onPuzzles: { advance(to: .puzzles) },
                    onPlay: { advance(to: .game) },
                    onAcademy: { advance(to: .academy) },
                    onOpen: { panel = $0 })
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))

            case .puzzles:
                PuzzleListView(onBoard: { advance(to: .puzzle($0)) },
                               onBack: { advance(to: .menu) })
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))

            case .puzzle(let board):
                PuzzleView(board: board, resuming: settings.puzzleInPlay(board.id), audio: audio, haptics: haptics,
                           onNext: { advance(to: .puzzle($0)) },
                           onBack: { advance(to: .puzzles) })
                    .id(board.id)
                    .transition(.opacity)

            case .game:
                GameView(audio: audio, haptics: haptics,
                         onQuit: { advance(to: .menu) })
                    .transition(.opacity)

            case .academy:
                AcademyView(onDrill: { advance(to: .drill($0)) },
                            onBack: { advance(to: .menu) })
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))

            case .drill(let drill):
                DrillView(drill: drill, audio: audio, haptics: haptics,
                          onNext: { advance(to: .drill($0)) },
                          onBack: { advance(to: .academy) })
                    .id(drill)
                    .transition(.opacity)
            }
        }
        .environment(\.palette, palette)
        .tint(palette.accentColor)
        .sheet(item: $panel) { panel in
            panelView(for: panel)
                .environment(settings)
                .environment(\.palette, self.palette)
                .tint(self.palette.accentColor)
                .preferredColorScheme(settings.colorScheme)
        }
        .onAppear {
            audio.isSoundEnabled = settings.soundEnabled
            audio.isMusicEnabled = settings.musicEnabled
            haptics.isEnabled = settings.hapticsEnabled
            audio.start()
            haptics.start()
        }
        .onChange(of: settings.soundEnabled) { _, new in audio.isSoundEnabled = new }
        .onChange(of: settings.musicEnabled) { _, new in audio.setMusic(enabled: new) }
        .onChange(of: settings.hapticsEnabled) { _, new in haptics.isEnabled = new }
        .onChange(of: settings.dailyReminder) { _, reminder in reminder.schedule() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if settings.reminderEnabled { settings.dailyReminder.schedule() }
                audio.start()
                haptics.start()
            default:
                // Hand the audio session and the haptic engine back while the
                // game is not on screen, instead of holding them open.
                audio.stop()
                haptics.stop()
            }
        }
    }

    @ViewBuilder
    private func panelView(for panel: Panel) -> some View {
        switch panel {
        case .settings:   SettingsView()
        case .highScores: HighScoresView()
        case .howToPlay:  HowToPlayView()
        case .about:      AboutView()
        }
    }

    /// The title card, unless a debug flag asks for a game or a panel.
    private static var firstScreen: Screen {
        if QAFlags.panel != nil { return .menu }
        if let board = QAFlags.puzzle { return .puzzle(board) }
        if QAFlags.puzzles { return .puzzles }
        if QAFlags.menu { return .menu }
        if let drill = QAFlags.drill { return .drill(drill) }
        if QAFlags.academy { return .academy }
        return QAFlags.startsInGame ? .game : .splash
    }

    private func advance(to next: Screen) {
        let animation = Motion.respectingReduceMotion(Motion.standard,
                                                      reduceMotion: reduceMotion)
        withAnimation(animation) { screen = next }
    }
}
