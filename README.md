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

| Coach AI Inbox | Agent Copy-Paste Bridge | Switchable Routines | Body Metrics & InBody QR |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/coach-ai-light.png" alt="Coach AI" width="210" /> | <img src="docs/screenshots/agent-bridge-light.png" alt="Agent Bridge" width="210" /> | <img src="docs/screenshots/routines-light.png" alt="Routines" width="210" /> | <img src="docs/screenshots/metrics-dark.png" alt="Body Metrics Dark" width="210" /> |

---

## Features

### Guided Workouts That Flow Around the Gym
- **Clean Active Workout View:** One-thumb set checkoffs, live weight/rep edits, 1-tap warm-up or set deletion, and an automatic rest timer that adapts between warm-up and working sets.
- **Collapse-on-Drag Reordering:** Hold any workout's drag handle to smoothly collapse all cards into compact rows with a live dotted drop-slot indicator and continuous top/bottom edge auto-scrolling.
- **Busy Gym Equipment Swaps:** Tap any lift to swap in a same-muscle backup for today's session, complete with recommended starting weight and reps based on your history.
- **Built-In Cardio Timers:** Add timed warm-up and post-workout cardio blocks directly to any training day.
- **Focused Navigation & Themes:** Persistent top brand bar with quick Settings access, a center-anchored Workout tab cradled in a smooth wavy bottom bar, and paper-light / matte-charcoal themes built for gym lighting.

### Coach AI
- **Coach AI Inbox:** Every recommendation and external agent update lands in a clean inbox where you can **Approve**, **Reject**, or **Ignore** in one tap—plus full **1-tap Revert** in the Audit Log.
- **High-Confidence Progression:** Analyzes your recent training history and bodyweight to recommend weight, rep, or set increases only when your completion confidence reaches **90%+**.
- **Consistency-First Start-Workout Briefings:** Holds your proven working numbers steady by default, surfacing clear before-and-after recommendations only when you are ready to progress or need a recovery trim.
- **Adaptive Warm-Up Sets:** Prescribes warm-up sets and short rest intervals tailored to each exercise's position in your workout, which muscles are already warm, and your recent performance.
- **Instant Revert Controls:** Toggle AI recommendations globally or on any individual lift to switch straight back to your previous workout numbers at any time.
- **Long-Term Routine Evolution:** Keeps your routine stable for measurable progressive overload, flagging optional exercise rotations only after 3–4+ months of consistent training and a confirmed plateau.

### Routines & Library
- **Switchable Gym Environments:** Move smoothly between Commercial Gym, Home Gym, and Hotel/Travel routines while keeping your complete exercise history unified across every split.
- **Curated Training Splits:** Includes cable-focused, station-grouped **Full Body 3-Day**, **Push / Pull / Legs**, **Upper / Lower**, **PHUL**, **PPLUL**, **5×5 Strength**, **Arnold 6-Day**, and **Hotel Travel**, plus full routine, training-day, and custom exercise editing.
- **Exercise Library with Form Guides:** Browse 60+ built-in exercises with fuzzy search (with match highlighting), muscle and equipment dropdown filters, and tap-to-watch embedded YouTube form videos.

### Body Composition & Adaptive Goals
- **Progress Charts:** Track body weight, body fat percentage, skeletal muscle mass, and FFMI over time.
- **Personalized Targets:** Set your age, sex, height, ethnicity, and goal (*Healthy*, *Athletic*, *Jacked*, *Strength*, or *Custom*) to calculate evidence-based target ranges.
- **InBody QR Camera Scan, Photo Import & Manual Logging:** Scan QR codes live with your camera, **import a QR photo or screenshot directly from your gallery**, or enter body measurements manually—100% on-device.

### Portable Data & Settings
- **Dedicated Settings Page:** Manage appearance, units, AI preferences, backups, and data tools in one clean place via the top-right sprocket icon.
- **FitNotes CSV Import & Export:** Pick your FitNotes `.csv` export directly from your phone's file picker to import your full history, or export your workouts anytime.
- **JSON Backups:** Export and restore your entire training log and routines as a single file.

---

## Agentic Copy-Paste Bridge

Connect IDGAF to any AI assistant (Gemini, Claude, ChatGPT, or local LLMs) through the dedicated **Agent Bridge** workspace—with zero API keys and zero cloud servers:
1. Tap **Copy App State** to share your live routines, history, and body metrics with your AI.
2. Paste your AI's JSON (or Markdown ```` ```json ````) reply back into **Agent Bridge** and tap **Run**.
3. **Read queries** output clean JSON with 1-tap **Copy Output** to paste back to your AI; **all edits** queue safely in your **Coach AI Inbox** for 1-tap **Approve / Reject** and **1-tap Revert**.

See **[docs/AGENT_PROTOCOL.md](docs/AGENT_PROTOCOL.md)** for the complete 42-command JSON protocol reference and copy-paste prompt.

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
