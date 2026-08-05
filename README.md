# Watchbeat


This is an Apple Watch silent metronome that only emits haptic feedback. 

## MVP

- An Apple Watch App
- Starts with a **Start** button.
- When user clicked **Start** button, App starts to emit haptic feedback every second and **Start** button switch to **Stop** button.
- The App keep beating until user clicked the **Stop** button or App gets killed. Wrist lowers / app backgrounds should not stop the beat.

## Saved sequences

- The app opens on a **library of saved sequences**. Each row shows the sequence
  compactly — interval seconds as numbers, pauses as `P`, joined by `-` — with
  its repeat count (`×N`, or `∞` for forever) on the right. e.g. `3s → Pause →
  5s` repeated 3× reads as `3-P-5   ×3`. Tap a row to edit it; swipe left to
  delete.
- Tap **Add sequence** to build a new one in the setup view. **Start** saves the
  sequence and begins the metronome; **Cancel** discards your edits (a brand-new
  sequence you cancel is never added). Tapping **Stop** while running returns to
  the library.

## Configurable intervals & intensity

- A sequence is an ordered list of **intervals** (whole seconds). The app beats
  after each interval in turn, then repeats the sequence. For example
  `3s, 2s, 10s` beats at +3s, +5s, +15s, +18s, … until you tap **Stop**.
- Tap **Add interval** to open a picker, dial the seconds with the Digital
  Crown, and confirm with ✓ (or ✗ to discard). Swipe left to delete an item.
- Drop a **Pause** into the sequence to make the metronome stop and wait. When
  a pause is reached the countdown box shows a **Resume** button; tapping it
  continues to the next item. For example `3s → Pause → 10s → Pause` beats after
  3s, waits for Resume, beats 10s later, waits for Resume, then the cycle
  restarts.
- Pick a **beat intensity** — Light / Medium / Strong. watchOS has no
  continuous strength control, so each level maps to a progressively stronger
  system haptic (`.click` → `.start` → `.notification`). Default is **Strong**.
- Pick a **feedback style** to stand out from ordinary notifications:
  - **Simple** (default) — one haptic per beat at the chosen intensity.
  - **Tide** — the per-beat haptic ramps up then eases across the cycle, with a
    double strong pulse at the cycle end.
  - **Progress** — a light tick every second through each interval, a double
    strong pulse at the cycle end, and a triple strong pulse on pause.
- Set a **repeat count** — how many times the sequence plays through. `∞`
  (the default) loops until you tap **Stop**; otherwise it runs that many cycles
  and then shows a **Finished** screen — tap **OK** to return to the sequence
  list. The running screen shows `cycle X / N`.
- Beat timing is scheduled against absolute fire times, so it doesn't drift
  over a long session.
- While running, the screen shows a live **countdown** to the next beat and the
  length of the interval that follows it, above the **Stop** button.
- Every beat is logged (with a timestamp) via the unified logging system
  (`os.Logger`, subsystem `com.watchbeat.app`, category `beat`). View them in
  Xcode's console while running, or in Console.app by filtering on that
  subsystem. Start/stop are logged too.

## Build & Run

1. Open `Watchbeat.xcodeproj` in Xcode 16 or later.
2. Select the **Watchbeat Watch App** scheme and an Apple Watch (Series 6+) destination or simulator.
3. To run on a **physical watch**, set your signing team without committing it: copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set `DEVELOPMENT_TEAM = <your team id>`. That file is git-ignored, so your Team ID never lands in the repo. The **Simulator** needs no team.
4. Build & Run (⌘R).

Signing is wired through `Config/Signing.xcconfig`, which optionally includes the git-ignored `Config/Local.xcconfig`. Because the team comes from an xcconfig rather than the project file, picking it never rewrites `project.pbxproj` — so your Team ID stays out of git.

## How it stays beating in the background

watchOS suspends a normal app when the wrist lowers or the app backgrounds. To
keep emitting haptics, Watchbeat starts an `HKWorkoutSession` (HealthKit) while
the metronome is running. An active workout session keeps the app in the
runtime's foreground state, so the per-second timer and `WKInterfaceDevice`
haptics keep firing until the user taps **Stop** or the app is killed.

## Project layout

- `Watchbeat Watch App/` — Swift sources (`WatchbeatApp`, `ContentView`, `MetronomeController`, `SequenceStore`, `BeatSequence`, `SequenceItem`, `BeatIntensity`, `FeedbackStyle`) and the asset catalog. Added to the target via an Xcode file-system-synchronized group.
- `Config/` — `Info.plist` (declares the `workout-processing` background mode and HealthKit usage strings) and `Watchbeat.entitlements` (HealthKit entitlement).
