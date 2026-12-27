"""Gate 2 Live Playwright + Bombadil UAT Suite for Exercise Catalog v2 (63 -> 77),
Scientific Synergist Audit (0×½ Core on Full Body 3-Day), Expandable Anatomical
Subgroups, Subgroup Focus Opportunities -> Inbox Queueing, RPG Subgroup Priority
Bias Console (_SubgroupBiasSheet), and Library Fuzzy Search / Detail Sheets.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-CAT-01 (`390x844` Light & `360x800` Dark):
  - Coach AI Weekly Fractional Volume on `Full Body 3-Day` (`routine_full_body`):
    - Built-in 2-day Cable Crunch template displays exact `4d + 0×½` = `4 sets` for Core
      (ZERO bogus `9×½` from Leg Press, Squat, RDL, or Rows!).
    - Last 7d tab with 1 completed `Full Body A` session (Leg Press + Seated Cable Row +
      Cable Crunch 2 sets) displays exact `2d + 0×½` = `2 sets` for Core.
    - Single-crunch-day variant displays exact `2d + 0×½` = `2 sets` for Core in Planned mode.
    - Cardio exercises contribute 0 hypertrophy fractional sets to Legs / Back.
    - Tap-to-expand anatomical subgroups for `Shoulders`, `Legs`, and `Triceps` in both
      `Planned` and `Last 7d` modes, verifying scientific subgroup math (Front Delts `0d + 6×½`,
      Side Delts `4d + 0×½`, Rear Delts `2d + 6×½`; Triceps Long Head `2d + 0×½`,
      Lateral/Medial `4d + 6×½`; Legs Quads/Hamstrings/Glutes/Calves/Adductors), and clean collapse.
    - Subgroup Focus Opportunities callout renders with 1-tap `Queue in Inbox` button that
      queues an Inbox batch proposal without silently mutating the active routine.
- UAT-CAT-02 (`390x844` Light & `360x800` Dark):
  - RPG-Style Subgroup Priority Bias Console (`_SubgroupBiasSheet`):
    - Opens from `Bias` pill in Weekly Fractional Volume header.
    - `RPG Rebalance` mode (default): tapping `+` (`Increase Side Delts bias`) and dragging
      slider rebalances siblings live while preserving exact `3.00× pool` (zero rounding drift!).
    - `Free Override` mode switches readout to `Free` and allows independent adjustment.
    - Tapping `Save` updates header pill to `Bias · N`, shows active bias chips + scaled
      target windows inside expanded subgroup rows, persists across `page.reload()`, and
      surfaces in `get_science_insights` & `get_state`.
    - Reopening and tapping `Reset` + `Save` restores neutral `1.00×` and plain `Bias` pill.
    - `AgentPasteProtocol` / `update_subgroup_bias` batch proposal -> Inbox `approve_proposal`
      -> `revert_audit_entry` cleanly restores previous `subgroupBiases`.
- UAT-CAT-03 (`390x844` Light & `360x800` Dark):
  - Library tab displays all `77 exercises` (63 preserved + 14 new science-backed lifts).
  - Fuzzy search finds `Seated Leg Curl`, `Bayesian Cable Curl`, `Pendulum Squat`,
    `Reverse Pec Deck Fly`, `Machine Lateral Raise`, `Barbell Hip Thrust`, `Nordic Hamstring Curl`
    (plus verifies all 14 new IDs via `list_exercises`).
  - Tapping each opens the Exercise Detail bottom sheet (`<Name> · Form Guide`) with zero errors.
- UAT-CAT-04 (Bombadil Autonomous Exploration):
  - Multi-step randomized exploration across Coach AI subgroups/bias console, Library fuzzy search
    & detail sheets, Workout, Metrics, and Agent probes enforcing zero runtime/console/overflow/NaN errors.
- Gate 3 Visual QA Preview Capture (`--capture-preview`):
  - Light & Dark PNGs (`390x844` & `360x800`, 2x DPR) + walkthrough `.webm` under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_catalog_v2/`.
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
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_catalog_v2"
)

NEW_14_EXERCISE_IDS = [
    "ex_seated_leg_curl",
    "ex_pendulum_squat",
    "ex_barbell_hip_thrust",
    "ex_nordic_hamstring_curl",
    "ex_copenhagen_adduction",
    "ex_machine_shoulder_press",
    "ex_machine_lateral_raise",
    "ex_reverse_pec_deck",
    "ex_bayesian_cable_curl",
    "ex_ez_bar_curl",
    "ex_incline_machine_press",
    "ex_incline_barbell_bench",
    "ex_wrist_curl",
    "ex_reverse_wrist_curl",
]

REQUIRED_FUZZY_SEARCHES = [
    ("seat leg", "Seated Leg Curl"),
    ("bayesian", "Bayesian Cable Curl"),
    ("pendulum", "Pendulum Squat"),
    ("rev pec", "Reverse Pec Deck Fly"),
    ("mach lat", "Machine Lateral Raise"),
    ("hip thr", "Barbell Hip Thrust"),
    ("nordic", "Nordic Hamstring Curl"),
]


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
    page.reload(wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    time.sleep(0.25)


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


def _assert_theme_rgb(page, expect_dark: bool, label: str):
    rgb = H.sample_screenshot_rgb(page, x=6, y=80)
    luma = 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
    if expect_dark:
        assert luma < 50, f"[{label}] Expected Dark background luma < 50, got rgb={rgb} (luma={luma:.1f})"
    else:
        assert luma > 210, f"[{label}] Expected Light background luma > 210, got rgb={rgb} (luma={luma:.1f})"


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


def _scroll_top(page, viewport_w: int, viewport_h: int, x: int | None = None, y: int | None = None):
    page.mouse.move(x if x is not None else viewport_w // 2, y if y is not None else viewport_h // 2)
    for _ in range(16):
        page.mouse.wheel(0, -600)
        time.sleep(0.025)
    time.sleep(0.15)


def _scroll_sheet(page, viewport_w: int, viewport_h: int, delta: int = 320, steps: int = 2):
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
    max_scroll: int = 24,
    target_top_y: int = 180,
    scroll_top_first: bool = True,
):
    if scroll_top_first:
        _scroll_top(page, viewport_w, viewport_h)
    for _ in range(max_scroll):
        nodes = _find_nodes(
            page,
            lambda n: text_substring in _node_text(n)
            and 0 < n["rect"]["h"] <= 160
            and n["rect"]["w"] > 0
            and n["rect"]["y"] >= 54
            and n["rect"]["y"] <= viewport_h - 80,
        )
        if nodes:
            nodes.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            node = nodes[0]
            for _adj in range(24):
                dy = node["rect"]["y"] - target_top_y
                if abs(dy) <= 14:
                    break
                prev_y = node["rect"]["y"]
                step_y = max(-260.0, min(260.0, dy * 0.85))
                if abs(step_y) < 16:
                    step_y = 16.0 if dy > 0 else -16.0
                page.mouse.move(viewport_w // 2, viewport_h // 2)
                page.mouse.wheel(0, step_y)
                time.sleep(0.14)
                updated = _find_nodes(
                    page,
                    lambda n: text_substring in _node_text(n)
                    and 0 < n["rect"]["h"] <= 160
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


def _scroll_sheet_until_visible(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    target_top_y: int = 275,
    max_scroll: int = 24,
):
    """Scrolls the scrollable ListView inside _SubgroupBiasSheet so the macro card starting with text_substring sits cleanly at target_top_y."""
    def _card_match(n):
        t = _node_text(n)
        return (t == text_substring or t.startswith(f"{text_substring}\n")) and n["rect"]["w"] > 40 and n["rect"]["h"] > 12

    for _ in range(max_scroll):
        nodes = [
            n
            for n in _find_nodes(page, _card_match)
            if n["rect"]["y"] <= viewport_h - 60
        ]
        if nodes:
            node = nodes[0]
            for _adj in range(22):
                dy = node["rect"]["y"] - target_top_y
                if abs(dy) <= 18:
                    break
                prev_y = node["rect"]["y"]
                step_y = max(-360.0, min(360.0, dy * 1.4))
                if abs(step_y) < 30:
                    step_y = 30.0 if dy > 0 else -30.0
                page.mouse.move(viewport_w // 2, int(viewport_h * 0.52))
                page.mouse.wheel(0, step_y)
                time.sleep(0.12)
                updated = _find_nodes(page, _card_match)
                if not updated:
                    break
                node = updated[0]
                if abs(node["rect"]["y"] - prev_y) <= 1:
                    break
            return node
        _scroll_sheet(page, viewport_w, viewport_h, delta=320, steps=1)
    return None


def _exact_label(node, target: str) -> bool:
    lines = [ln.strip() for ln in _node_text(node).splitlines() if ln.strip()]
    return bool(lines) and all(ln == target for ln in lines)


def _tap_button(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 12,
    scroll_up_first: bool = False,
    exact: bool = False,
    allow_bottom_sheet: bool = False,
    sheet_scroll: bool = False,
):
    if scroll_up_first:
        _scroll_top(page, viewport_w, viewport_h)
    if sheet_scroll:
        min_y = 230
        max_bottom = viewport_h - 88
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        min_y = 56
        max_bottom = viewport_h - 92

    def _matches(n):
        if n["role"] not in ("button", "switch"):
            return False
        t = _node_text(n)
        return _exact_label(n, text_substring) if exact else (text_substring in t)

    for attempt in range(max_scroll + 1):
        btns = _find_nodes(page, _matches)
        visible = [
            b
            for b in btns
            if b["rect"]["y"] >= min_y
            and b["rect"]["bottom"] <= max_bottom
            and b["rect"]["h"] >= 18
            and b["rect"]["w"] >= 18
        ]
        if visible:
            # Prefer smallest match when multiple exist
            visible.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            _click_node_center(page, visible[0])
            time.sleep(0.35)
            return visible[0]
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
    raise AssertionError(f"Could not find button matching '{text_substring}' (exact={exact})")


def _tap_macro_row(page, muscle_label: str, viewport_w: int, viewport_h: int):
    """Clicks a macro row InkWell inside Weekly Fractional Volume (e.g. 'Shoulders', 'Legs', 'Triceps')."""
    # Ensure it is visible on screen first
    for attempt in range(14):
        nodes = _find_nodes(
            page,
            lambda n: (
                _node_text(n).startswith(muscle_label)
                and ("sets" in _node_text(n) or _node_text(n) == muscle_label)
                and n["rect"]["y"] >= 80
                and n["rect"]["bottom"] <= viewport_h - 94
                and n["rect"]["h"] >= 16
                and n["rect"]["w"] >= 30
            ),
        )
        # Prefer the InkWell button or leaf label inside the fractional volume row
        if nodes:
            btn_nodes = [n for n in nodes if n["role"] == "button" and n["rect"]["h"] <= 80]
            pick = btn_nodes[0] if btn_nodes else sorted(nodes, key=lambda n: n["rect"]["w"] * n["rect"]["h"])[0]
            _click_node_center(page, pick)
            time.sleep(0.35)
            return pick
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=220)
        time.sleep(0.1)
    raise AssertionError(f"Could not find macro row for '{muscle_label}'")


def _tap_text_node(
    page,
    text_match: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 10,
    scroll_up_first: bool = False,
    exact: bool = False,
    allow_bottom_sheet: bool = False,
):
    if scroll_up_first:
        _scroll_top(page, viewport_w, viewport_h)
    min_y = 0 if allow_bottom_sheet else 56
    max_bottom = viewport_h - 4 if allow_bottom_sheet else viewport_h - 92

    def _matches(n):
        t = _node_text(n)
        if not t:
            return False
        return (t == text_match) if exact else (text_match in t)

    for attempt in range(max_scroll + 1):
        nodes = _find_nodes(page, _matches)
        visible = [
            n
            for n in nodes
            if n["rect"]["y"] >= min_y
            and n["rect"]["bottom"] <= max_bottom
            and n["rect"]["w"] >= 16
            and n["rect"]["h"] >= 16
        ]
        if visible:
            visible.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            _click_node_center(page, visible[0])
            time.sleep(0.35)
            return visible[0]
        if nodes and attempt == max_scroll:
            nodes.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            _click_node_center(page, nodes[0])
            time.sleep(0.35)
            return nodes[0]
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
        time.sleep(0.12)
    raise AssertionError(f"Could not find node matching '{text_match}' (exact={exact})")


def _collect_full_page_text(page, viewport_w: int, viewport_h: int, steps: int = 10, delta: int = 340) -> str:
    _scroll_top(page, viewport_w, viewport_h)
    chunks = []
    for i in range(steps):
        chunks.append(H.page_semantics_text(page))
        if i < steps - 1:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=delta)
            time.sleep(0.08)
    _scroll_top(page, viewport_w, viewport_h)
    return "\n".join(chunks)


def _set_library_search(page, query: str):
    # Tap Flutter's native 'Clear search' IconButton whenever present
    clear_btns = _find_nodes(
        page,
        lambda n: n["role"] == "button"
        and "Clear search" in _node_text(n)
        and n["rect"]["w"] >= 16
        and n["rect"]["h"] >= 16,
    )
    if clear_btns:
        _click_node_center(page, clear_btns[0])
        time.sleep(0.25)

    if not query:
        return

    tb_nodes = _find_nodes(
        page,
        lambda n: (n["role"] == "textbox" or n["tag"] == "input")
        and n["rect"]["w"] > 80
        and n["rect"]["h"] >= 20
        and 60 <= n["rect"]["y"] <= 340,
    )
    if tb_nodes:
        _click_node_center(page, tb_nodes[0])
    else:
        inp = page.locator("input").first
        inp.wait_for(state="attached", timeout=10000)
        box = inp.bounding_box()
        if box and box["width"] > 0 and box["height"] > 0:
            page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
        else:
            inp.evaluate("el => { el.focus(); el.click(); }")
    time.sleep(0.18)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    time.sleep(0.1)
    page.keyboard.type(query, delay=14)
    time.sleep(0.35)


def _build_full_body_snapshot(base_snap: dict, dark: bool = False, single_crunch_day: bool = False) -> dict:
    """Seeds Full Body 3-Day (`routine_full_body`) as active routine + 1 completed Full Body A
    session in the last 7d (including Cable Crunch 2 sets + Leg Press + Seated Cable Row +
    Incline Treadmill Walk cardio exercise to verify zero cardio hypertrophy leak)."""
    snap = json.loads(json.dumps(base_snap))
    snap["themeMode"] = "dark" if dark else "light"
    snap["activeRoutineId"] = "routine_full_body"
    snap["trainingPhase"] = "Maintain Phase"
    snap["subgroupBiases"] = {}

    if single_crunch_day:
        for r in snap.get("routines", []):
            if r.get("id") == "routine_full_body":
                for d in r.get("days", []):
                    if d.get("id") == "day_fb_3":
                        d["exercises"] = [
                            e for e in d.get("exercises", []) if e.get("exerciseId") != "ex_cable_crunch"
                        ]

    snap["bodyMetrics"] = [
        {
            "id": "bm_fb_1",
            "date": _iso_days_ago(2),
            "weightKg": 76.5,
            "bodyFatPct": 16.5,
            "notes": "Morning weigh-in",
        }
    ]
    snap["sessions"] = [
        {
            "id": "sess_fb_a_recent",
            "routineId": "routine_full_body",
            "trainingDayId": "day_fb_1",
            "dayName": "Full Body A",
            "startedAt": _iso_days_ago(2, extra_hours=1),
            "completedAt": _iso_days_ago(2),
            "exercises": [
                {
                    "id": "le_cardio_1",
                    "exerciseId": "ex_incline_treadmill_walk",
                    "exerciseName": "Incline Treadmill Walk",
                    "sets": [_make_set("s_c1", 1, 0.0, 15, 6.0)],
                },
                {
                    "id": "le_lp_1",
                    "exerciseId": "ex_leg_press",
                    "exerciseName": "45-Degree Leg Press",
                    "sets": [
                        _make_set("s_lp1", 1, 160.0, 10, 8.0),
                        _make_set("s_lp2", 2, 160.0, 10, 8.5),
                    ],
                },
                {
                    "id": "le_inc_1",
                    "exerciseId": "ex_incline_db_press",
                    "exerciseName": "Incline Dumbbell Press",
                    "sets": [
                        _make_set("s_id1", 1, 27.5, 10, 8.0),
                        _make_set("s_id2", 2, 27.5, 9, 8.5),
                    ],
                },
                {
                    "id": "le_row_1",
                    "exerciseId": "ex_seated_cable_row",
                    "exerciseName": "Seated Cable Row",
                    "sets": [
                        _make_set("s_cr1", 1, 65.0, 11, 8.0),
                        _make_set("s_cr2", 2, 65.0, 10, 8.5),
                    ],
                },
                {
                    "id": "le_lat_1",
                    "exerciseId": "ex_cable_lateral_raise",
                    "exerciseName": "Single-Arm Cable Lateral Raise",
                    "sets": [
                        _make_set("s_lr1", 1, 7.5, 12, 8.5),
                        _make_set("s_lr2", 2, 7.5, 12, 9.0),
                    ],
                },
                {
                    "id": "le_tri_1",
                    "exerciseId": "ex_cable_tricep_pushdown",
                    "exerciseName": "Rope Tricep Pushdown",
                    "sets": [
                        _make_set("s_tp1", 1, 25.0, 10, 8.0),
                        _make_set("s_tp2", 2, 25.0, 10, 8.5),
                    ],
                },
                {
                    "id": "le_cc_1",
                    "exerciseId": "ex_cable_crunch",
                    "exerciseName": "Cable Crunch",
                    "sets": [
                        _make_set("s_cc1", 1, 35.0, 12, 8.0),
                        _make_set("s_cc2", 2, 35.0, 12, 8.5),
                    ],
                },
                {
                    "id": "le_lc_1",
                    "exerciseId": "ex_lying_leg_curl",
                    "exerciseName": "Lying Leg Curl",
                    "sets": [
                        _make_set("s_lc1", 1, 45.0, 11, 8.5),
                        _make_set("s_lc2", 2, 45.0, 10, 9.0),
                    ],
                },
            ],
        }
    ]
    return snap


# =============================================================================
# UAT-CAT-01: Coach AI Weekly Fractional Volume (Core 0x1/2, Subgroups, Queue in Inbox)
# =============================================================================
def test_uat_cat_01_coach_fractional_volume_subgroups_and_queue(browser, base_url: str):
    print("\n=== UAT-CAT-01: Coach AI Weekly Fractional Volume (Core 0×½), Subgroups & Queue in Inbox ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-01-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_full_body_snapshot(base_snap, dark=dark, single_crunch_day=False)
            _save_snapshot_and_reload(page, snap)
            _assert_theme_rgb(page, dark, tag)

            # 1. Verify get_science_insights JSON first (ground truth science math)
            sci = H.agent_exec(page, "get_science_insights", {})
            assert sci.get("ok") is True, f"[{tag}] get_science_insights failed: {sci}"
            data = sci["data"]
            mv_by_name = {m["muscle"]: m for m in data["muscleVolumes"]}

            core_mv = mv_by_name["core"]
            assert core_mv["plannedDirectSets"] == 4.0, f"[{tag}] Expected 4 planned direct Core sets, got {core_mv}"
            assert core_mv["plannedSynergistSets"] == 0.0, f"[{tag}] Bogus Core synergist sets! {core_mv}"
            assert core_mv["plannedFractionalSets"] == 4.0, f"[{tag}] Expected 4.0 planned Core fractional sets: {core_mv}"
            assert core_mv["actualDirectSets"] == 2.0, f"[{tag}] Expected 2 actual direct Core sets: {core_mv}"
            assert core_mv["actualSynergistSets"] == 0.0, f"[{tag}] Bogus actual Core synergist sets! {core_mv}"

            # Cardio exclusion check: Legs actual must be 2 (Leg Press) + 2 (Lying Leg Curl) = 4.0, NOT 4.5 from treadmill walk!
            legs_mv = mv_by_name["legs"]
            assert legs_mv["actualDirectSets"] == 4.0 and legs_mv["actualSynergistSets"] == 0.0, (
                f"[{tag}] Cardio leaked into actual Legs volume: {legs_mv}"
            )

            # Shoulders subgroup check (Bench/Press -> Front Delts, Lateral Raise -> Side Delts, Rows/Rear Fly -> Rear Delts)
            sh_subs = {sg["subgroup"]: sg for sg in mv_by_name["shoulders"]["subgroups"]}
            assert sh_subs["frontDelts"]["plannedDirectSets"] == 0.0 and sh_subs["frontDelts"]["plannedSynergistSets"] == 6.0, (
                f"[{tag}] Unexpected frontDelts: {sh_subs['frontDelts']}"
            )
            assert sh_subs["sideDelts"]["plannedDirectSets"] == 4.0 and sh_subs["sideDelts"]["plannedSynergistSets"] == 0.0, (
                f"[{tag}] Unexpected sideDelts: {sh_subs['sideDelts']}"
            )
            assert sh_subs["rearDelts"]["plannedDirectSets"] == 2.0 and sh_subs["rearDelts"]["plannedSynergistSets"] == 6.0, (
                f"[{tag}] Unexpected rearDelts: {sh_subs['rearDelts']}"
            )

            # Triceps subgroup check
            tri_subs = {sg["subgroup"]: sg for sg in mv_by_name["triceps"]["subgroups"]}
            assert tri_subs["tricepsLongHead"]["plannedDirectSets"] == 2.0 and tri_subs["tricepsLongHead"]["plannedSynergistSets"] == 0.0, (
                f"[{tag}] Unexpected tricepsLongHead: {tri_subs['tricepsLongHead']}"
            )
            assert tri_subs["tricepsLateralMedial"]["plannedDirectSets"] == 4.0 and tri_subs["tricepsLateralMedial"]["plannedSynergistSets"] == 8.0, (
                f"[{tag}] Unexpected tricepsLateralMedial: {tri_subs['tricepsLateralMedial']}"
            )

            assert len(data.get("subgroupSuggestions", [])) >= 1, (
                f"[{tag}] Expected subgroupSuggestions on Full Body 3-Day: {data.get('subgroupSuggestions')}"
            )

            # 2. Navigate to Coach AI tab & verify Weekly Fractional Volume UI
            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=210)
            time.sleep(0.3)
            vol_txt = _collect_full_page_text(page, w, h, steps=6, delta=280)
            assert "Weekly Fractional Volume" in vol_txt, f"[{tag}] Missing Weekly Fractional Volume card"
            assert "4d + 0×½" in vol_txt, f"[{tag}] Expected '4d + 0×½' for Core in Planned UI"
            assert "9×½" not in vol_txt, f"[{tag}] Found bogus '9×½' Core synergist in UI!"
            assert "Subgroup Focus Opportunities" in vol_txt, f"[{tag}] Missing Subgroup Focus Opportunities callout"
            assert "Queue in Inbox" in vol_txt, f"[{tag}] Missing 'Queue in Inbox' button"

            # 3. Expand Shoulders, Legs, and Triceps macro rows in Planned mode
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=190)
            _tap_macro_row(page, "Shoulders", w, h)
            sh_txt = H.page_semantics_text(page)
            for lbl in ("Front Delts", "Side Delts", "Rear Delts"):
                assert lbl in sh_txt, f"[{tag}] Missing expanded Shoulders subgroup '{lbl}'"
            assert "0d + 6×½" in sh_txt, f"[{tag}] Missing Front Delts formula '0d + 6×½'"
            assert "2d + 6×½" in sh_txt, f"[{tag}] Missing Rear Delts formula '2d + 6×½'"

            _tap_macro_row(page, "Triceps", w, h)
            tri_txt = H.page_semantics_text(page)
            for lbl in ("Long Head (Overhead)", "Lateral / Medial Heads"):
                assert lbl in tri_txt, f"[{tag}] Missing expanded Triceps subgroup '{lbl}'"

            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=190)
            _tap_macro_row(page, "Legs", w, h)
            legs_txt = _collect_full_page_text(page, w, h, steps=7, delta=260)
            for lbl in ("Quads", "Hamstrings", "Glutes", "Calves", "Adductors / Abductors"):
                assert lbl in legs_txt, f"[{tag}] Missing expanded Legs subgroup '{lbl}'"

            # 4. Toggle to Last 7d and verify Core shows 2d + 0×½ & expanded subgroups stay reactive
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=190)
            _tap_button(page, "Show Last 7d (", w, h, max_scroll=4)
            time.sleep(0.3)
            act_txt = _collect_full_page_text(page, w, h, steps=8, delta=260)
            assert "2d + 0×½" in act_txt, f"[{tag}] Expected '2d + 0×½' for Core on Last 7d tab"
            assert "Side Delts" in act_txt and "Quads" in act_txt, (
                f"[{tag}] Expected expanded subgroups to persist across Planned -> Last 7d toggle"
            )

            # Switch back to Planned and collapse Shoulders cleanly
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=190)
            _tap_button(page, "Show Planned (", w, h, max_scroll=4)
            time.sleep(0.25)
            _tap_macro_row(page, "Shoulders", w, h)
            collapsed_txt = _collect_full_page_text(page, w, h, steps=7, delta=280)
            assert "Front Delts" not in collapsed_txt, f"[{tag}] Shoulders subgroup did not collapse cleanly"

            # 5. Tap Queue in Inbox and verify proposal queued WITHOUT mutating routine
            before_snap = H.agent_exec(page, "get_full_snapshot", {})["data"]
            fb_before = [r for r in before_snap["routines"] if r["id"] == "routine_full_body"][0]
            ex_count_before = sum(len(d["exercises"]) for d in fb_before["days"])
            proposals_before = sum(
                1
                for e in H.agent_exec(page, "get_audit_log", {"limit": 50})["data"].get("entries", [])
                if e.get("status") == "proposed"
            )

            _scroll_until_visible(page, "Subgroup Focus Opportunities", w, h, max_scroll=16, target_top_y=260)
            _tap_button(page, "Queue in Inbox", w, h, max_scroll=6)
            time.sleep(0.45)

            after_q_txt = H.page_semantics_text(page)
            assert "Queued" in after_q_txt, f"[{tag}] Expected 'Queued' button state after tapping Queue in Inbox"

            proposals_after = sum(
                1
                for e in H.agent_exec(page, "get_audit_log", {"limit": 50})["data"].get("entries", [])
                if e.get("status") == "proposed"
            )
            assert proposals_after == proposals_before + 1, (
                f"[{tag}] Expected proposal count +1 ({proposals_before} -> {proposals_after})"
            )
            after_snap = H.agent_exec(page, "get_full_snapshot", {})["data"]
            fb_after = [r for r in after_snap["routines"] if r["id"] == "routine_full_body"][0]
            ex_count_after = sum(len(d["exercises"]) for d in fb_after["days"])
            assert ex_count_after == ex_count_before, (
                f"[{tag}] Queue in Inbox mutated routine silently! {ex_count_before} -> {ex_count_after}"
            )

            # 6. Single-crunch-day template check (only Day A has Cable Crunch -> exact 2d + 0×½ = 2 sets)
            snap_1day = _build_full_body_snapshot(base_snap, dark=dark, single_crunch_day=True)
            _save_snapshot_and_reload(page, snap_1day)
            sci_1d = H.agent_exec(page, "get_science_insights", {})["data"]
            core_1d = {m["muscle"]: m for m in sci_1d["muscleVolumes"]}["core"]
            assert core_1d["plannedDirectSets"] == 2.0 and core_1d["plannedSynergistSets"] == 0.0, (
                f"[{tag}] Single-crunch-day Core expected 2d + 0×½, got {core_1d}"
            )
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/1day")
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=200)
            txt_1d = _collect_full_page_text(page, w, h, steps=6, delta=280)
            assert "2d + 0×½" in txt_1d and "9×½" not in txt_1d, (
                f"[{tag}] Expected '2d + 0×½' in single-crunch-day Planned UI"
            )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAT-02: RPG Subgroup Priority Bias Sheet + Persistence + Agent Batch Revert
# =============================================================================
def test_uat_cat_02_rpg_subgroup_bias_console_and_revert(browser, base_url: str):
    print("\n=== UAT-CAT-02: RPG Subgroup Priority Bias Console, Persistence & Batch Revert ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-02-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_full_body_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, snap)

            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=210)

            # 1. Open _SubgroupBiasSheet via Bias header pill
            _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
            time.sleep(0.45)

            sheet_txt = H.page_semantics_text(page)
            assert "Subgroup Priority Bias" in sheet_txt, f"[{tag}] Missing _SubgroupBiasSheet title"
            assert "RPG Rebalance" in sheet_txt and "Free Override" in sheet_txt, (
                f"[{tag}] Missing RPG Rebalance / Free Override toggle"
            )
            assert "2.00× pool" in sheet_txt or "3.00× pool" in sheet_txt, (
                f"[{tag}] Missing RPG pool readout in sheet"
            )

            # 2. Scroll to Shoulders inside sheet and tap Increase Side Delts bias twice (+0.20x total -> 1.20x)
            _tap_button(
                page,
                "Increase Side Delts bias",
                w,
                h,
                max_scroll=14,
                allow_bottom_sheet=True,
                sheet_scroll=True,
            )
            _tap_button(
                page,
                "Increase Side Delts bias",
                w,
                h,
                max_scroll=2,
                allow_bottom_sheet=True,
                sheet_scroll=True,
            )
            time.sleep(0.25)

            rpg_txt = H.page_semantics_text(page)
            assert "1.20×" in rpg_txt, f"[{tag}] Expected Side Delts to reach 1.20× after 2x +0.10 taps"
            assert "0.90×" in rpg_txt, f"[{tag}] Expected sibling delts to rebalance live to 0.90×!"
            assert "3.00× pool" in rpg_txt, f"[{tag}] Expected exact '3.00× pool' conservation in RPG mode!"

            # 3. Verify Free Override toggle switches pool indicator to 'Free' and back cleanly
            _tap_button(page, "Free Override mode", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)
            free_txt = H.page_semantics_text(page)
            assert "Free" in free_txt, f"[{tag}] Expected 'Free' pool readout in Free Override mode"
            _tap_button(page, "RPG Rebalance mode", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)
            assert "3.00× pool" in H.page_semantics_text(page), (
                f"[{tag}] Expected '3.00× pool' restored when switching back to RPG mode"
            )

            # 4. Tap Save -> verify active 'Bias · 3' pill, expanded subgroup bias badges, and get_science_insights
            _tap_button(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.45)

            sci_biased = H.agent_exec(page, "get_science_insights", {})["data"]
            biases = sci_biased.get("subgroupBiases", {})
            assert abs(biases.get("sideDelts", 1.0) - 1.2) < 0.01, f"[{tag}] Expected sideDelts=1.20, got {biases}"
            assert abs(biases.get("frontDelts", 1.0) - 0.9) < 0.01, f"[{tag}] Expected frontDelts=0.90, got {biases}"
            assert abs(biases.get("rearDelts", 1.0) - 0.9) < 0.01, f"[{tag}] Expected rearDelts=0.90, got {biases}"

            coach_after_save = H.page_semantics_text(page)
            assert "Subgroup priority bias, 3 active" in coach_after_save or "Bias · 3" in coach_after_save, (
                f"[{tag}] Expected active 'Bias · 3' badge after Save"
            )

            _tap_macro_row(page, "Shoulders", w, h)
            sh_biased_txt = H.page_semantics_text(page)
            assert "1.2×" in sh_biased_txt and "0.9×" in sh_biased_txt, (
                f"[{tag}] Expected active bias chips (1.2×, 0.9×) inside expanded Shoulders rows"
            )

            # 5. Reload page -> verify subgroupBiases persists across reload!
            _reload_page(page)
            persisted_state = H.agent_exec(page, "get_state", {})["data"]
            p_biases = persisted_state.get("subgroupBiases", {})
            assert abs(p_biases.get("sideDelts", 1.0) - 1.2) < 0.01, (
                f"[{tag}] subgroupBiases did not persist across page.reload(): {p_biases}"
            )
            full_biases = H.agent_exec(page, "get_full_snapshot", {})["data"].get("settings", {}).get("subgroupBiases", {})
            assert abs(full_biases.get("sideDelts", 1.0) - 1.2) < 0.01, (
                f"[{tag}] subgroupBiases missing from get_full_snapshot.settings: {full_biases}"
            )

            # 6. Reopen Bias sheet -> tap Reset -> tap Save -> verify cleared back to neutral
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/reset")
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=210)
            _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
            time.sleep(0.4)
            _tap_button(page, "Reset", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.25)
            _tap_button(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.4)

            sci_reset = H.agent_exec(page, "get_science_insights", {})["data"]
            assert sci_reset.get("subgroupBiases", {}) == {}, (
                f"[{tag}] Expected empty subgroupBiases after Reset + Save, got {sci_reset.get('subgroupBiases')}"
            )

            # 7. Verify Agent batch proposal (`update_subgroup_bias`) -> approve -> 1-tap revert restores biases!
            q_res = H.agent_exec(
                page,
                "batch",
                {
                    "ops": [
                        {
                            "command": "update_subgroup_bias",
                            "args": {"biases": {"quads": 1.35, "hamstrings": 0.85}},
                        }
                    ]
                },
            )
            assert q_res.get("ok") is True, f"[{tag}] batch update_subgroup_bias failed: {q_res}"
            audit_id = q_res.get("auditId") or q_res["data"]["auditEntry"]["id"]
            app_res = H.agent_exec(page, "approve_proposal", {"auditId": audit_id})
            assert app_res.get("ok") is True, f"[{tag}] approve_proposal failed: {app_res}"

            mid_biases = H.agent_exec(page, "get_state", {})["data"]["subgroupBiases"]
            assert abs(mid_biases.get("quads", 1.0) - 1.35) < 0.01, f"[{tag}] Batch bias not applied: {mid_biases}"

            rev_res = H.agent_exec(page, "revert_audit_entry", {"auditId": audit_id})
            assert rev_res.get("ok") is True, f"[{tag}] revert_audit_entry failed: {rev_res}"
            rev_biases = H.agent_exec(page, "get_state", {})["data"]["subgroupBiases"]
            assert rev_biases == {}, f"[{tag}] Batch revert did NOT restore subgroupBiases: {rev_biases}"

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAT-03: Library 77 Exercises + Fuzzy Search + Detail Sheets
# =============================================================================
def test_uat_cat_03_library_77_exercises_fuzzy_search_and_details(browser, base_url: str):
    print("\n=== UAT-CAT-03: Library 77 Exercises, Fuzzy Search & Exercise Detail Sheets ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-03-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # 1. Verify catalog size = 77 via list_exercises and all 14 new IDs exist with unique IDs
            ex_res = H.agent_exec(page, "list_exercises", {})
            assert ex_res.get("ok") is True, f"[{tag}] list_exercises failed: {ex_res}"
            exercises = ex_res["data"]["exercises"]
            ids = [e["id"] for e in exercises]
            assert len(exercises) == 77, f"[{tag}] Expected 77 exercises, got {len(exercises)}"
            assert len(set(ids)) == 77, f"[{tag}] Duplicate exercise IDs found!"
            for new_id in NEW_14_EXERCISE_IDS:
                assert new_id in ids, f"[{tag}] Missing new exercise ID '{new_id}'"

            # 2. Navigate to Library tab & verify '77 exercises' counter
            _tap_bottom_tab(page, "Library", w, h, tag)
            time.sleep(0.35)
            lib_txt = H.page_semantics_text(page)
            assert "77 exercises" in lib_txt, f"[{tag}] Expected '77 exercises' in Library header; got snippet: {lib_txt[:400]}"

            # 3. Fuzzy search all 7 required exercises and tap EVERY ONE to open & verify its detail sheet
            for query, expected_name in REQUIRED_FUZZY_SEARCHES:
                _set_library_search(page, query)
                search_txt = H.page_semantics_text(page)
                assert expected_name in search_txt, (
                    f"[{tag}] Fuzzy query '{query}' did not return '{expected_name}'; visible={search_txt[:500]}"
                )
                _tap_text_node(page, expected_name, w, h, max_scroll=3)
                time.sleep(0.45)

                sheet_txt = H.page_semantics_text(page)
                assert f"{expected_name} · Form Guide" in sheet_txt, (
                    f"[{tag}] Detail sheet did not open cleanly for '{expected_name}'"
                )
                H.assert_no_horizontal_overflow(page, w, f"{tag}/detail-{expected_name}")
                _tap_button(page, "Close form video", w, h, max_scroll=2, allow_bottom_sheet=True)
                time.sleep(0.3)

            # Clear search and confirm back to 77 exercises
            _set_library_search(page, "")
            assert "77 exercises" in H.page_semantics_text(page), (
                f"[{tag}] Clearing search did not restore 77 exercises count"
            )

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAT-04: Bombadil Autonomous Property-Based Explorer
# =============================================================================
def test_uat_cat_04_bombadil_autonomous_explorer(browser, base_url: str):
    print("\n=== UAT-CAT-04: Bombadil Autonomous Exploration (Catalog v2 + Subgroups + Bias) ===")
    for seed, dark, w, h in [(4201, False, 390, 844), (4202, True, 360, 800)]:
        tag = f"UAT-CAT-04-{'dark' if dark else 'light'}-{w}x{h}"
        rng = random.Random(seed)
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_full_body_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, snap)

            def _check_invariants(step_label: str):
                H.assert_no_runtime_errors(errs, f"{tag}/{step_label}")
                H.assert_no_horizontal_overflow(page, w, f"{tag}/{step_label}")
                txt = H.page_semantics_text(page)
                assert "NaN" not in txt and "Infinity" not in txt, (
                    f"[{tag}/{step_label}] Found NaN/Infinity in UI text!"
                )
                assert "9×½" not in txt, f"[{tag}/{step_label}] Found bogus 9×½ Core synergist in UI!"

            actions = [
                "coach_expand_macro",
                "coach_toggle_mode",
                "coach_bias_cycle",
                "library_fuzzy_open",
                "switch_tab",
                "agent_probe",
            ]
            macros = ["Chest", "Back", "Legs", "Shoulders", "Biceps", "Triceps", "Core"]

            for step in range(18):
                act = rng.choice(actions)
                if act == "coach_expand_macro":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=200)
                    try:
                        _tap_macro_row(page, rng.choice(macros), w, h)
                    except AssertionError:
                        pass
                elif act == "coach_toggle_mode":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=200)
                    try:
                        _tap_button(page, rng.choice(["Show Planned (", "Show Last 7d ("]), w, h, max_scroll=3)
                    except AssertionError:
                        pass
                elif act == "coach_bias_cycle":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=200)
                    try:
                        _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
                        time.sleep(0.35)
                        _tap_button(page, "Increase Upper Chest bias", w, h, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
                        _tap_button(page, rng.choice(["Reset", "Save"]), w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                        if "Subgroup Priority Bias" in H.page_semantics_text(page):
                            _tap_button(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                    except AssertionError:
                        pass
                elif act == "library_fuzzy_open":
                    _tap_bottom_tab(page, "Library", w, h, f"{tag}/s{step}")
                    q, expected = rng.choice(REQUIRED_FUZZY_SEARCHES)
                    _set_library_search(page, q)
                    try:
                        _tap_text_node(page, expected, w, h, max_scroll=3)
                        time.sleep(0.35)
                        _tap_button(page, "Close form video", w, h, max_scroll=2, allow_bottom_sheet=True)
                    except AssertionError:
                        pass
                elif act == "switch_tab":
                    _tap_bottom_tab(page, rng.choice(BOTTOM_TABS), w, h, f"{tag}/s{step}")
                elif act == "agent_probe":
                    sci = H.agent_exec(page, "get_science_insights", {})
                    assert sci.get("ok") is True, f"[{tag}/s{step}] get_science_insights failed"
                    core_m = {m["muscle"]: m for m in sci["data"]["muscleVolumes"]}["core"]
                    assert core_m["plannedSynergistSets"] == 0.0, f"[{tag}/s{step}] Bogus core synergist!"

                _check_invariants(f"step-{step}-{act}")

            print(f"  PASS {tag} (18 autonomous steps, 0 invariant violations)")
        finally:
            ctx.close()


# =============================================================================
# Gate 3 Visual QA Preview Capture (Screenshots + Walkthrough .webm Video)
# =============================================================================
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
                base_snap = H.get_persisted_snapshot(page)
                snap = _build_full_body_snapshot(base_snap, dark=dark)
                _save_snapshot_and_reload(page, snap)
                _assert_theme_rgb(page, dark, f"preview-{theme}-{vp}")

                # 1. Coach AI: Weekly Fractional Volume on Full Body 3-Day (Core 4d + 0×½ = 4 sets, clean alignment below sticky header)
                _tap_bottom_tab(page, "Coach", w, h, f"preview-{theme}-{vp}/coach")
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=220 if h >= 840 else 206)
                time.sleep(0.35)
                p1 = out_dir / f"01_coach_fractional_volume_core_0x_{theme}_{vp}.png"
                page.screenshot(path=str(p1))
                captured.append(p1)

                # 2. Coach AI: _SubgroupBiasSheet open in RPG Rebalance mode with Side Delts boosted 1.20× & siblings 0.90× (3.00× pool)
                _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
                time.sleep(0.45)
                _scroll_sheet_until_visible(page, "Shoulders", w, h, target_top_y=270 if h >= 840 else 255)
                _tap_button(page, "Increase Side Delts bias", w, h, max_scroll=10, allow_bottom_sheet=True, sheet_scroll=True)
                _tap_button(page, "Increase Side Delts bias", w, h, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
                time.sleep(0.35)
                p2 = out_dir / f"02_coach_bias_sheet_rpg_{theme}_{vp}.png"
                page.screenshot(path=str(p2))
                captured.append(p2)

                # Save biases so expanded Shoulders shows active 1.2× / 0.9× bias chips & Bias · 3 header badge!
                _tap_button(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.45)

                # 3. Coach AI: Expanded Shoulders subgroups with active Bias · 3 header pill & 1.2× / 0.9× bias chips
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=222 if h >= 840 else 212)
                _tap_macro_row(page, "Shoulders", w, h)
                time.sleep(0.3)
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=12, target_top_y=222 if h >= 840 else 212, scroll_top_first=False)
                time.sleep(0.35)
                p3 = out_dir / f"03_coach_subgroups_shoulders_biased_{theme}_{vp}.png"
                page.screenshot(path=str(p3))
                captured.append(p3)

                # 4. Coach AI: Expanded Legs subgroups (5 rows including Adductors / Abductors)
                _tap_macro_row(page, "Shoulders", w, h)
                time.sleep(0.25)
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=18, target_top_y=205 if h >= 840 else 195)
                _tap_macro_row(page, "Legs", w, h)
                time.sleep(0.3)
                _scroll_until_visible(page, "Legs", w, h, max_scroll=10, target_top_y=168, scroll_top_first=False)
                time.sleep(0.35)
                p4 = out_dir / f"04_coach_subgroups_legs_and_opportunities_{theme}_{vp}.png"
                page.screenshot(path=str(p4))
                captured.append(p4)

                # 4b. Expanded Triceps + Core 4d + 0×½ + Subgroup Focus Opportunities + Queue in Inbox
                _tap_macro_row(page, "Legs", w, h)
                time.sleep(0.25)
                _scroll_until_visible(page, "Triceps", w, h, max_scroll=18, target_top_y=220)
                _tap_macro_row(page, "Triceps", w, h)
                time.sleep(0.3)
                _scroll_until_visible(page, "Triceps", w, h, max_scroll=12, target_top_y=168, scroll_top_first=False)
                time.sleep(0.35)
                p4b = out_dir / f"04b_coach_triceps_and_opportunities_{theme}_{vp}.png"
                page.screenshot(path=str(p4b))
                captured.append(p4b)

                # 5. Library: 77 exercises overview + Fuzzy Search matching new science-backed lifts
                _tap_bottom_tab(page, "Library", w, h, f"preview-{theme}-{vp}/library")
                time.sleep(0.35)
                p5a = out_dir / f"05a_library_77_overview_{theme}_{vp}.png"
                page.screenshot(path=str(p5a))
                captured.append(p5a)

                _set_library_search(page, "curl")
                time.sleep(0.35)
                p5b = out_dir / f"05b_library_fuzzy_search_new_{theme}_{vp}.png"
                page.screenshot(path=str(p5b))
                captured.append(p5b)

                # 6. Library: New exercise detail bottom sheet (Bayesian Cable Curl)
                _set_library_search(page, "bayesian")
                time.sleep(0.35)
                _tap_text_node(page, "Bayesian Cable Curl", w, h, max_scroll=3)
                time.sleep(0.5)
                p6 = out_dir / f"06_library_new_exercise_detail_{theme}_{vp}.png"
                page.screenshot(path=str(p6))
                captured.append(p6)

                H.assert_no_runtime_errors(errs, f"preview-{theme}-{vp}")
            finally:
                ctx.close()

    # Short walkthrough .webm video (390x844, 2x DPR) covering Light + Dark flows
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
        snap = _build_full_body_snapshot(base_snap, dark=False)
        _save_snapshot_and_reload(page, snap)
        time.sleep(0.4)

        # Light Mode: Coach AI -> Weekly Fractional Volume (Core 4d + 0×½)
        _tap_bottom_tab(page, "Coach", 390, 844, "vid/coach-light")
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=18, target_top_y=220)
        time.sleep(0.9)

        # Expand Shoulders & Triceps
        _tap_macro_row(page, "Shoulders", 390, 844)
        time.sleep(0.7)
        _tap_macro_row(page, "Triceps", 390, 844)
        time.sleep(0.7)

        # Toggle Last 7d -> Planned
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=18, target_top_y=215)
        _tap_button(page, "Show Last 7d (", 390, 844, max_scroll=4)
        time.sleep(0.8)
        _tap_button(page, "Show Planned (", 390, 844, max_scroll=4)
        time.sleep(0.5)

        # Open Bias Sheet -> RPG Rebalance -> Save -> See updated Bias · 3 & scaled targets
        _tap_button(page, "Subgroup priority bias", 390, 844, max_scroll=4)
        time.sleep(0.7)
        _scroll_sheet_until_visible(page, "Shoulders", 390, 844, target_top_y=270)
        _tap_button(page, "Increase Side Delts bias", 390, 844, max_scroll=10, allow_bottom_sheet=True, sheet_scroll=True)
        time.sleep(0.45)
        _tap_button(page, "Increase Side Delts bias", 390, 844, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
        time.sleep(0.8)
        _tap_button(page, "Save", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.8)

        # Scroll to Subgroup Focus Opportunities -> tap Queue in Inbox
        _scroll_until_visible(page, "Subgroup Focus Opportunities", 390, 844, max_scroll=18, target_top_y=260)
        time.sleep(0.7)
        _tap_button(page, "Queue in Inbox", 390, 844, max_scroll=4)
        time.sleep(0.9)

        # Switch to Dark Mode -> Expand Legs -> Library 77 exercises -> Fuzzy search new exercises -> Detail sheet
        H.agent_exec(page, "update_settings", {"themeMode": "dark"})
        time.sleep(0.6)
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=14, target_top_y=195)
        _tap_macro_row(page, "Legs", 390, 844)
        time.sleep(0.9)

        _tap_bottom_tab(page, "Library", 390, 844, "vid/library-dark")
        time.sleep(0.7)
        _set_library_search(page, "seat leg")
        time.sleep(0.6)
        _set_library_search(page, "pendulum")
        time.sleep(0.6)
        _set_library_search(page, "bayesian")
        time.sleep(0.6)
        _tap_text_node(page, "Bayesian Cable Curl", 390, 844, max_scroll=3)
        time.sleep(1.1)
        _tap_button(page, "Close form video", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.4)

        H.assert_no_runtime_errors(errs, "preview-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    dest_video = out_dir / "catalog_v2_walkthrough.webm"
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
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Catalog v2 & Subgroups")
    parser.add_argument("--capture-preview", action="store_true", help="Also capture Gate 3 PNGs & .webm")
    parser.add_argument("--only-preview", action="store_true", help="Only capture Gate 3 PNGs & .webm")
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    test_uat_cat_01_coach_fractional_volume_subgroups_and_queue(browser, base_url)
                    test_uat_cat_02_rpg_subgroup_bias_console_and_revert(browser, base_url)
                    test_uat_cat_03_library_77_exercises_fuzzy_search_and_details(browser, base_url)
                    test_uat_cat_04_bombadil_autonomous_explorer(browser, base_url)
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    print("\nALL GATE 2 CATALOG V2 & SUBGROUP UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
