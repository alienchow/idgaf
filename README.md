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
- **Clean Active Workout View:** One-thumb set checkoffs, live weight/rep edits, 1-tap warm-up or set deletion, inline **Injury Guard** load cues, and an automatic rest timer that adapts between warm-up and working sets.
- **Supersets, Final-Set Drops & Live Duration:** Pair exercises with native **Superset (`A–D`)** badges, enable **Final-Set Drop (`+1`)** volume credit, and track separated lifting vs. optional cardio durations in real time.
- **Collapse-on-Drag Reordering:** Hold any workout's drag handle to smoothly collapse all cards into compact rows with a live dotted drop-slot indicator and continuous top/bottom edge auto-scrolling.
- **Injury-Aware Busy Gym Swaps:** Tap any lift to swap in a same-muscle, joint-safe backup for today's session, complete with recommended starting weight and reps based on your history.
- **Optional Cardio Timers:** Add opt-in warm-up and post-workout cardio blocks directly to any training day.
- **Focused Navigation & Themes:** Persistent top brand bar with quick Settings access, a center-anchored Workout tab cradled in a smooth wavy bottom bar, and paper-light / matte-charcoal themes built for gym lighting.

### Coach AI
- **Coach AI Inbox & Expandable Bulk Ops:** Every recommendation and external agent batch lands in a clean inbox where you can expand all actions in full, **Approve**, **Reject**, or **Ignore** in one tap—plus full **1-tap Revert** in the Audit Log.
- **Temporary Injuries & Joint-Load Guard:** Log any temporary strain in Settings by body region (Wrist, Elbow, Shoulder, Neck/Upper Back, Lower Back, Hip, Knee, Ankle), side (Left/Right/Both), and 1–10 severity. Coach AI maps every exercise's joint stress and applies evidence-based load/set reductions, controlled RIR targets, and joint-safe swaps—instantly restoring full training the moment you tap **Recovered**.
- **Contraindication Guardrails & Safe Sequencing:** Set movement-pattern exclusions and excluded exercises enforced as hard filters across all Coach AI proposals and swaps, with compound-first slot placement, compound rest floors (`≥120–150s`), station grouping, and same-day biomechanical redundancy checks.
- **Sequential Set Fatigue & RIR Modeling:** Learns your personal multi-set fatigue decay alongside inter-set rest recovery and intra-session muscle overlap to predict realistic set-by-set rep targets (`1–2 RIR` compounds, `0–1 RIR` isolations) and fatigue-compensated back-off loads so you stay in your target rep range.
- **Real Gym Equipment Increments:** Snaps every AI load, progression step, back-off, warm-up, and active workout stepper to realistic gym increments by equipment class (barbells `2.5 kg`, dumbbells `2/2.5 kg`, isolation cables `1.25 kg`, compound cables `2.5 kg`, heavy/plate-loaded machines `5 kg`, pin machines `2.5 kg`).
- **High-Confidence Progression:** Analyzes your recent training history and bodyweight to recommend weight, rep, or set increases only when your completion confidence reaches **90%+**.
- **Weekly Fractional Volume, Session Budgets & Expandable Subgroups:** Counts direct sets (`1.0×`), dynamic synergist sets (`0.5×`), and final-set drops (`+1.0`) across 7 composite macro muscle groups and **19 anatomical subgroups** across `Planned` and `Last 7d`, with optional **Max Sets / Day** and **Max Lifting Minutes** budgets plus automatic Cut Phase (`0.75×`) volume scaling.
- **Subgroup Priority Bias & Ignore Mode:** Dial any subgroup from `0.5×` to `1.5×` in **Auto Balance** or **Manual** mode—or toggle **Priority**, **Maintenance**, and **Ignore** per subgroup so Coach AI focuses strictly on what matters to you.
- **Phase-Aware Deload & Nutrition Guidance:** Tailors daily protein (including `g/kg FFM` during cuts), fat floor, calorie delta, creatine/caffeine guidance, cut-phase load protection, and load-maintained (`3–4 RIR`) deload readiness to your active phase and logged body metrics.
- **Adaptive Warm-Up Sets & Instant Revert Controls:** Prescribes subgroup-aware warm-up sets and lets you toggle AI recommendations globally or per lift to switch back to previous workout numbers at any time.
- **Long-Term Routine Evolution:** Keeps your routine stable for measurable progressive overload, flagging optional exercise rotations only after 3–4+ months of consistent training and a confirmed plateau.

### Routines & Library
- **Switchable Gym Environments:** Move smoothly between Commercial Gym, Home Gym, and Hotel/Travel routines while keeping your complete exercise history unified across every split.
- **Curated Training Splits:** Includes cable-focused, station-grouped **Full Body 3-Day**, **Push / Pull / Legs**, **Upper / Lower**, **PHUL**, **PPLUL**, **5×5 Strength**, **Arnold 6-Day**, and **Hotel Travel**, plus full routine, training-day, superset, drop-set, and custom exercise editing.
- **Exercise Library with Science-Based Form Guides & True PR History:** Browse **77 built-in exercises** (including Seated Leg Curl, Bayesian Cable Curl, Pendulum Squat, Reverse Pec Deck Fly, Machine Lateral Raise, Barbell Hip Thrust, Nordic Hamstring Curl, Copenhagen Adduction, and HSR wrist curls) with fuzzy search, muscle/equipment filters, embedded evidence-based YouTube form guides, and a chronological PR ledger tracking only genuine all-time e1RM, weight, and rep PRs.

### Nutrition, Calorie Tracker & Supplement Reminders
- **4-Layer Calorie & Macro Tracker:** Open the dedicated **Nutrition** page from the top bar to map daily calories, protein, carbs, and fat directly against Coach AI's target. Log meals in seconds via **Fuzzy Search** (91 built-in gym & Singapore hawker staples + your Personal Food Library), **Free Open Food Facts Barcode Scanning** (permanently cached offline after first scan), **Quick Add**, or **AI Meal** copy-paste via Agent Bridge.
- **Adaptive TDEE & Weight Trajectory ML Forecast:** Pairs your daily logged calories against EWMA weigh-in trends on the **Metrics** tab (`14D / 30D / 90D`) using Bayesian-shrunk empirical expenditure—automatically calibrating for personal under- or over-reporting bias to self-correct Coach AI's calorie cap and project your **4-week & 8-week weight trajectory**.
- **Multi-Schedule Supplement Push Reminders:** Schedule unlimited reminders (**Hourly**, **Daily**, **Every N Days**, or **Weekly** — pre-seeded with **Creatine Monohydrate 5 g**) with reboot-persistent native Android notifications, automatic suppression when already taken for the day/slot, and embedded **Mark Taken** + **Snooze 1h** action buttons right in the notification shade.

### Body Composition, Lift Progression & Adaptive Goals
- **Domain-Filtered Metrics (`All | Body | Calories | Lifts`):** Jump straight to body composition, calorie/weight trajectory forecasting, or lift progression without endless scrolling.
- **4-Mode Lift Progression Charts:** Search any exercise with fuzzy search to graph **Load** (`Σ weight × reps`), **Reps**, **Weight**, or **e1RM** across `1M`, `3M`, `6M`, `1Y`, or `All` time periods with dated axes and top-set tooltips.
- **Personalized Targets:** Set your age, sex, height, ethnicity, and goal (*Healthy*, *Athletic*, *Jacked*, *Strength*, or *Custom*) to calculate evidence-based target ranges.
- **InBody QR Camera Scan, Photo Import & Manual Logging:** Scan QR codes live with your camera, **import a QR photo or screenshot directly from your gallery**, or enter body measurements manually—100% on-device.

### Portable Data & Settings
- **Organized Settings (`All | General | Safety | Data & AI`):** Manage temporary injuries, movement guardrails, session budgets, supplement reminders, appearance, units, AI preferences, backups, and data tools via the top-right sprocket icon.
- **Smart FitNotes CSV Import & Export:** Pick your FitNotes `.csv` export directly from your phone's file picker to import your full history—automatically flagging ascending sub-72% ramp-up sets as warm-ups—or export your workouts anytime.
- **JSON Backups:** Export and restore your entire training log, nutrition history, supplement schedules, and routines as a single file.

---

## Agentic Copy-Paste Bridge

Connect IDGAF to any AI assistant (Gemini, Claude, ChatGPT, or local LLMs) through the dedicated **Agent Bridge** workspace—with zero API keys and zero cloud servers:
1. Tap **Copy App State** to share your live routines, history, nutrition & supplement status, custom exercise metadata, active injuries, and body metrics with your AI.
2. Paste your AI's JSON (or Markdown ```` ```json ````) reply back into **Agent Bridge** and tap **Run**.
3. **Read queries** output clean JSON with 1-tap **Copy Output** to paste back to your AI; **all edits** queue safely in your **Coach AI Inbox** for expandable inspection, 1-tap **Approve / Reject**, and **1-tap Revert**.

See **[docs/AGENT_PROTOCOL.md](docs/AGENT_PROTOCOL.md)** for the complete 52-command JSON protocol reference and copy-paste prompt.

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
