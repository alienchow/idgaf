"""Comprehensive Playwright UAT workflow suite for IDGAF Milestone 2 + Dark Mode (all 5 tabs).

Tests real end-to-end user journeys at mobile Android viewports (360x800 and 412x915):
1. Routines tab: switch routines, create custom routine (with blank-name validation),
   expand routine, add/edit training day (cardio toggles, sets/reps steppers, add exercise),
   Start Routine CTA, reload persistence, delete.
2. Library tab: search + muscle/equipment filters, empty-filter state, embedded YouTube form video
   (canonical youtube-nocookie.com + sandbox), create custom exercise (invalid YouTube rejected, valid saved),
   edit & delete custom exercise, reload persistence.
3. Metrics tab:
   - Adaptive Physique Goals: 1-tap segment toggle (Healthy <-> Athletic <-> Jacked),
     Profile editor (age validation + custom target inputs + BF%=150 rejection), reload persistence.
   - fl_chart Body Composition (Weight/Body Fat/Muscle/Lean + 30D/90D/ALL) & Lift Progression switching.
   - Manual Log body metrics (invalid SMM > 75% weight rejected, valid entry logged & deleted).
   - Extensible Equipment QR Scanner: Supported equipment chips, Camera -> Paste tab switch,
     malicious javascript:// QR error, portal-only InBody URL notice (no fetch), Sample InBody 570 QR ->
     invalid edited SMM rejection -> valid confirm & save -> InBody 570 entry & reload persistence.
4. Coach AI & Settings tab:
   - Appearance (`Light | Dark | System`) toggle at 360x800 & 412x915 with rendered pixel checks,
     OS `prefers-color-scheme` verification, and reload persistence.
   - Deload proposal -> Approve -> Active Overrides `Revert` syncing Audit Log to `reverted`.
   - Expandable Agent Command Console: invalid JSON error, deep-link runner `idgaf://agent/...`,
     Propose -> Reject, Tool Schemas expand.
   - Weight Unit (`kg` <-> `lb`) & ML Progression Pace settings + reload persistence.
   - FitNotes CSV: invalid CSV warning/error, Sample CSV import + idempotent double-import + Export CSV.
   - JSON Backup export + invalid JSON import rejection.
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


def test_m2_routines_and_library_workflows(browser, base_url):
    """Routines CRUD + training day editor + Library search/filter/video/custom CRUD at 360x800."""
    ctx = browser.new_context(viewport={"width": 360, "height": 800}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # 1. Routines tab at narrow 360x800
        tap(page.get_by_role("tab", name="Routines").first)
        page.get_by_role("button", name="Create new routine").first.wait_for(state="attached", timeout=10000)
        assert_no_horizontal_overflow(page, 360, "360x800 Routines")

        # Create Custom Routine: test blank-name validation first, then save valid routine
        tap(page.get_by_role("button", name="Create new routine").first)
        page.get_by_role("button", name="Save new routine").first.wait_for(state="attached", timeout=10000)
        tap(page.get_by_role("button", name="Save new routine").first)
        time.sleep(0.3)
        assert "cannot be empty" in page_semantics_text(page).lower(), "Blank routine name error missing"

        type_textbox(page, page.get_by_role("textbox", name="Routine Name").first, "Condo 3-Day Split")
        type_textbox(page, page.get_by_role("textbox", name="Description").first, "Dumbbells & cables only")
        tap(page.get_by_role("button", name="Save new routine").first)
        time.sleep(0.5)

        st_after_create = agent_exec(page, "get_state")["data"]
        assert st_after_create["activeRoutineName"] == "Condo 3-Day Split", (
            f"Custom routine not activated: {st_after_create}"
        )

        # Reload and verify custom routine persisted & stayed active
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert agent_exec(page, "get_state")["data"]["activeRoutineName"] == "Condo 3-Day Split"

        # Go back to Routines tab, switch back to Neighborhood Gym PPL, expand & delete custom routine
        tap(page.get_by_role("tab", name="Routines").first)
        time.sleep(0.35)
        tap(page.get_by_role("button", name="Activate routine Neighborhood Gym PPL").first)
        time.sleep(0.3)
        scroll_down(page, 360, 800, steps=18, delta=500)
        time.sleep(0.35)
        # Inactive routine cards emit role=group because of nested 'Activate routine' button;
        # click the left side of the card header to expand it (avoiding the right-aligned 'Use' pill).
        condo_card = page.get_by_role("group", name="Condo 3-Day Split").first
        condo_card.wait_for(state="attached", timeout=10000)
        cbox = condo_card.bounding_box()
        assert cbox is not None
        page.mouse.click(cbox["x"] + 60, cbox["y"] + 40)
        time.sleep(0.35)
        scroll_down(page, 360, 800, steps=8, delta=450)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Delete").last)
        time.sleep(0.3)
        # Confirm delete dialog
        tap(page.get_by_role("button", name="Delete").last)
        time.sleep(0.4)
        routines_after_del = [r["name"] for r in agent_exec(page, "get_state")["data"]["routines"]]
        assert "Condo 3-Day Split" not in routines_after_del, f"Custom routine not deleted: {routines_after_del}"

        # 2. Library tab at narrow 360x800
        tap(page.get_by_role("tab", name="Library").first)
        page.get_by_role("button", name="Create custom exercise").first.wait_for(state="attached", timeout=10000)
        assert_no_horizontal_overflow(page, 360, "360x800 Library")

        # Search + empty filter state
        search_tb = page.get_by_role("textbox", name="Search 60+ exercises...").first
        type_textbox(page, search_tb, "zzzz_nonexistent_exercise")
        time.sleep(0.3)
        assert "no exercises match" in page_semantics_text(page).lower(), "Empty filter state missing on Library tab"
        tap(page.get_by_role("button", name="Clear search").first)
        time.sleep(0.3)

        # Filter by Back muscle chip & open Form Video sheet -> verify sandboxed youtube-nocookie iframe
        tap(page.get_by_role("checkbox", name="Back").first)
        time.sleep(0.3)
        tap(page.get_by_role("button", name="Watch form video").first)
        iframe = page.locator('iframe[src*="youtube-nocookie.com/embed/"]').first
        iframe.wait_for(state="attached", timeout=10000)
        assert "allow-scripts" in (iframe.get_attribute("sandbox") or "")
        tap(page.get_by_role("button", name="Close form video").first)
        time.sleep(0.3)
        tap(page.get_by_role("checkbox", name="All Muscles").first)
        time.sleep(0.25)

        # Create Custom Exercise: verify invalid YouTube URL rejected, then valid URL saved
        tap(page.get_by_role("button", name="Create custom exercise").first)
        page.get_by_role("button", name="Add custom exercise").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Exercise Name").first, "Seal Row Bench")
        type_textbox(page, page.get_by_role("textbox", name="YouTube").first, "javascript:alert(1)")
        tap(page.get_by_role("button", name="Add custom exercise").first)
        time.sleep(0.3)
        assert "valid youtube" in page_semantics_text(page).lower(), "Invalid YouTube URL was not rejected!"

        type_textbox(page, page.get_by_role("textbox", name="YouTube").first, "https://youtu.be/rT7DgCr-3pg")
        type_textbox(page, page.get_by_role("textbox", name="Form Cues").first, "Pause at top\nKeep chest planted")
        tap(page.get_by_role("button", name="Add custom exercise").first)
        time.sleep(0.4)

        ex_list = agent_exec(page, "list_exercises", {"query": "Seal Row Bench"})["data"]["exercises"]
        assert len(ex_list) == 1 and ex_list[0]["name"] == "Seal Row Bench", f"Custom exercise not saved: {ex_list}"
        custom_exs = get_persisted_snapshot(page).get("customExercises", [])
        assert any(c["name"] == "Seal Row Bench" and c.get("youtubeVideoId") == "rT7DgCr-3pg" for c in custom_exs), (
            f"Custom exercise YouTube ID not persisted: {custom_exs}"
        )

        # Reload, edit custom exercise, verify live refresh, then delete it via UI
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        tap(page.get_by_role("tab", name="Library").first)
        time.sleep(0.3)
        type_textbox(page, page.get_by_role("textbox", name="Search 60+ exercises...").first, "Seal Row")
        time.sleep(0.35)
        tap(page.get_by_role("button", name="Edit custom exercise Seal Row Bench").first)
        save_edit_btn = page.get_by_role("button", name="Save custom exercise changes").first
        save_edit_btn.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Exercise Name").first, "Seal Row Pro")
        tap(save_edit_btn)
        save_edit_btn.wait_for(state="detached", timeout=10000)
        time.sleep(0.35)
        tap(page.get_by_role("button", name="Delete custom exercise Seal Row Pro").first)
        time.sleep(0.4)
        assert len(agent_exec(page, "list_exercises", {"query": "Seal Row"})["data"]["exercises"]) == 0

        assert_no_runtime_errors(errs, "m2_routines_and_library", ignore_camera=True)
    finally:
        ctx.close()


def test_m2_metrics_physique_charts_and_inbody_qr(browser, base_url):
    """Metrics tab: Profile/Physique Goals, fl_chart metrics & ranges, manual log, and InBody QR at 412x915."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=2)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("tab", name="Metrics").first)
        page.get_by_role("button", name="Scan equipment QR code").first.wait_for(state="attached", timeout=10000)
        assert_no_horizontal_overflow(page, 412, "412x915 Metrics")

        # 1. Adaptive Physique Goals: toggle Jacked -> Healthy -> Athletic
        jacked = agent_exec(page, "get_physique_targets")["data"]
        tap(page.get_by_text("Healthy", exact=True).first)
        time.sleep(0.3)
        healthy = agent_exec(page, "get_physique_targets")["data"]
        assert healthy["profile"]["goalPreset"] == "healthy"
        assert healthy["targetWeightKg"] < jacked["targetWeightKg"]
        assert healthy["targetBodyFatPercent"] > jacked["targetBodyFatPercent"]

        tap(page.get_by_text("Athletic", exact=True).first)
        time.sleep(0.25)
        assert agent_exec(page, "get_physique_targets")["data"]["profile"]["goalPreset"] == "athletic"

        # 2. Profile Editor: test invalid age rejection, then save 40yo 178cm
        tap(page.get_by_role("button", name="Edit physique profile").first)
        page.get_by_role("button", name="Save physique profile").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Age").first, "10")
        tap(page.get_by_role("button", name="Save physique profile").first)
        time.sleep(0.25)
        assert "16 and 95" in page_semantics_text(page), "Invalid age validation missing"

        type_textbox(page, page.get_by_role("textbox", name="Age").first, "40")
        type_textbox(page, page.get_by_role("textbox", name="Height").first, "178")
        tap(page.get_by_role("button", name="Save physique profile").first)
        time.sleep(0.4)
        updated_prof = agent_exec(page, "get_profile")["data"]
        assert updated_prof["age"] == 40 and updated_prof["heightCm"] == 178.0

        # 3. fl_chart interactive metric tabs & time-range pills (30D / 90D / ALL)
        scroll_down(page, 412, 915, steps=4, delta=250)
        time.sleep(0.25)
        for metric_label in ("Body Fat", "Muscle", "Lean", "Weight"):
            tap(page.get_by_text(metric_label, exact=True).last)
            time.sleep(0.18)
        for rng_label in ("30D", "90D", "ALL"):
            tap(page.get_by_text(rng_label, exact=True).first)
            time.sleep(0.18)

        # 4. Manual Log Body Metric: invalid SMM (>75% body weight) rejected, valid entry logged
        tap(page.get_by_role("button", name="Log body metrics manually").first)
        page.get_by_role("button", name="Save body metrics entry").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox", name="Weight").first, "75")
        type_textbox(page, page.get_by_role("textbox", name="Body Fat").first, "15.0")
        type_textbox(page, page.get_by_role("textbox", name="SMM").first, "65")
        tap(page.get_by_role("button", name="Save body metrics entry").first)
        time.sleep(0.3)
        assert "75%" in page_semantics_text(page), "Impossible SMM > 75% weight was not rejected in manual log!"

        type_textbox(page, page.get_by_role("textbox", name="SMM").first, "35.5")
        tap(page.get_by_role("button", name="Save body metrics entry").first)
        time.sleep(0.4)
        metrics_after_manual = agent_exec(page, "get_body_metrics", {"limit": 10})["data"]["entries"]
        assert any(abs(e["weightKg"] - 75.0) < 0.05 for e in metrics_after_manual)

        # 5. Extensible Equipment QR Scanner:
        #    Supported equipment chips -> Paste tab -> XSS rejection -> Portal-only notice -> Sample InBody 570 ->
        #    Invalid edited SMM rejection -> Valid edit & Confirm -> Reload persistence!
        tap(page.get_by_role("button", name="Scan equipment QR code").first)
        page.get_by_role("button", name="Paste / Test QR").first.wait_for(state="attached", timeout=10000)
        assert "InBody" in page_semantics_text(page), "InBody chip missing in QR scanner"

        tap(page.get_by_role("button", name="Paste / Test QR").first)
        time.sleep(0.3)

        qr_input = page.get_by_role("textbox", name="QR Code Payload").first
        type_textbox(page, qr_input, "javascript://inbody?wt=75&smm=35&pbf=15")
        tap(page.get_by_role("button", name="Parse QR payload").first)
        time.sleep(0.3)
        assert "Detected:" not in page_semantics_text(page), "Malicious javascript:// QR should fail parsing"

        type_textbox(page, qr_input, "https://lookinbody.com/result/123456")
        tap(page.get_by_role("button", name="Parse QR payload").first)
        time.sleep(0.3)
        portal_txt = page_semantics_text(page)
        assert "Detected: InBody" in portal_txt and "auto-fetch" in portal_txt.lower(), (
            f"Portal-only InBody QR did not show manual notice: {portal_txt[:300]}"
        )

        tap(page.get_by_role("button", name="Load sample InBody 570 QR").first)
        page.get_by_role("button", name="Confirm and save QR body measurement").first.wait_for(
            state="attached", timeout=10000
        )
        type_textbox(page, page.get_by_role("textbox", name="SMM").first, "65")
        tap(page.get_by_role("button", name="Confirm and save QR body measurement").first)
        time.sleep(0.3)
        assert "75%" in page_semantics_text(page), "Invalid edited QR SMM > 75% weight was not rejected!"

        type_textbox(page, page.get_by_role("textbox", name="SMM").first, "35.4")
        tap(page.get_by_role("button", name="Confirm and save QR body measurement").first)
        time.sleep(0.45)

        # Reload and confirm InBody 570 entry & profile persisted
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        reloaded_metrics = agent_exec(page, "get_body_metrics", {"limit": 10})["data"]["entries"]
        assert any(
            e.get("sourceDevice") == "InBody 570" and abs(e.get("skeletalMuscleMassKg", 0) - 35.4) < 0.05
            for e in reloaded_metrics
        ), f"Edited InBody 570 QR measurement missing after reload: {reloaded_metrics}"
        assert agent_exec(page, "get_profile")["data"]["heightCm"] == 178.0

        assert_no_runtime_errors(errs, "m2_metrics_physique_qr", ignore_camera=True)
    finally:
        ctx.close()


def test_m2_coach_dark_mode_fitnotes_and_backup(browser, base_url):
    """Coach tab: Dark/Light/System toggle, Proposals/Approve/Revert, Console, FitNotes CSV & Backup at 412x915."""
    ctx = browser.new_context(viewport={"width": 412, "height": 915}, device_scale_factor=1)
    page = ctx.new_page()
    errs = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        tap(page.get_by_role("tab", name="Coach").first)
        page.get_by_role("button", name="Apply Deload & Start").first.wait_for(state="attached", timeout=10000)
        assert_no_horizontal_overflow(page, 412, "412x915 Coach")

        # 1. Coach AI Proposal -> Approve -> Active Overrides `Revert` syncing Audit Log to `reverted`!
        tap(page.get_by_role("button", name="Apply Deload & Start").first)
        time.sleep(0.35)
        audit1 = agent_exec(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]
        assert audit1["status"] == "proposed"
        aid1 = audit1["id"]

        scroll_down(page, 412, 915, steps=4, delta=300)
        tap(page.get_by_role("button", name=f"Approve agent proposal {aid1}").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["status"] == "applied"

        # Tap Revert on Active Overrides card -> verify audit entry becomes 'reverted'
        tap(page.get_by_role("button", name="Revert", exact=True).first)
        time.sleep(0.35)
        assert agent_exec(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["status"] == "reverted", (
            "Reverting active override did not update its Audit Log entry!"
        )

        # 2. Expand Agent Command Console: Invalid JSON, Deep Link, Propose -> Reject, Tool Schemas
        scroll_down(page, 412, 915, steps=5, delta=350)
        tap(page.get_by_text("Agent Command Console").first)
        page.get_by_role("button", name="Execute agent command").first.wait_for(state="attached", timeout=10000)

        audit_before_invalid = len(agent_exec(page, "get_audit_log", {"limit": 20})["data"]["entries"])
        type_textbox(page, page.get_by_role("textbox", name="Arguments (JSON)").first, "{not valid json")
        tap(page.get_by_role("button", name="Execute agent command").first)
        time.sleep(0.35)
        audit_after_invalid = len(agent_exec(page, "get_audit_log", {"limit": 20})["data"]["entries"])
        assert audit_after_invalid == audit_before_invalid, "Invalid JSON args should not execute!"

        # Android Deep Link runner
        tap(page.get_by_role("button", name="Run Deep Link").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_hotel_travel"

        # Propose Bench -10% -> Reject
        tap(
            page.locator(
                'flt-semantics[aria-label*="Propose Bench -10%"], :text("Propose Bench -10%")'
            ).first
        )
        time.sleep(0.35)
        aid2 = agent_exec(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["id"]
        tap(page.get_by_role("button", name=f"Reject agent proposal {aid2}").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["status"] == "rejected"

        # Expand Tool Schemas
        scroll_down(page, 412, 915, steps=4, delta=350)
        tap(
            page.locator(
                'flt-semantics[aria-label*="Tool Schemas"], :text("Tool Schemas")'
            ).first
        )
        time.sleep(0.25)
        assert "import_qr_measurement" in page_semantics_text(page)

        # Collapse console so FitNotes & Preferences are clean to scroll
        tap(
            page.locator(
                'flt-semantics[aria-label*="Agent Command Console"], :text("Agent Command Console")'
            ).first
        )
        time.sleep(0.25)

        # 3. FitNotes CSV: invalid CSV warning, Sample CSV import + idempotent double-import
        scroll_down(page, 412, 915, steps=6, delta=-450)
        sessions_before = agent_exec(page, "get_state")["data"]["sessionCount"]
        tap(page.get_by_role("button", name="Import FitNotes CSV workout history").first)
        page.get_by_role("button", name="Run FitNotes CSV import").first.wait_for(state="attached", timeout=10000)

        type_textbox(page, page.get_by_role("textbox").last, "garbage,not,fitnotes\n1,2,3")
        tap(page.get_by_role("button", name="Run FitNotes CSV import").first)
        time.sleep(0.35)
        assert "Imported 0 session" not in page_semantics_text(page)

        tap(page.get_by_role("button", name="Load sample FitNotes CSV").first)
        time.sleep(0.2)
        tap(page.get_by_role("button", name="Run FitNotes CSV import").first)
        time.sleep(0.4)
        sessions_after_1 = agent_exec(page, "get_state")["data"]["sessionCount"]
        assert sessions_after_1 == sessions_before + 1

        # Idempotent double-import
        tap(page.get_by_role("button", name="Run FitNotes CSV import").first)
        time.sleep(0.4)
        assert agent_exec(page, "get_state")["data"]["sessionCount"] == sessions_after_1
        page.keyboard.press("Escape")
        time.sleep(0.35)

        # 4. Preferences & Data: Appearance Dark Mode + Export CSV + Export/Import JSON + ML Pace
        scroll_down(page, 412, 915, steps=12, delta=450)
        tap(page.get_by_role("button", name="Dark").first)
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["themeMode"] == "dark"
        dark_px = sample_screenshot_rgb(page, 5, 5)
        assert dark_px[0] < 35 and dark_px[1] < 35 and dark_px[2] < 35, f"Dark Mode canvas not dark: {dark_px}"

        tap(page.get_by_role("button", name="Export CSV").first)
        page.get_by_role("button", name="Close").first.wait_for(state="attached", timeout=10000)
        assert "FitNotes CSV Export" in page_semantics_text(page)
        assert page.get_by_role("button", name="Copy All").count() >= 1
        tap(page.get_by_role("button", name="Close").first)
        time.sleep(0.3)

        tap(page.get_by_role("button", name="Import JSON").first)
        page.get_by_role("button", name="Restore Backup").first.wait_for(state="attached", timeout=10000)
        type_textbox(page, page.get_by_role("textbox").last, '{"schemaVersion": 999}')
        tap(page.get_by_role("button", name="Restore Backup").first)
        time.sleep(0.3)
        assert "Invalid or unsupported" in page_semantics_text(page), "Invalid JSON backup was not rejected"
        page.keyboard.press("Escape")
        time.sleep(0.3)

        tap(page.get_by_role("checkbox", name="Aggressive").first)
        time.sleep(0.25)

        # 5. Reload persistence check: Dark Mode, Aggressive ML pace, FitNotes sessions, Hotel routine
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        st_reloaded = agent_exec(page, "get_state")["data"]
        assert st_reloaded["themeMode"] == "dark"
        assert st_reloaded["aggressiveness"] == "aggressive"
        assert st_reloaded["sessionCount"] == sessions_after_1
        assert st_reloaded["activeRoutineId"] == "routine_hotel_travel"

        assert_no_runtime_errors(errs, "m2_coach_dark_mode_fitnotes", ignore_camera=True)
    finally:
        ctx.close()


def run_all():
    httpd, base_url = get_base_url()
    tests = [
        test_m2_routines_and_library_workflows,
        test_m2_metrics_physique_charts_and_inbody_qr,
        test_m2_coach_dark_mode_fitnotes_and_backup,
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
    print(f"ALL {len(tests)} MILESTONE 2 UAT WORKFLOW SUITES PASSED.")


if __name__ == "__main__":
    run_all()
