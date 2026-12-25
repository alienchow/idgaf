"""Mandatory UAT regression tests for Milestone 1 bugs updated for the final IDGAF UI.

Each test locks down a concrete user-facing bug discovered during Gate 2 UAT:
- REG-M1-01: Rep preset pills (5/8/10/12/15) in One-Thumb Adjuster must share a single compact horizontal row.
- REG-M1-02: Long custom Training Phase labels at 360x800 must truncate cleanly without evicting Routine Switcher.
- REG-M1-03: Unchecking a completed set then changing Desired Reps must update displayed & re-logged reps (no stale actualReps).
- REG-M1-04: Add Exercise sheet must prevent broken duplicate cards for already-active exercises & render empty search state.
- REG-M1-05: Null-block cardio defaults (Bro Split 8m warm-up) must match logged duration, and Skip->Log must clear 'Skipped' note.
- REG-M1-06: Deselecting RPE chip in Adjust Set must clear RPE, and invalid weight inputs must sanitize safely.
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
    dump_semantics,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    scroll_down,
    tap,
    type_textbox,
    wait_for_app_ready,
)


def reg_m1_01_rep_preset_pills_compact_horizontal(browser, base_url):
    """REG-M1-01: Rep preset pills (5/8/10/12/15) in One-Thumb Adjuster must share one compact horizontal row."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        page.get_by_role("button", name="Adjust set 1").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        time.sleep(0.3)

        pills = []
        for rep in (5, 8, 10, 12, 15):
            box = page.get_by_text(str(rep), exact=True).first.bounding_box()
            assert box is not None, f"Missing rep preset pill {rep}"
            pills.append((rep, box))
            assert box["height"] >= 40, f"Rep preset {rep} height < 40px: {box}"
            assert box["width"] < 120, (
                f"REG-M1-01: Rep preset {rep} expanded to full sheet width ({box['width']}px)!"
            )

        y_values = {round(b["y"]) for _, b in pills}
        assert len(y_values) == 1, (
            f"REG-M1-01: Rep preset pills did not share a single horizontal row: {pills}"
        )
        assert_no_runtime_errors(errs, "REG-M1-01")
    finally:
        ctx.close()


def reg_m1_02_long_training_phase_no_header_overflow(browser, base_url):
    """REG-M1-02: Long custom Training Phase at 360x800 must truncate cleanly without evicting Routine Switcher."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_text("Cut Phase", exact=False).first)
        page.get_by_role("button", name="Save Phase").first.wait_for(state="attached", timeout=10000)
        type_textbox(
            page,
            page.get_by_role("textbox", name="Custom Phase Name").first,
            "Ultra Long Custom Training Phase Name That Must Truncate Cleanly",
        )
        tap(page.get_by_role("button", name="Save Phase").first)
        time.sleep(0.45)

        assert_no_horizontal_overflow(page, 360, "REG-M1-02")

        switcher = page.get_by_role("button", name="Switch active routine").first
        assert switcher.count() == 1, "REG-M1-02: Routine switcher disappeared!"
        switch_box = switcher.bounding_box()
        assert switch_box is not None
        assert switch_box["x"] >= 0 and switch_box["x"] + switch_box["width"] <= 360 and switch_box["width"] >= 44, (
            f"REG-M1-02: Routine switcher evicted/clipped at 360px viewport: {switch_box}"
        )
        assert_no_runtime_errors(errs, "REG-M1-02")
    finally:
        ctx.close()


def reg_m1_03_uncheck_set_then_change_desired_reps_updates_reps(browser, base_url):
    """REG-M1-03: Checking then unchecking Set 1 and changing reps 6->15 must display & persist actualReps=15."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        cb1 = page.get_by_role("checkbox", name="Complete set 1 of Barbell Bench Press").first
        cb1.wait_for(state="attached", timeout=10000)

        # Check Set 1, then immediately uncheck Set 1
        tap(cb1)
        time.sleep(0.25)
        tap(cb1)
        time.sleep(0.25)

        # Change desired reps to 15 via One-Thumb Adjuster on Set 1
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_text("15", exact=True).first)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.4)

        adj1_el = page.get_by_role("button", name="Adjust set 1").first
        adj1_label = (adj1_el.get_attribute("aria-label") or adj1_el.inner_text() or "")
        assert "15 reps" in adj1_label or "× 15" in adj1_label, (
            f"REG-M1-03: Unchecked Set 1 still displays stale reps instead of 15: '{adj1_label}'"
        )

        # Re-check Set 1 and verify persisted actualReps is 15 (not stale 6!)
        tap(cb1)
        time.sleep(0.3)
        set1 = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]
        assert set1["actualReps"] == 15, (
            f"REG-M1-03: Re-checking Set 1 persisted stale actualReps={set1['actualReps']} instead of 15!"
        )
        assert_no_runtime_errors(errs, "REG-M1-03")
    finally:
        ctx.close()


def reg_m1_04_add_exercise_no_broken_duplicate_and_empty_search(browser, base_url):
    """REG-M1-04: Add Exercise must show empty state on zero search matches & never duplicate active exercises."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        page.get_by_role("button", name="Finish and save workout").first.wait_for(
            state="attached", timeout=10000
        )

        scroll_down(page, 412, 915, steps=24, delta=650)
        tap(page.get_by_role("button", name="Add Exercise").first)
        time.sleep(0.4)

        tb = page.get_by_role("textbox").first
        type_textbox(page, tb, "zzzz_no_such_exercise_999")
        time.sleep(0.3)
        empty_texts = page_semantics_text(page).lower()
        assert "no matching exercises" in empty_texts, (
            "REG-M1-04: Add Exercise search with 0 results rendered blank list without empty-state message!"
        )

        # Searching already-active Barbell Bench Press must show 'Added' & disable clicking
        type_textbox(page, tb, "Barbell Bench Press")
        time.sleep(0.3)
        all_sheet_text = page_semantics_text(page)
        assert "Barbell Bench Press" in all_sheet_text and "Added" in all_sheet_text, (
            "REG-M1-04: Expected already-active Barbell Bench Press to show 'Added' status"
        )
        sems_match = dump_semantics(page)
        enabled_exact_bench = [
            s
            for s in sems_match
            if s["rect"]["y"] > 120
            and s["role"] == "button"
            and s["disabled"] != "true"
            and (s["label"] or s["text"]).startswith("Barbell Bench Press")
        ]
        assert not enabled_exact_bench, (
            f"REG-M1-04: Already-active Barbell Bench Press is still clickable: {enabled_exact_bench}"
        )
        bench_logs = sum(
            1
            for e in get_persisted_snapshot(page)["activeSession"]["exercises"]
            if e["exerciseId"] == "ex_barbell_bench_press"
        )
        assert bench_logs == 1
        assert_no_runtime_errors(errs, "REG-M1-04")
    finally:
        ctx.close()


def reg_m1_05_cardio_null_block_target_and_skip_then_log(browser, base_url):
    """REG-M1-05: Bro Split null warm-up must log 08:00 (matching Target 8m) and Skip->Log must clear 'Skipped'."""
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
        time.sleep(0.25)
        tap(page.get_by_role("button", name="Log Warm-Up cardio complete").first)
        time.sleep(0.4)

        wc = get_persisted_snapshot(page)["activeSession"]["warmupCardio"]
        assert wc["completed"] is True
        assert wc["targetMinutes"] == 8 and wc["durationSeconds"] == 8 * 60, (
            f"REG-M1-05: Bro Split Warm-Up displayed 8 min but logged {wc['targetMinutes']}m / {wc['durationSeconds']}s!"
        )
        assert (wc.get("notes") or "") != "Skipped", (
            f"REG-M1-05: Logging Warm-Up cardio after Skip left stale notes='Skipped': {wc}"
        )
        assert_no_runtime_errors(errs, "REG-M1-05")
    finally:
        ctx.close()


def reg_m1_06_edit_set_rpe_clear_and_input_safety(browser, base_url):
    """REG-M1-06: Deselecting RPE chip in One-Thumb Adjuster clears RPE, and invalid weight sanitizes safely."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("button", name="Start workout Push Day").first)
        page.get_by_role("button", name="Adjust set 1").first.wait_for(state="attached", timeout=10000)

        # 1. Set RPE = 8.5, confirm
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("checkbox", name="8.5").first)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)
        assert get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]["rpe"] == 8.5

        # 2. Re-open, deselect RPE 8.5, confirm -> RPE must be cleared (None)
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("checkbox", name="8.5").first)
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)
        set1_after_clear = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]
        assert set1_after_clear.get("rpe") is None, (
            f"REG-M1-06: Deselecting RPE 8.5 chip did not clear RPE (stuck at {set1_after_clear.get('rpe')})!"
        )

        # 3. Adversarial weight (-50) must clamp safely to >= 0 without error
        tap(page.get_by_role("button", name="Adjust set 1").first)
        page.get_by_role("button", name="Confirm Set").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Weight").first, "-50")
        tap(page.get_by_role("button", name="Confirm Set").first)
        time.sleep(0.35)
        set1_san = get_persisted_snapshot(page)["activeSession"]["exercises"][0]["sets"][0]
        assert set1_san["weightKg"] >= 0 and set1_san["targetReps"] >= 1, (
            f"REG-M1-06: Invalid set input not sanitized: {set1_san}"
        )
        assert_no_runtime_errors(errs, "REG-M1-06")
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        reg_m1_01_rep_preset_pills_compact_horizontal,
        reg_m1_02_long_training_phase_no_header_overflow,
        reg_m1_03_uncheck_set_then_change_desired_reps_updates_reps,
        reg_m1_04_add_exercise_no_broken_duplicate_and_empty_search,
        reg_m1_05_cardio_null_block_target_and_skip_then_log,
        reg_m1_06_edit_set_rpe_clear_and_input_safety,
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
        print(f"\nMILESTONE 1 REGRESSION SUITE FAILED ({len(failures)}/{len(tests)}):")
        for name, msg in failures:
            print(f"  - {name}: {msg}")
        sys.exit(1)
    print(f"\nALL {len(tests)} MILESTONE 1 REGRESSION TESTS PASSED.")


if __name__ == "__main__":
    run_all()
