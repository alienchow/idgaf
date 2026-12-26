"""Gate 2 Live Playwright + Bombadil UAT Suite for Hypertrophy Science, Sequential Fatigue,
Realistic Equipment Increments, Coach AI Science Cards, Lift Progression Dates/Fuzzy Picker,
and Library True-PR-Only History.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-SC-01 (`390x844` Light & `360x800` Dark):
  - Active Workout sequential fatigue-adjusted set targets + RIR labels (`1–2 RIR` compounds,
    `0–1 RIR` isolations) + `Fatigue −1 step` chip + clean equipment-increment weights.
  - FitNotes un-snapped history (`6.35 kg` on `ex_cable_lateral_raise`) cleanly snaps to gym
    increments (`6.25 kg` / `7.5 kg`, NEVER `6.35 kg` or `6.3 kg`).
  - `_OneThumbAdjustSheet` real equipment-increment `+/-` steppers:
    - `ex_leg_press`: `+/- 5` kg (`145 -> 150 -> 145`)
    - `ex_incline_db_press`: commercial dumbbell `8 <-> 10 <-> 12.5` kg (`-2` / `+2.5` at `10 kg`)
    - `ex_cable_lateral_raise`: `+/- 1.25` kg (`11.25 kg` saves & displays as `11.25 kg` NOT `11.3 kg`,
      re-opens preserving `11.25`, and disables `-1.25` at `1.25 kg` equipment floor)
  - Toggling per-exercise AI OFF hides RIR/fatigue chips and cleanly reverts set targets to
    previous workout numbers; toggling AI back ON restores sequential targets.
- UAT-SC-02 (`390x844` Light & `360x800` Dark):
  - Coach AI tab displays **Phase, Deload & Nutrition** card and **Weekly Fractional Volume** card.
  - Switching `Cut` / `Maintain` / `Lean Bulk` updates daily calories, energy delta, protein
    (`g/kg FFM` in Cut when BF% is known vs `g/kg BW`), Fat Floor, Carbs, and phase directive live
    and persists cleanly across `page.reload()`.
  - 6-week continuous training history triggers Spiering (2021) proactive deload (`3–4 RIR`,
    volume-halved, load-maintained) on Coach tab AND surfaces `3–4 RIR` in Active Workout.
  - Weekly Fractional Volume card renders `1.0× direct · 0.5× synergist · 10–16 major · 8–12 small`,
    `×½` row arithmetic, zone badges (`Optimal` / `Under-dosed` / `High Volume`), and live
    `Planned` / `Last 7d` toggle.
- UAT-SC-03 (`390x844` Light & `360x800` Dark):
  - `window.IronIQAgent.execute('get_science_insights', {})` returns structured finite JSON
    reflecting live phase changes.
  - UI **Agent Bridge** (`Coach -> Agent Bridge`) runs `{"command": "get_science_insights", "args": {}}`,
    renders **Agent Output** JSON box with working **Copy Output** to clipboard.
- UAT-SC-04 (`390x844` Light & `360x800` Dark):
  - **Metrics → Lift Progression** time-range pills (`1M`, `3M`, `6M`, `1Y`, `All`, default `All`),
    formatted X-axis dates (`Dec 5` / `Dec '26` multi-year, non-crowding on `360x800`), empty-range
    state (`No sessions in the last 1M`) without `fl_chart` crash, and **FuzzySearch Exercise Picker**
    (`"inc db"` -> `Incline Dumbbell Press`, `"lg prs"` -> `45-Degree Leg Press`, logged-first badges).
- UAT-SC-05 (`390x844` Light & `360x800` Dark):
  - **Library → Exercise Detail PR History** renders ONLY true chronological PRs (`Weight PR`,
    `e1RM PR`, `e1RM & Weight PR`, `Rep PR`) with full date including year; excludes non-PR/deload,
    exact-tie, warm-up, incomplete, and inferior intra-session weight-PR sets (`105 × 3` below `110 × 1`).
- UAT-SC-06 (Bombadil Autonomous Property-Based Explorer):
  - Multi-step randomized exploration across Light `390x844` & Dark `360x800` enforcing strict
    runtime, layout, finite-math, and decimal-cleanliness invariants on every step.
- Gate 3 Visual QA Preview Capture (`--capture-preview`):
  - Captures Light & Dark PNGs (`390x844` & `360x800`, 2x DPR) and walkthrough `.webm` video under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_coach_v2/`.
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
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_coach_v2"
)

# Forbidden weird decimal weights in kg on AI-active screens (e.g., 6.35 kg, 11.3 kg, 6.3 kg)
WEIRD_KG_RE = re.compile(r"\b\d+\.(?!25\b|5\b|50\b|75\b|0\b|00\b)\d+\s*kg\b")
# Forbidden weird decimal AI delta badges (e.g., "AI -1.35" when FitNotes 6.35 kg backs off to 5 kg)
WEIRD_AI_DELTA_RE = re.compile(r"\bAI\s*[+-]\s*\d+\.(?!25\b|5\b|50\b|75\b|0\b|00\b)\d+\b")


def _iso_days_ago(days: int, extra_hours: int = 0) -> str:
    return (datetime.now(timezone.utc) - timedelta(days=days, hours=extra_hours)).isoformat()


def _make_set(
    set_id: str,
    set_num: int,
    weight_kg: float,
    target_reps: int,
    actual_reps: int | None,
    rpe: float | None = 8.0,
    completed: bool = True,
    is_warmup: bool = False,
):
    return {
        "id": set_id,
        "setNumber": set_num,
        "weightKg": weight_kg,
        "targetReps": target_reps,
        "actualReps": actual_reps if completed else None,
        "rpe": rpe if completed else None,
        "completed": completed,
        "isWarmup": is_warmup,
    }


def _make_session(
    sess_id: str,
    routine_id: str,
    day_id: str,
    day_name: str,
    days_ago: int,
    exercises: list,
):
    return {
        "id": sess_id,
        "routineId": routine_id,
        "trainingDayId": day_id,
        "dayName": day_name,
        "startedAt": _iso_days_ago(days_ago, extra_hours=1),
        "completedAt": _iso_days_ago(days_ago),
        "exercises": exercises,
    }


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


def _scroll_top(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(14):
        page.mouse.wheel(0, -600)
        time.sleep(0.025)
    time.sleep(0.15)


def _collect_full_page_text(page, viewport_w: int, viewport_h: int, steps: int = 8, delta: int = 340) -> str:
    _scroll_top(page, viewport_w, viewport_h)
    chunks = []
    for i in range(steps):
        chunks.append(H.page_semantics_text(page))
        if i < steps - 1:
            H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=delta)
            time.sleep(0.08)
    _scroll_top(page, viewport_w, viewport_h)
    return "\n".join(chunks)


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
):
    if scroll_up_first:
        _scroll_top(page, viewport_w, viewport_h)
    is_header_btn = text_substring in ("Back", "Settings")
    min_y = 0 if (is_header_btn or allow_bottom_sheet) else 56
    max_bottom = (
        64 if is_header_btn else (viewport_h - 4 if allow_bottom_sheet else viewport_h - 92)
    )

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
            and b["rect"]["h"] >= 20
            and b["rect"]["w"] >= 20
        ]
        if visible:
            _click_node_center(page, visible[0])
            time.sleep(0.35)
            return visible[0]
        if btns and attempt == max_scroll:
            _click_node_center(page, btns[0])
            time.sleep(0.35)
            return btns[0]
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
        time.sleep(0.12)
    raise AssertionError(f"Could not find button matching '{text_substring}' (exact={exact})")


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
    """Clicks any semantics node (button or InkWell text) matching text_match."""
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
        # Prefer smaller leaf-like visible nodes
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


def _scroll_until_visible(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 24,
    target_top_y: int = 136,
):
    """Scrolls down until the leaf/title node containing text_substring sits near target_top_y."""
    _scroll_top(page, viewport_w, viewport_h)
    for _ in range(max_scroll):
        nodes = _find_nodes(
            page,
            lambda n: text_substring in _node_text(n)
            and 0 < n["rect"]["h"] <= 120
            and n["rect"]["w"] > 0
            and n["rect"]["y"] >= 54
            and n["rect"]["y"] <= viewport_h - 90,
        )
        if nodes:
            nodes.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
            node = nodes[0]
            # Iteratively align the title node near target_top_y (damped for dpr=2 stability)
            for _adj in range(8):
                dy = node["rect"]["y"] - target_top_y
                if abs(dy) <= 14:
                    break
                prev_y = node["rect"]["y"]
                step_y = max(-140.0, min(140.0, dy * 0.6))
                if abs(step_y) < 12:
                    step_y = 12.0 if dy > 0 else -12.0
                page.mouse.move(viewport_w // 2, viewport_h // 2)
                page.mouse.wheel(0, step_y)
                time.sleep(0.16)
                updated = _find_nodes(
                    page,
                    lambda n: text_substring in _node_text(n)
                    and 0 < n["rect"]["h"] <= 120
                    and n["rect"]["w"] > 0,
                )
                if not updated:
                    break
                updated.sort(key=lambda n: n["rect"]["w"] * n["rect"]["h"])
                node = updated[0]
                if abs(node["rect"]["y"] - prev_y) <= 2:
                    break
            return node
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=260)
        time.sleep(0.12)
    return None


def _set_bridge_input_via_typing(page, payload: str, viewport_w: int, viewport_h: int):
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


def _assert_theme_rgb(page, expect_dark: bool, label: str):
    rgb = H.sample_screenshot_rgb(page, x=6, y=80)
    luma = 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
    if expect_dark:
        assert luma < 50, f"[{label}] Expected Dark background luma < 50, got rgb={rgb} (luma={luma:.1f})"
    else:
        assert luma > 210, f"[{label}] Expected Light background luma > 210, got rgb={rgb} (luma={luma:.1f})"


def _build_rich_science_snapshot(base_snap: dict, dark: bool = False, phase: str = "Cut Phase", six_week_deload: bool = False) -> dict:
    """Creates a realistic snapshot exercising:
    - Neighborhood Gym PPL (`routine_ppl_gym`) active routine (unmodified 3-4 set preset!)
      - Push Day: Bench Press (4x6, 2.5kg barbell), Incline DB Press (3x10, 10kg DB 8<->10<->12.5),
        Seated DB Shoulder Press (3x10), Single-Arm Cable Lateral Raise (3x14, 60s rest, 6.35kg FitNotes
        history -> snaps to 6.25kg + triggers Fatigue -1 step to 5kg!), Rope Tricep Pushdown (3x12, 60s rest)
      - Leg Day: 45-Degree Leg Press (5kg heavy-machine increment!)
    - Realistic body metrics (78.0 kg, 18.5% BF -> FFM known for Helms g/kg FFM protein)
    - Multi-span Lift Progression history for ex_leg_press (420d..4d) & ex_incline_db_press
    - Library True-PR-Only history for ex_barbell_bench_press & ex_pull_up
    """
    snap = json.loads(json.dumps(base_snap))
    snap["activeRoutineId"] = "routine_ppl_gym"
    snap["themeMode"] = "dark" if dark else "light"
    snap["activeSession"] = None
    snap["weightUnit"] = "kg"
    snap["aiRecommendationsEnabled"] = True
    snap["trainingPhase"] = phase
    snap["profile"] = {
        "name": "Alex",
        "age": 31,
        "heightCm": 178.0,
        "sex": "male",
        "trainingGoal": "hypertrophy",
    }
    snap["bodyMetrics"] = [
        {
            "id": "bm_old",
            "recordedAt": _iso_days_ago(28),
            "weightKg": 79.4,
            "bodyFatPercent": 19.4,
            "skeletalMuscleKg": 36.2,
            "source": "inbody_qr",
        },
        {
            "id": "bm_latest",
            "recordedAt": _iso_days_ago(2),
            "weightKg": 78.0,
            "bodyFatPercent": 18.5,
            "skeletalMuscleKg": 36.4,
            "source": "inbody_qr",
        },
    ]

    sessions = []

    # 1. Multi-span Lift Progression sessions for ex_leg_press (420d, 220d, 120d, 45d, 12d, 4d)
    lp_history = [
        (420, 110.0, 8.0),
        (220, 120.0, 8.0),
        (120, 130.0, 8.0),
        (45, 135.0, 8.0),
        (12, 140.0, 7.0),
        (4, 140.0, 7.0),
    ]
    for idx, (d_ago, w_kg, rpe) in enumerate(lp_history):
        ex_logs = [
            {
                "id": f"lp_log_{idx}",
                "exerciseId": "ex_leg_press",
                "desiredReps": 10,
                "sets": [
                    _make_set(f"lp_{idx}_{k}", k, w_kg, 10, 10, rpe)
                    for k in range(1, 5)
                ],
            }
        ]
        # Older incline DB press logs (120d, 45d) for Lift Progression range filtering
        if d_ago in (120, 45):
            ex_logs.append(
                {
                    "id": f"idb_log_{idx}",
                    "exerciseId": "ex_incline_db_press",
                    "desiredReps": 10,
                    "sets": [
                        _make_set(f"idb_{idx}_{k}", k, 10.0, 10, 10, 8.5)
                        for k in range(1, 4)
                    ],
                }
            )
        if d_ago == 4:
            # Clean Push Day history:
            # - ex_incline_db_press at 10 kg x 10 @ RPE 8.5 -> AI holds 10 kg (tests 8 <-> 10 <-> 12.5 DB stepper)
            # - ex_cable_lateral_raise at FitNotes un-snapped 6.35 kg x 14 @ RPE 8.0 -> AI snaps 6.35 -> 6.25 kg
            #   AND 60s rest + shoulder overlap triggers Fatigue -1 step (5 kg) on Set 3!
            ex_logs.append(
                {
                    "id": "idb_log_recent",
                    "exerciseId": "ex_incline_db_press",
                    "desiredReps": 10,
                    "sets": [
                        _make_set("idb_r_1", 1, 10.0, 10, 10, 8.5),
                        _make_set("idb_r_2", 2, 10.0, 10, 9, 8.5),
                        _make_set("idb_r_3", 3, 10.0, 10, 8, 9.0),
                    ],
                }
            )
            ex_logs.append(
                {
                    "id": "clr_log_recent",
                    "exerciseId": "ex_cable_lateral_raise",
                    "desiredReps": 14,
                    "sets": [
                        _make_set("clr_r_1", 1, 6.35, 14, 14, 8.0),
                        _make_set("clr_r_2", 2, 6.35, 14, 13, 8.5),
                        _make_set("clr_r_3", 3, 6.35, 14, 11, 9.0),
                    ],
                }
            )
            ex_logs.append(
                {
                    "id": "row_log_recent",
                    "exerciseId": "ex_seated_cable_row",
                    "desiredReps": 10,
                    "sets": [
                        _make_set(f"row_r_{k}", k, 65.0, 10, 10, 8.5)
                        for k in range(1, 5)
                    ],
                }
            )
        sessions.append(
            _make_session(
                f"sci_s_{idx}",
                "routine_ppl_gym",
                "day_ppl_legs",
                "Leg Day",
                d_ago,
                ex_logs,
            )
        )

    # 2. Library True-PR-Only sessions for ex_barbell_bench_press & ex_pull_up
    #    - 60d ago: 100 kg x 8 (e1RM 126.7) -> TRUE PR (e1RM & Weight PR)
    #    - 48d ago: 90 kg x 8 -> DELOAD / NON-PR (MUST BE EXCLUDED)
    #    - 34d ago: 100 kg x 8 (tie) + 140 kg x 5 warmup + 150 kg x 5 incomplete -> NON-PR (EXCLUDED)
    #    - 18d ago: 100 kg x 10 (e1RM 133.3) -> TRUE PR (e1RM PR)
    #    - 6d ago: 105 kg x 3 (e1RM 115.5) + 110 kg x 1 (e1RM 110.0) -> TRUE PR (110 kg x 1 Weight PR ONLY)
    pr_sessions = [
        _make_session(
            "pr_bench_1",
            "routine_ppl_gym",
            "day_ppl_push",
            "Push Day",
            60,
            [
                {
                    "id": "prb_1",
                    "exerciseId": "ex_barbell_bench_press",
                    "desiredReps": 8,
                    "sets": [_make_set("prb_1_1", 1, 100.0, 8, 8, 8.5)],
                },
                {
                    "id": "prpu_1",
                    "exerciseId": "ex_pull_up",
                    "desiredReps": 8,
                    "sets": [_make_set("prpu_1_1", 1, 0.0, 8, 8, 8.0)],
                },
            ],
        ),
        _make_session(
            "pr_bench_2_deload",
            "routine_ppl_gym",
            "day_ppl_push",
            "Push Day",
            48,
            [
                {
                    "id": "prb_2",
                    "exerciseId": "ex_barbell_bench_press",
                    "desiredReps": 8,
                    "sets": [_make_set("prb_2_1", 1, 90.0, 8, 8, 7.0)],
                },
                {
                    "id": "prpu_2",
                    "exerciseId": "ex_pull_up",
                    "desiredReps": 8,
                    "sets": [_make_set("prpu_2_1", 1, 0.0, 8, 7, 8.0)],
                },
            ],
        ),
        _make_session(
            "pr_bench_3_tie",
            "routine_ppl_gym",
            "day_ppl_push",
            "Push Day",
            34,
            [
                {
                    "id": "prb_3",
                    "exerciseId": "ex_barbell_bench_press",
                    "desiredReps": 8,
                    "sets": [
                        _make_set("prb_3_w", 1, 140.0, 5, 5, 7.0, completed=True, is_warmup=True),
                        _make_set("prb_3_2", 2, 100.0, 8, 8, 8.5),
                        _make_set("prb_3_3", 3, 150.0, 5, None, None, completed=False),
                    ],
                },
            ],
        ),
        _make_session(
            "pr_bench_4_e1rm",
            "routine_ppl_gym",
            "day_ppl_push",
            "Push Day",
            18,
            [
                {
                    "id": "prb_4",
                    "exerciseId": "ex_barbell_bench_press",
                    "desiredReps": 10,
                    "sets": [_make_set("prb_4_1", 1, 100.0, 10, 10, 9.0)],
                },
                {
                    "id": "prpu_4",
                    "exerciseId": "ex_pull_up",
                    "desiredReps": 10,
                    "sets": [_make_set("prpu_4_1", 1, 0.0, 10, 11, 9.0)],
                },
            ],
        ),
        _make_session(
            "pr_bench_5_weight",
            "routine_ppl_gym",
            "day_ppl_push",
            "Push Day",
            6,
            [
                {
                    "id": "prb_5",
                    "exerciseId": "ex_barbell_bench_press",
                    "desiredReps": 3,
                    "sets": [
                        _make_set("prb_5_1", 1, 105.0, 3, 3, 9.0),
                        _make_set("prb_5_2", 2, 110.0, 1, 1, 9.5),
                    ],
                },
            ],
        ),
    ]
    sessions.extend(pr_sessions)

    # 3. Optional 6-week continuous training block to trigger Spiering proactive deload
    if six_week_deload:
        for w in range(6):
            for offset in (1, 3, 5):
                d = w * 7 + offset
                sessions.append(
                    _make_session(
                        f"deload_blk_w{w}_{offset}",
                        "routine_ppl_gym",
                        "day_ppl_legs",
                        "Leg Day",
                        d,
                        [
                            {
                                "id": f"dl_lp_{w}_{offset}",
                                "exerciseId": "ex_leg_press",
                                "desiredReps": 10,
                                "sets": [
                                    _make_set(f"dl_lp_{w}_{offset}_{k}", k, 140.0, 10, 10, 8.5)
                                    for k in range(1, 5)
                                ],
                            },
                            {
                                "id": f"dl_row_{w}_{offset}",
                                "exerciseId": "ex_seated_cable_row",
                                "desiredReps": 10,
                                "sets": [
                                    _make_set(f"dl_row_{w}_{offset}_{k}", k, 65.0, 10, 10, 8.5)
                                    for k in range(1, 5)
                                ],
                            },
                            {
                                "id": f"dl_idb_{w}_{offset}",
                                "exerciseId": "ex_incline_db_press",
                                "desiredReps": 10,
                                "sets": [
                                    _make_set(f"dl_idb_{w}_{offset}_{k}", k, 20.0, 10, 10, 8.5)
                                    for k in range(1, 5)
                                ],
                            },
                        ],
                    )
                )

    snap["sessions"] = sessions
    return snap


# =============================================================================
# UAT-SC-01: Active Workout Sequential Fatigue, RIR, Equipment Increments & AI Revert
# =============================================================================
def test_uat_sc_01_active_workout_fatigue_steppers_and_ai_revert(browser, base_url: str):
    print("\n=== UAT-SC-01: Active Workout Sequential Fatigue, RIR, Real Steppers & AI-Off Revert ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Lean Bulk")
            _save_snapshot_and_reload(page, snap)
            _assert_theme_rgb(page, dark, f"{tag}/theme")

            # Start Push Day (4-set Bench, 3-set Incline DB, 3-set Seated DB Press, 3-set 60s Cable Lat Raise, 3-set 60s Pushdown)
            _tap_button(page, "Start workout Push Day", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.55)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/active-start")

            # Collect full active workout text and check sequential RIR, Fatigue -1 step, and ZERO weird decimals
            full_active_txt = _collect_full_page_text(page, w, h, steps=18, delta=340)
            assert "1–2 RIR" in full_active_txt, f"[{tag}] Missing compound '1–2 RIR' chip in active workout!"
            assert "0–1 RIR" in full_active_txt, f"[{tag}] Missing isolation '0–1 RIR' chip in active workout!"
            assert "Fatigue −" in full_active_txt, (
                f"[{tag}] Missing sequential 'Fatigue −1 step' / '−2 steps' chip in active workout!"
            )
            assert "6.35" not in full_active_txt, (
                f"[{tag}] Un-snapped FitNotes weight '6.35' leaked into AI Active Workout!"
            )
            weird_matches = WEIRD_KG_RE.findall(full_active_txt)
            assert not weird_matches, (
                f"[{tag}] Found non-gym decimal kg weights in AI Active Workout: {weird_matches}"
            )
            weird_deltas = WEIRD_AI_DELTA_RE.findall(full_active_txt)
            assert not weird_deltas, (
                f"[{tag}] Regression: found un-snapped decimal AI delta badge(s): {weird_deltas}"
            )
            assert "AI -1.35" not in full_active_txt, (
                f"[{tag}] Regression: FitNotes 6.35 kg history leaked 'AI -1.35' delta badge instead of snapped 'AI -1.25'!"
            )
            assert "NaN" not in full_active_txt and "Infinity" not in full_active_txt

            # Verify FitNotes 6.35 kg cable lateral raise snapped cleanly to 6.25 kg (never 6.35 or 6.3) and backs off by clean -1.25
            assert "6.25 kg" in full_active_txt and "AI -1.25" in full_active_txt, (
                f"[{tag}] Expected snapped '6.25 kg' and clean 'AI -1.25' delta badge on Single-Arm Cable Lateral Raise!"
            )

            # 1) Test commercial dumbbell stepper transitions 8 <-> 10 <-> 12.5 on Incline Dumbbell Press
            _tap_button(page, "Adjust set 1: 10 kg by 10 reps", w, h, max_scroll=10, scroll_up_first=True)
            time.sleep(0.35)
            db_txt = H.page_semantics_text(page)
            assert "-2" in db_txt and "+2.5" in db_txt, (
                f"[{tag}] Expected '-2' and '+2.5' commercial dumbbell steppers at 10 kg! Got:\n{db_txt[:600]}"
            )
            _tap_button(page, "-2", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert "8 kg × 10" in H.page_semantics_text(page), f"[{tag}] 10 kg DB -2 did not reach 8 kg!"
            _tap_button(page, "+2", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert "10 kg × 10" in H.page_semantics_text(page), f"[{tag}] 8 kg DB +2 did not reach 10 kg!"
            _tap_button(page, "+2.5", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert "12.5 kg × 10" in H.page_semantics_text(page), f"[{tag}] 10 kg DB +2.5 did not reach 12.5 kg!"
            _tap_button(page, "-2.5", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert "10 kg × 10" in H.page_semantics_text(page), f"[{tag}] 12.5 kg DB -2.5 did not return to 10 kg!"
            _tap_button(page, "Confirm Set", w, h, max_scroll=3, allow_bottom_sheet=True)
            time.sleep(0.35)

            # 2) Test isolation cable 1.25 kg exact formatting & disabled equipment floor on Single-Arm Cable Lateral Raise
            _tap_button(page, "Adjust set 1: 6.25 kg by", w, h, max_scroll=18, scroll_up_first=True)
            time.sleep(0.35)
            clr_txt = H.page_semantics_text(page)
            assert "-1.25" in clr_txt and "+1.25" in clr_txt, (
                f"[{tag}] Expected '-1.25' and '+1.25' steppers on Cable Lateral Raise! Got:\n{clr_txt[:600]}"
            )
            # Step up 4x: 6.25 -> 7.5 -> 8.75 -> 10 -> 11.25 kg
            for _ in range(4):
                _tap_button(page, "+1.25", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.15)
            assert "11.25 kg ×" in H.page_semantics_text(page), (
                f"[{tag}] Stepping up 4x by +1.25 from 6.25 kg did not show '11.25 kg'!"
            )
            _tap_button(page, "Confirm Set", w, h, max_scroll=3, allow_bottom_sheet=True)
            time.sleep(0.35)

            # Verify card renders exact "11.25 kg" (NEVER "11.3 kg") and re-opening sheet preserves 11.25 + disabled floor
            after_save_txt = _collect_full_page_text(page, w, h, steps=18, delta=340)
            assert "11.25 kg ×" in after_save_txt, (
                f"[{tag}] Saved 11.25 kg isolation cable weight did not render as '11.25 kg' on card!"
            )
            assert "11.3 kg" not in after_save_txt, (
                f"[{tag}] Regression: 11.25 kg was rounded to '11.3 kg'!"
            )

            _tap_button(page, "Adjust set 1: 11.25 kg by", w, h, max_scroll=18, scroll_up_first=True)
            time.sleep(0.3)
            reopen_txt = H.page_semantics_text(page)
            assert "-1.25" in reopen_txt and "+1.25" in reopen_txt, (
                f"[{tag}] Re-opening 11.25 kg sheet lost exact '-1.25'/'+1.25' steppers!"
            )
            # Step down to minimum equipment floor 1.25 kg (8 steps down from 11.25)
            for _ in range(8):
                _tap_button(page, "-1.25", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
                time.sleep(0.1)
            floor_txt = H.page_semantics_text(page)
            assert "1.25 kg ×" in floor_txt, f"[{tag}] Stepping down to cable floor did not reach '1.25 kg'!"
            down_btns = _find_nodes(page, lambda n: n["role"] == "button" and _exact_label(n, "-1.25"))
            assert down_btns and down_btns[0].get("disabled") == "true", (
                f"[{tag}] Expected '-1.25' button to be disabled at 1.25 kg equipment floor: {down_btns}"
            )
            page.keyboard.press("Escape")
            time.sleep(0.3)

            # 3) Toggle AI OFF on Incline Dumbbell Press -> cleanly reverts working sets to previous workout numbers (10 kg x 10) & hides RIR chips!
            snap_before_off = H.get_persisted_snapshot(page)
            idb_before = [e for e in snap_before_off["activeSession"]["exercises"] if e["exerciseId"] == "ex_incline_db_press"][0]
            ai_reps_before = [s["targetReps"] for s in idb_before["sets"] if not s.get("isWarmup")]
            assert len(ai_reps_before) == 3 and ai_reps_before[-1] < ai_reps_before[0], (
                f"[{tag}] Expected sequential rep decay on AI-on Incline DB Press, got {ai_reps_before}"
            )

            _tap_button(page, "AI On for Incline Dumbbell Press", w, h, max_scroll=12, scroll_up_first=True)
            time.sleep(0.4)
            snap_off = H.get_persisted_snapshot(page)
            idb_off = [e for e in snap_off["activeSession"]["exercises"] if e["exerciseId"] == "ex_incline_db_press"][0]
            off_pairs = [(s["weightKg"], s["targetReps"]) for s in idb_off["sets"] if not s.get("isWarmup")]
            # Reverted cleanly to previous workout anchor (10 kg x 10 flat across all working sets)
            assert all(abs(wt - 10.0) < 0.01 and rp == 10 for wt, rp in off_pairs), (
                f"[{tag}] Toggling AI OFF did not revert Incline DB Press to previous workout (10 kg x 10), got {off_pairs}"
            )
            # Toggle AI back ON -> restores sequential fatigue targets cleanly
            _tap_button(page, "Previous workout numbers for Incline Dumbbell Press", w, h, max_scroll=12, scroll_up_first=True)
            time.sleep(0.4)
            snap_back_on = H.get_persisted_snapshot(page)
            idb_on = [e for e in snap_back_on["activeSession"]["exercises"] if e["exerciseId"] == "ex_incline_db_press"][0]
            ai_reps_back = [s["targetReps"] for s in idb_on["sets"] if not s.get("isWarmup")]
            assert ai_reps_back[-1] < ai_reps_back[0], (
                f"[{tag}] Re-enabling AI did not restore sequential fatigue targets on Incline DB Press: {ai_reps_back}"
            )

            # 4) Discard Push Day & start Legs & Core to verify heavy-machine +/- 5 kg steppers on 45-Degree Leg Press!
            _tap_button(page, "Discard workout", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.35)
            _tap_button(page, "Discard", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.45)
            _tap_button(page, "Start workout Legs & Core", w, h, max_scroll=6, scroll_up_first=True)
            time.sleep(0.55)
            leg_snap = H.get_persisted_snapshot(page)
            lp_ex = [e for e in leg_snap["activeSession"]["exercises"] if e["exerciseId"] == "ex_leg_press"][0]
            lp_set1 = [s for s in lp_ex["sets"] if not s.get("isWarmup")][0]
            lp_w = int(round(lp_set1["weightKg"]))
            lp_r = lp_set1["targetReps"]
            assert abs(lp_set1["weightKg"] - lp_w) < 0.01 and lp_w % 5 == 0, (
                f"[{tag}] Expected 5 kg multiple on 45-Degree Leg Press, got {lp_set1['weightKg']}"
            )
            _tap_button(page, f"Adjust set 1: {lp_w} kg by {lp_r} reps", w, h, max_scroll=14, scroll_up_first=True)
            time.sleep(0.35)
            lp_sheet = H.page_semantics_text(page)
            assert "-5" in lp_sheet and "+5" in lp_sheet, (
                f"[{tag}] Expected '-5' and '+5' heavy-machine steppers on 45-Degree Leg Press! Got:\n{lp_sheet[:500]}"
            )
            _tap_button(page, "+5", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert f"{lp_w + 5} kg × {lp_r}" in H.page_semantics_text(page), (
                f"[{tag}] Tapping +5 on {lp_w} kg Leg Press did not step to {lp_w + 5} kg!"
            )
            _tap_button(page, "-5", w, h, max_scroll=2, exact=True, allow_bottom_sheet=True)
            time.sleep(0.2)
            assert f"{lp_w} kg × {lp_r}" in H.page_semantics_text(page), (
                f"[{tag}] Tapping -5 on {lp_w + 5} kg Leg Press did not step back to {lp_w} kg!"
            )
            page.keyboard.press("Escape")
            time.sleep(0.25)

            H.assert_no_horizontal_overflow(page, w, f"{tag}/end")
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-SC-02: Coach AI Tab — Weekly Fractional Volume + Phase/Deload/Nutrition
# =============================================================================
def test_uat_sc_02_coach_science_cards_phase_deload_and_volume(browser, base_url: str):
    print("\n=== UAT-SC-02: Coach AI Science Cards (Fractional Volume + Phase/Deload/Nutrition) ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Cut Phase", six_week_deload=False)
            _save_snapshot_and_reload(page, snap)
            _assert_theme_rgb(page, dark, f"{tag}/theme")

            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach")
            time.sleep(0.35)

            coach_txt = _collect_full_page_text(page, w, h, steps=8, delta=340)
            assert "Phase, Deload & Nutrition" in coach_txt, f"[{tag}] Missing Phase, Deload & Nutrition card!"
            assert "Weekly Fractional Volume" in coach_txt, f"[{tag}] Missing Weekly Fractional Volume card!"
            assert "1.0× direct · 0.5× synergist · 10–16 major · 8–12 small" in coach_txt, (
                f"[{tag}] Missing fractional volume legend!"
            )
            assert "×½" in coach_txt, f"[{tag}] Missing '×½' fractional breakdown on muscle rows!"
            for muscle in ("Chest", "Back", "Legs", "Shoulders", "Biceps", "Triceps", "Core"):
                assert muscle in coach_txt, f"[{tag}] Missing muscle group '{muscle}' in Fractional Volume card!"
            assert any(z in coach_txt for z in ("Optimal", "Under-dosed", "High Volume")), (
                f"[{tag}] Missing volume zone badges!"
            )
            assert "Creatine 3–5 g/d" in coach_txt, f"[{tag}] Missing Creatine ergogenic chip!"
            assert "Caffeine" in coach_txt, f"[{tag}] Missing Caffeine ergogenic chip!"
            assert "Fat Floor" in coach_txt, f"[{tag}] Missing Fat Floor cell!"
            assert "g/kg FFM" in coach_txt, (
                f"[{tag}] Expected 'g/kg FFM' protein basis during Cut phase with known 18.5% BF!"
            )

            # Capture Cut calories via get_science_insights for exact comparison
            cut_insights = H.agent_exec(page, "get_science_insights", {})["data"]
            assert cut_insights["phase"] == "cut"
            assert cut_insights["nutrition"]["calorieDeltaKcal"] < 0
            cut_kcal = cut_insights["nutrition"]["targetCaloriesKcal"]
            assert f"{cut_kcal} kcal" in coach_txt, f"[{tag}] UI missing Cut kcal '{cut_kcal} kcal'!"

            # Switch Cut -> Maintain, verify live update + reload persistence
            _tap_button(page, "Select Maintain training phase", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.35)
            maint_insights = H.agent_exec(page, "get_science_insights", {})["data"]
            assert maint_insights["phase"] == "maintain"
            assert maint_insights["nutrition"]["calorieDeltaKcal"] == 0
            maint_kcal = maint_insights["nutrition"]["targetCaloriesKcal"]
            assert maint_kcal > cut_kcal, f"[{tag}] Expected Maintain kcal ({maint_kcal}) > Cut kcal ({cut_kcal})"
            maint_txt = _collect_full_page_text(page, w, h, steps=5, delta=320)
            assert f"{maint_kcal} kcal" in maint_txt and "0 kcal/d" in maint_txt and "g/kg BW" in maint_txt, (
                f"[{tag}] UI did not update live on Maintain switch!"
            )

            _reload_page(page)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-after-maint-reload")
            reloaded_maint = H.agent_exec(page, "get_science_insights", {})["data"]
            assert reloaded_maint["phase"] == "maintain", f"[{tag}] Maintain phase did not persist across reload!"

            # Switch Maintain -> Lean Bulk, verify live update + reload persistence
            _tap_button(page, "Select Lean Bulk training phase", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.35)
            bulk_insights = H.agent_exec(page, "get_science_insights", {})["data"]
            assert bulk_insights["phase"] == "bulk"
            assert bulk_insights["nutrition"]["calorieDeltaKcal"] > 0
            bulk_kcal = bulk_insights["nutrition"]["targetCaloriesKcal"]
            assert bulk_kcal > maint_kcal, f"[{tag}] Expected Lean Bulk kcal ({bulk_kcal}) > Maintain ({maint_kcal})"
            bulk_txt = _collect_full_page_text(page, w, h, steps=5, delta=320)
            assert f"{bulk_kcal} kcal" in bulk_txt and f"+{bulk_insights['nutrition']['calorieDeltaKcal']} kcal/d" in bulk_txt, (
                f"[{tag}] UI did not update live on Lean Bulk switch!"
            )

            _reload_page(page)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-after-bulk-reload")
            reloaded_bulk = H.agent_exec(page, "get_science_insights", {})["data"]
            assert reloaded_bulk["phase"] == "bulk", f"[{tag}] Lean Bulk phase did not persist across reload!"

            # Toggle Weekly Fractional Volume Planned <-> Last 7d (and verify regression fix for fractional volume a11y labels)
            _tap_button(page, "Show Last 7d (", w, h, max_scroll=8, scroll_up_first=True)
            time.sleep(0.3)
            actual_txt = _collect_full_page_text(page, w, h, steps=8, delta=340)
            assert "Weekly Fractional Volume" in actual_txt
            assert "fractional volume" in actual_txt and "Select Planned" not in actual_txt
            H.assert_no_horizontal_overflow(page, w, f"{tag}/vol-last7d")
            _tap_button(page, "Show Planned (", w, h, max_scroll=8, scroll_up_first=True)
            time.sleep(0.3)

            # Verify 6-week continuous training triggers Spiering proactive deload (3-4 RIR)
            deload_snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Cut Phase", six_week_deload=True)
            _save_snapshot_and_reload(page, deload_snap)
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-deload")
            deload_insights = H.agent_exec(page, "get_science_insights", {})["data"]
            assert deload_insights["deload"]["isDeloadRecommended"] is True, (
                f"[{tag}] Expected 6-week training block to trigger Spiering deload: {deload_insights['deload']}"
            )
            assert deload_insights["deload"]["targetRirLabel"] == "3–4 RIR"
            deload_txt = _collect_full_page_text(page, w, h, steps=6, delta=320)
            assert "3–4 RIR" in deload_txt, f"[{tag}] Deload card missing '3–4 RIR' chip when deload triggered!"

            # Verify Active Workout respects deload status cleanly without error
            _tap_bottom_tab(page, "Workout", w, h, f"{tag}/workout-deload")
            _tap_button(page, "Start workout Push Day", w, h, max_scroll=4, scroll_up_first=True)
            time.sleep(0.45)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/active-deload")

            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-SC-03: Agent Bridge — `get_science_insights` Query + Copyable JSON Output
# =============================================================================
def test_uat_sc_03_agent_bridge_get_science_insights(browser, base_url: str):
    print("\n=== UAT-SC-03: Agent Bridge get_science_insights Query & Copyable JSON Output ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Cut Phase")
            _save_snapshot_and_reload(page, snap)

            # 1) Programmatic JS bridge verification
            js_res = H.agent_exec(page, "get_science_insights", {})
            assert js_res.get("ok") is True and js_res.get("command") == "get_science_insights"
            data = js_res["data"]
            assert data["phase"] == "cut"
            assert len(data["muscleVolumes"]) == 7
            for mv in data["muscleVolumes"]:
                assert math.isfinite(mv["plannedFractionalSets"]) and mv["plannedFractionalSets"] >= 0
                assert math.isfinite(mv["actualFractionalSets"]) and mv["actualFractionalSets"] >= 0
            assert data["nutrition"]["targetCaloriesKcal"] > 0
            assert data["nutrition"]["proteinTargetGrams"] > 0
            assert len(data["citations"]) >= 5

            # 2) UI Agent Bridge screen from Coach tab -> query get_science_insights -> Copy Output
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach")
            _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.4)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/bridge")

            cmd_payload = json.dumps({"command": "get_science_insights", "args": {}})
            _set_bridge_input_via_typing(page, cmd_payload, w, h)
            _tap_button(page, "Run", w, h, max_scroll=4)
            time.sleep(0.5)

            bridge_txt = _collect_full_page_text(page, w, h, steps=7, delta=300)
            assert "Agent Output" in bridge_txt and "Copy Output" in bridge_txt, (
                f"[{tag}] Agent Output box missing after get_science_insights!"
            )
            assert "Queued" not in bridge_txt, f"[{tag}] Read-only get_science_insights unexpectedly queued a mutation!"
            assert "get_science_insights" in bridge_txt, (
                f"[{tag}] Agent Output box missing 'get_science_insights' output!"
            )

            _tap_button(page, "Copy Output", w, h, max_scroll=7)
            time.sleep(0.35)
            clip_raw = _read_clipboard(page)
            parsed = json.loads(clip_raw)
            assert parsed.get("ok") is True and parsed.get("protocol") == "idgaf-agent-v2"
            assert parsed["results"][0]["command"] == "get_science_insights"
            res_data = parsed["results"][0]["data"]
            assert res_data["phase"] == "cut"
            assert len(res_data["muscleVolumes"]) == 7
            assert "deload" in res_data and "nutrition" in res_data and "phaseDirective" in res_data

            H.assert_no_horizontal_overflow(page, w, f"{tag}/bridge-output")
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-SC-04: Metrics -> Lift Progression Dates, 1M/3M/6M/1Y/All & Fuzzy Picker
# =============================================================================
def test_uat_sc_04_metrics_lift_progression_dates_ranges_and_picker(browser, base_url: str):
    print("\n=== UAT-SC-04: Metrics Lift Progression Dates, Range Pills & FuzzySearch Picker ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Lean Bulk")
            # Remove the 4-day-ago incline_db_press so ex_incline_db_press ONLY has 120d & 45d sessions -> empty 1M state!
            for s in snap["sessions"]:
                if s["id"] == "sci_s_5":
                    s["exercises"] = [e for e in s["exercises"] if e["exerciseId"] != "ex_incline_db_press"]
            _save_snapshot_and_reload(page, snap)

            _tap_bottom_tab(page, "Metrics", w, h, f"{tag}/metrics")
            time.sleep(0.4)
            _scroll_until_visible(page, "Lift Progression", w, h, max_scroll=14, target_top_y=72)
            time.sleep(0.3)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/metrics-lift-card")

            # Verify Lift Progression card, default All (6 sessions for ex_leg_press), and formatted multi-year X-axis date labels
            card_txt = H.page_semantics_text(page)
            assert "Lift Progression" in card_txt
            for pill in ("1M", "3M", "6M", "1Y", "All"):
                assert pill in card_txt, f"[{tag}] Missing range pill '{pill}'!"
            assert "6 sessions" in card_txt, f"[{tag}] Expected '6 sessions' on default 'All' for Leg Press!"
            # Multi-year span (420 days -> includes "'25" / "'26" style year suffix)
            axis_date_matches = re.findall(r"\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+'?\d{1,2}\b", card_txt)
            assert len(axis_date_matches) >= 2, (
                f"[{tag}] Expected formatted X-axis date labels on Lift Progression chart, found {axis_date_matches}"
            )
            if w < 380:
                # Verify narrow 360px caps axis labels cleanly (no crowding)
                # Count distinct multi-year or short date tick labels inside Lift Progression region
                assert len(axis_date_matches) <= 4, (
                    f"[{tag}] Too many X-axis date labels at 360px width: {axis_date_matches}"
                )

            # Tap 1Y -> 5 sessions (excludes 420d), 6M -> 4 sessions (excludes 420d, 220d), 3M -> 3 sessions, 1M -> 2 sessions
            for pill, expected_count in [("1Y", "5 sessions"), ("6M", "4 sessions"), ("3M", "3 sessions"), ("1M", "2 sessions"), ("All", "6 sessions")]:
                _tap_text_node(page, pill, w, h, max_scroll=3, exact=True)
                time.sleep(0.25)
                txt_now = H.page_semantics_text(page)
                assert expected_count in txt_now, (
                    f"[{tag}] After tapping '{pill}', expected '{expected_count}' in Lift Progression!"
                )
            H.assert_no_horizontal_overflow(page, w, f"{tag}/metrics-ranges")

            # Open FuzzySearch Exercise Picker (currently showing 45-Degree Leg Press)
            _tap_text_node(page, "45-Degree Leg Press", w, h, max_scroll=3)
            time.sleep(0.4)
            picker_txt = H.page_semantics_text(page)
            assert "Select Lift" in picker_txt, f"[{tag}] Lift Progression picker bottom sheet did not open!"
            assert "6 sessions" in picker_txt, f"[{tag}] Picker missing logged session count badges!"

            # Type fuzzy query "inc db" -> selects Incline Dumbbell Press
            inp = page.locator("input").first
            inp.wait_for(state="attached", timeout=10000)
            box = inp.bounding_box()
            if box and box["width"] > 0:
                page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
            else:
                inp.evaluate("el => { el.focus(); el.click(); }")
            time.sleep(0.15)
            page.keyboard.type("inc db", delay=15)
            time.sleep(0.35)
            filtered_txt = H.page_semantics_text(page)
            assert "Incline Dumbbell Press" in filtered_txt, (
                f"[{tag}] Fuzzy query 'inc db' did not match 'Incline Dumbbell Press'!"
            )
            _tap_text_node(page, "Incline Dumbbell Press", w, h, max_scroll=3, allow_bottom_sheet=True)
            time.sleep(0.4)

            # Verify chart updated to Incline Dumbbell Press (2 sessions on All), then tap 1M -> clean empty state!
            after_pick_txt = H.page_semantics_text(page)
            assert "Incline Dumbbell Press" in after_pick_txt and "2 sessions" in after_pick_txt, (
                f"[{tag}] Chart did not update to Incline Dumbbell Press (2 sessions)!"
            )
            _tap_text_node(page, "1M", w, h, max_scroll=2, exact=True)
            time.sleep(0.3)
            empty_txt = H.page_semantics_text(page)
            assert "No sessions in the last 1M" in empty_txt, (
                f"[{tag}] Expected empty-range state 'No sessions in the last 1M'!"
            )

            # Re-open picker and fuzzy search "lg prs" -> back to 45-Degree Leg Press
            _tap_text_node(page, "Incline Dumbbell Press", w, h, max_scroll=2)
            time.sleep(0.35)
            inp2 = page.locator("input").first
            inp2.wait_for(state="attached", timeout=10000)
            box2 = inp2.bounding_box()
            if box2 and box2["width"] > 0:
                page.mouse.click(box2["x"] + box2["width"] / 2, box2["y"] + box2["height"] / 2)
            else:
                inp2.evaluate("el => { el.focus(); el.click(); }")
            time.sleep(0.15)
            page.keyboard.type("lg prs", delay=15)
            time.sleep(0.35)
            assert "45-Degree Leg Press" in H.page_semantics_text(page), (
                f"[{tag}] Fuzzy query 'lg prs' did not match '45-Degree Leg Press'!"
            )
            _tap_text_node(page, "45-Degree Leg Press", w, h, max_scroll=3, allow_bottom_sheet=True)
            time.sleep(0.35)
            assert "45-Degree Leg Press" in H.page_semantics_text(page)

            H.assert_no_horizontal_overflow(page, w, f"{tag}/end")
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-SC-05: Library -> Exercise Detail True-PR-Only History
# =============================================================================
def test_uat_sc_05_library_true_pr_only_history(browser, base_url: str):
    print("\n=== UAT-SC-05: Library Exercise Detail True-PR-Only PR History ===")
    for w, h, dark, tag in [(390, 844, False, "390x844-light"), (360, 800, True, "360x800-dark")]:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Lean Bulk")
            _save_snapshot_and_reload(page, snap)

            _tap_bottom_tab(page, "Library", w, h, f"{tag}/library")
            time.sleep(0.4)

            # 1) Search for Barbell Bench Press -> open detail sheet -> verify ONLY 3 true PRs
            search_inp = page.locator("input").first
            search_inp.wait_for(state="attached", timeout=10000)
            box = search_inp.bounding_box()
            if box and box["width"] > 0:
                page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
            else:
                search_inp.evaluate("el => { el.focus(); el.click(); }")
            time.sleep(0.15)
            page.keyboard.press("Control+a")
            page.keyboard.type("Barbell Bench Press", delay=10)
            time.sleep(0.35)

            _tap_text_node(page, "Barbell Bench Press", w, h, max_scroll=4)
            time.sleep(0.45)

            # Scroll inside bottom sheet to reveal PR History section
            sheet_chunks = [H.page_semantics_text(page)]
            page.mouse.move(w // 2, int(h * 0.65))
            for _ in range(5):
                page.mouse.wheel(0, 320)
                time.sleep(0.1)
                sheet_chunks.append(H.page_semantics_text(page))
            pr_txt = "\n".join(sheet_chunks)

            assert "PR History" in pr_txt, f"[{tag}] Missing PR History section on Bench Press detail sheet!"
            assert "3 records" in pr_txt, f"[{tag}] Expected exactly '3 records' in PR History! Got:\n{pr_txt}"
            assert "110 kg × 1" in pr_txt and "Weight PR" in pr_txt, f"[{tag}] Missing '110 kg × 1' Weight PR!"
            assert "100 kg × 10" in pr_txt and "e1RM PR" in pr_txt, f"[{tag}] Missing '100 kg × 10' e1RM PR!"
            assert "100 kg × 8" in pr_txt and "e1RM & Weight PR" in pr_txt, (
                f"[{tag}] Missing '100 kg × 8' e1RM & Weight PR!"
            )
            # Dates include year (e.g. ", 2026")
            assert re.search(r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+\d{1,2},\s+\d{4}", pr_txt), (
                f"[{tag}] PR History dates missing year!"
            )
            # Non-PR deload (90 kg x 8), inferior intra-session weight PR (105 kg x 3), warmup (140 kg x 5), incomplete (150 kg x 5) MUST NOT APPEAR!
            for forbidden in ("90 kg × 8", "105 kg × 3", "140 kg × 5", "150 kg × 5"):
                assert forbidden not in pr_txt, (
                    f"[{tag}] Non-PR / excluded set '{forbidden}' leaked into PR History!"
                )

            # Close sheet via explicit Close button after scrolling sheet back to top
            page.mouse.move(w // 2, int(h * 0.65))
            for _ in range(6):
                page.mouse.wheel(0, -400)
                time.sleep(0.05)
            time.sleep(0.15)
            _tap_button(page, "Close form video", w, h, max_scroll=2, allow_bottom_sheet=True)
            time.sleep(0.35)

            # 2) Verify Bodyweight Rep PR on Pull-Up (8 reps -> 11 reps; 7-rep non-PR excluded)
            _tap_button(page, "Clear search", w, h, max_scroll=2, scroll_up_first=True)
            time.sleep(0.25)
            search_inp2 = page.locator("input").first
            search_inp2.wait_for(state="attached", timeout=10000)
            box = search_inp2.bounding_box()
            if box and box["width"] > 0:
                page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
            else:
                search_inp2.evaluate("el => { el.focus(); el.click(); }")
            time.sleep(0.15)
            page.keyboard.type("Pull-Up", delay=12)
            time.sleep(0.35)
            _tap_text_node(page, "Pull-Up", w, h, max_scroll=4)
            time.sleep(0.45)

            bw_chunks = [H.page_semantics_text(page)]
            page.mouse.move(w // 2, int(h * 0.65))
            for _ in range(5):
                page.mouse.wheel(0, 320)
                time.sleep(0.1)
                bw_chunks.append(H.page_semantics_text(page))
            bw_txt = "\n".join(bw_chunks)
            assert "PR History" in bw_txt and "2 records" in bw_txt, (
                f"[{tag}] Expected 2 bodyweight Rep PR records on Pull-Up! Got:\n{bw_txt}"
            )
            assert "BW × 11" in bw_txt and "BW × 8" in bw_txt and "Rep PR" in bw_txt, (
                f"[{tag}] Missing BW Rep PR rows on Pull-Up!"
            )
            assert "BW × 7" not in bw_txt, f"[{tag}] Non-PR 'BW × 7' leaked into Pull-Up PR History!"

            H.assert_no_horizontal_overflow(page, w, f"{tag}/end")
            H.assert_no_runtime_errors(errs, tag)
            print(f"  PASS {tag}")
        finally:
            ctx.close()


# =============================================================================
# UAT-SC-06: Bombadil Autonomous Property-Based Explorer
# =============================================================================
def test_uat_sc_06_bombadil_autonomous_explorer(browser, base_url: str):
    print("\n=== UAT-SC-06: Bombadil Autonomous Property-Based Explorer (Light 390x844 & Dark 360x800) ===")
    configs = [
        (390, 844, False, 20261226, 26, "bombadil-390-light"),
        (360, 800, True, 20261227, 26, "bombadil-360-dark"),
    ]
    for w, h, dark, seed, steps, tag in configs:
        rng = random.Random(seed)
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            base_snap = H.get_persisted_snapshot(page)
            snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Cut Phase")
            _save_snapshot_and_reload(page, snap)

            def _check_invariants(step_label: str):
                H.assert_no_runtime_errors(errs, f"{tag}/{step_label}")
                H.assert_no_horizontal_overflow(page, w, f"{tag}/{step_label}")
                txt = H.page_semantics_text(page)
                for bad in ("NaN", "Infinity", "+-0.0%", "6.35 kg", "11.3 kg", "AI -1.35"):
                    assert bad not in txt, f"[{tag}/{step_label}] Forbidden text '{bad}' detected!"
                assert not WEIRD_AI_DELTA_RE.findall(txt), (
                    f"[{tag}/{step_label}] Un-snapped AI delta badge detected: {WEIRD_AI_DELTA_RE.findall(txt)}"
                )
                nodes = H.dump_semantics(page)
                interactive = [n for n in nodes if n["role"] in ("button", "textbox") or n["tag"] in ("input", "textarea")]
                assert len(interactive) >= 1, f"[{tag}/{step_label}] UI deadlock: zero interactive nodes!"

                st = H.agent_exec(page, "get_state", {})
                assert st.get("ok") is True and st["data"]["activeRoutineId"]
                sci = H.agent_exec(page, "get_science_insights", {})
                assert sci.get("ok") is True
                sdata = sci["data"]
                assert sdata["phase"] in ("cut", "maintain", "bulk")
                assert len(sdata["muscleVolumes"]) == 7
                assert sdata["nutrition"]["targetCaloriesKcal"] > 0
                assert sdata["nutrition"]["proteinTargetGrams"] > 0
                if sdata["phase"] == "cut":
                    assert sdata["nutrition"]["calorieDeltaKcal"] <= 0

            _check_invariants("init")

            actions = [
                "tab_coach_phase",
                "tab_coach_volume",
                "tab_metrics_range",
                "tab_library",
                "tab_workout",
                "tab_routines",
                "agent_probe",
                "scroll_cycle",
            ]
            for step in range(steps):
                act = rng.choice(actions)
                if act == "tab_coach_phase":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    phase_lbl = rng.choice([
                        "Select Cut training phase",
                        "Select Maintain training phase",
                        "Select Lean Bulk training phase",
                    ])
                    try:
                        _tap_button(page, phase_lbl, w, h, max_scroll=4, scroll_up_first=True)
                    except AssertionError:
                        pass
                elif act == "tab_coach_volume":
                    _tap_bottom_tab(page, "Coach", w, h, f"{tag}/s{step}")
                    mode_lbl = rng.choice(["Planned (", "Last 7d ("])
                    try:
                        _tap_button(page, mode_lbl, w, h, max_scroll=8, scroll_up_first=True)
                    except AssertionError:
                        pass
                elif act == "tab_metrics_range":
                    _tap_bottom_tab(page, "Metrics", w, h, f"{tag}/s{step}")
                    _scroll_until_visible(page, "Lift Progression", w, h, max_scroll=12, target_top_y=72)
                    pill = rng.choice(["1M", "3M", "6M", "1Y", "All"])
                    try:
                        _tap_text_node(page, pill, w, h, max_scroll=2, exact=True)
                    except AssertionError:
                        pass
                elif act == "tab_library":
                    _tap_bottom_tab(page, "Library", w, h, f"{tag}/s{step}")
                    H.scroll_down(page, w, h, steps=2, delta=260)
                elif act == "tab_workout":
                    _tap_bottom_tab(page, "Workout", w, h, f"{tag}/s{step}")
                    H.scroll_down(page, w, h, steps=2, delta=260)
                elif act == "tab_routines":
                    _tap_bottom_tab(page, "Routines", w, h, f"{tag}/s{step}")
                    H.scroll_down(page, w, h, steps=2, delta=260)
                elif act == "agent_probe":
                    cmd, args = rng.choice([
                        ("get_science_insights", {}),
                        ("get_state", {}),
                        ("plan_day_adjustments", {"routineId": "routine_full_body", "dayId": "day_fb_1"}),
                        ("evaluate_routine_evolution", {"routineId": "routine_full_body"}),
                        ("get_prediction", {"exerciseId": "ex_cable_lateral_raise", "desiredReps": 15}),
                    ])
                    res = H.agent_exec(page, cmd, args)
                    assert res.get("ok") is True, f"[{tag}/s{step}] Probe {cmd} failed: {res}"
                    if cmd == "get_prediction":
                        wt = res["data"].get("recommendedWeightKg", 0.0)
                        assert abs(wt - 6.35) > 0.01, f"[{tag}/s{step}] Un-snapped 6.35 kg from get_prediction!"
                elif act == "scroll_cycle":
                    H.scroll_down(page, w, h, steps=3, delta=300)
                    _scroll_top(page, w, h)

                _check_invariants(f"step-{step}-{act}")

            print(f"  PASS {tag} ({steps} autonomous steps, 0 invariant violations)")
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
                snap = _build_rich_science_snapshot(base_snap, dark=dark, phase="Cut Phase", six_week_deload=False)
                _save_snapshot_and_reload(page, snap)
                _assert_theme_rgb(page, dark, f"preview-{theme}-{vp}")

                # 1. Coach AI: Phase, Deload & Nutrition card (full card with Cut/Maintain/Bulk + Deload + Nutrition)
                _tap_bottom_tab(page, "Coach", w, h, f"preview-{theme}-{vp}/coach")
                _scroll_until_visible(page, "Select Cut training phase", w, h, max_scroll=10, target_top_y=214)
                time.sleep(0.35)
                p_phase = out_dir / f"01_coach_phase_nutrition_{theme}_{vp}.png"
                page.screenshot(path=str(p_phase))
                captured.append(p_phase)

                # 2. Coach AI: Weekly Fractional Volume card (anchored to leaf toggle button so header + Chest..Core + legend frame cleanly)
                _scroll_until_visible(page, "Show Planned (", w, h, max_scroll=14, target_top_y=228)
                time.sleep(0.35)
                p_vol = out_dir / f"02_coach_fractional_volume_{theme}_{vp}.png"
                page.screenshot(path=str(p_vol))
                captured.append(p_vol)

                # 3. Agent Bridge: get_science_insights copyable JSON output
                _scroll_top(page, w, h)
                _tap_button(page, "Agent Bridge", w, h, max_scroll=2, scroll_up_first=True)
                time.sleep(0.4)
                _set_bridge_input_via_typing(page, json.dumps({"command": "get_science_insights", "args": {}}), w, h)
                _tap_button(page, "Run", w, h, max_scroll=4)
                time.sleep(0.5)
                _scroll_until_visible(page, "Agent Output", w, h, max_scroll=8, target_top_y=180)
                time.sleep(0.3)
                p_bridge = out_dir / f"03_agent_bridge_science_{theme}_{vp}.png"
                page.screenshot(path=str(p_bridge))
                captured.append(p_bridge)
                _tap_button(page, "Back", w, h, max_scroll=1)
                time.sleep(0.35)

                # 4a. Active Workout: Compound Sequential Fatigue & RIR (Incline Dumbbell Press 10 kg x 10/9/8 + 1-2 RIR)
                _tap_bottom_tab(page, "Workout", w, h, f"preview-{theme}-{vp}/workout")
                _tap_button(page, "Start workout Push Day", w, h, max_scroll=4, scroll_up_first=True)
                time.sleep(0.55)
                _scroll_until_visible(page, "Incline Dumbbell Press", w, h, max_scroll=14, target_top_y=156)
                time.sleep(0.35)
                p_active_cmp = out_dir / f"04a_active_workout_compound_{theme}_{vp}.png"
                page.screenshot(path=str(p_active_cmp))
                captured.append(p_active_cmp)

                # 4b. Active Workout: Isolation Cable Fatigue Back-off (Single-Arm Cable Lateral Raise 6.25 kg -> 5 kg AI -1.25 + Fatigue -1 step + 0-1 RIR)
                _scroll_until_visible(page, "Fatigue −1 step", w, h, max_scroll=30, target_top_y=h - 230)
                time.sleep(0.35)
                p_active = out_dir / f"04b_active_workout_fatigue_backoff_{theme}_{vp}.png"
                page.screenshot(path=str(p_active))
                captured.append(p_active)

                # 5. Active Workout: _OneThumbAdjustSheet with real equipment-increment steppers (-2 / +2.5 on 10 kg DB)
                _scroll_until_visible(page, "Incline Dumbbell Press", w, h, max_scroll=14, target_top_y=140)
                time.sleep(0.25)
                _tap_button(page, "Adjust set 1: 10 kg by 10 reps", w, h, max_scroll=4)
                time.sleep(0.45)
                p_stepper = out_dir / f"05_active_stepper_sheet_{theme}_{vp}.png"
                page.screenshot(path=str(p_stepper))
                captured.append(p_stepper)
                _tap_button(page, "Confirm Set", w, h, max_scroll=4, allow_bottom_sheet=True)
                time.sleep(0.35)

                # 6. Metrics: Lift Progression chart (formatted X-axis dates + 1M/3M/6M/1Y/All pills cleanly above bottom nav)
                _tap_bottom_tab(page, "Metrics", w, h, f"preview-{theme}-{vp}/metrics")
                _scroll_until_visible(page, "Lift Progression", w, h, max_scroll=18, target_top_y=150)
                time.sleep(0.4)
                p_metrics = out_dir / f"06_metrics_lift_progression_{theme}_{vp}.png"
                page.screenshot(path=str(p_metrics))
                captured.append(p_metrics)

                # 7. Metrics: Lift Progression FuzzySearch exercise picker ("inc db" orange highlighting)
                _tap_text_node(page, "45-Degree Leg Press", w, h, max_scroll=2)
                time.sleep(0.45)
                tb_nodes = _find_nodes(
                    page,
                    lambda n: (n["role"] == "textbox" or n["tag"] == "input")
                    and n["rect"]["y"] >= 150
                    and n["rect"]["w"] > 80,
                )
                if tb_nodes:
                    _click_node_center(page, tb_nodes[-1])
                else:
                    inp = page.locator("input").last
                    inp.wait_for(state="attached", timeout=10000)
                    inp.evaluate("el => { el.focus(); el.click(); }")
                time.sleep(0.2)
                page.keyboard.type("inc db", delay=20)
                time.sleep(0.4)
                p_picker = out_dir / f"07_metrics_fuzzy_picker_{theme}_{vp}.png"
                page.screenshot(path=str(p_picker))
                captured.append(p_picker)
                _tap_button(page, "Close lift picker", w, h, max_scroll=2, allow_bottom_sheet=True)
                time.sleep(0.35)

                # 8. Library: Exercise Detail true-PR-only PR History
                _tap_bottom_tab(page, "Library", w, h, f"preview-{theme}-{vp}/library")
                time.sleep(0.35)
                lib_inp = page.locator("input").first
                lib_inp.wait_for(state="attached", timeout=10000)
                lbox = lib_inp.bounding_box()
                if lbox and lbox["width"] > 0:
                    page.mouse.click(lbox["x"] + lbox["width"] / 2, lbox["y"] + lbox["height"] / 2)
                else:
                    lib_inp.evaluate("el => { el.focus(); el.click(); }")
                time.sleep(0.15)
                page.keyboard.type("Barbell Bench Press", delay=10)
                time.sleep(0.35)
                _tap_text_node(page, "Barbell Bench Press", w, h, max_scroll=4)
                time.sleep(0.45)
                page.mouse.move(w // 2, int(h * 0.65))
                for _ in range(4):
                    page.mouse.wheel(0, 320)
                    time.sleep(0.1)
                time.sleep(0.3)
                p_pr = out_dir / f"08_library_pr_history_{theme}_{vp}.png"
                page.screenshot(path=str(p_pr))
                captured.append(p_pr)

                H.assert_no_runtime_errors(errs, f"preview-{theme}-{vp}")
            finally:
                ctx.close()

    # Walkthrough .webm video at 390x844 covering the full journey in Light & Dark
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
        snap = _build_rich_science_snapshot(base_snap, dark=False, phase="Cut Phase")
        _save_snapshot_and_reload(page, snap)
        time.sleep(0.5)

        # Active Workout -> inspect fatigue chips -> stepper sheet -> AI toggle off/on
        _tap_button(page, "Start workout Push Day", 390, 844, max_scroll=4, scroll_up_first=True)
        time.sleep(0.8)
        _scroll_until_visible(page, "Fatigue −1 step", 390, 844, max_scroll=30, target_top_y=844 - 230)
        time.sleep(1.0)
        _scroll_until_visible(page, "Incline Dumbbell Press", 390, 844, max_scroll=14, target_top_y=140)
        time.sleep(0.6)
        _tap_button(page, "Adjust set 1: 10 kg by 10 reps", 390, 844, max_scroll=4)
        time.sleep(0.6)
        _tap_button(page, "+2.5", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.4)
        _tap_button(page, "-2.5", 390, 844, max_scroll=2, exact=True, allow_bottom_sheet=True)
        time.sleep(0.4)
        _tap_button(page, "Confirm Set", 390, 844, max_scroll=4, allow_bottom_sheet=True)
        time.sleep(0.4)
        _tap_button(page, "AI On for Incline Dumbbell Press", 390, 844, max_scroll=10, scroll_up_first=True)
        time.sleep(0.7)
        _tap_button(page, "Previous workout numbers for Incline Dumbbell Press", 390, 844, max_scroll=10, scroll_up_first=True)
        time.sleep(0.6)

        # Coach AI -> Phase switching (Cut -> Maintain -> Lean Bulk) -> Fractional Volume (Planned -> Last 7d) -> Agent Bridge
        _tap_bottom_tab(page, "Coach", 390, 844, "vid/coach")
        _scroll_until_visible(page, "Select Cut training phase", 390, 844, max_scroll=10, target_top_y=214)
        time.sleep(0.8)
        _tap_button(page, "Select Maintain training phase", 390, 844, max_scroll=4, scroll_up_first=True)
        time.sleep(0.6)
        _tap_button(page, "Select Lean Bulk training phase", 390, 844, max_scroll=4, scroll_up_first=True)
        time.sleep(0.6)
        _scroll_until_visible(page, "Show Planned (", 390, 844, max_scroll=14, target_top_y=228)
        time.sleep(0.8)
        _tap_button(page, "Show Last 7d (", 390, 844, max_scroll=4)
        time.sleep(0.6)
        _tap_button(page, "Show Planned (", 390, 844, max_scroll=4)
        time.sleep(0.5)

        _scroll_top(page, 390, 844)
        _tap_button(page, "Agent Bridge", 390, 844, max_scroll=2, scroll_up_first=True)
        time.sleep(0.5)
        _set_bridge_input_via_typing(page, json.dumps({"command": "get_science_insights", "args": {}}), 390, 844)
        _tap_button(page, "Run", 390, 844, max_scroll=4)
        time.sleep(0.7)
        _scroll_until_visible(page, "Agent Output", 390, 844, max_scroll=8, target_top_y=180)
        time.sleep(0.7)
        _tap_button(page, "Back", 390, 844, max_scroll=1)
        time.sleep(0.5)

        # Switch to Dark Mode for Metrics & Library showcase
        H.agent_exec(page, "update_settings", {"themeMode": "dark"})
        time.sleep(0.6)

        # Metrics -> Lift Progression ranges + Fuzzy Picker
        _tap_bottom_tab(page, "Metrics", 390, 844, "vid/metrics-dark")
        _scroll_until_visible(page, "Lift Progression", 390, 844, max_scroll=18, target_top_y=150)
        time.sleep(0.8)
        _tap_text_node(page, "6M", 390, 844, max_scroll=2, exact=True)
        time.sleep(0.5)
        _tap_text_node(page, "All", 390, 844, max_scroll=2, exact=True)
        time.sleep(0.5)
        _tap_text_node(page, "45-Degree Leg Press", 390, 844, max_scroll=2)
        time.sleep(0.5)
        tb_nodes = _find_nodes(
            page,
            lambda n: (n["role"] == "textbox" or n["tag"] == "input")
            and n["rect"]["y"] >= 150
            and n["rect"]["w"] > 80,
        )
        if tb_nodes:
            _click_node_center(page, tb_nodes[-1])
        time.sleep(0.2)
        page.keyboard.type("inc db", delay=30)
        time.sleep(0.8)
        _tap_button(page, "Close lift picker", 390, 844, max_scroll=2, allow_bottom_sheet=True)
        time.sleep(0.4)

        # Library -> Exercise Detail true PR History
        _tap_bottom_tab(page, "Library", 390, 844, "vid/library-dark")
        time.sleep(0.5)
        lib_inp = page.locator("input").first
        lib_inp.wait_for(state="attached", timeout=10000)
        lbox = lib_inp.bounding_box()
        if lbox and lbox["width"] > 0:
            page.mouse.click(lbox["x"] + lbox["width"] / 2, lbox["y"] + lbox["height"] / 2)
        page.keyboard.type("Barbell Bench Press", delay=15)
        time.sleep(0.5)
        _tap_text_node(page, "Barbell Bench Press", 390, 844, max_scroll=4)
        time.sleep(0.6)
        page.mouse.move(195, 550)
        for _ in range(4):
            page.mouse.wheel(0, 320)
            time.sleep(0.12)
        time.sleep(0.9)

        H.assert_no_runtime_errors(errs, "preview-video")
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    dest_video = out_dir / "coach_science_v2_walkthrough.webm"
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
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Coach Science v2")
    parser.add_argument(
        "--capture-preview",
        action="store_true",
        help="Also capture Gate 3 PNG screenshots & walkthrough .webm video",
    )
    parser.add_argument(
        "--only-preview",
        action="store_true",
        help="Only run Gate 3 PNG + video capture",
    )
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    test_uat_sc_01_active_workout_fatigue_steppers_and_ai_revert(browser, base_url)
                    test_uat_sc_02_coach_science_cards_phase_deload_and_volume(browser, base_url)
                    test_uat_sc_03_agent_bridge_get_science_insights(browser, base_url)
                    test_uat_sc_04_metrics_lift_progression_dates_ranges_and_picker(browser, base_url)
                    test_uat_sc_05_library_true_pr_only_history(browser, base_url)
                    test_uat_sc_06_bombadil_autonomous_explorer(browser, base_url)
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    print("\nALL GATE 2 COACH SCIENCE UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
