"""Gate 2 Live Playwright UAT Suite for Full Body 3-Day + Coach AI 90-Day ML & Routine Evolution.

Covers:
- UAT-01: Selecting `Full Body 3-Day` via Routine Switcher, verifying all 3 FitNotes-biased
  station-grouped days (45-Degree Leg Press 4x10, Incline DB Press 4x10, Seated Cable Row 4x10,
  Kneeling Cable Crunch 3x15 x2/wk, Lat Pulldown, T-Bar Row, zero leg raises), reload persistence,
  active workout ordering, and 90-day Coach AI Consistency Strip + dismiss.
- UAT-02: Coach AI 90-Day ML Readiness Card on Active Workout:
  (a) Organic out-of-the-box SeedData progression on PPL Push Day (baseline held before apply,
      Keep Same preserves baseline, Apply Adjustments updates uncompleted sets while preserving
      completed sets, reload persistence).
  (b) Full Body 3-Day with realistic 90-day multi-session history triggering BOTH Ready to Progress
      (45-Degree Leg Press 140 -> 142.5 kg) AND Recovery Trim (Seated Cable Row 70 -> 65 kg)
      in Dark Mode at compact 360x800 viewport, verifying Apply + reload persistence.
  (c) Edge-case regression: tapping Apply Adjustments when all recommended sets are already
      completed cleanly dismisses card with feedback SnackBar and preserves completed sets.
- UAT-03: Coach AI Tab — Routine Stability & Evolution Card (Light & Dark modes):
  (a) Locked state ("Routine Locked for Observable Progress", 22 lifts on Full Body 3-Day).
  (b) 3.5+ month (125d) plateau state: progressing lift stays locked while 2 stalled lifts show
      before->after swap cards (zero NaN/+-0.0% formatting), Keep Current dismisses 1 card
      without mutating routine, Apply Swap executes audited swap -> persists across reload ->
      Audit Log Revert Change restores original exercise cleanly and persists across reload.
- UAT-04: Web Agent Bridge (`window.IronIQAgent`) & `idgaf://` Deep-Link E2E verification for
  `evaluate_routine_evolution`, `plan_day_adjustments`, `apply_routine_swap`, `revert_audit_entry`,
  out-of-bounds parameter rejection, duplicate swap rejection, and legacy `ironiq://` rejection.
- UAT-05: Unit & Bodyweight Readiness formatting: `lb` unit displays `lb` (never `kg`) in the
  Coach Readiness Card stat-diff, and bodyweight exercises format cleanly as `BW` (never `0 kg`/`NaN`).
"""

import json
import re
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
    assert_no_horizontal_overflow,
    assert_no_runtime_errors,
    attach_error_listeners,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    scroll_down,
    tap,
    wait_for_app_ready,
)


def _iso_days_ago(days: int, extra_hours: int = 0) -> str:
    dt = datetime.now(timezone.utc) - timedelta(days=days, hours=extra_hours)
    return dt.isoformat()


def _make_set(
    set_id: str,
    set_num: int,
    weight_kg: float,
    target_reps: int,
    actual_reps: int,
    rpe: float,
    completed: bool = True,
):
    return {
        "id": set_id,
        "setNumber": set_num,
        "weightKg": weight_kg,
        "targetReps": target_reps,
        "actualReps": actual_reps if completed else None,
        "rpe": rpe if completed else None,
        "completed": completed,
        "isWarmup": False,
    }


def _make_session(
    sess_id: str,
    routine_id: str,
    day_id: str,
    day_name: str,
    days_ago: int,
    exercises: list,
):
    return {
        "id": sess_id,
        "routineId": routine_id,
        "trainingDayId": day_id,
        "dayName": day_name,
        "startedAt": _iso_days_ago(days_ago, extra_hours=1),
        "completedAt": _iso_days_ago(days_ago),
        "exercises": exercises,
    }


def _save_snapshot_and_reload(page, snapshot: dict):
    """Writes a modified AppStateSnapshot back into SharedPreferences localStorage and reloads."""
    encoded = json.dumps(snapshot)
    page.evaluate(
        """(payloadStr) => {
            let key = null;
            for (let i = 0; i < localStorage.length; i++) {
                const k = localStorage.key(i);
                if (k && k.toLowerCase().includes('ironiq')) {
                    key = k;
                    break;
                }
            }
            if (!key) key = 'flutter.ironiq_app_state_v1';
            // shared_preferences_web JSON-encodes string values
            localStorage.setItem(key, JSON.stringify(payloadStr));
        }""",
        encoded,
    )
    page.reload(wait_until="networkidle", timeout=30000)
    wait_for_app_ready(page)


def uat_01_full_body_3day_selection_and_consistency_banner(browser, base_url):
    """UAT-01: Select Full Body 3-Day, verify FitNotes-biased days & Cable Crunch, start workout & dismiss consistency banner."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # Open Routine Switcher and select Full Body 3-Day
        tap(page.get_by_role("button", name="Switch active routine").first)
        time.sleep(0.35)
        # Scroll inside switcher sheet if needed and click Full Body 3-Day
        fb_item = page.locator(
            'flt-semantics[aria-label*="Full Body 3-Day"], :text("Full Body 3-Day")'
        ).first
        for _ in range(4):
            if fb_item.count() > 0:
                break
            scroll_down(page, 360, 560, steps=3, delta=300)
        tap(fb_item)
        time.sleep(0.4)

        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_full_body", (
            "UAT-01: Switching to Full Body 3-Day via Routine Switcher did not update activeRoutineId!"
        )
        page.get_by_role("button", name="Switch active routine: Full Body 3-Day").first.wait_for(
            state="attached", timeout=10000
        )

        # Reload and verify routine selection persists
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_full_body", (
            "UAT-01: Full Body 3-Day activeRoutineId did not persist across reload!"
        )

        # Inspect persisted Full Body 3-Day structure for exact FitNotes-biased programming
        snap = get_persisted_snapshot(page)
        fb = [r for r in snap["routines"] if r["id"] == "routine_full_body"][0]
        assert len(fb["days"]) == 3, f"Expected 3 days in Full Body 3-Day, got {len(fb['days'])}"
        day_a, day_b, day_c = fb["days"]
        assert day_a["name"] == "Full Body A"
        assert day_b["name"] == "Full Body B"
        assert day_c["name"] == "Full Body C"

        day_a_spec = [(e["exerciseId"], e["targetSets"], e["targetReps"]) for e in day_a["exercises"]]
        assert day_a_spec == [
            ("ex_leg_press", 4, 10),
            ("ex_incline_db_press", 4, 10),
            ("ex_incline_db_curl", 3, 12),
            ("ex_seated_cable_row", 4, 10),
            ("ex_cable_lateral_raise", 3, 15),
            ("ex_cable_crunch", 3, 15),
            ("ex_lying_leg_curl", 3, 12),
            ("ex_seated_calf_raise", 3, 15),
        ], f"UAT-01: Unexpected Full Body A structure: {day_a_spec}"

        day_b_ids = [e["exerciseId"] for e in day_b["exercises"]]
        assert day_b_ids == [
            "ex_romanian_deadlift",
            "ex_lat_pulldown",
            "ex_overhead_cable_extension",
            "ex_cable_face_pull",
            "ex_cable_crunch",
            "ex_seated_db_shoulder_press",
            "ex_single_leg_extension",
        ], f"UAT-01: Unexpected Full Body B order: {day_b_ids}"

        day_c_ids = [e["exerciseId"] for e in day_c["exercises"]]
        assert day_c_ids == [
            "ex_barbell_back_squat",
            "ex_flat_db_press",
            "ex_incline_hammer_curl",
            "ex_db_lateral_raise",
            "ex_t_bar_row",
            "ex_weighted_dip",
            "ex_cable_tricep_pushdown",
        ], f"UAT-01: Unexpected Full Body C order: {day_c_ids}"

        all_fb_ids = [e["exerciseId"] for d in fb["days"] for e in d["exercises"]]
        assert all("leg_raise" not in eid for eid in all_fb_ids), (
            f"UAT-01: Found forbidden leg raise in Full Body 3-Day: {all_fb_ids}"
        )

        # Verify Routines tab renders Full Body 3-Day & its 3 day cards cleanly
        tap(page.get_by_role("tab", name="Routines").first)
        time.sleep(0.35)
        fb_card_text = ""
        for _ in range(10):
            txt = page_semantics_text(page)
            if "Full Body 3-Day" in txt:
                fb_card_text = txt
                break
            scroll_down(page, 360, 800, steps=3, delta=350)
        assert "Full Body 3-Day" in fb_card_text, "Full Body 3-Day card not found on Routines tab!"
        tap(page.locator('flt-semantics[aria-label*="Full Body 3-Day"], :text("Full Body 3-Day")').first)
        time.sleep(0.35)
        scroll_down(page, 360, 800, steps=4, delta=300)
        expanded_txt = page_semantics_text(page)
        for expected in ("Full Body A", "Full Body B", "Full Body C"):
            assert expected in expanded_txt, f"Missing '{expected}' in expanded Full Body 3-Day card!"
        assert_no_horizontal_overflow(page, 360, "uat01_routines_fb")

        # Return to Workout tab, start Full Body A, verify rendered lifts & 90d Consistency Strip
        tap(page.get_by_role("tab", name="Workout").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Start workout Full Body A").first)
        time.sleep(0.5)

        active_txt = page_semantics_text(page)
        assert "Coach AI (90d ML): All 8 lifts kept consistent for measurable progress" in active_txt, (
            f"UAT-01: Missing 90d ML consistency strip on Full Body A start! Got:\n{active_txt[:600]}"
        )
        assert "45-Degree Leg Press" in active_txt, "Missing 45-Degree Leg Press on active Full Body A!"

        # Scroll down to verify station-grouped lifts render in active workout
        collected = [active_txt]
        for _ in range(14):
            scroll_down(page, 360, 800, steps=2, delta=420)
            collected.append(page_semantics_text(page))
        full_active_txt = "\n".join(collected)
        for lift in (
            "45-Degree Leg Press",
            "Incline Dumbbell Press",
            "Incline Dumbbell Curl",
            "Seated Cable Row",
            "Single-Arm Cable Lateral Raise",
            "Kneeling Cable Crunch",
            "Lying Leg Curl",
            "Seated Calf Raise Machine",
        ):
            assert lift in full_active_txt, f"UAT-01: Lift '{lift}' not rendered in active Full Body A!"
        assert "Leg Raise" not in full_active_txt, "UAT-01: Leg Raise unexpectedly appeared on Full Body A!"

        # Scroll back to top and dismiss the consistency strip
        for _ in range(14):
            scroll_down(page, 360, 800, steps=2, delta=-450)
        time.sleep(0.25)
        dismiss_btn = page.get_by_role("button", name="Dismiss consistency strip").first
        dismiss_btn.wait_for(state="attached", timeout=10000)
        tap(dismiss_btn)
        time.sleep(0.35)
        after_dismiss = page_semantics_text(page)
        assert "kept consistent for measurable progress" not in after_dismiss, (
            "UAT-01: Consistency strip remained visible after tapping dismiss!"
        )

        # Verify active workout persists across reload with 4 sets on compounds & 3 on Cable Crunch
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        reloaded_active = get_persisted_snapshot(page)["activeSession"]
        assert reloaded_active is not None and reloaded_active["trainingDayId"] == "day_fb_1"
        by_ex = {e["exerciseId"]: e for e in reloaded_active["exercises"]}
        assert len(by_ex["ex_leg_press"]["sets"]) == 4
        assert len(by_ex["ex_incline_db_press"]["sets"]) == 4
        assert len(by_ex["ex_seated_cable_row"]["sets"]) == 4
        assert len(by_ex["ex_cable_crunch"]["sets"]) == 3

        assert_no_horizontal_overflow(page, 360, "uat01_active_fb_a")
        assert_no_runtime_errors(errs, "UAT-01")
    finally:
        ctx.close()


def uat_02_coach_readiness_card_progress_deload_apply_dismiss_and_all_done(browser, base_url):
    """UAT-02: Readiness Card baseline hold, Keep Same, Apply Adjustments, Dark 360px deload+progress, reload & all-completed guard."""
    # --- Part A: Organic SeedData Push Day (390x844 Light) ---
    ctx = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # Default PPL Push Day has 2 clean bench sessions (80x6, 82.5x6) -> triggers Ready to Progress!
        tap(page.get_by_role("button", name="Start workout").first)
        time.sleep(0.5)

        txt = page_semantics_text(page)
        assert "Coach AI · 90d ML Readiness" in txt, f"UAT-02A: Readiness Card missing on Push Day!\n{txt[:600]}"
        assert "Ready to Progress" in txt, f"UAT-02A: 'Ready to Progress' badge missing!\n{txt[:600]}"
        assert "4×6 @ 82.5 kg" in txt and "4×6 @ 85 kg" in txt, (
            f"UAT-02A: Expected before->after stat diff 82.5 kg -> 85 kg!\n{txt[:800]}"
        )

        # CRITICAL invariant: active sets MUST hold 82.5 kg baseline BEFORE Apply Adjustments!
        sets_before = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert all(abs(s["weightKg"] - 82.5) < 0.01 for s in sets_before), (
            f"UAT-02A: Baseline weight not held before Apply! Got: {[s['weightKg'] for s in sets_before]}"
        )

        # Tap Keep Same -> card disappears, baseline stays 82.5 kg
        tap(page.get_by_role("button", name="Keep Same").first)
        time.sleep(0.35)
        assert "Coach AI · 90d ML Readiness" not in page_semantics_text(page), (
            "UAT-02A: Readiness card did not dismiss after tapping Keep Same!"
        )
        sets_after_keep = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert all(abs(s["weightKg"] - 82.5) < 0.01 for s in sets_after_keep), (
            f"UAT-02A: Keep Same altered weights: {[s['weightKg'] for s in sets_after_keep]}"
        )

        # Discard & restart Push Day to test Apply Adjustments preserving completed Set 1
        tap(page.get_by_role("button", name="Discard workout").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Discard", exact=True).first)
        time.sleep(0.4)

        tap(page.get_by_role("button", name="Start workout").first)
        time.sleep(0.5)
        page.get_by_role("button", name="Apply Adjustments").first.wait_for(state="attached", timeout=10000)

        # Complete Set 1 at baseline 82.5 kg BEFORE applying adjustments
        scroll_down(page, 390, 844, steps=3, delta=280)
        tap(page.get_by_role("checkbox", name="Complete set 1").first)
        time.sleep(0.3)
        scroll_down(page, 390, 844, steps=4, delta=-320)
        time.sleep(0.25)

        tap(page.get_by_role("button", name="Apply Adjustments").first)
        time.sleep(0.45)

        after_apply_txt = page_semantics_text(page)
        assert "Applied 1 Coach AI adjustment for today." in after_apply_txt, (
            f"UAT-02A: Missing apply confirmation snackbar!\n{after_apply_txt[:800]}"
        )
        assert "Coach AI · 90d ML Readiness" not in after_apply_txt

        sets_applied = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert sets_applied[0]["completed"] is True and abs(sets_applied[0]["weightKg"] - 82.5) < 0.01, (
            f"UAT-02A: Apply Adjustments mutated completed Set 1! {sets_applied[0]}"
        )
        for idx in (1, 2, 3):
            assert sets_applied[idx]["completed"] is False
            assert abs(sets_applied[idx]["weightKg"] - 85.0) < 0.01, (
                f"UAT-02A: Uncompleted Set {idx + 1} was not updated to 85.0 kg! {sets_applied[idx]}"
            )

        # Reload mid-workout -> verify applied 85.0 kg sets & completed 82.5 kg Set 1 persist!
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        sets_reloaded = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert sets_reloaded[0]["completed"] is True and abs(sets_reloaded[0]["weightKg"] - 82.5) < 0.01
        assert all(abs(sets_reloaded[i]["weightKg"] - 85.0) < 0.01 for i in (1, 2, 3)), (
            f"UAT-02A: Applied adjustments did not persist across reload! {sets_reloaded}"
        )

        # --- Part C: All recommended sets already completed before tapping Apply Adjustments ---
        tap(page.get_by_role("button", name="Discard workout").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Discard", exact=True).first)
        time.sleep(0.4)

        tap(page.get_by_role("button", name="Start workout").first)
        time.sleep(0.5)
        scroll_down(page, 390, 844, steps=4, delta=300)
        for s_num in (1, 2, 3, 4):
            tap(page.get_by_role("checkbox", name=f"Complete set {s_num}").first)
            time.sleep(0.2)
        scroll_down(page, 390, 844, steps=5, delta=-350)
        time.sleep(0.25)

        tap(page.get_by_role("button", name="Apply Adjustments").first)
        time.sleep(0.45)
        done_txt = page_semantics_text(page)
        assert "All recommended sets are already completed." in done_txt, (
            f"UAT-02C: Missing all-completed feedback snackbar!\n{done_txt[:800]}"
        )
        assert "Coach AI · 90d ML Readiness" not in done_txt, (
            "UAT-02C: Readiness card stayed stuck after tapping Apply with all sets completed!"
        )
        sets_all_done = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert all(s["completed"] and abs(s["weightKg"] - 82.5) < 0.01 for s in sets_all_done), (
            f"UAT-02C: Completed sets were mutated! {sets_all_done}"
        )

        assert_no_horizontal_overflow(page, 390, "uat02_light_390")
        assert_no_runtime_errors(errs, "UAT-02A/C")
    finally:
        ctx.close()

    # --- Part B: Full Body 3-Day Ready to Progress + Recovery Trim in Dark Mode at 360x800 ---
    ctx2 = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page2 = ctx2.new_page()
    errs2 = attach_error_listeners(page2, base_url)
    try:
        page2.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page2)

        snap = get_persisted_snapshot(page2)
        snap["activeRoutineId"] = "routine_full_body"
        snap["themeMode"] = "dark"
        snap["activeSession"] = None
        snap["sessions"] = [
            _make_session(
                "fb_hist_1",
                "routine_full_body",
                "day_fb_1",
                "Full Body A",
                days_ago=8,
                exercises=[
                    {
                        "id": "l1_lp",
                        "exerciseId": "ex_leg_press",
                        "desiredReps": 10,
                        "sets": [_make_set(f"lp1_{i}", i, 140.0, 10, 10, 7.5, True) for i in range(1, 5)],
                    },
                    {
                        "id": "l1_row",
                        "exerciseId": "ex_seated_cable_row",
                        "desiredReps": 10,
                        "sets": [
                            _make_set("r1_1", 1, 70.0, 10, 10, 9.5, True),
                            _make_set("r1_2", 2, 70.0, 10, 10, 10.0, True),
                            _make_set("r1_3", 3, 70.0, 10, 0, 0.0, False),
                            _make_set("r1_4", 4, 70.0, 10, 0, 0.0, False),
                        ],
                    },
                ],
            ),
            _make_session(
                "fb_hist_2",
                "routine_full_body",
                "day_fb_1",
                "Full Body A",
                days_ago=3,
                exercises=[
                    {
                        "id": "l2_lp",
                        "exerciseId": "ex_leg_press",
                        "desiredReps": 10,
                        "sets": [_make_set(f"lp2_{i}", i, 140.0, 10, 10, 7.5, True) for i in range(1, 5)],
                    },
                    {
                        "id": "l2_row",
                        "exerciseId": "ex_seated_cable_row",
                        "desiredReps": 10,
                        "sets": [
                            _make_set("r2_1", 1, 70.0, 10, 10, 9.5, True),
                            _make_set("r2_2", 2, 70.0, 10, 10, 10.0, True),
                            _make_set("r2_3", 3, 70.0, 10, 0, 0.0, False),
                            _make_set("r2_4", 4, 70.0, 10, 0, 0.0, False),
                        ],
                    },
                ],
            ),
        ]
        _save_snapshot_and_reload(page2, snap)
        assert agent_exec(page2, "get_state")["data"]["themeMode"] == "dark"

        # Scroll to Full Body A start button (since suggested day rotates to Full Body B after day_fb_1)
        scroll_down(page2, 360, 800, steps=8, delta=350)
        tap(page2.get_by_role("button", name="Start workout Full Body A").first)
        time.sleep(0.55)

        card_txt = page_semantics_text(page2)
        assert "Coach AI · 90d ML Readiness" in card_txt, f"UAT-02B: Readiness Card missing!\n{card_txt[:700]}"
        assert "45-Degree Leg Press" in card_txt and "Ready to Progress" in card_txt, (
            f"UAT-02B: Missing Leg Press Ready to Progress row!\n{card_txt[:900]}"
        )
        assert "4×10 @ 140 kg" in card_txt and "4×10 @ 142.5 kg" in card_txt, (
            f"UAT-02B: Missing Leg Press 140 -> 142.5 kg diff!\n{card_txt[:900]}"
        )
        assert "Seated Cable Row" in card_txt and "Recovery Trim" in card_txt, (
            f"UAT-02B: Missing Seated Cable Row Recovery Trim row!\n{card_txt[:900]}"
        )
        assert "4×10 @ 70 kg" in card_txt and "4×10 @ 65 kg" in card_txt, (
            f"UAT-02B: Missing Seated Cable Row 70 -> 65 kg deload diff!\n{card_txt[:900]}"
        )
        assert "6 other lifts kept unchanged for measurable progress." in card_txt, (
            f"UAT-02B: Missing unchanged lifts reassurance note!\n{card_txt[:900]}"
        )

        # Verify exact baseline weights held before apply
        active_ex = {
            e["exerciseId"]: e for e in get_persisted_snapshot(page2)["activeSession"]["exercises"]
        }
        assert abs(active_ex["ex_leg_press"]["sets"][0]["weightKg"] - 140.0) < 0.01
        assert abs(active_ex["ex_seated_cable_row"]["sets"][0]["weightKg"] - 70.0) < 0.01

        assert_no_horizontal_overflow(page2, 360, "uat02b_dark_readiness_card")

        # Apply both adjustments and verify persistence across reload
        tap(page2.get_by_role("button", name="Apply Adjustments").first)
        time.sleep(0.45)
        assert "Applied 2 Coach AI adjustments for today." in page_semantics_text(page2)

        page2.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page2)
        reloaded_ex = {
            e["exerciseId"]: e for e in get_persisted_snapshot(page2)["activeSession"]["exercises"]
        }
        assert all(abs(s["weightKg"] - 142.5) < 0.01 for s in reloaded_ex["ex_leg_press"]["sets"])
        assert all(abs(s["weightKg"] - 65.0) < 0.01 for s in reloaded_ex["ex_seated_cable_row"]["sets"])
        assert_no_runtime_errors(errs2, "UAT-02B")
    finally:
        ctx2.close()


def uat_03_coach_ai_routine_evolution_locked_swap_audit_and_revert(browser, base_url):
    """UAT-03: Coach AI Routine Stability & Evolution card — Locked state, 3.5+ mo plateau swap, Keep Current, Apply Swap, Audit Log & Revert."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # --- Part A: Locked for Observable Progress (Full Body 3-Day default) ---
        assert agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})["ok"] is True
        time.sleep(0.25)
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.35)
        scroll_down(page, 360, 800, steps=6, delta=320)
        time.sleep(0.25)

        coach_txt = page_semantics_text(page)
        assert "Routine Stability & Evolution" in coach_txt, f"UAT-03A: Evolution card missing!\n{coach_txt[:900]}"
        assert "Routine Locked for Observable Progress" in coach_txt, (
            f"UAT-03A: Locked headline missing!\n{coach_txt[:900]}"
        )
        assert "All 22 lifts are progressing or within the 3.5-month mesocycle window" in coach_txt, (
            f"UAT-03A: Expected 22-lift locked copy!\n{coach_txt[:900]}"
        )
        assert_no_horizontal_overflow(page, 360, "uat03a_coach_locked")

        # --- Part B: 125-day Plateau State (2 stalled lifts + 1 progressing lift) ---
        snap = get_persisted_snapshot(page)
        snap["activeRoutineId"] = "routine_full_body"
        snap["activeSession"] = None
        snap["agentAuditLog"] = []

        # 7 sessions across 125 days:
        # - ex_leg_press: peaked early (145x10 @ 125d, 105d) then stalled flat/slightly down (140x10 RPE 9.0) -> swap!
        # - ex_incline_db_press: flat 30x10 RPE 9.0 across all 7 sessions (tests ~0.0% trend formatting, zero +-0.0%!) -> swap!
        # - ex_seated_cable_row: steady progression 55 -> 72.5 kg -> MUST stay locked!
        days_list = [125, 104, 84, 63, 42, 21, 3]
        lp_weights = [145.0, 145.0, 142.5, 140.0, 140.0, 140.0, 137.5]
        idb_weights = [30.0, 30.0, 30.0, 30.0, 30.0, 30.0, 30.0]
        row_weights = [55.0, 57.5, 60.0, 62.5, 65.0, 70.0, 72.5]

        plateau_sessions = []
        for idx, (d_ago, lpw, idbw, rw) in enumerate(zip(days_list, lp_weights, idb_weights, row_weights)):
            plateau_sessions.append(
                _make_session(
                    f"plat_s_{idx}",
                    "routine_full_body",
                    "day_fb_1",
                    "Full Body A",
                    days_ago=d_ago,
                    exercises=[
                        {
                            "id": f"p_lp_{idx}",
                            "exerciseId": "ex_leg_press",
                            "desiredReps": 10,
                            "sets": [_make_set(f"plp_{idx}_{k}", k, lpw, 10, 10, 9.0, True) for k in range(1, 5)],
                        },
                        {
                            "id": f"p_idb_{idx}",
                            "exerciseId": "ex_incline_db_press",
                            "desiredReps": 10,
                            "sets": [_make_set(f"pidb_{idx}_{k}", k, idbw, 10, 10, 9.0, True) for k in range(1, 5)],
                        },
                        {
                            "id": f"p_row_{idx}",
                            "exerciseId": "ex_seated_cable_row",
                            "desiredReps": 10,
                            "sets": [_make_set(f"prow_{idx}_{k}", k, rw, 10, 10, 7.5, True) for k in range(1, 5)],
                        },
                    ],
                )
            )
        snap["sessions"] = plateau_sessions
        _save_snapshot_and_reload(page, snap)

        # Verify via engine/agent API first that exactly 2 swaps are detected (row stays locked)
        evo_res = agent_exec(page, "evaluate_routine_evolution", {"routineId": "routine_full_body"})
        assert evo_res["ok"] is True
        candidates = evo_res["data"]["swapCandidates"]
        cand_ids = [c["exerciseId"] for c in candidates]
        assert set(cand_ids) == {"ex_leg_press", "ex_incline_db_press"}, (
            f"UAT-03B: Expected exactly ex_leg_press & ex_incline_db_press as swap candidates, got: {cand_ids}"
        )
        lp_cand = [c for c in candidates if c["exerciseId"] == "ex_leg_press"][0]
        lp_replacement_id = lp_cand["recommendedReplacementId"]
        lp_replacement_name = lp_cand["recommendedReplacementName"]

        # Navigate to Coach tab and verify plateau swap UI in Light mode
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.35)
        scroll_down(page, 360, 800, steps=6, delta=340)
        time.sleep(0.25)

        swap_txt = page_semantics_text(page)
        assert "2 Swaps" in swap_txt, f"UAT-03B: Expected '2 Swaps' pill!\n{swap_txt[:1000]}"
        assert "Keeping 20/22 lifts locked for observable progress" in swap_txt, (
            f"UAT-03B: Missing 20/22 locked reassurance text!\n{swap_txt[:1000]}"
        )
        assert "45-Degree Leg Press" in swap_txt and lp_replacement_name in swap_txt
        assert "Incline Dumbbell Press" in swap_txt
        assert "122d tenure" in swap_txt, f"UAT-03B: Missing tenure chip!\n{swap_txt[:1000]}"
        assert "+-0.0%" not in swap_txt and "NaN" not in swap_txt, (
            f"UAT-03B: Malformed e1RM trend text leaked!\n{swap_txt[:1200]}"
        )
        assert "Seated Cable Row" not in swap_txt, (
            "UAT-03B: Progressing lift Seated Cable Row was erroneously offered for swap!"
        )
        assert_no_horizontal_overflow(page, 360, "uat03b_coach_swaps_light")

        # Test Keep Current on the 2nd swap card (Incline Dumbbell Press)
        keep_btns = page.get_by_role("button", name="Keep Current")
        assert keep_btns.count() == 2, f"Expected 2 Keep Current buttons, got {keep_btns.count()}"
        tap(keep_btns.nth(1))
        time.sleep(0.35)

        after_keep_txt = page_semantics_text(page)
        assert "1 Swap" in after_keep_txt and "2 Swaps" not in after_keep_txt, (
            f"UAT-03B: Keep Current did not dismiss the 2nd swap card!\n{after_keep_txt[:1000]}"
        )
        # Verify Incline DB Press was NOT mutated in routine
        fb_day_a_ids = [
            e["exerciseId"]
            for e in [r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_full_body"][0]["days"][0]["exercises"]
        ]
        assert "ex_incline_db_press" in fb_day_a_ids

        # Test Apply Swap on the remaining swap card (45-Degree Leg Press)
        tap(page.get_by_role("button", name="Apply Swap").first)
        time.sleep(0.45)

        after_swap_txt = page_semantics_text(page)
        assert f"Swapped 45-Degree Leg Press → {lp_replacement_name}" in after_swap_txt, (
            f"UAT-03B: Missing swap confirmation snackbar!\n{after_swap_txt[:1000]}"
        )
        assert "Routine Locked for Observable Progress" in after_swap_txt, (
            f"UAT-03B: Card did not transition back to Locked after applying last visible swap!\n{after_swap_txt[:1000]}"
        )

        # Verify persisted routine updated AND Audit Log recorded apply_routine_swap
        snap_after_swap = get_persisted_snapshot(page)
        day_a_after = [r for r in snap_after_swap["routines"] if r["id"] == "routine_full_body"][0]["days"][0]["exercises"]
        assert day_a_after[0]["exerciseId"] == lp_replacement_id, (
            f"UAT-03B: Routine day A slot 0 not swapped to {lp_replacement_id}: {day_a_after[0]}"
        )
        assert any(
            a["action"] == "apply_routine_swap" and a["status"] == "applied"
            for a in snap_after_swap["agentAuditLog"]
        ), f"UAT-03B: Missing applied audit entry: {snap_after_swap['agentAuditLog']}"

        # Reload page AND switch to Dark Mode to verify persistence + Audit Log Revert Change!
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        snap_reloaded = get_persisted_snapshot(page)
        day_a_reloaded = [r for r in snap_reloaded["routines"] if r["id"] == "routine_full_body"][0]["days"][0]["exercises"]
        assert day_a_reloaded[0]["exerciseId"] == lp_replacement_id, (
            "UAT-03B: Applied routine swap did not persist across reload!"
        )

        # Switch to Dark mode, inspect Audit Log, and tap Revert Change
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.35)
        scroll_down(page, 360, 800, steps=14, delta=420)
        tap(page.get_by_role("button", name="Dark").first)
        time.sleep(0.35)
        # Scroll back up slightly to Audit Log section
        scroll_down(page, 360, 800, steps=6, delta=-350)
        time.sleep(0.3)

        audit_txt = page_semantics_text(page)
        assert "Audit Log (1)" in audit_txt and "apply_routine_swap" in audit_txt, (
            f"UAT-03B: Audit Log entry not visible on Coach tab after reload!\n{audit_txt[:1200]}"
        )
        assert_no_horizontal_overflow(page, 360, "uat03b_coach_audit_dark")

        revert_btn = page.get_by_role("button", name="Revert agent action").first
        revert_btn.wait_for(state="attached", timeout=10000)
        tap(revert_btn)
        time.sleep(0.45)

        snap_reverted = get_persisted_snapshot(page)
        day_a_reverted = [r for r in snap_reverted["routines"] if r["id"] == "routine_full_body"][0]["days"][0]["exercises"]
        assert day_a_reverted[0]["exerciseId"] == "ex_leg_press", (
            f"UAT-03B: Revert Change did not restore ex_leg_press! Got: {day_a_reverted[0]}"
        )
        assert snap_reverted["agentAuditLog"][0]["status"] == "reverted", (
            f"UAT-03B: Audit status not updated to reverted: {snap_reverted['agentAuditLog'][0]}"
        )

        # Reload once more to confirm revert persisted
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        day_a_final = [r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_full_body"][0]["days"][0]["exercises"]
        assert day_a_final[0]["exerciseId"] == "ex_leg_press"

        assert_no_runtime_errors(errs, "UAT-03")
    finally:
        ctx.close()


def uat_04_web_agent_bridge_and_deeplinks(browser, base_url):
    """UAT-04: Verify all 22 tool schemas, new Coach ML agent commands, bounds checks, and idgaf:// vs ironiq:// deep links."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        schema = json.loads(page.evaluate("() => window.IronIQAgent.getSchema()"))
        names = {t["name"] for t in schema}
        assert len(names) == 22, f"Expected 22 tool schemas, got {len(names)}: {sorted(names)}"
        for required_cmd in ("evaluate_routine_evolution", "plan_day_adjustments", "apply_routine_swap"):
            assert required_cmd in names, f"Missing tool schema: {required_cmd}"

        # Read-only Coach ML commands
        evo = agent_exec(page, "evaluate_routine_evolution", {"routineId": "routine_full_body", "minTenureDays": 105})
        assert evo["ok"] is True and evo["data"]["evaluatedCount"] == 22 and evo["data"]["swapCandidateCount"] == 0

        plan = agent_exec(page, "plan_day_adjustments", {"routineId": "routine_full_body", "dayId": "day_fb_1", "recentWindowDays": 90})
        assert plan["ok"] is True and len(plan["data"]["adjustments"]) == 8

        # Out-of-bounds rejections
        bad_win = agent_exec(page, "plan_day_adjustments", {"routineId": "routine_full_body", "dayId": "day_fb_1", "recentWindowDays": 10})
        assert bad_win["ok"] is False, f"Expected recentWindowDays=10 rejection, got: {bad_win}"

        bad_tenure = agent_exec(page, "evaluate_routine_evolution", {"routineId": "routine_full_body", "minTenureDays": 30})
        assert bad_tenure["ok"] is False, f"Expected minTenureDays=30 rejection, got: {bad_tenure}"

        # Duplicate-in-day swap rejection (ex_incline_db_press is already on day_fb_1)
        dup_swap = agent_exec(
            page,
            "apply_routine_swap",
            {
                "routineId": "routine_full_body",
                "dayId": "day_fb_1",
                "fromExerciseId": "ex_leg_press",
                "toExerciseId": "ex_incline_db_press",
            },
        )
        assert dup_swap["ok"] is False, f"Expected duplicate-in-day swap rejection, got: {dup_swap}"

        # Valid swap + revert via JS bridge
        ok_swap = agent_exec(
            page,
            "apply_routine_swap",
            {
                "routineId": "routine_full_body",
                "dayId": "day_fb_1",
                "fromExerciseId": "ex_leg_press",
                "toExerciseId": "ex_hack_squat",
                "reason": "UAT bridge verification",
            },
        )
        assert ok_swap["ok"] is True and ok_swap.get("auditId"), f"Expected ok + auditId, got: {ok_swap}"
        audit_id = ok_swap["auditId"]
        rev = agent_exec(page, "revert_audit_entry", {"auditId": audit_id})
        assert rev["ok"] is True, f"Expected revert ok, got: {rev}"

        # Deep-link checks: idgaf:// allowed, ironiq:// rejected
        dl_ok = json.loads(
            page.evaluate(
                "async () => await window.IronIQAgent.handleDeepLink('idgaf://agent/evaluate_routine_evolution?routineId=routine_full_body&minTenureDays=105')"
            )
        )
        assert dl_ok["ok"] is True and dl_ok["data"]["evaluatedCount"] == 22

        dl_legacy = json.loads(
            page.evaluate(
                "async () => await window.IronIQAgent.handleDeepLink('ironiq://agent/evaluate_routine_evolution?routineId=routine_full_body')"
            )
        )
        assert dl_legacy["ok"] is False, f"Legacy ironiq:// deep link was not rejected: {dl_legacy}"

        assert_no_runtime_errors(errs, "UAT-04")
    finally:
        ctx.close()


def uat_05_lb_unit_and_bodyweight_readiness_formatting(browser, base_url):
    """UAT-05: Readiness Card formats weights in `lb` when unit is `lb` and formats bodyweight lifts as `BW`."""
    ctx = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # 1. Switch to lb on Coach tab and start PPL Push Day (Bench Press Ready to Progress)
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.3)
        scroll_down(page, 390, 844, steps=12, delta=450)
        tap(page.get_by_role("button", name="lb").first)
        time.sleep(0.3)
        assert agent_exec(page, "get_state")["data"]["weightUnit"] == "lb"

        tap(page.get_by_role("tab", name="Workout").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Start workout").first)
        time.sleep(0.5)

        lb_txt = page_semantics_text(page)
        assert "Coach AI · 90d ML Readiness" in lb_txt
        assert "lb" in lb_txt and "4×6 @ 82.5 kg" not in lb_txt and "4×6 @ 85 kg" not in lb_txt, (
            f"UAT-05: Readiness Card leaked kg while weightUnit is lb!\n{lb_txt[:800]}"
        )
        assert "NaN" not in lb_txt

        # 2. Bodyweight progression on Hotel/Travel routine (ex_push_up: 3x15 BW -> 3x16 BW)
        snap = get_persisted_snapshot(page)
        snap["activeRoutineId"] = "routine_hotel_travel"
        snap["activeSession"] = None
        snap["weightUnit"] = "kg"
        hotel_day_0 = [r for r in snap["routines"] if r["id"] == "routine_hotel_travel"][0]["days"][0]
        bw_slot = hotel_day_0["exercises"][0]  # bodyweight push-up / first exercise
        bw_ex_id = bw_slot["exerciseId"]
        bw_sets = bw_slot["targetSets"]
        bw_reps = bw_slot["targetReps"]

        # Verify whether bw_slot is bodyweight; if not, pick first bodyweight exercise in day 0
        ex_list = agent_exec(page, "list_exercises", {"equipment": "bodyweight"})["data"]["exercises"]
        bw_ids = {e["id"] for e in ex_list}
        for slot in hotel_day_0["exercises"]:
            if slot["exerciseId"] in bw_ids:
                bw_ex_id = slot["exerciseId"]
                bw_sets = slot["targetSets"]
                bw_reps = slot["targetReps"]
                break

        snap["sessions"] = [
            _make_session(
                "bw_s1",
                "routine_hotel_travel",
                hotel_day_0["id"],
                hotel_day_0["name"],
                days_ago=6,
                exercises=[
                    {
                        "id": "bw_l1",
                        "exerciseId": bw_ex_id,
                        "desiredReps": bw_reps,
                        "sets": [_make_set(f"b1_{k}", k, 0.0, bw_reps, bw_reps, 7.0, True) for k in range(1, bw_sets + 1)],
                    }
                ],
            ),
            _make_session(
                "bw_s2",
                "routine_hotel_travel",
                hotel_day_0["id"],
                hotel_day_0["name"],
                days_ago=2,
                exercises=[
                    {
                        "id": "bw_l2",
                        "exerciseId": bw_ex_id,
                        "desiredReps": bw_reps,
                        "sets": [_make_set(f"b2_{k}", k, 0.0, bw_reps, bw_reps, 7.0, True) for k in range(1, bw_sets + 1)],
                    }
                ],
            ),
        ]
        _save_snapshot_and_reload(page, snap)
        scroll_down(page, 390, 844, steps=8, delta=350)
        tap(page.get_by_role("button", name=f"Start workout {hotel_day_0['name']}").first)
        time.sleep(0.5)

        bw_txt = page_semantics_text(page)
        assert "Coach AI · 90d ML Readiness" in bw_txt, f"UAT-05: BW Readiness Card missing!\n{bw_txt[:800]}"
        assert f"{bw_sets}×{bw_reps} BW" in bw_txt and f"{bw_sets}×{bw_reps + 1} BW" in bw_txt, (
            f"UAT-05: Expected BW rep progression {bw_sets}×{bw_reps} BW -> {bw_sets}×{bw_reps + 1} BW!\n{bw_txt[:900]}"
        )
        assert re.search(r"(?<!\d)0(?:\.0+)?\s*kg", bw_txt) is None and "NaN" not in bw_txt, (
            f"UAT-05: Standalone 0 kg or NaN leaked on bodyweight Readiness Card!\n{bw_txt[:900]}"
        )

        tap(page.get_by_role("button", name="Apply Adjustments").first)
        time.sleep(0.4)
        updated_bw = [
            e for e in get_persisted_snapshot(page)["activeSession"]["exercises"] if e["exerciseId"] == bw_ex_id
        ][0]
        assert updated_bw["desiredReps"] == bw_reps + 1
        assert all(s["targetReps"] == bw_reps + 1 and s["weightKg"] == 0.0 for s in updated_bw["sets"])

        assert_no_runtime_errors(errs, "UAT-05")
    finally:
        ctx.close()


def uat_06_full_body_b_and_c_live_launch_and_rep_transition(browser, base_url):
    """UAT-06: Launch Full Body B & C live, verify all FitNotes-biased lifts render & Squat 6->8 rep transition scales safely."""
    ctx = browser.new_context(viewport={"width": 390, "height": 844}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        assert agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})["ok"] is True
        time.sleep(0.3)

        # Launch Full Body B (7 lifts: RDL, Lat Pulldown, Overhead Cable Tri, Face Pull, Cable Crunch, Seated DB Shoulder Press, Single-Leg Ext)
        scroll_down(page, 390, 844, steps=8, delta=360)
        tap(page.get_by_role("button", name="Start workout Full Body B").first)
        time.sleep(0.5)

        b_top = page_semantics_text(page)
        assert "Coach AI (90d ML): All 7 lifts kept consistent for measurable progress" in b_top, (
            f"UAT-06: Missing 7-lift consistency strip on Full Body B!\n{b_top[:700]}"
        )
        b_parts = [b_top]
        for _ in range(12):
            scroll_down(page, 390, 844, steps=2, delta=420)
            b_parts.append(page_semantics_text(page))
        b_full = "\n".join(b_parts)
        for lift in (
            "Barbell Romanian Deadlift",
            "Lat Pulldown",
            "Overhead Cable Tricep Extension",
            "Cable Face Pull",
            "Kneeling Cable Crunch",
            "Seated Dumbbell Shoulder Press",
            "Single-Leg Extension",
        ):
            assert lift in b_full, f"UAT-06: Missing '{lift}' on active Full Body B!"
        assert "Leg Raise" not in b_full
        assert_no_horizontal_overflow(page, 390, "uat06_fb_b")

        # Discard Full Body B and launch Full Body C (Barbell Back Squat 3x8 after 105 kg x 6 in SeedData!)
        tap(page.get_by_role("button", name="Discard workout").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Discard", exact=True).first)
        time.sleep(0.4)

        scroll_down(page, 390, 844, steps=10, delta=380)
        tap(page.get_by_role("button", name="Start workout Full Body C").first)
        time.sleep(0.5)

        c_top = page_semantics_text(page)
        # Cross-routine rep-scheme transition (SeedData 6 reps @ 105 kg -> Full Body C 8 reps) MUST hold consistent & scale down safely
        assert "Coach AI (90d ML): All 7 lifts kept consistent for measurable progress" in c_top, (
            f"UAT-06: Squat 6->8 rep-scheme transition should hold consistent on Full Body C!\n{c_top[:700]}"
        )
        squat_sets = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert squat_sets[0]["targetReps"] == 8
        assert 85.0 <= squat_sets[0]["weightKg"] < 105.0, (
            f"UAT-06: Squat 6->8 rep transition did not scale weight safely below 105 kg! Got: {squat_sets[0]['weightKg']}"
        )

        c_parts = [c_top]
        for _ in range(12):
            scroll_down(page, 390, 844, steps=2, delta=420)
            c_parts.append(page_semantics_text(page))
        c_full = "\n".join(c_parts)
        for lift in (
            "Barbell Back Squat",
            "Flat Dumbbell Bench Press",
            "Seated Incline Hammer Curl",
            "Dumbbell Lateral Raise",
            "T-Bar Row",
            "Chest Dips",
            "Rope Tricep Pushdown",
        ):
            assert lift in c_full, f"UAT-06: Missing '{lift}' on active Full Body C!"
        assert "Leg Raise" not in c_full
        assert_no_horizontal_overflow(page, 390, "uat06_fb_c")
        assert_no_runtime_errors(errs, "UAT-06")
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        uat_01_full_body_3day_selection_and_consistency_banner,
        uat_02_coach_readiness_card_progress_deload_apply_dismiss_and_all_done,
        uat_03_coach_ai_routine_evolution_locked_swap_audit_and_revert,
        uat_04_web_agent_bridge_and_deeplinks,
        uat_05_lb_unit_and_bodyweight_readiness_formatting,
        uat_06_full_body_b_and_c_live_launch_and_rep_transition,
    ]
    failures = []
    try:
        with sync_playwright() as p:
            browser = launch_browser(p)
            try:
                for fn in tests:
                    print(f"[RUN] {fn.__name__}...", flush=True)
                    try:
                        fn(browser, base_url)
                        print(f"[PASS] {fn.__name__}", flush=True)
                    except AssertionError as exc:
                        print(f"[FAIL] {fn.__name__}: {exc}", flush=True)
                        failures.append((fn.__name__, str(exc)))
                    except Exception as exc:
                        print(f"[ERROR] {fn.__name__}: {exc}", flush=True)
                        failures.append((fn.__name__, repr(exc)))
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    if failures:
        print(f"\nCOACH ML UAT SUITE FAILED ({len(failures)}/{len(tests)}):")
        for name, msg in failures:
            print(f"  - {name}: {msg}")
        sys.exit(1)
    print(f"\nALL {len(tests)} COACH ML & FULL BODY 3-DAY UAT TESTS PASSED.")


if __name__ == "__main__":
    run_all()
