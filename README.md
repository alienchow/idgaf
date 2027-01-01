<p align="center">
  <img src="assets/images/idgaf_icon.png" alt="IDGAF App Icon" width="108" />
</p>

<h1 align="center">IDGAF</h1>

<p align="center">
  <strong>Intent Driven Gains And Fitness</strong><br/>
  An offline-first Android strength training, nutrition, and body-tracking app with a built-in AI Coach.
</p>

<p align="center">
  <a href="#what-it-does">Features</a> ·
  <a href="#use-with-your-favorite-ai">AI Bridge</a> ·
  <a href="#building-from-source">Build</a>
</p>

---

IDGAF is built for lifters who want to walk into the gym, log their session without friction, and know what to lift next. Everything lives on your phone—no accounts, no subscriptions, and no internet connection required to train.

| Dashboard (Light) | Dashboard (Dark) | Active Workout | Dark Mode Workout |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dashboard-light.png" alt="Dashboard Light" width="210" /> | <img src="docs/screenshots/dashboard-dark.png" alt="Dashboard Dark" width="210" /> | <img src="docs/screenshots/active-workout-readiness-light.png" alt="Active Workout Light" width="210" /> | <img src="docs/screenshots/active-workout-readiness-dark.png" alt="Active Workout Dark" width="210" /> |

| Coach AI Inbox | Agent Bridge | Routines | Metrics & Body Scans |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/coach-ai-light.png" alt="Coach AI" width="210" /> | <img src="docs/screenshots/agent-bridge-light.png" alt="Agent Bridge" width="210" /> | <img src="docs/screenshots/routines-light.png" alt="Routines" width="210" /> | <img src="docs/screenshots/metrics-dark.png" alt="Metrics Dark" width="210" /> |

---

## What It Does

### Fast, Flexible Workout Logging
- **Log sets with one hand:** Check off sets, adjust weight or reps on the fly, track supersets and drop sets, and add optional warm-up or post-workout cardio timers.
- **Rest timers that don't lose time:** Automatic rest countdowns keep accurate time even when you switch apps or lock your screen.
- **Adapt mid-workout:** Equipment taken? Swap any exercise for a smart alternative or search the full library. You can also add exercises mid-session (for today only or saved to your routine), drag to reorder, and undo accidental removals.
- **Plate & machine base-weight helper:** Set the starting weight of any bar or machine (like a 45° leg press sled, barbell, or Smith machine) and see the fewest plates needed per side to hit your target load.
- **Fix past logs anytime:** Retroactively edit or delete completed workouts and weigh-ins, with confirmation and undo.

### Built-In AI Coach
- **Next-session targets that make sense:** Suggests warm-ups, working weights, and rep targets using real gym weight increments—and accounts for fatigue across consecutive sets. Turn AI suggestions off globally or per exercise whenever you prefer your previous numbers.
- **Works around injuries:** Log temporary injuries by body area, side, and severity in Settings. Coach AI automatically lightens affected lifts and suggests safer swaps until you mark yourself recovered.
- **Balanced programming on your terms:** See weekly volume by muscle group and subgroup, prioritize or ignore specific muscles, set daily time or set caps, and exclude exercises you don't want to do.
- **You stay in control:** Every routine change goes to your Coach AI Inbox so you can review, approve, reject, or undo it in one tap.

### Routines & Exercise Library
- **Ready-to-use splits:** Start with Full Body, Push/Pull/Legs, Upper/Lower, PHUL, 5×5, Arnold, or Home/Hotel splits—or build and edit your own routines and custom exercises.
- **Searchable exercise library:** Browse built-in exercises with muscle and equipment filters, form guide videos, and a PR history that tracks genuine personal records.

### Nutrition & Supplement Reminders
- **Daily calorie & macro tracking:** Log meals against your daily target using the built-in food library, online food search, barcode scanning, or quick add.
- **Weight trend & goal pacing:** See how your daily intake lines up with your weigh-ins and projected weight trend.
- **Supplement push reminders:** Set recurring reminders (hourly, daily, every few days, or weekly—such as daily creatine) and tap **Mark Taken** or **Snooze** directly from the notification.

### Progress, Body Metrics & InBody QR
- **Lift progression charts:** Track any exercise by total load, weight, reps, or estimated 1RM over 1M, 3M, 6M, 1Y, or all time.
- **InBody QR scanning:** Scan InBody result-sheet QR codes with your camera or import a photo from your gallery to log weight, body fat %, and skeletal muscle mass instantly—or enter weigh-ins manually.
- **Your data stays yours:** Import workout history from FitNotes CSV, and back up or restore your entire app as a JSON file.

---

## Use With Your Favorite AI

Want to review your training or adjust your plan with Gemini, Claude, or ChatGPT? Open **Settings → Agent Bridge**:
1. Export or copy your current app state (routines, history, injuries, nutrition, and body metrics).
2. Share it with your AI assistant and paste or import its JSON reply back into IDGAF.
3. Queries return your requested data immediately; any proposed changes land in your Coach AI Inbox for your approval.

See **[docs/AGENT_PROTOCOL.md](docs/AGENT_PROTOCOL.md)** for the prompt and command reference.

---

## Building from Source

### Requirements
- Flutter `3.x` / Dart `3.x`
- Android SDK & JDK 17+

### Run Tests
```bash
flutter pub get
flutter analyze --no-pub
flutter test
./android/gradlew -p android :app:testDebugUnitTest
```

### Build Android Release APK
```bash
flutter build apk --release --split-per-abi --tree-shake-icons
```

The ARM64 release APK is generated at `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.

---

## License

MIT License — see [LICENSE](LICENSE).
