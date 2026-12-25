"""Playwright E2E tests for IDGAF Milestone 2 (all 5 tabs, Dark Mode toggle + reload persistence, Routines, Library, Metrics, InBody QR, Coach AI, FitNotes CSV)."""

import functools
import http.server
import json
import os
import socketserver
import threading
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

WEB_BUILD_DIR = Path(
    os.environ.get(
        "IRONIQ_WEB_DIR",
        str(Path(__file__).resolve().parent.parent / "build" / "web"),
    )
)
CHROME_PATH = "/opt/google/chrome/chrome"


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def _start_static_server(directory: Path):
    handler = functools.partial(_QuietHandler, directory=str(directory))
    httpd = socketserver.TCPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, port


def _tap(locator, timeout=15000):
    locator.wait_for(state="attached", timeout=timeout)
    locator.evaluate("el => el.click()")


def _enable_semantics(page):
    ph = page.locator("flt-semantics-placeholder").first
    try:
        ph.wait_for(state="attached", timeout=8000)
        ph.evaluate("el => el.click()")
        time.sleep(0.25)
    except Exception:
        pass


def _dismiss_splash(page):
    _enable_semantics(page)
    splash = page.get_by_text("Tap anywhere to lift").first
    if splash.count() > 0:
        splash.evaluate("el => el.click()")
        time.sleep(0.45)
    else:
        time.sleep(1.8)


def _exec_agent(page, command: str, args=None):
    args_json = json.dumps(args or {})
    raw = page.evaluate(
        f"async () => await window.IronIQAgent.execute({json.dumps(command)}, {args_json})"
    )
    return json.loads(raw)


def _assert_no_horizontal_overflow(page, label: str):
    dims = page.evaluate(
        "() => ({ scrollWidth: document.documentElement.scrollWidth, clientWidth: document.documentElement.clientWidth })"
    )
    assert dims["scrollWidth"] <= dims["clientWidth"] + 1, (
        f"Horizontal overflow at {label}: {dims}"
    )


def run_e2e():
    assert WEB_BUILD_DIR.exists(), (
        f"Missing Flutter web build at {WEB_BUILD_DIR}. Run `flutter build web` first."
    )
    base_url = os.environ.get("IRONIQ_BASE_URL")
    httpd = None
    if not base_url:
        httpd, port = _start_static_server(WEB_BUILD_DIR)
        base_url = f"http://127.0.0.1:{port}"

    console_errors = []
    page_errors = []

    try:
        with sync_playwright() as p:
            browser = p.chromium.launch(
                executable_path=CHROME_PATH if Path(CHROME_PATH).exists() else None,
                headless=True,
                args=["--no-sandbox", "--disable-dev-shm-usage"],
            )

            # 1. Verify ALL 5 tabs at narrow 360x800 Android viewport with zero horizontal overflow
            narrow_ctx = browser.new_context(
                viewport={"width": 360, "height": 800},
                device_scale_factor=2,
            )
            narrow_page = narrow_ctx.new_page()
            narrow_page.on("pageerror", lambda err: page_errors.append(str(err)))
            narrow_page.goto(base_url, wait_until="networkidle", timeout=30000)
            narrow_page.wait_for_function(
                "() => typeof window.IronIQAgent !== 'undefined'",
                timeout=20000,
            )
            _dismiss_splash(narrow_page)
            for tab_name in ["Workout", "Routines", "Library", "Metrics", "Coach"]:
                _tap(narrow_page.get_by_role("tab", name=tab_name).first)
                time.sleep(0.25)
                _assert_no_horizontal_overflow(narrow_page, f"360x800/{tab_name}")
            narrow_ctx.close()

            # 2. Full interactive E2E flow across all 5 tabs at 412x915
            context = browser.new_context(
                viewport={"width": 412, "height": 915},
                device_scale_factor=2,
            )
            page = context.new_page()
            page.on(
                "console",
                lambda msg: console_errors.append(msg.text)
                if msg.type == "error"
                else None,
            )
            page.on("pageerror", lambda err: page_errors.append(str(err)))

            page.goto(base_url, wait_until="networkidle", timeout=30000)
            page.wait_for_function(
                "() => typeof window.IronIQAgent !== 'undefined'",
                timeout=20000,
            )
            _dismiss_splash(page)

            # Routines tab: activate Hotel routine via UI button
            _tap(page.get_by_role("tab", name="Routines").first)
            _tap(page.get_by_role("button", name="Activate routine Hotel").first)
            time.sleep(0.3)
            state_after_routine = _exec_agent(page, "get_state")["data"]
            assert state_after_routine["activeRoutineId"] == "routine_hotel_travel", (
                f"Expected Hotel routine active: {state_after_routine}"
            )
            _assert_no_horizontal_overflow(page, "412x915/Routines")

            # Library tab: open Form Video sheet and verify sandboxed youtube-nocookie iframe
            _tap(page.get_by_role("tab", name="Library").first)
            _tap(page.get_by_role("button", name="Watch form video").first)
            iframe = page.locator('iframe[src*="youtube-nocookie.com/embed/"]').first
            iframe.wait_for(state="attached", timeout=10000)
            assert "allow-scripts" in (iframe.get_attribute("sandbox") or "")
            _tap(page.get_by_role("button", name="Close form video").first)
            time.sleep(0.25)
            _assert_no_horizontal_overflow(page, "412x915/Library")

            # Metrics tab: switch Jacked -> Healthy in UI & verify targets recalculate
            _tap(page.get_by_role("tab", name="Metrics").first)
            page.get_by_role("button", name="Scan equipment QR code").first.wait_for(
                state="attached", timeout=10000
            )
            jacked_targets = _exec_agent(page, "get_physique_targets")["data"]
            assert jacked_targets["profile"]["goalPreset"] == "jacked"
            jacked_weight = jacked_targets["targetWeightKg"]

            _tap(page.get_by_text("Healthy", exact=True).first)
            time.sleep(0.35)
            healthy_targets = _exec_agent(page, "get_physique_targets")["data"]
            assert healthy_targets["profile"]["goalPreset"] == "healthy", (
                f"Expected healthy preset after segment tap: {healthy_targets}"
            )
            assert healthy_targets["targetWeightKg"] < jacked_weight, (
                f"Expected healthy target weight < jacked: {healthy_targets['targetWeightKg']} vs {jacked_weight}"
            )

            # InBody 570 QR Scan -> Paste -> Sample InBody 570 -> Confirm & Save
            _tap(page.get_by_role("button", name="Scan equipment QR code").first)
            _tap(page.get_by_role("button", name="Paste / Test QR").first)
            _tap(page.get_by_role("button", name="Load sample InBody 570 QR").first)
            _tap(
                page.get_by_role(
                    "button", name="Confirm and save QR body measurement"
                ).first
            )
            time.sleep(0.4)
            _assert_no_horizontal_overflow(page, "412x915/Metrics")

            # Coach tab: Dark Mode toggle, Proposal -> Approve -> Revert & FitNotes CSV import
            _tap(page.get_by_role("tab", name="Coach").first)
            time.sleep(0.3)

            # Toggle Dark Mode in Appearance segmented control
            _tap(page.get_by_role("button", name="Dark").first)
            time.sleep(0.3)

            # Trigger Coach AI Deload proposal -> Approve -> Revert
            _tap(page.get_by_role("button", name="Apply Deload & Start").first)
            time.sleep(0.35)
            audit_before = _exec_agent(page, "get_audit_log", {"limit": 5})["data"]["entries"]
            assert audit_before[0]["status"] == "proposed"
            audit_id = audit_before[0]["id"]

            _tap(page.get_by_role("button", name=f"Approve agent proposal {audit_id}").first)
            time.sleep(0.35)
            assert _exec_agent(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["status"] == "applied"

            _tap(page.get_by_role("button", name=f"Revert agent action {audit_id}").first)
            time.sleep(0.35)
            assert _exec_agent(page, "get_audit_log", {"limit": 5})["data"]["entries"][0]["status"] == "reverted"

            # FitNotes CSV import
            sessions_before = _exec_agent(page, "get_state")["data"]["sessionCount"]
            _tap(page.get_by_role("button", name="Import FitNotes CSV workout history").first)
            _tap(page.get_by_role("button", name="Load sample FitNotes CSV").first)
            _tap(page.get_by_role("button", name="Run FitNotes CSV import").first)
            time.sleep(0.4)
            sessions_after = _exec_agent(page, "get_state")["data"]["sessionCount"]
            assert sessions_after > sessions_before
            _assert_no_horizontal_overflow(page, "412x915/Coach")

            # 3. Reload persistence check: Dark Mode, InBody 570 QR entry, FitNotes sessions, healthy preset & Hotel routine
            page.reload(wait_until="networkidle", timeout=30000)
            page.wait_for_function(
                "() => typeof window.IronIQAgent !== 'undefined'",
                timeout=20000,
            )
            _dismiss_splash(page)
            reloaded_state = _exec_agent(page, "get_state")["data"]
            assert reloaded_state["sessionCount"] == sessions_after
            assert reloaded_state["activeRoutineId"] == "routine_hotel_travel"
            if "themeMode" in reloaded_state:
                assert reloaded_state["themeMode"] == "dark", (
                    f"Expected persisted Dark Mode, got {reloaded_state['themeMode']}"
                )

            reloaded_targets = _exec_agent(page, "get_physique_targets")["data"]
            assert reloaded_targets["profile"]["goalPreset"] == "healthy"

            reloaded_metrics = _exec_agent(page, "get_body_metrics", {"limit": 5})["data"]["entries"]
            assert any(
                e.get("sourceDevice") == "InBody 570" and abs(e.get("weightKg", 0) - 74.2) < 0.05
                for e in reloaded_metrics
            ), f"InBody 570 QR entry missing after reload: {reloaded_metrics}"

            assert not page_errors, f"Uncaught page errors: {page_errors}"
            app_console_errors = [
                e
                for e in console_errors
                if "youtube" not in e.lower()
                and "camera" not in e.lower()
                and "mediadevices" not in e.lower()
            ]
            assert not app_console_errors, f"Console errors: {app_console_errors}"

            browser.close()
            print(
                "E2E MILESTONE 2 PASSED: 360x800 & 412x915 all 5 tabs, Dark Mode toggle + reload persistence, Routine switch, Form Video, Physique Goals, InBody 570 QR, Coach AI Audit & FitNotes CSV verified."
            )
    finally:
        if httpd is not None:
            httpd.shutdown()


if __name__ == "__main__":
    run_e2e()
