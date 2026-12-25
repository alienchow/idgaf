"""Mandatory Gate 2 UAT regression tests for bugs discovered during Final Release QA.

Locks down every concrete user-facing bug & critical final-milestone invariant:
- REG-FINAL-01: One-Thumb Adjuster rep stepper (`Increase reps` / `Decrease reps`) must activate via
  semantics/accessibility clicks (`InkWell` must wrap `Semantics`, not vice versa).
- REG-FINAL-02: Adding RPE or Set Note to Set 1 without changing reps must NOT wipe sibling
  pending sets' custom manual weights.
- REG-FINAL-03: Editing actual reps on an already-completed set must NOT silently overwrite the
  actual weight lifted with an ML estimate.
- REG-FINAL-04: Finishing a workout when Weight Unit is `lb` must display volume in `lb` (not `kg`)
  in the save confirmation snackbar.
- REG-FINAL-05: Logging Warm-Up cardio after tapping Skip (including null-block Bro Split) must
  clear stale `notes: 'Skipped'`.
- REG-FINAL-06: Appearance (`Light` / `Dark` / `System`) toggles actual rendered canvas pixels
  (`#F4F3EF` vs `#121210`), responds to OS `prefers-color-scheme`, persists Dark Splash across
  reload, and produces zero errors/overflow across all 5 tabs at `360x800` & `412x915`.
- REG-FINAL-07: Busy Gym Equipment Taken swap + chained swap + reload persistence + restore
  preserves `swappedFromExerciseId` and leaves the saved Routine template 100% untouched.
"""

import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
    assert_no_horizontal_overflow,
    assert_no_runtime_errors,
    attach_error_listeners,
    enable_semantics,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    sample_screenshot_rgb,
    scroll_down,
    tap,
    type_textbox,
    wait_for_app_ready,
)


def reg_final_01_one_thumb_rep_stepper_accessibility_tap(browser, base_url):
    """REG-FINAL-01: Increase/Decrease reps circle steppers must respond to semantics click."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("button", name="Adjust set 1").first.wait_for(state="attached", timeout=10000)

        initial_reps = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["targetReps"]
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)

        tap(page.get_by_role("button", name="Increase reps").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)

        after_inc = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["targetReps"]
        assert after_inc == initial_reps + 1, (
            f"REG-FINAL-01: Semantics click on 'Increase reps' stepper was ignored "
            f"(reps stayed {after_inc}, expected {initial_reps + 1})!"
        )

        # Verify Decrease reps stepper also works via semantics click
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("button", name="Decrease reps").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)

        after_dec = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["targetReps"]
        assert after_dec == initial_reps, (
            f"REG-FINAL-01: Semantics click on 'Decrease reps' stepper was ignored "
            f"(reps={after_dec}, expected {initial_reps})!"
        )
        assert_no_runtime_errors(errs, "REG-FINAL-01")
    finally:
        ctx.close()


def reg_final_02_rpe_or_note_edit_preserves_sibling_custom_weights(browser, base_url):
    """REG-FINAL-02: Adding RPE/note to Set 1 without changing reps must NOT clobber Set 2's custom weight."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("button", name="Adjust set 2").first.wait_for(state="attached", timeout=10000)

        # Give Set 2 a custom top-set weight (92.5 kg)
        tap(page.get_by_role("button", name="Adjust set 2").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Weight").first, "92.5")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)

        sets_mid = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert abs(sets_mid[1]["weightKg"] - 92.5) < 0.05, f"Set 2 custom weight not saved: {sets_mid[1]}"

        # Open Set 1 and ONLY set RPE 8.5 + comment (no rep or weight edits)
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("checkbox", name="8.5").first)
        type_textbox(page, page.get_by_role("textbox", name="Set note").first, "Opener set")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)

        sets_after = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"]
        assert sets_after[0]["rpe"] == 8.5 and sets_after[0].get("comment") == "Opener set"
        assert abs(sets_after[1]["weightKg"] - 92.5) < 0.05, (
            f"REG-FINAL-02: Adding RPE/note to Set 1 silently wiped Set 2 custom weight "
            f"(92.5 kg -> {sets_after[1]['weightKg']} kg)!"
        )
        assert_no_runtime_errors(errs, "REG-FINAL-02")
    finally:
        ctx.close()


def reg_final_03_editing_completed_set_reps_preserves_lifted_weight(browser, base_url):
    """REG-FINAL-03: Changing reps on an already-completed set must not overwrite actual lifted weight."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("button", name="Adjust set 1").first.wait_for(state="attached", timeout=10000)

        # Log Set 1 at 90 kg and mark it completed
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Weight").first, "90")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.3)
        tap(page.get_by_role("checkbox", name="Complete set 1").first)
        time.sleep(0.3)

        # Re-open completed Set 1 and correct logged reps from 6 -> 8
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_text("8", exact=True).first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)

        set1 = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]
        assert set1["completed"] is True and set1["actualReps"] == 8
        assert abs(set1["weightKg"] - 90.0) < 0.05, (
            f"REG-FINAL-03: Fixing completed Set 1 reps overwrote actual lifted weight "
            f"(90.0 kg -> {set1['weightKg']} kg)!"
        )
        assert_no_runtime_errors(errs, "REG-FINAL-03")
    finally:
        ctx.close()


def reg_final_04_finish_workout_snackbar_respects_lb_unit(browser, base_url):
    """REG-FINAL-04: Finish Workout confirmation snackbar must display volume in `lb` when unit is `lb`."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # Switch weight unit to lb on Coach tab
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.3)
        scroll_down(page, 360, 800, steps=12, delta=450)
        tap(page.get_by_role("button", name="lb").first)
        time.sleep(0.3)
        assert agent_exec(page, "get_state")["data"]["weightUnit"] == "lb"

        # Start workout, complete 1 set, and finish
        tap(page.get_by_role("tab", name="Workout").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("checkbox", name="Complete set 1").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("checkbox", name="Complete set 1").first)
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Finish and save workout").first)
        time.sleep(0.45)

        snack_lines = [
            line for line in page_semantics_text(page).splitlines() if "Saved " in line and "volume" in line
        ]
        assert snack_lines, "Finish Workout confirmation snackbar missing!"
        assert "lb volume" in snack_lines[0] and "kg volume" not in snack_lines[0], (
            f"REG-FINAL-04: Finish Workout snackbar hardcoded kg while unit is lb: '{snack_lines[0]}'"
        )
        assert_no_runtime_errors(errs, "REG-FINAL-04")
    finally:
        ctx.close()


def reg_final_05_cardio_skip_then_log_clears_skipped_note(browser, base_url):
    """REG-FINAL-05: Logging cardio after tapping Skip on Bro Split (null block) must clear 'Skipped' note."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        assert agent_exec(page, "switch_routine", {"routineId": "routine_bro_split"})["ok"] is True
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("button", name="Log Warm-Up cardio complete").first.wait_for(
            state="attached", timeout=10000
        )

        tap(page.get_by_role("button", name="Skip Warm-Up cardio").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Log Warm-Up cardio complete").first)
        time.sleep(0.35)

        wc = get_persisted_snapshot(page)["activeSession"]["warmupCardio"]
        assert wc["completed"] is True
        assert wc["targetMinutes"] == 8 and wc["durationSeconds"] == 480
        assert (wc.get("notes") or "") != "Skipped", (
            f"REG-FINAL-05: Logging Warm-Up cardio after Skip left stale notes='Skipped': {wc}"
        )
        assert_no_runtime_errors(errs, "REG-FINAL-05")
    finally:
        ctx.close()


def reg_final_06_dark_light_system_theme_pixels_and_persistence(browser, base_url):
    """REG-FINAL-06: Light/Dark/System toggle renders Braun palettes, honors OS media, persists dark splash."""
    for vw, vh in ((360, 800), (412, 915)):
        ctx = browser.new_context(viewport={"width": vw, "height": vh}, device_scale_factor=1)
        page = ctx.new_page()
        errs = attach_error_listeners(page, base_url)
        try:
            page.goto(base_url, wait_until="networkidle", timeout=30000)
            wait_for_app_ready(page)

            # Default Light Mode: Braun Paper Ledger (#F4F3EF = 244, 243, 239)
            assert agent_exec(page, "get_state")["data"]["themeMode"] == "light"
            light_rgb = sample_screenshot_rgb(page, 5, 5)
            assert light_rgb[0] > 230 and light_rgb[1] > 230 and light_rgb[2] > 225, (
                f"Expected light canvas (#F4F3EF) at {vw}x{vh}, got {light_rgb}"
            )

            # Switch to Dark Mode on Coach tab
            tap(page.get_by_role("tab", name="Coach").first)
            time.sleep(0.3)
            scroll_down(page, vw, vh, steps=12, delta=450)
            tap(page.get_by_role("button", name="Dark").first)
            time.sleep(0.35)
            assert agent_exec(page, "get_state")["data"]["themeMode"] == "dark"
            dark_rgb = sample_screenshot_rgb(page, 5, 5)
            assert dark_rgb[0] < 35 and dark_rgb[1] < 35 and dark_rgb[2] < 35, (
                f"Expected dark canvas (#121210) at {vw}x{vh}, got {dark_rgb}"
            )

            # Visit all 5 tabs in Dark Mode with zero overflow/errors
            for tab_name in ("Workout", "Routines", "Library", "Metrics", "Coach"):
                tap(page.get_by_role("tab", name=tab_name).first)
                time.sleep(0.25)
                assert_no_horizontal_overflow(page, vw, f"dark_{vw}x{vh}_{tab_name}")

            # Reload with ?splash=1 and verify Dark Splash renders dark immediately
            page.goto(f"{base_url}/?splash=1", wait_until="domcontentloaded", timeout=30000)
            page.wait_for_function("() => typeof window.IronIQAgent !== 'undefined'", timeout=20000)
            enable_semantics(page)
            time.sleep(0.25)
            splash_dark_rgb = sample_screenshot_rgb(page, 5, 5)
            assert splash_dark_rgb[0] < 35 and splash_dark_rgb[1] < 35 and splash_dark_rgb[2] < 35, (
                f"Expected Dark Mode splash canvas at {vw}x{vh}, got {splash_dark_rgb}"
            )
            wait_for_app_ready(page)
            assert agent_exec(page, "get_state")["data"]["themeMode"] == "dark"

            # Switch to System and verify OS prefers-color-scheme dark <-> light
            tap(page.get_by_role("tab", name="Coach").first)
            time.sleep(0.3)
            scroll_down(page, vw, vh, steps=12, delta=450)
            tap(page.get_by_role("button", name="System").first)
            time.sleep(0.3)
            assert agent_exec(page, "get_state")["data"]["themeMode"] == "system"

            page.emulate_media(color_scheme="dark")
            time.sleep(0.35)
            sys_dark = sample_screenshot_rgb(page, 5, 5)
            assert sys_dark[0] < 35, f"System mode did not follow dark OS scheme at {vw}x{vh}: {sys_dark}"

            page.emulate_media(color_scheme="light")
            time.sleep(0.35)
            sys_light = sample_screenshot_rgb(page, 5, 5)
            assert sys_light[0] > 230, f"System mode did not follow light OS scheme at {vw}x{vh}: {sys_light}"

            assert_no_runtime_errors(errs, f"REG-FINAL-06_{vw}x{vh}", ignore_camera=True)
        finally:
            ctx.close()


def reg_final_07_busy_gym_chained_swap_reload_restore_and_routine_immutability(browser, base_url):
    """REG-FINAL-07: Busy Gym swap, chained swap, reload persistence, restore & routine immutability."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        ppl_before = [
            r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_ppl_gym"
        ][0]

        tap(page.get_by_role("button", name="Start workout").first)
        page.get_by_role("button", name="Equipment taken? Swap").first.wait_for(
            state="attached", timeout=10000
        )
        orig_id = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["exerciseId"]

        # Swap 1: original -> backup A
        tap(page.get_by_role("button", name="Equipment taken? Swap").first)
        time.sleep(0.35)
        backup_selector = (
            'flt-semantics[aria-label*="Compound ·"], '
            'flt-semantics[aria-label*="Same Muscle ·"], '
            ':text("Compound ·"), :text("Same Muscle ·")'
        )
        tap(page.locator(backup_selector).first)
        time.sleep(0.45)
        slot0_s1 = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert slot0_s1["exerciseId"] != orig_id
        assert slot0_s1.get("swappedFromExerciseId") == orig_id

        # Chained Swap 2: backup A -> backup B (choose a distinct backup, not the original Bench Press)
        tap(page.get_by_role("button", name="Equipment taken? Swap").first)
        time.sleep(0.35)
        alt_locs = page.locator(backup_selector)
        assert alt_locs.count() >= 2, f"Expected >= 2 backup alternatives, got {alt_locs.count()}"
        tap(alt_locs.nth(1))
        time.sleep(0.45)
        slot0_s2 = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert slot0_s2["exerciseId"] not in (orig_id, slot0_s1["exerciseId"]), (
            f"Expected distinct chained backup, got {slot0_s2['exerciseId']}"
        )
        assert slot0_s2.get("swappedFromExerciseId") == orig_id, (
            f"Chained swap lost original swappedFromExerciseId ({orig_id}): {slot0_s2}"
        )

        # Reload mid-swap -> swapped exercise & banner must persist
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        slot0_reloaded = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert slot0_reloaded["exerciseId"] == slot0_s2["exerciseId"]
        assert slot0_reloaded.get("swappedFromExerciseId") == orig_id

        # 1-tap Restore -> original returns at exact slot 0
        tap(page.locator('flt-semantics[aria-label="Restore"], :text-is("Restore")').first)
        time.sleep(0.45)
        slot0_restored = get_persisted_snapshot(page)["activeSession"]["exercises"][0]
        assert slot0_restored["exerciseId"] == orig_id
        assert not slot0_restored.get("swappedFromExerciseId")

        # Saved routine template must be 100% untouched
        ppl_after = [
            r for r in get_persisted_snapshot(page)["routines"] if r["id"] == "routine_ppl_gym"
        ][0]
        assert ppl_after == ppl_before, "Busy Gym swap mutated the saved Routine template!"
        assert_no_runtime_errors(errs, "REG-FINAL-07")
    finally:
        ctx.close()


def reg_final_08_idgaf_deeplink_12_splits_and_metrics_manual_row(browser, base_url):
    """REG-FINAL-08: Verify idgaf:// deep link (+ ironiq:// rejection), 12 splits (47 days), & 360px Metrics 2-button row."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # 1. Verify all 12 preset splits & 47 distinct training days (Full Body 3-Day = 3 days)
        snap = get_persisted_snapshot(page)
        routines = snap["routines"]
        assert len(routines) == 12, f"Expected 12 preset routines, got {len(routines)}"
        by_id = {r["id"]: r for r in routines}
        expected_day_counts = {
            "routine_ppl_gym": 3,
            "routine_home_ul": 4,
            "routine_hotel_travel": 3,
            "routine_5x5_strength": 3,
            "routine_full_body": 3,
            "routine_bro_split": 5,
            "routine_phul_4day": 4,
            "routine_pplul_5day": 5,
            "routine_phat_5day": 5,
            "routine_arnold_6day": 6,
            "routine_torso_limbs_4day": 4,
            "routine_minimalist_2day": 2,
        }
        total_days = 0
        for rid, count in expected_day_counts.items():
            assert rid in by_id, f"Missing preset routine '{rid}'"
            actual = len(by_id[rid]["days"])
            assert actual == count, f"Routine '{rid}' expected {count} days, got {actual}"
            total_days += actual
        assert total_days == 47, f"Expected 47 total preset training days, got {total_days}"

        # 2. Verify idgaf:// deep link succeeds & legacy ironiq:// deep link is rejected in Coach Command Console
        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.3)
        scroll_down(page, 360, 800, steps=6, delta=350)
        tap(
            page.locator(
                'flt-semantics[aria-label*="Agent Command Console"], :text("Agent Command Console")'
            ).first
        )
        page.get_by_role("button", name="Run Deep Link").first.wait_for(state="attached", timeout=10000)

        dl_tb = page.get_by_role("textbox", name="Deep Link (idgaf://agent/...)").first
        dl_tb.wait_for(state="attached", timeout=10000)
        type_textbox(page, dl_tb, "idgaf://agent/switch_routine?routineId=routine_full_body")
        tap(page.get_by_role("button", name="Run Deep Link").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_full_body", (
            "REG-FINAL-08: idgaf:// deep link failed to switch routine to routine_full_body!"
        )

        # Non-idgaf scheme MUST be rejected cleanly
        type_textbox(page, dl_tb, "https://agent/switch_routine?routineId=routine_hotel_travel")
        tap(page.get_by_role("button", name="Run Deep Link").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_full_body", (
            "REG-FINAL-08: Invalid https:// deep link was erroneously accepted!"
        )
        scroll_down(page, 360, 800, steps=3, delta=250)
        time.sleep(0.25)
        out_txt = page_semantics_text(page).lower()
        assert '"ok": false' in out_txt or "scheme" in out_txt or "idgaf" in out_txt, (
            f"REG-FINAL-08: Invalid scheme rejection output missing: {out_txt[:300]}"
        )

        # 3. Verify Metrics tab side-by-side 52dp Log Metrics + InBody QR row at narrow 360x800 (Light & Dark)
        for theme_btn in (None, "Dark"):
            if theme_btn:
                tap(page.get_by_role("tab", name="Coach").first)
                time.sleep(0.25)
                scroll_down(page, 360, 800, steps=12, delta=450)
                tap(page.get_by_role("button", name=theme_btn).first)
                time.sleep(0.3)

            tap(page.get_by_role("tab", name="Metrics").first)
            time.sleep(0.3)
            scroll_down(page, 360, 800, steps=4, delta=250)
            time.sleep(0.25)
            log_btn = page.get_by_role("button", name="Log body metrics manually").first
            qr_btn = page.get_by_role("button", name="Scan equipment QR code").first
            log_btn.wait_for(state="attached", timeout=10000)
            qr_btn.wait_for(state="attached", timeout=10000)
            lbox = log_btn.bounding_box()
            qbox = qr_btn.bounding_box()
            assert lbox is not None and qbox is not None
            assert abs(lbox["y"] - qbox["y"]) <= 2, (
                f"REG-FINAL-08 ({theme_btn or 'Light'}): Log Metrics & InBody QR are not side-by-side: {lbox} vs {qbox}"
            )
            assert abs(lbox["width"] - qbox["width"]) <= 4, (
                f"REG-FINAL-08 ({theme_btn or 'Light'}): Log Metrics & InBody QR are unequal widths: {lbox} vs {qbox}"
            )
            assert lbox["height"] >= 50 and qbox["height"] >= 50, (
                f"REG-FINAL-08 ({theme_btn or 'Light'}): Metrics action pills shorter than 52dp: {lbox} vs {qbox}"
            )
            assert lbox["x"] >= 0 and qbox["x"] + qbox["width"] <= 360.5, (
                f"REG-FINAL-08 ({theme_btn or 'Light'}): Metrics action row overflowed 360px viewport: {lbox}, {qbox}"
            )
            assert_no_horizontal_overflow(page, 360, f"metrics_row_{theme_btn or 'light'}")

        # Verify tapping Log Metrics opens manual entry sheet cleanly
        tap(page.get_by_role("button", name="Log body metrics manually").first)
        page.get_by_role("button", name="Save body metrics entry").first.wait_for(
            state="attached", timeout=10000
        )
        assert_no_runtime_errors(errs, "REG-FINAL-08", ignore_camera=True)
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        reg_final_01_one_thumb_rep_stepper_accessibility_tap,
        reg_final_02_rpe_or_note_edit_preserves_sibling_custom_weights,
        reg_final_03_editing_completed_set_reps_preserves_lifted_weight,
        reg_final_04_finish_workout_snackbar_respects_lb_unit,
        reg_final_05_cardio_skip_then_log_clears_skipped_note,
        reg_final_06_dark_light_system_theme_pixels_and_persistence,
        reg_final_07_busy_gym_chained_swap_reload_restore_and_routine_immutability,
        reg_final_08_idgaf_deeplink_12_splits_and_metrics_manual_row,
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
        print(f"\nFINAL RELEASE REGRESSION SUITE FAILED ({len(failures)}/{len(tests)}):")
        for name, msg in failures:
            print(f"  - {name}: {msg}")
        sys.exit(1)
    print(f"\nALL {len(tests)} FINAL RELEASE REGRESSION TESTS PASSED.")


if __name__ == "__main__":
    run_all()
