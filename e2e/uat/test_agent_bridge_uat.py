"""Gate 2 Live Playwright + Bombadil UAT Suite for Universal Copy-Paste Agent Bridge & 3-Surface IA.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-AB-01 (`390x844` & `360x800`, Light & Dark):
  - Launch on raised center-bulge `Workout` tab (index 2) with exact left-to-right ordering
    (`Routines` < `Library` < `Workout` < `Metrics` < `Coach`) and >= 14px center upward protrusion.
  - Persistent top navbar (`IDGAF` icon + title + `Settings` sprocket >= 44x44px) stays visible
    across ALL 5 tabs with zero duplicate `IDGAF` brand headers.
  - Center-bulge `Workout` returns from other tabs; `Routines` -> `Start Routine` starts an active
    workout and jumps straight to center `Workout` (index 2).
  - `Coach` tab is pure Personal Trainer (Inbox, Routine Stability & Evolution, Audit Log,
    `Agent Bridge` pill — zero CSV/JSON import/export, zero Settings/Appearance, zero deep links).
  - `window.IronIQAgent` exposes `getSchema` (42 commands), `execute`, `executePastedInput`,
    `getState`, and has NO legacy `handleDeepLink`.
- UAT-AB-02 (`390x844` & `360x800`, Light & Dark):
  - Top-right `Settings` sprocket opens `Settings` with App Preferences (Appearance Light/Dark/System,
    Weight Unit kg/lb, AI Recommendations, AI Progression Pace), External Agent Bridge card, and
    Data & Imports (FitNotes CSV Import/Export, JSON Export/Import, Clear Workout History).
  - Dark Mode toggle live-updates pixel RGB (< 45 dark vs > 220 light) and persists across reload.
  - All primary Settings touch targets audited for >= 44px height and zero overflow.
- UAT-AB-03 (`390x844` Light & `360x800` Dark):
  - Opening `Agent Bridge` from BOTH `Settings -> External Agent Bridge` AND `Coach -> Agent Bridge`.
  - `Copy App State` writes real `idgaf-agent-v2` snapshot prompt JSON to clipboard + SnackBar.
  - Running read queries (`get_full_snapshot` via text entry and `get_all_history` via `Paste`)
    displays real JSON in `Agent Output` with working `Copy Output` + `Clear input`.
- UAT-AB-04 (`390x844` Light & `360x800` Dark):
  - 2-deep flow (`Workout` -> `Settings` -> `Agent Bridge`): running mutating batch
    (`log_body_measurement` + `update_routine_exercise`) causes ZERO silent mutation before approval,
    displays queued banner + `Review in Coach Inbox`, pops BOTH routes to `Coach` tab (index 4),
    survives `page.reload()` still pending, applies & persists across reload on `Approve`, and
    cleanly restores prior state & persists across reload on 1-tap `Revert Change`.
- UAT-AB-05 (`390x844` Light & `360x800` Dark):
  - Mixed read+write Markdown-fenced JSON reply displays BOTH `Agent Output` (with working
    `Copy Output`) AND queued Inbox banner simultaneously with zero silent mutation.
  - Malformed JSON, governance-blocked commands (`approve_proposal`), and prototype-pollution keys
    (`__proto__`) display clean inline errors without crashing or mutating state.
  - `window.IronIQAgent.executePastedInput(...)` JS interop verified for read, mixed, and malformed inputs.
- UAT-AB-06 (Bombadil Autonomous Property-Based Explorer):
  - Randomized multi-step UI navigation & Agent Bridge fuzzing across Light & Dark themes and
    `390x844` + `360x800` viewports enforcing strict temporal invariants on every step.
- Gate 3 Visual QA Capture (`--capture-preview`):
  - Captures Light & Dark PNGs (`390x844` & `360x800`, 2x DPR) and walkthrough `.webm` video under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_agent_bridge/`.
"""

import argparse
import functools
import http.server
import json
import os
import random
import shutil
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H

DEFAULT_PREVIEW_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/"
    "jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/"
    "preview_screens_agent_bridge"
)

BOTTOM_TABS = ["Routines", "Library", "Workout", "Metrics", "Coach"]

COACH_FORBIDDEN_STRINGS = [
    "Import FitNotes CSV",
    "Export CSV",
    "Export JSON",
    "Import JSON",
    "Clear Workout History",
    "Appearance",
    "Weight Unit",
    "AI Progression Pace",
    "idgaf://",
    "ironiq://",
    "Agent Command Console",
]


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def _start_threaded_server(directory: Path = H.WEB_BUILD_DIR):
    assert directory.exists(), f"Missing Flutter web build at {directory}"
    handler = functools.partial(_QuietHandler, directory=str(directory))
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, f"http://127.0.0.1:{port}"


def _new_context(browser, width: int, height: int, dpr: int = 1, record_video_dir: Path | None = None):
    kwargs = {
        "viewport": {"width": width, "height": height},
        "device_scale_factor": dpr,
        "permissions": ["clipboard-read", "clipboard-write"],
    }
    if record_video_dir is not None:
        record_video_dir.mkdir(parents=True, exist_ok=True)
        kwargs["record_video_dir"] = str(record_video_dir)
        kwargs["record_video_size"] = {"width": width, "height": height}
    return browser.new_context(**kwargs)


def _open_fresh_app(browser, base_url: str, width: int, height: int, dark: bool = False, dpr: int = 1):
    ctx = _new_context(browser, width, height, dpr=dpr)
    page = ctx.new_page()
    err_state = H.attach_error_listeners(page, base_url)
    page.goto(base_url, wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    if dark:
        res = H.agent_exec(page, "update_settings", {"themeMode": "dark"})
        assert res.get("ok") is True, f"Failed to set dark mode: {res}"
        time.sleep(0.35)
    else:
        res = H.agent_exec(page, "update_settings", {"themeMode": "light"})
        assert res.get("ok") is True, f"Failed to set light mode: {res}"
        time.sleep(0.25)
    return ctx, page, err_state


def _reload_page(page):
    page.reload(wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    time.sleep(0.25)


def _node_text(node) -> str:
    return (node.get("label") or node.get("text") or "").strip()


def _find_nodes(page, predicate):
    return [n for n in H.dump_semantics(page) if predicate(n)]


def _click_node_center(page, node):
    r = node["rect"]
    page.mouse.click(r["x"] + r["w"] / 2, r["y"] + r["h"] / 2)


def _get_bottom_nav_nodes(page, viewport_h: int):
    """Returns dict[tab_name -> semantics node] for the 5 bottom navigation buttons."""
    nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and n["rect"]["y"] >= viewport_h - 95
        and n["rect"]["bottom"] <= viewport_h + 4,
    )
    found = {}
    for tab in BOTTOM_TABS:
        for n in nodes:
            txt = _node_text(n)
            first_line = txt.splitlines()[0].strip() if txt else ""
            if first_line == tab:
                found[tab] = n
                break
    return found


def _tap_bottom_tab(page, tab_name: str, viewport_w: int, viewport_h: int, label: str = ""):
    nav = _get_bottom_nav_nodes(page, viewport_h)
    assert tab_name in nav, f"[{label}] Missing bottom nav button '{tab_name}'; found={list(nav.keys())}"
    _click_node_center(page, nav[tab_name])
    time.sleep(0.35)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _find_leaf_text_nodes(page, exact_text: str):
    """Finds leaf <flt-semantics> nodes (no child <flt-semantics>) with exact trimmed text."""
    return page.evaluate(
        """(target) => {
            const out = [];
            for (const el of document.querySelectorAll('flt-semantics')) {
                if (el.querySelector('flt-semantics') !== null) continue;
                const txt = (el.getAttribute('aria-label') || el.textContent || '').trim();
                if (txt === target) {
                    const r = el.getBoundingClientRect();
                    out.push({
                        id: el.id || '',
                        text: txt,
                        rect: {
                            x: Math.round(r.x),
                            y: Math.round(r.y),
                            w: Math.round(r.width),
                            h: Math.round(r.height),
                            right: Math.round(r.right),
                            bottom: Math.round(r.bottom),
                        },
                    });
                }
            }
            return out;
        }""",
        exact_text,
    )


def _assert_persistent_top_navbar(page, viewport_w: int, label: str, expect_single_brand: bool = False):
    nodes = H.dump_semantics(page)
    # Top brand title "IDGAF" inside top ~60px
    all_brand_nodes = [
        n for n in _find_leaf_text_nodes(page, "IDGAF")
        if n["rect"]["w"] > 0 and n["rect"]["h"] > 0
    ]
    brand_nodes = [n for n in all_brand_nodes if n["rect"]["y"] <= 60]
    assert brand_nodes, f"[{label}] Persistent top navbar missing 'IDGAF' brand title in top 60px"
    if expect_single_brand:
        assert len(all_brand_nodes) == 1, (
            f"[{label}] Expected exactly 1 'IDGAF' brand title (no duplicate header), found {len(all_brand_nodes)}: {all_brand_nodes}"
        )

    # Top app icon img inside top ~60px
    icon_nodes = [
        n for n in nodes
        if n["role"] == "img" and n["rect"]["y"] <= 55 and n["rect"]["x"] <= 60 and n["rect"]["w"] >= 24
    ]
    assert icon_nodes, f"[{label}] Persistent top navbar missing app icon in top-left"

    # Top-right Settings sprocket button >= 44x44 inside top ~60px
    settings_btns = [
        n for n in nodes
        if n["role"] == "button"
        and "Settings" in _node_text(n)
        and n["rect"]["y"] <= 55
        and n["rect"]["x"] >= viewport_w - 80
    ]
    assert settings_btns, f"[{label}] Persistent top navbar missing top-right Settings sprocket button"
    sb = settings_btns[0]["rect"]
    assert sb["w"] >= 43 and sb["h"] >= 43, f"[{label}] Settings sprocket target < 44x44px: {sb}"
    assert sb["right"] <= viewport_w + 2, f"[{label}] Settings sprocket overflows viewport {viewport_w}: {sb}"
    return settings_btns[0]


def _assert_bottom_nav_geometry(page, viewport_w: int, viewport_h: int, label: str):
    nav = _get_bottom_nav_nodes(page, viewport_h)
    assert set(nav.keys()) == set(BOTTOM_TABS), (
        f"[{label}] Expected all 5 bottom tabs {BOTTOM_TABS}, got {list(nav.keys())}"
    )
    xs = [nav[t]["rect"]["x"] + nav[t]["rect"]["w"] / 2 for t in BOTTOM_TABS]
    assert xs[0] < xs[1] < xs[2] < xs[3] < xs[4], (
        f"[{label}] Bottom nav horizontal ordering broken: {dict(zip(BOTTOM_TABS, xs))}"
    )

    workout_r = nav["Workout"]["rect"]
    for t in ("Routines", "Library", "Metrics", "Coach"):
        r = nav[t]["rect"]
        assert r["h"] >= 44 and r["w"] >= 44, f"[{label}] Tab '{t}' touch target < 44px: {r}"
        assert r["x"] >= -1 and r["right"] <= viewport_w + 2, f"[{label}] Tab '{t}' overflows viewport: {r}"
        protrusion = r["y"] - workout_r["y"]
        assert protrusion >= 14, (
            f"[{label}] Center 'Workout' bulge should protrude >= 14px above '{t}' (Workout y={workout_r['y']}, {t} y={r['y']})"
        )
        assert abs(r["bottom"] - workout_r["bottom"]) <= 2, (
            f"[{label}] Bottom deck misaligned between 'Workout' and '{t}': {workout_r} vs {r}"
        )
    assert workout_r["h"] >= 76, f"[{label}] Center 'Workout' bulge height < 76px: {workout_r}"
    return nav


def _tap_settings_sprocket(page, viewport_w: int, label: str = ""):
    sb = _assert_persistent_top_navbar(page, viewport_w, label or "open-settings")
    _click_node_center(page, sb)
    time.sleep(0.45)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label}/settings")


def _tap_button(page, text_substring: str, viewport_w: int, viewport_h: int, max_scroll: int = 8, scroll_up_first: bool = False):
    if scroll_up_first:
        _scroll_top(page, viewport_w, viewport_h)
    is_header_btn = text_substring in ("Back", "Settings")
    min_y = 0 if is_header_btn else 58
    max_bottom = 64 if is_header_btn else viewport_h - 92

    for attempt in range(max_scroll + 1):
        btns = _find_nodes(
            page,
            lambda n: n["role"] == "button" and text_substring in _node_text(n),
        )
        # Prefer button cleanly inside safe visible viewport (unclipped by top/bottom nav)
        visible = [
            b for b in btns
            if b["rect"]["y"] >= min_y and b["rect"]["bottom"] <= max_bottom and b["rect"]["h"] >= 30
        ]
        if visible:
            _click_node_center(page, visible[0])
            time.sleep(0.35)
            return visible[0]
        if btns and attempt == max_scroll:
            # Fallback to direct semantics activation if attached
            loc = page.locator("flt-semantics[role='button']").filter(has_text=text_substring).first
            H.tap(loc)
            time.sleep(0.35)
            return btns[0]
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=240)
        time.sleep(0.15)
    raise AssertionError(f"Could not find button matching '{text_substring}'")


def _scroll_top(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(10):
        page.mouse.wheel(0, -500)
        time.sleep(0.03)
    time.sleep(0.15)


def _collect_full_page_text(page, viewport_w: int, viewport_h: int, steps: int = 6) -> str:
    _scroll_top(page, viewport_w, viewport_h)
    chunks = []
    for i in range(steps):
        chunks.append(H.page_semantics_text(page))
        if i < steps - 1:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=300)
            time.sleep(0.1)
    _scroll_top(page, viewport_w, viewport_h)
    return "\n".join(chunks)


def _set_bridge_input_via_clipboard_paste(page, payload: str, viewport_w: int, viewport_h: int):
    """Writes payload to browser clipboard and taps the real Agent Bridge Paste button."""
    page.evaluate("async (txt) => await navigator.clipboard.writeText(txt)", payload)
    time.sleep(0.1)
    _tap_button(page, "Paste", viewport_w, viewport_h, max_scroll=4)
    time.sleep(0.25)


def _set_bridge_input_via_typing(page, payload: str, viewport_w: int, viewport_h: int):
    """Focuses the Agent Bridge multiline textarea and enters payload via Playwright keyboard."""
    _scroll_top(page, viewport_w, viewport_h)
    ta = page.locator("textarea").first
    ta.wait_for(state="attached", timeout=10000)
    box = ta.bounding_box()
    if box and box["width"] > 0 and box["height"] > 0:
        page.mouse.click(box["x"] + box["width"] / 2, box["y"] + min(24, box["height"] / 2))
    else:
        ta.evaluate("el => { el.focus(); el.click(); }")
    time.sleep(0.15)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    time.sleep(0.1)
    page.keyboard.insert_text(payload)
    time.sleep(0.2)


def _read_clipboard(page) -> str:
    return page.evaluate("async () => await navigator.clipboard.readText()")


def _assert_theme_rgb(page, expect_dark: bool, viewport_w: int, label: str):
    # Sample canvas area below top navbar (e.g. x=6, y=80)
    rgb = H.sample_screenshot_rgb(page, x=6, y=80)
    if expect_dark:
        assert max(rgb) < 48, f"[{label}] Expected Dark theme canvas RGB < 48, got {rgb}"
    else:
        assert min(rgb) > 215, f"[{label}] Expected Light theme canvas RGB > 215, got {rgb}"
    return rgb


def _get_leg_press_target(snapshot_data: dict) -> dict:
    for r in snapshot_data["routines"]:
        if r["id"] == "routine_full_body":
            for d in r["days"]:
                if d["id"] == "day_fb_1":
                    for ex in d["exercises"]:
                        if ex["exerciseId"] == "ex_leg_press":
                            return {
                                "targetSets": ex["targetSets"],
                                "targetReps": ex["targetReps"],
                                "restSeconds": ex["restSeconds"],
                            }
    raise AssertionError("ex_leg_press not found in routine_full_body/day_fb_1")


def _execute_pasted_via_js(page, raw_text: str) -> dict:
    raw = page.evaluate(
        "async (txt) => await window.IronIQAgent.executePastedInput(txt)",
        raw_text,
    )
    assert isinstance(raw, str), f"Expected JSON string from executePastedInput, got {type(raw)}"
    return json.loads(raw)


# =============================================================================
# UAT-AB-01: Launch on Center-Bulge Workout, Persistent Top Navbar, 5-Tab Sweep,
#            Start Routine -> Workout Jump, Pure Personal Trainer Coach Tab
# =============================================================================
def test_uat_ab_01_shell_navbar_and_ia(browser, base_url: str):
    print("\n=== UAT-AB-01: Center-Bulge Workout Launch, Persistent Top Navbar, Start Routine Jump & Pure Coach IA ===")
    combos = [
        (390, 844, False, "390x844-light"),
        (390, 844, True, "390x844-dark"),
        (360, 800, False, "360x800-light"),
        (360, 800, True, "360x800-dark"),
    ]
    for w, h, dark, tag in combos:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # 1. Verify window.IronIQAgent contract (42 commands, executePastedInput present, handleDeepLink GONE)
            methods = page.evaluate("() => Object.keys(window.IronIQAgent)")
            assert "executePastedInput" in methods, f"[{tag}] Missing executePastedInput on IronIQAgent: {methods}"
            assert "handleDeepLink" not in methods, f"[{tag}] Legacy handleDeepLink still present on IronIQAgent: {methods}"
            schema = json.loads(page.evaluate("() => window.IronIQAgent.getSchema()"))
            assert len(schema) == 42, f"[{tag}] Expected 42 tool schemas, got {len(schema)}"

            # 2. Verify launch lands directly on center-bulge Workout tab (index 2)
            _assert_theme_rgb(page, dark, w, f"{tag}/launch")
            _assert_persistent_top_navbar(page, w, f"{tag}/launch-workout", expect_single_brand=True)
            _assert_bottom_nav_geometry(page, w, h, f"{tag}/launch-workout")
            launch_txt = H.page_semantics_text(page)
            assert "NEXT WORKOUT" in launch_txt or "Start workout" in launch_txt, (
                f"[{tag}] App did not launch on Workout dashboard; semantics text: {launch_txt[:300]}"
            )

            # 3. Sweep ALL 5 tabs verifying persistent top navbar & bottom nav geometry on every tab
            for tab in ("Routines", "Library", "Metrics", "Coach", "Workout"):
                _tap_bottom_tab(page, tab, w, h, f"{tag}/sweep")
                _assert_persistent_top_navbar(
                    page,
                    w,
                    f"{tag}/tab-{tab}",
                    expect_single_brand=(tab == "Workout"),
                )
                _assert_bottom_nav_geometry(page, w, h, f"{tag}/tab-{tab}")
                tab_txt = H.page_semantics_text(page)

                if tab == "Routines":
                    assert "Routines" in tab_txt and "Start Routine" in tab_txt, (
                        f"[{tag}] Routines tab missing expected content"
                    )
                elif tab == "Library":
                    assert "Library" in tab_txt or "Exercise" in tab_txt, (
                        f"[{tag}] Library tab missing expected content"
                    )
                elif tab == "Metrics":
                    assert "Adaptive Physique Goal" in tab_txt or "Metrics" in tab_txt, (
                        f"[{tag}] Metrics tab missing expected content"
                    )
                elif tab == "Coach":
                    # Pure Personal Trainer IA verification (full scrolled text)
                    coach_full = _collect_full_page_text(page, w, h, steps=6)
                    assert "Coach AI" in coach_full and "Personal Trainer" in coach_full, (
                        f"[{tag}] Coach tab missing Personal Trainer header"
                    )
                    assert "Agent Bridge" in coach_full, f"[{tag}] Coach tab missing Agent Bridge pill"
                    assert "Inbox" in coach_full, f"[{tag}] Coach tab missing Inbox section"
                    assert "Routine Stability & Evolution" in coach_full, (
                        f"[{tag}] Coach tab missing Routine Stability & Evolution card"
                    )
                    for forbidden in COACH_FORBIDDEN_STRINGS:
                        assert forbidden not in coach_full, (
                            f"[{tag}] Coach tab leaked forbidden Settings/CSV/DeepLink text '{forbidden}'!"
                        )
                elif tab == "Workout":
                    # Tapping center-bulge Workout from Coach returned to Workout dashboard
                    assert "NEXT WORKOUT" in tab_txt or "Start workout" in tab_txt, (
                        f"[{tag}] Tapping center-bulge Workout did not return to Workout dashboard"
                    )

            # 4. Tapping Routines -> Start Routine jumps to center Workout tab (index 2) with active workout
            _tap_bottom_tab(page, "Routines", w, h, f"{tag}/pre-start")
            _tap_button(page, "Start Routine", w, h, max_scroll=3)
            time.sleep(0.5)
            _assert_persistent_top_navbar(page, w, f"{tag}/active-workout", expect_single_brand=True)
            _assert_bottom_nav_geometry(page, w, h, f"{tag}/active-workout")
            active_txt = H.page_semantics_text(page)
            assert "Finish" in active_txt, (
                f"[{tag}] Start Routine did not jump to active Workout view: {active_txt[:300]}"
            )
            st = H.agent_exec(page, "get_active_workout")
            assert st.get("ok") is True and isinstance(st["data"].get("activeWorkout"), dict), (
                f"[{tag}] Expected activeWorkout dict after Start Routine: {st}"
            )

            # Switch away to Library then tap center-bulge Workout -> returns to active Workout
            _tap_bottom_tab(page, "Library", w, h, f"{tag}/away-from-active")
            _tap_bottom_tab(page, "Workout", w, h, f"{tag}/back-to-active")
            assert "Finish" in H.page_semantics_text(page), (
                f"[{tag}] Center-bulge Workout did not return to active workout from Library"
            )

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-AB-02: Settings Sprocket, Settings IA, Touch Targets & Dark Mode Persistence
# =============================================================================
def test_uat_ab_02_settings_and_dark_mode(browser, base_url: str):
    print("\n=== UAT-AB-02: Settings Sprocket, Settings IA, 44dp Touch Targets & Dark Mode Persistence ===")
    for w, h, tag in [(390, 844, "390x844"), (360, 800, "360x800")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=False)
        try:
            _assert_theme_rgb(page, False, w, f"{tag}/initial-light")

            # Tap top-right Settings sprocket
            _tap_settings_sprocket(page, w, f"{tag}/open")
            settings_full = _collect_full_page_text(page, w, h, steps=6)

            for required in (
                "Settings",
                "APP PREFERENCES",
                "Appearance",
                "Light",
                "Dark",
                "System",
                "Weight Unit",
                "AI Recommendations",
                "AI Progression Pace",
                "EXTERNAL AI & AUTOMATION",
                "External Agent Bridge",
                "DATA & IMPORTS",
                "Import FitNotes CSV",
                "Export CSV",
                "Export JSON",
                "Import JSON",
                "Clear Workout History",
            ):
                assert required in settings_full, f"[{tag}] Settings missing '{required}'"

            # Verify touch targets on Settings controls (>= 44px per #299 spec)
            _scroll_top(page, w, h)
            for btn_lbl in ("Back", "Light", "Dark", "System", "kg", "lb", "External Agent Bridge"):
                matches = _find_nodes(
                    page,
                    lambda n, lbl=btn_lbl: n["role"] == "button" and lbl in _node_text(n),
                )
                assert matches, f"[{tag}] Missing Settings button '{btn_lbl}'"
                r = matches[0]["rect"]
                assert r["h"] >= 44, (
                    f"[{tag}] Touch target bug: Settings button '{btn_lbl}' height is {r['h']}px (< 44px spec #299): {r}"
                )
                assert r["right"] <= w + 2, f"[{tag}] Settings button '{btn_lbl}' overflows width {w}: {r}"

            # Toggle Dark Mode live in UI -> verify RGB + state + reload persistence
            _tap_button(page, "Dark", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.4)
            st_dark = H.agent_exec(page, "get_state")
            assert st_dark["data"]["themeMode"] == "dark", f"[{tag}] Theme did not switch to dark: {st_dark}"
            _assert_theme_rgb(page, True, w, f"{tag}/dark-after-toggle")

            # Pop back via Back button -> verify main shell is Dark
            _tap_button(page, "Back", w, h, max_scroll=1)
            time.sleep(0.35)
            _assert_persistent_top_navbar(page, w, f"{tag}/after-settings-back", expect_single_brand=True)
            _assert_theme_rgb(page, True, w, f"{tag}/shell-dark")

            # Reload -> verify Dark Mode persisted
            _reload_page(page)
            assert H.agent_exec(page, "get_state")["data"]["themeMode"] == "dark"
            _assert_theme_rgb(page, True, w, f"{tag}/shell-dark-reload")

            # Re-open Settings from Coach tab -> switch back to Light
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-to-settings")
            _tap_settings_sprocket(page, w, f"{tag}/open-from-coach")
            _tap_button(page, "Light", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.35)
            assert H.agent_exec(page, "get_state")["data"]["themeMode"] == "light"
            _assert_theme_rgb(page, False, w, f"{tag}/light-restored")

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-AB-03: Agent Bridge Entry (Settings & Coach), Copy App State, Read Queries
#            (get_full_snapshot & get_all_history), Paste, Copy Output, Clear
# =============================================================================
def test_uat_ab_03_bridge_copy_and_read_queries(browser, base_url: str):
    print("\n=== UAT-AB-03: Agent Bridge Copy App State, Read Queries, Paste, Copy Output & Clear ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # Entry 1: Settings -> External Agent Bridge
            _tap_settings_sprocket(page, w, f"{tag}/settings")
            _tap_button(page, "External Agent Bridge", w, h, max_scroll=5)
            time.sleep(0.4)
            bridge_txt = H.page_semantics_text(page)
            assert "Agent Bridge" in bridge_txt and "CONTEXT SNAPSHOT" in bridge_txt, (
                f"[{tag}] Did not land on Agent Bridge from Settings"
            )

            # 1. Copy App State -> verify clipboard receives real idgaf-agent-v2 snapshot prompt
            _tap_button(page, "Copy full app state", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.5)
            snap_clip = _read_clipboard(page)
            assert "idgaf-agent-v2" in snap_clip, f"[{tag}] Clipboard missing protocol version"
            assert "activeRoutine" in snap_clip and "routines" in snap_clip and "bodyMetrics" in snap_clip, (
                f"[{tag}] Clipboard missing live snapshot fields"
            )
            assert "get_full_snapshot" in snap_clip and "log_body_measurement" in snap_clip, (
                f"[{tag}] Clipboard missing command list"
            )
            assert "App state snapshot copied" in H.page_semantics_text(page), (
                f"[{tag}] Missing Copy App State SnackBar confirmation"
            )

            # 2. Run read query: get_full_snapshot via keyboard entry
            read_snap_cmd = json.dumps({"command": "get_full_snapshot", "args": {"historyLimit": 3, "metricsLimit": 3}})
            _set_bridge_input_via_typing(page, read_snap_cmd, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.5)

            full_txt = _collect_full_page_text(page, w, h, steps=6)
            assert "Agent Output" in full_txt and "Copy Output" in full_txt, (
                f"[{tag}] Agent Output box missing after get_full_snapshot"
            )
            assert "Queued" not in full_txt, f"[{tag}] Read query unexpectedly queued mutations!"

            _tap_button(page, "Copy Output", w, h, max_scroll=6)
            time.sleep(0.4)
            out_clip = _read_clipboard(page)
            parsed_out = json.loads(out_clip)
            assert parsed_out.get("ok") is True and parsed_out.get("protocol") == "idgaf-agent-v2", (
                f"[{tag}] Invalid copied get_full_snapshot output: {parsed_out}"
            )
            assert parsed_out["results"][0]["command"] == "get_full_snapshot"
            assert "activeRoutine" in parsed_out["results"][0]["data"]

            # 3. Clear input -> hides Agent Output cleanly
            _tap_button(page, "Clear input", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.3)
            after_clear_txt = _collect_full_page_text(page, w, h, steps=4)
            assert "Agent Output" not in after_clear_txt, f"[{tag}] Agent Output remained visible after Clear"

            # 4. Paste + Run read query: get_all_history via real Paste button
            hist_cmd = json.dumps({"command": "get_all_history", "args": {"limit": 5}})
            _set_bridge_input_via_clipboard_paste(page, hist_cmd, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.5)

            _tap_button(page, "Copy Output", w, h, max_scroll=6)
            time.sleep(0.4)
            hist_clip = json.loads(_read_clipboard(page))
            assert hist_clip.get("ok") is True
            assert hist_clip["results"][0]["command"] == "get_all_history"
            assert isinstance(hist_clip["results"][0]["data"].get("sessions"), list)
            assert len(hist_clip["results"][0]["data"]["sessions"]) >= 1

            # 5. Entry 2: Pop back to shell -> Coach tab -> Agent Bridge pill
            _tap_button(page, "Back", w, h, max_scroll=1)
            time.sleep(0.35)
            _tap_button(page, "Back", w, h, max_scroll=1)
            time.sleep(0.35)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/to-coach")
            _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.4)
            assert "CONTEXT SNAPSHOT" in H.page_semantics_text(page), (
                f"[{tag}] Coach's Agent Bridge pill did not open Agent Bridge screen"
            )

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-AB-04: Mutating Batch -> Zero Silent Mutation -> 2-Deep Review in Coach
#            Inbox -> Reload Persistence -> Approve -> Reload -> 1-Tap Revert
# =============================================================================
def test_uat_ab_04_mutating_batch_approve_and_revert(browser, base_url: str):
    print("\n=== UAT-AB-04: Mutating Batch (Zero Silent Write -> 2-Deep Inbox -> Approve -> Reload -> Revert) ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # Ensure routine_full_body is active and record baseline state
            sw = H.agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})
            assert sw.get("ok") is True
            time.sleep(0.2)

            before_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            base_metrics_count = before_snap["bodyMetrics"]["totalCount"]
            base_lp = _get_leg_press_target(before_snap)
            new_sets = 5 if base_lp["targetSets"] != 5 else 4
            new_reps = 12 if base_lp["targetReps"] != 12 else 9
            new_rest = 150 if base_lp["restSeconds"] != 150 else 135

            # Open 2 routes deep: Workout (tab 2) -> Settings -> External Agent Bridge
            _tap_settings_sprocket(page, w, f"{tag}/2deep-settings")
            _tap_button(page, "External Agent Bridge", w, h, max_scroll=5)
            time.sleep(0.4)

            mutating_batch = json.dumps(
                {
                    "ops": [
                        {
                            "command": "log_body_measurement",
                            "args": {
                                "weightKg": 76.4,
                                "bodyFatPercent": 15.2,
                                "skeletalMuscleMassKg": 35.8,
                                "sourceDevice": "Playwright Bridge UAT",
                            },
                        },
                        {
                            "command": "update_routine_exercise",
                            "args": {
                                "routineId": "routine_full_body",
                                "dayId": "day_fb_1",
                                "exerciseId": "ex_leg_press",
                                "targetSets": new_sets,
                                "targetReps": new_reps,
                                "restSeconds": new_rest,
                            },
                        },
                    ]
                },
                indent=2,
            )

            _set_bridge_input_via_clipboard_paste(page, mutating_batch, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.5)

            # ZERO silent mutation before user approves!
            mid_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert mid_snap["bodyMetrics"]["totalCount"] == base_metrics_count, (
                f"[{tag}] SILENT MUTATION BUG: bodyMetrics changed before Inbox approval!"
            )
            assert _get_leg_press_target(mid_snap) == base_lp, (
                f"[{tag}] SILENT MUTATION BUG: ex_leg_press changed before Inbox approval!"
            )

            # Queued banner + Review in Coach Inbox visible
            queued_txt = _collect_full_page_text(page, w, h, steps=6)
            assert "Queued 2 actions in Coach Inbox — nothing changed yet" in queued_txt, (
                f"[{tag}] Missing queued banner copy: {queued_txt}"
            )
            assert "Review in Coach Inbox" in queued_txt, f"[{tag}] Missing Review in Coach Inbox button"

            # Tap Review in Coach Inbox -> pops BOTH AgentBridge + Settings -> lands on Coach (tab 4)
            _tap_button(page, "Review in Coach Inbox", w, h, max_scroll=6)
            time.sleep(0.5)

            _assert_persistent_top_navbar(page, w, f"{tag}/landed-coach")
            _assert_bottom_nav_geometry(page, w, h, f"{tag}/landed-coach")
            coach_txt = H.page_semantics_text(page)
            assert "Coach AI" in coach_txt and "Bulk Update Proposal (2 actions)" in coach_txt, (
                f"[{tag}] Review in Coach Inbox did not pop 2-deep routes to Coach Inbox: {coach_txt[:400]}"
            )
            assert "Agent Bridge" in coach_txt, f"[{tag}] Proposal card missing 'Agent Bridge' actor label"

            # Reload before approval -> still pending and still unapplied!
            _reload_page(page)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/after-pending-reload")
            pre_approve_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert pre_approve_snap["bodyMetrics"]["totalCount"] == base_metrics_count
            assert _get_leg_press_target(pre_approve_snap) == base_lp
            assert "Bulk Update Proposal (2 actions)" in H.page_semantics_text(page), (
                f"[{tag}] Pending batch proposal lost across reload"
            )

            # Approve in Coach Inbox -> applies BOTH mutations
            _tap_button(page, "Approve proposal", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.6)

            after_approve_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert after_approve_snap["bodyMetrics"]["totalCount"] == base_metrics_count + 1, (
                f"[{tag}] Body measurement was NOT applied after Approve!"
            )
            latest_metric = after_approve_snap["bodyMetrics"]["entries"][0]
            assert abs(latest_metric["weightKg"] - 76.4) < 0.01
            assert abs(latest_metric["bodyFatPercent"] - 15.2) < 0.01
            assert abs(latest_metric["skeletalMuscleMassKg"] - 35.8) < 0.01
            assert _get_leg_press_target(after_approve_snap) == {
                "targetSets": new_sets,
                "targetReps": new_reps,
                "restSeconds": new_rest,
            }, f"[{tag}] Routine edit was NOT applied after Approve!"

            # Persists across reload!
            _reload_page(page)
            post_reload_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert post_reload_snap["bodyMetrics"]["totalCount"] == base_metrics_count + 1
            assert _get_leg_press_target(post_reload_snap) == {
                "targetSets": new_sets,
                "targetReps": new_reps,
                "restSeconds": new_rest,
            }

            # Navigate to Coach -> Audit Log -> 1-tap Revert Change restores exact prior state!
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-for-revert")
            _tap_button(page, "Revert agent action", w, h, max_scroll=10, scroll_up_first=True)
            time.sleep(0.6)

            reverted_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert reverted_snap["bodyMetrics"]["totalCount"] == base_metrics_count, (
                f"[{tag}] Revert Change failed to restore bodyMetrics count!"
            )
            assert _get_leg_press_target(reverted_snap) == base_lp, (
                f"[{tag}] Revert Change failed to restore ex_leg_press targets!"
            )

            # Reverted state persists across reload!
            _reload_page(page)
            reverted_reload_snap = H.agent_exec(page, "get_full_snapshot", {"historyLimit": 5, "metricsLimit": 50})["data"]
            assert reverted_reload_snap["bodyMetrics"]["totalCount"] == base_metrics_count
            assert _get_leg_press_target(reverted_reload_snap) == base_lp

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-AB-05: Mixed Read+Write Markdown-Fenced Reply + Malformed/Blocked Errors
# =============================================================================
def test_uat_ab_05_mixed_markdown_and_error_handling(browser, base_url: str):
    print("\n=== UAT-AB-05: Mixed Read+Write Markdown Reply & Malformed/Blocked Error Handling ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_metrics = H.agent_exec(page, "get_full_snapshot", {"metricsLimit": 50})["data"]["bodyMetrics"]["totalCount"]

            # Open Agent Bridge from Coach's Agent Bridge pill
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach")
            _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.4)

            # 1. Mixed read + write inside a Markdown-fenced AI reply with surrounding prose
            mixed_markdown = """Great workout week! Here is a live state query plus your latest weigh-in proposal:

```json
{
  "ops": [
    {"command": "get_state", "args": {}},
    {
      "command": "log_body_measurement",
      "args": {"weightKg": 75.5, "bodyFatPercent": 15.0}
    }
  ]
}
```

Paste the output back to me once you approve in Coach Inbox."""

            _set_bridge_input_via_clipboard_paste(page, mixed_markdown, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.5)

            # Zero silent mutation
            after_mixed_metrics = H.agent_exec(page, "get_full_snapshot", {"metricsLimit": 50})["data"]["bodyMetrics"]["totalCount"]
            assert after_mixed_metrics == base_metrics, f"[{tag}] Mixed reply silently mutated bodyMetrics!"

            mixed_txt = _collect_full_page_text(page, w, h, steps=7)
            assert "Queued 1 action in Coach Inbox — nothing changed yet" in mixed_txt, (
                f"[{tag}] Mixed reply missing queued Inbox banner"
            )
            assert "Review in Coach Inbox" in mixed_txt, f"[{tag}] Mixed reply missing Review in Coach Inbox"
            assert "Agent Output" in mixed_txt and "Copy Output" in mixed_txt, (
                f"[{tag}] Mixed reply missing Agent Output box"
            )

            # Copy Output from mixed reply -> contains both read result and queuedForApproval metadata
            _tap_button(page, "Copy Output", w, h, max_scroll=8)
            time.sleep(0.35)
            mixed_out = json.loads(_read_clipboard(page))
            assert mixed_out.get("ok") is True
            assert mixed_out["results"][0]["command"] == "get_state"
            assert mixed_out["queuedForApproval"]["mutationCount"] == 1
            assert mixed_out["queuedForApproval"]["status"] == "proposed"

            # 2. Malformed JSON -> clean inline error without crashing
            _tap_button(page, "Clear input", w, h, max_scroll=6, scroll_up_first=True)
            time.sleep(0.25)
            _set_bridge_input_via_typing(page, "{not valid json!!! [1, 2", w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.45)

            err_txt = _collect_full_page_text(page, w, h, steps=5)
            assert "Invalid JSON" in err_txt, f"[{tag}] Malformed JSON did not display inline error: {err_txt}"
            assert "Agent Output" not in err_txt, f"[{tag}] Agent Output should be absent on malformed JSON"
            assert "Queued" not in err_txt, f"[{tag}] Queued banner should be absent on malformed JSON"

            # 3. Governance-blocked command (approve_proposal) -> clean inline error
            _set_bridge_input_via_clipboard_paste(
                page,
                json.dumps({"command": "approve_proposal", "args": {"auditId": "forged_id"}}),
                w,
                h,
            )
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.4)
            gov_txt = _collect_full_page_text(page, w, h, steps=5)
            assert "approve_proposal" in gov_txt or "not allowed" in gov_txt.lower() or "blocked" in gov_txt.lower(), (
                f"[{tag}] Governance command did not show error banner: {gov_txt}"
            )

            # 4. Prototype-pollution key -> clean inline error
            _set_bridge_input_via_clipboard_paste(
                page,
                '{"__proto__": {"polluted": true}, "command": "get_state", "args": {}}',
                w,
                h,
            )
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.4)
            proto_txt = _collect_full_page_text(page, w, h, steps=5)
            assert "forbidden key" in proto_txt.lower() or "rejected" in proto_txt.lower(), (
                f"[{tag}] Prototype pollution payload did not show error banner: {proto_txt}"
            )

            # 5. JS bridge executePastedInput direct verification
            js_read = _execute_pasted_via_js(page, '{"command": "get_state", "args": {}}')
            assert js_read.get("ok") is True and js_read.get("readCount") == 1
            js_bad = _execute_pasted_via_js(page, "{broken")
            assert js_bad.get("ok") is False and js_bad.get("error")

            # Clean up the pending mixed proposal via Review -> Reject
            _tap_button(page, "Back", w, h, max_scroll=1)
            time.sleep(0.35)
            _tap_button(page, "Reject proposal", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.35)
            assert "All caught up" in H.page_semantics_text(page)
            assert H.agent_exec(page, "get_full_snapshot", {"metricsLimit": 50})["data"]["bodyMetrics"]["totalCount"] == base_metrics

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-AB-06: Bombadil Autonomous Property-Based Invariant Explorer
# =============================================================================
def _check_bombadil_invariants(page, errs, w: int, h: int, step_label: str, on_main_shell: bool):
    H.assert_no_runtime_errors(errs, step_label, ignore_camera=True)
    H.assert_no_horizontal_overflow(page, w, step_label)

    sem_text = H.page_semantics_text(page)
    for bad in ("NaN kg", "NaN lb", "NaN%", "Infinity kg", "Infinity%", "+-0.0%", "idgaf://", "ironiq://"):
        assert bad not in sem_text, f"[{step_label}] Forbidden token '{bad}' leaked into UI!"

    st = H.agent_exec(page, "get_state")
    assert st.get("ok") is True, f"[{step_label}] get_state failed: {st}"
    assert st["data"]["themeMode"] in {"light", "dark", "system"}

    if on_main_shell:
        _assert_persistent_top_navbar(page, w, step_label)
        _assert_bottom_nav_geometry(page, w, h, step_label)


def test_uat_ab_06_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-AB-06: Bombadil Autonomous Property-Based Explorer (Light & Dark, 390x844 & 360x800) ===")
    bridge_payloads = [
        ("read", json.dumps({"command": "get_state", "args": {}})),
        ("read", json.dumps({"command": "get_all_history", "args": {"limit": 2}})),
        (
            "write",
            json.dumps(
                {
                    "ops": [
                        {
                            "command": "log_body_measurement",
                            "args": {"weightKg": 77.1, "bodyFatPercent": 14.9},
                        }
                    ]
                }
            ),
        ),
        (
            "mixed",
            "Quick update:\n```json\n{\"ops\": [{\"command\": \"get_state\", \"args\": {}}, {\"command\": \"rename_routine\", \"args\": {\"routineId\": \"routine_full_body\", \"name\": \"Full Body 3-Day Pro\"}}]}\n```",
        ),
        ("bad", "{malformed:::json"),
        ("bad", json.dumps({"command": "approve_proposal", "args": {"auditId": "nope"}})),
        ("bad", '{"__proto__": {"a": 1}, "command": "get_state", "args": {}}'),
    ]

    for seed, w, h, dark, tag in [
        (20261226, 390, 844, False, "bombadil-390x844-light"),
        (20261227, 360, 800, True, "bombadil-360x800-dark"),
    ]:
        rng = random.Random(seed)
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _check_bombadil_invariants(page, errs, w, h, f"{tag}/step-0", on_main_shell=True)
            for step in range(1, 19):
                action = rng.choice(["switch_tab", "settings_theme", "bridge_roundtrip", "coach_resolve", "reload"])
                if action == "switch_tab":
                    tab = rng.choice(BOTTOM_TABS)
                    _tap_bottom_tab(page, tab, w, h, f"{tag}/s{step}")
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-{tab}", on_main_shell=True)

                elif action == "settings_theme":
                    _tap_settings_sprocket(page, w, f"{tag}/s{step}-settings")
                    mode_btn = rng.choice(["Light", "Dark"])
                    _tap_button(page, mode_btn, w, h, max_scroll=2, scroll_up_first=True)
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-theme-{mode_btn}", on_main_shell=False)
                    _tap_button(page, "Back", w, h, max_scroll=1)
                    time.sleep(0.3)
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-settings-back", on_main_shell=True)

                elif action == "bridge_roundtrip":
                    via_settings = rng.choice([True, False])
                    if via_settings:
                        _tap_settings_sprocket(page, w, f"{tag}/s{step}-settings")
                        _tap_button(page, "External Agent Bridge", w, h, max_scroll=5)
                    else:
                        _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}-coach")
                        _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
                    time.sleep(0.35)

                    kind, payload = rng.choice(bridge_payloads)
                    before_m = H.agent_exec(page, "get_full_snapshot", {"metricsLimit": 50})["data"]["bodyMetrics"]["totalCount"]
                    _set_bridge_input_via_clipboard_paste(page, payload, w, h)
                    _tap_button(page, "Run", w, h, max_scroll=4)
                    time.sleep(0.4)
                    after_m = H.agent_exec(page, "get_full_snapshot", {"metricsLimit": 50})["data"]["bodyMetrics"]["totalCount"]
                    assert after_m == before_m, f"[{tag}/s{step}] Silent mutation during Bombadil {kind} paste!"
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-bridge-{kind}", on_main_shell=False)

                    if kind in ("write", "mixed"):
                        _tap_button(page, "Review in Coach Inbox", w, h, max_scroll=6)
                        time.sleep(0.4)
                        _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-review-inbox", on_main_shell=True)
                    else:
                        _tap_button(page, "Back", w, h, max_scroll=1)
                        time.sleep(0.3)
                        if via_settings:
                            _tap_button(page, "Back", w, h, max_scroll=1)
                            time.sleep(0.3)
                        _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-bridge-back", on_main_shell=True)

                elif action == "coach_resolve":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}-coach-res")
                    choice = rng.choice(["Approve proposal", "Reject proposal", "Mark proposal"])
                    btns = _find_nodes(page, lambda n, c=choice: n["role"] == "button" and c in _node_text(n))
                    if btns:
                        _tap_button(page, choice, w, h, max_scroll=4, scroll_up_first=True)
                        time.sleep(0.4)
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-coach-resolved", on_main_shell=True)

                elif action == "reload":
                    _reload_page(page)
                    _check_bombadil_invariants(page, errs, w, h, f"{tag}/s{step}-reload", on_main_shell=True)

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag} (18 randomized steps, 0 invariant violations)")
        finally:
            ctx.close()


# =============================================================================
# Gate 3 Visual QA Capture: Screenshots (Light & Dark, 390x844 & 360x800) + Video
# =============================================================================
def capture_gate3_previews(browser, base_url: str, out_dir: Path):
    print(f"\n=== Capturing Gate 3 Visual QA Screenshots & Walkthrough Video -> {out_dir} ===")
    out_dir.mkdir(parents=True, exist_ok=True)
    saved = []

    def snap(page, filename: str):
        page.mouse.move(0, 0)
        time.sleep(0.12)
        path = out_dir / filename
        page.screenshot(path=str(path))
        saved.append(str(path))
        print(f"  Captured {filename}")

    # 1. Core 4-matrix screenshots (Light & Dark x 390x844 & 360x800) at crisp 2x DPR
    matrix = [
        (390, 844, False, "light_390x844"),
        (390, 844, True, "dark_390x844"),
        (360, 800, False, "light_360x800"),
        (360, 800, True, "dark_360x800"),
    ]
    for w, h, dark, suffix in matrix:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
        try:
            H.agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})
            time.sleep(0.3)

            # A. Launch on center-bulge Workout tab (index 2)
            snap(page, f"01_workout_launch_{suffix}.png")

            # B. Routines tab (shows inactive center-bulge contrast + active flanking tab + persistent top nav)
            _tap_bottom_tab(page, "Routines", w, h, f"cap-{suffix}")
            time.sleep(0.25)
            snap(page, f"02_routines_tab_{suffix}.png")

            # C. Pure Personal Trainer Coach tab (Inbox Zero + Agent Bridge pill + Routine Evolution)
            _tap_bottom_tab(page, "Coach", w, h, f"cap-{suffix}")
            time.sleep(0.25)
            snap(page, f"03_coach_pure_pt_{suffix}.png")

            # D. Settings page (top: Preferences + External Agent Bridge card)
            _tap_settings_sprocket(page, w, f"cap-{suffix}")
            time.sleep(0.25)
            snap(page, f"04_settings_top_{suffix}.png")

            # E. Settings page scrolled to Data & Imports + Clear History
            H.scroll_down(page, w, h, steps=3, delta=260)
            time.sleep(0.25)
            snap(page, f"05_settings_data_imports_{suffix}.png")

            # F. Agent Bridge screen with Read Query (`get_all_history`) + Agent Output + Copy Output
            _scroll_top(page, w, h)
            _tap_button(page, "External Agent Bridge", w, h, max_scroll=5)
            time.sleep(0.3)
            snap(page, f"06_agent_bridge_idle_{suffix}.png")

            _set_bridge_input_via_clipboard_paste(
                page,
                json.dumps({"command": "get_all_history", "args": {"limit": 2}}, indent=2),
                w,
                h,
            )
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.45)
            page.mouse.move(10, h // 2)
            for _ in range(4):
                page.mouse.wheel(0, 260)
                time.sleep(0.06)
            time.sleep(0.25)
            snap(page, f"07_agent_bridge_read_output_{suffix}.png")

            # G. Agent Bridge with Mixed Read+Write Markdown reply -> BOTH Queued Banner & Agent Output
            _tap_button(page, "Clear input", w, h, max_scroll=5, scroll_up_first=True)
            time.sleep(0.2)
            mixed_md = (
                "Here is your live check + 2-op coaching update:\n```json\n"
                + json.dumps(
                    {
                        "ops": [
                            {"command": "get_state", "args": {}},
                            {
                                "command": "log_body_measurement",
                                "args": {
                                    "weightKg": 76.4,
                                    "bodyFatPercent": 15.2,
                                    "skeletalMuscleMassKg": 35.8,
                                    "sourceDevice": "Gemini Bridge",
                                },
                            },
                            {
                                "command": "update_routine_exercise",
                                "args": {
                                    "routineId": "routine_full_body",
                                    "dayId": "day_fb_1",
                                    "exerciseId": "ex_leg_press",
                                    "targetSets": 5,
                                    "targetReps": 12,
                                    "restSeconds": 150,
                                },
                            },
                        ]
                    },
                    indent=2,
                )
                + "\n```"
            )
            _set_bridge_input_via_clipboard_paste(page, mixed_md, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.45)
            page.mouse.move(10, h // 2)
            for _ in range(6):
                page.mouse.wheel(0, 260)
                time.sleep(0.06)
            time.sleep(0.25)
            snap(page, f"08_agent_bridge_mixed_queued_{suffix}.png")

            # H. Review in Coach Inbox -> pending Bulk Update Proposal + Coach nav unread dot
            _tap_button(page, "Review in Coach Inbox", w, h, max_scroll=5)
            time.sleep(0.4)
            snap(page, f"09_coach_inbox_pending_batch_{suffix}.png")

            # I. Approve -> Audit Log Applied + Revert Change button (wait for SnackBar dismissal)
            _tap_button(page, "Approve proposal", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(4.2)
            H.scroll_down(page, w, h, steps=3, delta=260)
            time.sleep(0.25)
            snap(page, f"10_coach_audit_applied_revert_{suffix}.png")

            # J. Agent Bridge malformed JSON clean inline error banner
            _scroll_top(page, w, h)
            _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.35)
            _set_bridge_input_via_typing(page, "{invalid json reply from agent", w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.4)
            page.mouse.move(10, h // 2)
            for _ in range(4):
                page.mouse.wheel(0, 240)
                time.sleep(0.06)
            time.sleep(0.25)
            snap(page, f"11_agent_bridge_error_{suffix}.png")

            H.assert_no_runtime_errors(errs, f"preview-{suffix}")
        finally:
            ctx.close()

    # 2. Walkthrough .webm video at 390x844 covering the full end-to-end journey in Light & Dark
    video_tmp_dir = out_dir / "_tmp_video"
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)
    ctx = _new_context(browser, 390, 844, dpr=2, record_video_dir=video_tmp_dir)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        H.wait_for_app_ready(page)
        H.agent_exec(page, "update_settings", {"themeMode": "light"})
        H.agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})
        time.sleep(0.8)

        # Sweep tabs + center-bulge return + Start Routine -> Workout jump
        _tap_bottom_tab(page, "Routines", 390, 844, "vid")
        time.sleep(0.6)
        _tap_bottom_tab(page, "Library", 390, 844, "vid")
        time.sleep(0.5)
        _tap_bottom_tab(page, "Metrics", 390, 844, "vid")
        time.sleep(0.5)
        _tap_bottom_tab(page, "Coach", 390, 844, "vid")
        time.sleep(0.6)
        _tap_bottom_tab(page, "Workout", 390, 844, "vid")
        time.sleep(0.6)

        # Open Settings -> toggle Dark Mode -> open External Agent Bridge
        _tap_settings_sprocket(page, 390, "vid")
        time.sleep(0.6)
        _tap_button(page, "Dark", 390, 844, max_scroll=2, scroll_up_first=True)
        time.sleep(0.6)
        _tap_button(page, "External Agent Bridge", 390, 844, max_scroll=4)
        time.sleep(0.6)

        # Copy App State
        _tap_button(page, "Copy full app state", 390, 844, max_scroll=2, scroll_up_first=True)
        time.sleep(0.8)

        # Paste & Run read query + Copy Output
        _set_bridge_input_via_clipboard_paste(
            page,
            json.dumps({"command": "get_all_history", "args": {"limit": 2}}, indent=2),
            390,
            844,
        )
        _tap_button(page, "Run", 390, 844, max_scroll=4)
        time.sleep(0.6)
        H.scroll_down(page, 390, 844, steps=3, delta=240)
        time.sleep(0.6)
        _tap_button(page, "Copy Output", 390, 844, max_scroll=4)
        time.sleep(0.6)

        # Clear + Run mutating batch -> Review in Coach Inbox -> Approve -> Revert Change
        _tap_button(page, "Clear input", 390, 844, max_scroll=5, scroll_up_first=True)
        time.sleep(0.4)
        batch_payload = json.dumps(
            {
                "ops": [
                    {
                        "command": "log_body_measurement",
                        "args": {
                            "weightKg": 76.4,
                            "bodyFatPercent": 15.2,
                            "skeletalMuscleMassKg": 35.8,
                        },
                    },
                    {
                        "command": "update_routine_exercise",
                        "args": {
                            "routineId": "routine_full_body",
                            "dayId": "day_fb_1",
                            "exerciseId": "ex_leg_press",
                            "targetSets": 5,
                            "targetReps": 12,
                            "restSeconds": 150,
                        },
                    },
                ]
            },
            indent=2,
        )
        _set_bridge_input_via_clipboard_paste(page, batch_payload, 390, 844)
        _tap_button(page, "Run", 390, 844, max_scroll=4)
        time.sleep(0.6)
        H.scroll_down(page, 390, 844, steps=2, delta=240)
        time.sleep(0.7)
        _tap_button(page, "Review in Coach Inbox", 390, 844, max_scroll=5)
        time.sleep(0.8)
        _tap_button(page, "Approve proposal", 390, 844, max_scroll=4, scroll_up_first=True)
        time.sleep(0.8)
        H.scroll_down(page, 390, 844, steps=3, delta=260)
        time.sleep(0.7)
        _tap_button(page, "Revert agent action", 390, 844, max_scroll=8)
        time.sleep(0.8)

        # Switch back to Light & start routine from Routines -> jumps to Workout
        _tap_settings_sprocket(page, 390, "vid-end")
        _tap_button(page, "Light", 390, 844, max_scroll=2, scroll_up_first=True)
        time.sleep(0.4)
        _tap_button(page, "Back", 390, 844, max_scroll=1)
        time.sleep(0.4)
        _tap_bottom_tab(page, "Routines", 390, 844, "vid-start-routine")
        time.sleep(0.5)
        _tap_button(page, "Start Routine", 390, 844, max_scroll=3)
        time.sleep(0.9)

        H.assert_no_runtime_errors(errs, "walkthrough-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    if video_path and Path(video_path).exists():
        dest_video = out_dir / "agent_bridge_gate3_walkthrough.webm"
        shutil.move(str(video_path), str(dest_video))
        saved.append(str(dest_video))
        print(f"  Captured {dest_video.name} ({dest_video.stat().st_size:,} bytes)")
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir, ignore_errors=True)
    return saved


def main():
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Agent Bridge & 3-Surface IA")
    parser.add_argument("--capture-preview", action="store_true", help="Also capture Gate 3 PNG screenshots & walkthrough .webm video")
    parser.add_argument("--preview-dir", type=Path, default=DEFAULT_PREVIEW_DIR, help="Output directory for Gate 3 screenshots & video")
    parser.add_argument("--only-preview", action="store_true", help="Only capture Gate 3 screenshots & video")
    parser.add_argument("--continue-on-error", action="store_true", help="Run all suites and summarize all failures at the end")
    args = parser.parse_args()

    httpd = None
    env_url = os.environ.get("IRONIQ_BASE_URL")
    if env_url:
        base_url = env_url.rstrip("/")
    else:
        httpd, base_url = _start_threaded_server(H.WEB_BUILD_DIR)
    print(f"Serving Flutter web from {base_url}")

    failures = []
    suites = [
        ("UAT-AB-01", test_uat_ab_01_shell_navbar_and_ia),
        ("UAT-AB-02", test_uat_ab_02_settings_and_dark_mode),
        ("UAT-AB-03", test_uat_ab_03_bridge_copy_and_read_queries),
        ("UAT-AB-04", test_uat_ab_04_mutating_batch_approve_and_revert),
        ("UAT-AB-05", test_uat_ab_05_mixed_markdown_and_error_handling),
        ("UAT-AB-06", test_uat_ab_06_bombadil_explorer),
    ]

    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    for name, fn in suites:
                        try:
                            fn(browser, base_url)
                        except Exception as exc:
                            if not args.continue_on_error:
                                raise
                            failures.append((name, repr(exc)))
                            print(f"  FAIL {name}: {exc}")
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url, args.preview_dir)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    if failures:
        print("\nFAILURES SUMMARY:")
        for name, err in failures:
            print(f"  - {name}: {err}")
        sys.exit(1)

    print("\nALL AGENT BRIDGE UAT + BOMBADIL CHECKS PASSED!")


if __name__ == "__main__":
    main()
