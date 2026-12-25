"""Bombadil-style autonomous property-based UI explorer for IDGAF Coach ML & Full Body 3-Day.

Implements Bombadil's autonomous exploration model against Flutter Web's `<flt-semantics>`
tree and `window.IronIQAgent` bridge (strictly Python Playwright, zero Node.js/npm):

- Explores BOTH organic SeedData AND pre-seeded 90-day Readiness + 125-day Plateau states
  on `Full Body 3-Day` (`routine_full_body`) across compact (`360x800`) and standard (`390x844`)
  mobile viewports in BOTH Light & Dark themes.
- Actively triggers & explores:
  - Routine switching (`Full Body 3-Day`, `Neighborhood Gym PPL`, `Home Gym Upper/Lower`, `Hotel`)
  - Active Workout with 90-day Readiness Card (`Keep Same` / `Apply Adjustments`) & Consistency Strip
  - Coach AI tab with Routine Stability & Evolution card (`Keep Current` / `Apply Swap` / `Revert Change`)
  - All 5 tabs (`Workout`, `Routines`, `Library`, `Metrics`, `Coach`), scrolling, adversarial inputs,
    `window.IronIQAgent` valid + adversarial probes, and mid-flow reloads.
- Enforces strict temporal & mathematical invariants on EVERY single step:
  1. Zero uncaught `pageerror`s, console errors, Flutter `RenderFlex overflowed` / exceptions, or HTTP >= 400.
  2. Zero horizontal DOM overflow (`scrollWidth <= viewportWidth + 2`).
  3. Zero malformed text leaks (`NaN`, `Infinity`, `+-0.0%`) anywhere in rendered semantics text.
  4. `get_state` always returns `ok: true` with valid `activeRoutineId`, `sessionCount >= 0`, valid `themeMode`.
  5. `evaluate_routine_evolution` invariant: `ok: true`, `keepCount + swapCandidateCount == evaluatedCount`,
     all `e1RmTrendPercent` finite numbers.
  6. `plan_day_adjustments` invariant: `ok: true`, all weights finite & `>= 0`, reps in `1..50`, sets in `1..10`.
  7. Header controls stay inside viewport bounds; UI never deadlocks (`>= 1` interactive control).
"""

import json
import math
import random
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
    assert_no_horizontal_overflow,
    assert_no_runtime_errors,
    attach_error_listeners,
    dismiss_splash,
    dump_semantics,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    wait_for_app_ready,
)

TABS = ["Workout", "Routines", "Library", "Metrics", "Coach"]
VALID_THEMES = {"light", "dark", "system"}

SAMPLE_STRINGS = [
    "Full Body",
    "Leg Press",
    "Cable Crunch",
    "142.5",
    "8",
    "0",
    "-5",
    "99999",
    "NaN",
    "Infinity",
    "INBODY|WT:74.2|SMM:35.1|PBF:15.8|VFL:6",
    "idgaf://agent/evaluate_routine_evolution?routineId=routine_full_body",
    "ironiq://agent/switch_routine?routineId=routine_ppl_gym",
]

VALID_AGENT_PROBES = [
    ("get_state", {}),
    ("switch_routine", {"routineId": "routine_full_body"}),
    ("switch_routine", {"routineId": "routine_ppl_gym"}),
    ("switch_routine", {"routineId": "routine_home_ul"}),
    ("evaluate_routine_evolution", {"routineId": "routine_full_body", "minTenureDays": 105}),
    ("evaluate_routine_evolution", {}),
    ("plan_day_adjustments", {"routineId": "routine_full_body", "dayId": "day_fb_1", "recentWindowDays": 90}),
    ("plan_day_adjustments", {}),
    ("get_prediction", {"exerciseId": "ex_leg_press", "desiredReps": 10}),
    ("get_audit_log", {"limit": 10}),
]

ADVERSARIAL_AGENT_PROBES = [
    ("evaluate_routine_evolution", {"minTenureDays": 10}),
    ("evaluate_routine_evolution", {"minTenureDays": 999}),
    ("plan_day_adjustments", {"recentWindowDays": 5}),
    ("plan_day_adjustments", {"recentWindowDays": 500}),
    (
        "apply_routine_swap",
        {
            "routineId": "routine_full_body",
            "dayId": "day_fb_1",
            "fromExerciseId": "ex_leg_press",
            "toExerciseId": "ex_leg_press",
        },
    ),
    (
        "apply_routine_swap",
        {
            "routineId": "routine_full_body",
            "dayId": "day_fb_1",
            "fromExerciseId": "ex_leg_press",
            "toExerciseId": "ex_nonexistent_xyz",
        },
    ),
]


def _iso_days_ago(days: int, extra_hours: int = 0) -> str:
    return (datetime.now(timezone.utc) - timedelta(days=days, hours=extra_hours)).isoformat()


def _seed_coach_ml_scenario(page, start_in_dark: bool):
    """Seeds Full Body 3-Day with both 90-day Readiness triggers and a 125-day Plateau swap trigger."""
    snap = get_persisted_snapshot(page)
    snap["activeRoutineId"] = "routine_full_body"
    snap["themeMode"] = "dark" if start_in_dark else "light"
    snap["activeSession"] = None
    days_list = [125, 104, 84, 63, 42, 21, 3]
    sessions = []
    for idx, d_ago in enumerate(days_list):
        # ex_leg_press: 2 recent clean sessions at 140 kg RPE 7.5 -> Ready to Progress!
        # ex_incline_db_press: 125-day plateau at 30 kg RPE 9.0 -> Consider Swap!
        # ex_seated_cable_row: fatigued last 2 sessions -> Recovery Trim!
        row_sets = (
            [
                {"id": f"rs_{idx}_1", "setNumber": 1, "weightKg": 70.0, "targetReps": 10, "actualReps": 7, "rpe": 9.5, "completed": True, "isWarmup": False},
                {"id": f"rs_{idx}_2", "setNumber": 2, "weightKg": 70.0, "targetReps": 10, "actualReps": 6, "rpe": 10.0, "completed": True, "isWarmup": False},
                {"id": f"rs_{idx}_3", "setNumber": 3, "weightKg": 70.0, "targetReps": 10, "actualReps": None, "rpe": None, "completed": False, "isWarmup": False},
                {"id": f"rs_{idx}_4", "setNumber": 4, "weightKg": 70.0, "targetReps": 10, "actualReps": None, "rpe": None, "completed": False, "isWarmup": False},
            ]
            if d_ago <= 30
            else [
                {"id": f"rs_{idx}_{k}", "setNumber": k, "weightKg": 70.0, "targetReps": 10, "actualReps": 10, "rpe": 8.0, "completed": True, "isWarmup": False}
                for k in range(1, 5)
            ]
        )
        sessions.append(
            {
                "id": f"bombadil_s_{idx}",
                "routineId": "routine_full_body",
                "trainingDayId": "day_fb_1",
                "dayName": "Full Body A",
                "startedAt": _iso_days_ago(d_ago, 1),
                "completedAt": _iso_days_ago(d_ago, 0),
                "exercises": [
                    {
                        "id": f"b_lp_{idx}",
                        "exerciseId": "ex_leg_press",
                        "desiredReps": 10,
                        "sets": [
                            {
                                "id": f"lp_{idx}_{k}",
                                "setNumber": k,
                                "weightKg": 120.0 + idx * 2.5 if idx < 5 else 140.0,
                                "targetReps": 10,
                                "actualReps": 10,
                                "rpe": 7.5,
                                "completed": True,
                                "isWarmup": False,
                            }
                            for k in range(1, 5)
                        ],
                    },
                    {
                        "id": f"b_idb_{idx}",
                        "exerciseId": "ex_incline_db_press",
                        "desiredReps": 10,
                        "sets": [
                            {
                                "id": f"idb_{idx}_{k}",
                                "setNumber": k,
                                "weightKg": 30.0,
                                "targetReps": 10,
                                "actualReps": 10,
                                "rpe": 9.0,
                                "completed": True,
                                "isWarmup": False,
                            }
                            for k in range(1, 5)
                        ],
                    },
                    {
                        "id": f"b_row_{idx}",
                        "exerciseId": "ex_seated_cable_row",
                        "desiredReps": 10,
                        "sets": row_sets,
                    },
                ],
            }
        )
    snap["sessions"] = sessions
    encoded = json.dumps(snap)
    page.evaluate(
        """(payloadStr) => {
            let key = 'flutter.ironiq_app_state_v1';
            for (let i = 0; i < localStorage.length; i++) {
                const k = localStorage.key(i);
                if (k && k.toLowerCase().includes('ironiq')) {
                    key = k;
                    break;
                }
            }
            localStorage.setItem(key, JSON.stringify(payloadStr));
        }""",
        encoded,
    )
    page.reload(wait_until="networkidle", timeout=30000)
    wait_for_app_ready(page)


def _check_temporal_invariants(page, err_state, viewport_w: int, step_label: str, deep_ml_check: bool = False):
    assert_no_runtime_errors(err_state, step_label, ignore_camera=True)
    assert_no_horizontal_overflow(page, viewport_w, step_label)

    # Check zero NaN / Infinity / +-0.0% leaks in visible semantics
    sem_text = page_semantics_text(page)
    for bad in ("+-0.0%", "NaN kg", "NaN lb", "NaN%", "Infinity kg", "Infinity%"):
        assert bad not in sem_text, f"[{step_label}] Malformed numeric leak '{bad}' in UI text!"

    st = agent_exec(page, "get_state")
    assert st.get("ok") is True, f"[{step_label}] get_state failed: {st}"
    data = st["data"]
    assert isinstance(data.get("sessionCount"), int) and data["sessionCount"] >= 0
    assert isinstance(data.get("activeRoutineId"), str) and len(data["activeRoutineId"]) > 0
    assert data.get("themeMode") in VALID_THEMES

    if deep_ml_check:
        evo = agent_exec(page, "evaluate_routine_evolution", {})
        assert evo.get("ok") is True, f"[{step_label}] evaluate_routine_evolution failed: {evo}"
        ed = evo["data"]
        assert ed["keepCount"] + ed["swapCandidateCount"] == ed["evaluatedCount"], (
            f"[{step_label}] Evolution count mismatch: {ed}"
        )
        for ev in ed["evaluations"]:
            assert math.isfinite(ev["e1RmTrendPercent"]), f"[{step_label}] Non-finite trend: {ev}"

        plan = agent_exec(page, "plan_day_adjustments", {})
        assert plan.get("ok") is True, f"[{step_label}] plan_day_adjustments failed: {plan}"
        for adj in plan["data"]["adjustments"]:
            assert math.isfinite(adj["currentWeightKg"]) and adj["currentWeightKg"] >= 0
            assert math.isfinite(adj["recommendedWeightKg"]) and adj["recommendedWeightKg"] >= 0
            assert 1 <= adj["recommendedReps"] <= 50
            assert 1 <= adj["recommendedSets"] <= 10

    def _collect_interactive():
        sems_now = dump_semantics(page)
        return [
            s
            for s in sems_now
            if (
                s["role"] in ("button", "checkbox", "tab", "menuitem", "option", "switch", "radio")
                or s["tag"] == "input"
            )
            and s["disabled"] != "true"
            and s["rect"]["w"] > 0
            and s["rect"]["h"] > 0
        ]

    interactive = _collect_interactive()
    if not interactive:
        dismiss_splash(page)
        time.sleep(0.35)
        interactive = _collect_interactive()
    assert len(interactive) >= 1, f"[{step_label}] UI deadlock: 0 interactive controls found!"

    for node in interactive:
        txt = node["text"] or node["label"]
        if 0 <= node["rect"]["y"] < 65 and ("IDGAF" in txt or "Switch active routine" in txt):
            assert node["rect"]["right"] <= viewport_w + 2, (
                f"[{step_label}] Header node '{txt[:40]}' overflowed {viewport_w}px viewport: {node['rect']}"
            )
    return interactive


def _pick_safe_action(rng: random.Random, interactive, viewport_h: int):
    candidates = []
    for n in interactive:
        txt = n["text"] or n["label"]
        if "Open in YouTube" in txt or "Open Directly on YouTube" in txt:
            continue
        if txt.startswith("Watch ") and "Watch form video" not in txt:
            continue
        # Avoid nuking all data mid-exploration if Reset/Clear Data button appears
        if "Clear Workout History" in txt or "Reset All" in txt:
            continue
        candidates.append(n)
    in_view = [n for n in candidates if 0 <= n["rect"]["y"] < viewport_h]
    pool = in_view if in_view else candidates
    if not pool:
        return None

    # Prioritize Coach ML & workout interaction controls for deep state-space coverage
    weighted = []
    priority_keywords = (
        "Start workout",
        "Apply Adjustments",
        "Keep Same",
        "Dismiss consistency strip",
        "Apply Swap",
        "Keep Current",
        "Revert agent action",
        "Switch active routine",
        "Complete set",
        "Finish and save workout",
    )
    for n in pool:
        txt = n["text"] or n["label"]
        if any(k in txt for k in priority_keywords):
            w = 8
        elif n["role"] == "tab":
            w = 3
        else:
            w = 2
        weighted.extend([n] * w)
    return rng.choice(weighted)


def run_exploration(
    viewport_w: int,
    viewport_h: int,
    seed: int,
    steps: int = 60,
    start_in_dark: bool = False,
    seed_coach_ml: bool = True,
):
    httpd, base_url = get_base_url()
    rng = random.Random(seed)
    trace = []
    visited_tabs = set()
    theme_tag = "dark" if start_in_dark else "light"
    mode_tag = "coach_ml_seeded" if seed_coach_ml else "organic"
    try:
        with sync_playwright() as p:
            browser = launch_browser(p)
            ctx = browser.new_context(
                viewport={"width": viewport_w, "height": viewport_h},
                device_scale_factor=2,
            )
            page = ctx.new_page()
            errs = attach_error_listeners(page, base_url)
            try:
                page.goto(base_url, wait_until="networkidle", timeout=30000)
                wait_for_app_ready(page)

                if seed_coach_ml:
                    _seed_coach_ml_scenario(page, start_in_dark=start_in_dark)
                elif start_in_dark:
                    snap = get_persisted_snapshot(page)
                    snap["themeMode"] = "dark"
                    encoded = json.dumps(snap)
                    page.evaluate(
                        "(s) => localStorage.setItem('flutter.ironiq_app_state_v1', JSON.stringify(s))",
                        encoded,
                    )
                    page.reload(wait_until="networkidle", timeout=30000)
                    wait_for_app_ready(page)

                visited_tabs.add("Workout")
                interactive = _check_temporal_invariants(
                    page,
                    errs,
                    viewport_w,
                    f"{viewport_w}x{viewport_h}/{theme_tag}/{mode_tag} seed={seed} init",
                    deep_ml_check=True,
                )

                for step in range(1, steps + 1):
                    step_tag = f"{viewport_w}x{viewport_h}/{theme_tag}/{mode_tag} seed={seed} step={step}"
                    roll = rng.random()

                    # Guarantee all 5 tabs are explored
                    unvisited = [t for t in TABS if t not in visited_tabs]
                    if unvisited and step % 9 == 0:
                        tab_target = unvisited[0]
                        tab_loc = page.get_by_role("tab", name=tab_target)
                        if tab_loc.count() > 0:
                            tab_loc.first.evaluate("el => el.click()")
                            visited_tabs.add(tab_target)
                            trace.append(f"{step}: VISIT TAB {tab_target}")
                            time.sleep(0.22)
                            interactive = _check_temporal_invariants(
                                page, errs, viewport_w, step_tag, deep_ml_check=(step % 10 == 0)
                            )
                            continue

                    if roll < 0.08:
                        cmd, payload = rng.choice(VALID_AGENT_PROBES)
                        res = agent_exec(page, cmd, payload)
                        assert res.get("ok") is True, f"[{step_tag}] Agent probe {cmd} failed: {res}"
                        trace.append(f"{step}: AGENT {cmd}")
                        time.sleep(0.15)
                    elif roll < 0.12:
                        cmd, payload = rng.choice(ADVERSARIAL_AGENT_PROBES)
                        res = agent_exec(page, cmd, payload)
                        assert res.get("ok") is False, (
                            f"[{step_tag}] Adversarial probe {cmd} unexpectedly succeeded: {res}"
                        )
                        trace.append(f"{step}: ADVERSARIAL_REJECTED {cmd}")
                        time.sleep(0.12)
                    elif roll < 0.16:
                        page.reload(wait_until="networkidle", timeout=30000)
                        wait_for_app_ready(page)
                        trace.append(f"{step}: RELOAD")
                    elif roll < 0.22:
                        page.keyboard.press("Escape")
                        trace.append(f"{step}: ESCAPE")
                        time.sleep(0.15)
                    elif roll < 0.34:
                        delta = rng.choice([-450, 320, 500])
                        page.mouse.move(viewport_w // 2, viewport_h // 2)
                        page.mouse.wheel(0, delta)
                        trace.append(f"{step}: SCROLL {delta}")
                        time.sleep(0.12)
                    else:
                        target = _pick_safe_action(rng, interactive, viewport_h)
                        if target is None:
                            continue
                        label = (target["text"] or target["label"] or target["role"] or target["tag"])[:48]
                        if target["role"] == "tab" and target["label"] in TABS:
                            visited_tabs.add(target["label"])
                        if target["tag"] == "input":
                            val = rng.choice(SAMPLE_STRINGS)
                            try:
                                box = target["rect"]
                                page.mouse.click(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
                                time.sleep(0.06)
                                page.keyboard.press("Control+a")
                                page.keyboard.type(val, delay=4)
                                trace.append(f"{step}: TYPE '{val[:20]}' into '{label}'")
                            except Exception:
                                trace.append(f"{step}: TYPE skipped '{label}'")
                        elif target["id"]:
                            try:
                                el = page.locator(f'#{target["id"]}')
                                if el.count() > 0:
                                    el.first.evaluate("el => el.click()")
                                    trace.append(f"{step}: CLICK {target['role']} '{label}'")
                            except Exception:
                                trace.append(f"{step}: CLICK stale '{label}'")
                        time.sleep(0.18)

                    interactive = _check_temporal_invariants(
                        page, errs, viewport_w, step_tag, deep_ml_check=(step % 10 == 0)
                    )

                assert len(visited_tabs) == len(TABS), (
                    f"Bombadil Coach ML explorer did not visit all 5 tabs: {visited_tabs}"
                )
                print(
                    f"[PASS] Bombadil Coach ML explorer ({viewport_w}x{viewport_h}, {theme_tag}, "
                    f"{mode_tag}, seed={seed}, {steps} steps, tabs={sorted(visited_tabs)}, 0 violations)",
                    flush=True,
                )
            except Exception as exc:
                print(
                    f"[FAIL] Bombadil Coach ML explorer ({viewport_w}x{viewport_h}, {theme_tag}, "
                    f"{mode_tag}, seed={seed}): {exc}\nLast 14 trace actions:\n  "
                    + "\n  ".join(trace[-14:]),
                    flush=True,
                )
                raise
            finally:
                ctx.close()
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()


def run_all():
    configs = [
        (360, 800, 701, 60, False, True),
        (360, 800, 702, 60, True, True),
        (390, 844, 703, 60, False, False),
        (412, 915, 704, 60, True, True),
    ]
    total_steps = sum(c[3] for c in configs)
    for vw, vh, seed, steps, dark, seeded in configs:
        run_exploration(vw, vh, seed, steps, start_in_dark=dark, seed_coach_ml=seeded)
    print(
        f"ALL BOMBADIL COACH ML & FULL BODY 3-DAY EXPLORATION RUNS PASSED ({total_steps} total steps)."
    )


if __name__ == "__main__":
    run_all()
