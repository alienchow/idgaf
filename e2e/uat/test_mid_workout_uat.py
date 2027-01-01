"""Gate 2 Live Playwright + Bombadil UAT Suite for Mid-Workout Exercise Management
& Upgraded Busy Gym Swap (IDGAF / IronIQ).

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`
served via Python `http.server` (or `IRONIQ_BASE_URL`).

Covers across `360x800` & `390x844`, Light & Dark:
- UAT-MW-01: Mid-Workout Remove Exercise Confirmation Dialog + 1-Tap Undo SnackBar
  + Reload Persistence + Zero-Completed-Sets Confirmation + Last-Exercise Guard.
- UAT-MW-02: Mid-Workout `+ Add Exercise` (Always-Accessible Header `+ Add` Pill &
  Prominent Bottom `+ Add Exercise` CTA) with Fuzzy Search (`"45 clfp"`, `"lat pull"`),
  Muscle Filter Chips, Duplicate `'Added'` Guard, Today-Only vs `"Also save to routine day"`,
  Re-Adding Removed Exercises, Empty State + Clear Search, and Reload Persistence.
- UAT-MW-03: Upgraded Busy Gym Swap Sheet — High-Relevance Suggested Alternatives,
  Completed-Sets Replacement Warning Banner, Inline Full-Library Fuzzy Search Swap
  to ANY Library Exercise (`"45 clfp"`), 1-Tap Restore + Duplicate-Restore SnackBar
  Feedback, Honest Injury/Exclusion Safety Badges (`Injury Safe` vs `Injury Caution`
  / `Injury Avoid` / `Excluded`), AI-OFF Parity, and Reload Persistence.
- UAT-MW-04: Bombadil Autonomous Property-Based Explorer — randomized multi-step
  exploration across Remove/Undo, Add Exercise Fuzzy Search/Chips/Routine-Toggle,
  Busy Gym Swap/Restore, Set Completion, Tab Switching, and Reloads across all 4
  `(360x800, 390x844) x (Light, Dark)` viewports enforcing strict temporal invariants.
- Gate 3 Visual QA Capture:
  2x-DPR PNGs across all 4 `(360x800, 390x844) x (Light, Dark)` combos + `.webm`
  walkthrough videos under:
  `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_mid_workout/`.
"""

import argparse
import functools
import http.server
import os
import random
import re
import shutil
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H

BOTTOM_TABS = ["Routines", "Library", "Workout", "Metrics", "Coach"]
PREVIEW_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/"
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_mid_workout"
)


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def _start_threaded_server():
    env_url = os.environ.get("IRONIQ_BASE_URL")
    if env_url:
        return None, env_url.rstrip("/")
    assert H.WEB_BUILD_DIR.exists(), f"Missing Flutter web build at {H.WEB_BUILD_DIR}"
    handler = functools.partial(_QuietHandler, directory=str(H.WEB_BUILD_DIR))
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, f"http://127.0.0.1:{port}"


def _launch_browser(pw):
    return pw.chromium.launch(
        executable_path=H.CHROME_PATH if Path(H.CHROME_PATH).exists() else None,
        headless=True,
        args=["--no-sandbox", "--disable-dev-shm-usage", "--window-size=1280,900"],
    )


def _new_context(
    browser,
    width: int,
    height: int,
    dpr: int = 1,
    record_video_dir: Path | None = None,
):
    kwargs = {
        "viewport": {"width": width, "height": height},
        "device_scale_factor": dpr,
        "accept_downloads": True,
        "permissions": ["clipboard-read", "clipboard-write"],
    }
    if record_video_dir is not None:
        record_video_dir.mkdir(parents=True, exist_ok=True)
        kwargs["record_video_dir"] = str(record_video_dir)
        kwargs["record_video_size"] = {"width": width, "height": height}
    return browser.new_context(**kwargs)


def _open_fresh_app(
    browser,
    base_url: str,
    width: int,
    height: int,
    dark: bool = False,
    dpr: int = 1,
    record_video_dir: Path | None = None,
):
    ctx = _new_context(browser, width, height, dpr=dpr, record_video_dir=record_video_dir)
    page = ctx.new_page()
    if width < 410:
        try:
            cdp = ctx.new_cdp_session(page)
            win = cdp.send("Browser.getWindowForTarget")
            cdp.send(
                "Browser.setWindowBounds",
                {"windowId": win["windowId"], "bounds": {"width": 800, "height": max(height, 900)}},
            )
            cdp.detach()
        except Exception:
            pass
    err_state = H.attach_error_listeners(page, base_url)
    page.goto(base_url, wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    res = H.agent_exec(page, "update_settings", {"themeMode": "dark" if dark else "light"})
    assert res.get("ok") is True, f"Failed to set themeMode: {res}"
    time.sleep(0.3)
    return ctx, page, err_state


def _reload_page(page):
    page.reload(wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    time.sleep(0.3)


def _dump_semantics(page):
    return page.evaluate("""() => {
        function collect(root, out) {
            for (const el of root.querySelectorAll('*')) {
                const tag = el.tagName ? el.tagName.toLowerCase() : '';
                if (tag === 'flt-semantics' || tag === 'input' || tag === 'textarea' || /^h[1-6]$/.test(tag)) {
                    if (tag === 'input' && el.type === 'submit') continue;
                    const r = el.getBoundingClientRect();
                    const role = el.getAttribute('role') || '';
                    const label = el.getAttribute('aria-label') || '';
                    const hasSemChild = !!el.querySelector('flt-semantics, flt-semantics-container, input, textarea');
                    const txt = !hasSemChild ? (el.textContent || '').trim() : '';
                    const val = typeof el.value === 'string' ? el.value : '';
                    if (role || label || tag === 'input' || tag === 'textarea' || txt) {
                        out.push({
                            tag,
                            id: el.id || '',
                            role,
                            label,
                            text: txt,
                            value: val,
                            checked: el.getAttribute('aria-checked'),
                            selected: el.getAttribute('aria-selected'),
                            disabled: el.getAttribute('aria-disabled'),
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
                if (el.shadowRoot) collect(el.shadowRoot, out);
            }
        }
        const out = [];
        collect(document, out);
        return out;
    }""")


def _node_text(node) -> str:
    return (node.get("label") or node.get("text") or "").strip()


def _visible_semantics_text(page) -> str:
    parts = []
    for n in _dump_semantics(page):
        r = n["rect"]
        if r["w"] <= 0 or r["h"] <= 0:
            continue
        t = _node_text(n)
        if t:
            parts.append(t)
        val = (n.get("value") or "").strip()
        if val and n["tag"] in ("input", "textarea"):
            parts.append(val)
    return "\n".join(parts)


def _find_nodes(page, predicate):
    return [n for n in _dump_semantics(page) if predicate(n)]


def _click_node_center(page, node):
    r = node["rect"]
    page.mouse.click(r["x"] + r["w"] / 2, r["y"] + r["h"] / 2)


def _assert_theme_rgb(page, expect_dark: bool, label: str):
    rgb = H.sample_screenshot_rgb(page, x=6, y=80)
    luma = 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
    if expect_dark:
        assert luma < 60, f"[{label}] Expected Dark bg luma < 60, got rgb={rgb} (luma={luma:.1f})"
    else:
        assert luma > 200, f"[{label}] Expected Light bg luma > 200, got rgb={rgb} (luma={luma:.1f})"


def _assert_clean_copy(text: str, label: str):
    assert re.search(r"\bAi\b", text) is None, f"[{label}] Found lowercase 'Ai' typo in UI copy"
    assert re.search(r"\bRPG\b", text) is None, f"[{label}] Found banned 'RPG' copy in UI"
    assert "NaN" not in text and "Infinity" not in text, f"[{label}] Found NaN/Infinity in UI text"


def _get_bottom_nav_nodes(page, viewport_h: int):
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
    assert tab_name in nav, f"[{label}] Missing bottom nav tab '{tab_name}'; found={list(nav.keys())}"
    _click_node_center(page, nav[tab_name])
    time.sleep(0.35)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _get_dpr(page) -> float:
    try:
        return float(page.evaluate("() => window.devicePixelRatio || 1"))
    except Exception:
        return 1.0


def _scroll_top(page, viewport_w: int, viewport_h: int, x: int | None = None, y: int | None = None):
    dpr = _get_dpr(page)
    page.mouse.move(
        x if x is not None else viewport_w // 2,
        y if y is not None else viewport_h // 2,
    )
    for _ in range(22):
        page.mouse.wheel(0, int(-700 * dpr))
        time.sleep(0.02)
    time.sleep(0.15)


def _scroll_sheet(page, viewport_w: int, viewport_h: int, delta: int = 240, steps: int = 1):
    dpr = _get_dpr(page)
    page.mouse.move(viewport_w // 2, int(viewport_h * 0.62))
    for _ in range(steps):
        page.mouse.wheel(0, int(delta * dpr))
        time.sleep(0.07)
    time.sleep(0.12)


def _exact_label(node, target: str) -> bool:
    lines = [ln.strip() for ln in _node_text(node).splitlines() if ln.strip()]
    return bool(lines) and all(ln == target for ln in lines)


def _find_clickable(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 24,
    scroll_up_first: bool = False,
    exact: bool = False,
    allow_bottom_sheet: bool = False,
    sheet_scroll: bool = False,
    roles=("button", "switch", "checkbox", "radio", "menuitem", "option", "tab"),
    min_y_override: int | None = None,
    max_bottom_override: int | None = None,
    index: int = 0,
    prefer_smallest: bool = True,
):
    dpr = _get_dpr(page)
    if scroll_up_first:
        if sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=-450, steps=5)
        else:
            _scroll_top(page, viewport_w, viewport_h)
    if sheet_scroll:
        min_y = 40
        max_bottom = viewport_h - 6
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        # Account for AppBar (~56px) + pinned Active Workout header (~104px) and bottom nav/SnackBar (~104px)
        min_y = 162
        max_bottom = viewport_h - 104
    if min_y_override is not None:
        min_y = min_y_override
    if max_bottom_override is not None:
        max_bottom = max_bottom_override

    def _matches(n):
        if roles is not None and n["role"] not in roles:
            return False
        t = _node_text(n)
        if not t:
            return False
        return _exact_label(n, text_substring) if exact else (text_substring in t)

    for attempt in range(max_scroll + 1):
        btns = _find_nodes(page, _matches)
        visible = [
            b
            for b in btns
            if b["rect"]["y"] >= min_y
            and b["rect"]["bottom"] <= max_bottom
            and b["rect"]["h"] >= 14
            and b["rect"]["w"] >= 14
        ]
        if visible:
            if prefer_smallest:
                visible.sort(key=lambda n: (n["rect"]["w"] * n["rect"]["h"], n["rect"]["y"]))
            else:
                visible.sort(key=lambda n: (n["rect"]["y"], n["rect"]["x"]))
            return visible[min(index, len(visible) - 1)]
        if btns and attempt == max_scroll and not sheet_scroll:
            in_vp = [
                b for b in btns
                if b["rect"]["y"] >= min_y and b["rect"]["bottom"] <= viewport_h - 4
            ]
            if in_vp:
                in_vp.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
                return in_vp[0]
        if sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=200, steps=1)
        else:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=int(230 * dpr))
            time.sleep(0.1)
    raise AssertionError(
        f"Could not find clickable matching '{text_substring}' (exact={exact}, roles={roles}).\n"
        f"Visible text:\n{_visible_semantics_text(page)[:1400]}"
    )


def _tap_clickable(page, text_substring: str, viewport_w: int, viewport_h: int, **kwargs):
    pick = _find_clickable(page, text_substring, viewport_w, viewport_h, **kwargs)
    _click_node_center(page, pick)
    time.sleep(0.35)
    return pick


def _tap_text_node(page, text_match: str, viewport_w: int, viewport_h: int, **kwargs):
    kwargs["roles"] = None
    return _tap_clickable(page, text_match, viewport_w, viewport_h, **kwargs)


def _find_input_by_label(
    page,
    label_substring: str,
    allow_sheet_scroll: bool = False,
    viewport_w: int = 390,
    viewport_h: int = 844,
):
    for _ in range(6 if allow_sheet_scroll else 3):
        all_visible = _find_nodes(
            page,
            lambda n: (n["tag"] in ("input", "textarea") or n["role"] == "textbox")
            and n["rect"]["w"] > 10
            and n["rect"]["h"] > 10
            and n["rect"]["y"] >= 0
            and n["rect"]["bottom"] <= viewport_h,
        )
        nodes = [
            n for n in all_visible if label_substring.lower() in _node_text(n).lower()
        ]
        if not nodes:
            raw_inputs = [n for n in all_visible if n["tag"] in ("input", "textarea")]
            if len(raw_inputs) == 1:
                nodes = raw_inputs
            elif len(all_visible) == 1:
                nodes = all_visible
        if nodes:
            nodes.sort(
                key=lambda n: (
                    n["tag"] not in ("input", "textarea"),
                    n["rect"]["w"] * n["rect"]["h"],
                )
            )
            return nodes[0]
        if allow_sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=180, steps=1)
        else:
            time.sleep(0.15)
    all_inputs = [
        (n["tag"], n["role"], _node_text(n), n["value"], n["rect"])
        for n in _find_nodes(
            page, lambda n: n["tag"] in ("input", "textarea") or n["role"] == "textbox"
        )
    ]
    raise AssertionError(
        f"Could not find input matching '{label_substring}'. Available: {all_inputs}"
    )


def _type_input_by_label(
    page,
    label_substring: str,
    value: str,
    allow_sheet_scroll: bool = False,
    viewport_w: int = 390,
    viewport_h: int = 844,
):
    target = _find_input_by_label(
        page,
        label_substring,
        allow_sheet_scroll=allow_sheet_scroll,
        viewport_w=viewport_w,
        viewport_h=viewport_h,
    )
    _click_node_center(page, target)
    time.sleep(0.16)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    if value:
        page.keyboard.type(value, delay=8)
    time.sleep(0.28)
    return target


def _wait_for_text(page, needle: str, timeout: float = 10.0) -> str:
    deadline = time.time() + timeout
    last = ""
    while time.time() < deadline:
        last = _visible_semantics_text(page)
        if needle in last:
            return last
        time.sleep(0.15)
    raise AssertionError(f"Timed out waiting for '{needle}' in UI. Snapshot:\n{last[:1400]}")


def _get_snapshot(page):
    res = H.agent_exec(page, "get_full_snapshot", {})
    assert res.get("ok") is True, f"get_full_snapshot failed: {res}"
    return res["data"]


def _get_active_session(page):
    persisted = H.get_persisted_snapshot(page)
    return persisted.get("activeSession") if persisted else None


def _get_active_exercise_ids(page) -> list[str]:
    sess = _get_active_session(page)
    assert sess is not None, "Expected activeSession in persisted snapshot"
    return [e["exerciseId"] for e in sess.get("exercises", [])]


def _get_active_exercise_log(page, exercise_id: str):
    sess = _get_active_session(page)
    assert sess is not None, "Expected activeSession in persisted snapshot"
    for e in sess.get("exercises", []):
        if e["exerciseId"] == exercise_id:
            return e
    return None


def _get_routine_day_exercise_ids(page, routine_id: str, day_id: str) -> list[str]:
    snap = _get_snapshot(page)
    for r in snap.get("routines", []):
        if r["id"] == routine_id:
            for d in r.get("days", []):
                if d["id"] == day_id:
                    return [ex["exerciseId"] for ex in d.get("exercises", [])]
    raise AssertionError(f"Routine {routine_id} / day {day_id} not found")


def _start_push_day_via_ui(page, w: int, h: int, tag: str):
    """Starts Neighborhood Gym PPL -> Push Day through real UI tap."""
    res = H.agent_exec(page, "switch_routine", {"routineId": "routine_ppl_gym"})
    assert res.get("ok") is True, f"[{tag}] switch_routine failed: {res}"
    time.sleep(0.25)
    _wait_for_text(page, "Push Day", timeout=10.0)
    _tap_clickable(
        page,
        "Start workout Push Day",
        w,
        h,
        exact=True,
        max_scroll=12,
        scroll_up_first=True,
        min_y_override=64,
    )
    _wait_for_text(page, "Barbell Bench Press", timeout=10.0)
    time.sleep(0.3)


def _toggle_save_to_routine_switch(page, w: int, h: int):
    """Toggles the 'Also save to routine day' Switch.adaptive inside ActiveAddExerciseSheet."""
    row = _find_clickable(
        page,
        "Also save to routine day",
        w,
        h,
        roles=None,
        allow_bottom_sheet=True,
        sheet_scroll=True,
        max_scroll=4,
    )
    row_mid_y = row["rect"]["y"] + row["rect"]["h"] / 2
    switches = _find_nodes(
        page,
        lambda n: n["role"] in ("switch", "checkbox")
        and 0 <= n["rect"]["x"]
        and n["rect"]["right"] <= w + 4
        and abs((n["rect"]["y"] + n["rect"]["h"] / 2) - row_mid_y) <= 45
        and n["rect"]["w"] >= 16
        and n["rect"]["h"] >= 16,
    )
    if switches:
        switches.sort(key=lambda n: (n["role"] != "switch", -n["rect"]["x"]))
        _click_node_center(page, switches[0])
        time.sleep(0.35)
        return switches[0]
    page.mouse.click(w - 46, row_mid_y)
    time.sleep(0.35)
    return row


def _tap_sheet_exercise_row(page, exercise_name: str, w: int, h: int, expect_clickable: bool = True):
    """Taps an exercise row inside an open bottom sheet (Add Exercise or Busy Gym Swap)."""
    for _ in range(8):
        candidates = _find_nodes(
            page,
            lambda n: exercise_name in _node_text(n)
            and n["tag"] not in ("input", "textarea")
            and n["role"] != "textbox"
            and f"Swap {exercise_name}" not in _node_text(n)
            and 140 <= n["rect"]["y"]
            and n["rect"]["bottom"] <= h - 10
            and n["rect"]["w"] >= 40
            and n["rect"]["h"] >= 14,
        )
        if expect_clickable:
            btns = [c for c in candidates if c["role"] == "button"]
            if btns:
                candidates = btns
        if candidates:
            candidates.sort(key=lambda n: (n["rect"]["y"], n["rect"]["w"] * n["rect"]["h"]))
            _click_node_center(page, candidates[0])
            time.sleep(0.35)
            return candidates[0]
        _scroll_sheet(page, w, h, delta=220, steps=1)
    raise AssertionError(
        f"Could not find sheet exercise row '{exercise_name}'. Visible:\n{_visible_semantics_text(page)[:1400]}"
    )


def _close_open_sheet(page, w: int, h: int):
    time.sleep(0.35)
    for _ in range(3):
        close_btns = _find_nodes(
            page,
            lambda n: n["role"] == "button"
            and _exact_label(n, "Close")
            and 0 <= n["rect"]["y"] <= h - 20
            and n["rect"]["w"] >= 16,
        )
        if close_btns:
            close_btns.sort(key=lambda n: n["rect"]["y"])
            _click_node_center(page, close_btns[0])
        else:
            page.keyboard.press("Escape")
            time.sleep(0.15)
            page.mouse.click(w // 2, 16)
        time.sleep(0.4)
        txt = _visible_semantics_text(page)
        if "Also save to routine day" not in txt and "SUGGESTED ALTERNATIVES" not in txt and "ALL LIBRARY EXERCISES" not in txt:
            return
    page.keyboard.press("Escape")
    time.sleep(0.35)


# ---------------------------------------------------------------------------
# UAT-MW-01: Remove Exercise Confirmation Dialog + Undo SnackBar + Reload
# ---------------------------------------------------------------------------
def test_uat_mw_01_remove_confirm_and_undo(browser, base_url: str):
    print("\n=== UAT-MW-01: Remove Exercise Confirm Dialog + Cancel + Undo SnackBar + Reload ===")
    for w, h, dark in [(360, 800, False), (390, 844, True)]:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)
            _start_push_day_via_ui(page, w, h, tag)

            initial_ids = _get_active_exercise_ids(page)
            initial_routine_ids = _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push")
            assert len(initial_ids) == 5, f"[{tag}] Expected 5 exercises in Push Day, got {initial_ids}"
            assert initial_ids[1] == "ex_incline_db_press", f"[{tag}] Unexpected slot 1: {initial_ids}"

            # 1. Complete working set 1 of Incline Dumbbell Press (index 1) via real UI tap
            _tap_clickable(
                page,
                "Complete set 1 of Incline Dumbbell Press",
                w,
                h,
                exact=True,
                max_scroll=14,
                scroll_up_first=True,
            )
            time.sleep(0.25)
            log_before = _get_active_exercise_log(page, "ex_incline_db_press")
            assert log_before is not None
            completed_before = [s for s in log_before["sets"] if not s.get("isWarmup") and s.get("completed")]
            assert len(completed_before) == 1, f"[{tag}] Expected 1 completed working set, got {completed_before}"
            sets_snapshot_before = [
                (s["setNumber"], s["isWarmup"], s["weightKg"], s["targetReps"], s["completed"])
                for s in log_before["sets"]
            ]

            # Dismiss floating rest timer if present so Undo SnackBar is unobscured (we also test with rest timer in visual QA!)
            # Actually let's KEEP the rest timer visible here first to verify Undo STILL works with active rest timer!

            # 2. Tap Remove button on Incline Dumbbell Press -> Confirmation dialog MUST open
            _tap_clickable(
                page,
                "Remove Incline Dumbbell Press from today",
                w,
                h,
                exact=True,
                max_scroll=12,
                scroll_up_first=True,
            )
            dlg_txt = _wait_for_text(page, "Remove Incline Dumbbell Press?", timeout=6.0)
            assert "1 working set" in dlg_txt, f"[{tag}] Missing completed-set warning in dialog: {dlg_txt}"
            assert "will not change your saved routine" in dlg_txt, (
                f"[{tag}] Missing saved-routine reassurance in dialog: {dlg_txt}"
            )

            # 3. Tap Cancel -> dialog closes & exercise stays at index 1 with completed set intact
            _tap_clickable(
                page,
                "Cancel",
                w,
                h,
                exact=True,
                max_scroll=2,
                allow_bottom_sheet=True,
            )
            time.sleep(0.25)
            assert _get_active_exercise_ids(page) == initial_ids, (
                f"[{tag}] Cancel unexpectedly modified exercise order!"
            )
            log_after_cancel = _get_active_exercise_log(page, "ex_incline_db_press")
            assert len([s for s in log_after_cancel["sets"] if not s.get("isWarmup") and s.get("completed")]) == 1

            # 4. Tap Remove again -> tap destructive 'Remove' -> removed + Undo SnackBar appears
            _tap_clickable(
                page,
                "Remove Incline Dumbbell Press from today",
                w,
                h,
                exact=True,
                max_scroll=10,
                scroll_up_first=False,
            )
            _wait_for_text(page, "Remove Incline Dumbbell Press?", timeout=6.0)
            _tap_clickable(
                page,
                "Remove",
                w,
                h,
                exact=True,
                max_scroll=2,
                allow_bottom_sheet=True,
            )
            snack_txt = _wait_for_text(page, "Removed Incline Dumbbell Press", timeout=5.0)
            assert "Undo" in snack_txt, f"[{tag}] Missing 'Undo' action on SnackBar: {snack_txt}"

            # Gate 3 regression check: when floating RestTimerBar is visible ('Skip' pill near bottom),
            # Undo SnackBar MUST stack cleanly above it with zero overlap!
            undo_nodes = _find_nodes(
                page,
                lambda n: n["role"] == "button" and _exact_label(n, "Undo") and n["rect"]["h"] > 0,
            )
            rest_skip_nodes = _find_nodes(
                page,
                lambda n: n["role"] == "button"
                and _exact_label(n, "Skip")
                and n["rect"]["y"] >= h - 180
                and n["rect"]["bottom"] <= h - 40,
            )
            if undo_nodes and rest_skip_nodes:
                assert undo_nodes[0]["rect"]["bottom"] <= rest_skip_nodes[0]["rect"]["y"] + 2, (
                    f"[{tag}] Regression: Undo SnackBar ({undo_nodes[0]['rect']}) overlaps "
                    f"floating RestTimerBar Skip ({rest_skip_nodes[0]['rect']})!"
                )

            after_remove_ids = _get_active_exercise_ids(page)
            assert "ex_incline_db_press" not in after_remove_ids, (
                f"[{tag}] ex_incline_db_press still present after Confirm Remove: {after_remove_ids}"
            )
            assert len(after_remove_ids) == 4

            # 5. Tap Undo immediately -> restores exact index 1 & exact sets (including completed set!)
            _tap_clickable(
                page,
                "Undo",
                w,
                h,
                exact=True,
                max_scroll=1,
                allow_bottom_sheet=True,
            )
            time.sleep(0.35)
            after_undo_ids = _get_active_exercise_ids(page)
            assert after_undo_ids == initial_ids, (
                f"[{tag}] Undo did not restore exact exercise order! expected={initial_ids}, got={after_undo_ids}"
            )
            log_after_undo = _get_active_exercise_log(page, "ex_incline_db_press")
            sets_snapshot_after = [
                (s["setNumber"], s["isWarmup"], s["weightKg"], s["targetReps"], s["completed"])
                for s in log_after_undo["sets"]
            ]
            assert sets_snapshot_after == sets_snapshot_before, (
                f"[{tag}] Undo altered sets! before={sets_snapshot_before}, after={sets_snapshot_after}"
            )

            # 6. Reload browser -> verify restored exercise + completed set persisted!
            _reload_page(page)
            assert _get_active_exercise_ids(page) == initial_ids, (
                f"[{tag}] Reload lost restored exercise order!"
            )
            log_after_reload = _get_active_exercise_log(page, "ex_incline_db_press")
            assert len([s for s in log_after_reload["sets"] if not s.get("isWarmup") and s.get("completed")]) == 1, (
                f"[{tag}] Reload lost restored completed set!"
            )

            # 7. Remove an exercise with 0 completed sets (Rope Tricep Pushdown, last slot) -> STILL confirms!
            _tap_clickable(
                page,
                "Remove Rope Tricep Pushdown from today",
                w,
                h,
                exact=True,
                max_scroll=28,
                scroll_up_first=True,
            )
            zero_dlg = _wait_for_text(page, "Remove Rope Tricep Pushdown?", timeout=6.0)
            assert "Your saved routine will not be changed." in zero_dlg
            _tap_clickable(
                page,
                "Remove",
                w,
                h,
                exact=True,
                max_scroll=2,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Removed Rope Tricep Pushdown", timeout=5.0)
            assert "ex_cable_tricep_pushdown" not in _get_active_exercise_ids(page)

            # Verify saved routine day was NOT altered by removing mid-workout!
            assert _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push") == initial_routine_ids, (
                f"[{tag}] Mid-workout remove unexpectedly mutated saved routine!"
            )

            # 8. Remove remaining exercises until 1 remains -> last-exercise guard hides remove button!
            for ex_name in [
                "Single-Arm Cable Lateral Raise",
                "Seated Dumbbell Shoulder Press",
                "Incline Dumbbell Press",
            ]:
                _tap_clickable(
                    page,
                    f"Remove {ex_name} from today",
                    w,
                    h,
                    exact=True,
                    max_scroll=18,
                    scroll_up_first=True,
                )
                _wait_for_text(page, f"Remove {ex_name}?", timeout=6.0)
                _tap_clickable(page, "Remove", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
                time.sleep(0.35)

            remaining_ids = _get_active_exercise_ids(page)
            assert remaining_ids == ["ex_barbell_bench_press"], (
                f"[{tag}] Expected only ex_barbell_bench_press remaining, got {remaining_ids}"
            )
            _scroll_top(page, w, h)
            leftover_remove_btns = _find_nodes(
                page,
                lambda n: "Remove Barbell Bench Press from today" in _node_text(n),
            )
            assert not leftover_remove_btns, (
                f"[{tag}] Last-exercise guard failed! Remove button still rendered: {leftover_remove_btns}"
            )

            _assert_clean_copy(_visible_semantics_text(page), f"UAT-MW-01/{tag}")
            H.assert_no_horizontal_overflow(page, w, f"UAT-MW-01/{tag}")
            H.assert_no_runtime_errors(err_state, f"UAT-MW-01/{tag}")
            print(f"  [PASS] UAT-MW-01 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-MW-02: Mid-Workout + Add Exercise (Fuzzy Search, Today-Only vs Save-to-Routine, Re-Add)
# ---------------------------------------------------------------------------
def test_uat_mw_02_add_exercise_fuzzy_and_routine_toggle(browser, base_url: str):
    print("\n=== UAT-MW-02: + Add Exercise (Header Pill & Bottom CTA, Fuzzy Search, Save-to-Routine, Re-Add) ===")
    for w, h, dark in [(360, 800, False), (390, 844, True)]:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)
            _start_push_day_via_ui(page, w, h, tag)

            initial_routine_ids = _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push")
            assert "ex_calf_press" not in initial_routine_ids
            assert "ex_lat_pulldown" not in initial_routine_ids

            # 1. Verify always-accessible header '+ Add' pill is in-viewport with >=36px height and zero right overflow
            header_add = _find_clickable(
                page,
                "Add exercise to active workout",
                w,
                h,
                exact=False,
                max_scroll=1,
                scroll_up_first=True,
                min_y_override=0,
            )
            assert header_add["rect"]["right"] <= w + 1, (
                f"[{tag}] Header '+ Add' pill overflowed viewport {w}: {header_add['rect']}"
            )
            assert header_add["rect"]["h"] >= 36, (
                f"[{tag}] Header '+ Add' touch height < 36px: {header_add['rect']}"
            )

            # 2. Scroll to bottom -> tap prominent '+ Add Exercise' CTA
            _tap_clickable(
                page,
                "Add Exercise",
                w,
                h,
                exact=True,
                max_scroll=34,
                scroll_up_first=True,
                max_bottom_override=h - 104,
            )
            sheet_txt = _wait_for_text(page, "Also save to routine day", timeout=8.0)
            assert "Today only · saved routine stays unchanged" in sheet_txt, (
                f"[{tag}] Switch should default to today-only: {sheet_txt[:800]}"
            )

            # 3. Duplicate prevention: search 'Barbell Bench Press' -> shows 'Added' -> tap does NOT close or duplicate
            _type_input_by_label(page, "Fuzzy search", "Barbell Bench Press", viewport_w=w, viewport_h=h)
            dup_txt = _wait_for_text(page, "Added", timeout=6.0)
            assert "Barbell Bench Press" in dup_txt
            count_before = len(_get_active_exercise_ids(page))
            _tap_sheet_exercise_row(page, "Barbell Bench Press", w, h, expect_clickable=False)
            assert len(_get_active_exercise_ids(page)) == count_before, (
                f"[{tag}] Tapping 'Added' exercise unexpectedly duplicated it!"
            )
            assert "Also save to routine day" in _visible_semantics_text(page), (
                f"[{tag}] Tapping 'Added' exercise unexpectedly dismissed Add sheet!"
            )

            # 4. Muscle filter chip ('Legs') filters out 'Barbell Bench Press'
            _type_input_by_label(page, "Fuzzy search", "", viewport_w=w, viewport_h=h)
            _tap_clickable(
                page,
                "Legs",
                w,
                h,
                exact=True,
                allow_bottom_sheet=True,
                max_scroll=2,
            )
            time.sleep(0.25)
            legs_txt = _visible_semantics_text(page)
            assert "Barbell Bench Press" not in legs_txt, (
                f"[{tag}] 'Legs' filter chip failed to filter out Barbell Bench Press!"
            )
            assert "Squat" in legs_txt or "Leg" in legs_txt or "Calf" in legs_txt
            _tap_clickable(
                page,
                "All",
                w,
                h,
                exact=True,
                allow_bottom_sheet=True,
                max_scroll=2,
            )
            time.sleep(0.2)

            # 5. Empty search state + 'Clear Search' button
            _type_input_by_label(page, "Fuzzy search", "zzzznoexist999", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "No matching exercises found.", timeout=6.0)
            _tap_clickable(
                page,
                "Clear Search",
                w,
                h,
                exact=True,
                allow_bottom_sheet=True,
                sheet_scroll=True,
                max_scroll=3,
            )
            _wait_for_text(page, "Barbell Bench Press", timeout=6.0)

            # 6. Fuzzy search '45 clfp' -> add today-only (switch OFF)
            _type_input_by_label(page, "Fuzzy search", "45 clfp", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "45-Degree Calf Press", timeout=6.0)
            _tap_sheet_exercise_row(page, "45-Degree Calf Press", w, h, expect_clickable=True)
            _wait_for_text(page, "Added 45-Degree Calf Press for today", timeout=6.0)

            assert "ex_calf_press" in _get_active_exercise_ids(page), (
                f"[{tag}] ex_calf_press not added to active session!"
            )
            assert "ex_calf_press" not in _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push"), (
                f"[{tag}] Today-only add unexpectedly modified saved routine!"
            )

            # 7. Tap header '+ Add' pill -> fuzzy search 'lat pull' -> toggle 'Also save to routine day' ON -> add
            _tap_clickable(
                page,
                "Add exercise to active workout",
                w,
                h,
                exact=False,
                max_scroll=2,
                min_y_override=0,
            )
            _wait_for_text(page, "Also save to routine day", timeout=6.0)
            _type_input_by_label(page, "Fuzzy search", "lat pull", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Lat Pulldown", timeout=6.0)
            _toggle_save_to_routine_switch(page, w, h)
            _wait_for_text(page, "Will also be added to Push Day permanently", timeout=6.0)
            _tap_sheet_exercise_row(page, "Lat Pulldown", w, h, expect_clickable=True)
            _wait_for_text(page, "Added Lat Pulldown to today & routine day", timeout=6.0)

            assert "ex_lat_pulldown" in _get_active_exercise_ids(page), (
                f"[{tag}] ex_lat_pulldown not added to active session!"
            )
            assert "ex_lat_pulldown" in _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push"), (
                f"[{tag}] Save-to-routine add did NOT persist ex_lat_pulldown to Push Day template!"
            )

            # 8. Full browser reload -> verify both active additions & routine-save distinction persisted!
            _reload_page(page)
            reloaded_active = _get_active_exercise_ids(page)
            reloaded_routine = _get_routine_day_exercise_ids(page, "routine_ppl_gym", "day_ppl_push")
            assert "ex_calf_press" in reloaded_active and "ex_lat_pulldown" in reloaded_active, (
                f"[{tag}] Reload lost added active exercises: {reloaded_active}"
            )
            assert "ex_lat_pulldown" in reloaded_routine and "ex_calf_press" not in reloaded_routine, (
                f"[{tag}] Reload lost today-only vs save-to-routine distinction: {reloaded_routine}"
            )

            # 9. Remove 45-Degree Calf Press via UI, then RE-ADD it via '+ Add' fuzzy search!
            _tap_clickable(
                page,
                "Remove 45-Degree Calf Press from today",
                w,
                h,
                exact=True,
                max_scroll=32,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Remove 45-Degree Calf Press?", timeout=6.0)
            _tap_clickable(page, "Remove", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            _wait_for_text(page, "Removed 45-Degree Calf Press", timeout=6.0)
            assert "ex_calf_press" not in _get_active_exercise_ids(page)

            _tap_clickable(
                page,
                "Add exercise to active workout",
                w,
                h,
                exact=False,
                max_scroll=2,
                min_y_override=0,
            )
            _wait_for_text(page, "Also save to routine day", timeout=6.0)
            _type_input_by_label(page, "Fuzzy search", "45 clfp", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "45-Degree Calf Press", timeout=6.0)
            _tap_sheet_exercise_row(page, "45-Degree Calf Press", w, h, expect_clickable=True)
            _wait_for_text(page, "Added 45-Degree Calf Press for today", timeout=6.0)
            assert "ex_calf_press" in _get_active_exercise_ids(page), (
                f"[{tag}] Failed to re-add previously removed ex_calf_press!"
            )

            _assert_clean_copy(_visible_semantics_text(page), f"UAT-MW-02/{tag}")
            H.assert_no_horizontal_overflow(page, w, f"UAT-MW-02/{tag}")
            H.assert_no_runtime_errors(err_state, f"UAT-MW-02/{tag}")
            print(f"  [PASS] UAT-MW-02 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-MW-03: Upgraded Busy Gym Swap Sheet (Suggested + Fuzzy Library + Restore + Safety + AI-OFF)
# ---------------------------------------------------------------------------
def test_uat_mw_03_busy_gym_swap_and_restore(browser, base_url: str):
    print("\n=== UAT-MW-03: Busy Gym Swap (Ranked Backups, Full-Library Fuzzy Search, Restore, Injury & AI-OFF) ===")
    for w, h, dark in [(360, 800, False), (390, 844, True)]:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)
            _start_push_day_via_ui(page, w, h, tag)

            # 1. Complete 1 working set of Barbell Bench Press so completed-sets warning renders in swap sheet
            _tap_clickable(
                page,
                "Complete set 1 of Barbell Bench Press",
                w,
                h,
                exact=True,
                max_scroll=10,
                scroll_up_first=True,
            )
            time.sleep(0.25)

            # 2. Open Busy Gym Swap sheet for Barbell Bench Press
            _tap_clickable(
                page,
                "Swap Barbell Bench Press for today",
                w,
                h,
                max_scroll=10,
                scroll_up_first=True,
            )
            swap_txt = _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
            assert "Swap Barbell Bench Press" in swap_txt
            assert "Swaps today only · AI Coach load pre-calculated" in swap_txt
            assert "Swapping replaces 1 logged set in this slot" in swap_txt, (
                f"[{tag}] Missing completed-sets replacement warning banner: {swap_txt[:1000]}"
            )
            # Verify high-relevance chest pressing alternatives appear (e.g. Flat Dumbbell Bench Press / Machine Chest Press)
            assert any(
                alt in swap_txt
                for alt in ("Flat Dumbbell Bench Press", "Machine Chest Press", "Weighted Dip", "Incline Barbell Bench Press")
            ), f"[{tag}] Missing high-relevance chest pressing alternatives: {swap_txt[:1200]}"
            # Verify zero cardio/calf pollution in top suggested alternatives
            suggested_slice = swap_txt.split("ALL LIBRARY EXERCISES")[0]
            assert "Calf Press" not in suggested_slice and "Treadmill" not in suggested_slice, (
                f"[{tag}] Unrelated exercise leaked into SUGGESTED ALTERNATIVES: {suggested_slice}"
            )

            # 3. Tap a suggested alternative (Flat Dumbbell Bench Press) -> verify swap + banner + reload persistence
            _tap_sheet_exercise_row(page, "Flat Dumbbell Bench Press", w, h, expect_clickable=True)
            _wait_for_text(page, "Swapped for today · replaces Barbell Bench Press", timeout=8.0)
            assert _get_active_exercise_ids(page)[0] == "ex_flat_db_press"
            swapped_log = _get_active_exercise_log(page, "ex_flat_db_press")
            assert swapped_log["swappedFromExerciseId"] == "ex_barbell_bench_press"

            _reload_page(page)
            assert _get_active_exercise_ids(page)[0] == "ex_flat_db_press", (
                f"[{tag}] Suggested swap did not survive reload!"
            )
            _wait_for_text(page, "Swapped for today · replaces Barbell Bench Press", timeout=8.0)

            # 4. Tap 1-tap Restore -> restores Barbell Bench Press + banner gone + reload persists!
            _tap_clickable(
                page,
                "Restore",
                w,
                h,
                exact=True,
                max_scroll=10,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Barbell Bench Press", timeout=8.0)
            assert _get_active_exercise_ids(page)[0] == "ex_barbell_bench_press"
            restored_log = _get_active_exercise_log(page, "ex_barbell_bench_press")
            assert not restored_log.get("swappedFromExerciseId")
            _reload_page(page)
            assert _get_active_exercise_ids(page)[0] == "ex_barbell_bench_press"

            # 5. Open Swap again -> use inline Fuzzy Search '45 clfp' to swap to ANY arbitrary library exercise!
            _tap_clickable(
                page,
                "Swap Barbell Bench Press for today",
                w,
                h,
                max_scroll=10,
                scroll_up_first=True,
            )
            _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
            _type_input_by_label(page, "Search all", "45 clfp", viewport_w=w, viewport_h=h)
            search_txt = _wait_for_text(page, "SEARCH RESULTS", timeout=6.0)
            assert "45-Degree Calf Press" in search_txt, (
                f"[{tag}] Fuzzy search '45 clfp' did not find 45-Degree Calf Press: {search_txt[:1000]}"
            )
            _tap_sheet_exercise_row(page, "45-Degree Calf Press", w, h, expect_clickable=True)
            _wait_for_text(page, "Swapped for today · replaces Barbell Bench Press", timeout=8.0)
            assert _get_active_exercise_ids(page)[0] == "ex_calf_press", (
                f"[{tag}] Arbitrary library swap to ex_calf_press failed: {_get_active_exercise_ids(page)}"
            )

            # Verify arbitrary swap persists across full reload!
            _reload_page(page)
            assert _get_active_exercise_ids(page)[0] == "ex_calf_press", (
                f"[{tag}] Arbitrary swap did not survive browser reload!"
            )

            # 6. Duplicate-Restore SnackBar feedback: re-add Barbell Bench Press -> tap Restore -> SnackBar feedback
            _tap_clickable(
                page,
                "Add exercise to active workout",
                w,
                h,
                exact=False,
                max_scroll=2,
                min_y_override=0,
            )
            _wait_for_text(page, "Also save to routine day", timeout=6.0)
            _type_input_by_label(page, "Fuzzy search", "Barbell Bench Press", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Barbell Bench Press", timeout=6.0)
            _tap_sheet_exercise_row(page, "Barbell Bench Press", w, h, expect_clickable=True)
            _wait_for_text(page, "Added Barbell Bench Press for today", timeout=6.0)

            _tap_clickable(
                page,
                "Restore",
                w,
                h,
                exact=True,
                max_scroll=10,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Barbell Bench Press is already in today's workout", timeout=6.0)
            assert _get_active_exercise_ids(page)[0] == "ex_calf_press"

            # Remove duplicate Barbell Bench Press -> now Restore succeeds cleanly!
            _tap_clickable(
                page,
                "Remove Barbell Bench Press from today",
                w,
                h,
                exact=True,
                max_scroll=30,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Remove Barbell Bench Press?", timeout=6.0)
            _tap_clickable(page, "Remove", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            _wait_for_text(page, "Removed Barbell Bench Press", timeout=6.0)

            _tap_clickable(
                page,
                "Restore",
                w,
                h,
                exact=True,
                max_scroll=10,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Barbell Bench Press", timeout=8.0)
            assert _get_active_exercise_ids(page)[0] == "ex_barbell_bench_press"

            # 7. Honest Injury Safety Badges + Excluded Badge + AI-OFF Parity
            res_inj = H.agent_exec(
                page,
                "update_profile",
                {
                    "activeInjuries": [
                        {"region": "knee", "side": "right", "severity": 4, "notes": "Patellar tendon soreness"}
                    ],
                    "excludedExerciseIds": ["ex_leg_extension"],
                },
            )
            assert res_inj.get("ok") is True, f"[{tag}] update_profile injury failed: {res_inj}"
            # Add Barbell Back Squat mid-workout to inspect its knee-injury Swap sheet
            _tap_clickable(
                page,
                "Add exercise to active workout",
                w,
                h,
                exact=False,
                max_scroll=2,
                min_y_override=0,
            )
            _wait_for_text(page, "Also save to routine day", timeout=6.0)
            _type_input_by_label(page, "Fuzzy search", "Leg Extension", viewport_w=w, viewport_h=h)
            ext_txt = _wait_for_text(page, "Machine Leg Extension", timeout=6.0)
            assert "Excluded" in ext_txt, f"[{tag}] Missing 'Excluded' badge in Add Exercise picker: {ext_txt[:1000]}"
            _type_input_by_label(page, "Fuzzy search", "Barbell Back Squat", viewport_w=w, viewport_h=h)
            sq_txt = _wait_for_text(page, "Barbell Back Squat", timeout=6.0)
            assert "Injury Caution" in sq_txt or "Injury Avoid" in sq_txt, (
                f"[{tag}] Missing injury warning badge on Barbell Back Squat in Add picker: {sq_txt[:1000]}"
            )
            _tap_sheet_exercise_row(page, "Barbell Back Squat", w, h, expect_clickable=True)
            _wait_for_text(page, "Added Barbell Back Squat for today", timeout=6.0)

            # Open Swap sheet on Barbell Back Squat -> verify honest badges!
            _tap_clickable(
                page,
                "Swap Barbell Back Squat for today",
                w,
                h,
                max_scroll=32,
                scroll_up_first=True,
            )
            sq_swap_txt = _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
            assert "Injury Safe" in sq_swap_txt or "Injury Caution" in sq_swap_txt, (
                f"[{tag}] Expected injury badges in Squat swap sheet: {sq_swap_txt[:1200]}"
            )
            _close_open_sheet(page, w, h)

            # Toggle AI OFF -> verify Swap sheet subtitle & previous-workout mode!
            res_ai_off = H.agent_exec(page, "update_settings", {"aiRecommendationsEnabled": False})
            assert res_ai_off.get("ok") is True
            time.sleep(0.25)
            _tap_clickable(
                page,
                "Swap Barbell Bench Press for today",
                w,
                h,
                max_scroll=12,
                scroll_up_first=True,
            )
            ai_off_txt = _wait_for_text(page, "Uses previous workout numbers", timeout=8.0)
            assert "AI Coach load pre-calculated" not in ai_off_txt, (
                f"[{tag}] AI-OFF swap sheet still says 'AI Coach load pre-calculated'!"
            )
            _close_open_sheet(page, w, h)

            _assert_clean_copy(_visible_semantics_text(page), f"UAT-MW-03/{tag}")
            H.assert_no_horizontal_overflow(page, w, f"UAT-MW-03/{tag}")
            H.assert_no_runtime_errors(err_state, f"UAT-MW-03/{tag}")
            print(f"  [PASS] UAT-MW-03 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-MW-04: Bombadil Autonomous Mid-Workout Explorer (4 viewports/themes)
# ---------------------------------------------------------------------------
def test_uat_mw_04_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-MW-04: Bombadil Autonomous Mid-Workout Explorer (360x800 & 390x844 Light & Dark) ===")
    configs = [
        (360, 800, False, 1701),
        (360, 800, True, 1702),
        (390, 844, False, 1703),
        (390, 844, True, 1704),
    ]
    fuzzy_queries = ["45 clfp", "lat pull", "bench", "curl", "squat", "zzzz_none", ""]

    for w, h, dark, seed in configs:
        tag = f"bombadil-{w}x{h}-{'dark' if dark else 'light'}"
        rng = random.Random(seed)
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        trace = []
        try:
            _start_push_day_via_ui(page, w, h, tag)
            steps = 14
            for step in range(steps):
                action = rng.choice([
                    "add_sheet_fuzz",
                    "swap_sheet_fuzz",
                    "remove_cancel_or_undo",
                    "tab_wander_or_reload",
                ])

                # Ensure we're on Workout tab before mid-workout actions
                if action != "tab_wander_or_reload":
                    if _get_bottom_nav_nodes(page, h):
                        _tap_bottom_tab(page, "Workout", w, h, f"{tag}/s{step}")

                if action == "add_sheet_fuzz":
                    _tap_clickable(
                        page,
                        "Add exercise to active workout",
                        w,
                        h,
                        exact=False,
                        max_scroll=2,
                        min_y_override=0,
                    )
                    _wait_for_text(page, "Also save to routine day", timeout=6.0)
                    q = rng.choice(fuzzy_queries)
                    _type_input_by_label(page, "Fuzzy search", q, viewport_w=w, viewport_h=h)
                    trace.append(f"{step}: ADD_FUZZ q='{q}'")
                    txt_s = _visible_semantics_text(page)
                    _assert_clean_copy(txt_s, f"{tag}/s{step}/add")
                    H.assert_no_horizontal_overflow(page, w, f"{tag}/s{step}/add")
                    if rng.random() < 0.45 and q in ("45 clfp", "lat pull", "curl"):
                        time.sleep(0.3)
                        rows = _find_nodes(
                            page,
                            lambda n: n["role"] == "button"
                            and n["rect"]["y"] >= 260
                            and n["rect"]["bottom"] <= h - 16
                            and n["rect"]["w"] >= w * 0.65
                            and n["rect"]["h"] >= 48
                            and "Clear Search" not in _node_text(n),
                        )
                        if rows:
                            _click_node_center(page, rows[0])
                            time.sleep(0.4)
                            trace.append(f"{step}: ADD_PICK")
                        if "Also save to routine day" in _visible_semantics_text(page):
                            _close_open_sheet(page, w, h)
                    else:
                        _close_open_sheet(page, w, h)

                elif action == "swap_sheet_fuzz":
                    _scroll_top(page, w, h)
                    swap_btns = _find_nodes(
                        page,
                        lambda n: n["role"] == "button"
                        and "Swap " in _node_text(n)
                        and "for today" in _node_text(n)
                        and 165 <= n["rect"]["y"] <= h - 104,
                    )
                    if not swap_btns:
                        H.scroll_down(page, w, h, steps=2, delta=220)
                        swap_btns = _find_nodes(
                            page,
                            lambda n: n["role"] == "button"
                            and "Swap " in _node_text(n)
                            and "for today" in _node_text(n)
                            and 165 <= n["rect"]["y"] <= h - 104,
                        )
                    if swap_btns:
                        pick = rng.choice(swap_btns)
                        _click_node_center(page, pick)
                        _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
                        time.sleep(0.35)
                        mode = rng.choice(["suggested", "fuzzy", "dismiss"])
                        trace.append(f"{step}: SWAP_{mode.upper()}")
                        if mode == "fuzzy":
                            q = rng.choice(["45 clfp", "lat pull", "curl", "zzzz_none"])
                            _type_input_by_label(page, "Search all", q, viewport_w=w, viewport_h=h)
                            time.sleep(0.3)
                            _assert_clean_copy(_visible_semantics_text(page), f"{tag}/s{step}/swap-fuzzy")
                        if mode in ("suggested", "fuzzy"):
                            rows = _find_nodes(
                                page,
                                lambda n: n["role"] == "button"
                                and n["rect"]["y"] >= 260
                                and n["rect"]["bottom"] <= h - 16
                                and n["rect"]["w"] >= w * 0.65
                                and n["rect"]["h"] >= 48
                                and "Clear Search" not in _node_text(n),
                            )
                            if rows:
                                _click_node_center(page, rows[0])
                                time.sleep(0.4)
                            if any(
                                k in _visible_semantics_text(page)
                                for k in ("SUGGESTED ALTERNATIVES", "ALL LIBRARY EXERCISES", "SEARCH RESULTS", "No matching exercises found.")
                            ):
                                _close_open_sheet(page, w, h)
                        else:
                            _close_open_sheet(page, w, h)
                    # Sometimes tap Restore if visible
                    restore_btns = _find_nodes(
                        page,
                        lambda n: n["role"] == "button"
                        and _exact_label(n, "Restore")
                        and 165 <= n["rect"]["y"] <= h - 104,
                    )
                    if restore_btns and rng.random() < 0.5:
                        _click_node_center(page, restore_btns[0])
                        time.sleep(0.35)
                        trace.append(f"{step}: RESTORE")

                elif action == "remove_cancel_or_undo":
                    active_ids = _get_active_exercise_ids(page)
                    if len(active_ids) > 2:
                        _scroll_top(page, w, h)
                        H.scroll_down(page, w, h, steps=1, delta=220)
                        rm_btns = _find_nodes(
                            page,
                            lambda n: n["role"] == "button"
                            and _node_text(n).startswith("Remove ")
                            and "from today" in _node_text(n)
                            and 165 <= n["rect"]["y"] <= h - 104,
                        )
                        if rm_btns:
                            _click_node_center(page, rm_btns[0])
                            time.sleep(0.3)
                            if rng.random() < 0.45:
                                _tap_clickable(page, "Cancel", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
                                trace.append(f"{step}: REMOVE_CANCEL")
                            else:
                                _tap_clickable(page, "Remove", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
                                time.sleep(0.25)
                                trace.append(f"{step}: REMOVE_CONFIRM")
                                if rng.random() < 0.75:
                                    undo_btns = _find_nodes(
                                        page,
                                        lambda n: n["role"] == "button" and _exact_label(n, "Undo"),
                                    )
                                    if undo_btns:
                                        _click_node_center(page, undo_btns[0])
                                        time.sleep(0.3)
                                        trace.append(f"{step}: UNDO")

                else:
                    if rng.random() < 0.35:
                        _reload_page(page)
                        trace.append(f"{step}: RELOAD")
                    else:
                        tab = rng.choice(BOTTOM_TABS)
                        if _get_bottom_nav_nodes(page, h):
                            _tap_bottom_tab(page, tab, w, h, f"{tag}/s{step}")
                            trace.append(f"{step}: TAB_{tab}")

                # Enforce strict temporal invariants on EVERY step
                txt = _visible_semantics_text(page)
                assert len(txt) > 20, f"[{tag}/s{step}] Blank UI detected!"
                _assert_clean_copy(txt, f"{tag}/s{step}")
                H.assert_no_horizontal_overflow(page, w, f"{tag}/s{step}")
                H.assert_no_runtime_errors(err_state, f"{tag}/s{step}")

                # Data-model invariants: >= 1 active exercise, zero duplicates in session or routine templates
                active_ids = _get_active_exercise_ids(page)
                assert len(active_ids) >= 1, f"[{tag}/s{step}] Active session became empty!"
                assert len(active_ids) == len(set(active_ids)), (
                    f"[{tag}/s{step}] Duplicate exerciseIds in active session: {active_ids}"
                )
                snap = _get_snapshot(page)
                for r in snap.get("routines", []):
                    for d in r.get("days", []):
                        d_ids = [ex["exerciseId"] for ex in d.get("exercises", [])]
                        assert len(d_ids) == len(set(d_ids)), (
                            f"[{tag}/s{step}] Duplicate exerciseIds in routine {r['id']}/{d['id']}: {d_ids}"
                        )

            print(f"  [PASS] {tag} ({steps} autonomous steps, 0 invariant violations)")
        except Exception as exc:
            print(f"  [FAIL] {tag}: {exc}\n  Trace: {trace[-10:]}")
            raise
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# Gate 3 Visual QA Capture: 2x-DPR PNGs (360x800 & 390x844 Light & Dark) + .webm Videos
# ---------------------------------------------------------------------------
def capture_visual_qa_previews(browser, base_url: str):
    print(f"\n=== Capturing Gate 3 Visual QA Screenshots & Walkthrough Videos to {PREVIEW_DIR} ===")
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    for old in PREVIEW_DIR.glob("*"):
        if old.is_file():
            old.unlink()

    with tempfile.TemporaryDirectory(prefix="idgaf_preview_midwk_") as tmpdir:
        tmp = Path(tmpdir)
        combos = [
            (360, 800, False, "360x800_light", True),
            (360, 800, True, "360x800_dark", True),
            (390, 844, False, "390x844_light", True),
            (390, 844, True, "390x844_dark", True),
        ]
        captured_files = []

        for w, h, dark, suffix, record_video in combos:
            vid_dir = tmp / f"vid_{suffix}" if record_video else None
            ctx, page, err_state = _open_fresh_app(
                browser,
                base_url,
                w,
                h,
                dark=dark,
                dpr=2,
                record_video_dir=vid_dir,
            )
            video_obj = page.video if record_video else None
            try:
                _assert_theme_rgb(page, dark, f"preview/{suffix}")
                _start_push_day_via_ui(page, w, h, suffix)

                # 01: Active Workout header (+ Add pill) + Exercise Card (Swap pill + X remove icon)
                _scroll_top(page, w, h)
                H.scroll_down(page, w, h, steps=1, delta=int((320 if h <= 800 else 280) * _get_dpr(page)))
                time.sleep(0.35)
                p1 = PREVIEW_DIR / f"01_active_workout_header_cards_{suffix}.png"
                page.screenshot(path=str(p1))
                captured_files.append(p1.name)

                # Complete 1 working set on Barbell Bench Press -> shows completed set + triggers rest timer
                _tap_clickable(
                    page,
                    "Complete set 1 of Barbell Bench Press",
                    w,
                    h,
                    exact=True,
                    max_scroll=10,
                    scroll_up_first=True,
                )
                time.sleep(0.3)

                # 02: Explicit Remove Exercise confirmation dialog (with 1 completed set warning)
                _tap_clickable(
                    page,
                    "Remove Barbell Bench Press from today",
                    w,
                    h,
                    exact=True,
                    max_scroll=8,
                    scroll_up_first=True,
                )
                _wait_for_text(page, "Remove Barbell Bench Press?", timeout=6.0)
                time.sleep(0.3)
                p2 = PREVIEW_DIR / f"02_remove_confirm_dialog_{suffix}.png"
                page.screenshot(path=str(p2))
                captured_files.append(p2.name)

                # 03: Confirm Remove -> capture Undo SnackBar immediately, then tap Undo!
                _tap_clickable(page, "Remove", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
                _wait_for_text(page, "Removed Barbell Bench Press", timeout=5.0)
                time.sleep(0.2)
                p3 = PREVIEW_DIR / f"03_remove_undo_snackbar_{suffix}.png"
                page.screenshot(path=str(p3))
                captured_files.append(p3.name)

                _tap_clickable(page, "Undo", w, h, exact=True, max_scroll=1, allow_bottom_sheet=True)
                _wait_for_text(page, "Barbell Bench Press", timeout=6.0)
                time.sleep(0.3)

                # 04: Scroll to bottom -> capture prominent full-width '+ Add Exercise' CTA clearly above bottom nav
                _find_clickable(
                    page,
                    "Add Exercise",
                    w,
                    h,
                    exact=True,
                    max_scroll=36,
                    scroll_up_first=True,
                    max_bottom_override=h - 104,
                )
                time.sleep(0.3)
                p4 = PREVIEW_DIR / f"04_bottom_add_exercise_cta_{suffix}.png"
                page.screenshot(path=str(p4))
                captured_files.append(p4.name)

                # 05: Open '+ Add Exercise' sheet -> Fuzzy Search '45 clfp' (today-only)
                _tap_clickable(
                    page,
                    "Add Exercise",
                    w,
                    h,
                    exact=True,
                    max_scroll=4,
                    max_bottom_override=h - 90,
                )
                _wait_for_text(page, "Also save to routine day", timeout=6.0)
                _type_input_by_label(page, "Fuzzy search", "45 clfp", viewport_w=w, viewport_h=h)
                _wait_for_text(page, "45-Degree Calf Press", timeout=6.0)
                time.sleep(0.3)
                p5 = PREVIEW_DIR / f"05_add_exercise_fuzzy_search_{suffix}.png"
                page.screenshot(path=str(p5))
                captured_files.append(p5.name)

                # 06: Toggle 'Also save to routine day' ON + fuzzy search 'lat pull'
                _type_input_by_label(page, "Fuzzy search", "lat pull", viewport_w=w, viewport_h=h)
                _wait_for_text(page, "Lat Pulldown", timeout=6.0)
                _toggle_save_to_routine_switch(page, w, h)
                _wait_for_text(page, "Will also be added to Push Day permanently", timeout=6.0)
                time.sleep(0.3)
                p6 = PREVIEW_DIR / f"06_add_exercise_save_routine_on_{suffix}.png"
                page.screenshot(path=str(p6))
                captured_files.append(p6.name)
                _close_open_sheet(page, w, h)

                # 07: Busy Gym Swap sheet on Barbell Bench Press (completed-sets warning + ranked SUGGESTED ALTERNATIVES)
                _tap_clickable(
                    page,
                    "Swap Barbell Bench Press for today",
                    w,
                    h,
                    max_scroll=12,
                    scroll_up_first=True,
                )
                _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
                time.sleep(0.35)
                p7 = PREVIEW_DIR / f"07_busy_gym_swap_suggested_{suffix}.png"
                page.screenshot(path=str(p7))
                captured_files.append(p7.name)

                # 08: Busy Gym Swap sheet -> Inline full-library Fuzzy Search '45 clfp'
                _type_input_by_label(page, "Search all", "45 clfp", viewport_w=w, viewport_h=h)
                _wait_for_text(page, "SEARCH RESULTS", timeout=6.0)
                _wait_for_text(page, "45-Degree Calf Press", timeout=6.0)
                time.sleep(0.3)
                p8 = PREVIEW_DIR / f"08_busy_gym_swap_fuzzy_search_{suffix}.png"
                page.screenshot(path=str(p8))
                captured_files.append(p8.name)

                # 09: Tap 45-Degree Calf Press -> Active card showing 'Swapped for today · replaces Barbell Bench Press' + Restore
                _tap_sheet_exercise_row(page, "45-Degree Calf Press", w, h, expect_clickable=True)
                _wait_for_text(page, "Swapped for today · replaces Barbell Bench Press", timeout=8.0)
                _scroll_top(page, w, h)
                H.scroll_down(page, w, h, steps=1, delta=int((320 if h <= 800 else 280) * _get_dpr(page)))
                time.sleep(0.35)
                p9 = PREVIEW_DIR / f"09_swapped_card_restore_banner_{suffix}.png"
                page.screenshot(path=str(p9))
                captured_files.append(p9.name)

                # 10: Active moderate knee injury + Excluded lift -> Busy Gym Swap sheet on Squat showing honest safety badges
                H.agent_exec(
                    page,
                    "update_profile",
                    {
                        "activeInjuries": [
                            {"region": "knee", "side": "right", "severity": 4, "notes": "Patellar soreness"}
                        ],
                        "excludedExerciseIds": ["ex_leg_extension"],
                    },
                )
                _tap_clickable(
                    page,
                    "Add exercise to active workout",
                    w,
                    h,
                    exact=False,
                    max_scroll=2,
                    min_y_override=0,
                )
                _wait_for_text(page, "Also save to routine day", timeout=6.0)
                _type_input_by_label(page, "Fuzzy search", "Barbell Back Squat", viewport_w=w, viewport_h=h)
                _wait_for_text(page, "Barbell Back Squat", timeout=6.0)
                _tap_sheet_exercise_row(page, "Barbell Back Squat", w, h, expect_clickable=True)
                _wait_for_text(page, "Added Barbell Back Squat for today", timeout=6.0)

                _tap_clickable(
                    page,
                    "Swap Barbell Back Squat for today",
                    w,
                    h,
                    max_scroll=32,
                    scroll_up_first=True,
                )
                _wait_for_text(page, "SUGGESTED ALTERNATIVES", timeout=8.0)
                time.sleep(0.35)
                p10 = PREVIEW_DIR / f"10_swap_sheet_injury_badges_{suffix}.png"
                page.screenshot(path=str(p10))
                captured_files.append(p10.name)
                _close_open_sheet(page, w, h)

                H.assert_no_runtime_errors(err_state, f"preview/{suffix}")
                print(f"  [CAPTURED] 10 PNGs for {suffix}")
            finally:
                ctx.close()
                if video_obj is not None:
                    raw_vid = Path(video_obj.path())
                    if raw_vid.exists():
                        dest_vid = PREVIEW_DIR / f"walkthrough_{suffix}.webm"
                        shutil.copy2(raw_vid, dest_vid)
                        captured_files.append(dest_vid.name)
                        print(f"  [CAPTURED] Video {dest_vid.name} ({dest_vid.stat().st_size} bytes)")

        print(f"Total captured preview artifacts: {len(captured_files)} in {PREVIEW_DIR}")


def main():
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Mid-Workout Management")
    parser.add_argument("--only", choices=["remove", "add", "swap", "bombadil", "preview"], default=None)
    parser.add_argument("--skip-preview", action="store_true")
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    print(f"Running Gate 2 Mid-Workout Management UAT against {base_url}")
    try:
        with sync_playwright() as pw:
            browser = _launch_browser(pw)
            try:
                if args.only in (None, "remove"):
                    test_uat_mw_01_remove_confirm_and_undo(browser, base_url)
                if args.only in (None, "add"):
                    test_uat_mw_02_add_exercise_fuzzy_and_routine_toggle(browser, base_url)
                if args.only in (None, "swap"):
                    test_uat_mw_03_busy_gym_swap_and_restore(browser, base_url)
                if args.only in (None, "bombadil"):
                    test_uat_mw_04_bombadil_explorer(browser, base_url)
                if args.only == "preview" or (args.only is None and not args.skip_preview):
                    capture_visual_qa_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()
    print("\nALL GATE 2 MID-WORKOUT MANAGEMENT UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
