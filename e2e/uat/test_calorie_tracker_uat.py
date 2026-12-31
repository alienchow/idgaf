"""Gate 2 Live Playwright + Bombadil UAT Suite for 4-Layer Calorie Tracker,
Multi-Schedule Supplement Reminders, IA Refactor, and Adaptive TDEE Weight Trajectory ML.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers across Light & Dark (`390x844` & `360x800`):
- UAT-CAL-01: Top-bar Navigation to Nutrition & Supplements from any tab, due-supplement
  dot clearing, Daily Calorie Cap & Macro Ledger, Date Navigation Bar, Section Filter
  (`All | Meals | Supplements`), Settings Category Filter & shortcut, Coach AI CTA.
- UAT-CAL-02: 4-Layer Food Logging — Fuzzy Search (including SG Hawker items like
  Hainanese Steamed Chicken Rice & Kopi-C Kosong) + serving multiplier scaling,
  Quick Add + validation (`NaN`/negative rejection) + Save to My Foods, Barcode sheet
  fallback + offline permanent cache hit, Meal deletion, Date switching, & reload persistence.
- UAT-CAL-03: Multi-Schedule Supplements (`Daily`, `Hourly` multi-slot without wiping
  earlier doses, `Every N Days`, `Weekly`), 1-tap `Take`/`Taken` + streak, `Test Push`
  graceful Web feedback, edit & delete.
- UAT-CAL-04: Layer 4 AI Meal Bridge (`AI Meal` -> `AgentBridgeScreen` hint banner ->
  paste `log_food_entry` JSON -> Coach Inbox approval -> daily kcal update -> Audit Log
  1-tap `Revert Change` -> clean restoration) + `get_nutrition_summary` & adversarial safety.
- UAT-CAL-05: Metrics `Calorie Intake & Weight Forecast` dual stacked chart (Cold-Start
  `Building calibration: X/7 paired days` & Calibrated `Adaptive ML Energy Model` with
  `14D`/`30D`/`90D`, 2x2 KPI strip, `Adaptive ML` badge on Nutrition, plus Metrics domain
  filter & Measurement History collapse toggle).
- UAT-CAL-06: Bombadil autonomous property-based exploration enforcing zero console/page/
  Flutter overflow/horizontal overflow/NaN/Infinity/Ai/RPG defects on every step.
- Gate 3 Preview Capture (`--capture-preview`):
  Saves 2x DPR Light & Dark PNGs (`390x844` & `360x800`) + walkthrough `.webm` video to
  `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_calorie_tracker/`.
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
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H

BOTTOM_TABS = ["Routines", "Library", "Workout", "Metrics", "Coach"]
PREVIEW_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/"
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_calorie_tracker"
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


def _local_date_key(days_ago: int = 0) -> str:
    dt = datetime.now() - timedelta(days=days_ago)
    return dt.strftime("%Y-%m-%d")


def _local_iso(days_ago: int = 0, hour: int = 12, minute: int = 0) -> str:
    dt = (datetime.now() - timedelta(days=days_ago)).replace(
        hour=hour, minute=minute, second=0, microsecond=0
    )
    return dt.isoformat()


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
):
    ctx = _new_context(browser, width, height, dpr=dpr)
    page = ctx.new_page()
    err_state = H.attach_error_listeners(page, base_url)
    page.goto(base_url, wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    res = H.agent_exec(
        page, "update_settings", {"themeMode": "dark" if dark else "light"}
    )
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
    """Collects all Flutter Web flt-semantics and input/textarea elements with bounding boxes."""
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
    """Returns combined text from visible rendered semantics/input nodes (excluding 0x0 hidden flt-text-editing inputs)."""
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
        assert luma < 55, (
            f"[{label}] Expected Dark background luma < 55, got rgb={rgb} (luma={luma:.1f})"
        )
    else:
        assert luma > 205, (
            f"[{label}] Expected Light background luma > 205, got rgb={rgb} (luma={luma:.1f})"
        )


def _assert_clean_copy(text: str, label: str):
    assert re.search(r"\bAi\b", text) is None, (
        f"[{label}] Found lowercase 'Ai' typo in UI copy"
    )
    assert re.search(r"\bRPG\b", text) is None, (
        f"[{label}] Found banned user-facing 'RPG' copy in UI!"
    )
    assert "NaN" not in text and "Infinity" not in text, (
        f"[{label}] Found NaN/Infinity in UI text!"
    )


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


def _open_nutrition(page, viewport_w: int, viewport_h: int, label: str = ""):
    nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and "Nutrition" in _node_text(n)
        and n["rect"]["y"] < 90
        and n["rect"]["w"] >= 16,
    )
    assert nodes, f"[{label}] Could not find top-nav Nutrition button"
    _click_node_center(page, nodes[0])
    time.sleep(0.45)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label}/nutrition")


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


def _tap_appbar_back(page, viewport_w: int, viewport_h: int, label: str = ""):
    nodes = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and "Back" in _node_text(n)
        and n["rect"]["y"] < 90
        and n["rect"]["w"] >= 16,
    )
    assert nodes, f"[{label}] Could not find AppBar Back button"
    _click_node_center(page, nodes[0])
    time.sleep(0.6)


def _ensure_on_shell(page, viewport_w: int, viewport_h: int, label: str = ""):
    """Pops any remaining pushed routes until the 5-tab bottom navigation bar is visible."""
    for _ in range(4):
        if _get_bottom_nav_nodes(page, viewport_h):
            return
        nodes = _find_nodes(
            page,
            lambda n: n["role"] == "button"
            and "Back" in _node_text(n)
            and n["rect"]["y"] < 90
            and n["rect"]["w"] >= 16,
        )
        if nodes:
            _click_node_center(page, nodes[0])
            time.sleep(0.6)
        else:
            time.sleep(0.3)
    assert _get_bottom_nav_nodes(page, viewport_h), f"[{label}] Failed to return to main shell"


def _dismiss_bottom_sheet(page, viewport_w: int):
    """Dismisses an open Flutter Web modal bottom sheet via its top scrim area."""
    page.mouse.click(viewport_w // 2, 18)
    time.sleep(0.45)
    # If focus was inside a TextField and first tap only unfocused, tap scrim once more
    if "DAILY ENERGY" not in H.page_semantics_text(page):
        page.mouse.click(viewport_w // 2, 18)
        time.sleep(0.4)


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
    page.mouse.move(viewport_w // 2, int(viewport_h * 0.56))
    for _ in range(steps):
        page.mouse.wheel(0, delta)
        time.sleep(0.08)
    time.sleep(0.12)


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
        min_y = 60
        max_bottom = viewport_h - 10
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        min_y = 48
        max_bottom = viewport_h - 16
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
    raise AssertionError(
        f"Could not find clickable matching '{text_substring}' (exact={exact}, roles={roles})"
    )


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
    index: int = 0,
    prefer_smallest: bool = True,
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
        index=index,
        prefer_smallest=prefer_smallest,
    )


def _type_input_by_label(page, label_substring: str, value: str, allow_sheet_scroll: bool = False, viewport_w: int = 390, viewport_h: int = 844):
    """Finds an <input>/<textarea> or textbox semantics node matching label_substring and enters text."""
    for _ in range(6 if allow_sheet_scroll else 2):
        nodes = _find_nodes(
            page,
            lambda n: (n["tag"] in ("input", "textarea") or n["role"] == "textbox")
            and (label_substring.lower() in _node_text(n).lower())
            and n["rect"]["w"] > 10
            and n["rect"]["h"] > 10,
        )
        if nodes:
            nodes.sort(key=lambda n: (n["tag"] not in ("input", "textarea"), n["rect"]["w"] * n["rect"]["h"]))
            target = nodes[0]
            _click_node_center(page, target)
            time.sleep(0.18)
            page.keyboard.press("Control+a")
            page.keyboard.press("Backspace")
            if value:
                page.keyboard.type(value, delay=6)
            time.sleep(0.18)
            return target
        if allow_sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=180, steps=1)
        else:
            time.sleep(0.15)
    all_inputs = [
        (n["tag"], n["role"], _node_text(n), n["rect"])
        for n in _find_nodes(page, lambda n: n["tag"] in ("input", "textarea") or n["role"] == "textbox")
    ]
    raise AssertionError(
        f"Could not find input matching '{label_substring}'. Available inputs: {all_inputs}"
    )


def _type_input_by_index(page, index: int, value: str):
    """Focuses the Nth visible <input>/<textarea> (sorted top-to-bottom, left-to-right) and enters text."""
    nodes = _find_nodes(
        page,
        lambda n: n["tag"] in ("input", "textarea")
        and n["rect"]["w"] > 10
        and n["rect"]["h"] > 10,
    )
    nodes.sort(key=lambda n: (n["rect"]["y"] // 12, n["rect"]["x"]))
    assert len(nodes) > index, f"Expected input at index {index}, found {len(nodes)}: {nodes}"
    target = nodes[index]
    _click_node_center(page, target)
    time.sleep(0.18)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    if value:
        page.keyboard.type(value, delay=6)
    time.sleep(0.18)
    return target


def _scroll_until_visible(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 24,
    target_top_y: int = 120,
    scroll_top_first: bool = True,
):
    if scroll_top_first:
        _scroll_top(page, viewport_w, viewport_h)
    for _ in range(max_scroll):
        nodes = _find_nodes(
            page,
            lambda n: text_substring in _node_text(n)
            and 0 < n["rect"]["h"] <= 260
            and n["rect"]["w"] > 0
            and n["rect"]["y"] >= 45
            and n["rect"]["y"] <= viewport_h - 60,
        )
        if nodes:
            nodes.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            node = nodes[0]
            for _adj in range(18):
                dy = node["rect"]["y"] - target_top_y
                if abs(dy) <= 18:
                    break
                prev_y = node["rect"]["y"]
                step_y = max(-240.0, min(240.0, dy * 0.85))
                if abs(step_y) < 16:
                    step_y = 16.0 if dy > 0 else -16.0
                page.mouse.move(viewport_w // 2, viewport_h // 2)
                page.mouse.wheel(0, step_y)
                time.sleep(0.1)
                updated = _find_nodes(
                    page,
                    lambda n: text_substring in _node_text(n)
                    and 0 < n["rect"]["h"] <= 260
                    and n["rect"]["w"] > 0,
                )
                if not updated:
                    break
                updated.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
                node = updated[0]
                if abs(node["rect"]["y"] - prev_y) <= 1:
                    break
            return node
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
        time.sleep(0.1)
    return None


def _build_calibrated_snapshot(base_snap: dict, dark: bool = False, include_today_meals: bool = True, include_multi_supps: bool = True) -> dict:
    """Seeds a realistic 21-day calibrated Adaptive TDEE + Weight Trajectory dataset.

    - User profile: Cut Phase, 21 days of weigh-ins declining smoothly from 78.4 kg -> 76.9 kg
      with realistic day-to-day water noise.
    - 21 days of paired calorie logs averaging ~1920 kcal/day (triggers Adaptive ML calibration
      with `isCalibrated == true`, `pairedLoggedDays >= 14`, negative `predictedWeeklyDeltaKg`,
      and clear 4W/8W ML forecast projection).
    - Optionally populates Today with SG Hawker & gym meals, cached barcode item, and
      multi-schedule supplements (Daily Creatine, Hourly Electrolytes, Every 3d Vitamin D3,
      Weekly Omega-3).
    """
    snap = json.loads(json.dumps(base_snap))
    snap["themeMode"] = "dark" if dark else "light"
    snap["trainingPhase"] = "Cut Phase"
    snap["activeSession"] = None

    # 21 days of weigh-ins (every 1-2 days, with tiny water fluctuations)
    body_metrics = []
    food_logs = []
    water_noise = [0.0, 0.15, -0.1, 0.2, -0.05, 0.1, -0.15, 0.05, 0.12, -0.08, 0.0, 0.1, -0.12, 0.06, -0.04, 0.08, -0.1, 0.05, -0.03, 0.04, 0.0]
    daily_kcals = [1980, 1890, 2050, 1920, 1860, 2120, 1910, 1950, 1880, 1990, 1930, 2080, 1870, 1940, 1900, 1960, 1840, 2020, 1910, 1930, 1950]

    for idx in range(21):
        d_ago = 21 - idx  # 21..1 days ago
        dk = _local_date_key(d_ago)
        # Smoothly trend from 78.4 kg down to ~76.95 kg (-0.5 kg/wk cut)
        base_w = 78.4 - (idx * 0.072)
        weight = round(base_w + water_noise[idx], 2)
        bf = round(16.8 - (idx * 0.045), 1)
        smm = round(35.8 + (idx * 0.005), 2)
        body_metrics.append(
            {
                "id": f"bm_cal_{idx}",
                "recordedAt": _local_iso(d_ago, hour=7, minute=30),
                "weightKg": weight,
                "bodyFatPercent": bf,
                "skeletalMuscleMassKg": smm,
                "visceralFatLevel": 6,
                "sourceDevice": "InBody 570",
                "notes": "Morning fasted weigh-in",
            }
        )
        # Two logged meals per historical day so paired daily totals are realistic
        kcal_total = daily_kcals[idx]
        lunch_kcal = round(kcal_total * 0.52)
        dinner_kcal = kcal_total - lunch_kcal
        food_logs.append(
            {
                "id": f"fl_hist_{idx}_l",
                "dateKey": dk,
                "loggedAt": _local_iso(d_ago, hour=12, minute=30),
                "mealSlot": "lunch",
                "foodId": "food_sg_steamed_chicken_rice",
                "name": "Hainanese Steamed Chicken Rice",
                "servings": 1.0,
                "servingLabel": "1 plate (400 g)",
                "calories": float(lunch_kcal),
                "proteinGrams": 58.0,
                "carbsGrams": 82.0,
                "fatGrams": 24.0,
                "source": "catalog",
            }
        )
        food_logs.append(
            {
                "id": f"fl_hist_{idx}_d",
                "dateKey": dk,
                "loggedAt": _local_iso(d_ago, hour=19, minute=15),
                "mealSlot": "dinner",
                "foodId": "food_chicken_breast_cooked",
                "name": "Chicken Breast & Jasmine Rice",
                "servings": 1.0,
                "servingLabel": "1 bowl",
                "calories": float(dinner_kcal),
                "proteinGrams": 78.0,
                "carbsGrams": 74.0,
                "fatGrams": 18.0,
                "source": "catalog",
            }
        )

    # Today's weigh-in too
    body_metrics.append(
        {
            "id": "bm_cal_today",
            "recordedAt": _local_iso(0, hour=7, minute=30),
            "weightKg": 76.85,
            "bodyFatPercent": 15.8,
            "skeletalMuscleMassKg": 35.9,
            "visceralFatLevel": 6,
            "sourceDevice": "InBody 570",
            "notes": "Morning weigh-in",
        }
    )

    today_dk = _local_date_key(0)
    if include_today_meals:
        food_logs.extend(
            [
                {
                    "id": "fl_today_bf",
                    "dateKey": today_dk,
                    "loggedAt": _local_iso(0, hour=8, minute=15),
                    "mealSlot": "breakfast",
                    "foodId": "food_sg_kopi_c_kosong",
                    "name": "Kopi-C Kosong & Soft Boiled Eggs",
                    "servings": 1.0,
                    "servingLabel": "1 set",
                    "calories": 245.0,
                    "proteinGrams": 17.0,
                    "carbsGrams": 14.0,
                    "fatGrams": 13.0,
                    "source": "quick_add",
                },
                {
                    "id": "fl_today_lunch",
                    "dateKey": today_dk,
                    "loggedAt": _local_iso(0, hour=12, minute=40),
                    "mealSlot": "lunch",
                    "foodId": "food_sg_steamed_chicken_rice",
                    "name": "Hainanese Steamed Chicken Rice",
                    "servings": 1.0,
                    "servingLabel": "1 plate (400 g)",
                    "calories": 607.0,
                    "proteinGrams": 35.0,
                    "carbsGrams": 66.0,
                    "fatGrams": 22.0,
                    "source": "catalog",
                },
                {
                    "id": "fl_today_snack",
                    "dateKey": today_dk,
                    "loggedAt": _local_iso(0, hour=16, minute=10),
                    "mealSlot": "snack",
                    "foodId": "food_whey_isolate",
                    "name": "Whey Protein Isolate",
                    "servings": 1.5,
                    "servingLabel": "1 scoop (30 g)",
                    "calories": 180.0,
                    "proteinGrams": 40.5,
                    "carbsGrams": 3.0,
                    "fatGrams": 0.8,
                    "source": "catalog",
                },
            ]
        )

    snap["bodyMetrics"] = body_metrics
    snap["foodLogs"] = food_logs
    snap["customFoods"] = [
        {
            "id": "custom_barcode_yogurt",
            "name": "Meiji High Protein Greek Yogurt",
            "brand": "Meiji Singapore",
            "barcode": "8888021234567",
            "servingLabel": "1 cup (140 g)",
            "servingGrams": 140.0,
            "calories": 128.0,
            "proteinGrams": 15.0,
            "carbsGrams": 9.0,
            "fatGrams": 3.5,
            "category": "Barcode Cache",
            "isCustom": True,
        }
    ]

    if include_multi_supps:
        now = datetime.now()
        prior_hour = (now.hour - 2) % 24
        prior_slot = f"{today_dk}-{prior_hour:02d}"
        snap["supplementReminders"] = [
            {
                "id": "supp_creatine",
                "name": "Creatine Monohydrate",
                "doseLabel": "5 g",
                "reminderHour": 20,
                "reminderMinute": 0,
                "enabled": True,
                "scheduleType": "daily",
                "anchorDateKey": today_dk,
            },
            {
                "id": "supp_electrolytes",
                "name": "Electrolytes",
                "doseLabel": "1 sachet",
                "reminderHour": 8,
                "reminderMinute": 0,
                "enabled": True,
                "scheduleType": "hourly",
                "intervalHours": 4,
                "anchorDateKey": today_dk,
            },
            {
                "id": "supp_vit_d3",
                "name": "Vitamin D3 + K2",
                "doseLabel": "2000 IU",
                "reminderHour": 9,
                "reminderMinute": 0,
                "enabled": True,
                "scheduleType": "every_n_days",
                "intervalDays": 3,
                "anchorDateKey": today_dk,
            },
            {
                "id": "supp_omega3",
                "name": "Omega-3 Fish Oil",
                "doseLabel": "2 caps",
                "reminderHour": 13,
                "reminderMinute": 0,
                "enabled": True,
                "scheduleType": "weekly",
                "weekdays": [1, 3, 5],
                "anchorDateKey": today_dk,
            },
        ]
        # 5-day streak for Creatine + 1 prior hourly slot for Electrolytes (leaving current slot due!)
        supp_logs = []
        for d in range(5):
            supp_logs.append(
                {
                    "supplementId": "supp_creatine",
                    "dateKey": _local_date_key(d),
                    "takenAt": _local_iso(d, hour=20, minute=5),
                    "source": "app",
                }
            )
        if prior_hour < now.hour:
            supp_logs.append(
                {
                    "supplementId": "supp_electrolytes",
                    "dateKey": today_dk,
                    "slotKey": prior_slot,
                    "takenAt": _local_iso(0, hour=prior_hour, minute=10),
                    "source": "app",
                }
            )
        snap["supplementLogs"] = supp_logs

    return snap


# =============================================================================
# UAT-CAL-01: Top-Bar Navigation, Calorie Cap & Macros, Date Bar, IA Shortcuts
# =============================================================================
def test_uat_cal_01_navigation_caps_dates_and_ia(browser, base_url: str):
    print("\n=== UAT-CAL-01: Top-Bar Nav, Calorie Cap & Macros, Date Bar & IA Shortcuts ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAL-01-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # 1. Open Nutrition from default Workout tab via persistent top-bar icon
            _open_nutrition(page, w, h, tag)
            txt = H.page_semantics_text(page)
            _assert_clean_copy(txt, f"{tag}/initial")
            assert "Nutrition" in txt, f"[{tag}] Missing Nutrition title"
            assert "DAILY ENERGY" in txt, f"[{tag}] Missing DAILY ENERGY header"
            assert "Formula" in txt, f"[{tag}] Expected Formula badge in cold start"
            assert "kcal left" in txt, f"[{tag}] Missing remaining kcal pill"
            assert "Protein" in txt and "Carbs" in txt and "Fat" in txt, f"[{tag}] Missing macro columns"
            assert "Today" in txt, f"[{tag}] Missing Today date label"

            # 2. Section filter: Meals hides Supplements, Supplements hides Meals, All shows both
            _tap_clickable(page, "Meals", w, h, exact=True, max_scroll=2)
            txt_meals = H.page_semantics_text(page)
            assert "Breakfast" in txt_meals and "SUPPLEMENTS & REMINDERS" not in txt_meals, (
                f"[{tag}] Meals filter should show meals and hide supplements"
            )
            _tap_clickable(page, "Supplements", w, h, exact=True, max_scroll=2)
            txt_supps = H.page_semantics_text(page)
            assert "SUPPLEMENTS & REMINDERS" in txt_supps and "Search gym & SG hawker foods" not in txt_supps, (
                f"[{tag}] Supplements filter should show supplements and hide food input strip"
            )
            _tap_clickable(page, "All", w, h, exact=True, max_scroll=2)
            txt_all = H.page_semantics_text(page)
            assert "SUPPLEMENTS & REMINDERS" in txt_all and "Search gym & SG hawker foods" in txt_all, (
                f"[{tag}] All filter should restore both sections"
            )

            # 3. Date navigation bar: < -> Yesterday -> tap · Today -> Today -> > -> Tomorrow
            _tap_clickable(page, "Previous day", w, h, max_scroll=2, min_y_override=40)
            txt_yest = H.page_semantics_text(page)
            assert "Yesterday" in txt_yest and "· Today" in txt_yest, (
                f"[{tag}] Expected Yesterday + · Today jump cue, got: {txt_yest[:400]}"
            )
            _tap_text_node(page, "Yesterday", w, h, max_scroll=2, allow_bottom_sheet=True)
            txt_back = H.page_semantics_text(page)
            assert "Today" in txt_back and "Yesterday" not in txt_back, (
                f"[{tag}] Tapping date label did not jump back to Today"
            )
            _tap_clickable(page, "Next day", w, h, max_scroll=2, min_y_override=40)
            assert "Tomorrow" in H.page_semantics_text(page), f"[{tag}] Expected Tomorrow after Next day"
            _tap_text_node(page, "Tomorrow", w, h, max_scroll=2, allow_bottom_sheet=True)
            assert "Today" in H.page_semantics_text(page)

            # 4. Back -> open from Metrics tab -> Back -> open via Coach AI CTA -> Back
            _tap_appbar_back(page, w, h, tag)
            _tap_bottom_tab(page, "Metrics", w, h, tag)
            _open_nutrition(page, w, h, f"{tag}/from-metrics")
            assert "DAILY ENERGY" in H.page_semantics_text(page)
            _tap_appbar_back(page, w, h, tag)

            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_until_visible(page, "Open Calorie & Supplement Log", w, h, max_scroll=18, target_top_y=260)
            _tap_clickable(page, "Open Calorie & Supplement Log", w, h, max_scroll=4)
            assert "DAILY ENERGY" in H.page_semantics_text(page), f"[{tag}] Coach CTA failed to open NutritionScreen"
            _tap_appbar_back(page, w, h, tag)

            # 5. Settings Category Filter (`All | General | Safety | Data & AI`) + Nutrition shortcut
            _open_settings(page, w, h, tag)
            s_txt = H.page_semantics_text(page)
            assert "PREFERENCES & REMINDERS" in s_txt and "Calories & Supplement Reminders" in s_txt, (
                f"[{tag}] Missing Settings Nutrition Reminders shortcut card"
            )
            _tap_clickable(page, "Safety", w, h, exact=True, max_scroll=2)
            s_safety = H.page_semantics_text(page)
            assert "Calories & Supplement Reminders" not in s_safety and "TRAINING GUARDRAILS" in s_safety, (
                f"[{tag}] Safety category filter did not isolate safety settings"
            )
            _tap_clickable(page, "Data & AI", w, h, exact=True, max_scroll=2)
            s_data = H.page_semantics_text(page)
            assert "AI & DATA PORTABILITY" in s_data and "TRAINING GUARDRAILS" not in s_data, (
                f"[{tag}] Data & AI category filter did not isolate Data & AI settings"
            )
            _tap_clickable(page, "General", w, h, exact=True, max_scroll=2)
            _tap_text_node(page, "Calories & Supplement Reminders", w, h, max_scroll=4)
            assert "DAILY ENERGY" in H.page_semantics_text(page), f"[{tag}] Settings card failed to open NutritionScreen"

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAL-02: 4-Layer Food Logging, Validation, Barcode Cache, Delete & Persist
# =============================================================================
def test_uat_cal_02_four_layer_food_logging_delete_and_persistence(browser, base_url: str):
    print("\n=== UAT-CAL-02: Fuzzy Search (SG Hawker), Quick Add + Custom, Barcode Cache, Delete & Persist ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAL-02-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _open_nutrition(page, w, h, tag)

            # 1. Layer 1: Fuzzy Search SG Hawker (`Hainanese Steamed Chicken Rice`) + 1.5x serving scaling
            _tap_text_node(page, "Search gym & SG hawker foods", w, h, max_scroll=4)
            time.sleep(0.35)
            _type_input_by_label(page, "Chicken Rice", "chicken rice")
            time.sleep(0.3)
            search_txt = H.page_semantics_text(page)
            assert "Hainanese Steamed Chicken Rice" in search_txt, (
                f"[{tag}] Fuzzy search failed to surface SG hawker Hainanese Steamed Chicken Rice"
            )
            _tap_text_node(page, "Hainanese Steamed Chicken Rice", w, h, max_scroll=4, allow_bottom_sheet=True)
            time.sleep(0.3)
            # Tap 1.5x serving multiplier and select Lunch
            _tap_clickable(page, "1.5×", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            _tap_clickable(page, "Lunch", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            scaler_txt = H.page_semantics_text(page)
            assert "911 kcal" in scaler_txt or "910 kcal" in scaler_txt, (
                f"[{tag}] Expected 1.5x scaled Steamed Chicken Rice (~911 kcal), got: {scaler_txt[:500]}"
            )
            _tap_clickable(page, "Log ", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)

            summary1 = H.agent_exec(page, "get_nutrition_summary", {})
            assert summary1.get("ok") is True
            kcal1 = summary1["data"]["today"]["totalCalories"]
            assert 905 <= kcal1 <= 915, f"[{tag}] Expected ~910.5 kcal after 1.5x chicken rice, got {kcal1}"
            assert "Hainanese Steamed Chicken Rice" in H.page_semantics_text(page)

            # 2. Layer 3: Quick Add — verify NaN & negative calorie rejection, then log + Save to My Foods
            _scroll_top(page, w, h)
            _tap_text_node(page, "Quick Add", w, h, max_scroll=3)
            time.sleep(0.35)
            _type_input_by_label(page, "Meal Name", "Kaya Toast Set")
            _type_input_by_label(page, "Calories", "NaN")
            _tap_clickable(page, "Log Meal", w, h, exact=True, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            err_txt = H.page_semantics_text(page)
            assert "Enter valid calories" in err_txt, f"[{tag}] Expected NaN rejection error in Quick Add"

            _type_input_by_label(page, "Calories", "-150")
            _tap_clickable(page, "Log Meal", w, h, exact=True, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            assert "Enter valid calories" in H.page_semantics_text(page), f"[{tag}] Expected negative rejection in Quick Add"

            # Now enter valid Quick Add macros + Save to My Foods
            _type_input_by_label(page, "Calories", "340")
            _type_input_by_label(page, "Protein", "12")
            _type_input_by_label(page, "Carbs", "42")
            _type_input_by_label(page, "Fat", "14")
            _tap_clickable(page, "Breakfast", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True, sheet_scroll=True)
            _tap_clickable(page, "Save to My Foods", w, h, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            _tap_clickable(page, "Log Meal", w, h, exact=True, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)

            summary2 = H.agent_exec(page, "get_nutrition_summary", {})
            kcal2 = summary2["data"]["today"]["totalCalories"]
            assert abs(kcal2 - (kcal1 + 340.0)) < 1.0, f"[{tag}] Expected {kcal1 + 340}, got {kcal2}"

            # Confirm saved custom food is immediately searchable in Layer 1 Fuzzy Search!
            _scroll_top(page, w, h)
            _tap_text_node(page, "Search gym & SG hawker foods", w, h, max_scroll=3)
            time.sleep(0.3)
            _type_input_by_label(page, "Chicken Rice", "Kaya Toast Set")
            time.sleep(0.25)
            assert "Kaya Toast Set" in H.page_semantics_text(page), (
                f"[{tag}] Save to My Foods item not searchable in Fuzzy Search"
            )
            _dismiss_bottom_sheet(page, w)
            time.sleep(0.3)

            # 3. Layer 2: Barcode Sheet Fallback — invalid code -> live camera toggle -> offline create & cache -> instant cache hit!
            _scroll_top(page, w, h)
            _tap_text_node(page, "Barcode", w, h, max_scroll=3)
            time.sleep(0.35)
            _type_input_by_label(page, "Barcode", "123")
            _tap_clickable(page, "Lookup", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            assert "valid 8–14 digit" in H.page_semantics_text(page), f"[{tag}] Expected invalid barcode validation message"

            # Verify Live Camera toggle doesn't crash on headless Web
            _tap_clickable(page, "Live Camera", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)
            _tap_clickable(page, "Hide Camera", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)

            # Lookup offline 13-digit barcode -> Create & Cache Barcode Food -> Log in 1 Tap
            test_barcode = "8888001234567"
            _type_input_by_label(page, "Barcode", test_barcode)
            _tap_clickable(page, "Lookup", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            # Wait up to 8s for offline/404 response
            for _ in range(30):
                bt = H.page_semantics_text(page)
                if "Create & Cache Barcode Food" in bt or "Log in 1 Tap" in bt:
                    break
                time.sleep(0.25)
            bt = H.page_semantics_text(page)
            if "Create & Cache Barcode Food" in bt:
                _tap_clickable(page, "Create & Cache Barcode Food", w, h, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
                time.sleep(0.35)
                _type_input_by_label(page, "Food Name", "SG Soy Protein Milk")
                _type_input_by_label(page, "Calories", "160")
                _type_input_by_label(page, "Protein", "18")
                _type_input_by_label(page, "Carbs", "10")
                _type_input_by_label(page, "Fat", "5")
                _tap_clickable(page, "Save to My Foods", w, h, exact=True, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
                time.sleep(0.35)
            assert "Log in 1 Tap (Cached Offline)" in H.page_semantics_text(page), (
                f"[{tag}] Expected Barcode preview card with Log in 1 Tap"
            )
            _tap_clickable(page, "Log in 1 Tap (Cached Offline)", w, h, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)

            summary3 = H.agent_exec(page, "get_nutrition_summary", {})
            kcal3 = summary3["data"]["today"]["totalCalories"]
            assert abs(kcal3 - (kcal2 + 160.0)) < 1.0, f"[{tag}] Expected {kcal2 + 160}, got {kcal3}"

            # Re-open Barcode sheet and verify instant cache hit on same barcode!
            _scroll_top(page, w, h)
            _tap_text_node(page, "Barcode", w, h, max_scroll=3)
            time.sleep(0.3)
            _type_input_by_label(page, "Barcode", test_barcode)
            _tap_clickable(page, "Lookup", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)
            cache_txt = H.page_semantics_text(page)
            assert "SG Soy Protein Milk" in cache_txt and "Log in 1 Tap (Cached Offline)" in cache_txt, (
                f"[{tag}] Expected instant offline barcode cache hit"
            )
            _dismiss_bottom_sheet(page, w)
            time.sleep(0.3)

            # 4. Meal Deletion: delete `Kaya Toast Set` and verify kcal drops by 340
            _tap_clickable(page, "Delete Kaya Toast Set", w, h, max_scroll=10, scroll_up_first=True)
            page.mouse.move(2, 2)
            time.sleep(0.55)
            summary4 = H.agent_exec(page, "get_nutrition_summary", {})
            kcal4 = summary4["data"]["today"]["totalCalories"]
            assert abs(kcal4 - (kcal3 - 340.0)) < 1.0, f"[{tag}] Expected {kcal3 - 340}, got {kcal4}"
            assert not any(e["name"] == "Kaya Toast Set" for e in summary4["data"]["today"]["entries"])
            assert "Kaya Toast Set" not in _visible_semantics_text(page), (
                f"[{tag}] Deleted Kaya Toast Set still visible in UI!"
            )

            # 5. Date switching + Yesterday entry isolation + Reload Persistence
            _scroll_top(page, w, h)
            _tap_clickable(page, "Previous day", w, h, max_scroll=2, min_y_override=40)
            assert "Yesterday" in H.page_semantics_text(page)
            _tap_text_node(page, "Quick Add", w, h, max_scroll=3)
            time.sleep(0.3)
            _type_input_by_label(page, "Meal Name", "Yesterday Roast Duck")
            _type_input_by_label(page, "Calories", "550")
            _tap_clickable(page, "Log Meal", w, h, exact=True, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)
            assert "Yesterday Roast Duck" in _visible_semantics_text(page)

            # Jump back to Today -> Today must NOT contain Yesterday's 550 kcal
            _scroll_top(page, w, h)
            _tap_text_node(page, "· Today", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)
            vis_today = _visible_semantics_text(page)
            assert "Yesterday Roast Duck" not in vis_today, f"[{tag}] Yesterday meal leaked onto Today: {vis_today[:600]}"
            assert "Hainanese Steamed Chicken Rice" in vis_today, (
                f"[{tag}] Missing Hainanese Steamed Chicken Rice after jumping to Today. Visible text:\n{vis_today[:1200]}"
            )

            # Reload and verify persistence!
            _reload_page(page)
            _open_nutrition(page, w, h, f"{tag}/post-reload")
            summary_reload = H.agent_exec(page, "get_nutrition_summary", {})
            assert abs(summary_reload["data"]["today"]["totalCalories"] - kcal4) < 1.0, (
                f"[{tag}] Today's food logs did not persist across reload"
            )
            yest_summary = H.agent_exec(page, "get_nutrition_summary", {"dateKey": _local_date_key(1)})
            assert abs(yest_summary["data"]["today"]["totalCalories"] - 550.0) < 1.0, (
                f"[{tag}] Yesterday's food log did not persist across reload"
            )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag, ignore_camera=True)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAL-03: Multi-Schedule Supplements (`Daily`, `Hourly`, `Every N Days`, `Weekly`)
# =============================================================================
def test_uat_cal_03_multi_schedule_supplements(browser, base_url: str):
    print("\n=== UAT-CAL-03: Multi-Schedule Supplements (Daily, Hourly Multi-Slot, Every N Days, Weekly) ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAL-03-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _open_nutrition(page, w, h, tag)
            _tap_clickable(page, "Supplements", w, h, exact=True, max_scroll=2)
            time.sleep(0.25)

            txt = H.page_semantics_text(page)
            assert "Creatine Monohydrate · 5 g" in txt and "Daily · 8:00 PM" in txt, (
                f"[{tag}] Missing pre-seeded Creatine reminder"
            )

            # 1. Mark Creatine taken -> streak updates -> Test Push snackbar
            _tap_clickable(page, "Mark Creatine Monohydrate taken", w, h, max_scroll=4)
            time.sleep(0.3)
            txt_taken = H.page_semantics_text(page)
            assert "1/1 taken" in txt_taken and "1d streak" in txt_taken, (
                f"[{tag}] Creatine take toggle did not update badge/streak: {txt_taken[:500]}"
            )
            _tap_clickable(page, "Test Push", w, h, max_scroll=4)
            time.sleep(0.35)
            assert "available on Android" in H.page_semantics_text(page), (
                f"[{tag}] Expected graceful Android-only snackbar on Web Test Push"
            )

            # 2. Add Hourly Supplement (`Electrolytes · 1 sachet`, Every 4h)
            _tap_clickable(page, "Add", w, h, exact=True, max_scroll=4)
            time.sleep(0.35)
            _type_input_by_label(page, "Supplement Name", "Electrolytes")
            _type_input_by_label(page, "Dose", "1 sachet")
            _tap_clickable(page, "Hourly", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True, sheet_scroll=True)
            assert "4 h" in H.page_semantics_text(page), f"[{tag}] Expected 4 h stepper for Hourly schedule"
            _tap_clickable(page, "Save Reminder", w, h, exact=True, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)
            assert "Electrolytes · 1 sachet" in H.page_semantics_text(page)
            assert "Every 4h" in H.page_semantics_text(page)

            # Seed an earlier-hour dose for Electrolytes via localStorage to prove multi-slot
            # hourly toggling logs 2x instead of wiping dose 1!
            snap = H.get_persisted_snapshot(page)
            elec = next(r for r in snap["supplementReminders"] if r["name"] == "Electrolytes")
            now = datetime.now()
            earlier_h = (now.hour - 1) if now.hour > 0 else 23
            today_dk = _local_date_key(0)
            if now.hour > 0:
                snap.setdefault("supplementLogs", []).append(
                    {
                        "supplementId": elec["id"],
                        "dateKey": today_dk,
                        "slotKey": f"{today_dk}-{earlier_h:02d}",
                        "takenAt": _local_iso(0, hour=earlier_h, minute=5),
                        "source": "app",
                    }
                )
                _save_snapshot_and_reload(page, snap)
                _open_nutrition(page, w, h, f"{tag}/hourly-reloaded")
                _tap_clickable(page, "Supplements", w, h, exact=True, max_scroll=2)
                time.sleep(0.3)
                assert "+1 · 1x" in H.page_semantics_text(page), (
                    f"[{tag}] Expected '+1 · 1x' pill for hourly reminder with prior-hour dose"
                )
                _tap_clickable(page, "Mark Electrolytes taken", w, h, max_scroll=6)
                time.sleep(0.3)
                assert "Taken · 2x" in H.page_semantics_text(page), (
                    f"[{tag}] Hourly tap failed to log 2nd slot ('Taken · 2x')"
                )

            # 3. Add Every N Days (`Vitamin D3`, Every 3 days)
            _tap_clickable(page, "Add", w, h, exact=True, max_scroll=4)
            time.sleep(0.35)
            _type_input_by_label(page, "Supplement Name", "Vitamin D3")
            _type_input_by_label(page, "Dose", "2000 IU")
            _tap_clickable(page, "Every N Days", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True, sheet_scroll=True)
            assert "2 days" in H.page_semantics_text(page)
            _tap_clickable(page, "Save Reminder", w, h, exact=True, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)
            assert "Vitamin D3 · 2000 IU" in H.page_semantics_text(page)
            assert "Every 2 days" in H.page_semantics_text(page)

            # 4. Add Weekly (`Omega-3`, Mon/Wed/Fri)
            _tap_clickable(page, "Add", w, h, exact=True, max_scroll=4)
            time.sleep(0.35)
            _type_input_by_label(page, "Supplement Name", "Omega-3")
            _type_input_by_label(page, "Dose", "2 caps")
            _tap_clickable(page, "Weekly", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True, sheet_scroll=True)
            assert "Days of week" in H.page_semantics_text(page)
            _tap_clickable(page, "Save Reminder", w, h, exact=True, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
            time.sleep(0.35)
            assert "Omega-3 · 2 caps" in H.page_semantics_text(page)
            assert "Mon, Wed, Fri" in H.page_semantics_text(page)

            # 5. Edit & Delete `Vitamin D3`
            _tap_text_node(page, "Vitamin D3 · 2000 IU", w, h, max_scroll=6)
            time.sleep(0.35)
            assert "Edit Supplement Reminder" in H.page_semantics_text(page)
            _tap_clickable(page, "Delete reminder", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)
            assert "Vitamin D3 · 2000 IU" not in _visible_semantics_text(page)

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAL-04: AI Meal Bridge (`log_food_entry` Inbox Approval + 1-Tap Revert)
# =============================================================================
def test_uat_cal_04_ai_meal_bridge_inbox_approval_and_revert(browser, base_url: str):
    print("\n=== UAT-CAL-04: AI Meal Bridge `log_food_entry` Inbox Approval + 1-Tap Revert ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAL-04-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _open_nutrition(page, w, h, tag)

            # 1. Tap AI Meal -> opens AgentBridgeScreen with hint banner
            _tap_text_node(page, "AI Meal", w, h, max_scroll=4)
            time.sleep(0.4)
            bridge_txt = H.page_semantics_text(page)
            assert "Agent Bridge" in bridge_txt, f"[{tag}] AI Meal did not open AgentBridgeScreen"
            assert "log_food_entry" in bridge_txt, f"[{tag}] Missing AI Meal log_food_entry hint banner"

            # 2. Paste `log_food_entry` JSON and Run -> queues into Coach AI Inbox
            meal_cmd = json.dumps(
                {
                    "command": "log_food_entry",
                    "args": {
                        "name": "Grilled Salmon Poke Bowl",
                        "calories": 620,
                        "proteinGrams": 44,
                        "carbsGrams": 62,
                        "fatGrams": 20,
                        "mealSlot": "dinner",
                    },
                }
            )
            _type_input_by_label(page, "get_full_snapshot", meal_cmd, allow_sheet_scroll=False)
            _tap_clickable(page, "Run", w, h, exact=True, max_scroll=6)
            time.sleep(0.45)

            run_txt = H.page_semantics_text(page)
            assert "Coach Inbox" in run_txt or "approval" in run_txt.lower(), (
                f"[{tag}] Expected queued-for-approval feedback after running log_food_entry: {run_txt[:600]}"
            )

            # 3. Jump to Coach Inbox, approve `log_food_entry` proposal
            _tap_clickable(page, "Review in Coach Inbox", w, h, max_scroll=6)
            time.sleep(0.45)
            _scroll_top(page, w, h)
            inbox_txt = H.page_semantics_text(page)
            assert "Grilled Salmon Poke Bowl" in inbox_txt or "log_food_entry" in inbox_txt, (
                f"[{tag}] Queued log_food_entry not visible in Coach Inbox: {inbox_txt[:600]}"
            )
            _tap_clickable(page, "Approve proposal", w, h, max_scroll=6, scroll_up_first=True)
            time.sleep(0.45)

            # Verify food is now logged in NutritionScreen!
            sum_after_approve = H.agent_exec(page, "get_nutrition_summary", {})
            assert sum_after_approve.get("ok") is True
            assert abs(sum_after_approve["data"]["today"]["totalCalories"] - 620.0) < 0.5, (
                f"[{tag}] Approved log_food_entry did not update daily calories: {sum_after_approve}"
            )
            _open_nutrition(page, w, h, f"{tag}/after-approve")
            n_txt = H.page_semantics_text(page)
            assert "Grilled Salmon Poke Bowl" in n_txt and "620" in n_txt, (
                f"[{tag}] Approved AI meal not visible on NutritionScreen"
            )
            _tap_appbar_back(page, w, h, tag)

            # 4. 1-tap Revert in Coach Audit Log -> cleanly removes meal and restores 0 kcal!
            _scroll_until_visible(page, "Revert agent action", w, h, max_scroll=38, target_top_y=260)
            _tap_clickable(page, "Revert agent action", w, h, max_scroll=8)
            time.sleep(0.45)

            sum_after_revert = H.agent_exec(page, "get_nutrition_summary", {})
            assert abs(sum_after_revert["data"]["today"]["totalCalories"] - 0.0) < 0.5, (
                f"[{tag}] 1-tap Revert did not remove Grilled Salmon Poke Bowl: {sum_after_revert}"
            )
            _open_nutrition(page, w, h, f"{tag}/after-revert")
            assert "Grilled Salmon Poke Bowl" not in _visible_semantics_text(page), (
                f"[{tag}] Reverted meal still visible on NutritionScreen!"
            )

            # 5. Adversarial Agent Bridge safety validation checks
            bad_cases = [
                ("log_food_entry", {"name": "Bad", "calories": -100}),
                ("log_food_entry", {"name": "Bad", "calories": "NaN"}),
                ("log_food_entry", {"name": "Bad", "calories": 20000}),
                ("log_food_entry", {"name": "Bad", "calories": 300, "dateKey": "2026-02-31"}),
                ("save_custom_food", {"name": "Bad", "calories": 100, "barcode": "not-a-barcode"}),
                ("log_supplement", {"supplementId": "supp_creatine", "slotKey": "2026-12-31-99"}),
                ("log_supplement", {"supplementId": "supp_creatine", "taken": "yes"}),
            ]
            for cmd, args in bad_cases:
                res = H.agent_exec(page, cmd, args)
                assert res.get("ok") is False, f"[{tag}] Adversarial {cmd}({args}) should fail, got {res}"

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAL-05: Metrics `Calorie Intake & Weight Forecast` (Cold-Start & Calibrated ML)
# =============================================================================
def test_uat_cal_05_metrics_calorie_trajectory_cold_start_and_calibrated(browser, base_url: str):
    print("\n=== UAT-CAL-05: Metrics Dual Chart (Cold-Start & Calibrated ML Trajectory + Domain Filters) ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAL-05-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # 1. Cold-Start state (< 7 paired days)
            _tap_bottom_tab(page, "Metrics", w, h, f"{tag}/cold")
            _scroll_top(page, w, h)
            m_txt = H.page_semantics_text(page)
            _assert_clean_copy(m_txt, f"{tag}/cold-all")
            assert "All" in m_txt and "Body" in m_txt and "Calories" in m_txt and "Lifts" in m_txt, (
                f"[{tag}] Missing Metrics domain filter pills"
            )

            # Switch to Calories domain to isolate Calorie Intake & Weight Forecast card
            _tap_clickable(page, "Calories", w, h, exact=True, max_scroll=2)
            time.sleep(0.3)
            c_txt = H.page_semantics_text(page)
            assert "CALORIE INTAKE & WEIGHT FORECAST" in c_txt, f"[{tag}] Missing trajectory card title"
            assert "Formula Prior · Calibrating" in c_txt, f"[{tag}] Expected Formula Prior in cold start"
            assert "Building calibration:" in c_txt and "/7 paired days" in c_txt, (
                f"[{tag}] Missing cold-start calibration progress bar"
            )

            # Verify 14D / 30D / 90D sit horizontally on a single row (regression guard for Wrap + Center bug)
            pill_ys = {}
            for rng_lbl in ("14D", "30D", "90D"):
                matches = _find_nodes(
                    page,
                    lambda n, lbl=rng_lbl: _exact_label(n, lbl)
                    and n["rect"]["w"] > 10
                    and n["rect"]["h"] > 10,
                )
                assert matches, f"[{tag}] Missing range pill {rng_lbl}"
                pill_ys[rng_lbl] = matches[0]["rect"]["y"]
            assert abs(pill_ys["14D"] - pill_ys["30D"]) <= 6 and abs(pill_ys["30D"] - pill_ys["90D"]) <= 6, (
                f"[{tag}] 14D/30D/90D range pills stacked vertically instead of 1 horizontal row: {pill_ys}"
            )

            # Toggle 14D / 30D / 90D range pills
            for rng_lbl in ("14D", "30D", "90D"):
                _tap_text_node(page, rng_lbl, w, h, exact=True, max_scroll=4)
                time.sleep(0.2)
                H.assert_no_horizontal_overflow(page, w, f"{tag}/cold-{rng_lbl}")

            # 2. Seed calibrated 21-day paired weigh-ins + calorie logs & reload
            base_snap = H.get_persisted_snapshot(page)
            cal_snap = _build_calibrated_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, cal_snap)

            # Verify Nutrition screen now shows `Adaptive ML` badge!
            _open_nutrition(page, w, h, f"{tag}/calibrated-nutrition")
            n_txt = H.page_semantics_text(page)
            assert "Adaptive ML" in n_txt, f"[{tag}] Expected Adaptive ML badge on NutritionScreen after calibration"
            _tap_appbar_back(page, w, h, tag)

            # Verify Metrics -> Calories shows calibrated Adaptive ML Energy Model + 2x2 KPI strip!
            _tap_bottom_tab(page, "Metrics", w, h, f"{tag}/calibrated-metrics")
            _scroll_top(page, w, h)
            _tap_clickable(page, "Calories", w, h, exact=True, max_scroll=2)
            time.sleep(0.35)
            cal_txt = H.page_semantics_text(page)
            _assert_clean_copy(cal_txt, f"{tag}/calibrated-calories")
            assert "Adaptive ML Energy Model" in cal_txt, (
                f"[{tag}] Expected Adaptive ML Energy Model header in calibrated state"
            )
            assert "Learned Maintenance" in cal_txt, f"[{tag}] Missing Learned Maintenance KPI"
            assert "Avg Intake (7d)" in cal_txt, f"[{tag}] Missing Avg Intake KPI"
            assert "Projected Rate" in cal_txt, f"[{tag}] Missing Projected Rate KPI"
            assert "4W / 8W Forecast" in cal_txt, f"[{tag}] Missing 4W / 8W Forecast KPI"
            assert "8W ML →" in cal_txt, f"[{tag}] Missing 8W ML forecast callout on 30D default"

            # Verify 14D switches forecast horizon callout to 4W ML →
            _tap_text_node(page, "14D", w, h, exact=True, max_scroll=4)
            time.sleep(0.25)
            assert "4W ML →" in H.page_semantics_text(page), f"[{tag}] Expected 4W ML → callout on 14D"
            _tap_text_node(page, "90D", w, h, exact=True, max_scroll=4)
            time.sleep(0.25)
            assert "8W ML →" in H.page_semantics_text(page), f"[{tag}] Expected 8W ML → callout on 90D"

            # Verify Measurement History collapse toggle in All mode (`Show all (22)`)
            _tap_clickable(page, "All", w, h, exact=True, max_scroll=2, scroll_up_first=True)
            _scroll_until_visible(page, "Show all (", w, h, max_scroll=26, target_top_y=360)
            assert "Show all (" in H.page_semantics_text(page), f"[{tag}] Missing Measurement History Show all toggle"
            _tap_clickable(page, "Show all (", w, h, max_scroll=4)
            time.sleep(0.25)
            assert "Show less" in H.page_semantics_text(page), f"[{tag}] Show all did not expand to Show less"

            # Verify Lifts domain filter isolates lift progression
            _scroll_top(page, w, h)
            _tap_clickable(page, "Lifts", w, h, exact=True, max_scroll=2)
            time.sleep(0.25)
            assert "CALORIE INTAKE & WEIGHT FORECAST" not in H.page_semantics_text(page)

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAL-06: Bombadil Autonomous Property-Based Explorer
# =============================================================================
def test_uat_cal_06_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-CAL-06: Bombadil Autonomous Exploration (Nutrition + Supplements + Trajectory ML) ===")
    for seed, dark, w, h in [(6101, False, 390, 844), (6102, True, 360, 800)]:
        tag = f"UAT-CAL-06-{'dark' if dark else 'light'}-{w}x{h}"
        rng = random.Random(seed)
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # Start from rich calibrated dataset so every branch is active
            base_snap = H.get_persisted_snapshot(page)
            _save_snapshot_and_reload(page, _build_calibrated_snapshot(base_snap, dark=dark))

            def _check_invariants(step_label: str):
                H.assert_no_runtime_errors(errs, f"{tag}/{step_label}", ignore_camera=True)
                H.assert_no_horizontal_overflow(page, w, f"{tag}/{step_label}")
                txt = H.page_semantics_text(page)
                _assert_clean_copy(txt, f"{tag}/{step_label}")
                st = H.agent_exec(page, "get_state", {})
                assert st.get("ok") is True, f"[{tag}/{step_label}] get_state failed: {st}"
                ns = H.agent_exec(page, "get_nutrition_summary", {})
                assert ns.get("ok") is True, f"[{tag}/{step_label}] get_nutrition_summary failed: {ns}"
                traj = ns["data"].get("trajectory", {})
                assert traj.get("effectiveMaintenanceKcal", 0) > 0, (
                    f"[{tag}/{step_label}] invalid trajectory maintenance: {traj}"
                )

            actions = [
                "nutrition_section_cycle",
                "nutrition_date_shift",
                "nutrition_fuzzy_search_cancel",
                "nutrition_toggle_creatine",
                "metrics_domain_and_range",
                "settings_category_cycle",
                "agent_probe",
                "switch_tab",
            ]

            for step in range(24):
                act = rng.choice(actions)
                if act == "nutrition_section_cycle":
                    _open_nutrition(page, w, h, f"{tag}/s{step}")
                    for sec in ("Meals", "Supplements", "All"):
                        try:
                            _tap_clickable(page, sec, w, h, exact=True, max_scroll=2)
                        except AssertionError:
                            pass
                    _tap_appbar_back(page, w, h, f"{tag}/s{step}")
                elif act == "nutrition_date_shift":
                    _open_nutrition(page, w, h, f"{tag}/s{step}")
                    try:
                        _tap_clickable(page, rng.choice(["Previous day", "Next day"]), w, h, max_scroll=2, min_y_override=40)
                    except AssertionError:
                        pass
                    _tap_appbar_back(page, w, h, f"{tag}/s{step}")
                elif act == "nutrition_fuzzy_search_cancel":
                    _open_nutrition(page, w, h, f"{tag}/s{step}")
                    try:
                        _tap_text_node(page, "Search gym & SG hawker foods", w, h, max_scroll=3)
                        time.sleep(0.25)
                        _type_input_by_label(page, "Chicken Rice", rng.choice(["kopi", "chicken", "whey", "oats", "zzznomatch"]))
                        time.sleep(0.2)
                    except AssertionError:
                        pass
                    finally:
                        _dismiss_bottom_sheet(page, w)
                        time.sleep(0.25)
                    _tap_appbar_back(page, w, h, f"{tag}/s{step}")
                elif act == "nutrition_toggle_creatine":
                    _open_nutrition(page, w, h, f"{tag}/s{step}")
                    try:
                        _tap_clickable(page, "Supplements", w, h, exact=True, max_scroll=2)
                        _tap_clickable(page, "Creatine Monohydrate", w, h, max_scroll=4)
                    except AssertionError:
                        pass
                    _tap_appbar_back(page, w, h, f"{tag}/s{step}")
                elif act == "metrics_domain_and_range":
                    _tap_bottom_tab(page, "Metrics", w, h, f"{tag}/s{step}")
                    _scroll_top(page, w, h)
                    try:
                        _tap_clickable(page, rng.choice(["All", "Body", "Calories", "Lifts"]), w, h, exact=True, max_scroll=2)
                        if "14D" in H.page_semantics_text(page):
                            _tap_text_node(page, rng.choice(["14D", "30D", "90D"]), w, h, exact=True, max_scroll=3)
                    except AssertionError:
                        pass
                elif act == "settings_category_cycle":
                    _open_settings(page, w, h, f"{tag}/s{step}")
                    try:
                        _tap_clickable(page, rng.choice(["All", "General", "Safety", "Data & AI"]), w, h, exact=True, max_scroll=2)
                    except AssertionError:
                        pass
                    _tap_appbar_back(page, w, h, f"{tag}/s{step}")
                elif act == "agent_probe":
                    full = H.agent_exec(page, "get_full_snapshot", {})
                    assert full.get("ok") is True and "nutritionSummary" in full["data"] or "foodLogs" in full["data"] or "routines" in full["data"]
                    bad = H.agent_exec(page, "log_food_entry", {"name": "Bad", "calories": -10})
                    assert bad.get("ok") is False
                elif act == "switch_tab":
                    _tap_bottom_tab(page, rng.choice(BOTTOM_TABS), w, h, f"{tag}/s{step}")

                _check_invariants(f"step-{step}-{act}")

            print(f"  PASS {tag} (24 autonomous steps, 0 invariant violations)")
        finally:
            ctx.close()


# =============================================================================
# Gate 3 Visual QA Preview Capture (Screenshots + Walkthrough .webm Video)
# =============================================================================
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

            # --- Part A: Cold-start capture (Top bar with due-supplement dot + Cold-start Metrics) ---
            ctx_cold, page_cold, errs_cold = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
            try:
                _assert_theme_rgb(page_cold, dark, f"preview-cold-{theme}-{vp}")
                # 01: Top navbar with Nutrition icon + due-supplement dot on Workout tab
                p01 = out_dir / f"01_top_bar_workout_nutrition_dot_{theme}_{vp}.png"
                _clean_shot(page_cold, p01)
                captured.append(p01)

                # 10: Metrics tab (`Calories` domain) in Cold-Start calibration state
                _tap_bottom_tab(page_cold, "Metrics", w, h, f"preview-cold-{theme}-{vp}/metrics")
                _scroll_top(page_cold, w, h)
                _tap_clickable(page_cold, "Calories", w, h, exact=True, max_scroll=2)
                time.sleep(0.35)
                p10 = out_dir / f"10_metrics_calorie_forecast_cold_start_{theme}_{vp}.png"
                _clean_shot(page_cold, p10)
                captured.append(p10)
                H.assert_no_runtime_errors(errs_cold, f"preview-cold-{theme}-{vp}")
            finally:
                ctx_cold.close()

            # --- Part B: Calibrated ML & Full 4-Layer Nutrition + Multi-Schedule Supplements ---
            ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
            try:
                base_snap = H.get_persisted_snapshot(page)
                cal_snap = _build_calibrated_snapshot(base_snap, dark=dark)
                _save_snapshot_and_reload(page, cal_snap)
                _assert_theme_rgb(page, dark, f"preview-{theme}-{vp}")

                # 02: Nutrition Overview (Calibrated `Adaptive ML`, populated SG Hawker & gym meals)
                _open_nutrition(page, w, h, f"preview-{theme}-{vp}/nutrition")
                _scroll_top(page, w, h)
                time.sleep(0.35)
                p02 = out_dir / f"02_nutrition_overview_logged_{theme}_{vp}.png"
                _clean_shot(page, p02)
                captured.append(p02)

                # 03: Fuzzy Search Food Picker showing SG Hawker (`chicken rice`)
                _tap_text_node(page, "Search gym & SG hawker foods", w, h, max_scroll=3)
                time.sleep(0.35)
                _type_input_by_label(page, "Chicken Rice", "chicken rice")
                time.sleep(0.3)
                p03 = out_dir / f"03_nutrition_food_search_sg_hawker_{theme}_{vp}.png"
                _clean_shot(page, p03)
                captured.append(p03)
                _dismiss_bottom_sheet(page, w)
                time.sleep(0.35)

                # 04: Quick Add Sheet
                _scroll_top(page, w, h)
                _tap_text_node(page, "Quick Add", w, h, max_scroll=3)
                time.sleep(0.35)
                _type_input_by_label(page, "Meal Name", "Kopi O Kosong + Kaya Toast")
                _type_input_by_label(page, "Calories", "310")
                _type_input_by_label(page, "Protein", "12")
                _type_input_by_label(page, "Carbs", "38")
                _type_input_by_label(page, "Fat", "11")
                p04 = out_dir / f"04_nutrition_quick_add_sheet_{theme}_{vp}.png"
                _clean_shot(page, p04)
                captured.append(p04)
                _dismiss_bottom_sheet(page, w)
                time.sleep(0.35)

                # 05: Barcode Sheet with Cached Product Macro Preview
                _scroll_top(page, w, h)
                _tap_text_node(page, "Barcode", w, h, max_scroll=3)
                time.sleep(0.35)
                _type_input_by_label(page, "Barcode", "8888021234567")
                _tap_clickable(page, "Lookup", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
                time.sleep(0.35)
                p05 = out_dir / f"05_nutrition_barcode_cached_preview_{theme}_{vp}.png"
                _clean_shot(page, p05)
                captured.append(p05)
                _dismiss_bottom_sheet(page, w)
                time.sleep(0.35)

                # 06: Multi-Schedule Supplements (Daily, Hourly, Every N Days, Weekly)
                _scroll_top(page, w, h)
                _tap_clickable(page, "Supplements", w, h, exact=True, max_scroll=2)
                time.sleep(0.35)
                p06 = out_dir / f"06_nutrition_supplements_multi_schedule_{theme}_{vp}.png"
                _clean_shot(page, p06)
                captured.append(p06)

                # 07: Supplement Multi-Schedule Editor Sheet (Weekly weekday chips + time picker)
                _tap_text_node(page, "Mon, Wed, Fri", w, h, max_scroll=6)
                time.sleep(0.45)
                assert "Edit Supplement Reminder" in _visible_semantics_text(page), (
                    f"[preview-{theme}-{vp}] Failed to open Supplement Editor Sheet for 07"
                )
                p07 = out_dir / f"07_nutrition_supplement_editor_sheet_{theme}_{vp}.png"
                _clean_shot(page, p07)
                captured.append(p07)
                _dismiss_bottom_sheet(page, w)
                time.sleep(0.35)

                # 08: AI Meal Bridge (`AgentBridgeScreen` with meal-JSON hint banner)
                _tap_clickable(page, "All", w, h, exact=True, max_scroll=2)
                _scroll_top(page, w, h)
                _tap_text_node(page, "AI Meal", w, h, max_scroll=4)
                time.sleep(0.4)
                _type_input_by_label(
                    page,
                    "get_full_snapshot",
                    '{"command":"log_food_entry","args":{"name":"Grilled Salmon Poke Bowl","calories":620,"proteinGrams":44,"carbsGrams":62,"fatGrams":20,"mealSlot":"dinner"}}',
                )
                time.sleep(0.25)
                p08 = out_dir / f"08_nutrition_ai_meal_bridge_{theme}_{vp}.png"
                _clean_shot(page, p08)
                captured.append(p08)
                # Run pasted AI Meal JSON so it queues into Coach Inbox for screenshot 09!
                _tap_clickable(page, "Run", w, h, exact=True, max_scroll=6)
                time.sleep(0.45)
                _tap_clickable(page, "Review in Coach Inbox", w, h, max_scroll=6)
                time.sleep(0.45)

                # 09: Coach AI Inbox showing queued `log_food_entry` proposal
                _scroll_top(page, w, h)
                time.sleep(0.35)
                assert "Grilled Salmon Poke Bowl" in _visible_semantics_text(page), (
                    f"[preview-{theme}-{vp}] Queued Grilled Salmon Poke Bowl not visible in Coach Inbox for 09"
                )
                p09 = out_dir / f"09_coach_inbox_food_approval_{theme}_{vp}.png"
                _clean_shot(page, p09)
                captured.append(p09)

                # 11: Metrics Tab (`Calories` domain) — Calibrated Adaptive ML Dual Chart + 2x2 KPI Strip
                _tap_bottom_tab(page, "Metrics", w, h, f"preview-{theme}-{vp}/metrics-cal")
                _scroll_top(page, w, h)
                _tap_clickable(page, "Calories", w, h, exact=True, max_scroll=2)
                time.sleep(0.4)
                p11 = out_dir / f"11_metrics_calorie_forecast_calibrated_{theme}_{vp}.png"
                _clean_shot(page, p11)
                captured.append(p11)

                # 12: Settings Screen — IA Category Filter + `Calories & Supplement Reminders` card
                _open_settings(page, w, h, f"preview-{theme}-{vp}/settings")
                _scroll_top(page, w, h)
                time.sleep(0.35)
                p12 = out_dir / f"12_settings_ia_and_nutrition_card_{theme}_{vp}.png"
                _clean_shot(page, p12)
                captured.append(p12)

                H.assert_no_runtime_errors(errs, f"preview-{theme}-{vp}")
                print(f"  Captured 12 PNGs for {theme} {vp}")
            finally:
                ctx.close()

    # Walkthrough .webm video (390x844, 2x DPR) covering Light & Dark across all Calorie Tracker flows
    video_tmp_dir = out_dir / "_video_tmp"
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)
    ctx = _new_context(browser, 390, 844, dpr=2, record_video_dir=video_tmp_dir)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        H.wait_for_app_ready(page)
        base_snap = H.get_persisted_snapshot(page)
        _save_snapshot_and_reload(page, _build_calibrated_snapshot(base_snap, dark=False))
        time.sleep(0.6)

        # Light Mode walkthrough: Top-bar Nutrition -> Fuzzy Search SG Hawker -> Quick Add -> Barcode -> Supplements -> AI Meal -> Coach Approve & Revert
        _open_nutrition(page, 390, 844, "vid/nut-light")
        time.sleep(0.9)

        # Fuzzy search SG hawker & log
        _tap_text_node(page, "Search gym & SG hawker foods", 390, 844, max_scroll=3)
        time.sleep(0.7)
        _type_input_by_label(page, "Chicken Rice", "chicken rice")
        time.sleep(0.7)
        _tap_text_node(page, "Hainanese Steamed Chicken Rice", 390, 844, max_scroll=3, allow_bottom_sheet=True)
        time.sleep(0.7)
        _tap_clickable(page, "1.5×", 390, 844, exact=True, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.6)
        _tap_clickable(page, "Log ", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.8)

        # Barcode cache lookup
        _scroll_top(page, 390, 844)
        _tap_text_node(page, "Barcode", 390, 844, max_scroll=3)
        time.sleep(0.6)
        _type_input_by_label(page, "Barcode", "8888021234567")
        _tap_clickable(page, "Lookup", 390, 844, exact=True, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.9)
        _tap_clickable(page, "Log in 1 Tap (Cached Offline)", 390, 844, max_scroll=3, allow_bottom_sheet=True, sheet_scroll=True)
        time.sleep(0.8)

        # Multi-schedule supplements view + toggle
        _scroll_top(page, 390, 844)
        _tap_clickable(page, "Supplements", 390, 844, exact=True, max_scroll=2)
        time.sleep(0.9)
        _tap_text_node(page, "Mon, Wed, Fri", 390, 844, max_scroll=5)
        time.sleep(0.9)
        _dismiss_bottom_sheet(page, 390)
        time.sleep(0.4)

        # AI Meal -> AgentBridge -> Coach Inbox approval -> 1-tap revert
        _tap_clickable(page, "All", 390, 844, exact=True, max_scroll=2)
        _scroll_top(page, 390, 844)
        _tap_text_node(page, "AI Meal", 390, 844, max_scroll=4)
        time.sleep(0.7)
        _type_input_by_label(
            page,
            "get_full_snapshot",
            '{"command":"log_food_entry","args":{"name":"Grilled Salmon Poke Bowl","calories":620,"proteinGrams":44,"carbsGrams":62,"fatGrams":20,"mealSlot":"dinner"}}',
        )
        time.sleep(0.6)
        _tap_clickable(page, "Run", 390, 844, exact=True, max_scroll=6)
        time.sleep(0.8)
        _tap_clickable(page, "Review in Coach Inbox", 390, 844, max_scroll=6)
        time.sleep(0.8)
        _tap_clickable(page, "Approve proposal", 390, 844, max_scroll=6, scroll_up_first=True)
        time.sleep(0.9)

        # Switch to Dark Mode -> Metrics Calibrated Dual Chart (`30D` -> `14D` -> `90D`) + Settings IA
        H.agent_exec(page, "update_settings", {"themeMode": "dark"})
        time.sleep(0.5)
        _tap_bottom_tab(page, "Metrics", 390, 844, "vid/metrics-dark")
        _scroll_top(page, 390, 844)
        _tap_clickable(page, "Calories", 390, 844, exact=True, max_scroll=2)
        time.sleep(1.0)
        _tap_text_node(page, "14D", 390, 844, exact=True, max_scroll=3)
        time.sleep(0.8)
        _tap_text_node(page, "90D", 390, 844, exact=True, max_scroll=3)
        time.sleep(0.9)

        _open_nutrition(page, 390, 844, "vid/nut-dark")
        time.sleep(1.0)
        _tap_appbar_back(page, 390, 844, "vid/back")
        _open_settings(page, 390, 844, "vid/settings-dark")
        time.sleep(1.0)

        H.assert_no_runtime_errors(errs, "preview-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    dest_video = out_dir / "calorie_tracker_walkthrough.webm"
    if video_path and Path(video_path).exists():
        shutil.move(video_path, dest_video)
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)

    assert dest_video.exists() and dest_video.stat().st_size > 10_000, (
        f"Walkthrough video missing or too small: {dest_video}"
    )
    print(
        f"  Captured {len(captured)} PNG screenshots + video {dest_video.name} ({dest_video.stat().st_size:,} bytes)"
    )
    return captured, dest_video


def main():
    parser = argparse.ArgumentParser(
        description="Gate 2 Playwright + Bombadil UAT for 4-Layer Calorie Tracker & Adaptive TDEE ML"
    )
    parser.add_argument(
        "--capture-preview",
        action="store_true",
        help="Also capture Gate 3 PNGs & .webm",
    )
    parser.add_argument(
        "--only-preview",
        action="store_true",
        help="Only capture Gate 3 PNGs & .webm",
    )
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    test_uat_cal_01_navigation_caps_dates_and_ia(browser, base_url)
                    test_uat_cal_02_four_layer_food_logging_delete_and_persistence(browser, base_url)
                    test_uat_cal_03_multi_schedule_supplements(browser, base_url)
                    test_uat_cal_04_ai_meal_bridge_inbox_approval_and_revert(browser, base_url)
                    test_uat_cal_05_metrics_calorie_trajectory_cold_start_and_calibrated(browser, base_url)
                    test_uat_cal_06_bombadil_explorer(browser, base_url)
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    print("\nALL GATE 2 CALORIE TRACKER, SUPPLEMENTS & ADAPTIVE TDEE ML UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
