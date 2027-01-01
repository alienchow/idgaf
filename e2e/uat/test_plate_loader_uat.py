"""Gate 2 Live Playwright + Bombadil UAT Suite for Configurable Equipment Base Weight
& Minimum-Plate Optimizer (IDGAF / IronIQ).

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`
served via Python `http.server` (or `IRONIQ_BASE_URL`).

Covers across `360x800` & `390x844`, Light & Dark:
- UAT-PL-01: Active Workout — 45-Degree Leg Press (Default 47 kg Sled -> One-Thumb
  Stepper -> 200 kg Ergonomic 197 kg -> Venue Base Edit 53 kg -> Live Recalc of
  Stepper, Plate Breakdown, Active Sets & Coach AI Targets -> Full Reload Persistence
  -> Reset to Default 47 kg -> Reload Verification + Non-Plate-Loaded Clutter Guard)
- UAT-PL-02: Exercise Library Detail Sheet — Barbell Back Squat (20 kg Bar),
  Smith Machine Squat (9 kg Smith Bar via real Custom Exercise creation),
  Seated Calf Raise Machine (15 kg Lever, single peg), Non-Plate-Loaded Dumbbell /
  Cable / Selectorized Machine lifts (base-weight editor MUST NOT clutter them!),
  WeightUnit.lb default round-trip & validation, and Agent Bridge `set_exercise_base_weight`
  + 1-tap `revert_audit_entry`.
- UAT-PL-03: Bombadil Autonomous Property-Based Explorer — randomized multi-step
  exploration across Active Workout plate chips / One-Thumb / Base Weight Editor /
  Exercise Library / tabs in `360x800` & `390x844` Light & Dark enforcing zero
  runtime/console/overflow/copy/blank-screen/math invariant violations on every step.
- Gate 3 Visual QA Capture:
  2x-DPR PNGs across all 4 `(360x800, 390x844) x (Light, Dark)` combos + `.webm`
  walkthrough videos under:
  `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_plate_loader/`.
"""

import argparse
import functools
import http.server
import json
import math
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
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_plate_loader"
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


def _is_aligned(weight_kg: float, base_kg: float, step_kg: float, tol: float = 0.02) -> bool:
    if weight_kg < base_kg - tol:
        return False
    rem = (weight_kg - base_kg) % step_kg
    return rem < tol or (step_kg - rem) < tol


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
    time.sleep(0.4)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _ensure_on_shell(page, viewport_w: int, viewport_h: int, label: str = ""):
    for _ in range(6):
        if _get_bottom_nav_nodes(page, viewport_h):
            return
        close_btns = _find_nodes(
            page,
            lambda n: n["role"] == "button"
            and any(tok in _node_text(n) for tok in ("Close form video", "Back"))
            and n["rect"]["y"] < 140
            and n["rect"]["w"] >= 16,
        )
        if close_btns:
            _click_node_center(page, close_btns[0])
            time.sleep(0.4)
        else:
            page.mouse.click(viewport_w // 2, 16)
            time.sleep(0.4)
    assert _get_bottom_nav_nodes(page, viewport_h), f"[{label}] Failed to return to main shell"


def _scroll_top(page, viewport_w: int, viewport_h: int, x: int | None = None, y: int | None = None):
    page.mouse.move(
        x if x is not None else viewport_w // 2,
        y if y is not None else viewport_h // 2,
    )
    for _ in range(18):
        page.mouse.wheel(0, -600)
        time.sleep(0.02)
    time.sleep(0.15)


def _scroll_sheet(page, viewport_w: int, viewport_h: int, delta: int = 240, steps: int = 1):
    page.mouse.move(viewport_w // 2, int(viewport_h * 0.62))
    for _ in range(steps):
        page.mouse.wheel(0, delta)
        time.sleep(0.08)
    time.sleep(0.12)


def _exact_label(node, target: str) -> bool:
    lines = [ln.strip() for ln in _node_text(node).splitlines() if ln.strip()]
    return bool(lines) and all(ln == target for ln in lines)


def _find_clickable(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 16,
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
    if scroll_up_first:
        if sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=-400, steps=5)
        else:
            _scroll_top(page, viewport_w, viewport_h)
    if sheet_scroll:
        min_y = 40
        max_bottom = viewport_h - 6
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        min_y = 48
        max_bottom = viewport_h - 96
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
                if b["rect"]["y"] >= 0 and b["rect"]["bottom"] <= viewport_h + 2
            ]
            if in_vp:
                in_vp.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
                return in_vp[0]
        if sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=200, steps=1)
        else:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
            time.sleep(0.12)
    raise AssertionError(
        f"Could not find clickable matching '{text_substring}' (exact={exact}, roles={roles}).\n"
        f"Visible text:\n{_visible_semantics_text(page)[:1200]}"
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
    for _ in range(6 if allow_sheet_scroll else 2):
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
    time.sleep(0.18)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    if value:
        page.keyboard.type(value, delay=8)
    time.sleep(0.25)
    return target


def _read_input_value_by_label(
    page,
    label_substring: str,
    viewport_w: int = 390,
    viewport_h: int = 844,
) -> str:
    node = _find_input_by_label(
        page,
        label_substring,
        allow_sheet_scroll=False,
        viewport_w=viewport_w,
        viewport_h=viewport_h,
    )
    val = (node.get("value") or "").strip()
    if val:
        return val
    # Flutter semantics sometimes embeds value in text or aria-label lines
    txt = (node.get("text") or "").strip()
    if txt:
        return txt
    # Fall back to reading focused/attached HTML input elements inside Flutter glass pane
    dom_vals = page.evaluate("""(substr) => {
        const out = [];
        function walk(root) {
            for (const el of root.querySelectorAll('input, textarea')) {
                const lbl = (el.getAttribute('aria-label') || '').toLowerCase();
                const r = el.getBoundingClientRect();
                if (r.width > 0 && r.height > 0) {
                    out.push({lbl, val: el.value || ''});
                }
            }
            for (const el of root.querySelectorAll('*')) {
                if (el.shadowRoot) walk(el.shadowRoot);
            }
        }
        walk(document);
        const hit = out.find(o => o.lbl.includes(substr.toLowerCase()));
        return hit ? hit.val : (out.length === 1 ? out[0].val : '');
    }""", label_substring)
    return (dom_vals or "").strip()


def _read_onethumb_proposed_weight(page) -> float:
    """Reads the live proposed weight from the pinned 'Confirm Set · <W> kg × <R>' CTA."""
    for _ in range(10):
        txt = _visible_semantics_text(page)
        m = re.search(r"Confirm Set · ([0-9]+(?:\.[0-9]+)?)\s*(?:kg|lb)", txt)
        if m:
            return float(m.group(1))
        time.sleep(0.15)
    raise AssertionError(
        f"Could not read proposed weight from Confirm Set CTA. Text:\n{_visible_semantics_text(page)[:1000]}"
    )


def _wait_for_text(page, needle: str, timeout: float = 12.0) -> str:
    deadline = time.time() + timeout
    last = ""
    while time.time() < deadline:
        last = _visible_semantics_text(page)
        if needle in last:
            return last
        time.sleep(0.2)
    raise AssertionError(f"Timed out waiting for '{needle}' in UI. Snapshot:\n{last[:1200]}")


def _start_full_body_a_workout_via_ui(page, w: int, h: int, tag: str):
    """Switches to Full Body 3-Day (Station 1: 45-Degree Leg Press, Station 2: Incline DB Press)
    and starts Full Body A through real UI taps."""
    _tap_bottom_tab(page, "Routines", w, h, tag)
    time.sleep(0.3)
    _tap_clickable(
        page,
        "Activate routine Full Body 3-Day",
        w,
        h,
        exact=True,
        max_scroll=14,
        scroll_up_first=True,
    )
    time.sleep(0.35)
    _tap_bottom_tab(page, "Workout", w, h, tag)
    _wait_for_text(page, "Full Body A", timeout=10.0)
    _tap_clickable(
        page,
        "Start workout Full Body A",
        w,
        h,
        exact=True,
        max_scroll=6,
        scroll_up_first=True,
    )
    _wait_for_text(page, "45-Degree Leg Press", timeout=10.0)
    time.sleep(0.35)


def _get_snapshot(page):
    res = H.agent_exec(page, "get_full_snapshot", {})
    assert res.get("ok") is True, f"get_full_snapshot failed: {res}"
    return res["data"]


def _get_active_leg_press_sets(page):
    for _ in range(15):
        persisted = H.get_persisted_snapshot(page)
        session = persisted.get("activeSession") if persisted else None
        if session is not None:
            for ex in session.get("exercises", []):
                if ex.get("exerciseId") == "ex_leg_press":
                    return ex.get("sets", [])
        time.sleep(0.15)
    raise AssertionError("ex_leg_press not found in persisted activeSession")


def _search_library_and_open(page, query: str, card_title: str, w: int, h: int, tag: str):
    _tap_bottom_tab(page, "Library", w, h, f"{tag}/lib")
    time.sleep(0.25)
    _type_input_by_label(page, "Fuzzy search", query, viewport_w=w, viewport_h=h)
    time.sleep(0.35)
    _wait_for_text(page, card_title, timeout=8.0)
    # Tap the exercise card itself (exclude custom-exercise Edit/Delete icon buttons!)
    card_node = None
    for _ in range(8):
        candidates = _find_nodes(
            page,
            lambda n: card_title in _node_text(n)
            and "Edit custom exercise" not in _node_text(n)
            and "Delete custom exercise" not in _node_text(n)
            and n["tag"] not in ("input", "textarea")
            and n["role"] != "textbox"
            and 150 <= n["rect"]["y"]
            and n["rect"]["bottom"] <= h - 90
            and n["rect"]["h"] >= 14
            and n["rect"]["w"] >= 40,
        )
        if candidates:
            candidates.sort(key=lambda n: (n["rect"]["x"], n["rect"]["y"]))
            card_node = candidates[0]
            break
        H.scroll_down(page, w, h, steps=1, delta=240)
        time.sleep(0.12)
    assert card_node is not None, (
        f"[{tag}] Could not find Library card for '{card_title}'. Visible:\n{_visible_semantics_text(page)[:1000]}"
    )
    # Click left-center of card/title so we never hit right-aligned action icons
    r = card_node["rect"]
    page.mouse.click(r["x"] + min(60, r["w"] / 2), r["y"] + r["h"] / 2)
    _wait_for_text(page, f"{card_title} · Form Guide", timeout=10.0)
    time.sleep(0.3)


def _close_form_guide(page, w: int, h: int):
    _tap_clickable(
        page,
        "Close form video",
        w,
        h,
        exact=True,
        max_scroll=3,
        allow_bottom_sheet=True,
    )
    time.sleep(0.35)


def _create_smith_machine_exercise_via_ui(page, w: int, h: int, tag: str):
    """Creates 'Smith Machine Squat' (Legs, Machine) via real Library '+ Custom' UI."""
    _tap_bottom_tab(page, "Library", w, h, f"{tag}/lib-smith-create")
    _tap_clickable(
        page,
        "Create custom exercise",
        w,
        h,
        exact=True,
        max_scroll=3,
        min_y_override=40,
    )
    _wait_for_text(page, "Create Custom Exercise", timeout=8.0)
    _type_input_by_label(
        page,
        "Exercise Name",
        "Smith Machine Squat",
        allow_sheet_scroll=True,
        viewport_w=w,
        viewport_h=h,
    )
    # Select Muscle -> Legs
    muscle_nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and any(lbl in _node_text(n) for lbl in ("Chest", "Back", "Legs", "Muscle"))
        and n["rect"]["x"] < w // 2
        and 120 <= n["rect"]["y"] <= h - 100,
    )
    if muscle_nodes:
        muscle_nodes.sort(key=lambda n: n["rect"]["y"])
        _click_node_center(page, muscle_nodes[0])
        time.sleep(0.3)
        try:
            _tap_clickable(
                page,
                "Legs",
                w,
                h,
                exact=True,
                max_scroll=4,
                allow_bottom_sheet=True,
                roles=("menuitem", "option", "button"),
            )
            time.sleep(0.25)
        except AssertionError:
            page.keyboard.press("Escape")
            time.sleep(0.2)

    # Select Equipment -> Machine
    eq_nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and any(lbl in _node_text(n) for lbl in ("Barbell", "Dumbbell", "Machine", "Equipment"))
        and n["rect"]["x"] >= w // 2 - 20
        and 120 <= n["rect"]["y"] <= h - 100,
    )
    if eq_nodes:
        eq_nodes.sort(key=lambda n: n["rect"]["y"])
        _click_node_center(page, eq_nodes[0])
        time.sleep(0.3)
        try:
            _tap_clickable(
                page,
                "Machine",
                w,
                h,
                exact=True,
                max_scroll=4,
                allow_bottom_sheet=True,
                roles=("menuitem", "option", "button"),
            )
            time.sleep(0.25)
        except AssertionError:
            # Close dropdown if already Machine
            page.keyboard.press("Escape")
            time.sleep(0.2)

    _tap_clickable(
        page,
        "Add custom exercise",
        w,
        h,
        exact=True,
        max_scroll=6,
        sheet_scroll=True,
        allow_bottom_sheet=True,
    )
    time.sleep(0.45)


# ---------------------------------------------------------------------------
# UAT-PL-01: Active Workout 45-Degree Leg Press E2E
# ---------------------------------------------------------------------------
def test_uat_pl_01_active_workout_leg_press(browser, base_url: str):
    print("\n=== UAT-PL-01: Active Workout 45-Degree Leg Press (47 kg -> 200->197 -> 53 kg -> Reload -> Reset) ===")
    for w, h, dark in [(360, 800, False), (390, 844, True)]:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)
            _start_full_body_a_workout_via_ui(page, w, h, tag)

            # 1. Verify default 47 kg sled chip renders with >=44px thumb target & optimal breakdown
            chip = _find_clickable(
                page,
                "Configure Sled base weight for 45-Degree Leg Press",
                w,
                h,
                max_scroll=6,
                scroll_up_first=True,
            )
            chip_label = _node_text(chip)
            assert "Sled 47 kg" in chip_label, f"[{tag}] Expected 'Sled 47 kg' in chip, got: {chip_label}"
            assert "Custom" not in chip_label, f"[{tag}] Default 47 kg chip should not show Custom"
            assert chip["rect"]["h"] >= 40, f"[{tag}] Plate breakdown chip height too small: {chip['rect']}"

            # Verify initial sets are aligned to 47 + 5k (never impossible 140/200 kg!)
            initial_sets = _get_active_leg_press_sets(page)
            initial_working = [s for s in initial_sets if not s.get("isWarmup")]
            assert len(initial_working) >= 2, f"[{tag}] Expected >=2 working sets, got {initial_working}"
            for s in initial_sets:
                wkg = float(s["weightKg"])
                assert _is_aligned(wkg, 47.0, 5.0), (
                    f"[{tag}] Initial leg press set weight {wkg} kg not aligned to 47 + 5k!"
                )
            set1_initial_kg = float(initial_working[0]["weightKg"])

            # Verify non-plate-loaded exercises in the same workout do NOT show a base-weight chip
            H.scroll_down(page, w, h, steps=3, delta=280)
            time.sleep(0.25)
            scrolled_txt = _visible_semantics_text(page)
            assert "Incline Dumbbell Press" in scrolled_txt, f"[{tag}] Expected Incline Dumbbell Press in Full Body A"
            non_plate_chips = _find_nodes(
                page,
                lambda n: "Configure " in _node_text(n)
                and "base weight for Incline Dumbbell Press" in _node_text(n),
            )
            assert not non_plate_chips, f"[{tag}] Dumbbell lift unexpectedly showed base weight chip: {non_plate_chips}"
            _scroll_top(page, w, h)

            # 2. Open One-Thumb Weight Stepper Sheet on first working set of 45-Degree Leg Press
            _tap_clickable(
                page,
                "Adjust set 1:",
                w,
                h,
                max_scroll=6,
                scroll_up_first=True,
            )
            _wait_for_text(page, "Adjust Weight & Reps", timeout=8.0)
            sheet_txt = _visible_semantics_text(page)
            assert "Sled 47 kg" in sheet_txt, f"[{tag}] Missing 'Sled 47 kg' in One-Thumb stepper"
            assert "/ side" in sheet_txt, f"[{tag}] Missing '/ side' in One-Thumb plate breakdown"
            assert "47 kg sled" in sheet_txt, f"[{tag}] Missing '47 kg sled' summary line"
            assert "Edit Base" in sheet_txt, f"[{tag}] Missing 'Edit Base' button in One-Thumb stepper"
            assert "Confirm Set" in sheet_txt, f"[{tag}] Missing pinned 'Confirm Set' CTA"

            # 3. Tap +5 stepper -> exact +5 kg aligned to 47 + 5k
            _tap_clickable(page, "+5", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            after_step_kg = _read_onethumb_proposed_weight(page)
            assert abs(after_step_kg - (set1_initial_kg + 5.0)) < 0.05, (
                f"[{tag}] Expected {set1_initial_kg + 5.0} after +5 tap, got {after_step_kg}"
            )

            # 4. Type 0 -> disabled '-' button MUST show '-5', NEVER '-47'
            _type_input_by_label(page, "Weight (kg)", "0", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            time.sleep(0.25)
            zero_txt = _visible_semantics_text(page)
            assert "-47" not in zero_txt, f"[{tag}] Regression: disabled '-' button rendered '-47' at 0 kg!"
            assert "-5" in zero_txt, f"[{tag}] Expected fallback '-5' on disabled '-' button at 0 kg"
            assert "Empty Sled" in zero_txt, f"[{tag}] Expected 'Empty Sled' pill at 0 kg"

            # 5. Type 200 (unachievable on 47 kg sled) -> verify closest=202, bracketing +->202 / -->197, ergonomic=197
            _type_input_by_label(page, "Weight (kg)", "200", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            _wait_for_text(page, "= 202 kg closest (8 plates total)", timeout=6.0)
            txt_200 = _visible_semantics_text(page)
            assert "Fewer plates: 197 kg" in txt_200, f"[{tag}] Missing ergonomic fewer-plates suggestion at 200 kg"

            # Bracketing check: tapping '+' from 200 lands on 202 (never skips to 207!)
            _tap_clickable(page, "+2", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            val_plus = _read_onethumb_proposed_weight(page)
            assert abs(val_plus - 202.0) < 0.01, f"[{tag}] Expected '+' from 200 to land on 202 (not 207), got {val_plus}"

            # Re-enter 200 -> tapping '-' lands on 197 (never skips to 192!)
            _type_input_by_label(page, "Weight (kg)", "200", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            time.sleep(0.2)
            _tap_clickable(page, "-3", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            val_minus = _read_onethumb_proposed_weight(page)
            assert abs(val_minus - 197.0) < 0.01, f"[{tag}] Expected '-' from 200 to land on 197 (not 192), got {val_minus}"

            # Re-enter 200 -> tap ergonomic Fewer-plates suggestion -> snaps to 197 kg (3x25 / side = 6 plates)
            _type_input_by_label(page, "Weight (kg)", "200", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Fewer plates: 197 kg", timeout=6.0)
            _tap_text_node(
                page,
                "Fewer plates: 197 kg",
                w,
                h,
                max_scroll=5,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            time.sleep(0.3)
            val_ergo = _read_onethumb_proposed_weight(page)
            assert abs(val_ergo - 197.0) < 0.01, f"[{tag}] Ergonomic tap expected 197, got {val_ergo}"
            ergo_txt = _visible_semantics_text(page)
            assert "3×25 / side = 197 kg (6 plates total)" in ergo_txt, (
                f"[{tag}] Expected '3×25 / side = 197 kg (6 plates total)', got:\n{ergo_txt[:1000]}"
            )

            # 6. Tap 1-tap 'Edit Base' -> Base Weight Editor -> test validation & change sled to 53 kg
            _tap_text_node(
                page,
                "Edit Base",
                w,
                h,
                exact=True,
                max_scroll=5,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Sled Base Weight", timeout=8.0)
            editor_txt = _visible_semantics_text(page)
            assert "47 kg · Def" in editor_txt, f"[{tag}] Missing '47 kg · Def' venue preset"
            assert "LIVE LOAD PREVIEW" in editor_txt, f"[{tag}] Missing 'LIVE LOAD PREVIEW'"

            # Validation: empty input & >200 kg disable Save and show clean error text
            _type_input_by_label(page, "Sled (kg)", "", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Enter a weight between 0 and 200 kg.", timeout=5.0)
            _type_input_by_label(page, "Sled (kg)", "250", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Maximum base weight is 200 kg.", timeout=5.0)

            # Select 53 kg venue preset -> verify live preview updates -> Save
            _tap_text_node(
                page,
                "53 kg",
                w,
                h,
                exact=True,
                max_scroll=5,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Sled 53 kg", timeout=6.0)
            preview_53_txt = _visible_semantics_text(page)
            assert "53 kg sled +" in preview_53_txt and "= " in preview_53_txt, (
                f"[{tag}] Live load preview did not update to 53 kg sled: {preview_53_txt[:1000]}"
            )
            _tap_clickable(
                page,
                "Save Sled · 53 kg",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )

            # 7. Back in One-Thumb stepper -> verify live recalculation to 53 + 5k!
            _wait_for_text(page, "Adjust Weight & Reps", timeout=8.0)
            _wait_for_text(page, "Sled 53 kg", timeout=6.0)
            recalc_kg = _read_onethumb_proposed_weight(page)
            assert _is_aligned(recalc_kg, 53.0, 5.0), (
                f"[{tag}] One-Thumb weight {recalc_kg} kg not realigned to 53 + 5k after base edit!"
            )

            # Verify stepper increments are still exact 5 kg aligned to 53 + 5k
            _tap_clickable(page, "+5", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            stepped_53_kg = _read_onethumb_proposed_weight(page)
            assert abs(stepped_53_kg - (recalc_kg + 5.0)) < 0.05 and _is_aligned(stepped_53_kg, 53.0, 5.0), (
                f"[{tag}] Stepper after 53 kg base edit failed: {recalc_kg} -> {stepped_53_kg}"
            )
            _tap_clickable(page, "-5", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            stepped_back_kg = _read_onethumb_proposed_weight(page)
            assert abs(stepped_back_kg - recalc_kg) < 0.05, (
                f"[{tag}] Step down after 53 kg base edit failed: {stepped_53_kg} -> {stepped_back_kg}"
            )

            # Confirm Set -> closes One-Thumb stepper
            _tap_clickable(
                page,
                "Confirm Set ·",
                w,
                h,
                exact=False,
                max_scroll=4,
                allow_bottom_sheet=True,
            )
            time.sleep(0.4)

            # Verify Active Workout card chip updated to Sled 53 kg + Custom & sets/Coach AI recalculated!
            chip_53 = _find_clickable(
                page,
                "Configure Sled base weight for 45-Degree Leg Press",
                w,
                h,
                max_scroll=6,
                scroll_up_first=True,
            )
            assert "Sled 53 kg" in _node_text(chip_53), (
                f"[{tag}] Active Workout chip did not update to Sled 53 kg: {_node_text(chip_53)}"
            )
            snap_53 = _get_snapshot(page)
            assert snap_53.get("settings", {}).get("exerciseBaseWeightsKg", {}).get("ex_leg_press") == 53.0, (
                f"[{tag}] Expected persisted exerciseBaseWeightsKg['ex_leg_press']==53.0, got {snap_53.get('settings')}"
            )
            sets_53 = _get_active_leg_press_sets(page)
            for s in sets_53:
                wkg = float(s["weightKg"])
                assert _is_aligned(wkg, 53.0, 5.0), (
                    f"[{tag}] Active set weight {wkg} kg not aligned to 53 + 5k!"
                )

            # Verify Coach AI rep-preset live scaling on Set 2 produces strictly 53 + 5k target!
            _tap_clickable(page, "Adjust set 2:", w, h, max_scroll=6, scroll_up_first=True)
            _wait_for_text(page, "Adjust Weight & Reps", timeout=8.0)
            _tap_text_node(page, "12", w, h, exact=True, max_scroll=3, sheet_scroll=True, allow_bottom_sheet=True)
            time.sleep(0.25)
            ai_12_kg = _read_onethumb_proposed_weight(page)
            assert _is_aligned(ai_12_kg, 53.0, 5.0), (
                f"[{tag}] Coach AI target for 12 reps ({ai_12_kg} kg) not aligned to 53 + 5k!"
            )
            _tap_text_node(page, "8", w, h, exact=True, max_scroll=3, sheet_scroll=True, allow_bottom_sheet=True)
            time.sleep(0.25)
            ai_8_kg = _read_onethumb_proposed_weight(page)
            assert _is_aligned(ai_8_kg, 53.0, 5.0), (
                f"[{tag}] Coach AI target for 8 reps ({ai_8_kg} kg) not aligned to 53 + 5k!"
            )
            # Dismiss Set 2 sheet cleanly
            page.mouse.click(w // 2, 16)
            time.sleep(0.4)

            # 8. Full page.reload() -> verify 53 kg custom base weight & active workout persisted!
            _reload_page(page)
            _wait_for_text(page, "45-Degree Leg Press", timeout=10.0)
            chip_reloaded = _find_clickable(
                page,
                "Configure Sled base weight for 45-Degree Leg Press",
                w,
                h,
                max_scroll=6,
                scroll_up_first=True,
            )
            assert "Sled 53 kg" in _node_text(chip_reloaded), (
                f"[{tag}] After reload, expected Sled 53 kg chip, got: {_node_text(chip_reloaded)}"
            )
            snap_reloaded = _get_snapshot(page)
            assert snap_reloaded.get("settings", {}).get("exerciseBaseWeightsKg", {}).get("ex_leg_press") == 53.0, (
                f"[{tag}] exerciseBaseWeightsKg['ex_leg_press'] did not persist across reload!"
            )
            persisted_ls = H.get_persisted_snapshot(page)
            assert persisted_ls is not None and persisted_ls.get("exerciseBaseWeightsKg", {}).get("ex_leg_press") == 53.0, (
                f"[{tag}] localStorage snapshot missing exerciseBaseWeightsKg['ex_leg_press']==53.0"
            )

            # 9. Tap plate chip directly -> Reset to Default (47 kg) -> verify recalculation & reload persistence!
            _click_node_center(page, chip_reloaded)
            _wait_for_text(page, "Reset to Default (47 kg)", timeout=8.0)
            _tap_clickable(
                page,
                "Reset to Default (47 kg)",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            time.sleep(0.4)
            chip_reset = _find_clickable(
                page,
                "Configure Sled base weight for 45-Degree Leg Press",
                w,
                h,
                max_scroll=6,
                scroll_up_first=True,
            )
            assert "Sled 47 kg" in _node_text(chip_reset), (
                f"[{tag}] Expected Sled 47 kg after Reset to Default, got: {_node_text(chip_reset)}"
            )
            for s in _get_active_leg_press_sets(page):
                wkg = float(s["weightKg"])
                assert _is_aligned(wkg, 47.0, 5.0), (
                    f"[{tag}] After Reset to Default, set weight {wkg} kg not aligned to 47 + 5k!"
                )

            _reload_page(page)
            _wait_for_text(page, "45-Degree Leg Press", timeout=10.0)
            snap_after_reset = _get_snapshot(page)
            assert "ex_leg_press" not in snap_after_reset.get("settings", {}).get("exerciseBaseWeightsKg", {}), (
                f"[{tag}] Reset to Default did not persist across reload!"
            )

            _assert_clean_copy(_visible_semantics_text(page), f"{tag}/end")
            H.assert_no_horizontal_overflow(page, w, f"UAT-PL-01/{tag}")
            H.assert_no_runtime_errors(err_state, f"UAT-PL-01/{tag}")
            print(f"  [PASS] UAT-PL-01 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-PL-02: Exercise Library Detail Sheet (Barbell, Smith, Seated Calf, Non-Plate, lb, Agent Bridge)
# ---------------------------------------------------------------------------
def test_uat_pl_02_exercise_library_and_agent(browser, base_url: str):
    print("\n=== UAT-PL-02: Exercise Library Detail Sheet (Barbell/Smith/Seated Calf/Non-Plate) + lb + Agent Bridge ===")
    for w, h, dark in [(360, 800, True), (390, 844, False)]:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # 1. Barbell Back Squat (20 kg Bar) -> Edit to 15 kg -> Custom badge -> Reload -> Reset
            _search_library_and_open(page, "Barbell Back Squat", "Barbell Back Squat", w, h, tag)
            squat_txt = _visible_semantics_text(page)
            assert "EQUIPMENT BASE WEIGHT" in squat_txt, f"[{tag}] Missing EQUIPMENT BASE WEIGHT on Barbell Back Squat"
            assert "Bar: 20 kg" in squat_txt, f"[{tag}] Expected 'Bar: 20 kg', got:\n{squat_txt[:1000]}"
            assert "Default" in squat_txt, f"[{tag}] Expected 'Default' badge on Barbell Back Squat"
            assert "2.5 kg plate step · 2-sided sleeves" in squat_txt, f"[{tag}] Missing plate step info on Barbell Squat"

            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Bar Base Weight", timeout=8.0)
            _tap_text_node(page, "15 kg", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Bar 15 kg", timeout=6.0)
            _tap_clickable(
                page,
                "Save Bar · 15 kg",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Bar: 15 kg", timeout=8.0)
            assert "Custom" in _visible_semantics_text(page), f"[{tag}] Expected 'Custom' badge after saving 15 kg bar"
            _close_form_guide(page, w, h)

            # Library list card should show subtle 'Bar 15 kg' custom pill
            _wait_for_text(page, "Bar 15 kg", timeout=6.0)

            # Reload -> verify Barbell Back Squat custom 15 kg persisted!
            _reload_page(page)
            _tap_bottom_tab(page, "Library", w, h, f"{tag}/lib-reload")
            _type_input_by_label(page, "Fuzzy search", "Barbell Back Squat", viewport_w=w, viewport_h=h)
            _wait_for_text(page, "Bar 15 kg", timeout=8.0)

            # Reset Barbell Back Squat back to Default (20 kg)
            _tap_text_node(page, "Barbell Back Squat", w, h, max_scroll=6, min_y_override=150, max_bottom_override=h - 90)
            _wait_for_text(page, "Bar: 15 kg", timeout=8.0)
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Reset to Default (20 kg)", timeout=8.0)
            _tap_clickable(
                page,
                "Reset to Default (20 kg)",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Bar: 20 kg", timeout=8.0)
            _close_form_guide(page, w, h)

            # 2. Smith Machine Squat (9 kg Smith Bar) via real UI custom exercise creation
            _create_smith_machine_exercise_via_ui(page, w, h, tag)
            _search_library_and_open(page, "Smith Machine Squat", "Smith Machine Squat", w, h, tag)
            smith_txt = _visible_semantics_text(page)
            assert "EQUIPMENT BASE WEIGHT" in smith_txt, f"[{tag}] Missing EQUIPMENT BASE WEIGHT on Smith Machine"
            assert "Smith Bar: 9 kg" in smith_txt, f"[{tag}] Expected 'Smith Bar: 9 kg', got:\n{smith_txt[:1000]}"
            assert "2.5 kg plate step · 2-sided sleeves" in smith_txt, f"[{tag}] Missing step info on Smith Machine"
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Smith Bar Base Weight", timeout=8.0)
            assert "9 kg · Def" in _visible_semantics_text(page), f"[{tag}] Missing '9 kg · Def' preset for Smith Machine"
            # Step +1 kg -> 10 kg and save -> verify Custom -> reset back to 9 kg
            _tap_clickable(
                page,
                "Increase base weight",
                w,
                h,
                exact=True,
                max_scroll=4,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _tap_clickable(
                page,
                "Save Smith Bar · 10 kg",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Smith Bar: 10 kg", timeout=8.0)
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _tap_clickable(
                page,
                "Reset to Default (9 kg)",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, "Smith Bar: 9 kg", timeout=8.0)
            _close_form_guide(page, w, h)

            # 3. Seated Calf Raise Machine (15 kg Lever, Single Peg!)
            _search_library_and_open(page, "Seated Calf Raise", "Seated Calf Raise Machine", w, h, tag)
            calf_txt = _visible_semantics_text(page)
            assert "EQUIPMENT BASE WEIGHT" in calf_txt, f"[{tag}] Missing EQUIPMENT BASE WEIGHT on Seated Calf Raise"
            assert "Lever: 15 kg" in calf_txt, f"[{tag}] Expected 'Lever: 15 kg', got:\n{calf_txt[:1000]}"
            assert "1.25 kg plate step · Single peg" in calf_txt, (
                f"[{tag}] Expected single-peg 1.25 kg plate step on Seated Calf Raise, got:\n{calf_txt[:1000]}"
            )
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Lever Base Weight", timeout=8.0)
            calf_editor_txt = _visible_semantics_text(page)
            assert "15 kg · Def" in calf_editor_txt, f"[{tag}] Missing '15 kg · Def' on Seated Calf Raise editor"
            assert "on peg" in calf_editor_txt, f"[{tag}] Expected 'on peg' for single-peg Seated Calf Raise preview"
            assert "/ side" not in calf_editor_txt, f"[{tag}] Single-peg Seated Calf Raise should NOT say '/ side'"
            assert "= " in calf_editor_txt, f"[{tag}] Missing '= <total>' in Live Load Preview"
            page.mouse.click(w // 2, 16)
            time.sleep(0.35)
            _close_form_guide(page, w, h)

            # 4. Non-plate-loaded Dumbbell, Cable, & Selectorized Machine lifts MUST NOT show base-weight editor!
            for query, title in [
                ("Incline Dumbbell Press", "Incline Dumbbell Press"),
                ("Lat Pulldown", "Lat Pulldown"),
                ("Machine Leg Extension", "Machine Leg Extension"),
            ]:
                _search_library_and_open(page, query, title, w, h, tag)
                non_plate_txt = _visible_semantics_text(page)
                assert "EQUIPMENT BASE WEIGHT" not in non_plate_txt, (
                    f"[{tag}] Non-plate-loaded '{title}' cluttered with EQUIPMENT BASE WEIGHT!"
                )
                assert "Base Weight" not in non_plate_txt, (
                    f"[{tag}] Non-plate-loaded '{title}' unexpectedly mentions Base Weight!"
                )
                _close_form_guide(page, w, h)

            # 5. WeightUnit.lb default round-trip check (must NOT turn default 47 kg into bogus Custom 46.99 kg!)
            res_lb = H.agent_exec(page, "update_settings", {"weightUnit": "lb"})
            assert res_lb.get("ok") is True
            time.sleep(0.3)
            _search_library_and_open(page, "45-Degree Leg Press", "45-Degree Leg Press", w, h, tag)
            _wait_for_text(page, "103.6 lb", timeout=6.0)
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Sled Base Weight", timeout=8.0)
            # Save untouched default -> MUST stay Default!
            _tap_clickable(
                page,
                "Save Sled · 103.6 lb",
                w,
                h,
                exact=True,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            time.sleep(0.35)
            snap_lb = _get_snapshot(page)
            assert "ex_leg_press" not in snap_lb.get("settings", {}).get("exerciseBaseWeightsKg", {}), (
                f"[{tag}] Regression: saving untouched default in lb mode created bogus Custom override: {snap_lb.get('settings')}"
            )
            # Empty-field error in lb mode must mention 'lb.', NOT '200 kg'
            _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
            _wait_for_text(page, "Sled Base Weight", timeout=8.0)
            _type_input_by_label(page, "Sled (lb)", "", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
            lb_err_txt = _wait_for_text(page, "lb.", timeout=5.0)
            assert "200 kg" not in lb_err_txt, f"[{tag}] Hardcoded '200 kg' error appeared in lb mode!"
            page.mouse.click(w // 2, 16)
            time.sleep(0.3)
            _close_form_guide(page, w, h)
            H.agent_exec(page, "update_settings", {"weightUnit": "kg"})
            time.sleep(0.25)

            # 6. Agent Bridge `set_exercise_base_weight` + 1-tap `revert_audit_entry`
            set_res = H.agent_exec(
                page,
                "set_exercise_base_weight",
                {"exerciseId": "ex_leg_press", "baseWeightKg": 51.0},
            )
            assert set_res.get("ok") is True, f"[{tag}] set_exercise_base_weight failed: {set_res}"
            audit_id = set_res.get("auditId")
            assert audit_id, f"[{tag}] Expected auditId from set_exercise_base_weight: {set_res}"
            assert _get_snapshot(page)["settings"]["exerciseBaseWeightsKg"]["ex_leg_press"] == 51.0
            rev_res = H.agent_exec(page, "revert_audit_entry", {"auditId": audit_id})
            assert rev_res.get("ok") is True, f"[{tag}] revert_audit_entry failed: {rev_res}"
            assert "ex_leg_press" not in _get_snapshot(page)["settings"].get("exerciseBaseWeightsKg", {}), (
                f"[{tag}] 1-tap revert did not clear ex_leg_press base weight!"
            )

            _assert_clean_copy(_visible_semantics_text(page), f"{tag}/end")
            H.assert_no_horizontal_overflow(page, w, f"UAT-PL-02/{tag}")
            H.assert_no_runtime_errors(err_state, f"UAT-PL-02/{tag}")
            print(f"  [PASS] UAT-PL-02 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-PL-03: Bombadil Autonomous Property-Based Explorer
# ---------------------------------------------------------------------------
def test_uat_pl_03_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-PL-03: Bombadil Autonomous Plate-Loader Explorer (360x800 & 390x844 Light & Dark) ===")
    configs = [
        (360, 800, False, 1601),
        (360, 800, True, 1602),
        (390, 844, False, 1603),
        (390, 844, True, 1604),
    ]
    for w, h, dark, seed in configs:
        tag = f"bombadil-{w}x{h}-{'dark' if dark else 'light'}"
        rng = random.Random(seed)
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _start_full_body_a_workout_via_ui(page, w, h, tag)
            steps = 12
            for step in range(steps):
                action = rng.choice([
                    "onethumb_fuzz",
                    "base_weight_preset_fuzz",
                    "library_probe",
                    "tab_wander",
                ])
                _ensure_on_shell(page, w, h, f"{tag}/pre-{step}")

                if action == "onethumb_fuzz":
                    _tap_bottom_tab(page, "Workout", w, h, f"{tag}/step{step}")
                    _tap_clickable(page, "Adjust set 1:", w, h, max_scroll=6, scroll_up_first=True)
                    _wait_for_text(page, "Adjust Weight & Reps", timeout=8.0)
                    val = rng.choice(["0", "47", "147", "199", "200", "250", "999"])
                    _type_input_by_label(page, "Weight (kg)", val, allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
                    time.sleep(0.2)
                    txt_sheet = _visible_semantics_text(page)
                    _assert_clean_copy(txt_sheet, f"{tag}/step{step}/sheet-{val}")
                    assert "-47" not in txt_sheet, f"[{tag}/step{step}] Found '-47' disabled stepper bug!"
                    # Randomly tap ergonomic chip if visible
                    if "Fewer plates:" in txt_sheet and rng.random() < 0.7:
                        _tap_text_node(page, "Fewer plates:", w, h, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
                        time.sleep(0.2)
                    # Dismiss cleanly
                    page.mouse.click(w // 2, 16)
                    time.sleep(0.3)

                elif action == "base_weight_preset_fuzz":
                    _tap_bottom_tab(page, "Workout", w, h, f"{tag}/step{step}")
                    _tap_clickable(
                        page,
                        "Configure Sled base weight for 45-Degree Leg Press",
                        w,
                        h,
                        max_scroll=6,
                        scroll_up_first=True,
                    )
                    _wait_for_text(page, "Sled Base Weight", timeout=8.0)
                    mode = rng.choice(["preset", "invalid", "reset"])
                    if mode == "preset":
                        preset = rng.choice(["0 kg", "20 kg", "45 kg", "53 kg"])
                        _tap_text_node(page, preset, w, h, exact=True, max_scroll=5, sheet_scroll=True, allow_bottom_sheet=True)
                        time.sleep(0.2)
                        _tap_clickable(page, "Save Sled ·", w, h, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
                    elif mode == "invalid":
                        _type_input_by_label(page, "Sled (kg)", rng.choice(["", "-5", "250", "abc"]), allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
                        time.sleep(0.2)
                        page.mouse.click(w // 2, 16)
                    else:
                        txt_ed = _visible_semantics_text(page)
                        if "Reset to Default" in txt_ed:
                            _tap_clickable(page, "Reset to Default", w, h, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
                        else:
                            page.mouse.click(w // 2, 16)
                    time.sleep(0.3)

                elif action == "library_probe":
                    ex_query, ex_title, is_plate = rng.choice([
                        ("Barbell Back Squat", "Barbell Back Squat", True),
                        ("Seated Calf Raise", "Seated Calf Raise Machine", True),
                        ("Incline Dumbbell Press", "Incline Dumbbell Press", False),
                        ("Lat Pulldown", "Lat Pulldown", False),
                    ])
                    _search_library_and_open(page, ex_query, ex_title, w, h, f"{tag}/step{step}")
                    det_txt = _visible_semantics_text(page)
                    if is_plate:
                        assert "EQUIPMENT BASE WEIGHT" in det_txt, (
                            f"[{tag}/step{step}] Missing EQUIPMENT BASE WEIGHT on {ex_title}"
                        )
                    else:
                        assert "EQUIPMENT BASE WEIGHT" not in det_txt, (
                            f"[{tag}/step{step}] Unexpected EQUIPMENT BASE WEIGHT on {ex_title}"
                        )
                    _close_form_guide(page, w, h)

                else:
                    tab = rng.choice(BOTTOM_TABS)
                    _tap_bottom_tab(page, tab, w, h, f"{tag}/step{step}")
                    H.scroll_down(page, w, h, steps=2, delta=240)
                    _scroll_top(page, w, h)

                # Temporal invariants on EVERY step
                txt = _visible_semantics_text(page)
                assert len(txt) > 20, f"[{tag}/step{step}] Blank/empty UI detected!"
                _assert_clean_copy(txt, f"{tag}/step{step}")
                H.assert_no_horizontal_overflow(page, w, f"{tag}/step{step}")
                H.assert_no_runtime_errors(err_state, f"{tag}/step{step}")

                # Mathematical state invariant: every stored base weight is in [0, 200]
                # and every active ex_leg_press set is >= effective base weight
                snap = _get_snapshot(page)
                bw_map = snap.get("settings", {}).get("exerciseBaseWeightsKg", {})
                for k, v in bw_map.items():
                    assert isinstance(v, (int, float)) and 0.0 <= float(v) <= 200.0, (
                        f"[{tag}/step{step}] Out-of-bounds base weight {k}={v}"
                    )
                eff_lp = float(bw_map.get("ex_leg_press", 47.0))
                for s in _get_active_leg_press_sets(page):
                    assert float(s["weightKg"]) >= eff_lp - 0.01, (
                        f"[{tag}/step{step}] Active set {s['weightKg']} kg < effective base {eff_lp} kg!"
                    )

            print(f"  [PASS] {tag} ({steps} autonomous steps, 0 invariant violations)")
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

    with tempfile.TemporaryDirectory(prefix="idgaf_preview_plates_") as tmpdir:
        tmp = Path(tmpdir)
        combos = [
            (360, 800, False, "360x800_light", False),
            (360, 800, True, "360x800_dark", True),
            (390, 844, False, "390x844_light", True),
            (390, 844, True, "390x844_dark", False),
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

                # Switch to Full Body 3-Day and start Full Body A via real UI CTA
                res_sw = H.agent_exec(page, "switch_routine", {"routineId": "routine_full_body"})
                assert res_sw.get("ok") is True, f"switch_routine failed: {res_sw}"
                _wait_for_text(page, "Full Body A", timeout=10.0)
                _tap_clickable(
                    page,
                    "Start workout Full Body A",
                    w,
                    h,
                    exact=True,
                    max_scroll=6,
                    scroll_up_first=True,
                )
                _wait_for_text(page, "45-Degree Leg Press", timeout=10.0)
                _scroll_top(page, w, h)
                card_scroll = 380 if h <= 800 else 320
                H.scroll_down(page, w, h, steps=1, delta=card_scroll)
                time.sleep(0.35)

                # 01: Active Workout 45-Degree Leg Press default 47 kg sled chip + sets
                p1 = PREVIEW_DIR / f"01_workout_leg_press_default_47kg_{suffix}.png"
                page.screenshot(path=str(p1))
                captured_files.append(p1.name)

                # 02: One-Thumb Stepper with 200 kg entered -> '= 202 kg closest (8 plates)' + green 'Fewer plates: 197 kg'
                _tap_clickable(page, "Adjust set 1:", w, h, max_scroll=6, scroll_up_first=True)
                _wait_for_text(page, "Adjust Weight & Reps", timeout=8.0)
                _type_input_by_label(page, "Weight (kg)", "200", allow_sheet_scroll=True, viewport_w=w, viewport_h=h)
                _wait_for_text(page, "Fewer plates: 197 kg", timeout=6.0)
                _scroll_sheet(page, w, h, delta=120, steps=1)
                time.sleep(0.35)
                p2 = PREVIEW_DIR / f"02_onethumb_200kg_ergonomic_{suffix}.png"
                page.screenshot(path=str(p2))
                captured_files.append(p2.name)

                # 03: Tap ergonomic chip -> clean 197 kg (3x25 / side, 6 plates total)
                _tap_text_node(
                    page,
                    "Fewer plates: 197 kg",
                    w,
                    h,
                    max_scroll=5,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                _wait_for_text(page, "3×25 / side = 197 kg (6 plates total)", timeout=6.0)
                time.sleep(0.35)
                p3 = PREVIEW_DIR / f"03_onethumb_197kg_optimal_{suffix}.png"
                page.screenshot(path=str(p3))
                captured_files.append(p3.name)

                # 04: Base Weight Editor with 53 kg venue preset selected + Live Load Preview + Save + Reset
                _tap_text_node(
                    page,
                    "Edit Base",
                    w,
                    h,
                    exact=True,
                    max_scroll=5,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                _wait_for_text(page, "Sled Base Weight", timeout=8.0)
                _tap_text_node(
                    page,
                    "53 kg",
                    w,
                    h,
                    exact=True,
                    max_scroll=5,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                _wait_for_text(page, "Save Sled · 53 kg", timeout=6.0)
                _scroll_sheet(page, w, h, delta=100, steps=1)
                time.sleep(0.35)
                p4 = PREVIEW_DIR / f"04_base_weight_editor_53kg_{suffix}.png"
                page.screenshot(path=str(p4))
                captured_files.append(p4.name)

                # Save 53 kg -> Confirm Set -> Active Workout card showing Sled 53 kg + Custom + recalculated sets!
                _tap_clickable(
                    page,
                    "Save Sled · 53 kg",
                    w,
                    h,
                    exact=True,
                    max_scroll=6,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                _wait_for_text(page, "Sled 53 kg", timeout=8.0)
                _tap_clickable(page, "Confirm Set ·", w, h, exact=False, max_scroll=4, allow_bottom_sheet=True)
                time.sleep(0.4)
                _scroll_top(page, w, h)
                H.scroll_down(page, w, h, steps=1, delta=card_scroll)
                time.sleep(0.3)
                p5 = PREVIEW_DIR / f"05_workout_leg_press_custom_53kg_{suffix}.png"
                page.screenshot(path=str(p5))
                captured_files.append(p5.name)

                # Create Smith Machine Squat for Library previews
                _create_smith_machine_exercise_via_ui(page, w, h, suffix)

                # 06: Exercise Library detail — Barbell Back Squat (20 kg Bar)
                _search_library_and_open(page, "Barbell Back Squat", "Barbell Back Squat", w, h, suffix)
                time.sleep(0.35)
                p6 = PREVIEW_DIR / f"06_library_barbell_squat_20kg_{suffix}.png"
                page.screenshot(path=str(p6))
                captured_files.append(p6.name)
                _close_form_guide(page, w, h)

                # 07: Exercise Library detail — Smith Machine Squat (9 kg Smith Bar)
                _search_library_and_open(page, "Smith Machine Squat", "Smith Machine Squat", w, h, suffix)
                time.sleep(0.35)
                p7 = PREVIEW_DIR / f"07_library_smith_machine_9kg_{suffix}.png"
                page.screenshot(path=str(p7))
                captured_files.append(p7.name)
                _close_form_guide(page, w, h)

                # 08: Exercise Library detail — Seated Calf Raise Machine (15 kg Lever, Single Peg)
                _search_library_and_open(page, "Seated Calf Raise", "Seated Calf Raise Machine", w, h, suffix)
                time.sleep(0.35)
                p8 = PREVIEW_DIR / f"08_library_seated_calf_15kg_{suffix}.png"
                page.screenshot(path=str(p8))
                captured_files.append(p8.name)

                # 09: Single-peg Base Weight Editor for Seated Calf Raise (15 kg · Def · on peg)
                _tap_clickable(page, "Edit", w, h, exact=True, max_scroll=6, sheet_scroll=True, allow_bottom_sheet=True)
                _wait_for_text(page, "Lever Base Weight", timeout=8.0)
                time.sleep(0.35)
                p9_calf = PREVIEW_DIR / f"09_seated_calf_base_editor_15kg_{suffix}.png"
                page.screenshot(path=str(p9_calf))
                captured_files.append(p9_calf.name)
                page.mouse.click(w // 2, 16)
                time.sleep(0.35)
                _close_form_guide(page, w, h)

                # 10: Exercise Library detail — Non-plate-loaded Incline Dumbbell Press (clean, zero clutter!)
                _search_library_and_open(page, "Incline Dumbbell Press", "Incline Dumbbell Press", w, h, suffix)
                time.sleep(0.35)
                p10 = PREVIEW_DIR / f"10_library_dumbbell_no_base_editor_{suffix}.png"
                page.screenshot(path=str(p10))
                captured_files.append(p10.name)
                _close_form_guide(page, w, h)

                # 11: Exercise Library list showing custom 'Sled 53 kg' pill on 45-Degree Leg Press
                _type_input_by_label(page, "Fuzzy search", "45-Degree Leg Press", viewport_w=w, viewport_h=h)
                _wait_for_text(page, "Sled 53 kg", timeout=6.0)
                time.sleep(0.35)
                p11 = PREVIEW_DIR / f"11_library_custom_base_pill_{suffix}.png"
                page.screenshot(path=str(p11))
                captured_files.append(p11.name)

                H.assert_no_runtime_errors(err_state, f"preview/{suffix}")
                print(f"  [CAPTURED] 11 PNGs for {suffix}")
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
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Plate Loader")
    parser.add_argument("--only", choices=["workout", "library", "bombadil", "preview"], default=None)
    parser.add_argument("--skip-preview", action="store_true")
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    print(f"Running Gate 2 Plate Loader UAT against {base_url}")
    try:
        with sync_playwright() as pw:
            browser = _launch_browser(pw)
            try:
                if args.only in (None, "workout"):
                    test_uat_pl_01_active_workout_leg_press(browser, base_url)
                if args.only in (None, "library"):
                    test_uat_pl_02_exercise_library_and_agent(browser, base_url)
                if args.only in (None, "bombadil"):
                    test_uat_pl_03_bombadil_explorer(browser, base_url)
                if args.only == "preview" or (args.only is None and not args.skip_preview):
                    capture_visual_qa_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()
    print("\nALL GATE 2 PLATE LOADER UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
