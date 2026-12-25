"""Playwright UAT workflow tests for IDGAF Workout & Dashboard (Milestone 1 + Final UI).

Covers real user workflows across mobile Android viewports (360x800 and 412x915):
- IDGAF splash screen render + tap-to-dismiss + Central Dashboard home & 2x2 summary tiles
- Routine switching (Home Gym <-> Hotel Travel <-> Neighborhood Gym PPL) preserving history
- Active workout lifecycle: Warm-Up & Post-Workout cardio timers (Start/tick/Pause/Reset/Edit/Log)
- One-Thumb ML Adjuster (desired rep presets 5/8/10/12/15, ML weight recalculation, completed-set immutability)
- Busy Gym Equipment Taken swap + restore (confirming routine template stays untouched)
- Checking off sets, exercise-specific Flighty Rest Timer (150s on Bench), +15s/-15s, pause, dismiss
- Editing set weight/reps/RPE/comment + clearing comment + Add Set + Add Exercise mid-workout
- Embedded YouTube Form Guide sheet (youtube-nocookie.com canonical src + sandbox + cues + PR History)
- Training Phase preset updates + tab switching across all 5 tabs preserving live workout
- Discard workout confirmation vs Finish & Save workout + Dashboard Next Workout advancement + reload persistence
- window.IronIQAgent full contract: schema, state, predictions, apply/revert live UI sync,
  propose/approve/reject, ±25% ratchet protection, profile/physique goals, InBody QR import/revert,
  and adversarial/malformed input safety
"""

import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
    agent_exec_json_str,
    assert_no_horizontal_overflow,
    assert_no_runtime_errors,
    attach_error_listeners,
    dismiss_splash,
    dump_semantics,
    enable_semantics,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    scroll_down,
    tap,
    type_textbox,
    wait_for_app_ready,
)


def test_workflow_splash_dashboard_and_routine_switching(browser, base_url):
    """IDGAF splash dismiss, Central Dashboard tiles, and Routine switching preserving history at 360x800."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        # 1. Verify IDGAF Splash renders wordmark + slogan + tap-to-dismiss
        page.goto(f"{base_url}/?splash=1", wait_until="domcontentloaded", timeout=30000)
        wait_for_app_ready(page, dismiss_splash_overlay=False)
        splash_txt = page_semantics_text(page)
        assert "IDGAF" in splash_txt and "Tap anywhere to lift" in splash_txt, (
            f"IDGAF splash missing expected text: {splash_txt[:300]}"
        )
        dismiss_splash(page)
        page.get_by_role("button", name="Switch active routine").first.wait_for(
            state="attached", timeout=15000
        )
        assert_no_horizontal_overflow(page, 360, "360x800 dashboard")

        # 2. Verify Central Dashboard sections & 2x2 summary tiles
        dash_txt = page_semantics_text(page)
        for expected in ("PHYSIQUE & VOLUME", "NEXT WORKOUT", "Goal Progress", "Coach AI", "Scan InBody QR", "Active Split", "Recent Activity"):
            assert expected in dash_txt, f"Central Dashboard missing '{expected}'"

        # Tap Goal Progress tile -> switches to Metrics tab
        tap(page.get_by_text("Goal Progress").first)
        time.sleep(0.3)
        page.get_by_role("button", name="Scan equipment QR code").first.wait_for(
            state="attached", timeout=10000
        )

        # Return to Workout tab and tap Coach AI tile -> switches to Coach tab
        tap(page.get_by_role("tab", name="Workout").first)
        time.sleep(0.25)
        tap(page.get_by_text("Coach AI").first)
        time.sleep(0.3)
        page.get_by_role("button", name="Import FitNotes CSV workout history").first.wait_for(
            state="attached", timeout=10000
        )

        # Return to Workout tab and tap Scan InBody QR tile -> opens QR scanner sheet
        tap(page.get_by_role("tab", name="Workout").first)
        time.sleep(0.25)
        tap(page.get_by_text("Scan InBody QR").first)
        page.get_by_role("button", name="Paste / Test QR").first.wait_for(
            state="attached", timeout=10000
        )
        page.keyboard.press("Escape")
        time.sleep(0.3)

        # 3. Switch routines via UI Routine Switcher & Agent JSON string preserving exercise history
        st0 = agent_exec(page, "get_state")
        assert st0["ok"] is True
        initial_sessions = st0["data"]["sessionCount"]
        hist_before = agent_exec(page, "get_history", {"exerciseId": "ex_barbell_bench_press"})
        assert hist_before["ok"] is True
        bench_hist_count = len(hist_before["data"]["sessions"])

        tap(page.get_by_role("button", name="Switch active routine").first)
        time.sleep(0.3)
        tap(page.get_by_text("Home Gym Upper/Lower").first)
        page.get_by_role("button", name="Switch active routine: Home Gym Upper/Lower").first.wait_for(
            state="attached", timeout=10000
        )
        assert_no_horizontal_overflow(page, 360, "360x800 Home Gym")

        tap(page.get_by_role("button", name="Switch active routine").first)
        time.sleep(0.3)
        tap(page.get_by_text("Hotel").first)
        page.get_by_role("button", name="Switch active routine: Hotel").first.wait_for(
            state="attached", timeout=10000
        )

        hist_after = agent_exec(page, "get_history", {"exerciseId": "ex_barbell_bench_press"})
        assert hist_after["ok"] is True
        assert len(hist_after["data"]["sessions"]) == bench_hist_count, (
            f"History lost across routine switch: {bench_hist_count} -> {len(hist_after['data']['sessions'])}"
        )
        assert agent_exec(page, "get_state")["data"]["sessionCount"] == initial_sessions

        # Reload page and verify Hotel routine stayed active
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        page.get_by_role("button", name="Switch active routine: Hotel").first.wait_for(
            state="attached", timeout=10000
        )

        # Switch back to Neighborhood Gym PPL via Agent API (JSON string arg form!)
        sw = agent_exec_json_str(page, "switch_routine", '{"routineId":"routine_ppl_gym"}')
        assert sw["ok"] is True, f"switch_routine JSON string failed: {sw}"
        page.get_by_role("button", name="Switch active routine: Neighborhood Gym PPL").first.wait_for(
            state="attached", timeout=10000
        )
        assert_no_runtime_errors(errs, "splash_dashboard_and_routine_switching", ignore_camera=True)
    finally:
        ctx.close()


def test_workflow_active_workout_ml_swap_timers_video_and_persistence(browser, base_url):
    """Full active workout: Warm-Up & Post cardio, One-Thumb ML, Busy Gym Swap, Rest Timer, YouTube, tabs, reload."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert_no_horizontal_overflow(page, 412, "412x915 dashboard")

        initial_sessions = agent_exec(page, "get_state")["data"]["sessionCount"]
        ppl_before = [
            r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_ppl_gym"
        ][0]

        # Update Training Phase via preset chip & verify badge updates
        tap(page.get_by_text("Cut Phase", exact=False).first)
        time.sleep(0.3)
        tap(page.get_by_role("checkbox", name="Lean Bulk").first)
        time.sleep(0.3)
        assert "Lean Bulk" in page_semantics_text(page), "Training phase did not update to Lean Bulk"

        # Start Push Day
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )
        assert_no_horizontal_overflow(page, 412, "412x915 active workout")

        # Warm-Up Cardio timer: Start -> tick >= 2s -> Pause -> Edit cardio -> Distance & Notes -> Log
        tap(page.get_by_role("button", name="Start Warm-Up timer").first)
        time.sleep(2.2)
        tap(page.get_by_role("button", name="Pause Warm-Up timer").first)
        time.sleep(0.2)
        assert "00:00" not in page_semantics_text(page) or get_persisted_snapshot(page)["activeSession"]["warmupCardio"]["durationSeconds"] >= 2

        tap(page.get_by_role("button", name="Edit cardio").first)
        time.sleep(0.3)
        type_textbox(page, page.get_by_role("textbox", name="Distance (m)").first, "1200")
        type_textbox(page, page.get_by_role("textbox", name="Notes").first, "10% incline easy pace")
        tap(page.get_by_role("button", name="Log Warm-Up cardio complete").first)
        time.sleep(0.4)
        snap_cardio = get_persisted_snapshot(page)
        wc = snap_cardio["activeSession"]["warmupCardio"]
        assert wc["completed"] is True, f"Warm-up cardio not marked completed: {wc}"
        assert wc["distanceMeters"] == 1200.0, f"Cardio distance not saved: {wc}"
        assert wc["notes"] == "10% incline easy pace", f"Cardio notes not saved: {wc}"
        assert wc["durationSeconds"] >= 2, f"Cardio elapsed duration not preserved: {wc}"

        # Complete Set 1 of Barbell Bench Press -> verify Flighty 150s (02:30) Rest Timer starts!
        tap(page.get_by_role("checkbox", name="Complete set 1 of Barbell Bench Press").first)
        page.get_by_role("button", name="Add 15 seconds to rest timer").first.wait_for(
            state="attached", timeout=10000
        )
        txt_rest = page_semantics_text(page)
        assert any(t in txt_rest for t in ("02:30", "02:29", "02:28", "02:27")), (
            f"Expected 150s (~02:30) exercise-specific rest timer for Bench Press, got: {txt_rest[:300]}"
        )

        # Test Rest Timer controls: +15s, -15s, Pause, Dismiss
        tap(page.get_by_role("button", name="Add 15 seconds to rest timer").first)
        time.sleep(0.2)
        tap(page.get_by_role("button", name="Subtract 15 seconds from rest timer").first)
        time.sleep(0.2)
        tap(page.get_by_role("button", name="Pause rest timer").first)
        time.sleep(0.2)
        tap(page.get_by_role("button", name="Dismiss rest timer").first)
        time.sleep(0.3)
        assert page.get_by_role("button", name="Add 15 seconds to rest timer").count() == 0, (
            "Rest timer did not dismiss cleanly"
        )

        # Verify Set 1 (completed) stays immutable while One-Thumb ML Adjuster changes pending reps 6 -> 15 -> 5!
        snap_before_rep = get_persisted_snapshot(page)
        bench_before = snap_before_rep["activeSession"]["exercises"][0]
        set1_before = bench_before["sets"][0]
        set2_before = bench_before["sets"][1]
        assert set1_before["completed"] is True

        tap(page.get_by_role("button", name="Adjust set 2").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_text("15", exact=True).first)
        time.sleep(0.2)
        type_textbox(page, page.get_by_role("textbox", name="Set note").first, "Paused tempo")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.4)

        snap_15 = get_persisted_snapshot(page)
        bench_15 = snap_15["activeSession"]["exercises"][0]
        assert bench_15["sets"][0]["weightKg"] == set1_before["weightKg"], (
            "Completed Set 1 weight was mutated by desired-rep change!"
        )
        assert bench_15["sets"][0]["targetReps"] == set1_before["targetReps"], (
            "Completed Set 1 targetReps was mutated!"
        )
        assert bench_15["sets"][1]["weightKg"] < set2_before["weightKg"], (
            f"Expected Set 2 weight drop at 15 reps: {set2_before['weightKg']} -> {bench_15['sets'][1]['weightKg']}"
        )
        assert bench_15["sets"][1]["targetReps"] == 15
        assert bench_15["sets"][1].get("comment") == "Paused tempo"

        # Step back down to 5 reps & clear Set 2 note -> strict load increase
        tap(page.get_by_role("button", name="Adjust set 2").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_text("5", exact=True).first)
        type_textbox(page, page.get_by_role("textbox", name="Set note").first, "")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.4)
        snap_5 = get_persisted_snapshot(page)
        bench_5 = snap_5["activeSession"]["exercises"][0]
        assert bench_5["sets"][1]["weightKg"] > bench_15["sets"][1]["weightKg"], (
            f"Expected Set 2 weight increase at 5 reps: {bench_15['sets'][1]['weightKg']} -> {bench_5['sets'][1]['weightKg']}"
        )
        assert not bench_5["sets"][1].get("comment"), "Set note was not cleared"

        # Add Set on Bench Press
        sets_count_before = len(get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"])
        tap(page.get_by_text("Add Set", exact=True).first)
        time.sleep(0.3)
        assert len(get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]) == sets_count_before + 1

        # Busy Gym Equipment Taken Swap + 1-tap Restore (confirming routine template untouched)
        tap(page.get_by_role("button", name="Equipment taken? Swap").first)
        time.sleep(0.35)
        tap(
            page.locator(
                'flt-semantics[aria-label*="Compound ·"], flt-semantics[aria-label*="Same Muscle ·"], :text("Compound ·"), :text("Same Muscle ·")'
            ).first
        )
        time.sleep(0.45)
        swapped_slot = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert swapped_slot["exerciseId"] != "ex_barbell_bench_press"
        assert swapped_slot.get("swappedFromExerciseId") == "ex_barbell_bench_press"
        tap(page.locator('flt-semantics[aria-label="Restore"], :text-is("Restore")').first)
        time.sleep(0.45)
        restored_slot = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert restored_slot["exerciseId"] == "ex_barbell_bench_press"
        assert not restored_slot.get("swappedFromExerciseId")

        # Re-complete Set 1 after restore so we verify reload persistence of completed set
        tap(page.get_by_role("checkbox", name="Complete set 1 of Barbell Bench Press").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Dismiss rest timer").first)
        time.sleep(0.2)

        # Open YouTube Form Video sheet & verify canonical youtube-nocookie.com iframe + sandbox + cues + PR History
        tap(page.get_by_role("button", name="Watch form video for Barbell Bench Press").first)
        iframe = page.locator('iframe[src*="youtube-nocookie.com/embed/"]').first
        iframe.wait_for(state="attached", timeout=10000)
        src = iframe.get_attribute("src") or ""
        sandbox = iframe.get_attribute("sandbox") or ""
        assert src.startswith("https://www.youtube-nocookie.com/embed/"), f"Bad iframe src: {src}"
        assert "allow-scripts" in sandbox and "allow-same-origin" in sandbox, f"Weak sandbox: {sandbox}"
        sheet_txt = page_semantics_text(page)
        assert "Form Guide" in sheet_txt and "PR History" in sheet_txt, "Missing Form Guide / PR History"
        tap(page.get_by_role("button", name="Close form video").first)
        time.sleep(0.3)

        # Switch through all 5 tabs mid-workout and return to Workout -> active workout preserved!
        for tab_name in ("Routines", "Library", "Metrics", "Coach", "Workout"):
            tap(page.get_by_role("tab", name=tab_name).first)
            time.sleep(0.25)
            assert_no_horizontal_overflow(page, 412, f"412x915 tab {tab_name}")
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )

        # Scroll to bottom: Add a NEW exercise (Pull-Up) & test Post-Workout Cardio timer!
        scroll_down(page, 412, 915, steps=26, delta=600)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Add Exercise").first)
        time.sleep(0.4)
        type_textbox(page, page.get_by_role("textbox").first, "Pull-Up")
        time.sleep(0.3)
        tap(page.get_by_text("Pull-Up", exact=False).first)
        time.sleep(0.4)
        ex_ids = [e["exerciseId"] for e in get_persisted_snapshot(page)["activeSession"]["exercises"]]
        assert "ex_pull_up" in ex_ids, f"Pull-Up not added to active session: {ex_ids}"

        # Post-Workout Cardio: Start -> tick -> Edit cardio -> Reset Timer -> Log complete
        scroll_down(page, 412, 915, steps=14, delta=600)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Start Post-Workout timer").first)
        time.sleep(1.3)
        tap(page.get_by_role("button", name="Edit cardio").last)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Reset Timer").last)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Log Post-Workout cardio complete").first)
        time.sleep(0.4)
        assert get_persisted_snapshot(page)["activeSession"]["postCardio"]["completed"] is True

        # Reload mid-workout -> active workout, completed set, cardio & phase all persist!
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )
        mid_snap = get_persisted_snapshot(page)
        assert mid_snap["trainingPhase"] == "Lean Bulk"
        assert mid_snap["activeSession"]["warmupCardio"]["completed"] is True
        assert mid_snap["activeSession"]["postCardio"]["completed"] is True
        assert mid_snap["activeSession"]["exercises"][0]["sets"][0]["completed"] is True

        # Finish & Save workout -> verify routine template untouched, Next Workout advanced, & reload persisted!
        tap(page.get_by_role("button", name="Finish and save workout").first)
        page.get_by_role("button", name="Switch active routine").first.wait_for(
            state="attached", timeout=10000
        )
        time.sleep(0.35)
        ppl_after = [
            r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_ppl_gym"
        ][0]
        assert ppl_after == ppl_before, "Routine template was modified by active workout / swap!"
        page.get_by_role("button", name="Start workout Pull Day").first.wait_for(
            state="attached", timeout=10000
        )

        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert agent_exec(page, "get_state")["data"]["sessionCount"] == initial_sessions + 1

        # Start Pull Day and test Discard -> Keep Training -> Discard -> Discard
        tap(page.get_by_role("button", name="Start workout Pull Day").first)
        page.get_by_role("button", name="Discard workout").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("button", name="Discard workout").first)
        tap(page.get_by_role("button", name="Keep Training").first)
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )
        tap(page.get_by_role("button", name="Discard workout").first)
        tap(page.get_by_role("button", name="Discard").first)
        page.get_by_role("button", name="Switch active routine").first.wait_for(
            state="attached", timeout=10000
        )
        assert agent_exec(page, "get_state")["data"]["sessionCount"] == initial_sessions + 1
        assert_no_runtime_errors(errs, "active_workout_lifecycle")
    finally:
        ctx.close()


def test_workflow_agent_api_overrides_profile_qr_and_safety(browser, base_url):
    """End-to-end UAT of window.IronIQAgent: apply/revert live UI sync, proposals, ±25% guard, profile & InBody QR."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # 1. Discoverable schema
        schema = json.loads(page.evaluate("() => window.IronIQAgent.getSchema()"))
        tools = schema if isinstance(schema, list) else schema.get("data", {}).get("tools", [])
        tool_names = {t["name"] for t in tools}
        for required in (
            "get_state",
            "list_exercises",
            "get_prediction",
            "preview_rep_adjustment",
            "propose_adjustment",
            "apply_adjustment",
            "approve_proposal",
            "reject_proposal",
            "revert_audit_entry",
            "switch_routine",
            "get_profile",
            "update_profile",
            "get_physique_targets",
            "import_qr_measurement",
        ):
            assert required in tool_names, f"Missing tool {required} in schema: {tool_names}"

        # 2. Start Push Day so we can verify live UI sync for apply / propose / approve / revert
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )

        pred = agent_exec(page, "get_prediction", {"exerciseId": "ex_barbell_bench_press", "desiredReps": 6})
        assert pred["ok"] is True
        base_w = pred["data"]["recommendedWeightKg"]
        target_w = round((base_w * 1.12) / 2.5) * 2.5

        # Apply adjustment -> live UI shows Agent badge & updated weight
        ap = agent_exec(
            page,
            "apply_adjustment",
            {"exerciseId": "ex_barbell_bench_press", "weightKg": target_w, "reps": 6, "reason": "Strong bar speed"},
        )
        assert ap["ok"] is True, f"apply_adjustment failed: {ap}"
        audit_id = ap["data"]["auditEntry"]["id"]
        time.sleep(0.35)
        assert "Agent" in page_semantics_text(page), "Agent badge did not appear live in UI"
        assert get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["weightKg"] == target_w

        # Iterative ±25% ratchet attempt MUST be clamped to <= 1.25x true ML baseline!
        ratchet_w = round((target_w * 1.24) / 2.5) * 2.5
        ratchet = agent_exec(
            page,
            "apply_adjustment",
            {"exerciseId": "ex_barbell_bench_press", "weightKg": ratchet_w, "reps": 6},
        )
        assert ratchet["ok"] is True and ratchet.get("safetyClamped") is True, (
            f"Expected safetyClamped=True on iterative ratchet attempt: {ratchet}"
        )
        assert ratchet["data"]["weightKg"] <= base_w * 1.25 + 0.01, (
            f"Ratchet exceeded +25% of ML baseline ({base_w}): {ratchet['data']['weightKg']}"
        )
        rev_ratchet = agent_exec(page, "revert_audit_entry", {"auditId": ratchet["data"]["auditEntry"]["id"]})
        assert rev_ratchet["ok"] is True

        # Revert -> active workout set reverts live!
        rev = agent_exec(page, "revert_audit_entry", {"auditId": audit_id})
        assert rev["ok"] is True, f"revert_audit_entry failed: {rev}"
        time.sleep(0.35)
        assert get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["weightKg"] == base_w

        # Propose -> Approve -> Revert & Propose -> Reject
        prop = agent_exec(
            page,
            "propose_adjustment",
            {"exerciseId": "ex_barbell_bench_press", "weightKg": target_w, "reps": 6, "reason": "Proposal test"},
        )
        assert prop["ok"] is True
        prop_id = prop["data"]["auditEntry"]["id"]
        bad_rev = agent_exec(page, "revert_audit_entry", {"auditId": prop_id})
        assert bad_rev["ok"] is False, "Should not revert unapplied proposal"
        appr = agent_exec(page, "approve_proposal", {"auditId": prop_id})
        assert appr["ok"] is True
        time.sleep(0.3)
        assert get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["weightKg"] == target_w
        rev2 = agent_exec(page, "revert_audit_entry", {"auditId": prop_id})
        assert rev2["ok"] is True

        prop_rej = agent_exec(
            page,
            "propose_adjustment",
            {"exerciseId": "ex_barbell_bench_press", "weightKg": target_w, "reps": 6},
        )
        rej = agent_exec(page, "reject_proposal", {"auditId": prop_rej["data"]["auditEntry"]["id"]})
        assert rej["ok"] is True

        # 3. Profile & Adaptive Physique Goals (40yo Asian Male 175cm: Healthy vs Jacked)
        up_healthy = agent_exec(
            page,
            "update_profile",
            {"age": 40, "sex": "male", "ethnicity": "eastSoutheastAsian", "heightCm": 175, "goalPreset": "healthy"},
        )
        assert up_healthy["ok"] is True, f"update_profile healthy failed: {up_healthy}"
        t_healthy = agent_exec(page, "get_physique_targets")["data"]
        up_jacked = agent_exec(page, "update_profile", {"goalPreset": "jacked"})
        assert up_jacked["ok"] is True
        t_jacked = agent_exec(page, "get_physique_targets")["data"]
        assert t_jacked["targetSmmKg"] > t_healthy["targetSmmKg"]
        assert t_jacked["targetBodyFatPercent"] < t_healthy["targetBodyFatPercent"]
        assert t_healthy["healthyBmiRange"][1] <= 23.0

        # 4. InBody QR import (dryRun -> real log -> revert) + malicious QR rejection
        qr_raw = "INBODY|MODEL:InBody 570|WT:74.5|SMM:35.8|PBF:14.2|VFL:5"
        qr_dry = agent_exec(page, "import_qr_measurement", {"rawQr": qr_raw, "dryRun": True})
        assert qr_dry["ok"] is True
        metrics_before = len(agent_exec(page, "get_body_metrics")["data"]["entries"])
        qr_log = agent_exec(page, "import_qr_measurement", {"rawQr": qr_raw, "dryRun": False})
        assert qr_log["ok"] is True, f"QR log failed: {qr_log}"
        assert len(agent_exec(page, "get_body_metrics")["data"]["entries"]) == metrics_before + 1
        qr_audit_id = qr_log.get("auditId") or (qr_log.get("data", {}).get("auditEntry") or {}).get("id")
        assert qr_audit_id, f"Missing auditId in qr_log: {qr_log}"
        qr_rev = agent_exec(page, "revert_audit_entry", {"auditId": qr_audit_id})
        assert qr_rev["ok"] is True
        assert len(agent_exec(page, "get_body_metrics")["data"]["entries"]) == metrics_before

        bad_qr = agent_exec(page, "import_qr_measurement", {"rawQr": "javascript://inbody?wt=75&smm=35&pbf=15"})
        assert bad_qr["ok"] is False, f"Malicious javascript:// QR should be rejected: {bad_qr}"

        # 5. Adversarial / wrong-typed / prototype-pollution Agent calls return ok:false cleanly
        for cmd, payload in [
            ("apply_adjustment", {"exerciseId": 123, "weightKg": "80", "reps": "6"}),
            ("apply_adjustment", {"exerciseId": "ex_barbell_bench_press", "weightKg": 9999, "reps": 6}),
            ("get_state", {"constructor": "polluted"}),
            ("nonexistent_cmd", {}),
        ]:
            res = agent_exec(page, cmd, payload)
            assert res["ok"] is False, f"Adversarial call ({cmd}, {payload}) should fail cleanly: {res}"
        proto_res = agent_exec_json_str(page, "get_state", '{"__proto__":{"polluted":true}}')
        assert proto_res["ok"] is False, f"__proto__ JSON payload should be rejected: {proto_res}"

        assert_no_runtime_errors(errs, "agent_api_uat")
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        test_workflow_splash_dashboard_and_routine_switching,
        test_workflow_active_workout_ml_swap_timers_video_and_persistence,
        test_workflow_agent_api_overrides_profile_qr_and_safety,
    ]
    try:
        with sync_playwright() as p:
            browser = launch_browser(p)
            try:
                for fn in tests:
                    print(f"[RUN] {fn.__name__}...", flush=True)
                    fn(browser, base_url)
                    print(f"[PASS] {fn.__name__}", flush=True)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()
    print(f"ALL {len(tests)} MILESTONE 1 UAT WORKFLOW SUITES PASSED.")


if __name__ == "__main__":
    run_all()
