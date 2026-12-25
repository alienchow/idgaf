# IDGAF Deep-Link Guide

This guide documents the **IDGAF** (`com.ironiq.ironiq_gym_app`) on-device deep-link and agent interface so mobile agents, OS shortcuts, Tasker/automation scripts, and coding assistants can execute **bulk multi-step changes in a single tap** (`idgaf://agent/batch?ops=...`) and safely manage routines, settings, and Coach AI Inbox proposals.

---

## 1. Bulk Deep Links — One Tap, Multiple Actions (`idgaf://agent/batch`)

Instead of tapping multiple deep links one by one, bundle **1–25 commands** into a single `idgaf://agent/batch?ops=<url-encoded-json-array>` URI:

```bash
# Single tap: switch to Full Body, update Leg Press to 4x10 (120s rest),
# update Bench Press to 4x8 (150s rest), and enable dark mode in kg.
adb shell am start -a android.intent.action.VIEW \
  -d 'idgaf://agent/batch?actor=mobile-coach&ops=%5B%7B%22command%22%3A%22switch_routine%22%2C%22args%22%3A%7B%22routineId%22%3A%22routine_full_body%22%7D%7D%2C%7B%22command%22%3A%22update_routine_exercise%22%2C%22args%22%3A%7B%22routineId%22%3A%22routine_full_body%22%2C%22dayId%22%3A%22day_fb_1%22%2C%22exerciseId%22%3A%22ex_leg_press%22%2C%22targetSets%22%3A4%2C%22targetReps%22%3A10%2C%22restSeconds%22%3A120%7D%7D%2C%7B%22command%22%3A%22update_settings%22%2C%22args%22%3A%7B%22weightUnit%22%3A%22kg%22%2C%22themeMode%22%3A%22dark%22%7D%7D%5D'
```

Unencoded `ops` JSON structure:
```json
[
  { "command": "switch_routine", "args": { "routineId": "routine_full_body" } },
  { "command": "update_routine_exercise", "args": { "routineId": "routine_full_body", "dayId": "day_fb_1", "exerciseId": "ex_leg_press", "targetSets": 4, "targetReps": 10, "restSeconds": 120 } },
  { "command": "update_settings", "args": { "weightUnit": "kg", "themeMode": "dark" } }
]
```

- **Max URI length:** **8,192 chars** (so multi-op bulk links fit comfortably in one URL).
- **Max operations per batch:** **25** (`1..25`).
- **User Confirmation Gate (Anti-Wipe Protection):** Any `batch` containing one or more **mutating** operations does **not** execute blindly — it queues as a single **`Bulk Update Proposal`** in the **Coach AI Inbox** showing a preview of every queued action so the user can **Approve**, **Reject**, or **Ignore** in one tap. After approval, the entire batch is **1-tap revertible** from the Audit Log (`Revert Change` / `revert_audit_entry`). Pure read-only batches (e.g. `get_state` + `get_schema`) execute immediately.
- **Optional `stopOnError`:** `true | false` (default `false` — when approved, executes all ops and returns `{ total, executed, succeeded, failed, results }`).
- **Security:** Nested `batch` commands, unknown op keys outside `{"command", "args"}`, and forbidden keys (`__proto__`, `constructor`, `prototype`) are rejected fail-fast before queuing or running. Every inner op enforces its own safety guardrails.

---

## 2. Transports

### A. Android Deep Link (`idgaf://agent/<command>?...`)
Any external mobile agent or OS automation can trigger a single or bulk command via `ACTION_VIEW`:

```bash
adb shell am start -a android.intent.action.VIEW \
  -d "idgaf://agent/update_settings?weightUnit=kg&themeMode=dark&aiRecommendationsEnabled=true"
```

- **Scheme:** `idgaf` (strictly enforced — legacy or unknown schemes are rejected)
- **Host:** `agent`
- **Path:** exactly one allowlisted command segment (`/<command>`)
- **Optional `actor` query parameter:** identifies the calling agent in the Audit Log (e.g., `&actor=mobile-coach`)
- **Limits:** URI length ≤ 8,192 chars; no `userInfo`, no port, no ASCII control chars, no prototype-pollution keys (`__proto__`, `constructor`, `prototype`).

### B. Signature-Protected Android Broadcast Intent
For trusted same-signature Android companion agents:

- **Action:** `com.ironiq.ironiq_gym_app.AGENT_COMMAND`
- **Permission:** `com.ironiq.ironiq_gym_app.permission.AGENT_CONTROL` (`protectionLevel="signature"`)
- **Extras:** either `uri` (`idgaf://agent/...`) or `command` + scalar extras (`actor` optional; `ops` supports up to 8,192 chars).

### C. Web Preview Bridge (`window.IronIQAgent`)
When running the Flutter web build, agents can invoke commands directly via JS:
- `await window.IronIQAgent.execute(command, jsonArgsString)`
- `await window.IronIQAgent.getState()`

---

## 3. Safety & Coaching Guardrails

Every command passes through `AgentIntentValidator.kt` (Android native) → `AgentDeepLinkParser` (Dart) → `AgentController` + `AgentSafety`:

1. **±25% Load Safety Clamp (Anti-Ratcheting):** `propose_adjustment` and `apply_adjustment` are always validated against the **true on-device AI baseline** (never a previous override), clamped to **±25%** (minimum ±10 kg window), `0..500 kg`, `1..50 reps`.
2. **≥90% Confidence Progression & Bodyweight Realism:** On-device AI progression never scales up below **90% completion confidence** and respects bodyweight-realistic load ceilings & single-step caps.
3. **3.5-Month Routine Stability Lock:** `evaluate_routine_evolution` prioritizes keeping routines unchanged for observable progressive overload and only flags optional swaps after **≥105 days** (configurable 90–180) of continuous tenure + **≥6 sessions** + a confirmed multi-session e1RM plateau.
4. **Full Audit Log & 1-Tap Revert:** Every mutating command writes an `AgentAuditEntry` with `previousState` so the user or agent can undo any change via `revert_audit_entry?auditId=<id>`.

---

## 4. Complete Command Reference (28 Commands)

### Bulk Execution

| Command | Parameters | Description |
|---|---|---|
| `batch` | `ops` *(req, 1..25 `{command, args?}` list or JSON array string)*, `stopOnError?` (`true\|false`, default `false`) | Queues mutating ops as a single **`Bulk Update Proposal`** in Coach AI Inbox for 1-tap user confirmation & 1-tap revert (read-only & `propose_adjustment`-only batches execute immediately). Rejects nested `batch`, `approve_proposal`, unknown op keys, and forbidden keys. |

### Discovery & Read-Only Inspection

| Command | Parameters | Description |
|---|---|---|
| `get_schema` | *(none)* | Returns JSON tool schemas, parameter types, and safety bounds for all 28 commands. |
| `get_state` | *(none)* | Returns active routine, all routines, aggressiveness, weight unit, theme mode, AI toggle state, active workout summary, overrides, and latest body metrics. |
| `list_exercises` | `query?`, `muscle?`, `equipment?` | Searches built-in + custom exercise library (`muscle`: `chest`, `back`, `legs`, `shoulders`, `biceps`, `triceps`, `core`, `cardio`; `equipment`: `barbell`, `dumbbell`, `cable`, `machine`, `bodyweight`, `kettlebell`, `band`). |
| `get_history` | `exerciseId` *(req)*, `limit?` (`1..50`) | Returns chronological workout history for an exercise across all routines. |
| `get_body_metrics` | `limit?` (`1..100`) | Returns logged body weight, body fat %, skeletal muscle mass, and lean-mass trends. |
| `get_profile` | *(none)* | Returns demographic profile (`age`, `sex`, `ethnicity`, `heightCm`, `goalPreset`). |
| `get_physique_targets` | *(none)* | Computes evidence-based healthy BMI/BF% bands and target weight/BF%/SMM/FFMI. |
| `get_audit_log` | `limit?` (`1..100`) | Returns recent agent audit log entries (`proposed`, `applied`, `rejected`, `ignored`, `reverted`). |

### Coach AI Predictions & Planning (Read-Only)

| Command | Parameters | Description |
|---|---|---|
| `get_prediction` | `exerciseId` *(req)*, `desiredReps?` (`1..50`) | Runs the on-device AI progression engine (≥90% confidence gate + bodyweight realism). |
| `preview_rep_adjustment` | `exerciseId` *(req)*, `fromReps` (`1..50`), `toReps` (`1..50`), `currentWeightKg?` (`0..500`) | Previews monotonic load scaling along the user's personalized strength-endurance curve. |
| `plan_day_adjustments` | `dayId?`, `routineId?`, `recentWindowDays?` (`30..180`, default `90`) | Runs the consistency-first latest-3-month Start-Workout planner for sets, reps, and weights. |
| `evaluate_routine_evolution` | `routineId?`, `minTenureDays?` (`90..180`, default `105`) | Audits every lift in a routine for 3.5+ month plateaus while enforcing routine stability. |

### Routine Modifications (Audited & Revertible)

| Command | Parameters | Description |
|---|---|---|
| `switch_routine` | `routineId` *(req)* | Switches the active routine (e.g. Commercial Gym ↔ Hotel Travel) while preserving all history. |
| `update_routine_exercise` | `routineId?`, `dayId` *(req)*, `exerciseId` *(req)*, `targetSets?` (`1..10`), `targetReps?` (`1..50`), `restSeconds?` (`15..300`) | Modifies sets, reps, and/or rest interval for a scheduled lift in a routine day. |
| `add_routine_exercise` | `routineId?`, `dayId` *(req)*, `exerciseId` *(req)*, `targetSets?` (`1..10`), `targetReps?` (`1..50`), `restSeconds?` (`15..300`), `position?` (`int`) | Inserts a valid catalog/custom exercise into a routine day (rejects duplicates in the same day). |
| `remove_routine_exercise` | `routineId?`, `dayId` *(req)*, `exerciseId` *(req)* | Removes an exercise from a routine day (always keeps ≥1 exercise per day). |
| `apply_routine_swap` | `routineId?`, `dayId` *(req)*, `fromExerciseId` *(req)*, `toExerciseId` *(req)*, `reason?` | Swaps one scheduled exercise for another in a routine day (ideal for 3.5+ month plateaus). |

### Settings, Profile & Body Metrics (Audited & Revertible)

| Command | Parameters | Description |
|---|---|---|
| `update_settings` | `weightUnit?` (`kg\|lb`), `themeMode?` (`light\|dark\|system`), `aiRecommendationsEnabled?` (`true\|false`), `trainingPhase?` | Updates app settings and global AI recommendations toggle. |
| `set_aggressiveness` | `aggressiveness` (`conservative\|balanced\|aggressive`) | Sets AI progression pace. |
| `update_profile` | `age?` (`16..95`), `sex?` (`male\|female`), `ethnicity?`, `heightCm?` (`120..230`), `goalPreset?` (`healthy\|athletic\|jacked\|strength\|custom`), `customTargetWeightKg?`, `customTargetBodyFatPercent?`, `customTargetSmmKg?` | Updates demographic profile and recalculates physique targets. |
| `import_qr_measurement` | `rawQr` *(req, ≤8 KiB)*, `dryRun?` (`true\|false`) | Parses InBody/Tanita/Seca/generic scale QR payloads offline (never fetches URLs) and logs metrics. |

### Coach AI Inbox, Load Overrides & Audit Approval Workflow

| Command | Parameters | Description |
|---|---|---|
| `propose_adjustment` | `exerciseId` *(req)*, `weightKg` (`0..500`), `reps` (`1..50`), `reason?` | Sends a pending load proposal to the Coach AI Inbox for user review (±25% safety clamp). |
| `apply_adjustment` | `exerciseId` *(req)*, `weightKg` (`0..500`), `reps` (`1..50`), `reason?`, `expiresAfterSessions?` (`1..10`) | Applies a safety-bounded override directly and logs an auditable entry. |
| `approve_proposal` | `auditId` *(req)* | Re-validates safety bounds and applies a pending Inbox proposal. |
| `reject_proposal` | `auditId` *(req)* | Marks a pending Inbox proposal rejected without changing state. |
| `ignore_proposal` | `auditId` *(req)* | Marks a pending Inbox proposal as read/ignored so it clears from the Inbox and stays in Audit Log as `Ignored`. |
| `revert_audit_entry` | `auditId` *(req)* | Reverts any applied mutation (settings, routine edit/swap/switch, profile, override, QR entry). |

---

## 5. Common Deep-Link Examples

```text
# Switch to Full Body 3-Day routine
idgaf://agent/switch_routine?routineId=routine_full_body&actor=mobile-agent

# Change 45-Degree Leg Press on Full Body A to 4x10 with 120s rest
idgaf://agent/update_routine_exercise?routineId=routine_full_body&dayId=day_fb_1&exerciseId=ex_leg_press&targetSets=4&targetReps=10&restSeconds=120

# Add Single-Arm Cable Rear Delt Fly to Full Body B
idgaf://agent/add_routine_exercise?routineId=routine_full_body&dayId=day_fb_2&exerciseId=ex_cable_rear_delt_fly&targetSets=3&targetReps=15&restSeconds=60

# Remove an exercise from a day
idgaf://agent/remove_routine_exercise?routineId=routine_full_body&dayId=day_fb_2&exerciseId=ex_seated_calf_raise

# Swap a long-term stalled lift in a routine
idgaf://agent/apply_routine_swap?routineId=routine_full_body&dayId=day_fb_3&fromExerciseId=ex_flat_db_press&toExerciseId=ex_machine_chest_press&reason=4-month%20plateau

# Toggle dark mode and disable AI recommendations (revert to previous workout numbers)
idgaf://agent/update_settings?themeMode=dark&aiRecommendationsEnabled=false

# Propose a safe deload for user approval
idgaf://agent/propose_adjustment?exerciseId=ex_barbell_back_squat&weightKg=95&reps=8&reason=Fatigue%20deload

# Undo any applied agent action by auditId
idgaf://agent/revert_audit_entry?auditId=audit_12345678
```

---

## 6. Key Built-In IDs

- **Built-in Routines:** `routine_ppl_gym`, `routine_home_ul`, `routine_hotel_travel`, `routine_5x5_strength`, `routine_full_body` (`day_fb_1`, `day_fb_2`, `day_fb_3`), `routine_phul_4day`, `routine_pplul_5day`, `routine_arnold_6day`.
- **Discover all IDs dynamically:** Call `idgaf://agent/get_state` for current routine/day IDs and `idgaf://agent/list_exercises` for all built-in + custom exercise IDs.
