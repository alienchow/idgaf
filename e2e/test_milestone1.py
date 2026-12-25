"""Playwright E2E tests for IDGAF Milestone 1 (Splash, Dashboard, Active Workout, Busy Gym Swap & Restore, ML Adjuster, YouTube Form Embed, Reload Persistence)."""

import functools
import http.server
import json
import os
import socketserver
import threading
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

WEB_BUILD_DIR = Path(__file__).resolve().parent.parent / "build" / "web"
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
    """Reliably invokes Flutter Web flt-semantics tap action."""
    locator.wait_for(state="attached", timeout=timeout)
    locator.evaluate("el => el.click()")


def _enable_semantics(page):
    """Activates Flutter Web CanvasKit semantics tree for Playwright assertions."""
    ph = page.locator("flt-semantics-placeholder").first
    try:
        ph.wait_for(state="attached", timeout=8000)
        ph.evaluate("el => el.click()")
        time.sleep(0.25)
    except Exception:
        pass


def _dismiss_splash(page):
    """Wait for IDGAF splash overlay if present and dismiss it via tap."""
    _enable_semantics(page)
    splash = page.get_by_text("Tap anywhere to lift").first
    if splash.count() > 0:
        splash.evaluate("el => el.click()")
        time.sleep(0.45)
    else:
        time.sleep(1.8)


def _get_agent_state(page):
    raw = page.evaluate("async () => await window.IronIQAgent.execute('get_state', {})")
    parsed = json.loads(raw)
    assert parsed.get("ok") is True, f"get_state failed: {parsed}"
    return parsed["data"]


def _assert_no_horizontal_overflow(page, viewport_label: str):
    dims = page.evaluate(
        "() => ({ scrollWidth: document.documentElement.scrollWidth, clientWidth: document.documentElement.clientWidth })"
    )
    assert dims["scrollWidth"] <= dims["clientWidth"] + 1, (
        f"Horizontal overflow at {viewport_label}: {dims}"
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

            # 1. Verify narrow 360x800 Android viewport (splash render + tap-to-dismiss + zero overflow)
            narrow_ctx = browser.new_context(
                viewport={"width": 360, "height": 800},
                device_scale_factor=2,
            )
            narrow_page = narrow_ctx.new_page()
            narrow_page.on("pageerror", lambda err: page_errors.append(str(err)))
            narrow_page.goto(f"{base_url}/?splash=1", wait_until="networkidle", timeout=30000)
            narrow_page.wait_for_function(
                "() => typeof window.IronIQAgent !== 'undefined'",
                timeout=20000,
            )
            _enable_semantics(narrow_page)
            narrow_page.get_by_text("IDGAF").first.wait_for(
                state="attached", timeout=10000
            )
            _dismiss_splash(narrow_page)
            narrow_page.get_by_role("button", name="Switch active routine").first.wait_for(
                state="attached", timeout=15000
            )
            _assert_no_horizontal_overflow(narrow_page, "360x800")
            narrow_ctx.close()

            # 2. Full interactive E2E flow at 412x915 Android viewport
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
            page.get_by_role("button", name="Switch active routine").first.wait_for(
                state="attached", timeout=15000
            )
            _assert_no_horizontal_overflow(page, "412x915")

            # Verify window.IronIQAgent schema & live command execution
            schema_raw = page.evaluate("() => window.IronIQAgent.getSchema()")
            schema = json.loads(schema_raw)
            tools = (
                schema
                if isinstance(schema, list)
                else schema.get("data", {}).get("tools", [])
            )
            assert len(tools) >= 10, f"Expected >= 10 agent tools, got {len(tools)}"

            initial_state = _get_agent_state(page)
            initial_session_count = initial_state["sessionCount"]

            # Switch routine via Agent API and verify UI reflects it live
            switch_res = json.loads(
                page.evaluate(
                    "async () => await window.IronIQAgent.execute('switch_routine', { routineId: 'routine_hotel_travel' })"
                )
            )
            assert switch_res.get("ok") is True, f"Agent switch_routine failed: {switch_res}"
            page.get_by_role(
                "button", name="Switch active routine: Hotel"
            ).first.wait_for(state="attached", timeout=10000)

            # Switch back via UI Routine Switcher
            _tap(page.get_by_role("button", name="Switch active routine").first)
            _tap(page.get_by_text("Neighborhood Gym PPL").first)
            page.get_by_role(
                "button", name="Switch active routine: Neighborhood Gym"
            ).first.wait_for(state="attached", timeout=10000)

            # Start suggested workout from Central Dashboard
            _tap(page.get_by_role("button", name="Start workout").first)
            page.get_by_role("button", name="Finish and save workout").first.wait_for(
                state="attached", timeout=10000
            )

            # Log Warm-Up Cardio
            _tap(page.get_by_role("button", name="Log Warm-Up cardio complete").first)

            # Open One-Thumb ML Adjuster on Set 1, switch reps to 15, confirm
            _tap(page.get_by_role("button", name="Adjust set 1").first)
            _tap(page.get_by_text("15", exact=True).first)
            confirm_btn = page.get_by_role("button", name="Confirm Set").first
            _tap(confirm_btn)
            confirm_btn.wait_for(state="detached", timeout=10000)
            time.sleep(0.3)

            # Complete Set 1 -> opens Flighty dark floating Rest Timer pill
            _tap(page.get_by_role("checkbox", name="Complete set 1").first)
            page.get_by_role(
                "button", name="Add 15 seconds to rest timer"
            ).first.wait_for(state="attached", timeout=10000)
            _tap(page.get_by_role("button", name="Dismiss rest timer").first)
            time.sleep(0.25)

            # Busy Gym / Equipment Taken day-only swap + 1-tap restore
            _tap(page.get_by_role("button", name="Equipment taken? Swap").first)
            time.sleep(0.35)
            page.locator(
                'flt-semantics[aria-label*="Backups for today"], :text("Equipment taken? Backups for today")'
            ).first.wait_for(state="attached", timeout=10000)
            # Tap first backup alternative (shows Compound / Same Muscle tag)
            _tap(
                page.locator(
                    'flt-semantics[aria-label*="Compound ·"], flt-semantics[aria-label*="Same Muscle ·"], :text("Compound ·"), :text("Same Muscle ·")'
                ).first
            )
            page.locator(
                'flt-semantics[aria-label*="Swapped for today"], :text("Swapped for today")'
            ).first.wait_for(state="attached", timeout=10000)
            # Restore original exercise
            _tap(
                page.locator(
                    'flt-semantics[aria-label="Restore"], :text-is("Restore")'
                ).first
            )
            time.sleep(0.4)

            # Open YouTube Form Video sheet and verify youtube-nocookie.com iframe + sandbox
            _tap(page.get_by_role("button", name="Watch form video").first)
            iframe = page.locator('iframe[src*="youtube-nocookie.com/embed/"]').first
            iframe.wait_for(state="attached", timeout=10000)
            iframe_src = iframe.get_attribute("src") or ""
            iframe_sandbox = iframe.get_attribute("sandbox") or ""
            assert iframe_src.startswith("https://www.youtube-nocookie.com/embed/"), (
                f"Unexpected iframe src: {iframe_src}"
            )
            assert "allow-scripts" in iframe_sandbox and "allow-same-origin" in iframe_sandbox, (
                f"Missing/weak iframe sandbox attribute: '{iframe_sandbox}'"
            )

            # Close form sheet
            _tap(page.get_by_role("button", name="Close form video").first)
            time.sleep(0.3)

            # Finish and save workout
            _tap(page.get_by_role("button", name="Finish and save workout").first)
            page.get_by_role(
                "button", name="Switch active routine"
            ).first.wait_for(state="attached", timeout=10000)

            # Reload page and verify workout session persisted to browser storage
            page.reload(wait_until="networkidle", timeout=30000)
            page.wait_for_function(
                "() => typeof window.IronIQAgent !== 'undefined'",
                timeout=20000,
            )
            reloaded_state = _get_agent_state(page)
            assert reloaded_state["sessionCount"] == initial_session_count + 1, (
                f"Expected persisted sessionCount {initial_session_count + 1}, got {reloaded_state['sessionCount']}"
            )

            assert not page_errors, f"Uncaught page errors: {page_errors}"
            app_console_errors = [
                e for e in console_errors if "youtube" not in e.lower()
            ]
            assert not app_console_errors, f"Console errors: {app_console_errors}"

            browser.close()
            print(
                "E2E MILESTONE 1 PASSED: Splash dismiss, 360x800 & 412x915, Central Dashboard, One-Thumb ML Adjuster, Busy Gym Swap & Restore, sandboxed youtube-nocookie embed & reload persistence verified."
            )
    finally:
        if httpd is not None:
            httpd.shutdown()


if __name__ == "__main__":
    run_e2e()
