# Piano Tiles — Godot 4.3

A portrait Android rhythm game starter. Tap four-lane falling tiles in time with three original melodies synthesized locally at runtime. No network access or external music files are required.

## Open locally
1. Install Godot 4.3.
2. Open `project.godot`.
3. Run the project.

## Android APK
The workflow at `.github/workflows/android.yml` builds a debug APK and uploads it as the `PianoTiles-Android-APK` artifact. Open the repository's Actions tab after pushing or manually starting the workflow.

## Current features
- Portrait-oriented four-lane rhythm gameplay
- Classic, Arcade, Zen and Challenge mode selection
- Three locally synthesized melodies
- Timing grades, score, combo and accuracy
- Pause/resume, retry and local best-score/settings storage
- Music volume, effects volume, vibration and visual-effect toggles
- Offline-first Android export preset

This is an early playable build, not a fully QA-tested release. Hold notes, multi-touch double notes, achievements and leaderboards are not implemented yet. Test the exported APK on a real device before distributing it.
