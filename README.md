# Watchbeat


This is an Apple Watch silent metronome that only emits haptic feedback. 

## MVP

- An Apple Watch App
- Starts with a **Start** button.
- When user clicked **Start** button, App starts to emit haptic feedback every second and **Start** button switch to **Stop** button.
- The App keep beating until user clicked the **Stop** button or App gets killed. Wrist lowers / app backgrounds should not stop the beat.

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

- `Watchbeat Watch App/` — Swift sources (`WatchbeatApp`, `ContentView`, `MetronomeController`) and the asset catalog. Added to the target via an Xcode file-system-synchronized group.
- `Config/` — `Info.plist` (declares the `workout-processing` background mode and HealthKit usage strings) and `Watchbeat.entitlements` (HealthKit entitlement).
