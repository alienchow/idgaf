"""Bombadil-style autonomous property-based randomized UI explorer for IDGAF (all 5 tabs, Light & Dark modes).

Note: Native `@antithesishq/bombadil` binary is replaced when external binary is unavailable and Node/npm is
disallowed by project stack rules. This module implements Bombadil's autonomous exploration
model directly against Flutter Web's `<flt-semantics>` tree and `window.IronIQAgent` bridge:

- Explores ALL 5 tabs (`Workout`, `Routines`, `Library`, `Metrics`, `Coach`)
  across mobile Android viewports (`360x800` and `412x915`) and BOTH Light & Dark themes
  with seeded randomized action traces.
- Interleaves taps, checkboxes, Busy Gym Swap / One-Thumb Adjuster / bottom-sheet / dialog
  navigation, randomized text inputs (including adversarial edge strings/numbers), scrolling,
  `window.IronIQAgent` commands, Appearance theme switching, and mid-flow reloads (with splash dismiss).
- Enforces strict temporal invariants on EVERY step:
  1. Zero uncaught `pageerror`s.
  2. Zero app `console.error`s (ignoring expected headless YouTube/camera/MediaDevices noise).
  3. Zero Flutter `RenderFlex overflowed` / `EXCEPTION CAUGHT` / `disposed` logs.
  4. Zero failed local HTTP responses (`status >= 400`).
  5. Zero horizontal DOM overflow (`scrollWidth <= viewportWidth + 2`).
  6. Header controls (`IDGAF` / `Switch active routine`) remain inside viewport bounds when visible.
  7. `window.IronIQAgent.execute('get_state', {})` always returns `ok: true` with finite valid state
     and valid `themeMode` (`light` | `dark` | `system`).
  8. UI never deadlocks (always >= 1 interactive control present, and explores all 5 tabs).
"""

import random
import sys
import time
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
    launch_browser,
    wait_for_app_ready,
)

SAMPLE_STRINGS = [
    "Cut Phase (1,900 kcal)",
    "Hypertrophy Block",
    "78.5",
    "14.5",
    "35.2",
    "175",
    "40",
    "120",
    "8",
    "1500",
    "Paused rep",
    "Bench",
    "Pull-Up",
    "INBODY|MODEL:InBody 570|WT:74.2|SMM:35.1|PBF:15.8|VFL:6",
    "javascript://evil?wt=75",
    "zzzz_none",
    "-25",
    "150",
    "0",
]

AGENT_PROBES = [
    ("get_state", {}),
    ("get_prediction", {"exerciseId": "ex_barbell_bench_press", "desiredReps": 10}),
    ("preview_rep_adjustment", {"exerciseId": "ex_barbell_bench_press", "fromReps": 6, "toReps": 12}),
    ("switch_routine", {"routineId": "routine_home_ul"}),
    ("switch_routine", {"routineId": "routine_hotel_travel"}),
    ("switch_routine", {"routineId": "routine_ppl_gym"}),
    (
        "update_profile",
        {"age": 40, "sex": "male", "ethnicity": "eastSoutheastAsian", "heightCm": 175, "goalPreset": "jacked"},
    ),
    ("update_profile", {"goalPreset": "healthy"}),
    ("get_physique_targets", {}),
    ("import_qr_measurement", {"rawQr": "INBODY|WT:74.2|SMM:35.1|PBF:15.2|VFL:6", "dryRun": True}),
]

TABS = ["Workout", "Routines", "Library", "Metrics", "Coach"]
VALID_THEMES = {"light", "dark", "system"}


def _check_temporal_invariants(page, err_state, viewport_w: int, step_label: str):
    assert_no_runtime_errors(err_state, step_label, ignore_camera=True)
    assert_no_horizontal_overflow(page, viewport_w, step_label)

    st = agent_exec(page, "get_state")
    assert st.get("ok") is True, f"[{step_label}] get_state failed: {st}"
    data = st["data"]
    assert isinstance(data.get("sessionCount"), int) and data["sessionCount"] >= 0, (
        f"[{step_label}] Invalid sessionCount: {data}"
    )
    assert isinstance(data.get("activeRoutineId"), str) and len(data["activeRoutineId"]) > 0, (
        f"[{step_label}] Missing activeRoutineId: {data}"
    )
    assert data.get("themeMode") in VALID_THEMES, (
        f"[{step_label}] Invalid themeMode: {data.get('themeMode')}"
    )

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
        time.sleep(0.4)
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
        candidates.append(n)
    in_view = [n for n in candidates if 0 <= n["rect"]["y"] < viewport_h]
    pool = in_view if in_view else candidates
    if not pool:
        return None
    weighted = []
    for n in pool:
        w = 2 if n["role"] == "tab" else 3
        weighted.extend([n] * w)
    return rng.choice(weighted)


def run_exploration(
    viewport_w: int,
    viewport_h: int,
    seed: int,
    steps: int = 80,
    start_in_dark: bool = False,
):
    httpd, base_url = get_base_url()
    rng = random.Random(seed)
    trace = []
    visited_tabs = set()
    theme_tag = "dark" if start_in_dark else "light"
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

                if start_in_dark:
                    coach_tab = page.get_by_role("tab", name="Coach").first
                    coach_tab.evaluate("el => el.click()")
                    time.sleep(0.3)
                    page.mouse.move(viewport_w // 2, viewport_h // 2)
                    for _ in range(10):
                        page.mouse.wheel(0, 450)
                        time.sleep(0.05)
                    dark_btn = page.get_by_role("button", name="Dark").first
                    dark_btn.wait_for(state="attached", timeout=10000)
                    dark_btn.evaluate("el => el.click()")
                    time.sleep(0.3)
                    assert agent_exec(page, "get_state")["data"]["themeMode"] == "dark"
                    page.get_by_role("tab", name="Workout").first.evaluate("el => el.click()")
                    time.sleep(0.25)
                    visited_tabs.add("Coach")

                visited_tabs.add("Workout")
                interactive = _check_temporal_invariants(
                    page, errs, viewport_w, f"{viewport_w}x{viewport_h}/{theme_tag} seed={seed} init"
                )

                for step in range(1, steps + 1):
                    step_tag = f"{viewport_w}x{viewport_h}/{theme_tag} seed={seed} step={step}"
                    roll = rng.random()

                    # Guarantee all 5 tabs are actively explored during the run
                    unvisited = [t for t in TABS if t not in visited_tabs]
                    if unvisited and step % 10 == 0:
                        tab_target = unvisited[0]
                        tab_loc = page.get_by_role("tab", name=tab_target)
                        if tab_loc.count() > 0:
                            tab_loc.first.evaluate("el => el.click()")
                            visited_tabs.add(tab_target)
                            trace.append(f"{step}: VISIT TAB {tab_target}")
                            time.sleep(0.25)
                            interactive = _check_temporal_invariants(page, errs, viewport_w, step_tag)
                            continue

                    if roll < 0.08:
                        cmd, payload = rng.choice(AGENT_PROBES)
                        res = agent_exec(page, cmd, payload)
                        assert res.get("ok") is True, f"[{step_tag}] Agent probe {cmd} failed: {res}"
                        trace.append(f"{step}: AGENT {cmd}")
                        time.sleep(0.18)
                    elif roll < 0.12:
                        page.reload(wait_until="networkidle", timeout=30000)
                        wait_for_app_ready(page)
                        trace.append(f"{step}: RELOAD")
                    elif roll < 0.18:
                        page.keyboard.press("Escape")
                        trace.append(f"{step}: ESCAPE")
                        time.sleep(0.18)
                    elif roll < 0.28:
                        delta = rng.choice([-450, 350, 550])
                        page.mouse.move(viewport_w // 2, viewport_h // 2)
                        page.mouse.wheel(0, delta)
                        trace.append(f"{step}: SCROLL {delta}")
                        time.sleep(0.14)
                    else:
                        target = _pick_safe_action(rng, interactive, viewport_h)
                        if target is None:
                            continue
                        label = (target["text"] or target["label"] or target["role"] or target["tag"])[:45]
                        if target["role"] == "tab" and target["label"] in TABS:
                            visited_tabs.add(target["label"])
                        if target["tag"] == "input":
                            val = rng.choice(SAMPLE_STRINGS)
                            try:
                                box = target["rect"]
                                page.mouse.click(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
                                time.sleep(0.08)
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
                        time.sleep(0.2)

                    interactive = _check_temporal_invariants(page, errs, viewport_w, step_tag)

                assert len(visited_tabs) == len(TABS), (
                    f"Bombadil explorer did not visit all 5 tabs: {visited_tabs}"
                )
                print(
                    f"[PASS] Bombadil-style explorer ({viewport_w}x{viewport_h}, {theme_tag}, seed={seed}, "
                    f"{steps} steps, tabs={sorted(visited_tabs)}, 0 invariant violations)"
                )
            except Exception as exc:
                print(
                    f"[FAIL] Bombadil-style explorer ({viewport_w}x{viewport_h}, {theme_tag}, seed={seed}): {exc}\n"
                    f"Last 12 trace actions:\n  " + "\n  ".join(trace[-12:])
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
        (360, 800, 501, 65, False),
        (360, 800, 502, 65, True),
        (412, 915, 601, 70, False),
        (412, 915, 602, 70, True),
    ]
    total_steps = sum(c[3] for c in configs)
    for vw, vh, seed, steps, dark in configs:
        run_exploration(vw, vh, seed, steps, start_in_dark=dark)
    print(
        f"ALL BOMBADIL-STYLE 5-TAB LIGHT & DARK EXPLORATION RUNS PASSED ({total_steps} total steps)."
    )


if __name__ == "__main__":
    run_all()
