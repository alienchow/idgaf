<p align="center">
  <img src="assets/images/idgaf_icon.png" alt="IDGAF App Icon" width="108" />
</p>

<h1 align="center">IDGAF</h1>

<p align="center">
  <strong>Intent Driven Gains And Fitness</strong><br/>
  A focused, offline Android strength training companion with an on-device AI Coach.
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#coach-ai">Coach AI</a> ·
  <a href="#routines--library">Routines</a> ·
  <a href="#agentic-copy-paste-bridge">Agent Bridge</a> ·
  <a href="#building-from-source">Build</a>
</p>

---

## Built for Real Gym Sessions

IDGAF keeps your training simple, measurable, and consistent. Open the app, start your day, check off your sets, and let the on-device Coach AI handle warm-ups, progression readiness, and long-term routine evolution—all stored privately on your phone.

| Dashboard (Light) | Dashboard (Dark) | Active Workout & AI Readiness | Dark Mode Workout |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dashboard-light.png" alt="Dashboard Light" width="210" /> | <img src="docs/screenshots/dashboard-dark.png" alt="Dashboard Dark" width="210" /> | <img src="docs/screenshots/active-workout-readiness-light.png" alt="Active Workout Readiness Light" width="210" /> | <img src="docs/screenshots/active-workout-readiness-dark.png" alt="Active Workout Readiness Dark" width="210" /> |

| Coach AI & Routine Evolution | Switchable Routines | Body Metrics & Goals | Exercise Library |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/coach-ai-light.png" alt="Coach AI" width="210" /> | <img src="docs/screenshots/routines-light.png" alt="Routines" width="210" /> | <img src="docs/screenshots/metrics-dark.png" alt="Body Metrics Dark" width="210" /> | <img src="docs/screenshots/library-light.png" alt="Exercise Library" width="210" /> |

---

## Features

### Guided Workouts That Flow Around the Gym
- **Clean Active Workout View:** One-thumb set checkoffs, live weight and rep adjustments, and an automatic rest timer that adapts between warm-up and working sets.
- **Busy Gym Equipment Swaps:** Tap any lift to swap in a same-muscle backup for today's session, complete with recommended starting weight and reps based on your history.
- **Built-In Cardio Timers:** Add timed warm-up and post-workout cardio blocks directly to any training day.
- **Light & Dark Modes:** Paper-light and matte-charcoal themes designed for legibility under gym lighting.

### Coach AI
- **High-Confidence Progression:** Coach AI analyzes your recent training history and bodyweight to recommend weight, rep, or set increases only when your completion confidence reaches **90%+**.
- **Consistency-First Start-Workout Briefings:** Starting a workout holds your proven working numbers steady by default, surfacing clear before-and-after recommendations only when you are ready to progress or need a recovery trim.
- **Adaptive Warm-Up Sets:** Prescribes warm-up sets and short rest intervals tailored to each exercise's position in your workout, which muscles are already warm, and your recent performance.
- **Instant Revert Controls:** Toggle AI recommendations globally or on any individual lift to switch straight back to your previous workout numbers at any time.
- **Long-Term Routine Evolution:** Keeps your routine stable for measurable progressive overload, flagging optional exercise rotations only after 3–4+ months of consistent training and a confirmed plateau.

### Routines & Library
- **Switchable Gym Environments:** Move smoothly between Commercial Gym, Home Gym, and Hotel/Travel routines while keeping your complete exercise history unified across every split.
- **Curated Training Splits:** Includes cable-focused, station-grouped **Full Body 3-Day**, **Push / Pull / Legs**, **Upper / Lower**, **PHUL**, **PPLUL**, **5×5 Strength**, **Arnold 6-Day**, and **Hotel Travel**, plus full routine and custom exercise creation.
- **Exercise Library with Form Guides:** Browse 60+ built-in exercises with fuzzy search, muscle and equipment filters, and tap-to-watch embedded YouTube form videos.

### Body Composition & Adaptive Goals
- **Progress Charts:** Track body weight, body fat percentage, skeletal muscle mass, and FFMI over time.
- **Personalized Targets:** Set your age, sex, height, ethnicity, and goal (*Healthy*, *Athletic*, *Jacked*, *Strength*, or *Custom*) to calculate evidence-based target ranges.
- **QR Scale Import & Manual Logging:** Scan QR codes from supported weighing machines (including InBody, Tanita, and Seca) or enter measurements manually.

### Portable Data
- **FitNotes CSV Import & Export:** Pick your FitNotes `.csv` export directly from your phone's file picker to import your full history, or export your workouts anytime.
- **JSON Backups:** Export and restore your entire training log and routines as a single file.

---

## Agentic Copy-Paste Bridge

IDGAF connects to any external AI assistant (ChatGPT, Claude, Gemini, or local LLMs) through the **Agentic Copy-Paste Bridge**. Copy a full app snapshot to your AI, paste back any JSON or Markdown ```` ```json ```` command block, get immediate copyable JSON for read queries, and review/approve every proposed change in the **Coach AI Inbox** with 1-tap Revert.

See **[docs/AGENT_PROTOCOL.md](docs/AGENT_PROTOCOL.md)** for the full 42-command JSON protocol reference and examples.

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
