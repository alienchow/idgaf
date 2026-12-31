"""Gate 2 Live Playwright + Bombadil UAT Suite for PT Coach Feedback (P0–P2),
Expandable 7-Action Bulk Proposals, and Temporary Injuries & Joint-Load Guard.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers across Light & Dark (`390x844` & `360x800`):
- UAT-PT-01: Expandable 7-action bulk proposals in Coach AI Inbox & Audit Log
  (`Show all 7 actions (+4 more)` / `Show fewer actions`, Approve -> Audit Log
  `Show all 7 actions` / `Hide 7 actions`, 1-tap `Revert Change`).
- UAT-PT-02: Temporary Injuries & Recovery (lateralized Wrist slider Mild/Moderate/Severe,
  edit in place, same-(region, side) dedupe, midline Lower Back hiding Side chips,
  Coach AI Active Injury Guard pill -> Settings nav, 1-tap Recovered reset) AND
  Training Guardrails (ContraindicationPattern chips + fuzzy-search Exclude Exercises
  blocking unsafe lifts from Coach AI proposals & backups + strict Agent Bridge validation).
- UAT-PT-03: Session Budget Caps (`Max Sets / Day`, `Max Lifting Minutes`, dynamic custom
  non-preset chip parity, `30 sets` parity), Cut Phase `0.75×` volume scaling indicators,
  and Subgroup Priority Bias sheet (`Auto Balance`/`Manual`, zero `RPG` jargon,
  `Priority`/`Maintenance` toggle-off to `1.00×`, `Reset`, `Ignore` toggle -> `Ignored`
  badge in Weekly Fractional Volume & proposal suppression).
- UAT-PT-04: Native Superset (`A` + custom `'SS1'`) & Final-Set Drop (`Drop Set (+1)`)
  toggles and badges in Routine Day Editor, Routine Day view, and Active Workout;
  opt-in warm-up cardio (`null` on commercial gym presets) & separated `~Xm lifting` vs
  `+ 15m post-cardio` across Idle hero, Routine Day, Routine Day Editor, and live Active
  Workout header; inline Active Workout `Injury Guard` chip opening joint-safe Busy Gym
  Backups in 1 tap.
- UAT-PT-05: Bombadil autonomous property-based exploration enforcing zero console/page/
  Flutter overflow/horizontal overflow/NaN/Infinity/RPG/Ai defects.
- Gate 3 Preview Capture (`--capture-preview`):
  Saves 2x DPR Light & Dark PNGs (`390x844` & `360x800`) + walkthrough `.webm` video to
  `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_pt_feedback/`.
"""

import argparse
import functools
import http.server
import json
import os
import random
import re
import shutil
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H

BOTTOM_TABS = ["Routines", "Library", "Workout", "Metrics", "Coach"]
PREVIEW_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/"
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_pt_feedback"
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


def _iso_days_ago(days: int, extra_hours: int = 0) -> str:
    return (datetime.now(timezone.utc) - timedelta(days=days, hours=extra_hours)).isoformat()


def _make_set(set_id: str, set_num: int, weight_kg: float, reps: int, rpe: float = 8.0):
    return {
        "id": set_id,
        "setNumber": set_num,
        "weightKg": weight_kg,
        "targetReps": reps,
        "actualReps": reps,
        "rpe": rpe,
        "completed": True,
        "isWarmup": False,
    }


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
    res = H.agent_exec(page, "update_settings", {"themeMode": "dark" if dark else "light"})
    assert res.get("ok") is True, f"Failed to set theme: {res}"
    time.sleep(0.25)
    return ctx, page, err_state


def _reload_page(page):
    page.reload(wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    time.sleep(0.25)


def _save_snapshot_and_reload(page, snapshot: dict):
    encoded = json.dumps(snapshot)
    page.evaluate(
        """(payloadStr) => {
            let key = null;
            for (let i = 0; i < localStorage.length; i++) {
                const k = localStorage.key(i);
                if (k && k.toLowerCase().includes('ironiq')) {
                    key = k;
                    break;
                }
            }
            if (!key) key = 'flutter.ironiq_app_state_v1';
            localStorage.setItem(key, JSON.stringify(payloadStr));
        }""",
        encoded,
    )
    _reload_page(page)


def _dump_semantics(page):
    """Collects all Flutter Web flt-semantics and input elements with bounding boxes,
    including leaf flt-semantics nodes whose text is wrapped in child <span> elements."""
    return page.evaluate("""() => {
        function collect(root, out) {
            for (const el of root.querySelectorAll('*')) {
                const tag = el.tagName ? el.tagName.toLowerCase() : '';
                if (tag === 'flt-semantics' || tag === 'input' || tag === 'textarea') {
                    if (tag === 'input' && el.type === 'submit') continue;
                    const r = el.getBoundingClientRect();
                    const role = el.getAttribute('role') || '';
                    const label = el.getAttribute('aria-label') || '';
                    const hasSemChild = !!el.querySelector('flt-semantics, flt-semantics-container, input, textarea');
                    const txt = !hasSemChild ? (el.textContent || '').trim() : '';
                    if (role || label || tag === 'input' || tag === 'textarea' || txt) {
                        out.push({
                            tag,
                            id: el.id || '',
                            role,
                            label,
                            text: txt,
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


def _find_nodes(page, predicate):
    return [n for n in _dump_semantics(page) if predicate(n)]


def _click_node_center(page, node):
    r = node["rect"]
    page.mouse.click(r["x"] + r["w"] / 2, r["y"] + r["h"] / 2)


def _assert_theme_rgb(page, expect_dark: bool, label: str):
    rgb = H.sample_screenshot_rgb(page, x=6, y=80)
    luma = 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
    if expect_dark:
        assert luma < 55, f"[{label}] Expected Dark background luma < 55, got rgb={rgb} (luma={luma:.1f})"
    else:
        assert luma > 205, f"[{label}] Expected Light background luma > 205, got rgb={rgb} (luma={luma:.1f})"


def _assert_clean_copy(text: str, label: str):
    assert re.search(r"\bAi\b", text) is None, (
        f"[{label}] Found lowercase 'Ai' typo in UI copy: "
        f"{[m.group(0) for m in re.finditer(r'.{0,25}\\bAi\\b.{0,25}', text)]}"
    )
    assert re.search(r"\bRPG\b", text) is None, f"[{label}] Found banned user-facing 'RPG' copy in UI!"
    assert "Free Override" not in text, f"[{label}] Found banned 'Free Override' copy in UI!"
    assert "NaN" not in text and "Infinity" not in text, f"[{label}] Found NaN/Infinity in UI text!"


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
    assert tab_name in nav, f"[{label}] Missing bottom nav button '{tab_name}'; found={list(nav.keys())}"
    _click_node_center(page, nav[tab_name])
    time.sleep(0.4)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _open_settings(page, viewport_w: int, viewport_h: int, label: str = ""):
    nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and "Settings" in _node_text(n)
        and n["rect"]["y"] < 90
        and n["rect"]["w"] >= 16,
    )
    assert nodes, f"[{label}] Could not find top-nav Settings button"
    _click_node_center(page, nodes[0])
    time.sleep(0.45)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label}/settings")


def _tap_settings_back(page, viewport_w: int, viewport_h: int, label: str = ""):
    nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and "Back" in _node_text(n)
        and n["rect"]["y"] < 90
        and n["rect"]["w"] >= 16,
    )
    assert nodes, f"[{label}] Could not find Settings Back button"
    _click_node_center(page, nodes[0])
    time.sleep(0.4)


def _scroll_top(page, viewport_w: int, viewport_h: int, x: int | None = None, y: int | None = None):
    page.mouse.move(x if x is not None else viewport_w // 2, y if y is not None else viewport_h // 2)
    for _ in range(18):
        page.mouse.wheel(0, -600)
        time.sleep(0.025)
    time.sleep(0.15)


def _scroll_bottom(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(22):
        page.mouse.wheel(0, 600)
        time.sleep(0.03)
    time.sleep(0.25)


def _scroll_sheet(page, viewport_w: int, viewport_h: int, delta: int = 260, steps: int = 1):
    page.mouse.move(viewport_w // 2, int(viewport_h * 0.52))
    for _ in range(steps):
        page.mouse.wheel(0, delta)
        time.sleep(0.08)
    time.sleep(0.12)


def _scroll_until_visible(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 26,
    target_top_y: int = 150,
    scroll_top_first: bool = True,
    max_bottom_margin: int = 86,
):
    if scroll_top_first:
        _scroll_top(page, viewport_w, viewport_h)
    for _ in range(max_scroll):
        nodes = _find_nodes(
            page,
            lambda n: text_substring in _node_text(n)
            and 0 < n["rect"]["h"] <= 220
            and n["rect"]["w"] > 0
            and n["rect"]["y"] >= 50
            and n["rect"]["y"] <= viewport_h - max_bottom_margin,
        )
        if nodes:
            nodes.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            node = nodes[0]
            for _adj in range(22):
                dy = node["rect"]["y"] - target_top_y
                if abs(dy) <= 18:
                    break
                prev_y = node["rect"]["y"]
                step_y = max(-260.0, min(260.0, dy * 0.85))
                if abs(step_y) < 16:
                    step_y = 16.0 if dy > 0 else -16.0
                page.mouse.move(viewport_w // 2, viewport_h // 2)
                page.mouse.wheel(0, step_y)
                time.sleep(0.12)
                updated = _find_nodes(
                    page,
                    lambda n: text_substring in _node_text(n)
                    and 0 < n["rect"]["h"] <= 220
                    and n["rect"]["w"] > 0,
                )
                if not updated:
                    break
                updated.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
                node = updated[0]
                if abs(node["rect"]["y"] - prev_y) <= 1:
                    break
            return node
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=280)
        time.sleep(0.12)
    return None


def _exact_label(node, target: str) -> bool:
    lines = [ln.strip() for ln in _node_text(node).splitlines() if ln.strip()]
    return bool(lines) and all(ln == target for ln in lines)


def _tap_clickable(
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
        _scroll_top(page, viewport_w, viewport_h)
    if sheet_scroll:
        min_y = 180
        max_bottom = viewport_h - 84
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        min_y = 54
        max_bottom = viewport_h - 88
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
            pick = visible[min(index, len(visible) - 1)]
            _click_node_center(page, pick)
            time.sleep(0.35)
            return pick
        if btns and attempt == max_scroll and not sheet_scroll:
            btns.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            _click_node_center(page, btns[0])
            time.sleep(0.35)
            return btns[0]
        if sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=200, steps=1)
        else:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
            time.sleep(0.12)
    raise AssertionError(f"Could not find clickable matching '{text_substring}' (exact={exact}, roles={roles})")


def _tap_text_node(
    page,
    text_match: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 14,
    scroll_up_first: bool = False,
    exact: bool = False,
    allow_bottom_sheet: bool = False,
    sheet_scroll: bool = False,
):
    return _tap_clickable(
        page,
        text_match,
        viewport_w,
        viewport_h,
        max_scroll=max_scroll,
        scroll_up_first=scroll_up_first,
        exact=exact,
        allow_bottom_sheet=allow_bottom_sheet,
        sheet_scroll=sheet_scroll,
        roles=None,
    )


def _tap_macro_row(page, muscle_label: str, viewport_w: int, viewport_h: int):
    for _ in range(16):
        nodes = _find_nodes(
            page,
            lambda n: (
                _node_text(n).startswith(muscle_label)
                and ("sets" in _node_text(n) or _node_text(n) == muscle_label)
                and n["rect"]["y"] >= 70
                and n["rect"]["bottom"] <= viewport_h - 90
                and n["rect"]["h"] >= 16
                and n["rect"]["w"] >= 30
            ),
        )
        if nodes:
            btn_nodes = [n for n in nodes if n["role"] == "button" and n["rect"]["h"] <= 85]
            pick = btn_nodes[0] if btn_nodes else sorted(nodes, key=lambda n: n["rect"]["w"] * n["rect"]["h"])[0]
            _click_node_center(page, pick)
            time.sleep(0.35)
            return pick
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=220)
        time.sleep(0.1)
    raise AssertionError(f"Could not find macro row for '{muscle_label}'")


def _queue_7_op_batch(page):
    """Queues a realistic 7-op bulk proposal exercising all new PT Coach Feedback commands."""
    full = H.agent_exec(page, "get_full_snapshot", {})["data"]
    active_id = full["activeRoutineId"]
    routine = next(r for r in full["routines"] if r["id"] == active_id)
    day = routine["days"][0]
    ex0 = day["exercises"][0]
    res = H.agent_exec(
        page,
        "batch",
        {
            "reason": "7-step PT Coach tune-up",
            "ops": [
                {
                    "command": "update_routine_exercise",
                    "args": {
                        "routineId": active_id,
                        "dayId": day["id"],
                        "exerciseId": ex0["exerciseId"],
                        "targetSets": 4,
                        "supersetGroupId": "A",
                        "finalSetDrop": True,
                    },
                },
                {"command": "update_settings", "args": {"maxSetsPerDay": 20}},
                {"command": "update_settings", "args": {"maxSessionMinutes": 60}},
                {"command": "update_settings", "args": {"trainingPhase": "Cut Phase"}},
                {
                    "command": "update_profile",
                    "args": {"excludedPatterns": ["no_deep_squat"]},
                },
                {
                    "command": "update_subgroup_bias",
                    "args": {"ignoredSubgroups": ["obliquesDeepCore"]},
                },
                {
                    "command": "update_routine_cardio",
                    "args": {
                        "routineId": active_id,
                        "dayId": day["id"],
                        "postCardio": {"type": "inclineWalk", "targetMinutes": 15},
                    },
                },
            ],
        },
    )
    assert res.get("ok") is True, f"Failed to queue 7-op batch: {res}"
    audit_id = res.get("auditId") or res["data"]["auditEntry"]["id"]
    return audit_id, day, ex0


def _type_into_textbox(page, text: str, y_min: int = 50, y_max: int = 800, index: int = 0):
    tbs = _find_nodes(
        page,
        lambda n: (n["role"] == "textbox" or n["tag"] == "input" or n["tag"] == "textarea")
        and n["role"] != "slider"
        and n["rect"]["w"] > 60
        and n["rect"]["h"] >= 18
        and y_min <= n["rect"]["y"] <= y_max,
    )
    tbs.sort(key=lambda n: n["rect"]["y"])
    if tbs:
        pick = tbs[min(index, len(tbs) - 1)]
        _click_node_center(page, pick)
    else:
        inp = page.locator("textarea, input:not([role='slider'])").first
        inp.wait_for(state="attached", timeout=10000)
        box = inp.bounding_box()
        if box and box["width"] > 0:
            page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
        else:
            inp.evaluate("el => { el.focus(); el.click(); }")
    time.sleep(0.18)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    time.sleep(0.08)
    if text:
        page.keyboard.type(text, delay=10)
    time.sleep(0.25)


def _drag_slider_to_fraction(page, fraction: float):
    """Clicks/drags the Flutter semantics slider thumb along its track to [0.0, 1.0]."""
    sliders = _find_nodes(
        page,
        lambda n: n["role"] == "slider" and n["rect"]["w"] >= 16 and n["rect"]["h"] >= 16,
    )
    assert sliders, "Could not find slider in semantics tree"
    r = sliders[0]["rect"]
    cy = r["y"] + r["h"] / 2
    vp_w = (page.viewport_size or {}).get("width", 390)
    track_left = 44.0
    track_right = float(vp_w - 44)
    target_x = track_left + (track_right - track_left) * max(0.0, min(1.0, fraction))
    start_x = r["x"] + r["w"] / 2
    page.mouse.move(start_x, cy)
    page.mouse.down()
    page.mouse.move(target_x, cy, steps=10)
    page.mouse.up()
    time.sleep(0.28)


# =============================================================================
# UAT-PT-01: Expandable 7-Action Bulk Proposals (Inbox & Audit Log)
# =============================================================================
def test_uat_pt_01_expandable_7_action_bulk_proposals(browser, base_url: str):
    print("\n=== UAT-PT-01: Expandable 7-Action Bulk Proposals (Inbox & Audit Log) ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-PT-01-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)
            audit_id, day, ex0 = _queue_7_op_batch(page)

            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_top(page, w, h)
            time.sleep(0.3)

            inbox_txt = H.page_semantics_text(page)
            _assert_clean_copy(inbox_txt, f"{tag}/inbox-collapsed")
            assert "Show all 7 actions (+2 more)" in inbox_txt, (
                f"[{tag}] Expected 'Show all 7 actions (+2 more)' toggle in Inbox; got: {inbox_txt[:700]}"
            )
            assert day["id"] not in inbox_txt, (
                f"[{tag}] Raw day ID '{day['id']}' leaked into Inbox summary!"
            )

            # Expand 7-action proposal in Inbox
            _tap_clickable(page, "Show all 7 actions", w, h, max_scroll=6, scroll_up_first=True)
            expanded_txt = H.page_semantics_text(page)
            _assert_clean_copy(expanded_txt, f"{tag}/inbox-expanded")
            assert "Show fewer actions" in expanded_txt, f"[{tag}] Expected 'Show fewer actions' after expand"
            assert "post-cardio" in expanded_txt.lower() or "cardio" in expanded_txt.lower() or "incline" in expanded_txt.lower(), (
                f"[{tag}] Expected 7th cardio action visible when expanded; text={expanded_txt[:900]}"
            )
            assert "obliquesDeepCore" in expanded_txt.lower() or "ignore" in expanded_txt.lower(), (
                f"[{tag}] Expected 6th ignored subgroup action visible when expanded"
            )
            H.assert_no_horizontal_overflow(page, w, f"{tag}/inbox-expanded")

            # Collapse back
            _tap_clickable(page, "Show fewer actions", w, h, max_scroll=6)
            assert "Show all 7 actions (+2 more)" in H.page_semantics_text(page), (
                f"[{tag}] Collapse did not restore 'Show all 7 actions (+2 more)'"
            )

            # Approve bulk proposal -> verify all 7 changes applied
            _tap_clickable(page, f"Approve proposal {audit_id}", w, h, max_scroll=6)
            time.sleep(0.45)

            full_after = H.agent_exec(page, "get_full_snapshot", {})["data"]
            settings = full_after["settings"]
            assert settings.get("maxSetsPerDay") == 20, f"[{tag}] Expected maxSetsPerDay=20, got {settings}"
            assert settings.get("maxSessionMinutes") == 60, f"[{tag}] Expected maxSessionMinutes=60, got {settings}"
            assert "cut" in str(settings.get("trainingPhase", "")).lower(), (
                f"[{tag}] Expected Cut Phase applied, got {settings.get('trainingPhase')}"
            )
            assert "no_deep_squat" in full_after["profile"].get("excludedPatterns", []), (
                f"[{tag}] Expected no_deep_squat applied: {full_after['profile']}"
            )
            assert "obliquesDeepCore" in settings.get("ignoredSubgroups", []), (
                f"[{tag}] Expected obliques ignored: {settings}"
            )
            updated_routine = next(r for r in full_after["routines"] if r["id"] == full_after["activeRoutineId"])
            updated_day = next(d for d in updated_routine["days"] if d["id"] == day["id"])
            updated_ex0 = next(e for e in updated_day["exercises"] if e["exerciseId"] == ex0["exerciseId"])
            assert updated_ex0.get("supersetGroupId") == "A", f"[{tag}] Expected supersetGroupId='A': {updated_ex0}"
            assert updated_ex0.get("finalSetDrop") is True, f"[{tag}] Expected finalSetDrop=True: {updated_ex0}"
            assert updated_day.get("postCardio") is not None, f"[{tag}] Expected postCardio applied: {updated_day}"

            # Scroll to Audit Log Bulk Update entry -> wait for SnackBar -> expand & collapse all 7 actions
            _scroll_until_visible(page, "Show all 7 actions", w, h, max_scroll=36, target_top_y=220)
            for _ in range(18):
                if "Bulk update approved" not in H.page_semantics_text(page):
                    break
                time.sleep(0.3)
            time.sleep(0.2)
            audit_collapsed = H.page_semantics_text(page)
            assert "Show all 7 actions" in audit_collapsed, (
                f"[{tag}] Expected 'Show all 7 actions' toggle in Audit Log; got: {audit_collapsed[-700:]}"
            )
            _tap_clickable(page, "Show all 7 actions", w, h, max_scroll=6)
            time.sleep(0.35)
            audit_expanded = H.page_semantics_text(page)
            _assert_clean_copy(audit_expanded, f"{tag}/audit-expanded")
            assert "Hide 7 actions" in audit_expanded, (
                f"[{tag}] Expected 'Hide 7 actions' in Audit Log; got: {audit_expanded[-700:]}"
            )
            H.assert_no_horizontal_overflow(page, w, f"{tag}/audit-expanded")

            _tap_clickable(page, "Hide 7 actions", w, h, max_scroll=6)
            assert "Show all 7 actions" in H.page_semantics_text(page), (
                f"[{tag}] Audit Log did not collapse back to 'Show all 7 actions'"
            )

            # Revert 7-action bulk entry -> verify full restore
            _tap_clickable(page, f"Revert agent action {audit_id}", w, h, max_scroll=8)
            time.sleep(0.45)
            full_rev = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert full_rev["settings"].get("maxSetsPerDay") is None, (
                f"[{tag}] Revert did not clear maxSetsPerDay: {full_rev['settings']}"
            )
            assert "no_deep_squat" not in full_rev["profile"].get("excludedPatterns", []), (
                f"[{tag}] Revert did not clear excludedPatterns: {full_rev['profile']}"
            )
            assert "obliquesDeepCore" not in full_rev["settings"].get("ignoredSubgroups", []), (
                f"[{tag}] Revert did not clear ignoredSubgroups: {full_rev['settings']}"
            )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-PT-02: Temporary Injuries & Contraindication Guardrails
# =============================================================================
def test_uat_pt_02_injuries_and_contraindications(browser, base_url: str):
    print("\n=== UAT-PT-02: Temporary Injuries & Contraindication Guardrails ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-PT-02-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # Baseline prediction for Barbell Deadlift before injury
            base_pred = H.agent_exec(page, "get_prediction", {"exerciseId": "ex_barbell_deadlift", "desiredReps": 5})
            assert base_pred.get("ok") is True, f"[{tag}] Baseline get_prediction failed: {base_pred}"

            # 1. Open Settings -> scroll to Temporary Injuries & Recovery
            _open_settings(page, w, h, tag)
            _scroll_until_visible(page, "INJURY & RECOVERY", w, h, max_scroll=20, target_top_y=120)
            txt = H.page_semantics_text(page)
            _assert_clean_copy(txt, f"{tag}/injuries-empty")
            assert "No active injuries." in txt, f"[{tag}] Expected empty injuries state"

            # Tap Add -> verify Log Temporary Injury sheet (Wrist, Left, Moderate 5/10 default)
            _tap_clickable(page, "Add", w, h, max_scroll=4, exact=True)
            time.sleep(0.35)
            sheet_txt = H.page_semantics_text(page)
            _assert_clean_copy(sheet_txt, f"{tag}/injury-sheet-open")
            assert "Log Temporary Injury" in sheet_txt, f"[{tag}] Injury editor sheet did not open"
            assert "4–6 Moderate" in sheet_txt, f"[{tag}] Expected Moderate default preview"
            assert "Left" in sheet_txt and "Right" in sheet_txt and "Both" in sheet_txt, (
                f"[{tag}] Expected Left/Right/Both side chips for Wrist"
            )

            # Drag slider -> Mild (1-3), then Severe (7-10)
            _drag_slider_to_fraction(page, 0.10)
            assert "1–3 Mild" in H.page_semantics_text(page), f"[{tag}] Slider left did not enter Mild zone"
            _drag_slider_to_fraction(page, 0.90)
            assert "7–10 Severe" in H.page_semantics_text(page), f"[{tag}] Slider right did not enter Severe zone"

            # Enter optional note & Save
            _type_into_textbox(page, "Sore on deep wrist extension", y_min=200, y_max=h)
            _tap_clickable(page, "Save Injury Guard", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.4)

            snap1 = H.agent_exec(page, "get_full_snapshot", {})["data"]
            injs1 = snap1["profile"]["activeInjuries"]
            assert len(injs1) == 1, f"[{tag}] Expected 1 active injury, got {injs1}"
            assert injs1[0]["region"] == "wrist" and injs1[0]["side"] == "left" and injs1[0]["severity"] >= 7, (
                f"[{tag}] Unexpected wrist injury payload: {injs1[0]}"
            )
            wrist_id = injs1[0]["id"]

            # Reload & verify persistence
            _reload_page(page)
            snap_reload = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert len(snap_reload["profile"]["activeInjuries"]) == 1, (
                f"[{tag}] Active injury did not persist across reload!"
            )

            # Reopen Settings -> tap active Wrist row to edit note -> verify updated in place
            _open_settings(page, w, h, f"{tag}/reopen")
            _scroll_until_visible(page, "INJURY & RECOVERY", w, h, max_scroll=20, target_top_y=120)
            _tap_text_node(page, "Sore on deep wrist extension", w, h, max_scroll=6)
            time.sleep(0.35)
            assert "Edit Temporary Injury" in H.page_semantics_text(page), (
                f"[{tag}] Tapping injury row did not open Edit Temporary Injury sheet"
            )
            _type_into_textbox(page, "Updated wrist guard note", y_min=200, y_max=h)
            _tap_clickable(page, "Save Injury Guard", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.35)

            injs_edit = H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]["activeInjuries"]
            assert len(injs_edit) == 1 and injs_edit[0]["notes"] == "Updated wrist guard note", (
                f"[{tag}] Edit in place failed: {injs_edit}"
            )

            # Verify same-(region, side) dedupe on + Add
            _tap_clickable(page, "Add", w, h, max_scroll=4, exact=True)
            time.sleep(0.3)
            _type_into_textbox(page, "Deduped wrist note", y_min=200, y_max=h)
            _tap_clickable(page, "Save Injury Guard", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.35)
            injs_dedupe = H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]["activeInjuries"]
            assert len(injs_dedupe) == 1 and injs_dedupe[0]["id"] == wrist_id and injs_dedupe[0]["notes"] == "Deduped wrist note", (
                f"[{tag}] Same-(region, side) deduplication failed: {injs_dedupe}"
            )

            # Add midline Lower Back injury -> verify Side selector hidden
            _tap_clickable(page, "Add", w, h, max_scroll=4, exact=True)
            time.sleep(0.3)
            _tap_clickable(page, "Lower Back", w, h, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.2)
            lb_sheet_txt = H.page_semantics_text(page)
            assert "Left" not in lb_sheet_txt and "Right" not in lb_sheet_txt, (
                f"[{tag}] Side selector should be hidden for midline Lower Back! txt={lb_sheet_txt[:500]}"
            )
            _drag_slider_to_fraction(page, 0.72)  # Severe ~7/10
            _tap_clickable(page, "Save Injury Guard", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.4)

            injs2 = H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]["activeInjuries"]
            assert len(injs2) == 2, f"[{tag}] Expected 2 active injuries, got {injs2}"

            # Verify injury load engine modulates Barbell Deadlift & filters high-stress lifts from proposals
            inj_pred = H.agent_exec(page, "get_prediction", {"exerciseId": "ex_barbell_deadlift", "desiredReps": 5})["data"]
            assert inj_pred.get("injuryAdjustment") is not None and inj_pred["injuryAdjustment"].get("isAffected") is True, (
                f"[{tag}] Expected Barbell Deadlift affected by Lower Back injury: {inj_pred}"
            )
            assert inj_pred["injuryAdjustment"]["loadMultiplier"] <= 0.75, (
                f"[{tag}] Expected load reduction <= 0.75 on Barbell Deadlift: {inj_pred['injuryAdjustment']}"
            )
            assert inj_pred["injuryAdjustment"]["avoidRecommended"] is True, (
                f"[{tag}] Expected avoidRecommended=True on Barbell Deadlift: {inj_pred['injuryAdjustment']}"
            )

            # Navigate back -> Coach tab -> verify Active Injury Guard pill -> tap navigates to Settings!
            _tap_settings_back(page, w, h, tag)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-pill")
            _scroll_top(page, w, h)
            coach_txt = H.page_semantics_text(page)
            _assert_clean_copy(coach_txt, f"{tag}/coach-injury-pill")
            assert "Active Injury Guard (2)" in coach_txt, (
                f"[{tag}] Missing Active Injury Guard (2) pill on Coach AI; got: {coach_txt[:500]}"
            )
            _tap_text_node(page, "Active Injury Guard (2)", w, h, max_scroll=4)
            time.sleep(0.45)
            assert "Settings" in H.page_semantics_text(page) or "INJURY & RECOVERY" in H.page_semantics_text(page), (
                f"[{tag}] Tapping Active Injury Guard pill did not navigate to Settings!"
            )

            # 1-tap Recovered on both injuries -> verify instant recovery restores baseline!
            _scroll_until_visible(page, "INJURY & RECOVERY", w, h, max_scroll=20, target_top_y=120)
            _tap_clickable(page, "Recovered", w, h, max_scroll=4, exact=True)
            time.sleep(0.35)
            assert len(H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]["activeInjuries"]) == 1, (
                f"[{tag}] First 1-tap Recovered did not remove injury"
            )
            _tap_clickable(page, "Recovered", w, h, max_scroll=4, exact=True)
            time.sleep(0.35)
            assert len(H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]["activeInjuries"]) == 0, (
                f"[{tag}] Second 1-tap Recovered did not clear injuries"
            )
            restored_pred = H.agent_exec(page, "get_prediction", {"exerciseId": "ex_barbell_deadlift", "desiredReps": 5})["data"]
            adj_after = restored_pred.get("injuryAdjustment")
            assert adj_after is None or not adj_after.get("isAffected"), (
                f"[{tag}] Recovery did not restore Barbell Deadlift baseline: {restored_pred}"
            )

            # 2. Training Guardrails: ContraindicationPattern chips + fuzzy-search Excluded Exercises
            _scroll_until_visible(page, "TRAINING GUARDRAILS", w, h, max_scroll=22, target_top_y=120)
            _tap_clickable(page, "No Deep Squat", w, h, max_scroll=4)
            _tap_clickable(page, "No Heavy Hinge", w, h, max_scroll=4)
            time.sleep(0.35)

            prof_g = H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]
            assert "no_deep_squat" in prof_g["excludedPatterns"] and "no_heavy_hinge" in prof_g["excludedPatterns"], (
                f"[{tag}] Excluded patterns not saved: {prof_g['excludedPatterns']}"
            )

            # Verify strict Agent Bridge validation rejects typos and canonicalizes case
            bad_p = H.agent_exec(page, "update_profile", {"excludedPatterns": ["no_heavy_hinges"]})
            assert bad_p.get("ok") is False, f"[{tag}] Expected typo pattern to be rejected: {bad_p}"

            # Fuzzy-search & exclude Bulgarian Split Squat via picker sheet
            _tap_clickable(page, "Exclude", w, h, max_scroll=6, exact=True)
            time.sleep(0.35)
            assert "Exclude Exercises" in H.page_semantics_text(page), f"[{tag}] Exclude picker did not open"
            _type_into_textbox(page, "Bulgarian", y_min=100, y_max=450)
            time.sleep(0.3)
            _tap_text_node(page, "Bulgarian Split Squat", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.25)
            _tap_clickable(page, "Done", w, h, max_scroll=4, exact=True, allow_bottom_sheet=True)
            time.sleep(0.35)

            prof_ex = H.agent_exec(page, "get_full_snapshot", {})["data"]["profile"]
            assert "ex_bulgarian_split_squat" in prof_ex["excludedExerciseIds"], (
                f"[{tag}] Bulgarian Split Squat was not excluded: {prof_ex['excludedExerciseIds']}"
            )
            assert "Bulgarian Split Squat" in H.page_semantics_text(page), (
                f"[{tag}] Excluded exercise chip not rendered"
            )

            # Verify contraindications hard-block unsafe lifts in Coach AI subgroup proposals
            sci = H.agent_exec(page, "get_science_insights", {})["data"]
            blocked_ids = {"ex_barbell_back_squat", "ex_bulgarian_split_squat", "ex_barbell_deadlift", "ex_romanian_deadlift"}
            for s in sci.get("subgroupSuggestions", []):
                assert s.get("recommendedExerciseId") not in blocked_ids, (
                    f"[{tag}] Contraindication leaked unsafe lift into proposal: {s}"
                )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-PT-03: Session Budget Caps, Cut Phase Scaling & Subgroup Ignore Toggle
# =============================================================================
def test_uat_pt_03_budgets_cut_phase_and_subgroup_ignore(browser, base_url: str):
    print("\n=== UAT-PT-03: Session Budget Caps, Cut Phase Scaling & Subgroup Ignore ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-PT-03-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # Measure Maintain Phase target explicitly before switching to Cut Phase
            assert H.agent_exec(page, "update_settings", {"trainingPhase": "Maintain Phase"}).get("ok") is True
            maint_sci = H.agent_exec(page, "get_science_insights", {})["data"]
            assert maint_sci.get("phase") == "maintain", f"[{tag}] Expected phase='maintain', got {maint_sci.get('phase')}"
            maint_chest = next(m for m in maint_sci["muscleVolumes"] if m["muscle"] == "chest")

            # Activate Cut Phase + custom non-preset budget cap (18 sets) via Agent Bridge
            res = H.agent_exec(
                page,
                "update_settings",
                {"trainingPhase": "Cut Phase", "maxSetsPerDay": 18, "maxSessionMinutes": 60},
            )
            assert res.get("ok") is True, f"[{tag}] update_settings failed: {res}"
            time.sleep(0.3)

            # Verify Cut Phase 0.75x scaling in engine science report
            cut_sci = H.agent_exec(page, "get_science_insights", {})["data"]
            assert cut_sci.get("phase") == "cut", f"[{tag}] Expected phase='cut', got {cut_sci.get('phase')}"
            cut_chest = next(m for m in cut_sci["muscleVolumes"] if m["muscle"] == "chest")
            assert (
                cut_chest["optimalRangeSets"][0] < maint_chest["optimalRangeSets"][0]
                and cut_chest["optimalRangeSets"][1] < maint_chest["optimalRangeSets"][1]
            ), f"[{tag}] Expected Cut Phase scaled optimalRangeSets < Maintain: cut={cut_chest}, maint={maint_chest}"

            # Check Settings Session Budget Caps card: Cut indicator + dynamic 18 sets chip + tap 16 sets
            _open_settings(page, w, h, tag)
            _scroll_until_visible(page, "SESSION BUDGET CAPS", w, h, max_scroll=24, target_top_y=120)
            s_txt = H.page_semantics_text(page)
            _assert_clean_copy(s_txt, f"{tag}/settings-budget")
            assert "0.75×" in s_txt and "Cut Phase active" in s_txt, (
                f"[{tag}] Missing Cut Phase 0.75x indicator in Settings; got: {s_txt[:600]}"
            )
            assert "18 sets" in s_txt, f"[{tag}] Dynamic custom chip '18 sets' missing in Settings"
            assert "30 sets" in s_txt, f"[{tag}] '30 sets' chip missing in Settings"
            _tap_clickable(page, "16 sets", w, h, max_scroll=4, exact=True)
            time.sleep(0.3)
            assert H.agent_exec(page, "get_full_snapshot", {})["data"]["settings"]["maxSetsPerDay"] == 16, (
                f"[{tag}] Tapping 16 sets in Settings did not update store"
            )

            # Reload and verify persistence
            _reload_page(page)
            reloaded_settings = H.agent_exec(page, "get_full_snapshot", {})["data"]["settings"]
            assert reloaded_settings["maxSetsPerDay"] == 16 and reloaded_settings["maxSessionMinutes"] == 60, (
                f"[{tag}] Budget caps did not persist across reload: {reloaded_settings}"
            )

            # Coach AI tab -> Session Budget Caps card (Cut badge + 30 sets parity + tap 20 sets)
            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_until_visible(page, "Session Budget Caps", w, h, max_scroll=18, target_top_y=120)
            c_txt = H.page_semantics_text(page)
            _assert_clean_copy(c_txt, f"{tag}/coach-budget")
            assert "Cut · 0.75× vol" in c_txt, f"[{tag}] Missing 'Cut · 0.75× vol' badge on Coach AI"
            assert "30 sets" in c_txt, f"[{tag}] Missing '30 sets' parity chip on Coach AI"
            _tap_clickable(page, "20 sets", w, h, max_scroll=4, exact=True)
            time.sleep(0.3)
            assert H.agent_exec(page, "get_full_snapshot", {})["data"]["settings"]["maxSetsPerDay"] == 20, (
                f"[{tag}] Tapping 20 sets on Coach AI did not update store"
            )

            # Subgroup Priority Bias sheet: Auto Balance / Manual (0 RPG), Priority toggle-off, Maintenance, Reset, Ignore
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=180)
            _tap_clickable(page, "Subgroup priority bias", w, h, max_scroll=6)
            time.sleep(0.4)

            bias_txt = H.page_semantics_text(page)
            _assert_clean_copy(bias_txt, f"{tag}/bias-sheet")
            assert "Auto Balance" in bias_txt and "Manual" in bias_txt, (
                f"[{tag}] Expected Auto Balance & Manual copy in Bias sheet"
            )

            # Switch to Manual -> tap Priority (1st subgroup = Upper Chest) -> 1.25x -> re-tap -> 1.00x
            _tap_clickable(page, "Manual mode", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)
            _tap_clickable(page, "Priority", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True, index=0, prefer_smallest=False)
            time.sleep(0.25)
            assert "1.25×" in H.page_semantics_text(page), f"[{tag}] Tapping Priority did not set 1.25×"
            _tap_clickable(page, "Priority", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True, index=0, prefer_smallest=False)
            time.sleep(0.25)
            assert "1.25×" not in H.page_semantics_text(page), f"[{tag}] Re-tapping Priority did not toggle off to 1.00×"

            # Tap Maintenance -> 0.70x -> Reset -> 1.00x
            _tap_clickable(page, "Maintenance", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True, index=0, prefer_smallest=False)
            time.sleep(0.25)
            assert "0.70×" in H.page_semantics_text(page), f"[{tag}] Tapping Maintenance did not set 0.70×"
            _tap_clickable(page, "Reset", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.25)
            assert "0.70×" not in H.page_semantics_text(page), f"[{tag}] Reset did not restore 1.00×"

            # Tap Ignore on Upper Chest -> Save -> verify persisted + Ignored badge in Weekly Fractional Volume
            _tap_clickable(page, "Ignore", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True, index=0, prefer_smallest=False)
            time.sleep(0.25)
            assert "Ignored" in H.page_semantics_text(page), f"[{tag}] Ignore chip did not mark Upper Chest Ignored"
            _tap_clickable(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.45)

            assert "upperChest" in H.agent_exec(page, "get_full_snapshot", {})["data"]["settings"]["ignoredSubgroups"], (
                f"[{tag}] ignoredSubgroups did not save upperChest"
            )

            # Reload and confirm persistence + UI Ignored badge + suppressed from proposals
            _reload_page(page)
            snap_ign = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert "upperChest" in snap_ign["settings"]["ignoredSubgroups"], (
                f"[{tag}] ignoredSubgroups did not persist across reload!"
            )
            for p in snap_ign.get("pendingSubgroupProposals", []):
                assert p.get("subgroup") != "upperChest", (
                    f"[{tag}] Ignored subgroup upperChest still generated a proposal: {p}"
                )

            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/ignored-badge")
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=180)
            _tap_macro_row(page, "Chest", w, h)
            time.sleep(0.3)
            chest_txt = H.page_semantics_text(page)
            _assert_clean_copy(chest_txt, f"{tag}/chest-expanded")
            assert "Ignored" in chest_txt, f"[{tag}] Expected 'Ignored' badge inside expanded Chest row!"

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-PT-04: Superset & Final-Set Drop Badges, Separated Duration & Active Workout Injury Guard
# =============================================================================
def test_uat_pt_04_supersets_drops_duration_and_active_injury_guard(browser, base_url: str):
    print("\n=== UAT-PT-04: Supersets, Final-Set Drops, Separated Duration & Active Workout Injury Guard ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-PT-04-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # 1. Verify opt-in warm-up cardio: commercial gym preset routine has warmupCardio == None
            full0 = H.agent_exec(page, "get_full_snapshot", {})["data"]
            active_id = full0["activeRoutineId"]
            routine = next(r for r in full0["routines"] if r["id"] == active_id)
            day0 = routine["days"][0]
            assert day0.get("warmupCardio") is None, (
                f"[{tag}] Commercial gym routine should have opt-in warmupCardio == None, got {day0.get('warmupCardio')}"
            )

            # Set postCardio via Agent Bridge `update_routine_cardio` + custom Agent Bridge superset 'SS1' on ex2
            cardio_res = H.agent_exec(
                page,
                "update_routine_cardio",
                {
                    "routineId": active_id,
                    "dayId": day0["id"],
                    "postCardio": {"type": "inclineWalk", "targetMinutes": 15},
                },
            )
            assert cardio_res.get("ok") is True, f"[{tag}] update_routine_cardio failed: {cardio_res}"
            if len(day0["exercises"]) > 2:
                ss_custom = H.agent_exec(
                    page,
                    "update_routine_exercise",
                    {
                        "routineId": active_id,
                        "dayId": day0["id"],
                        "exerciseId": day0["exercises"][2]["exerciseId"],
                        "supersetGroupId": "SS1",
                    },
                )
                assert ss_custom.get("ok") is True, f"[{tag}] setting custom SS1 failed: {ss_custom}"
            time.sleep(0.3)

            # Verify Idle Workout Next Workout hero shows separated lifting vs post-cardio duration
            _tap_bottom_tab(page, "Workout", w, h, f"{tag}/idle")
            idle_txt = H.page_semantics_text(page)
            _assert_clean_copy(idle_txt, f"{tag}/idle")
            assert "m lifting" in idle_txt and "+ 15m post-cardio" in idle_txt, (
                f"[{tag}] Idle hero missing separated lifting/post-cardio duration; txt={idle_txt[:600]}"
            )
            assert "warm-up" not in idle_txt.lower(), f"[{tag}] Unexpected warm-up cardio on commercial gym preset"

            # 2. Routines tab -> expand active routine -> Edit day -> toggle Superset A & Drop Set (+1) + verify SS1
            _tap_bottom_tab(page, "Routines", w, h, f"{tag}/routines")
            time.sleep(0.3)
            _tap_text_node(page, routine["name"], w, h, max_scroll=6)
            time.sleep(0.35)
            _tap_clickable(page, f"Edit training day {day0['name']}", w, h, max_scroll=10)
            time.sleep(0.45)

            editor_txt = H.page_semantics_text(page)
            _assert_clean_copy(editor_txt, f"{tag}/day-editor")
            assert "m lifting" in editor_txt and "+ 15m post-cardio" in editor_txt, (
                f"[{tag}] Day editor missing live separated duration preview"
            )

            # Resolve exercise names from list_exercises so we target exact exercise cards in Day Editor
            ex_map = {e["id"]: e["name"] for e in H.agent_exec(page, "list_exercises", {})["data"]["exercises"]}
            ex0_name = ex_map[day0["exercises"][0]["exerciseId"]]
            ex1_name = ex_map[day0["exercises"][1]["exerciseId"]]

            def _tap_editor_chip_for_exercise(ex_name: str, chip_label: str):
                for _ in range(14):
                    groups = _find_nodes(
                        page,
                        lambda n: n["role"] == "group" and ex_name in _node_text(n),
                    )
                    if groups:
                        g = groups[0]["rect"]
                        chips = _find_nodes(
                            page,
                            lambda n: n["role"] == "checkbox"
                            and _exact_label(n, chip_label)
                            and n["rect"]["y"] >= max(160, g["y"] - 4)
                            and n["rect"]["bottom"] <= min(h - 80, g["bottom"] + 4)
                            and n["rect"]["h"] >= 24,
                        )
                        if chips:
                            _click_node_center(page, chips[0])
                            time.sleep(0.35)
                            return
                    _scroll_sheet(page, w, h, delta=180, steps=1)
                raise AssertionError(f"[{tag}] Could not find '{chip_label}' chip inside '{ex_name}' card")

            _tap_editor_chip_for_exercise(ex0_name, "A")
            _tap_editor_chip_for_exercise(ex0_name, "Drop Set (+1)")
            _tap_editor_chip_for_exercise(ex1_name, "A")

            # Verify custom 'SS1' chip is visible when scrolling down to exercise 2
            if len(day0["exercises"]) > 2:
                found_ss1 = False
                for _ in range(6):
                    if "SS1" in H.page_semantics_text(page):
                        found_ss1 = True
                        break
                    _scroll_sheet(page, w, h, delta=200, steps=1)
                assert found_ss1, f"[{tag}] Custom Agent Bridge superset ID 'SS1' not preserved in Routine Day Editor!"

            _tap_clickable(page, "Save Training Day", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.45)

            # Assert persisted supersetGroupId & finalSetDrop + Routine Day badges
            full_saved = H.agent_exec(page, "get_full_snapshot", {})["data"]
            saved_day = next(
                d for d in next(r for r in full_saved["routines"] if r["id"] == active_id)["days"] if d["id"] == day0["id"]
            )
            assert saved_day["exercises"][0].get("supersetGroupId") == "A", f"[{tag}] Ex 0 superset not saved: {saved_day['exercises'][0]}"
            assert saved_day["exercises"][0].get("finalSetDrop") is True, f"[{tag}] Ex 0 finalSetDrop not saved: {saved_day['exercises'][0]}"
            assert saved_day["exercises"][1].get("supersetGroupId") == "A", f"[{tag}] Ex 1 superset not saved: {saved_day['exercises'][1]}"

            rout_txt = H.page_semantics_text(page)
            _assert_clean_copy(rout_txt, f"{tag}/routine-badges")
            assert "Superset A" in rout_txt and "Drop Set (+1)" in rout_txt, (
                f"[{tag}] Missing Superset A / Drop Set (+1) badges on Routine Day card"
            )
            assert "m lifting" in rout_txt and "+ 15m post-cardio" in rout_txt, (
                f"[{tag}] Missing separated duration on Routine Day card"
            )

            # 3. Log Severe Right Shoulder injury -> Start Active Workout -> verify header duration, badges, & 1-tap Injury Guard chip!
            inj_res = H.agent_exec(
                page,
                "update_profile",
                {
                    "activeInjuries": [
                        {
                            "id": "inj_shoulder_uat",
                            "region": "shoulder",
                            "side": "right",
                            "severity": 7,
                            "notes": "Anterior delt pinch on heavy press",
                        }
                    ]
                },
            )
            assert inj_res.get("ok") is True, f"[{tag}] Failed to seed shoulder injury: {inj_res}"
            time.sleep(0.3)

            _tap_bottom_tab(page, "Workout", w, h, f"{tag}/start-workout")
            _tap_clickable(page, f"Start workout {day0['name']}", w, h, max_scroll=6, scroll_up_first=True)
            time.sleep(0.55)

            active_txt = H.page_semantics_text(page)
            _assert_clean_copy(active_txt, f"{tag}/active-workout")
            assert "m lifting" in active_txt and "+ 15m post-cardio" in active_txt, (
                f"[{tag}] Active workout header missing separated duration; txt={active_txt[:600]}"
            )
            assert "Optional Warm-up" in active_txt, (
                f"[{tag}] Expected 'Optional Warm-up' label on opt-in commercial gym preset; txt={active_txt[:600]}"
            )
            assert "Superset A" in active_txt and "Drop Set (+1)" in active_txt, (
                f"[{tag}] Active workout card missing Superset A / Drop Set (+1) badges"
            )
            assert "Swap" in active_txt and ("Shoulder" in active_txt or "unload" in active_txt.lower() or "guard" in active_txt.lower() or "50%" in active_txt or "25%" in active_txt), (
                f"[{tag}] Missing inline Injury Guard chip on affected active exercise; txt={active_txt[:800]}"
            )

            # Tap inline Injury Guard chip directly -> opens joint-safe Busy Gym Backups in 1 tap
            _tap_clickable(page, "Injury Guard", w, h, max_scroll=6)
            time.sleep(0.4)
            backups_txt = H.page_semantics_text(page)
            _assert_clean_copy(backups_txt, f"{tag}/active-backups")
            assert "All same-muscle backups stress" in backups_txt, (
                f"[{tag}] Expected protective empty injury-safe backups banner under 7/10 Shoulder injury; txt={backups_txt[:900]}"
            )
            assert "Cable Face Pull" not in backups_txt and "Rear Delt" not in backups_txt, (
                f"[{tag}] Unsafe cross-muscle backup leaked for Barbell Bench Press under 7/10 Shoulder injury! txt={backups_txt[:900]}"
            )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-PT-05: Bombadil Autonomous Property-Based Explorer
# =============================================================================
def test_uat_pt_05_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-PT-05: Bombadil Autonomous Exploration (PT Feedback + Injuries + Bulk Ops) ===")
    for seed, dark, w, h in [(5101, False, 390, 844), (5102, True, 360, 800)]:
        tag = f"UAT-PT-05-{'dark' if dark else 'light'}-{w}x{h}"
        rng = random.Random(seed)
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _queue_7_op_batch(page)
            H.agent_exec(
                page,
                "update_profile",
                {
                    "excludedPatterns": ["no_deep_squat"],
                    "activeInjuries": [
                        {"id": "inj_b_wrist", "region": "wrist", "side": "left", "severity": 5}
                    ],
                },
            )
            H.agent_exec(page, "update_settings", {"trainingPhase": "Cut Phase", "maxSetsPerDay": 20, "maxSessionMinutes": 60})
            time.sleep(0.3)

            def _check_invariants(step_label: str):
                H.assert_no_runtime_errors(errs, f"{tag}/{step_label}", ignore_camera=True)
                H.assert_no_horizontal_overflow(page, w, f"{tag}/{step_label}")
                txt = H.page_semantics_text(page)
                _assert_clean_copy(txt, f"{tag}/{step_label}")
                st = H.agent_exec(page, "get_state", {})
                assert st.get("ok") is True, f"[{tag}/{step_label}] get_state failed: {st}"

            actions = [
                "toggle_coach_batch",
                "settings_guardrails_toggle",
                "settings_budget_toggle",
                "coach_bias_ignore_cycle",
                "routines_inspect",
                "agent_probe",
                "switch_tab",
            ]
            for step in range(20):
                act = rng.choice(actions)
                if act == "toggle_coach_batch":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_top(page, w, h)
                    try:
                        txt = H.page_semantics_text(page)
                        if "Show all 7 actions" in txt:
                            _tap_clickable(page, "Show all 7 actions", w, h, max_scroll=3)
                        elif "Show fewer actions" in txt:
                            _tap_clickable(page, "Show fewer actions", w, h, max_scroll=3)
                    except AssertionError:
                        pass
                elif act == "settings_guardrails_toggle":
                    _open_settings(page, w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "TRAINING GUARDRAILS", w, h, max_scroll=20, target_top_y=120)
                    try:
                        _tap_clickable(page, rng.choice(["No Deep Squat", "No Heavy Hinge", "No Overhead Press"]), w, h, max_scroll=4)
                    except AssertionError:
                        pass
                    _tap_settings_back(page, w, h, f"{tag}/s{step}")
                elif act == "settings_budget_toggle":
                    _open_settings(page, w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "SESSION BUDGET CAPS", w, h, max_scroll=24, target_top_y=120)
                    try:
                        _tap_clickable(page, rng.choice(["16 sets", "20 sets", "24 sets", "30 sets"]), w, h, max_scroll=4, exact=True)
                    except AssertionError:
                        pass
                    _tap_settings_back(page, w, h, f"{tag}/s{step}")
                elif act == "coach_bias_ignore_cycle":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=180)
                    try:
                        _tap_clickable(page, "Subgroup priority bias", w, h, max_scroll=4)
                        time.sleep(0.3)
                        _tap_clickable(page, "Ignore", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True, index=0, prefer_smallest=False)
                        _tap_clickable(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                    except AssertionError:
                        page.keyboard.press("Escape")
                        time.sleep(0.2)
                elif act == "routines_inspect":
                    _tap_bottom_tab(page, "Routines", w, h, f"{tag}/s{step}")
                    H.scroll_down(page, w, h, steps=2, delta=240)
                elif act == "agent_probe":
                    sci = H.agent_exec(page, "get_science_insights", {})
                    assert sci.get("ok") is True, f"[{tag}/s{step}] get_science_insights failed"
                    full = H.agent_exec(page, "get_full_snapshot", {})
                    assert full.get("ok") is True and "jointStressMap" in full["data"] and "customExercises" in full["data"], (
                        f"[{tag}/s{step}] get_full_snapshot missing jointStressMap/customExercises"
                    )
                elif act == "switch_tab":
                    _tap_bottom_tab(page, rng.choice(BOTTOM_TABS), w, h, f"{tag}/s{step}")

                _check_invariants(f"step-{step}-{act}")

            print(f"  PASS {tag} (20 autonomous steps, 0 invariant violations)")
        finally:
            ctx.close()


# =============================================================================
# Gate 3 Visual QA Preview Capture (Screenshots + Walkthrough .webm Video)
# =============================================================================
def _seed_rich_preview_state(page, dark: bool):
    """Seeds realistic PT Coach Feedback + Temporary Injuries state for clean visual QA captures."""
    H.agent_exec(
        page,
        "update_settings",
        {
            "themeMode": "dark" if dark else "light",
            "trainingPhase": "Cut Phase",
            "maxSetsPerDay": 20,
            "maxSessionMinutes": 60,
        },
    )
    H.agent_exec(
        page,
        "update_profile",
        {
            "excludedPatterns": ["no_deep_squat", "no_heavy_hinge"],
            "excludedExerciseIds": ["ex_bulgarian_split_squat"],
            "activeInjuries": [
                {
                    "id": "inj_wrist_prev",
                    "region": "wrist",
                    "side": "left",
                    "severity": 5,
                    "notes": "Mild soreness on deep wrist extension",
                },
                {
                    "id": "inj_shoulder_prev",
                    "region": "shoulder",
                    "side": "right",
                    "severity": 7,
                    "notes": "Anterior shoulder pinch on heavy pressing",
                },
                {
                    "id": "inj_lb_prev",
                    "region": "lowerBack",
                    "side": "bilateral",
                    "severity": 3,
                    "notes": "Mild lumbar tightness after travel",
                },
            ],
        },
    )
    H.agent_exec(
        page,
        "update_subgroup_bias",
        {"biases": {"sideDelts": 1.25}, "ignoredSubgroups": ["upperChest", "obliquesDeepCore"]},
    )
    full = H.agent_exec(page, "get_full_snapshot", {})["data"]
    active_id = full["activeRoutineId"]
    routine = next(r for r in full["routines"] if r["id"] == active_id)
    day0 = routine["days"][0]
    H.agent_exec(
        page,
        "update_routine_exercise",
        {
            "routineId": active_id,
            "dayId": day0["id"],
            "exerciseId": day0["exercises"][0]["exerciseId"],
            "supersetGroupId": "A",
            "finalSetDrop": True,
        },
    )
    H.agent_exec(
        page,
        "update_routine_exercise",
        {
            "routineId": active_id,
            "dayId": day0["id"],
            "exerciseId": day0["exercises"][1]["exerciseId"],
            "supersetGroupId": "A",
        },
    )
    H.agent_exec(
        page,
        "update_routine_cardio",
        {
            "routineId": active_id,
            "dayId": day0["id"],
            "postCardio": {"type": "inclineWalk", "targetMinutes": 15},
        },
    )
    audit_id, _, _ = _queue_7_op_batch(page)
    time.sleep(0.35)
    return routine, day0, audit_id


def _clean_shot(page, path: Path):
    """Moves pointer to top-left corner so stray Flutter Web hover tooltips never obscure screenshots."""
    page.mouse.move(2, 2)
    time.sleep(0.22)
    page.screenshot(path=str(path))


def capture_gate3_previews(browser, base_url: str, out_dir: Path = PREVIEW_DIR):
    print(f"\n=== Capturing Gate 3 Visual QA Screenshots & Video to {out_dir} ===")
    out_dir.mkdir(parents=True, exist_ok=True)
    for old_f in list(out_dir.glob("*.webm")) + list(out_dir.glob("*.png")):
        old_f.unlink()

    captured = []

    for dark in (False, True):
        theme = "dark" if dark else "light"
        for w, h in ((390, 844), (360, 800)):
            vp = f"{w}x{h}"
            ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
            try:
                routine, day0, audit_id = _seed_rich_preview_state(page, dark=dark)
                _assert_theme_rgb(page, dark, f"preview-{theme}-{vp}")

                # 1. Coach AI Inbox: Active Injury Guard pill + Expanded 7-action bulk proposal
                _tap_bottom_tab(page, "Coach", w, h, f"preview-{theme}-{vp}/inbox")
                _scroll_top(page, w, h)
                time.sleep(0.3)
                _tap_clickable(page, "Show all 7 actions", w, h, max_scroll=6, scroll_up_first=True)
                _scroll_top(page, w, h)
                time.sleep(0.35)
                p1 = out_dir / f"01_coach_7op_inbox_expanded_{theme}_{vp}.png"
                _clean_shot(page, p1)
                captured.append(p1)

                # 2. Approve 7-op batch -> Audit Log expanded + 1-tap Revert Change
                _tap_clickable(page, f"Approve proposal {audit_id}", w, h, max_scroll=8)
                _scroll_until_visible(page, "Show all 7 actions", w, h, max_scroll=36, target_top_y=210)
                time.sleep(4.2)  # let SnackBar dismiss cleanly
                _tap_clickable(page, "Show all 7 actions", w, h, max_scroll=6)
                time.sleep(0.35)
                p2 = out_dir / f"02_coach_audit_7op_expanded_{theme}_{vp}.png"
                _clean_shot(page, p2)
                captured.append(p2)

                # 3. Coach AI Session Budget Caps (Cut 0.75x) + Weekly Fractional Volume (Chest expanded showing Ignored badge)
                H.agent_exec(
                    page,
                    "update_subgroup_bias",
                    {"biases": {"sideDelts": 1.25}, "ignoredSubgroups": ["upperChest", "obliquesDeepCore"]},
                )
                time.sleep(0.25)
                _scroll_until_visible(page, "Session Budget Caps", w, h, max_scroll=22, target_top_y=152)
                time.sleep(0.3)
                p3 = out_dir / f"03_coach_budget_cut_phase_{theme}_{vp}.png"
                _clean_shot(page, p3)
                captured.append(p3)

                _scroll_until_visible(page, "Weekly Fractional Volume", w, h, max_scroll=22, target_top_y=152)
                _tap_macro_row(page, "Chest", w, h)
                time.sleep(0.3)
                p4 = out_dir / f"04_coach_volume_ignored_subgroup_{theme}_{vp}.png"
                _clean_shot(page, p4)
                captured.append(p4)

                # 5. Subgroup Priority Bias sheet open (Auto Balance/Manual, Priority/Maintenance/Ignore pills, Ignored active)
                _scroll_until_visible(page, "Weekly Fractional Volume", w, h, max_scroll=22, target_top_y=152)
                _tap_clickable(page, "Subgroup priority bias", w, h, max_scroll=4)
                time.sleep(0.45)
                p5 = out_dir / f"05_coach_bias_sheet_ignore_{theme}_{vp}.png"
                _clean_shot(page, p5)
                captured.append(p5)
                _tap_clickable(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.35)

                # 6. Settings: Temporary Injuries & Recovery (3-tier Mild/Moderate/Severe + Recovered) + Training Guardrails
                _open_settings(page, w, h, f"preview-{theme}-{vp}/settings")
                _scroll_until_visible(page, "INJURY & RECOVERY", w, h, max_scroll=20, target_top_y=92)
                time.sleep(0.35)
                p6 = out_dir / f"06_settings_injuries_card_{theme}_{vp}.png"
                _clean_shot(page, p6)
                captured.append(p6)

                # 7. Settings: Log/Edit Temporary Injury bottom sheet (BodyRegion, Side, Severity slider + live preview)
                _tap_clickable(page, "Add", w, h, max_scroll=4, exact=True)
                time.sleep(0.4)
                p7 = out_dir / f"07_settings_injury_editor_sheet_{theme}_{vp}.png"
                _clean_shot(page, p7)
                captured.append(p7)
                page.mouse.click(w // 2, 36)
                time.sleep(0.45)

                # 8. Settings: Training Guardrails & Session Budget Caps (Cut 0.75x indicator + chips)
                _scroll_until_visible(page, "TRAINING GUARDRAILS", w, h, max_scroll=22, target_top_y=92)
                time.sleep(0.35)
                p8 = out_dir / f"08_settings_guardrails_and_budgets_{theme}_{vp}.png"
                _clean_shot(page, p8)
                captured.append(p8)

                _scroll_until_visible(page, "SESSION BUDGET CAPS", w, h, max_scroll=24, target_top_y=96)
                time.sleep(0.35)
                p8b = out_dir / f"09_settings_session_budgets_cut_{theme}_{vp}.png"
                _clean_shot(page, p8b)
                captured.append(p8b)
                _tap_settings_back(page, w, h, f"preview-{theme}-{vp}/back")

                # 10. Routines screen: Expanded Day showing Superset A, Drop Set (+1), separated ~Xm lifting + 15m post-cardio
                _tap_bottom_tab(page, "Routines", w, h, f"preview-{theme}-{vp}/routines")
                _scroll_top(page, w, h)
                _tap_text_node(page, routine["name"], w, h, max_scroll=6)
                time.sleep(0.4)
                p9 = out_dir / f"10_routines_superset_drop_duration_{theme}_{vp}.png"
                _clean_shot(page, p9)
                captured.append(p9)

                # 11. Routine Day Editor open showing live separated duration + Superset/Drop toggles
                _tap_clickable(page, f"Edit training day {day0['name']}", w, h, max_scroll=10)
                time.sleep(0.4)
                _scroll_sheet(page, w, h, delta=235, steps=1)
                time.sleep(0.3)
                p10 = out_dir / f"11_routine_day_editor_superset_drop_{theme}_{vp}.png"
                _clean_shot(page, p10)
                captured.append(p10)
                page.mouse.click(w // 2, 24)
                time.sleep(0.45)

                # 12. Active Workout: separated live duration header + Superset A + Drop Set (+1) + Injury Guard chip + Backups
                _tap_bottom_tab(page, "Workout", w, h, f"preview-{theme}-{vp}/workout")
                _scroll_top(page, w, h)
                _tap_clickable(page, f"Start workout {day0['name']}", w, h, max_scroll=6, scroll_up_first=True)
                time.sleep(0.5)
                p11 = out_dir / f"12_active_workout_injury_guard_badges_{theme}_{vp}.png"
                _clean_shot(page, p11)
                captured.append(p11)

                # Tap inline Injury Guard chip directly to show 1-tap joint-safe Backups panel
                _tap_clickable(page, "Injury Guard", w, h, max_scroll=6)
                time.sleep(0.45)
                p12 = out_dir / f"13_active_workout_injury_backups_open_{theme}_{vp}.png"
                _clean_shot(page, p12)
                captured.append(p12)

                H.assert_no_runtime_errors(errs, f"preview-{theme}-{vp}")
            finally:
                ctx.close()

    # Walkthrough .webm video (390x844, 2x DPR) covering Light + Dark across all new PT feedback flows
    video_tmp_dir = out_dir / "_video_tmp"
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)
    ctx = _new_context(browser, 390, 844, dpr=2, record_video_dir=video_tmp_dir)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        H.wait_for_app_ready(page)
        routine, day0, audit_id = _seed_rich_preview_state(page, dark=False)
        time.sleep(0.4)

        # Light Mode: Coach AI Inbox 7-op expand -> Approve -> Audit Log expand
        _tap_bottom_tab(page, "Coach", 390, 844, "vid/coach-light")
        _scroll_top(page, 390, 844)
        time.sleep(0.8)
        _tap_clickable(page, "Show all 7 actions", 390, 844, max_scroll=6, scroll_up_first=True)
        time.sleep(1.0)
        _tap_clickable(page, f"Approve proposal {audit_id}", 390, 844, max_scroll=8)
        time.sleep(0.8)
        _scroll_until_visible(page, "Show all 7 actions", 390, 844, max_scroll=36, target_top_y=210)
        time.sleep(0.8)
        _tap_clickable(page, "Show all 7 actions", 390, 844, max_scroll=6)
        time.sleep(1.0)

        # Budget Caps + Subgroup Ignore sheet
        H.agent_exec(
            page,
            "update_subgroup_bias",
            {"biases": {"sideDelts": 1.25}, "ignoredSubgroups": ["upperChest", "obliquesDeepCore"]},
        )
        _scroll_until_visible(page, "Session Budget Caps", 390, 844, max_scroll=22, target_top_y=152)
        time.sleep(0.7)
        _scroll_until_visible(page, "Weekly Fractional Volume", 390, 844, max_scroll=22, target_top_y=152)
        _tap_macro_row(page, "Chest", 390, 844)
        time.sleep(0.7)
        _scroll_until_visible(page, "Weekly Fractional Volume", 390, 844, max_scroll=22, target_top_y=152)
        _tap_clickable(page, "Subgroup priority bias", 390, 844, max_scroll=4)
        time.sleep(0.9)
        _tap_clickable(page, "Save", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.5)

        # Tap Active Injury Guard pill -> Settings Injuries + Guardrails + Budgets
        _scroll_top(page, 390, 844)
        time.sleep(0.5)
        _tap_text_node(page, "Active Injury Guard", 390, 844, max_scroll=4)
        time.sleep(0.7)
        _scroll_until_visible(page, "INJURY & RECOVERY", 390, 844, max_scroll=20, target_top_y=92)
        time.sleep(0.9)
        _tap_clickable(page, "Add", 390, 844, max_scroll=4, exact=True)
        time.sleep(0.9)
        page.mouse.click(195, 36)
        time.sleep(0.45)
        _scroll_until_visible(page, "TRAINING GUARDRAILS", 390, 844, max_scroll=22, target_top_y=92)
        time.sleep(0.8)
        _scroll_until_visible(page, "SESSION BUDGET CAPS", 390, 844, max_scroll=24, target_top_y=96)
        time.sleep(0.8)
        _tap_settings_back(page, 390, 844, "vid/back")

        # Switch to Dark Mode -> Routines Superset/Drop + Active Workout Injury Guard & Backups
        H.agent_exec(page, "update_settings", {"themeMode": "dark"})
        time.sleep(0.5)
        _tap_bottom_tab(page, "Routines", 390, 844, "vid/routines-dark")
        _tap_text_node(page, routine["name"], 390, 844, max_scroll=6)
        time.sleep(0.9)
        _tap_bottom_tab(page, "Workout", 390, 844, "vid/workout-dark")
        _scroll_top(page, 390, 844)
        _tap_clickable(page, f"Start workout {day0['name']}", 390, 844, max_scroll=6, scroll_up_first=True)
        time.sleep(1.0)
        _tap_clickable(page, "Injury Guard", 390, 844, max_scroll=6)
        time.sleep(1.2)

        H.assert_no_runtime_errors(errs, "preview-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    dest_video = out_dir / "pt_feedback_walkthrough.webm"
    if video_path and Path(video_path).exists():
        shutil.move(video_path, dest_video)
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)

    assert dest_video.exists() and dest_video.stat().st_size > 10_000, (
        f"Walkthrough video missing or too small: {dest_video}"
    )
    print(f"  Captured {len(captured)} PNG screenshots + video {dest_video.name} ({dest_video.stat().st_size:,} bytes)")
    return captured, dest_video


def main():
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for PT Coach Feedback & Bulk Ops")
    parser.add_argument("--capture-preview", action="store_true", help="Also capture Gate 3 PNGs & .webm")
    parser.add_argument("--only-preview", action="store_true", help="Only capture Gate 3 PNGs & .webm")
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    test_uat_pt_01_expandable_7_action_bulk_proposals(browser, base_url)
                    test_uat_pt_02_injuries_and_contraindications(browser, base_url)
                    test_uat_pt_03_budgets_cut_phase_and_subgroup_ignore(browser, base_url)
                    test_uat_pt_04_supersets_drops_duration_and_active_injury_guard(browser, base_url)
                    test_uat_pt_05_bombadil_explorer(browser, base_url)
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    print("\nALL GATE 2 PT COACH FEEDBACK & BULK OPS UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
