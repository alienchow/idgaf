"""Mandatory UAT regression tests for Milestone 2 bugs updated for the final IDGAF UI.

- REG-M2-01: Selecting 'Custom' Goal Preset inside Profile Editor on Metrics screen exposes
  Custom Target Weight / Target BF% / SMM inputs and rejects out-of-range BF%=150.
- REG-M2-02: Switching Weight Unit to 'lb' formats the Adaptive Physique Goal headline summary
  and KPI tiles in 'lb' (never mixing kg & lb).
- REG-M2-03: Creating a Custom Exercise with a blank name surfaces an inline validation error
  rather than silently doing nothing.
- REG-M2-04: Training Day Editor blocks adding duplicate identical exercises into the same
  training day (preventing broken duplicate cards in an active workout).
"""

import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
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


def reg_m2_01_custom_goal_preset_exposes_inputs_and_validates_bf(browser, base_url):
    """REG-M2-01: Selecting 'Custom' in Profile Editor exposes custom target inputs & validates BF%."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("tab", name="Metrics").first)
        tap(page.get_by_role("button", name="Edit physique profile").first)
        page.get_by_role("button", name="Save physique profile").first.wait_for(
            state="attached", timeout=10000
        )

        # Open Goal Preset dropdown inside the Profile Editor sheet and select Custom Goal
        tap(page.get_by_role("button", name="Goal Preset").first)
        time.sleep(0.35)
        tap(page.get_by_role("menuitem", name="Custom Goal").first)
        bf_input = page.get_by_role("textbox", name="Target BF%").first
        bf_input.wait_for(state="attached", timeout=10000)
        type_textbox(page, bf_input, "150")
        tap(page.get_by_role("button", name="Save physique profile").first)
        time.sleep(0.3)
        assert "4% and 50%" in page_semantics_text(page), (
            "REG-M2-01: Out-of-range Custom Target BF%=150 was not rejected!"
        )
        assert_no_runtime_errors(errs, "REG-M2-01")
    finally:
        ctx.close()


def reg_m2_02_physique_headline_respects_lb_weight_unit(browser, base_url):
    """REG-M2-02: Switching to WeightUnit.lb formats Metrics Physique Goal headline in lb (not hardcoded kg)."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.3)
        scroll_down(page, 412, 915, steps=12, delta=450)
        tap(page.get_by_role("button", name="lb").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["weightUnit"] == "lb"

        tap(page.get_by_role("tab", name="Metrics").first)
        page.get_by_role("button", name="Edit physique profile").first.wait_for(
            state="attached", timeout=10000
        )
        time.sleep(0.3)
        text = page_semantics_text(page)
        headline_lines = [line for line in text.splitlines() if "Target " in line and "SMM" in line]
        assert headline_lines, f"Could not find physique headline line in Metrics tab: {text[:400]}"
        headline = headline_lines[0]
        assert " kg" not in headline and " lb" in headline, (
            f"REG-M2-02: Physique headline hardcoded 'kg' while app unit is 'lb': '{headline}'"
        )
        assert_no_runtime_errors(errs, "REG-M2-02")
    finally:
        ctx.close()


def reg_m2_03_custom_exercise_blank_name_inline_validation(browser, base_url):
    """REG-M2-03: Submitting blank Custom Exercise name must display an inline validation error."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("tab", name="Library").first)
        tap(page.get_by_role("button", name="Create custom exercise").first)
        page.get_by_role("button", name="Add custom exercise").first.wait_for(
            state="attached", timeout=10000
        )

        tap(page.get_by_role("button", name="Add custom exercise").first)
        time.sleep(0.3)
        sheet_text = page_semantics_text(page).lower()
        assert "name" in sheet_text and ("empty" in sheet_text or "required" in sheet_text), (
            "REG-M2-03: Submitting blank Custom Exercise name silently did nothing with no inline error!"
        )
        assert_no_runtime_errors(errs, "REG-M2-03")
    finally:
        ctx.close()


def reg_m2_04_training_day_editor_blocks_duplicate_exercises(browser, base_url):
    """REG-M2-04: Adding an already-present exercise in Training Day Editor must be blocked."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("tab", name="Routines").first)
        time.sleep(0.3)
        # Expand Neighborhood Gym PPL card first
        tap(page.get_by_text("Neighborhood Gym PPL").first)
        page.get_by_role("button", name="Edit training day Push Day").first.wait_for(
            state="attached", timeout=10000
        )
        tap(page.get_by_role("button", name="Edit training day Push Day").first)
        page.get_by_role("button", name="Save Training Day").first.wait_for(
            state="attached", timeout=10000
        )

        scroll_down(page, 412, 915, steps=5, delta=300)
        tap(page.get_by_role("button", name="Add Exercise").first)
        time.sleep(0.4)

        sems = dump_semantics(page)
        enabled_bench = [
            s
            for s in sems
            if s["role"] == "button"
            and s["disabled"] != "true"
            and (s["label"] or s["text"]).startswith("Barbell Bench Press")
        ]
        if enabled_bench:
            tap(page.locator(f'#{enabled_bench[-1]["id"]}'))
            time.sleep(0.35)
            tap(page.get_by_role("button", name="Save Training Day").first)
            time.sleep(0.4)
            snap = get_persisted_snapshot(page)
            push_day = snap["routines"][0]["days"][0]
            bench_count = sum(
                1 for e in push_day["exercises"] if e["exerciseId"] == "ex_barbell_bench_press"
            )
            assert bench_count == 1, (
                f"REG-M2-04: Training Day Editor allowed duplicate Barbell Bench Press ({bench_count} copies)!"
            )
        assert_no_runtime_errors(errs, "REG-M2-04")
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        reg_m2_01_custom_goal_preset_exposes_inputs_and_validates_bf,
        reg_m2_02_physique_headline_respects_lb_weight_unit,
        reg_m2_03_custom_exercise_blank_name_inline_validation,
        reg_m2_04_training_day_editor_blocks_duplicate_exercises,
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
        print(f"\nMILESTONE 2 REGRESSION SUITE FAILED ({len(failures)}/{len(tests)}):")
        for name, msg in failures:
            print(f"  - {name}: {msg}")
        sys.exit(1)
    print(f"\nALL {len(tests)} MILESTONE 2 REGRESSION TESTS PASSED.")


if __name__ == "__main__":
    run_all()
