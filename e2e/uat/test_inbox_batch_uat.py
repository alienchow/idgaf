"""Gate 2 Live Playwright UAT Suite for Coach AI Inbox + Bulk Deep-Link (`batch`) + Confirmation Gate.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-01: Clean-State Coach AI Inbox Zero across `390x844` Light, `360x800` Light, and
  `360x800` Dark:
  - Dashboard Coach AI tile shows `All Caught Up` / `Inbox clear · Tap` (zero fake `Deload Ready`).
  - Coach AI screen shows `All caught up` (`coach-inbox-empty`), zero fake `Deload Proposal` /
    `Apply Deload & Start` button, 0 pending proposals in audit log.
  - Tool schema exposes all 28 commands including `batch` and `ignore_proposal`.
- UAT-02: Bulk 3 `propose_adjustment` Proposals via `window.IronIQAgent.execute('batch', ...)`
  in ONE call (no double confirmation!) across `390x844` Light (array `ops`), `360x800` Dark
  (JSON string `ops`), and `360x800` Light:
  - Dashboard Coach AI tile updates to `3 Unread` / `Tap to review inbox`.
  - Coach AI Inbox renders 3 unread notification cards + `Mark all read` button.
  - Every `Approve` / `Reject` / `Ignore` / `Mark all read` button has >= 44dp height and fits
    within viewport bounds; ZERO duplicate pending `Approve` / `Reject` buttons in Audit Log.
  - UI click Approve 1 -> override applied, Audit Log shows `Applied` + `Revert Change` (>= 44dp).
  - UI click Reject 1 -> rejected without override, Audit Log shows `Rejected`, `Mark all read`
    hides when unread drops to 1.
  - UI click Ignore (mark as read) 1 -> Inbox returns to `All caught up` (NEVER respawns another
    proposal or fake Deload Proposal!), Audit Log shows `Ignored`.
  - `page.reload()` persistence: Inbox stays `All caught up`, Dashboard stays `All Caught Up`,
    Audit Log retains `Applied`, `Rejected`, `Ignored`, and active override persists.
  - `Mark all read` flow: send 2 proposals in 1 batch -> click `Mark all read` -> returns to
    `All caught up` and persists across `page.reload()`.
- UAT-03A (`390x844` Light -> Dark -> Light): Mutating Bulk Deep Link (`idgaf://agent/batch?ops=...`)
  via Agent Command Console UI:
  - Submitting 4 mutating ops (`switch_routine`, `update_routine_exercise`, `add_routine_exercise`,
    `update_settings`) DOES NOT mutate state yet! Canvas stays Light, routine/settings unchanged.
  - Queues a `Bulk Update Proposal (4 actions)` card in Coach AI Inbox with bullet previews;
    survives `page.reload()` still unapplied.
  - Tapping **Approve** in UI applies all 4 mutations (Dark Mode canvas RGB < 45, Full Body active,
    Leg Press 5x12 150s, Hammer Curl added, `lb`, AI off), promotes parent `batch` entry to
    `agentAuditLog[0]`, returns Inbox to `All caught up`, and persists across `page.reload()`.
  - Logs a real post-batch workout via UI, then taps **Revert Change** (`>= 44dp`) on the batch
    Audit Log entry -> restores pre-batch Light theme, routine, exercises, and settings, marks
    parent + all 4 child audit entries `reverted`, **preserves the post-batch workout**, and
    persists across `page.reload()`.
- UAT-03B (`360x800` Dark): Bridge `window.IronIQAgent.handleDeepLink('idgaf://agent/batch?...')`:
  - Reject pending mutating batch via UI -> zero mutations, Inbox Zero, Audit Log `Rejected`.
  - Ignore pending mutating batch via UI -> zero mutations, Inbox Zero, Audit Log `Ignored`, persists reload.
  - Approve 4-op mutating batch (`switch_routine`, `update_routine_exercise`, `apply_routine_swap`,
    `update_settings`) -> applies, persists reload, 1-tap `Revert Change` restores all 4.
  - Pure read-only batch (`get_state`, `get_profile`, `get_physique_targets`) executes immediately
    with zero Inbox card created.
  - `stopOnError=true` on queued mutating batch halts on first error without running trailing op.
  - 12-op mutating batch renders `+ 7 more actions` cleanly at `360x800` Dark with zero overflow,
    promotes parent `batch` entry to index 0 after Approve, and marks all 12 children `reverted` on Revert.
- UAT-04: Security & Fail-Fast Rejections (bridge + deep link):
  - Nested `batch`, `approve_proposal` inside `batch`, `>25` ops, empty `ops`, unknown command,
    unknown op key, `__proto__` / `' __proto__ '` / `constructor` / nested `prototype` /
    sibling `__proto__` / `"reason\\u0000"`, depth > 32, oversized URI > 8192, legacy `ironiq://`
    all rejected fail-fast with zero state mutation.
  - Valid long read-only batch URI (>1024..<=8192) succeeds immediately.
- UAT-05: Bombadil-style randomized Inbox + Bulk Confirmation + Revert invariant sweep across
  all 5 tabs in `360x800` Dark and `390x844` Light with zero console/page/Flutter/HTTP/overflow errors.
"""

import json
import random
import sys
import time
import urllib.parse
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
from uat_helpers import (
    agent_exec,
    agent_exec_json_str,
    assert_no_horizontal_overflow,
    assert_no_runtime_errors,
    attach_error_listeners,
    dump_semantics,
    get_base_url,
    get_persisted_snapshot,
    launch_browser,
    page_semantics_text,
    sample_screenshot_rgb,
    scroll_down,
    tap,
    wait_for_app_ready,
)


def _handle_deep_link(page, raw_uri: str):
    raw = page.evaluate(
        "async (uri) => await window.IronIQAgent.handleDeepLink(uri)",
        raw_uri,
    )
    assert isinstance(raw, str), f"Expected JSON string from handleDeepLink, got {type(raw)}"
    return json.loads(raw)


def _get_schema(page):
    raw = page.evaluate("() => window.IronIQAgent.getSchema()")
    assert isinstance(raw, str), f"Expected JSON string from getSchema, got {type(raw)}"
    return json.loads(raw)


def _go_tab(page, tab_name: str, viewport_w: int, label: str = ""):
    tap(page.get_by_role("tab", name=tab_name).first)
    time.sleep(0.35)
    assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _scroll_top(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(12):
        page.mouse.wheel(0, -600)
        time.sleep(0.03)
    time.sleep(0.15)


def _find_semantics_nodes(page, predicate):
    nodes = dump_semantics(page)
    return [n for n in nodes if predicate(n)]


def _assert_button_touch_target(page, label_substring: str, viewport_w: int, min_h: float = 43.0):
    nodes = _find_semantics_nodes(
        page,
        lambda n: n["role"] == "button"
        and (label_substring in n["label"] or label_substring in n["text"]),
    )
    assert nodes, f"Expected button matching '{label_substring}' in semantics tree"
    node = nodes[0]
    rect = node["rect"]
    assert rect["h"] >= min_h, (
        f"Button '{label_substring}' height {rect['h']}px < {min_h}px minimum touch target: {node}"
    )
    assert rect["x"] >= -1 and rect["right"] <= viewport_w + 2, (
        f"Button '{label_substring}' overflows viewport width {viewport_w}: {node}"
    )
    return node


def _find_button_by_scroll(page, label_substring: str, viewport_w: int, viewport_h: int, max_steps: int = 10):
    for _ in range(max_steps):
        nodes = _find_semantics_nodes(
            page,
            lambda n: n["role"] == "button"
            and (label_substring in n["label"] or label_substring in n["text"]),
        )
        if nodes:
            return nodes[0]
        scroll_down(page, viewport_w, viewport_h, steps=1, delta=300)
        time.sleep(0.12)
    return None


def _collect_full_page_text(page, viewport_w: int, viewport_h: int, steps: int = 6) -> str:
    _scroll_top(page, viewport_w, viewport_h)
    chunks = []
    for i in range(steps):
        chunks.append(page_semantics_text(page))
        if i < steps - 1:
            scroll_down(page, viewport_w, viewport_h, steps=1, delta=320)
            time.sleep(0.1)
    return "\n".join(chunks)


def _assert_no_legacy_deload(text: str, label: str):
    for forbidden in ("Deload Proposal", "Apply Deload & Start", "Deload Ready"):
        assert forbidden not in text, (
            f"[{label}] Forbidden legacy deload text '{forbidden}' appeared in UI!"
        )
    for bad_num in ("NaN", "Infinity"):
        assert bad_num not in text, f"[{label}] Malformed numeric token '{bad_num}' in UI!"


def _make_three_proposals(page):
    """Builds 3 safe proposals using each exercise's real on-device baseline so ±25% clamp passes."""
    specs = [
        ("ex_barbell_bench_press", 8, 0.92, "Bench press shoulder recovery trim"),
        ("ex_barbell_back_squat", 8, 0.95, "Squat fatigue micro-deload"),
        ("ex_barbell_row", 10, 0.94, "Row form refinement target"),
    ]
    ops = []
    expected_weights = {}
    for ex_id, reps, mult, reason in specs:
        pred = agent_exec(page, "get_prediction", {"exerciseId": ex_id, "desiredReps": reps})
        assert pred["ok"], f"get_prediction failed for {ex_id}: {pred}"
        base_w = float(pred["data"]["recommendedWeightKg"])
        target_w = round((base_w * mult) / 2.5) * 2.5  # nearest 2.5 kg barbell increment
        if target_w <= 0:
            target_w = 20.0
        ops.append(
            {
                "command": "propose_adjustment",
                "args": {
                    "exerciseId": ex_id,
                    "weightKg": target_w,
                    "reps": reps,
                    "reason": reason,
                },
            }
        )
        expected_weights[ex_id] = (target_w, reps)
    return ops, expected_weights


def _run_inbox_lifecycle_test(
    browser,
    base_url: str,
    *,
    viewport_w: int,
    viewport_h: int,
    theme_mode: str,
    pass_ops_as_json_string: bool,
):
    label = f"{viewport_w}x{viewport_h}/{theme_mode}"
    print(f"\n=== UAT-01 + UAT-02: Inbox Zero & 3-Proposal Bulk Lifecycle ({label}) ===")

    ctx = browser.new_context(
        viewport={"width": viewport_w, "height": viewport_h},
        device_scale_factor=2,
    )
    page = ctx.new_page()
    err_state = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        if theme_mode == "dark":
            res_theme = agent_exec(page, "update_settings", {"themeMode": "dark"})
            assert res_theme["ok"], f"[{label}] Failed to enable dark mode: {res_theme}"
            time.sleep(0.4)
            rgb = sample_screenshot_rgb(page, 8, 8)
            assert max(rgb) < 45, f"[{label}] Expected dark canvas RGB < 45, got {rgb}"
            print(f"  [OK] Dark theme verified (canvas pixel RGB={rgb})")
        else:
            rgb = sample_screenshot_rgb(page, 8, 8)
            assert min(rgb) > 215, f"[{label}] Expected light canvas RGB > 215, got {rgb}"
            print(f"  [OK] Light theme verified (canvas pixel RGB={rgb})")

        # 1. Verify schema exposes all 28 commands including batch & ignore_proposal
        schemas = _get_schema(page)
        cmd_names = {s["name"] for s in schemas}
        assert len(schemas) == 28, f"[{label}] Expected 28 tool schemas, got {len(schemas)}"
        assert "batch" in cmd_names and "ignore_proposal" in cmd_names
        print(f"  [OK] Schema verified ({len(schemas)} commands, includes batch & ignore_proposal)")

        # 2. Dashboard clean state: Coach AI tile says All Caught Up, zero Deload Ready
        dash_text = page_semantics_text(page)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/dashboard-clean")
        _assert_no_legacy_deload(dash_text, f"{label}/dashboard-clean")
        assert "All Caught Up" in dash_text and "Inbox clear" in dash_text
        print("  [OK] Dashboard Coach AI tile clean state: 'All Caught Up' / 'Inbox clear · Tap'")

        # Tap Dashboard Coach AI tile directly to verify it navigates to Coach tab
        tap(page.get_by_text("All Caught Up").first)
        time.sleep(0.4)

        # 3. Coach AI Inbox Zero on clean state
        coach_text = page_semantics_text(page)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/coach-clean")
        _assert_no_legacy_deload(coach_text, f"{label}/coach-clean")
        assert "Coach AI" in coach_text and "Inbox" in coach_text
        assert "All caught up" in coach_text and "No pending Coach AI proposals" in coach_text
        assert "Mark all read" not in coach_text
        approve_btns = _find_semantics_nodes(
            page, lambda n: n["role"] == "button" and "Approve" in (n["label"] + n["text"])
        )
        assert len(approve_btns) == 0
        print("  [OK] Coach AI Inbox Zero verified (zero fake Deload Proposal button)")

        # 4. Send 3 propose_adjustment ops in ONE bulk batch call (executes directly without double confirmation!)
        ops, expected_weights = _make_three_proposals(page)
        batch_payload = {"ops": json.dumps(ops) if pass_ops_as_json_string else ops}
        batch_res = agent_exec(page, "batch", batch_payload)
        assert batch_res["ok"], f"[{label}] Bulk 3-proposal batch failed: {batch_res}"
        bdata = batch_res["data"]
        assert not bdata.get("queuedForApproval"), (
            f"[{label}] propose_adjustment-only batch must NOT double-confirm: {bdata}"
        )
        assert bdata["total"] == 3 and bdata["executed"] == 3 and bdata["succeeded"] == 3 and bdata["failed"] == 0
        results = bdata["results"]
        id_approve = results[0]["auditId"]
        id_reject = results[1]["auditId"]
        id_ignore = results[2]["auditId"]
        assert len({id_approve, id_reject, id_ignore}) == 3
        time.sleep(0.4)
        print(
            f"  [OK] Sent 3 proposals directly in ONE batch ({'JSON string' if pass_ops_as_json_string else 'array'}): "
            f"{id_approve}, {id_reject}, {id_ignore}"
        )

        # Check Dashboard shows '3 Unread' / 'Tap to review inbox'
        _go_tab(page, "Workout", viewport_w, f"{label}/dashboard-3unread")
        dash_3_text = page_semantics_text(page)
        _assert_no_legacy_deload(dash_3_text, f"{label}/dashboard-3unread")
        assert "3 Unread" in dash_3_text and "Tap to review inbox" in dash_3_text
        print("  [OK] Dashboard Coach AI tile shows '3 Unread' / 'Tap to review inbox'")

        # Return to Coach tab and verify 3 Inbox cards + touch targets + NO duplicate Audit Log buttons
        _go_tab(page, "Coach", viewport_w, f"{label}/coach-3unread")
        _scroll_top(page, viewport_w, viewport_h)
        inbox_text = page_semantics_text(page)
        _assert_no_legacy_deload(inbox_text, f"{label}/coach-3unread")
        assert "3 unread" in inbox_text and "Mark all read" in inbox_text
        assert "Bench press shoulder recovery trim" in inbox_text
        assert "Squat fatigue micro-deload" in inbox_text
        assert "Row form refinement target" in inbox_text

        _assert_button_touch_target(page, "Mark all read", viewport_w, min_h=43.0)
        for pid in (id_approve, id_reject, id_ignore):
            _assert_button_touch_target(page, f"Approve proposal {pid}", viewport_w, min_h=43.0)
            _assert_button_touch_target(page, f"Reject proposal {pid}", viewport_w, min_h=43.0)
            _assert_button_touch_target(
                page, f"Mark proposal {pid} as read and ignore", viewport_w, min_h=43.0
            )

        # Scan full scroll height to confirm 0 duplicate pending Approve/Reject buttons in Audit Log
        seen_approve_labels = set()
        seen_reject_labels = set()
        for scroll_step in range(7):
            for n in dump_semantics(page):
                if n["role"] == "button":
                    combined = f"{n['label']}|{n['text']}"
                    if "Approve" in combined:
                        seen_approve_labels.add(n["label"] or n["text"])
                    if "Reject" in combined:
                        seen_reject_labels.add(n["label"] or n["text"])
            if scroll_step < 6:
                scroll_down(page, viewport_w, viewport_h, steps=1, delta=300)
                time.sleep(0.12)
        assert seen_approve_labels == {f"Approve proposal {pid}" for pid in (id_approve, id_reject, id_ignore)}
        assert seen_reject_labels == {f"Reject proposal {pid}" for pid in (id_approve, id_reject, id_ignore)}
        print("  [OK] 3 Inbox cards verified: 44dp touch targets, viewport fit, 0 duplicate Audit Log buttons")

        # 5. Action 1: APPROVE proposal #1
        _scroll_top(page, viewport_w, viewport_h)
        tap(page.get_by_role("button", name=f"Approve proposal {id_approve}").first)
        time.sleep(0.45)

        after_approve_text = page_semantics_text(page)
        assert "2 unread" in after_approve_text and "Active Overrides" in after_approve_text
        state_after_approve = agent_exec(page, "get_state")
        bench_ov = state_after_approve["data"].get("activeOverrides", {}).get("ex_barbell_bench_press")
        assert bench_ov
        exp_w, exp_r = expected_weights["ex_barbell_bench_press"]
        assert abs(float(bench_ov["weightKg"]) - exp_w) < 0.01 and int(bench_ov["reps"]) == exp_r

        revert_found = _find_button_by_scroll(page, f"Revert agent action {id_approve}", viewport_w, viewport_h)
        assert revert_found is not None and revert_found["rect"]["h"] >= 43.0
        assert revert_found["rect"]["right"] <= viewport_w + 2
        print(f"  [OK] Approved {id_approve} -> override applied ({exp_w}kg x {exp_r}), Revert Change >= 44dp")

        # 6. Action 2: REJECT proposal #2
        _scroll_top(page, viewport_w, viewport_h)
        tap(page.get_by_role("button", name=f"Reject proposal {id_reject}").first)
        time.sleep(0.45)
        after_reject_text = page_semantics_text(page)
        assert "1 unread" in after_reject_text and "Mark all read" not in after_reject_text
        assert not agent_exec(page, "get_state")["data"].get("activeOverrides", {}).get("ex_barbell_back_squat")
        print(f"  [OK] Rejected {id_reject} -> 1 unread left, 'Mark all read' hidden, no squat override")

        # 7. Action 3: IGNORE (mark as read) proposal #3
        tap(page.get_by_role("button", name=f"Mark proposal {id_ignore} as read and ignore").first)
        time.sleep(0.45)
        after_ignore_text = page_semantics_text(page)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/coach-after-ignore")
        _assert_no_legacy_deload(after_ignore_text, f"{label}/coach-after-ignore")
        assert "All caught up" in after_ignore_text and "No pending Coach AI proposals" in after_ignore_text

        log_res = agent_exec(page, "get_audit_log", {"limit": 20})
        by_id = {e["id"]: e for e in log_res["data"]["entries"]}
        assert by_id[id_approve]["status"] == "applied"
        assert by_id[id_reject]["status"] == "rejected"
        assert by_id[id_ignore]["status"] == "ignored"
        assert not [e for e in log_res["data"]["entries"] if e["status"] == "proposed"]

        full_audit_text = _collect_full_page_text(page, viewport_w, viewport_h, steps=5)
        assert "Ignored" in full_audit_text and "Rejected" in full_audit_text and "Applied" in full_audit_text
        print(f"  [OK] Ignored {id_ignore} -> Inbox returned to 'All caught up', never respawned")

        # 8. Reload persistence check!
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        dash_reload_text = page_semantics_text(page)
        _assert_no_legacy_deload(dash_reload_text, f"{label}/dashboard-after-reload")
        assert "All Caught Up" in dash_reload_text

        _go_tab(page, "Coach", viewport_w, f"{label}/coach-after-reload")
        coach_reload_text = page_semantics_text(page)
        _assert_no_legacy_deload(coach_reload_text, f"{label}/coach-after-reload")
        assert "All caught up" in coach_reload_text and "Active Overrides" in coach_reload_text

        log_reload = agent_exec(page, "get_audit_log", {"limit": 20})
        by_id_reload = {e["id"]: e for e in log_reload["data"]["entries"]}
        assert by_id_reload[id_approve]["status"] == "applied"
        assert by_id_reload[id_reject]["status"] == "rejected"
        assert by_id_reload[id_ignore]["status"] == "ignored"
        assert not [e for e in log_reload["data"]["entries"] if e["status"] == "proposed"]
        print("  [OK] Reload persistence verified: Inbox Zero + Applied/Rejected/Ignored intact")

        # 9. 'Mark all read' flow with 2 proposals + reload persistence
        batch_2 = agent_exec(page, "batch", {"ops": [ops[1], ops[2]]})
        assert batch_2["ok"] and batch_2["data"]["succeeded"] == 2
        m_id_1 = batch_2["data"]["results"][0]["auditId"]
        m_id_2 = batch_2["data"]["results"][1]["auditId"]
        time.sleep(0.35)
        _scroll_top(page, viewport_w, viewport_h)
        assert "2 unread" in page_semantics_text(page)
        tap(page.get_by_role("button", name="Mark all read").first)
        time.sleep(0.45)

        after_mark_all = page_semantics_text(page)
        _assert_no_legacy_deload(after_mark_all, f"{label}/after-mark-all-read")
        assert "All caught up" in after_mark_all

        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        _go_tab(page, "Coach", viewport_w, f"{label}/after-mark-all-reload")
        assert "All caught up" in page_semantics_text(page)
        log_mark_reload = agent_exec(page, "get_audit_log", {"limit": 20})
        by_id_mark_reload = {e["id"]: e for e in log_mark_reload["data"]["entries"]}
        assert by_id_mark_reload[m_id_1]["status"] == "ignored"
        assert by_id_mark_reload[m_id_2]["status"] == "ignored"
        print("  [OK] 'Mark all read' cleared 2 proposals -> 'All caught up' & persisted across reload")

        assert_no_runtime_errors(err_state, f"UAT-01/02 ({label})")
    finally:
        ctx.close()


def _log_quick_workout_via_ui(page, viewport_w: int, viewport_h: int, label: str) -> int:
    """Starts, completes 1 set, and finishes a real workout via UI so post-batch session preservation is tested E2E."""
    before_count = int(agent_exec(page, "get_state")["data"]["sessionCount"])
    _go_tab(page, "Workout", viewport_w, f"{label}/workout-log")
    _scroll_top(page, viewport_w, viewport_h)
    # Tap Start Workout CTA on Dashboard
    start_btn = page.get_by_role("button", name="Start Workout").first
    if start_btn.count() == 0:
        start_btn = page.locator("flt-semantics[role='button']").filter(has_text="Start").first
    tap(start_btn)
    time.sleep(0.5)
    # Finish workout immediately via Finish button -> confirm dialog
    finish_btn = page.get_by_role("button", name="Finish").first
    tap(finish_btn)
    time.sleep(0.35)
    # Confirmation dialog button ("Finish Workout" or "Finish")
    confirm_btns = _find_semantics_nodes(
        page,
        lambda n: n["role"] == "button"
        and any(k in (n["label"] + " " + n["text"]) for k in ("Finish Workout", "Save Workout", "Complete")),
    )
    if confirm_btns:
        target_label = confirm_btns[-1]["label"] or confirm_btns[-1]["text"]
        tap(page.get_by_role("button", name=target_label).last)
        time.sleep(0.5)
    else:
        # Fallback if Finish directly finishes or uses "Finish" in dialog
        dlg_finish = page.get_by_role("button", name="Finish").last
        if dlg_finish.count() > 0:
            tap(dlg_finish)
            time.sleep(0.5)
    # Dismiss any summary sheet if present
    for close_name in ("Done", "Back to Dashboard", "Close"):
        c = page.get_by_role("button", name=close_name).first
        if c.count() > 0:
            tap(c)
            time.sleep(0.35)
            break
    after_count = int(agent_exec(page, "get_state")["data"]["sessionCount"])
    assert after_count == before_count + 1, (
        f"[{label}] Expected sessionCount to increment {before_count} -> {before_count + 1}, got {after_count}"
    )
    return after_count


def _run_bulk_deeplink_console_confirmation_and_revert_test(browser, base_url: str):
    """UAT-03A: Mutating idgaf://agent/batch?ops=... via Console -> Inbox Confirm -> Apply -> Post-Batch Workout -> 1-Tap Revert."""
    viewport_w, viewport_h = 390, 844
    label = "390x844/Light->Dark->Light/Console-Confirm-Revert"
    print(f"\n=== UAT-03A: Console Bulk Deep Link Confirmation Gate + 1-Tap Revert ({label}) ===")

    ctx = browser.new_context(
        viewport={"width": viewport_w, "height": viewport_h},
        device_scale_factor=2,
    )
    page = ctx.new_page()
    err_state = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        initial_state = agent_exec(page, "get_state")["data"]
        initial_routine_id = initial_state["activeRoutineId"]
        initial_snap = get_persisted_snapshot(page)
        orig_lp = next(
            ex
            for r in initial_snap["routines"]
            if r["id"] == "routine_full_body"
            for d in r["days"]
            if d["id"] == "day_fb_1"
            for ex in d["exercises"]
            if ex["exerciseId"] == "ex_leg_press"
        )
        orig_lp_sets, orig_lp_reps, orig_lp_rest = (
            orig_lp["targetSets"],
            orig_lp["targetReps"],
            orig_lp["restSeconds"],
        )

        _go_tab(page, "Coach", viewport_w, label)

        # Expand Agent Command Console
        scroll_down(page, viewport_w, viewport_h, steps=6, delta=400)
        time.sleep(0.25)
        tap(page.get_by_text("Agent Command Console").first)
        time.sleep(0.4)
        scroll_down(page, viewport_w, viewport_h, steps=6, delta=400)
        time.sleep(0.25)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/console-open")

        ops = [
            {"command": "switch_routine", "args": {"routineId": "routine_full_body"}},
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
            {
                "command": "add_routine_exercise",
                "args": {
                    "routineId": "routine_full_body",
                    "dayId": "day_fb_2",
                    "exerciseId": "ex_hammer_curl",
                    "targetSets": 3,
                    "targetReps": 12,
                    "restSeconds": 60,
                },
            },
            {
                "command": "update_settings",
                "args": {
                    "weightUnit": "lb",
                    "themeMode": "dark",
                    "aiRecommendationsEnabled": False,
                },
            },
        ]
        encoded_ops = urllib.parse.quote(json.dumps(ops, separators=(",", ":")), safe="")
        deep_link = f"idgaf://agent/batch?actor=console-bulk&ops={encoded_ops}"

        dl_input = page.get_by_role("textbox", name="Deep Link (idgaf://agent/...)").first
        dl_input.wait_for(state="attached", timeout=10000)
        dl_input.evaluate("el => { el.focus(); el.click(); }")
        time.sleep(0.15)
        page.keyboard.press("Control+a")
        page.keyboard.press("Backspace")
        page.keyboard.insert_text(deep_link)
        time.sleep(0.25)
        assert dl_input.input_value() == deep_link

        tap(page.get_by_role("button", name="Run Deep Link").first)
        time.sleep(0.55)

        # 1. CRITICAL: Before confirmation, ZERO mutations may have occurred!
        rgb_before = sample_screenshot_rgb(page, 8, 8)
        assert min(rgb_before) > 215, (
            f"[{label}] Security regression! Batch mutated theme BEFORE user confirmation: RGB={rgb_before}"
        )
        state_before = agent_exec(page, "get_state")["data"]
        assert state_before["activeRoutineId"] == initial_routine_id
        assert state_before["weightUnit"] == "kg"
        assert state_before["themeMode"] == "light"
        snap_before = get_persisted_snapshot(page)
        assert snap_before["aiRecommendationsEnabled"] is True

        audit_queued = agent_exec(page, "get_audit_log", {"limit": 10})["data"]["entries"]
        batch_entry = next(e for e in audit_queued if e["action"] == "batch" and e["status"] == "proposed")
        batch_id = batch_entry["id"]
        assert batch_entry["actor"] == "console-deeplink"
        print(f"  [OK] Mutating Console deep link queued for confirmation ({batch_id}) with ZERO premature mutations")

        # 2. Verify Coach Inbox renders 'Bulk Update Proposal (4 actions)' with preview + >=44dp buttons
        _scroll_top(page, viewport_w, viewport_h)
        inbox_text = page_semantics_text(page)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/inbox-batch-card")
        assert "1 unread" in inbox_text
        assert "Bulk Update Proposal (4 actions)" in inbox_text, (
            f"[{label}] Missing 'Bulk Update Proposal (4 actions)' title:\n{inbox_text}"
        )
        assert "routine_full_body" in inbox_text or "Full Body" in inbox_text
        _assert_button_touch_target(page, f"Approve proposal {batch_id}", viewport_w, min_h=43.0)
        _assert_button_touch_target(page, f"Reject proposal {batch_id}", viewport_w, min_h=43.0)
        _assert_button_touch_target(
            page, f"Mark proposal {batch_id} as read and ignore", viewport_w, min_h=43.0
        )

        # Reload BEFORE approving -> confirm queued proposal persists & still has not mutated state
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert "1 Unread" in page_semantics_text(page)
        assert min(sample_screenshot_rgb(page, 8, 8)) > 215
        _go_tab(page, "Coach", viewport_w, f"{label}/inbox-batch-reload-before-approve")
        assert "Bulk Update Proposal (4 actions)" in page_semantics_text(page)
        print("  [OK] Queued Bulk Update Proposal (4 actions) card & reload persistence verified before Approve")

        # 3. Tap APPROVE in UI -> all 4 mutations execute + Dark Mode + Audit Log index 0 promotion!
        tap(page.get_by_role("button", name=f"Approve proposal {batch_id}").first)
        time.sleep(0.65)

        rgb_after = sample_screenshot_rgb(page, 8, 8)
        assert max(rgb_after) < 45, f"[{label}] Expected dark canvas after Approve, got RGB={rgb_after}"
        assert "All caught up" in page_semantics_text(page), (
            f"[{label}] Inbox did not return to 'All caught up' after approving batch"
        )

        state_after = agent_exec(page, "get_state")["data"]
        assert state_after["activeRoutineId"] == "routine_full_body"
        assert state_after["weightUnit"] == "lb"
        assert state_after["themeMode"] == "dark"
        snap_after = get_persisted_snapshot(page)
        assert snap_after["aiRecommendationsEnabled"] is False
        fb_after = next(r for r in snap_after["routines"] if r["id"] == "routine_full_body")
        lp_after = next(
            ex for d in fb_after["days"] if d["id"] == "day_fb_1"
            for ex in d["exercises"] if ex["exerciseId"] == "ex_leg_press"
        )
        assert lp_after["targetSets"] == 5 and lp_after["targetReps"] == 12 and lp_after["restSeconds"] == 150
        hc_after = [
            ex for d in fb_after["days"] if d["id"] == "day_fb_2"
            for ex in d["exercises"] if ex["exerciseId"] == "ex_hammer_curl"
        ]
        assert len(hc_after) == 1

        # Verify parent batch entry promoted to index 0 of Audit Log and does NOT embed sessions in previousState
        audit_after = agent_exec(page, "get_audit_log", {"limit": 20})["data"]["entries"]
        assert audit_after[0]["id"] == batch_id, (
            f"[{label}] Approved batch must be promoted to auditLog[0], got {audit_after[0]}"
        )
        assert audit_after[0]["status"] == "applied"
        child_actions = {e["action"] for e in audit_after[1:5]}
        assert child_actions == {
            "switch_routine",
            "update_routine_exercise",
            "add_routine_exercise",
            "update_settings",
        }
        batch_snap_entry = next(e for e in snap_after["agentAuditLog"] if e["id"] == batch_id)
        prev_state = batch_snap_entry.get("previousState") or {}
        assert "sessions" not in prev_state and "snapshotJson" not in prev_state, (
            f"[{label}] previousState must use compact domain snapshot (no sessions bloat): {list(prev_state.keys())}"
        )
        child_ids = prev_state.get("childAuditIds", [])
        assert len(child_ids) == 4, f"[{label}] Expected 4 childAuditIds in batch previousState: {child_ids}"
        print("  [OK] UI Approve applied all 4 mutations, switched to Dark Mode, promoted batch to auditLog[0]")

        # Reload persistence after Approve
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert max(sample_screenshot_rgb(page, 8, 8)) < 45
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == "routine_full_body"
        print("  [OK] Approved bulk mutations persisted across reload")

        # 4. Log a real workout AFTER approving the batch to verify 1-tap batch revert preserves it!
        post_workout_count = _log_quick_workout_via_ui(page, viewport_w, viewport_h, label)
        print(f"  [OK] Logged post-batch workout via UI (sessionCount={post_workout_count})")

        # 5. Navigate to Coach -> click 1-tap Revert Change on the top batch Audit Log entry!
        _go_tab(page, "Coach", viewport_w, f"{label}/before-revert")
        _scroll_top(page, viewport_w, viewport_h)
        revert_btn = _find_button_by_scroll(page, f"Revert agent action {batch_id}", viewport_w, viewport_h)
        assert revert_btn is not None and revert_btn["rect"]["h"] >= 43.0
        tap(page.get_by_role("button", name=f"Revert agent action {batch_id}").first)
        time.sleep(0.65)

        # Verify Light theme + ALL 4 mutations undone + post-batch workout PRESERVED + child entries reverted!
        rgb_reverted = sample_screenshot_rgb(page, 8, 8)
        assert min(rgb_reverted) > 215, (
            f"[{label}] Expected Light canvas restored after batch revert, got RGB={rgb_reverted}"
        )
        state_rev = agent_exec(page, "get_state")["data"]
        assert state_rev["activeRoutineId"] == initial_routine_id
        assert state_rev["weightUnit"] == "kg"
        assert state_rev["themeMode"] == "light"
        assert int(state_rev["sessionCount"]) == post_workout_count, (
            f"[{label}] CRITICAL: Batch revert wiped post-batch workout! "
            f"Expected {post_workout_count}, got {state_rev['sessionCount']}"
        )
        snap_rev = get_persisted_snapshot(page)
        assert snap_rev["aiRecommendationsEnabled"] is True
        fb_rev = next(r for r in snap_rev["routines"] if r["id"] == "routine_full_body")
        lp_rev = next(
            ex for d in fb_rev["days"] if d["id"] == "day_fb_1"
            for ex in d["exercises"] if ex["exerciseId"] == "ex_leg_press"
        )
        assert (
            lp_rev["targetSets"] == orig_lp_sets
            and lp_rev["targetReps"] == orig_lp_reps
            and lp_rev["restSeconds"] == orig_lp_rest
        )
        hc_rev = [
            ex for d in fb_rev["days"] if d["id"] == "day_fb_2"
            for ex in d["exercises"] if ex["exerciseId"] == "ex_hammer_curl"
        ]
        assert len(hc_rev) == 0, f"[{label}] Hammer curl was not removed by batch revert!"

        audit_rev = agent_exec(page, "get_audit_log", {"limit": 20})["data"]["entries"]
        by_id_rev = {e["id"]: e for e in audit_rev}
        assert by_id_rev[batch_id]["status"] == "reverted"
        for cid in child_ids:
            assert by_id_rev[cid]["status"] == "reverted", (
                f"[{label}] Child audit entry {cid} not marked reverted: {by_id_rev[cid]}"
            )

        # Reload persistence after Revert
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        assert min(sample_screenshot_rgb(page, 8, 8)) > 215
        state_rev_reload = agent_exec(page, "get_state")["data"]
        assert state_rev_reload["activeRoutineId"] == initial_routine_id
        assert int(state_rev_reload["sessionCount"]) == post_workout_count
        print(
            "  [OK] 1-tap Revert Change restored all 4 pre-batch mutations, marked parent + 4 children reverted, "
            "PRESERVED post-batch workout, and persisted across reload!"
        )

        assert_no_runtime_errors(err_state, label)
    finally:
        ctx.close()


def _run_bridge_confirmation_12op_and_security_test(browser, base_url: str):
    """UAT-03B + UAT-04: Bridge handleDeepLink confirmation (Reject/Ignore/Approve/Revert), read-only immediate, 12-op promotion, stopOnError, Security."""
    viewport_w, viewport_h = 360, 800
    label = "360x800/Dark/Bridge-Confirm-Security"
    print(f"\n=== UAT-03B + UAT-04: Bridge Bulk Confirmation, 12-Op Promotion & Security ({label}) ===")

    ctx = browser.new_context(
        viewport={"width": viewport_w, "height": viewport_h},
        device_scale_factor=2,
    )
    page = ctx.new_page()
    err_state = attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)

        # Switch to Dark mode first so all UI checks run in 360x800 Dark
        assert agent_exec(page, "update_settings", {"themeMode": "dark"})["ok"]
        time.sleep(0.35)
        assert max(sample_screenshot_rgb(page, 8, 8)) < 45

        initial_routine_id = agent_exec(page, "get_state")["data"]["activeRoutineId"]

        # 1. Pure read-only batch executes IMMEDIATELY without creating an Inbox card
        ro_ops = [
            {"command": "get_state", "args": {}},
            {"command": "get_profile", "args": {}},
            {"command": "get_physique_targets", "args": {}},
        ]
        ro_uri = (
            "idgaf://agent/batch?ops="
            + urllib.parse.quote(json.dumps(ro_ops, separators=(",", ":")), safe="")
        )
        ro_res = _handle_deep_link(page, ro_uri)
        assert ro_res["ok"] and not ro_res["data"].get("queuedForApproval")
        assert ro_res["data"]["total"] == 3 and ro_res["data"]["succeeded"] == 3
        _go_tab(page, "Coach", viewport_w, f"{label}/readonly-check")
        assert "All caught up" in page_semantics_text(page)
        print("  [OK] Pure read-only batch (3 ops) executed immediately with zero Inbox card")

        # 2. REJECT a pending mutating batch via UI -> zero state mutations
        rej_ops = [
            {"command": "switch_routine", "args": {"routineId": "routine_hotel_travel"}},
            {"command": "update_settings", "args": {"weightUnit": "lb"}},
        ]
        rej_uri = (
            "idgaf://agent/batch?actor=mobile-coach&ops="
            + urllib.parse.quote(json.dumps(rej_ops, separators=(",", ":")), safe="")
        )
        rej_res = _handle_deep_link(page, rej_uri)
        assert rej_res["ok"] and rej_res["data"]["queuedForApproval"] is True
        assert rej_res["data"]["requiresConfirmation"] is True
        rej_id = rej_res["auditId"]
        time.sleep(0.3)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == initial_routine_id
        _scroll_top(page, viewport_w, viewport_h)
        assert "Bulk Update Proposal (2 actions)" in page_semantics_text(page)
        tap(page.get_by_role("button", name=f"Reject proposal {rej_id}").first)
        time.sleep(0.4)
        assert "All caught up" in page_semantics_text(page)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == initial_routine_id
        assert agent_exec(page, "get_state")["data"]["weightUnit"] == "kg"
        print(f"  [OK] Rejected pending batch {rej_id} via UI -> zero mutations, Inbox Zero")

        # 3. IGNORE a pending mutating batch via UI -> zero state mutations & persists reload
        ign_res = _handle_deep_link(page, rej_uri)
        assert ign_res["ok"] and ign_res["data"]["queuedForApproval"] is True
        ign_id = ign_res["auditId"]
        time.sleep(0.3)
        _scroll_top(page, viewport_w, viewport_h)
        tap(page.get_by_role("button", name=f"Mark proposal {ign_id} as read and ignore").first)
        time.sleep(0.4)
        assert "All caught up" in page_semantics_text(page)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == initial_routine_id
        page.reload(wait_until="networkidle", timeout=30000)
        wait_for_app_ready(page)
        _go_tab(page, "Coach", viewport_w, f"{label}/after-ignore-batch-reload")
        assert "All caught up" in page_semantics_text(page)
        audit_ign = {e["id"]: e for e in agent_exec(page, "get_audit_log", {"limit": 20})["data"]["entries"]}
        assert audit_ign[ign_id]["status"] == "ignored"
        print(f"  [OK] Ignored pending batch {ign_id} via UI -> zero mutations, persisted across reload")

        # 4. APPROVE 4-op mutating batch via bridge handleDeepLink + UI Approve + 1-tap Revert
        ops_4 = [
            {"command": "switch_routine", "args": {"routineId": "routine_full_body"}},
            {
                "command": "update_routine_exercise",
                "args": {
                    "routineId": "routine_full_body",
                    "dayId": "day_fb_1",
                    "exerciseId": "ex_leg_press",
                    "targetSets": 4,
                    "targetReps": 8,
                    "restSeconds": 135,
                },
            },
            {
                "command": "apply_routine_swap",
                "args": {
                    "routineId": "routine_full_body",
                    "dayId": "day_fb_3",
                    "fromExerciseId": "ex_flat_db_press",
                    "toExerciseId": "ex_machine_chest_press",
                    "reason": "Bulk deep-link shoulder friendly swap",
                },
            },
            {
                "command": "update_settings",
                "args": {
                    "weightUnit": "kg",
                    "themeMode": "dark",
                    "trainingPhase": "Strength Block",
                },
            },
        ]
        uri_4 = (
            "idgaf://agent/batch?actor=mobile-coach&ops="
            + urllib.parse.quote(json.dumps(ops_4, separators=(",", ":")), safe="")
        )
        res_4 = _handle_deep_link(page, uri_4)
        assert res_4["ok"] and res_4["data"]["queuedForApproval"] is True
        b4_id = res_4["auditId"]
        time.sleep(0.35)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == initial_routine_id
        _scroll_top(page, viewport_w, viewport_h)
        assert "Bulk Update Proposal (4 actions)" in page_semantics_text(page)
        tap(page.get_by_role("button", name=f"Approve proposal {b4_id}").first)
        time.sleep(0.55)

        state_4 = agent_exec(page, "get_state")["data"]
        assert state_4["activeRoutineId"] == "routine_full_body"
        snap_4 = get_persisted_snapshot(page)
        assert snap_4["trainingPhase"] == "Strength Block"
        fb4 = next(r for r in snap_4["routines"] if r["id"] == "routine_full_body")
        day3_ids = [ex["exerciseId"] for d in fb4["days"] if d["id"] == "day_fb_3" for ex in d["exercises"]]
        assert "ex_machine_chest_press" in day3_ids and "ex_flat_db_press" not in day3_ids
        # Revert via UI and confirm swap + routine restored
        rev4_btn = _find_button_by_scroll(page, f"Revert agent action {b4_id}", viewport_w, viewport_h)
        assert rev4_btn is not None and rev4_btn["rect"]["h"] >= 43.0
        tap(page.get_by_role("button", name=f"Revert agent action {b4_id}").first)
        time.sleep(0.55)
        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == initial_routine_id
        snap_4r = get_persisted_snapshot(page)
        fb4r = next(r for r in snap_4r["routines"] if r["id"] == "routine_full_body")
        day3_ids_r = [ex["exerciseId"] for d in fb4r["days"] if d["id"] == "day_fb_3" for ex in d["exercises"]]
        assert "ex_flat_db_press" in day3_ids_r and "ex_machine_chest_press" not in day3_ids_r
        print(f"  [OK] 4-op bridge batch {b4_id}: queued -> Approve applied -> Revert Change restored cleanly")

        # 5. 12-op mutating batch: '+ 7 more actions' overflow check, index-0 promotion, & 12-child revert!
        ops_12 = [
            {"command": "switch_routine", "args": {"routineId": "routine_full_body"}},
            {"command": "set_aggressiveness", "args": {"aggressiveness": "conservative"}},
            {"command": "set_aggressiveness", "args": {"aggressiveness": "balanced"}},
            {"command": "set_aggressiveness", "args": {"aggressiveness": "aggressive"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 1"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 2"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 3"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 4"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 5"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 6"}},
            {"command": "update_settings", "args": {"trainingPhase": "Phase 7"}},
            {"command": "update_settings", "args": {"trainingPhase": "Mesocycle 12"}},
        ]
        uri_12 = (
            "idgaf://agent/batch?ops="
            + urllib.parse.quote(json.dumps(ops_12, separators=(",", ":")), safe="")
        )
        res_12 = _handle_deep_link(page, uri_12)
        assert res_12["ok"] and res_12["data"]["queuedForApproval"] is True
        b12_id = res_12["auditId"]
        time.sleep(0.35)
        _scroll_top(page, viewport_w, viewport_h)
        assert_no_horizontal_overflow(page, viewport_w, f"{label}/batch-12-preview")
        text_12 = page_semantics_text(page)
        assert "Bulk Update Proposal (12 actions)" in text_12
        assert "+ 7 more actions" in text_12, (
            f"[{label}] Expected '+ 7 more actions' in 12-op Inbox preview:\n{text_12}"
        )
        tap(page.get_by_role("button", name=f"Approve proposal {b12_id}").first)
        time.sleep(0.6)
        audit_12 = agent_exec(page, "get_audit_log", {"limit": 30})["data"]["entries"]
        assert audit_12[0]["id"] == b12_id and audit_12[0]["status"] == "applied", (
            f"[{label}] 12-op batch was NOT promoted to auditLog[0]: {audit_12[0]}"
        )
        # Confirm Revert Change for b12_id is visible in the UI Audit Log (NOT buried past take(10)!)
        rev12_btn = _find_button_by_scroll(page, f"Revert agent action {b12_id}", viewport_w, viewport_h)
        assert rev12_btn is not None, f"[{label}] 12-op batch Revert Change button buried past take(10)!"
        tap(page.get_by_role("button", name=f"Revert agent action {b12_id}").first)
        time.sleep(0.6)
        audit_12_rev = agent_exec(page, "get_audit_log", {"limit": 30})["data"]["entries"]
        assert audit_12_rev[0]["id"] == b12_id and audit_12_rev[0]["status"] == "reverted"
        assert all(e["status"] == "reverted" for e in audit_12_rev[1:13]), (
            f"[{label}] Not all 12 child audit entries transitioned to reverted: "
            f"{[(e['id'], e['status']) for e in audit_12_rev[1:13]]}"
        )
        print(f"  [OK] 12-op batch {b12_id}: '+ 7 more actions' UI, index-0 promotion & 12-child revert verified")

        # 6. stopOnError=true on queued mutating batch halts on first error without running trailing op
        stop_ops = [
            {"command": "set_aggressiveness", "args": {"aggressiveness": "conservative"}},
            {"command": "switch_routine", "args": {"routineId": "routine_nonexistent_xyz"}},
            {"command": "update_settings", "args": {"weightUnit": "lb"}},
        ]
        stop_uri = (
            "idgaf://agent/batch?stopOnError=true&ops="
            + urllib.parse.quote(json.dumps(stop_ops, separators=(",", ":")), safe="")
        )
        stop_queued = _handle_deep_link(page, stop_uri)
        assert stop_queued["ok"] and stop_queued["data"]["queuedForApproval"] is True
        stop_id = stop_queued["auditId"]
        stop_exec = agent_exec(page, "approve_proposal", {"auditId": stop_id})
        assert not stop_exec["ok"], f"[{label}] Expected stopOnError approved batch ok=False: {stop_exec}"
        assert stop_exec["data"]["total"] == 3
        assert stop_exec["data"]["executed"] == 2
        assert stop_exec["data"]["succeeded"] == 1
        assert stop_exec["data"]["failed"] == 1
        state_after_stop = agent_exec(page, "get_state")["data"]
        assert state_after_stop["aggressiveness"] == "conservative"
        assert state_after_stop["weightUnit"] == "kg", (
            f"[{label}] Trailing op should NOT have executed after stopOnError=true!"
        )
        print("  [OK] stopOnError=true on confirmed batch halted after op #1 failure without running op #2")

        # 7. Long valid read-only batch URI (>1024 and <=8192) succeeds immediately
        medium_ops = [
            {"command": "list_exercises", "args": {"query": "barbell" + (" " * 20)}}
            for _ in range(22)
        ]
        medium_uri = (
            "idgaf://agent/batch?ops="
            + urllib.parse.quote(json.dumps(medium_ops, separators=(",", ":")), safe="")
        )
        assert 1024 < len(medium_uri) <= 8192
        med_res = _handle_deep_link(page, medium_uri)
        assert med_res["ok"] and med_res["data"]["succeeded"] == 22
        print(f"  [OK] Long valid read-only batch URI ({len(medium_uri)} chars, >1024 & <=8192) succeeded")

        # 8. Security fail-fast checks (capture state & pending count before -> assert zero change!)
        routine_before = agent_exec(page, "get_state")["data"]["activeRoutineId"]
        pending_before = len([
            e for e in agent_exec(page, "get_audit_log", {"limit": 100})["data"]["entries"]
            if e["status"] == "proposed"
        ])

        # 8a. Nested batch rejected fail-fast
        nested = agent_exec(
            page,
            "batch",
            {
                "ops": [
                    {"command": "switch_routine", "args": {"routineId": "routine_hotel_travel"}},
                    {"command": "batch", "args": {"ops": [{"command": "get_state"}]}},
                ]
            },
        )
        assert not nested["ok"]

        # 8b. approve_proposal inside batch rejected fail-fast (anti-chaining / anti-sneak-approval)
        chained = agent_exec(
            page,
            "batch",
            {
                "ops": [
                    {"command": "approve_proposal", "args": {"auditId": "audit_fake1234"}},
                ]
            },
        )
        assert not chained["ok"], f"[{label}] approve_proposal inside batch must be rejected: {chained}"

        # 8c. >25 ops rejected fail-fast
        too_many = agent_exec(
            page,
            "batch",
            {
                "ops": [{"command": "switch_routine", "args": {"routineId": "routine_hotel_travel"}}]
                + [{"command": "get_state"} for _ in range(25)]
            },
        )
        assert not too_many["ok"]

        # 8d. Empty ops rejected
        assert not agent_exec(page, "batch", {"ops": []})["ok"]

        # 8e. Unknown command rejected
        assert not agent_exec(
            page,
            "batch",
            {"ops": [{"command": "drop_database", "args": {}}]},
        )["ok"]

        # 8f. Unknown op key (malformed flat op) rejected
        assert not agent_exec(
            page,
            "batch",
            {"ops": [{"command": "switch_routine", "routineId": "routine_hotel_travel"}]},
        )["ok"]

        # 8g. Forbidden keys & control-char keys rejected
        for raw_json_payload in (
            '{"__proto__": {"polluted": true}}',
            '{" __proto__ ": "bad"}',
            '{"constructor": "bad"}',
            '{"ops": [{"command": "get_state", "args": {"nested": {"prototype": 1}}}]}',
            '{"ops": [{"command": "get_state", "meta": {"__proto__": "x"}}]}',
            '{"ops": [{"command": "propose_adjustment", "args": {"reason\\u0000": "bad"}}]}',
        ):
            assert not agent_exec_json_str(page, "batch", raw_json_payload)["ok"]

        # 8h. Deep nesting > 32 rejected
        deep_obj = {"leaf": 1}
        for _ in range(36):
            deep_obj = {"a": deep_obj}
        assert not agent_exec_json_str(
            page,
            "batch",
            json.dumps({"ops": [{"command": "get_state", "args": deep_obj}]}),
        )["ok"]

        # 8i. Oversized URI (> 8192 chars) rejected
        oversized_ops = [{"command": "list_exercises", "args": {"query": "x" * 400}} for _ in range(22)]
        oversized_uri = (
            "idgaf://agent/batch?ops="
            + urllib.parse.quote(json.dumps(oversized_ops, separators=(",", ":")), safe="")
        )
        assert len(oversized_uri) > 8192
        assert not _handle_deep_link(page, oversized_uri)["ok"]

        # 8j. Legacy ironiq:// scheme rejected
        legacy_uri = (
            "ironiq://agent/batch?ops="
            + urllib.parse.quote(json.dumps([{"command": "get_state"}]), safe="")
        )
        assert not _handle_deep_link(page, legacy_uri)["ok"]

        # 8k. ignore_proposal on nonexistent ID fails cleanly
        assert not agent_exec(page, "ignore_proposal", {"auditId": "audit_does_not_exist"})["ok"]

        assert agent_exec(page, "get_state")["data"]["activeRoutineId"] == routine_before
        pending_after = len([
            e for e in agent_exec(page, "get_audit_log", {"limit": 100})["data"]["entries"]
            if e["status"] == "proposed"
        ])
        assert pending_after == pending_before, (
            f"[{label}] Rejected security probes mutated pending count: {pending_before} -> {pending_after}"
        )
        print("  [OK] All 11 security & fail-fast rejection checks passed with zero mutation/queueing")

        # Full 5-tab sweep in 360x800 Dark
        for tab_name in ("Workout", "Routines", "Library", "Metrics", "Coach"):
            _go_tab(page, tab_name, viewport_w, f"{label}/sweep")
            _assert_no_legacy_deload(page_semantics_text(page), f"{label}/sweep/{tab_name}")

        assert_no_runtime_errors(err_state, label)
    finally:
        ctx.close()


def _run_bombadil_inbox_batch_explorer(browser, base_url: str):
    """UAT-05: Bombadil-style randomized invariant exploration of Inbox + Bulk Confirmation + Revert."""
    print("\n=== UAT-05: Bombadil Property-Based Inbox + Confirmation + Revert Explorer ===")
    rng = random.Random(20261225)
    for vw, vh, theme in ((360, 800, "dark"), (390, 844, "light")):
        label = f"Bombadil/{vw}x{vh}/{theme}"
        ctx = browser.new_context(viewport={"width": vw, "height": vh}, device_scale_factor=2)
        page = ctx.new_page()
        err_state = attach_error_listeners(page, base_url)
        try:
            page.goto(base_url, wait_until="networkidle", timeout=30000)
            wait_for_app_ready(page)
            agent_exec(page, "update_settings", {"themeMode": theme})
            time.sleep(0.25)

            ops_pool, _ = _make_three_proposals(page)
            pending_ids = []
            applied_batch_ids = []

            for step in range(20):
                action = rng.choice(
                    [
                        "batch_propose",
                        "batch_mutating_queue",
                        "batch_readonly",
                        "inbox_action",
                        "revert_batch",
                        "tab_hop",
                        "adversarial_batch",
                        "reload",
                    ]
                )
                if action == "batch_propose" and len(pending_ids) < 4:
                    k = rng.choice([1, 2])
                    chosen = rng.sample(ops_pool, k)
                    res = agent_exec(page, "batch", {"ops": chosen})
                    assert res["ok"] and not res["data"].get("queuedForApproval")
                    for r in res["data"]["results"]:
                        pending_ids.append(r["auditId"])
                elif action == "batch_mutating_queue" and len(pending_ids) < 4:
                    routine_id = rng.choice(["routine_ppl_gym", "routine_full_body", "routine_hotel_travel"])
                    unit = rng.choice(["kg", "lb"])
                    uri = (
                        "idgaf://agent/batch?ops="
                        + urllib.parse.quote(
                            json.dumps(
                                [
                                    {"command": "switch_routine", "args": {"routineId": routine_id}},
                                    {"command": "update_settings", "args": {"weightUnit": unit}},
                                ],
                                separators=(",", ":"),
                            ),
                            safe="",
                        )
                    )
                    res = _handle_deep_link(page, uri)
                    assert res["ok"] and res["data"]["queuedForApproval"] is True
                    pending_ids.append(res["auditId"])
                elif action == "batch_readonly":
                    res = agent_exec(page, "batch", {"ops": [{"command": "get_state"}, {"command": "get_profile"}]})
                    assert res["ok"] and not res["data"].get("queuedForApproval") and res["data"]["succeeded"] == 2
                elif action == "inbox_action" and pending_ids:
                    _go_tab(page, "Coach", vw, f"{label}/step{step}")
                    _scroll_top(page, vw, vh)
                    pid = pending_ids.pop(0)
                    audit_before = {
                        e["id"]: e for e in agent_exec(page, "get_audit_log", {"limit": 100})["data"]["entries"]
                    }
                    is_batch = audit_before.get(pid, {}).get("action") == "batch"
                    choice = rng.choice(["approve", "reject", "ignore"])
                    if choice == "approve":
                        tap(page.get_by_role("button", name=f"Approve proposal {pid}").first)
                        if is_batch:
                            applied_batch_ids.append(pid)
                    elif choice == "reject":
                        tap(page.get_by_role("button", name=f"Reject proposal {pid}").first)
                    else:
                        tap(page.get_by_role("button", name=f"Mark proposal {pid} as read and ignore").first)
                    time.sleep(0.4)
                elif action == "revert_batch" and applied_batch_ids:
                    bid = applied_batch_ids.pop()
                    rev = agent_exec(page, "revert_audit_entry", {"auditId": bid})
                    assert rev["ok"], f"[{label}/step{step}] Failed to revert applied batch {bid}: {rev}"
                    time.sleep(0.25)
                elif action == "tab_hop":
                    tab = rng.choice(["Workout", "Routines", "Library", "Metrics", "Coach"])
                    _go_tab(page, tab, vw, f"{label}/step{step}")
                elif action == "adversarial_batch":
                    bad = rng.choice(
                        [
                            '{"ops": [{"command": "batch", "args": {"ops": []}}]}',
                            '{"ops": [{"command": "approve_proposal", "args": {"auditId": "audit_1"}}]}',
                            '{"ops": [{"command": "get_state", "extra": 1}]}',
                            '{"ops": [{"command": "get_state", "args": {"__proto__": 1}}]}',
                        ]
                    )
                    assert not agent_exec_json_str(page, "batch", bad)["ok"]
                elif action == "reload":
                    page.reload(wait_until="networkidle", timeout=30000)
                    wait_for_app_ready(page)

                assert_no_horizontal_overflow(page, vw, f"{label}/step{step}")
                _assert_no_legacy_deload(page_semantics_text(page), f"{label}/step{step}")
                audit = agent_exec(page, "get_audit_log", {"limit": 100})["data"]["entries"]
                actual_pending = [e["id"] for e in audit if e["status"] == "proposed"]
                assert set(actual_pending) == set(pending_ids), (
                    f"[{label}/step{step}] Pending drift: actual={actual_pending} vs expected={pending_ids}"
                )

            # Drain remaining proposals via Mark all read or Ignore and verify Inbox Zero
            _go_tab(page, "Coach", vw, f"{label}/drain")
            _scroll_top(page, vw, vh)
            if len(pending_ids) > 1:
                tap(page.get_by_role("button", name="Mark all read").first)
                pending_ids.clear()
                time.sleep(0.4)
            elif len(pending_ids) == 1:
                pid = pending_ids.pop(0)
                tap(page.get_by_role("button", name=f"Mark proposal {pid} as read and ignore").first)
                time.sleep(0.4)

            final_text = page_semantics_text(page)
            _assert_no_legacy_deload(final_text, f"{label}/final")
            assert "All caught up" in final_text
            assert_no_runtime_errors(err_state, label)
            print(f"  [OK] {label}: 20 randomized steps + drain passed all invariants (0 errors)")
        finally:
            ctx.close()


def main():
    httpd, base_url = get_base_url()
    print(f"Serving Flutter build/web at {base_url}")
    try:
        with sync_playwright() as p:
            browser = launch_browser(p)
            try:
                # 1. 390x844 Light: Inbox Zero + 3-Proposal Batch (array, immediate) + Approve/Reject/Ignore + Reload + Mark all read
                _run_inbox_lifecycle_test(
                    browser,
                    base_url,
                    viewport_w=390,
                    viewport_h=844,
                    theme_mode="light",
                    pass_ops_as_json_string=False,
                )
                # 2. 360x800 Dark: Inbox Zero + 3-Proposal Batch (JSON string, immediate) + Approve/Reject/Ignore + Reload + Mark all read
                _run_inbox_lifecycle_test(
                    browser,
                    base_url,
                    viewport_w=360,
                    viewport_h=800,
                    theme_mode="dark",
                    pass_ops_as_json_string=True,
                )
                # 3. 360x800 Light: Compact Light clean-state + lifecycle verification
                _run_inbox_lifecycle_test(
                    browser,
                    base_url,
                    viewport_w=360,
                    viewport_h=800,
                    theme_mode="light",
                    pass_ops_as_json_string=False,
                )
                # 4. 390x844 Light -> Dark -> Light: Console Bulk Deep Link -> Confirmation Gate -> Approve -> Post-Batch Workout -> 1-Tap Revert
                _run_bulk_deeplink_console_confirmation_and_revert_test(browser, base_url)
                # 5. 360x800 Dark: Bridge Confirmation (Reject/Ignore/Approve/Revert) + Read-Only + 12-Op Promotion + stopOnError + Security
                _run_bridge_confirmation_12op_and_security_test(browser, base_url)
                # 6. Bombadil-style randomized invariant exploration
                _run_bombadil_inbox_batch_explorer(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd:
            httpd.shutdown()
    print("\nALL GATE 2 UAT CHECKS PASSED (0 console/page/Flutter/HTTP/overflow errors)!")


if __name__ == "__main__":
    main()
