"""Gate 2 Live Playwright + Bombadil UAT Suite for Direct Coach AI Inbox Subgroup
Proposals, Composite Macro Volume Bands & Building/Under-dosed Status Labels,
Tandem Leg Subgroup Crediting, Joint Macro+Subgroup Volume-Neutral Swap Optimizer,
Auto Balance / Manual Subgroup Priority Bias Console (_SubgroupBiasSheet), and
77-Exercise Library with Verified Jeff Nippard / Sean Nalewanyj Form Guides.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-CAT-01 (`390x844` Light & `360x800` Dark):
  - Coach AI Weekly Fractional Volume on `Full Body 3-Day` (`routine_full_body`):
    - Built-in 2-day Cable Crunch template displays exact `4d + 0×½` = `4 sets` (`Building`)
      for Core (ZERO bogus `9×½` from Leg Press, Squat, RDL, or Rows!).
    - Last 7d tab displays exact `2d + 0×½` = `2 sets` (`Under-dosed`) for Core.
    - Composite Macro Optimal Bands verified (`Legs` 25 sets = `Optimal` in 18–32,
      `Shoulders` 18.5 sets = `Optimal` in 12–22, `Back` 12–20, `Core` 6 sets = `Optimal` in 6–12).
    - Tandem leg subgroup crediting (`adductorsAbductors` receives `0.5×` synergist credit).
    - Redundant `Subgroup Focus Opportunities` / `Queue in Inbox` block completely removed.
    - Direct Coach AI Inbox Subgroup Proposals (`Coach AI · Subgroup Focus`, uppercase `AI`):
      - `Approve` (add & volume-neutral swap) applies immediately via AgentController,
        logs an Audit Log entry, and supports 1-tap `Revert Change`.
      - `Ignore` & `Reject` clear immediately and persist across `page.reload()`.
      - `Mark all read` clears BOTH audit + subgroup proposals to `All caught up` and
        persists across `page.reload()` (ZERO infinite proposal loop!).
- UAT-CAT-02 (`390x844` Light & `360x800` Dark):
  - Subgroup Priority Bias Console (`_SubgroupBiasSheet`):
    - `Auto Balance` / `Manual` copy (ZERO user-facing `RPG` or `Free Override` text).
    - Live sibling rebalancing preserving `3.00× pool`, persistence across reload, Reset,
      and `batch` `update_subgroup_bias` -> `approve_proposal` -> `revert_audit_entry`.
- UAT-CAT-03 (`390x844` Light & `360x800` Dark):
  - Library 77 exercises (`ex_db_shrug` -> `back`, `ex_back_extension` bodyweight),
    fuzzy search & `<Name> · Form Guide` bottom sheets with zero errors.
- UAT-CAT-04 (Bombadil Autonomous Exploration):
  - Multi-step randomized exploration enforcing zero runtime/console/overflow/NaN/Ai/RPG errors.
- Gate 3 Visual QA Preview Capture (`--capture-preview`):
  - Light & Dark PNGs (`390x844` & `360x800`, 2x DPR) + walkthrough `.webm` under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_inbox_subgroups/`.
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
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_inbox_subgroups"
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


def _scroll_bottom(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(20):
        page.mouse.wheel(0, 600)
        time.sleep(0.03)
    time.sleep(0.25)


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


def _assert_clean_copy(text: str, label: str):
    assert re.search(r"\bAi\b", text) is None, (
        f"[{label}] Found lowercase 'Ai' typo in UI copy! Snippet: "
        f"{[m.group(0) for m in re.finditer(r'.{0,25}\\bAi\\b.{0,25}', text)]}"
    )
    assert re.search(r"\bRPG\b", text) is None, (
        f"[{label}] Found banned user-facing 'RPG' copy in UI!"
    )
    assert "Free Override" not in text, f"[{label}] Found banned 'Free Override' copy in UI!"
    assert "NaN" not in text and "Infinity" not in text, f"[{label}] Found NaN/Infinity in UI text!"


def _build_full_body_snapshot(base_snap: dict, dark: bool = False, single_crunch_day: bool = False) -> dict:
    """Seeds Full Body 3-Day (`routine_full_body`) as active routine + 1 completed Full Body A
    session in the last 7d (including Cable Crunch 2 sets + Leg Press + Seated Cable Row +
    Incline Treadmill Walk cardio exercise to verify zero cardio hypertrophy leak)."""
    snap = json.loads(json.dumps(base_snap))
    snap["themeMode"] = "dark" if dark else "light"
    snap["activeRoutineId"] = "routine_full_body"
    snap["trainingPhase"] = "Maintain Phase"
    snap["subgroupBiases"] = {}
    snap["dismissedSubgroupSuggestionKeys"] = []
    snap["agentAuditLog"] = []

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


def _build_composite_band_snapshot(base_snap: dict, dark: bool = False) -> dict:
    """Seeds a custom routine hitting exact composite-band targets from #418:
    - Legs: 25.0 fractional sets (Optimal in 18-32, NOT High Volume)
    - Shoulders: 18.5 fractional sets (Optimal in 12-22, NOT High Volume)
    - Core: 6.0 fractional sets (Optimal in 6-12, NOT Under-dosed)
    """
    snap = json.loads(json.dumps(base_snap))
    snap["themeMode"] = "dark" if dark else "light"
    snap["trainingPhase"] = "Maintain Phase"
    snap["subgroupBiases"] = {}
    snap["dismissedSubgroupSuggestionKeys"] = []
    snap["agentAuditLog"] = []
    custom_routine = {
        "id": "routine_composite_uat",
        "name": "Composite Band Verify",
        "description": "Verifies composite macro volume bands (Legs 25, Shoulders 18.5, Core 6).",
        "environment": "gym",
        "createdAt": _iso_days_ago(14),
        "days": [
            {
                "id": "day_comp_lower",
                "name": "Lower Volume",
                "focus": "Legs 25 sets + Core 6 sets",
                "exercises": [
                    {"exerciseId": "ex_leg_press", "targetSets": 8, "targetReps": 10, "restSeconds": 180},
                    {"exerciseId": "ex_romanian_deadlift", "targetSets": 6, "targetReps": 8, "restSeconds": 180},
                    {"exerciseId": "ex_seated_leg_curl", "targetSets": 5, "targetReps": 10, "restSeconds": 90},
                    {"exerciseId": "ex_standing_calf_raise", "targetSets": 6, "targetReps": 12, "restSeconds": 90},
                    {"exerciseId": "ex_cable_crunch", "targetSets": 6, "targetReps": 12, "restSeconds": 90},
                ],
            },
            {
                "id": "day_comp_upper",
                "name": "Upper Shoulders",
                "focus": "Shoulders 18.5 sets (14 direct + 9 synergist)",
                "exercises": [
                    {"exerciseId": "ex_incline_db_press", "targetSets": 5, "targetReps": 10, "restSeconds": 120},
                    {"exerciseId": "ex_barbell_bench_press", "targetSets": 4, "targetReps": 8, "restSeconds": 150},
                    {"exerciseId": "ex_overhead_barbell_press", "targetSets": 4, "targetReps": 8, "restSeconds": 150},
                    {"exerciseId": "ex_cable_lateral_raise", "targetSets": 6, "targetReps": 12, "restSeconds": 75},
                    {"exerciseId": "ex_reverse_pec_deck", "targetSets": 4, "targetReps": 12, "restSeconds": 75},
                ],
            },
        ],
    }
    snap["routines"] = [r for r in snap.get("routines", []) if r.get("id") != "routine_composite_uat"] + [custom_routine]
    snap["activeRoutineId"] = "routine_composite_uat"
    return snap


def _build_saturated_macro_swap_snapshot(base_snap: dict, dark: bool = False) -> dict:
    """Seeds a balanced 2-day routine where every other subgroup meets its floor while
    Legs is right at maxOptimal (32 sets: Quads 14, Hamstrings 10, Glutes 21, Calves 0)
    so detectSubgroupGaps MUST emit a volume-neutral `swap` proposal for Calves in Coach AI Inbox."""
    snap = json.loads(json.dumps(base_snap))
    snap["themeMode"] = "dark" if dark else "light"
    snap["trainingPhase"] = "Maintain Phase"
    snap["subgroupBiases"] = {}
    snap["dismissedSubgroupSuggestionKeys"] = []
    snap["agentAuditLog"] = []
    swap_routine = {
        "id": "routine_swap_uat",
        "name": "Saturated Legs Swap",
        "description": "Triggers volume-neutral swap proposal when Legs hits 32-set ceiling.",
        "environment": "gym",
        "createdAt": _iso_days_ago(14),
        "days": [
            {
                "id": "day_swap_1",
                "name": "Lower Saturated",
                "focus": "Legs at 32-set ceiling (0 Calves)",
                "exercises": [
                    {"exerciseId": "ex_leg_press", "targetSets": 8, "targetReps": 10, "restSeconds": 180},
                    {"exerciseId": "ex_hack_squat", "targetSets": 6, "targetReps": 10, "restSeconds": 150},
                    {"exerciseId": "ex_romanian_deadlift", "targetSets": 6, "targetReps": 8, "restSeconds": 180},
                    {"exerciseId": "ex_seated_leg_curl", "targetSets": 4, "targetReps": 10, "restSeconds": 90},
                    {"exerciseId": "ex_barbell_hip_thrust", "targetSets": 8, "targetReps": 10, "restSeconds": 120},
                ],
            },
            {
                "id": "day_swap_2",
                "name": "Upper Balanced",
                "focus": "Covers all upper & core subgroups",
                "exercises": [
                    {"exerciseId": "ex_incline_db_press", "targetSets": 6, "targetReps": 10, "restSeconds": 120},
                    {"exerciseId": "ex_barbell_bench_press", "targetSets": 6, "targetReps": 8, "restSeconds": 150},
                    {"exerciseId": "ex_lat_pulldown", "targetSets": 6, "targetReps": 10, "restSeconds": 120},
                    {"exerciseId": "ex_seated_cable_row", "targetSets": 6, "targetReps": 10, "restSeconds": 120},
                    {"exerciseId": "ex_cable_lateral_raise", "targetSets": 6, "targetReps": 12, "restSeconds": 75},
                    {"exerciseId": "ex_reverse_pec_deck", "targetSets": 4, "targetReps": 12, "restSeconds": 75},
                    {"exerciseId": "ex_hammer_curl", "targetSets": 4, "targetReps": 12, "restSeconds": 75},
                    {"exerciseId": "ex_overhead_cable_extension", "targetSets": 4, "targetReps": 12, "restSeconds": 75},
                    {"exerciseId": "ex_cable_crunch", "targetSets": 4, "targetReps": 12, "restSeconds": 90},
                    {"exerciseId": "ex_pallof_press", "targetSets": 4, "targetReps": 12, "restSeconds": 60},
                ],
            },
        ],
    }
    snap["routines"] = [r for r in snap.get("routines", []) if r.get("id") != "routine_swap_uat"] + [swap_routine]
    snap["activeRoutineId"] = "routine_swap_uat"
    return snap


def _routine_exercise_ids(page, routine_id: str, day_id: str) -> list[str]:
    snap = H.get_persisted_snapshot(page)
    for r in snap.get("routines", []):
        if r.get("id") == routine_id:
            for d in r.get("days", []):
                if d.get("id") == day_id:
                    return [e.get("exerciseId") for e in d.get("exercises", [])]
    return []


# =============================================================================
# UAT-CAT-01: Coach AI Direct Inbox Subgroup Proposals, Composite Bands & Volume
# =============================================================================
def test_uat_cat_01_coach_fractional_volume_subgroups_and_queue(browser, base_url: str):
    print("\n=== UAT-CAT-01: Direct Coach AI Inbox Subgroup Proposals, Composite Bands & Volume ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-01-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_full_body_snapshot(base_snap, dark=dark, single_crunch_day=False)
            _save_snapshot_and_reload(page, snap)
            _assert_theme_rgb(page, dark, tag)

            # 1. Ground truth science math: Core 0x1/2, composite bands (#418), tandem legs (#419)
            sci = H.agent_exec(page, "get_science_insights", {})
            assert sci.get("ok") is True, f"[{tag}] get_science_insights failed: {sci}"
            data = sci["data"]
            mv_by_name = {m["muscle"]: m for m in data["muscleVolumes"]}

            # Composite macro optimal ranges (#418)
            assert mv_by_name["legs"]["optimalRangeSets"] == [18, 32], f"[{tag}] Bad legs band: {mv_by_name['legs']}"
            assert mv_by_name["shoulders"]["optimalRangeSets"] == [12, 22], f"[{tag}] Bad shoulders band: {mv_by_name['shoulders']}"
            assert mv_by_name["back"]["optimalRangeSets"] == [12, 20], f"[{tag}] Bad back band: {mv_by_name['back']}"
            assert mv_by_name["chest"]["optimalRangeSets"] == [10, 16], f"[{tag}] Bad chest band: {mv_by_name['chest']}"
            assert mv_by_name["biceps"]["optimalRangeSets"] == [8, 14], f"[{tag}] Bad biceps band: {mv_by_name['biceps']}"
            assert mv_by_name["triceps"]["optimalRangeSets"] == [8, 14], f"[{tag}] Bad triceps band: {mv_by_name['triceps']}"
            assert mv_by_name["core"]["optimalRangeSets"] == [6, 12], f"[{tag}] Bad core band: {mv_by_name['core']}"

            core_mv = mv_by_name["core"]
            assert core_mv["plannedDirectSets"] == 4.0, f"[{tag}] Expected 4 planned direct Core sets, got {core_mv}"
            assert core_mv["plannedSynergistSets"] == 0.0, f"[{tag}] Bogus Core synergist sets! {core_mv}"
            assert core_mv["plannedFractionalSets"] == 4.0, f"[{tag}] Expected 4.0 planned Core fractional sets: {core_mv}"
            assert core_mv["plannedZone"] == "building" and core_mv["plannedZoneLabel"] == "Building", (
                f"[{tag}] Expected Core 4 sets to be 'Building' (NOT Under-dosed): {core_mv}"
            )
            assert core_mv["actualDirectSets"] == 2.0, f"[{tag}] Expected 2 actual direct Core sets: {core_mv}"
            assert core_mv["actualSynergistSets"] == 0.0, f"[{tag}] Bogus actual Core synergist sets! {core_mv}"
            assert core_mv["actualZone"] == "belowMed" and core_mv["actualZoneLabel"] == "Under-dosed", (
                f"[{tag}] Expected Core 2 sets to be 'Under-dosed': {core_mv}"
            )

            # Cardio exclusion + Rosa (2023) tandem leg subgroup crediting (#419)
            legs_mv = mv_by_name["legs"]
            assert legs_mv["actualDirectSets"] == 4.0 and legs_mv["actualSynergistSets"] == 0.0, (
                f"[{tag}] Cardio leaked into actual Legs volume: {legs_mv}"
            )
            leg_subs = {sg["subgroup"]: sg for sg in legs_mv["subgroups"]}
            assert leg_subs["adductorsAbductors"]["plannedSynergistSets"] >= 4.0, (
                f"[{tag}] Expected tandem 0.5x adductorsAbductors credit from Leg Press/RDL/Squats: {leg_subs['adductorsAbductors']}"
            )
            assert leg_subs["adductorsAbductors"]["actualSynergistSets"] == 2.0, (
                f"[{tag}] Expected 2.0 actual synergist sets on adductorsAbductors from 2-set Leg Press: {leg_subs['adductorsAbductors']}"
            )

            # Shoulders & Triceps subgroups
            sh_subs = {sg["subgroup"]: sg for sg in mv_by_name["shoulders"]["subgroups"]}
            assert sh_subs["frontDelts"]["plannedDirectSets"] == 0.0 and sh_subs["frontDelts"]["plannedSynergistSets"] == 6.0
            assert sh_subs["sideDelts"]["plannedDirectSets"] == 4.0 and sh_subs["sideDelts"]["plannedSynergistSets"] == 0.0
            assert sh_subs["rearDelts"]["plannedDirectSets"] == 2.0 and sh_subs["rearDelts"]["plannedSynergistSets"] == 6.0

            tri_subs = {sg["subgroup"]: sg for sg in mv_by_name["triceps"]["subgroups"]}
            assert tri_subs["tricepsLongHead"]["plannedDirectSets"] == 2.0 and tri_subs["tricepsLongHead"]["plannedSynergistSets"] == 0.0
            assert tri_subs["tricepsLateralMedial"]["plannedDirectSets"] == 4.0 and tri_subs["tricepsLateralMedial"]["plannedSynergistSets"] == 8.0

            suggestions = data.get("subgroupSuggestions", [])
            assert len(suggestions) >= 2, f"[{tag}] Expected >=2 subgroupSuggestions on Full Body 3-Day: {suggestions}"

            # Sync check: get_full_snapshot must match pendingInboxCount & pendingSubgroupProposals
            full_snap = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert full_snap.get("pendingInboxCount") == len(suggestions), (
                f"[{tag}] pendingInboxCount mismatch: {full_snap.get('pendingInboxCount')} vs {len(suggestions)}"
            )
            assert len(full_snap.get("pendingSubgroupProposals", [])) == len(suggestions)

            # 2. Navigate to Coach AI tab & verify Direct Inbox Subgroup Proposals + Clean Fractional Volume
            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_top(page, w, h)
            time.sleep(0.25)
            top_inbox_txt = H.page_semantics_text(page)
            assert "Coach AI" in top_inbox_txt, f"[{tag}] Missing Coach AI title"
            assert f"{len(suggestions)} unread" in top_inbox_txt, (
                f"[{tag}] Missing '{len(suggestions)} unread' pill in Coach Inbox header"
            )
            assert "Mark all read" in top_inbox_txt, f"[{tag}] Missing 'Mark all read' button"
            assert "Coach AI · Subgroup Focus" in top_inbox_txt, (
                f"[{tag}] Direct Subgroup Focus proposals not visible at top of Coach AI Inbox!"
            )
            assert "Approve" in top_inbox_txt and "Reject" in top_inbox_txt and "Ignore" in top_inbox_txt
            assert "..." not in top_inbox_txt and "…" not in top_inbox_txt, (
                f"[{tag}] Unexpected ellipsis clipping in Coach AI Inbox subgroup proposals!"
            )
            for s in suggestions[:2]:
                expected_title = (
                    f"{s['subgroupLabel']} — Swap to {s['recommendedExerciseName']}"
                    if s.get("actionType") == "swap"
                    else f"{s['subgroupLabel']} — Add {s['recommendedExerciseName']}"
                )
                assert expected_title in top_inbox_txt, (
                    f"[{tag}] Missing full unwrapped subgroup proposal title '{expected_title}'"
                )
            # At narrow 360px width, verify Card 2 ("Long Head (Overhead) — Add Overhead Cable Tricep Extension")
            # expanded vertically to fit all 3 wrapped title lines (zero 2-line ellipsis clipping).
            if w <= 360:
                c1_btn = _find_nodes(page, lambda n: _node_text(n) == "Approve subgroup proposal Side Delts")
                c2_btn = _find_nodes(page, lambda n: _node_text(n) == "Approve subgroup proposal Long Head (Overhead)")
                if c1_btn and c2_btn:
                    card2_span = c2_btn[0]["rect"]["y"] - c1_btn[0]["rect"]["bottom"]
                    assert card2_span >= 220, (
                        f"[{tag}] Card 2 height span ({card2_span}px) too tight — title may be clipped at 360px!"
                    )
            _assert_clean_copy(top_inbox_txt, f"{tag}/inbox-top")

            # Verify Weekly Fractional Volume has NO redundant Queue in Inbox / Subgroup Focus Opportunities
            vol_txt = _collect_full_page_text(page, w, h, steps=7, delta=280)
            _assert_clean_copy(vol_txt, f"{tag}/coach-full")
            assert "Weekly Fractional Volume" in vol_txt, f"[{tag}] Missing Weekly Fractional Volume card"
            assert "4d + 0×½" in vol_txt, f"[{tag}] Expected '4d + 0×½' for Core in Planned UI"
            assert "Building" in vol_txt, f"[{tag}] Expected 'Building' status label for Core 4 sets"
            assert "Shaded band = target window · Pelland et al. (2026)" in vol_txt, (
                f"[{tag}] Missing updated Pelland footer legend"
            )
            assert "9×½" not in vol_txt, f"[{tag}] Found bogus '9×½' Core synergist in UI!"
            assert "Subgroup Focus Opportunities" not in vol_txt, (
                f"[{tag}] Redundant Subgroup Focus Opportunities panel still present!"
            )
            assert "Queue in Inbox" not in vol_txt, f"[{tag}] Redundant Queue in Inbox button still present!"

            # 3. Expand Shoulders, Triceps, Legs in Planned + toggle to Last 7d + collapse cleanly
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=190)
            _tap_macro_row(page, "Shoulders", w, h)
            sh_txt = H.page_semantics_text(page)
            for lbl in ("Front Delts", "Side Delts", "Rear Delts"):
                assert lbl in sh_txt, f"[{tag}] Missing expanded Shoulders subgroup '{lbl}'"
            assert "0d + 6×½" in sh_txt and "2d + 6×½" in sh_txt

            _tap_macro_row(page, "Triceps", w, h)
            tri_txt = H.page_semantics_text(page)
            for lbl in ("Long Head (Overhead)", "Lateral / Medial Heads"):
                assert lbl in tri_txt, f"[{tag}] Missing expanded Triceps subgroup '{lbl}'"

            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=190)
            _tap_macro_row(page, "Legs", w, h)
            legs_txt = _collect_full_page_text(page, w, h, steps=8, delta=260)
            for lbl in ("Quads", "Hamstrings", "Glutes", "Calves", "Adductors / Abductors"):
                assert lbl in legs_txt, f"[{tag}] Missing expanded Legs subgroup '{lbl}'"

            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=190)
            _tap_button(page, "Show Last 7d (", w, h, max_scroll=4)
            time.sleep(0.3)
            act_txt = _collect_full_page_text(page, w, h, steps=8, delta=260)
            assert "2d + 0×½" in act_txt, f"[{tag}] Expected '2d + 0×½' for Core on Last 7d tab"
            assert "Under-dosed" in act_txt, f"[{tag}] Expected 'Under-dosed' for Core 2 sets on Last 7d tab"
            assert "Side Delts" in act_txt and "Quads" in act_txt

            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=190)
            _tap_button(page, "Show Planned (", w, h, max_scroll=4)
            time.sleep(0.25)
            _tap_macro_row(page, "Shoulders", w, h)
            collapsed_txt = _collect_full_page_text(page, w, h, steps=7, delta=280)
            assert "Front Delts" not in collapsed_txt, f"[{tag}] Shoulders subgroup did not collapse cleanly"

            # 4. END-TO-END INBOX APPROVE -> IMMEDIATE ROUTINE APPLY -> AUDIT LOG -> 1-TAP REVERT CHANGE
            s0 = suggestions[0]
            before_ids = _routine_exercise_ids(page, s0["targetRoutineId"], s0["targetDayId"])
            assert s0["recommendedExerciseId"] not in before_ids, (
                f"[{tag}] Expected {s0['recommendedExerciseId']} not yet in {s0['targetDayId']}"
            )
            _scroll_top(page, w, h)
            _tap_button(
                page,
                f"Approve subgroup proposal {s0['subgroupLabel']}",
                w,
                h,
                max_scroll=8,
                scroll_up_first=True,
            )
            time.sleep(0.45)

            after_approve_ids = _routine_exercise_ids(page, s0["targetRoutineId"], s0["targetDayId"])
            assert s0["recommendedExerciseId"] in after_approve_ids, (
                f"[{tag}] Tapping Approve did NOT immediately add {s0['recommendedExerciseId']} to routine!"
            )
            audit_after_approve = H.get_persisted_snapshot(page).get("agentAuditLog", [])
            assert len(audit_after_approve) >= 1 and audit_after_approve[0]["status"] == "applied", (
                f"[{tag}] Expected Applied audit log entry after Approve: {audit_after_approve}"
            )
            applied_audit_id = audit_after_approve[0]["id"]

            # Scroll to Audit Log and verify 1-tap Revert Change button restores routine immediately
            _scroll_until_visible(page, "Audit Log (", w, h, max_scroll=22, target_top_y=180)
            audit_ui_txt = H.page_semantics_text(page)
            assert "Coach AI" in audit_ui_txt and "Applied" in audit_ui_txt, (
                f"[{tag}] Expected Applied Coach AI entry in Audit Log UI"
            )
            _assert_clean_copy(audit_ui_txt, f"{tag}/audit-log")
            _tap_button(page, f"Revert agent action {applied_audit_id}", w, h, max_scroll=6)
            time.sleep(0.45)

            after_revert_ids = _routine_exercise_ids(page, s0["targetRoutineId"], s0["targetDayId"])
            assert s0["recommendedExerciseId"] not in after_revert_ids, (
                f"[{tag}] 1-tap Revert Change did NOT remove {s0['recommendedExerciseId']} from routine!"
            )
            audit_after_revert = H.get_persisted_snapshot(page).get("agentAuditLog", [])
            reverted_entry = next((e for e in audit_after_revert if e["id"] == applied_audit_id), None)
            assert reverted_entry is not None and reverted_entry["status"] == "reverted", (
                f"[{tag}] Audit entry did not transition to reverted: {reverted_entry}"
            )

            # 5. END-TO-END IGNORE & REJECT -> PERSISTENCE ACROSS PAGE.RELOAD() (ZERO INFINITE LOOP!)
            _save_snapshot_and_reload(page, snap)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/ignore-reject")
            _scroll_top(page, w, h)
            init_props = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"]
            assert len(init_props) >= 2, f"[{tag}] Need >=2 proposals to test Ignore + Reject: {init_props}"
            p_ignore, p_reject = init_props[0], init_props[1]

            # Tap Ignore on first proposal -> verify gone + persists across reload
            _tap_button(page, f"Ignore subgroup proposal {p_ignore['subgroupLabel']}", w, h, max_scroll=8, scroll_up_first=True)
            time.sleep(0.4)
            after_ign = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"]
            assert all(p["subgroup"] != p_ignore["subgroup"] for p in after_ign), (
                f"[{tag}] Ignored proposal still active: {after_ign}"
            )
            _reload_page(page)
            after_ign_reload = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"]
            assert all(p["subgroup"] != p_ignore["subgroup"] for p in after_ign_reload), (
                f"[{tag}] Ignored proposal RE-APPEARED after page.reload(): {after_ign_reload}"
            )

            # Tap Reject on second proposal -> verify gone + rejected audit entry + persists across reload
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/reject")
            _scroll_top(page, w, h)
            _tap_button(page, f"Reject subgroup proposal {p_reject['subgroupLabel']}", w, h, max_scroll=8, scroll_up_first=True)
            time.sleep(0.4)
            after_rej = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"]
            assert all(p["subgroup"] != p_reject["subgroup"] for p in after_rej), (
                f"[{tag}] Rejected proposal still active: {after_rej}"
            )
            rej_audits = [e for e in H.get_persisted_snapshot(page).get("agentAuditLog", []) if e["status"] == "rejected"]
            assert len(rej_audits) >= 1, f"[{tag}] Expected rejected audit entry after Reject tap!"
            _reload_page(page)
            after_rej_reload = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"]
            assert all(p["subgroup"] != p_reject["subgroup"] for p in after_rej_reload), (
                f"[{tag}] Rejected proposal RE-APPEARED after page.reload(): {after_rej_reload}"
            )

            # 6. END-TO-END MARK ALL READ (BOTH AGENT AUDIT + SUBGROUP PROPOSALS) -> ALL CAUGHT UP + RELOAD
            _save_snapshot_and_reload(page, snap)
            # Queue 1 pending audit proposal alongside live subgroup proposals to verify BOTH clear in 1 tap!
            q_res = H.agent_exec(
                page,
                "batch",
                {"ops": [{"command": "update_subgroup_bias", "args": {"biases": {"sideDelts": 1.15}}}]},
            )
            assert q_res.get("ok") is True
            before_mark = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert before_mark["pendingInboxCount"] >= 3, f"[{tag}] Expected >=3 combined pending inbox items: {before_mark}"

            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/mark-all-read")
            _scroll_top(page, w, h)
            _tap_button(page, "Mark all read", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.45)

            zero_txt = H.page_semantics_text(page)
            assert "All caught up" in zero_txt, f"[{tag}] Expected 'All caught up' after Mark all read!"
            assert "No pending Coach AI proposals" in zero_txt
            after_mark = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert after_mark["pendingInboxCount"] == 0, f"[{tag}] Expected pendingInboxCount==0: {after_mark}"
            assert after_mark["pendingSubgroupProposals"] == [] and after_mark["pendingProposals"] == []

            # Reload and verify Inbox Zero STILL holds (ZERO infinite proposal loop!)
            _reload_page(page)
            after_mark_reload = H.agent_exec(page, "get_full_snapshot", {})["data"]
            assert after_mark_reload["pendingInboxCount"] == 0, (
                f"[{tag}] INFINITE LOOP: proposals reappeared after Mark all read + reload! {after_mark_reload}"
            )
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/mark-all-read-reload")
            _scroll_top(page, w, h)
            assert "All caught up" in H.page_semantics_text(page), (
                f"[{tag}] Expected 'All caught up' to persist in UI after page.reload()!"
            )

            # 7. COMPOSITE MACRO VOLUME BANDS VERIFICATION (#418: Legs 25, Shoulders 18.5, Core 6 = Optimal)
            comp_snap = _build_composite_band_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, comp_snap)
            sci_comp = H.agent_exec(page, "get_science_insights", {})["data"]
            comp_mv = {m["muscle"]: m for m in sci_comp["muscleVolumes"]}
            assert comp_mv["legs"]["plannedFractionalSets"] == 25.0 and comp_mv["legs"]["plannedZone"] == "optimal", (
                f"[{tag}] Expected Legs 25.0 sets = Optimal: {comp_mv['legs']}"
            )
            assert comp_mv["shoulders"]["plannedFractionalSets"] == 18.5 and comp_mv["shoulders"]["plannedZone"] == "optimal", (
                f"[{tag}] Expected Shoulders 18.5 sets = Optimal: {comp_mv['shoulders']}"
            )
            assert comp_mv["core"]["plannedFractionalSets"] == 6.0 and comp_mv["core"]["plannedZone"] == "optimal", (
                f"[{tag}] Expected Core 6.0 sets = Optimal: {comp_mv['core']}"
            )
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/composite-bands")
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=200)
            comp_txt = _collect_full_page_text(page, w, h, steps=6, delta=280)
            assert "25 sets" in comp_txt and "18.5 sets" in comp_txt and "6 sets" in comp_txt, (
                f"[{tag}] Missing composite volume figures in UI"
            )
            assert "High Volume" not in comp_txt, (
                f"[{tag}] Legs 25 / Shoulders 18.5 falsely flagged High Volume!"
            )

            # 8. VOLUME-NEUTRAL SWAP SUBGROUP PROPOSAL (#419) IN COACH AI INBOX -> APPROVE -> REVERT
            swap_snap = _build_saturated_macro_swap_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, swap_snap)
            sci_swap = H.agent_exec(page, "get_science_insights", {})["data"]
            swap_sugs = [s for s in sci_swap["subgroupSuggestions"] if s["subgroup"] == "calves"]
            assert len(swap_sugs) == 1 and swap_sugs[0]["actionType"] == "swap", (
                f"[{tag}] Expected volume-neutral swap suggestion for calves at 32/32 Legs ceiling: {sci_swap['subgroupSuggestions']}"
            )
            sw = swap_sugs[0]
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/swap-inbox")
            _scroll_top(page, w, h)
            sw_inbox_txt = H.page_semantics_text(page)
            assert "Calves — Swap to " in sw_inbox_txt, f"[{tag}] Missing Swap title in Coach AI Inbox: {sw_inbox_txt[:500]}"
            _tap_button(page, "Approve subgroup proposal Calves", w, h, max_scroll=6, scroll_up_first=True)
            time.sleep(0.45)

            # Verify macro total stayed <= 32 and swap applied cleanly
            sci_after_sw = H.agent_exec(page, "get_science_insights", {})["data"]
            legs_after_sw = {m["muscle"]: m for m in sci_after_sw["muscleVolumes"]}["legs"]
            assert legs_after_sw["plannedFractionalSets"] <= 32.0, (
                f"[{tag}] Volume-neutral swap exceeded Legs 32-set ceiling: {legs_after_sw}"
            )
            sw_day_ids = _routine_exercise_ids(page, "routine_swap_uat", "day_swap_1")
            assert sw["recommendedExerciseId"] in sw_day_ids and sw["replaceExerciseId"] not in sw_day_ids, (
                f"[{tag}] Swap did not replace {sw['replaceExerciseId']} with {sw['recommendedExerciseId']}: {sw_day_ids}"
            )
            sw_audit_id = H.get_persisted_snapshot(page)["agentAuditLog"][0]["id"]
            _scroll_until_visible(page, "Audit Log (", w, h, max_scroll=22, target_top_y=180)
            _tap_button(page, f"Revert agent action {sw_audit_id}", w, h, max_scroll=6)
            time.sleep(0.45)
            sw_reverted_ids = _routine_exercise_ids(page, "routine_swap_uat", "day_swap_1")
            assert sw["replaceExerciseId"] in sw_reverted_ids and sw["recommendedExerciseId"] not in sw_reverted_ids, (
                f"[{tag}] Reverting swap did not restore {sw['replaceExerciseId']}: {sw_reverted_ids}"
            )

            # 9. Single-crunch-day template check (only Day A has Cable Crunch -> exact 2d + 0×½ = 2 sets, Under-dosed)
            snap_1day = _build_full_body_snapshot(base_snap, dark=dark, single_crunch_day=True)
            _save_snapshot_and_reload(page, snap_1day)
            sci_1d = H.agent_exec(page, "get_science_insights", {})["data"]
            core_1d = {m["muscle"]: m for m in sci_1d["muscleVolumes"]}["core"]
            assert core_1d["plannedDirectSets"] == 2.0 and core_1d["plannedSynergistSets"] == 0.0
            assert core_1d["plannedZone"] == "belowMed" and core_1d["plannedZoneLabel"] == "Under-dosed", (
                f"[{tag}] Single-crunch-day Core 2 sets expected Under-dosed, got {core_1d}"
            )
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/1day")
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=200)
            txt_1d = _collect_full_page_text(page, w, h, steps=6, delta=280)
            assert "2d + 0×½" in txt_1d and "9×½" not in txt_1d and "Under-dosed" in txt_1d

            H.assert_no_horizontal_overflow(page, w, tag)
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-CAT-02: Auto Balance / Manual Subgroup Priority Bias Console & Batch Revert
# =============================================================================
def test_uat_cat_02_rpg_subgroup_bias_console_and_revert(browser, base_url: str):
    print("\n=== UAT-CAT-02: Auto Balance / Manual Subgroup Priority Bias Console, Persistence & Batch Revert ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-02-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_full_body_snapshot(base_snap, dark=dark)
            _save_snapshot_and_reload(page, snap)

            _tap_bottom_tab(page, "Coach", w, h, tag)
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=210)

            # 1. Open _SubgroupBiasSheet via Bias header pill
            _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
            time.sleep(0.45)

            sheet_txt = H.page_semantics_text(page)
            _assert_clean_copy(sheet_txt, f"{tag}/bias-sheet")
            assert "Subgroup Priority Bias" in sheet_txt, f"[{tag}] Missing _SubgroupBiasSheet title"
            assert "Auto Balance" in sheet_txt and "Manual" in sheet_txt, (
                f"[{tag}] Missing Auto Balance / Manual toggle"
            )
            assert "2.00× pool" in sheet_txt or "3.00× pool" in sheet_txt, (
                f"[{tag}] Missing Auto Balance pool readout in sheet"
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

            bal_txt = H.page_semantics_text(page)
            _assert_clean_copy(bal_txt, f"{tag}/bias-rebalanced")
            assert "1.20×" in bal_txt, f"[{tag}] Expected Side Delts to reach 1.20× after 2x +0.10 taps"
            assert "0.90×" in bal_txt, f"[{tag}] Expected sibling delts to rebalance live to 0.90×!"
            assert "3.00× pool" in bal_txt, f"[{tag}] Expected exact '3.00× pool' conservation in Auto Balance mode!"

            # 3. Verify Manual toggle switches macro header readout to 'Manual' (NOT 'Free') and back cleanly
            _tap_button(page, "Manual mode", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)
            manual_txt = H.page_semantics_text(page)
            _assert_clean_copy(manual_txt, f"{tag}/manual-mode")
            assert "Manual" in manual_txt, f"[{tag}] Expected 'Manual' pool readout in Manual mode"
            assert re.search(r"\bFree\b", manual_txt) is None, (
                f"[{tag}] Found stale 'Free' readout in Manual mode!"
            )
            _tap_button(page, "Auto Balance mode", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.25)
            assert "3.00× pool" in H.page_semantics_text(page), (
                f"[{tag}] Expected '3.00× pool' restored when switching back to Auto Balance mode"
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
            _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=210)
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
# UAT-CAT-03: Library 77 Exercises + Science Catalog Fixes + Fuzzy Search + Form Guides
# =============================================================================
def test_uat_cat_03_library_77_exercises_fuzzy_search_and_details(browser, base_url: str):
    print("\n=== UAT-CAT-03: Library 77 Exercises, Catalog Fixes, Fuzzy Search & Form Guides ===")
    for dark, w, h in [(False, 390, 844), (True, 360, 800)]:
        tag = f"UAT-CAT-03-{'dark' if dark else 'light'}-{w}x{h}"
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _assert_theme_rgb(page, dark, tag)

            # 1. Verify catalog size = 77 via list_exercises, 14 new IDs, and #423 taxonomy/bodyweight fixes
            ex_res = H.agent_exec(page, "list_exercises", {})
            assert ex_res.get("ok") is True, f"[{tag}] list_exercises failed: {ex_res}"
            exercises = ex_res["data"]["exercises"]
            by_id = {e["id"]: e for e in exercises}
            assert len(exercises) == 77, f"[{tag}] Expected 77 exercises, got {len(exercises)}"
            assert len(by_id) == 77, f"[{tag}] Duplicate exercise IDs found!"
            for new_id in NEW_14_EXERCISE_IDS:
                assert new_id in by_id, f"[{tag}] Missing new exercise ID '{new_id}'"
            assert by_id["ex_db_shrug"]["primaryMuscle"] == "back", (
                f"[{tag}] Expected ex_db_shrug.primaryMuscle == 'back' (#423): {by_id['ex_db_shrug']}"
            )
            assert by_id["ex_back_extension"]["isBodyweight"] is True, (
                f"[{tag}] Expected ex_back_extension.isBodyweight == True (#423): {by_id['ex_back_extension']}"
            )

            # 2. Navigate to Library tab & verify '77 exercises' counter
            _tap_bottom_tab(page, "Library", w, h, tag)
            time.sleep(0.35)
            lib_txt = H.page_semantics_text(page)
            _assert_clean_copy(lib_txt, f"{tag}/library")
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
                assert "Open in YouTube" in sheet_txt, (
                    f"[{tag}] Missing 'Open in YouTube' action on '{expected_name}' Form Guide"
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
    print("\n=== UAT-CAT-04: Bombadil Autonomous Exploration (Direct Inbox + Subgroups + Bias + Library) ===")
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
                _assert_clean_copy(txt, f"{tag}/{step_label}")
                assert "9×½" not in txt, f"[{tag}/{step_label}] Found bogus 9×½ Core synergist in UI!"
                assert "Queue in Inbox" not in txt, f"[{tag}/{step_label}] Found removed Queue in Inbox UI!"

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
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=200)
                    try:
                        _tap_macro_row(page, rng.choice(macros), w, h)
                    except AssertionError:
                        pass
                elif act == "coach_toggle_mode":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=200)
                    try:
                        _tap_button(page, rng.choice(["Show Planned (", "Show Last 7d ("]), w, h, max_scroll=3)
                    except AssertionError:
                        pass
                elif act == "coach_bias_cycle":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=200)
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

                # 1. Coach AI Inbox: direct Subgroup Focus proposals at top (uppercase AI, Approve/Reject/Ignore, unread dot)
                _tap_bottom_tab(page, "Coach", w, h, f"preview-{theme}-{vp}/inbox")
                _scroll_top(page, w, h)
                time.sleep(0.35)
                p1 = out_dir / f"01_coach_inbox_subgroup_proposals_{theme}_{vp}.png"
                page.screenshot(path=str(p1))
                captured.append(p1)

                # 2. Tap Approve on first subgroup proposal -> scroll to bottom Audit Log showing Applied entry + 1-tap Revert Change
                first_prop = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"][0]
                _tap_button(page, f"Approve subgroup proposal {first_prop['subgroupLabel']}", w, h, max_scroll=6, scroll_up_first=True)
                time.sleep(0.45)
                _scroll_bottom(page, w, h)
                # Let the confirmation SnackBar auto-dismiss so Audit Log + Revert Change button are 100% unobstructed
                time.sleep(4.2)
                p2 = out_dir / f"02_coach_audit_log_revert_{theme}_{vp}.png"
                page.screenshot(path=str(p2))
                captured.append(p2)

                # Revert change cleanly so routine returns to baseline before capturing Fractional Volume
                applied_id = H.get_persisted_snapshot(page)["agentAuditLog"][0]["id"]
                _tap_button(page, f"Revert agent action {applied_id}", w, h, max_scroll=6)
                time.sleep(0.4)

                # 3. Clean Weekly Fractional Volume card (NO Queue in Inbox clutter, Core 4d + 0x1/2 Building, Pelland footer)
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=20, target_top_y=218 if h >= 840 else 206)
                time.sleep(0.35)
                p3 = out_dir / f"03_coach_fractional_volume_clean_{theme}_{vp}.png"
                page.screenshot(path=str(p3))
                captured.append(p3)

                # 4. Expanded Legs subgroups (5 rows incl. Adductors / Abductors tandem credit & Building pill contrast)
                _tap_macro_row(page, "Legs", w, h)
                time.sleep(0.3)
                _scroll_until_visible(page, "Legs", w, h, max_scroll=10, target_top_y=168, scroll_top_first=False)
                time.sleep(0.35)
                p4 = out_dir / f"04_coach_subgroups_legs_tandem_{theme}_{vp}.png"
                page.screenshot(path=str(p4))
                captured.append(p4)

                # 5. _SubgroupBiasSheet open in Auto Balance / Manual mode (zero RPG text) with Side Delts 1.20x / siblings 0.90x
                _tap_macro_row(page, "Legs", w, h)
                time.sleep(0.2)
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=16, target_top_y=215)
                _tap_button(page, "Subgroup priority bias", w, h, max_scroll=4)
                time.sleep(0.45)
                _scroll_sheet_until_visible(page, "Shoulders", w, h, target_top_y=270 if h >= 840 else 255)
                _tap_button(page, "Increase Side Delts bias", w, h, max_scroll=10, allow_bottom_sheet=True, sheet_scroll=True)
                _tap_button(page, "Increase Side Delts bias", w, h, max_scroll=4, allow_bottom_sheet=True, sheet_scroll=True)
                time.sleep(0.35)
                p5 = out_dir / f"05_coach_bias_sheet_auto_balance_{theme}_{vp}.png"
                page.screenshot(path=str(p5))
                captured.append(p5)
                _tap_button(page, "Reset", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.2)
                _tap_button(page, "Save", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.35)

                # 6. Mark all read -> All caught up Inbox Zero state (persisted across page.reload(), bottom-nav dot cleared!)
                _scroll_top(page, w, h)
                _tap_button(page, "Mark all read", w, h, max_scroll=4, scroll_up_first=True)
                time.sleep(0.45)
                _reload_page(page)
                _tap_bottom_tab(page, "Coach", w, h, f"preview-{theme}-{vp}/inbox-zero")
                _scroll_top(page, w, h)
                time.sleep(0.35)
                p6 = out_dir / f"06_coach_inbox_all_caught_up_{theme}_{vp}.png"
                page.screenshot(path=str(p6))
                captured.append(p6)

                # 7. Library: Bayesian Cable Curl Form Guide with updated Jeff Nippard YouTube video thumbnail
                _tap_bottom_tab(page, "Library", w, h, f"preview-{theme}-{vp}/library")
                time.sleep(0.35)
                _set_library_search(page, "bayesian")
                time.sleep(0.35)
                _tap_text_node(page, "Bayesian Cable Curl", w, h, max_scroll=3)
                time.sleep(0.6)
                p7 = out_dir / f"07_library_jeff_nippard_detail_{theme}_{vp}.png"
                page.screenshot(path=str(p7))
                captured.append(p7)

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

        # Light Mode: Coach AI Inbox direct subgroup proposals -> Approve -> Audit Log -> Revert Change
        _tap_bottom_tab(page, "Coach", 390, 844, "vid/coach-light")
        _scroll_top(page, 390, 844)
        time.sleep(1.0)

        first_prop = H.agent_exec(page, "get_full_snapshot", {})["data"]["pendingSubgroupProposals"][0]
        _tap_button(page, f"Approve subgroup proposal {first_prop['subgroupLabel']}", 390, 844, max_scroll=6, scroll_up_first=True)
        time.sleep(0.9)
        _scroll_bottom(page, 390, 844)
        time.sleep(1.2)
        applied_id = H.get_persisted_snapshot(page)["agentAuditLog"][0]["id"]
        _tap_button(page, f"Revert agent action {applied_id}", 390, 844, max_scroll=6)
        time.sleep(0.9)

        # Clean Weekly Fractional Volume -> expand Legs -> open Auto Balance Bias sheet
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=20, target_top_y=218)
        time.sleep(0.8)
        _tap_macro_row(page, "Legs", 390, 844)
        time.sleep(0.8)
        _tap_macro_row(page, "Legs", 390, 844)
        time.sleep(0.3)
        _tap_button(page, "Subgroup priority bias", 390, 844, max_scroll=4)
        time.sleep(0.7)
        _scroll_sheet_until_visible(page, "Shoulders", 390, 844, target_top_y=270)
        _tap_button(page, "Increase Side Delts bias", 390, 844, max_scroll=10, allow_bottom_sheet=True, sheet_scroll=True)
        time.sleep(0.45)
        _tap_button(page, "Manual mode", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.5)
        _tap_button(page, "Auto Balance mode", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.45)
        _tap_button(page, "Reset", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.25)
        _tap_button(page, "Save", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.5)

        # Mark all read -> All caught up (Inbox Zero) + reload persistence check
        _scroll_top(page, 390, 844)
        time.sleep(0.5)
        _tap_button(page, "Mark all read", 390, 844, max_scroll=4, scroll_up_first=True)
        time.sleep(0.9)

        # Dark Mode: restore proposals to showcase Dark Mode Inbox + Fractional Volume + Jeff Nippard Library Form Guide
        dark_snap = _build_full_body_snapshot(base_snap, dark=True)
        _save_snapshot_and_reload(page, dark_snap)
        _tap_bottom_tab(page, "Coach", 390, 844, "vid/coach-dark")
        _scroll_top(page, 390, 844)
        time.sleep(1.0)
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=20, target_top_y=218)
        time.sleep(0.8)
        _tap_macro_row(page, "Legs", 390, 844)
        time.sleep(0.8)

        _tap_bottom_tab(page, "Library", 390, 844, "vid/library-dark")
        time.sleep(0.6)
        _set_library_search(page, "bayesian")
        time.sleep(0.6)
        _tap_text_node(page, "Bayesian Cable Curl", 390, 844, max_scroll=3)
        time.sleep(1.2)
        _tap_button(page, "Close form video", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.4)

        H.assert_no_runtime_errors(errs, "preview-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    dest_video = out_dir / "inbox_subgroups_walkthrough.webm"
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
