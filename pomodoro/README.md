# Pomodoro (macOS)

A small native SwiftUI Pomodoro timer for macOS 13 (Ventura) and later. It has two modes:

- **Classic Pomodoro.** Focus / short break / long break. You set the minutes for each, how many focus sessions to run, and how often the long break comes.
- **Todo.** A list of tasks, each with its own time allotment, run in order, with an optional break of a length you pick between tasks.

**Look:** two colors only: tomato red and light blue. A light-blue background with a soft blurred haze, a big out-of-focus tomato behind the timer, grid-paper cards, pale-blue sticky notes, the handwritten font Gaegu, and Quicksand for the countdown (both bundled in `Fonts/` under the SIL Open Font License). All of it is drawn in code (`Theme.swift`), so there are no image files.

**Study log (⌘L):** every day the app records time studied (focus sessions and tasks only, not breaks), pomodoros completed, and the names of tasks you finished. A task counts as finished when its time runs out or when you press ✓ to mark it done early. The log shows today's totals, the tasks crossed off, your day streak, and a 7-day chart (hover a bar for that day's details). Today's numbers are also on a sticky note in the corner of the window and in the menu bar menu.

It also has:
- A live countdown in the **menu bar**: a little tomato and the time in Quicksand (a sliced-open tomato during breaks). Click it for a themed panel with the ring, pause / skip / restart, what's next, and today's totals
- A progress ring, a list of every block in the plan with finished ones checked off, and the time the plan will finish
- Notifications and a chime when each block ends, plus an option to auto-start the next block
- Settings and task lists saved between launches
- Shortcuts: **Space** pause/resume (on the timer screen), **⌘P** pause/resume, **⌘]** skip, **⌘R** restart block, **⌘.** end session, **⌘L** study log

Controls are mostly icons, and every one shows a tooltip when you hover over it.

The timer counts down to a fixed end time instead of counting ticks, so it stays accurate if the Mac sleeps or the app is in the background.

## Requirements

Xcode 15+ (or the Command Line Tools with Swift 5.9+), on macOS 13+.

## Build and install

```bash
./scripts/build-app.sh
cp -R build/Pomodoro.app /Applications/
```

Open it from Applications or Spotlight. The first time, macOS asks whether Pomodoro may send notifications; allow it.
Because the app is self-signed, Gatekeeper may stop it the first time. If so, right-click it, choose **Open**, then **Open** again.

## Quick dev run

```bash
swift run
```

When run this way the app isn't inside a `.app` bundle, so macOS won't deliver notifications. It plays the chime and bounces the Dock icon instead. Use the build script for the real thing.

To edit in Xcode: `open Package.swift`, choose the *Pomodoro* scheme, then press ⌘R.

## Code layout

| File | What it does |
| --- | --- |
| `Models.swift` | Modes, settings, tasks, and turning each into a list of timed `Segment`s |
| `TimerEngine.swift` | Runs the segments: start, pause, skip, auto-advance |
| `AppStore.swift` | Saved settings (UserDefaults) and end-of-block notifications |
| `SetupViews.swift` | The setup screens for Classic and Todo |
| `TimerViews.swift` | The running timer and the finished screen |
| `Stats.swift` | The daily study log: storage plus the stats sheet and week chart |
| `Theme.swift` | Colors, handwriting font, blurry backdrop, tomatoes, paper cards, buttons |
| `MenuBar.swift` | The menu bar item (custom-drawn so it can use Quicksand) and its dropdown panel |
| `PomodoroApp.swift` | App entry point, window, menu bar item, notification setup |
