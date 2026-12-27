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
- **Sequential Set Fatigue & RIR Modeling:** Learns your personal multi-set fatigue decay alongside inter-set rest recovery and intra-session muscle overlap to predict realistic set-by-set rep targets (`1–2 RIR` compounds, `0–1 RIR` isolations) and fatigue-compensated back-off loads so you stay in your target rep range.
- **Real Gym Equipment Increments:** Snaps every AI load, progression step, back-off, warm-up, and active workout stepper to realistic gym increments by equipment class (barbells `2.5 kg`, dumbbells `2/2.5 kg`, isolation cables `1.25 kg`, compound cables `2.5 kg`, heavy/plate-loaded machines `5 kg`, pin machines `2.5 kg`).
- **High-Confidence Progression:** Analyzes your recent training history and bodyweight to recommend weight, rep, or set increases only when your completion confidence reaches **90%+**.
- **Weekly Fractional Volume & Expandable Subgroups:** Counts direct sets (`1.0×`) and dynamic synergist sets (`0.5×`) across 7 composite macro muscle groups and **19 anatomical subgroups** (tap any muscle row to expand *Front / Side / Rear Delts*, *Quads / Hamstrings / Glutes / Calves / Adductors*, *Triceps Long Head vs. Lateral/Medial*, *Lats / Upper Back / Erectors*, and more) across `Planned` and `Last 7d`.
- **Subgroup Priority Bias & Joint Optimization:** Dial any subgroup from `0.5×` to `1.5×` in **Auto Balance** mode (automatically redistributing freed volume across sibling subgroups) or **Manual** override; Coach AI adapts target windows, surfaces direct 1-tap add or volume-neutral swap proposals in your **Coach AI Inbox**, locks plateau swaps to matching anatomical subgroups, and models intra-session fatigue and warm-ups by subgroup.
- **Phase-Aware Deload & Nutrition Guidance:** Tailors daily protein (including `g/kg FFM` during cuts), fat floor, calorie delta, creatine/caffeine guidance, cut-phase load protection, and load-maintained (`3–4 RIR`) deload readiness to your active phase and logged body metrics.
- **Adaptive Warm-Up Sets & Instant Revert Controls:** Prescribes subgroup-aware warm-up sets and lets you toggle AI recommendations globally or per lift to switch back to previous workout numbers at any time.
- **Long-Term Routine Evolution:** Keeps your routine stable for measurable progressive overload, flagging optional exercise rotations only after 3–4+ months of consistent training and a confirmed plateau.

### Routines & Library
- **Switchable Gym Environments:** Move smoothly between Commercial Gym, Home Gym, and Hotel/Travel routines while keeping your complete exercise history unified across every split.
- **Curated Training Splits:** Includes cable-focused, station-grouped **Full Body 3-Day**, **Push / Pull / Legs**, **Upper / Lower**, **PHUL**, **PPLUL**, **5×5 Strength**, **Arnold 6-Day**, and **Hotel Travel**, plus full routine, training-day, and custom exercise editing.
- **Exercise Library with Science-Based Form Guides & True PR History:** Browse **77 built-in exercises** (including Seated Leg Curl, Bayesian Cable Curl, Pendulum Squat, Reverse Pec Deck Fly, Machine Lateral Raise, Barbell Hip Thrust, Nordic Hamstring Curl, Copenhagen Adduction, and HSR wrist curls) with fuzzy search, muscle/equipment filters, embedded evidence-based YouTube form guides, and a chronological PR ledger tracking only genuine all-time e1RM, weight, and rep PRs.

### Body Composition, Lift Progression & Adaptive Goals
- **Lift Progression & Progress Charts:** Search any exercise with fuzzy search to graph lift progression across `1M`, `3M`, `6M`, `1Y`, or `All` time periods with dated axes and tooltips, alongside body weight, body fat %, skeletal muscle mass, and FFMI trends.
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
