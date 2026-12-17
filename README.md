<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png" alt="iVidiPinball app icon" width="160">
</p>

# iVidiPinball 🎱

> Pinball, one flip at a time. Time stops while the ball is on the flipper: choose where to strike it and how hard, and light the whole board in as few flips as you can. With a full 90s-style table for when you want the reflexes back. Native on iOS and macOS.

[![Report Bug](https://img.shields.io/badge/Report-Bug-red)](https://github.com/VidiPT89/iVidiPinball/issues)
[![Request Feature](https://img.shields.io/badge/Request-Feature-blue)](https://github.com/VidiPT89/iVidiPinball/issues)
[![CI](https://github.com/VidiPT89/iVidiPinball/actions/workflows/ci.yml/badge.svg)](https://github.com/VidiPT89/iVidiPinball/actions/workflows/ci.yml)

<p align="center">
  <img src="assets/demo.gif" alt="iVidiPinball gameplay on iPhone: launching the ball, pop bumpers and the bonus display" width="320">
</p>

## ✨ Features

- ✅ **Stop-Time**: turn-based pinball puzzles. 42 boards in seven chapters (targets, drop targets, bumpers, keys and doors, warps, and two of long boards that take four or five flips), an aiming line that shows the first three bounces, undo and hints
- ✅ **A board of the day**, generated on the device from the date, the same for everyone, harder towards the weekend, with a streak, the last 30 days to catch up on, a spoiler-free result to share and an optional reminder
- ✅ **A proved minimum for every board**: a deterministic physics engine written for this mode, and a breadth-first solver that tries every flip a player could make
- ✅ **Pick up where you left off**: a half-played board waits exactly as it was, and a long roll can be sped up
- ✅ **Playable without reflexes**: nothing is timed, the aiming line is also described in words for VoiceOver, and the instructions follow the text size set in the system
- ✅ **Flipper Academy**: six drills for the skills real players learn (cradle, dead-flipper catch, tap pass, ramp, drop-target and jackpot-target shots), judged on the real table, with the reason for every miss, catch timing in milliseconds, a blade guide that charts where along the flipper you flipped, slow motion and bronze/silver/gold mastery
- ✅ A full 90s playfield — three pop bumpers, two slingshots, a five-target drop bank, four standup targets, two ramps, two orbits, a spinner, two saucers, a magnet and the P-I-N-B rollover lanes
- ✅ Two flippers on real pin joints, as on the classic 90s tables, a pull-and-release plunger, and a nudge that tilts the table if you push your luck three times in two seconds
- ✅ Six chained missions — Warm-Up, Ramp Rush, Target Frenzy, Orbit Loop, Lock 3 and Jackpot Hunt — leading into the Final Shot wizard mode, tracked on a lit mission ladder under the top arch; beating it relights the ladder for another round
- ✅ A 90s skill shot: the lit lane walks across P-I-N-B while you aim, and the flipper buttons move the lit lanes (lane change)
- ✅ An amber dot-matrix display for the score, jackpots, TILT and the end-of-ball bonus counted out line by line, which introduces every mission with its goal
- ✅ Three-ball multiball where everything scores double, lit jackpots and super jackpots
- ✅ Combo multiplier up to 8× on back-to-back ramps and orbits, player multiplier up to 5× from the lanes and the drop bank
- ✅ Ball save, extra balls, end-of-ball bonus, a stuck-ball watchdog, and a ten-entry high score table with initials, written down the moment the game ends
- ✅ Lamp inserts that flash at the shot to make, general illumination that goes out on a tilt, lamp flashes on a jackpot and cabinet movement when nudged
- ✅ Fully synthesised audio and Core Haptics — no sound files, every effect generated at launch
- ✅ Bilingual PT-PT / English in-app language switch, independent of your device language
- ✅ Dark, Light and System appearance, with the iVidi.dev orange, burnt yellow and black
- ✅ Animated splash screen with developer credits, then straight into the main menu
- ✅ Touch controls on iPhone and iPad, full keyboard play on the Mac, and Reduce Motion support throughout
- ✅ Shared SwiftUI codebase running natively on both iPhone/iPad and Mac

## 🛠️ Tech Stack

| Category | Technology |
|----------|------------|
| Language | Swift 6 (strict concurrency) |
| UI | SwiftUI |
| Classic table | SpriteKit physics and rendering |
| Stop-Time | Own fixed-step simulation and solver, SwiftUI Canvas |
| Audio | AVFoundation (synthesized SFX and music) |
| Haptics | Core Haptics |
| Project | XcodeGen |
| Min. iOS | 17.0 |
| Min. macOS | 14.0 |

## 🚀 Quick Start

### Prerequisites

- Xcode 16+ on macOS
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you change the file structure (`brew install xcodegen`)

### Installation

```bash
git clone https://github.com/VidiPT89/iVidiPinball.git
cd iVidiPinball
open iVidiPinball.xcodeproj
```

Pick the `iVidiPinball-iOS` or `iVidiPinball-macOS` scheme and run (`⌘R`).

> The Xcode project is generated with XcodeGen from `project.yml`. If you add or move Swift files, regenerate it with `xcodegen generate`.

## 📖 Usage

1. Watch the splash screen, then choose **Stop-Time** for the puzzles: drag on the board to aim along the flipper, pick tap, half or full, and press **Flip**. The rest of this list is about the **Classic Table**
2. Drag down anywhere and release to pull the plunger — the further you pull, the harder the ball is launched
3. Tap the left or right half of the screen for that flipper
4. Flick a finger sideways while holding a flipper to nudge the table. Three nudges in two seconds cause a **TILT** and cost you the ball
5. Open the **Academy** from the menu to practise one skill at a time: ten attempts per drill, with a coaching line after each one
6. Shoot a saucer to start a mission. Finish all six to unlock **Final Shot**, and clear **Lock 3** to start multiball
7. Chain ramps and orbits within four seconds to build the combo up to 8×, and complete the **P-I-N-B** lanes to raise the player multiplier up to 5×
8. On the Mac: `←` / `→` flippers, `Space` hold and release to launch, `N` / `M` nudge, `Esc` pause
9. Switch language, appearance, sound and controls any time from **Settings**

## 🧪 Testing

```bash
xcodebuild -project iVidiPinball.xcodeproj -scheme iVidiPinball-macOS -destination 'platform=macOS' test
xcodebuild -project iVidiPinball.xcodeproj -scheme iVidiPinball-iOS -destination 'generic/platform=iOS Simulator' build
xcodebuild -project iVidiPinball.xcodeproj -scheme iVidiPinball-macOS -destination 'platform=macOS' build
```

The suite covers rules, table clearances, persistence, translations and SpriteKit scene regressions, including an off-screen table render. Release builds keep the macOS hardened runtime enabled; Debug disables it so XCTest can load its test bundle.

## 📄 License

Distributed under the MIT License. See [LICENSE](LICENSE) for details.

## 👨‍💻 Author

**David Arsénio Martins**

- 🌐 Website: [ividi.dev](https://ividi.dev)
- 🐙 GitHub: [@VidiPT89](https://github.com/VidiPT89)

## 🤝 Contributing

Contributions, issues and feature requests are welcome. Feel free to check the [issues page](https://github.com/VidiPT89/iVidiPinball/issues).

---

<p align="center">Developed by <a href="https://ividi.dev">David Arsénio Martins</a></p>
<p align="center">⭐ If you like this project, give it a star!</p>
