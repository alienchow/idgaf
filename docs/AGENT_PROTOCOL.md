# IDGAF Universal Agentic Copy-Paste Bridge (`idgaf-agent-v2`)

IDGAF connects to **any** external AI assistant (ChatGPT, Claude, Gemini, local LLMs, etc.) with zero deep-link plumbing, zero cloud servers, and zero silent state mutations.

## How It Works

1. **Copy Context to AI:** In the dedicated **Agent Bridge** workspace (reachable from **Coach AI** or **Settings**), copy your full app snapshot (`get_full_snapshot`) and paste it into your preferred AI chat.
2. **Paste AI Response Back:** Paste the AI's reply (plain JSON or Markdown ```` ```json ... ``` ```` code block inside normal prose) into the **Agent Bridge**.
3. **Strict Read/Write Split:**
   - **Read-only commands** execute immediately and output clean formatted JSON ready for **1-tap Copy** back to the AI.
   - **Mutating commands** (even a single write command) **ALWAYS** queue into a single pending approval card in the **Coach AI Inbox** — nothing modifies your routines, history, body metrics, or settings until you tap **Approve**.
   - **Mixed packets** (reads + writes in one paste) both execute the reads immediately and queue the writes for Inbox approval.
   - Every approved change supports **1-tap Revert** from the Audit Log without wiping post-batch workouts or unrelated records.

---

## Accepted Paste Formats

### 1. Single Command
```json
{
  "command": "get_full_snapshot",
  "args": { "historyLimit": 20, "metricsLimit": 20 }
}
```

### 2. Multi-Command Envelope (Recommended)
```json
{
  "actor": "claude-coach",
  "stopOnError": false,
  "ops": [
    { "command": "get_active_workout" },
    { "command": "update_routine_exercise", "args": { "dayId": "day_fb_1", "exerciseId": "ex_incline_db_press", "targetSets": 3, "targetReps": 10 } }
  ]
}
```

### 3. Raw Command Array
```json
[
  { "command": "get_state" },
  { "command": "get_body_metrics", "args": { "limit": 10 } }
]
```

### 4. Markdown Code Block Inside AI Prose
Any ```` ```json ... ``` ```` fenced block embedded in a normal chat explanation is extracted automatically (case-insensitive; selects the first command-shaped JSON block).

---

## Security & Safety Guardrails

- **Max payload size:** 128 KiB (`131,072` characters, checked before trimming).
- **Max operations per paste:** `25` operations.
- **Forbidden keys rejected fail-fast (deep check):** `__proto__`, `constructor`, `prototype`, control characters in keys, or nesting depth > 32.
- **Blocked inside pasted payloads & `batch`:** nested `batch`, `approve_proposal`, `reject_proposal`, `ignore_proposal`, `revert_audit_entry` (governance controls are human-only in Coach AI Inbox / Audit Log), unknown commands, and unknown op keys.
- **Safety bounds:** load overrides clamped to ±25% of true ML baseline (`0..500 kg`, `1..50 reps`), body composition bounds (`weightKg` `20..350`, `bodyFatPercent` `2..70`, `skeletalMuscleMassKg` `5..120` and `<= 75%` of `weightKg`), routines must keep ≥1 routine and ≥1 day per routine, days must keep ≥1 exercise on removal.

---

## Complete Command Reference (52 Commands)

### Read-Only Commands (Execute Immediately → Copyable JSON)

| Command | Parameters | Description |
|---|---|---|
| `get_schema` | — | Return protocol metadata and all discoverable tool schemas. |
| `get_state` | — | Read active routine, routine summaries, settings (`maxSetsPerDay`, `maxSessionMinutes`, `ignoredSubgroups`), overrides, and body metric trend. |
| `get_full_snapshot` | `historyLimit?` (1..100, default 30), `metricsLimit?` (1..100, default 30) | Compact full app snapshot: active routine, all routines with days/exercises, `customExercises` metadata dictionary (`id`, `name`, `primaryMuscle`, `secondaryMuscles`, `equipment`, `directSubgroups`, `synergistSubgroups`), recent workouts, body metrics, profile (with `excludedPatterns` & `excludedExerciseIds`), physique targets, settings, active workout summary, `nutritionSummary` (today's totals, ML adaptive TDEE trajectory & supplements status), and pending Inbox proposals. |
| `get_all_history` | `limit?` (1..100, default 30), `exerciseId?`, `sinceDate?` (ISO-8601) | Return completed workout sessions/logs across all exercises. |
| `get_active_workout` | — | Return the currently in-progress workout session (warmups, working sets, completion state) or `null`. |
| `list_exercises` | `query?`, `muscle?`, `equipment?` | Search built-in and custom exercise catalog. |
| `get_history` | `exerciseId` (required), `limit?` (1..50, default 10) | Read workout history for a specific exercise across all routines. |
| `get_body_metrics` | `limit?` (1..100, default 20) | Read body measurement entries and computed lean-mass trends. |
| `get_nutrition_summary` | `dateKey?` (`YYYY-MM-DD`, default today), `days?` (1..30, default 7) | Read today + recent daily food logs, calorie/macro totals, Coach calorie/macro targets, on-device ML adaptive TDEE & weight trajectory forecast, and daily/recurring supplements status. |
| `get_prediction` | `exerciseId` (required), `desiredReps?` (1..50) | Run on-device ML progression engine for an exercise. |
| `preview_rep_adjustment` | `exerciseId`, `fromReps`, `toReps`, `currentWeightKg?` | Preview dynamic load adjustment when changing target reps. |
| `get_audit_log` | `limit?` (1..100, default 25) | Read agent audit log entries. |
| `get_profile` | — | Read user demographic profile, physique goal preset, and contraindications (`excludedPatterns`, `excludedExerciseIds`). |
| `get_physique_targets` | — | Compute healthy BMI/BF% bands and target weight/BF%/SMM/FFMI. |
| `get_science_insights` | — | Compute peer-reviewed fractional weekly volume per muscle (Pelland 2026 / Baz-Valle 2022 / Sødal 2023 drop-set credit), lifting vs. cardio day duration estimates (Zhang 2025 superset compression), cut/bulk training directive (Murphy & Koehler 2022), Spiering (2021) deload recommendation, and daily nutrition/ergogenic targets (with adaptive TDEE calibration when available). |
| `evaluate_routine_evolution` | `routineId?`, `minTenureDays?` (90..180) | Stability-first ML routine evolution audit (respects contraindications and same-day biomechanical redundancy). |
| `plan_day_adjustments` | `dayId?`, `routineId?`, `recentWindowDays?` (30..180) | Consistency-first 90-day ML readiness planner for a training day. |

### Write Commands (Always Queue in Coach AI Inbox → Approve / Reject / 1-Tap Revert)

| Command | Parameters | Description |
|---|---|---|
| `create_routine` | `name`, `description?`, `environment?`, `days`: `[{name, focus?, warmupCardio?, postCardio?, exercises: [{exerciseId, targetSets?, targetReps?, restSeconds?, supersetGroupId?, finalSetDrop?}]}]` | Create a new custom routine (1..14 days, 1..30 exercises/day) with optional cardio blocks, supersets, and final-set drops. |
| `delete_routine` | `routineId` | Delete a routine (rejects deleting the last remaining routine). |
| `rename_routine` | `routineId`, `name`, `description?` | Rename a routine and optionally update its description. |
| `switch_routine` | `routineId` | Switch the active training routine (preserves all history). |
| `add_routine_day` | `routineId?`, `name`, `focus?`, `warmupCardio?`, `postCardio?`, `exercises?` | Add a training day to a routine with optional exercises and cardio blocks. |
| `remove_routine_day` | `routineId?`, `dayId` | Remove a training day (keeps ≥1 day per routine). |
| `reorder_routine_days` | `routineId?`, `dayIds` | Reorder training days using an exact permutation of existing `dayIds`. |
| `reorder_routine_exercises` | `routineId?`, `dayId`, `exerciseIds` | Reorder exercises in a day using an exact permutation of existing `exerciseIds`. |
| `add_routine_exercise` | `routineId?`, `dayId`, `exerciseId`, `targetSets?`, `targetReps?`, `restSeconds?`, `position?` / `insertIndex?`, `supersetGroupId?`, `finalSetDrop?` | Add an exercise to a routine day (defaults to compound-first insert index and evidence-based compound rest when omitted). |
| `update_routine_exercise` | `routineId?`, `dayId`, `exerciseId`, `targetSets?`, `targetReps?`, `restSeconds?`, `supersetGroupId?`, `finalSetDrop?` | Update sets, reps, rest interval, superset group (`null` clears), or final-set drop flag of a routine exercise. |
| `remove_routine_exercise` | `routineId?`, `dayId`, `exerciseId` | Remove an exercise from a routine day (keeps ≥1 exercise). |
| `update_routine_cardio` | `routineId?`, `dayId`, `warmupCardio?` (`{type, targetMinutes, notes?}` \| `null`), `postCardio?` (`{type, targetMinutes, notes?}` \| `null`) | Edit or remove (`null`) warm-up and/or post-workout cardio blocks on a routine day. |
| `apply_routine_swap` | `routineId?`, `dayId`, `fromExerciseId`, `toExerciseId`, `reason?` | Swap one exercise in a routine day template. |
| `propose_adjustment` | `exerciseId`, `weightKg`, `reps`, `reason?` | Safety-bounded weight/rep override (normalized to single-card Inbox approval on paste). |
| `apply_adjustment` | `exerciseId`, `weightKg`, `reps`, `reason?`, `expiresAfterSessions?` | Apply a safety-bounded weight/rep override (queued via Inbox on paste). |
| `log_body_measurement` | `weightKg` (20..350), `bodyFatPercent?` (2..70), `skeletalMuscleMassKg?` (5..120, ≤75% weightKg), `date?`, `notes?` | Log a body composition measurement. |
| `delete_body_measurement` | `measurementId` | Delete a body measurement entry. |
| `import_qr_measurement` | `rawQr`, `dryRun?` | Parse an equipment QR payload (InBody, Tanita, Seca) and optionally log it. |
| `add_custom_exercise` | `name`, `primaryMuscle`, `equipment`, `secondaryMuscles?`, `notes?` | Add a custom exercise to the catalog. |
| `delete_workout_session` | `sessionId` | Delete a completed workout session from history. |
| `log_food_entry` | `name`, `calories` (0..15000), `proteinGrams?`, `carbsGrams?`, `fatGrams?`, `dateKey?` (`YYYY-MM-DD`), `mealSlot?` (`breakfast` \| `lunch` \| `dinner` \| `snack`), `servings?`, `servingLabel?`, `saveToLibrary?` (`bool`) | Log a meal or food item (optionally saving it into the user's Personal Food Library for 1-tap offline reuse). |
| `delete_food_entry` | `entryId` | Delete a logged food entry (supports 1-tap revert). |
| `save_custom_food` | `id?`, `name`, `calories` (0..10000), `proteinGrams?`, `carbsGrams?`, `fatGrams?`, `servingLabel?`, `servingGrams?`, `category?`, `brand?`, `barcode?`, `aliases?` | Save or update a reusable food item in the Personal Food Library. |
| `log_supplement` | `supplementId?` (default `supp_creatine`), `dateKey?` (`YYYY-MM-DD`), `taken?` (`bool`, default `true`), `slotKey?` (`YYYY-MM-DD-HH` for hourly) | Mark or unmark a supplement check-in (e.g. Creatine Monohydrate) for a date or hourly slot. |
| `update_supplement_reminder` | `id?`, `name`, `doseLabel?`, `scheduleType?` (`daily` \| `hourly` \| `every_n_days` \| `weekly`), `reminderHour?` (0..23), `reminderMinute?` (0..59), `intervalHours?` (1..12), `intervalDays?` (2..30), `weekdays?` (`1..7`), `anchorDateKey?`, `enabled?`, `notes?` | Create or update a multi-schedule supplement reminder. |
| `delete_supplement_reminder` | `id` | Delete a configured supplement reminder (supports 1-tap revert). |
| `update_profile` | `age?`, `sex?`, `ethnicity?`, `heightCm?`, `goalPreset?`, `customTargetWeightKg?`, `customTargetBodyFatPercent?`, `customTargetSmmKg?`, `excludedPatterns?`, `excludedExerciseIds?`, `activeInjuries?` | Update demographic profile, physique targets, injury contraindications (`no_deep_squat`, `no_heavy_hinge`, `no_overhead_press`, `no_axial_load`, `no_knee_shear`, `no_dip_shoulder_extension`), and temporary `activeInjuries` (`[{id?, region, side?, severity 1..10, notes?, startedAt?}]`). |
| `update_settings` | `weightUnit?`, `themeMode?`, `aiRecommendationsEnabled?`, `trainingPhase?`, `maxSetsPerDay?` (6..40 \| `null`), `maxSessionMinutes?` (20..180 \| `null`), `ignoredSubgroups?` | Update app preferences, session budgets, and ignored subgroups. |
| `update_subgroup_bias` | `biases?` (`{subgroup: 0.5..1.5}`), `ignoredSubgroups?`, `reset?` | Update anatomical subgroup priority multipliers and/or ignored subgroups. |
| `set_aggressiveness` | `aggressiveness` (`conservative` \| `balanced` \| `aggressive`) | Set ML progression pace. |

### UI-Only Governance & Batch Commands (Blocked Inside Pasted Payloads & `batch`)

| Command | Parameters | Description |
|---|---|---|
| `approve_proposal` | `auditId` | Human-only Coach AI Inbox Approve action. |
| `reject_proposal` | `auditId` | Human-only Coach AI Inbox Reject action. |
| `ignore_proposal` | `auditId` | Human-only Coach AI Inbox Ignore action. |
| `revert_audit_entry` | `auditId` | Human-only Audit Log 1-tap Revert action. |
| `batch` | `ops`, `stopOnError?` | Internal batch envelope used by Coach AI Inbox queuing. |
