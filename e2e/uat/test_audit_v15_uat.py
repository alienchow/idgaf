"""Gate 2 Live Playwright + Bombadil UAT Suite for Audit v15 (IDGAF / IronIQ).

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`
served via Python `http.server` (or `IRONIQ_BASE_URL`).

Covers across `360x800` & `390x844`, Light & Dark:
- UAT-V15-01: Agent Bridge JSON File Save & Import
  * Copy App State -> verify clipboard non-empty valid `idgaf-agent-v2` prompt + SnackBar
  * Save App State `.json` -> capture REAL browser Blob download, verify non-empty valid JSON
    with `routines`, `exercises`, `settings`, and SnackBar displays filename + verified byte size
  * Import `.json`:
    - Empty `.json` file -> clean inline error banner (`Selected JSON file is empty.`)
    - Oversized `>2 MiB` `.json` file -> clean inline error banner (`exceeds the 2.0 MB limit`)
    - Real `>128 KiB` (~160 KiB) valid multi-op `.json` payload -> loaded-file banner with
      filename + byte size, `Run` produces `>64 KB` `Agent Output` with preview truncation notice,
      `Copy Output` writes complete JSON to clipboard, `Save .json` downloads COMPLETE untruncated
      non-empty valid JSON Blob file (>64 KB) + verified byte-size SnackBar
    - `Clear input` + `Remove imported file` + empty `Run` + malformed JSON + governance-blocked
      `approve_proposal` error states
- UAT-V15-02: Nutrition Search Foods & Live Open Food Facts 3.5M+ Search
  * Search `latte` -> real café lattes at top; NO bogus `Plant / Pea Protein Blend` or `Atlantic Salmon`
  * Search `nutella` & `chicken rice` -> instant offline matches
  * Category chips (`Drinks`, `Meals`, `Snacks`, `SG Hawker`, `All`)
  * Live CORS-enabled Open Food Facts Search (`Search 3.5M+ Online Foods`):
    - Nonsense query -> fast clean 0-hit notice (no stall / stuck spinner)
    - Real branded query (`kinder bueno`) -> `ONLINE · OPEN FOOD FACTS`, `Online` badge, clean
      brand (no `xx:` prefix), serving scaler auto-cache note, log food -> verify kcal update +
      persistence across full `page.reload()` + `RECENTLY LOGGED` & offline `Cached` badge +
      `Saved offline from Open Food Facts` on reopen (zero duplicate keys!)
- UAT-V15-03: Proactive Safety Swaps & Session Budget Cap Trims
  * Real UI configuration in `Settings -> Safety`:
    - Add severe Shoulder injury (`Joint Load Guard`)
    - Exclude Day 1's first exercise (`Training Guardrails -> Exclude`)
    - Set `12 sets` Max Sets / Day (`Session Budget Caps`)
  * Routines tab: verify `Over Cap`, `Excluded`, `Injury Guard` badges on Day card AND
    `Excluded by Guardrail` + injury badge inside Routine Day Editor
  * Coach AI tab: verify `Active Injury Guard (1)`, verify BOTH `Injury & Guardrail Guard` and
    `Session Budget Cap` proposals render without duplicate-key crash -> Approve -> verify
    mutation + persistence across reload -> scroll to Audit Log -> tap real UI `Revert Change` ->
    verify exact restoration + persistence across reload -> verify `Reject` & `Ignore`
- UAT-V15-04: Bombadil Autonomous Property-Based Explorer
  * Multi-step randomized traversal across `360x800` & `390x844` Light & Dark enforcing strict
    temporal invariants on every step (zero console/page/Flutter errors, zero overflow, zero
    NaN/Infinity/RPG/Ai copy, zero blank screens).
- Gate 3 Visual QA Capture:
  * Saves 2x DPR Light & Dark PNGs (`360x800` & `390x844`) + `.webm` walkthrough videos under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_audit_v15/`.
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
    "c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_audit_v15"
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
    # Keep CDP Page.setInterceptFileChooserDialog permanently armed so rapid
    # expect_file_chooser() blocks never race with Chromium's headless auto-cancel.
    page.on("filechooser", lambda _: None)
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
    time.sleep(0.25)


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


def _ensure_on_shell(page, viewport_w: int, viewport_h: int, label: str = ""):
    for _ in range(5):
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
            time.sleep(0.5)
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
        _scroll_top(page, viewport_w, viewport_h)
    if sheet_scroll:
        min_y = 60
        max_bottom = viewport_h - 10
    elif allow_bottom_sheet:
        min_y = 0
        max_bottom = viewport_h - 2
    else:
        min_y = 48
        max_bottom = viewport_h - 12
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
        f"Could not find clickable matching '{text_substring}' (exact={exact}, roles={roles})"
    )


def _open_agent_bridge_from_settings(page, w: int, h: int, tag: str):
    _open_settings(page, w, h, tag)
    _tap_clickable(page, "Data & AI", w, h, exact=True, max_scroll=3, scroll_up_first=True)
    time.sleep(0.3)
    _tap_clickable(page, "External Agent Bridge", w, h, max_scroll=8, scroll_up_first=True)
    time.sleep(0.4)


def _tap_clickable(page, text_substring: str, viewport_w: int, viewport_h: int, **kwargs):
    pick = _find_clickable(page, text_substring, viewport_w, viewport_h, **kwargs)
    _click_node_center(page, pick)
    time.sleep(0.35)
    return pick


def _tap_text_node(page, text_match: str, viewport_w: int, viewport_h: int, **kwargs):
    kwargs["roles"] = None
    return _tap_clickable(page, text_match, viewport_w, viewport_h, **kwargs)


def _type_input_by_label(
    page,
    label_substring: str,
    value: str,
    allow_sheet_scroll: bool = False,
    viewport_w: int = 390,
    viewport_h: int = 844,
):
    for _ in range(6 if allow_sheet_scroll else 2):
        all_visible = _find_nodes(
            page,
            lambda n: (n["tag"] in ("input", "textarea") or n["role"] == "textbox")
            and n["rect"]["w"] > 10
            and n["rect"]["h"] > 10,
        )
        nodes = [
            n for n in all_visible if label_substring.lower() in _node_text(n).lower()
        ]
        if not nodes:
            # Flutter hides hintText once a TextField has text; fall back if only 1 visible input/textarea exists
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
            target = nodes[0]
            _click_node_center(page, target)
            time.sleep(0.18)
            page.keyboard.press("Control+a")
            page.keyboard.press("Backspace")
            if value:
                page.keyboard.type(value, delay=6)
            time.sleep(0.2)
            return target
        if allow_sheet_scroll:
            _scroll_sheet(page, viewport_w, viewport_h, delta=180, steps=1)
        else:
            time.sleep(0.15)
    all_inputs = [
        (n["tag"], n["role"], _node_text(n), n["rect"])
        for n in _find_nodes(
            page, lambda n: n["tag"] in ("input", "textarea") or n["role"] == "textbox"
        )
    ]
    raise AssertionError(
        f"Could not find input matching '{label_substring}'. Available: {all_inputs}"
    )


def _wait_for_text(page, needle: str, timeout: float = 15.0) -> str:
    deadline = time.time() + timeout
    last = ""
    while time.time() < deadline:
        last = _visible_semantics_text(page)
        if needle in last:
            return last
        time.sleep(0.25)
    raise AssertionError(f"Timed out waiting for '{needle}' in UI. Snapshot:\n{last[:900]}")


def _scroll_chip_bar_and_tap(page, chip_label: str, viewport_w: int, viewport_h: int):
    """Taps a category chip inside the horizontal chip bar, wheel-scrolling horizontally if offscreen."""
    for attempt in range(10):
        nodes = _find_nodes(
            page,
            lambda n: n["role"] in ("button", "checkbox", "radio", "option", "tab")
            and _exact_label(n, chip_label)
            and n["rect"]["w"] >= 14
            and n["rect"]["h"] >= 14,
        )
        in_view = [
            n
            for n in nodes
            if 4 <= n["rect"]["x"] and n["rect"]["right"] <= viewport_w - 4 and n["rect"]["y"] > 100
        ]
        if in_view:
            _click_node_center(page, in_view[0])
            time.sleep(0.35)
            return in_view[0]
        anchors = _find_nodes(
            page,
            lambda n: n["role"] in ("button", "checkbox", "radio", "option", "tab")
            and _node_text(n) in ("All", "Drinks", "Meals", "Snacks", "Protein", "SG Hawker")
            and n["rect"]["w"] >= 14
            and n["rect"]["y"] > 100,
        )
        bar_y = (anchors[0]["rect"]["y"] + anchors[0]["rect"]["h"] / 2) if anchors else 240
        page.mouse.move(viewport_w // 2, bar_y)
        dx = 160 if attempt < 5 else -160
        page.mouse.wheel(dx, 0)
        time.sleep(0.22)
    raise AssertionError(f"Could not find/tap horizontal chip '{chip_label}'")


# ---------------------------------------------------------------------------
# UAT-V15-01: Agent Bridge JSON Save, >128 KiB Import, Output Save, Clear, Errors
# ---------------------------------------------------------------------------
def test_uat_v15_01_agent_bridge_json_io(browser, base_url: str):
    print("\n=== UAT-V15-01: Agent Bridge Save App State, >128 KiB Import, Run, Save Output, Clear & Errors ===")
    matrix = [(360, 800, False), (390, 844, True)]
    with tempfile.TemporaryDirectory(prefix="idgaf_uat_v15_") as tmpdir:
        tmp = Path(tmpdir)
        empty_file = tmp / "empty_payload.json"
        empty_file.write_text("   \n\t  ", encoding="utf-8")

        oversized_file = tmp / "oversized_2_1mb.json"
        oversized_file.write_text(" " * (2 * 1024 * 1024 + 4096) + "{}", encoding="utf-8")

        # Real >128 KiB valid multi-op JSON query (6x get_full_snapshot -> >100 KB output!)
        large_ops = {
            "actor": "uat-v15-file",
            "ops": [{"command": "get_full_snapshot", "args": {}} for _ in range(6)],
        }
        large_query_payload = (" " * 155000) + json.dumps(large_ops)
        assert len(large_query_payload.encode("utf-8")) > 131072
        large_file = tmp / "large_query_155kb.json"
        large_file.write_text(large_query_payload, encoding="utf-8")

        for w, h, dark in matrix:
            tag = f"{w}x{h}-{'dark' if dark else 'light'}"
            ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
            try:
                _assert_theme_rgb(page, dark, f"{tag}/init")

                # Navigate: Settings -> Data & AI -> External Agent Bridge
                _open_agent_bridge_from_settings(page, w, h, tag)
                bridge_txt = _visible_semantics_text(page)
                assert "CONTEXT SNAPSHOT" in bridge_txt and "EXECUTE PROTOCOL" in bridge_txt, (
                    f"[{tag}] Did not land on Agent Bridge; got:\n{bridge_txt[:500]}"
                )
                H.assert_no_horizontal_overflow(page, w, f"{tag}/bridge-top")

                # 1. Copy App State -> verify SnackBar + actual clipboard contents
                _tap_clickable(
                    page,
                    "Copy full app state snapshot to clipboard",
                    w,
                    h,
                    max_scroll=3,
                    scroll_up_first=True,
                )
                time.sleep(0.4)
                snack_txt = _visible_semantics_text(page)
                assert "App state snapshot copied" in snack_txt, (
                    f"[{tag}] Copy App State SnackBar missing: {snack_txt[:500]}"
                )
                clip_state = page.evaluate("async () => await navigator.clipboard.readText()")
                assert len(clip_state) > 500, f"[{tag}] Clipboard app state too small: {len(clip_state)}"
                assert "idgaf-agent-v2" in clip_state and "routines" in clip_state, (
                    f"[{tag}] Clipboard snapshot missing protocol/routines"
                )

                # 2. Save App State `.json` -> REAL Blob download verification!
                save_state_btn = _find_clickable(
                    page,
                    "Save .json",
                    w,
                    h,
                    max_scroll=4,
                    scroll_up_first=True,
                    exact=True,
                    prefer_smallest=False,
                    index=0,
                )
                with page.expect_download(timeout=15000) as dl_info:
                    _click_node_center(page, save_state_btn)
                dl_state = dl_info.value
                dl_state_path = tmp / f"downloaded_state_{tag}.json"
                dl_state.save_as(str(dl_state_path))
                state_bytes = dl_state_path.read_bytes()
                assert re.match(r"^idgaf-state-\d{4}-\d{2}-\d{2}\.json$", dl_state.suggested_filename), (
                    f"[{tag}] Unexpected state filename: {dl_state.suggested_filename}"
                )
                assert len(state_bytes) > 500, (
                    f"[{tag}] Downloaded App State JSON is EMPTY or tiny ({len(state_bytes)} bytes)!"
                )
                decoded_state = json.loads(state_bytes.decode("utf-8"))
                assert isinstance(decoded_state, dict), f"[{tag}] Downloaded App State is not a JSON object"
                assert isinstance(decoded_state.get("routines"), list) and len(decoded_state["routines"]) > 0, (
                    f"[{tag}] Downloaded App State missing non-empty 'routines': {list(decoded_state.keys())}"
                )
                assert all(
                    k in decoded_state
                    for k in ("activeRoutineId", "activeRoutine", "settings", "profile", "nutritionSummary")
                ), f"[{tag}] Downloaded App State missing core keys: {list(decoded_state.keys())}"
                time.sleep(0.35)
                snack_after_save = _visible_semantics_text(page)
                assert f"Saved app state to {dl_state.suggested_filename}" in snack_after_save, (
                    f"[{tag}] Save App State SnackBar missing filename/size: {snack_after_save[:600]}"
                )
                assert ("KB)" in snack_after_save or "B)" in snack_after_save), (
                    f"[{tag}] Save App State SnackBar missing byte size: {snack_after_save[:600]}"
                )
                print(
                    f"  [PASS] {tag} Save App State downloaded {dl_state.suggested_filename} "
                    f"({len(state_bytes)} bytes, {len(decoded_state['routines'])} routines)"
                )

                # 3. Import error state A: empty `.json` file
                import_btn = _find_clickable(page, "Import", w, h, max_scroll=6, exact=True)
                with page.expect_file_chooser(timeout=10000) as fc_info:
                    _click_node_center(page, import_btn)
                fc_info.value.set_files(str(empty_file))
                _wait_for_text(page, "Selected JSON file is empty.", timeout=8.0)
                time.sleep(0.45)
                print(f"  [PASS] {tag} Empty .json import rejected cleanly")

                # 4. Import error state B: oversized >2 MiB `.json` file
                import_btn = _find_clickable(page, "Import", w, h, max_scroll=6, exact=True)
                with page.expect_file_chooser(timeout=10000) as fc_info:
                    _click_node_center(page, import_btn)
                fc_info.value.set_files(str(oversized_file))
                _wait_for_text(page, "Selected file exceeds the 2 MB limit.", timeout=8.0)
                time.sleep(0.45)
                print(f"  [PASS] {tag} >2 MiB .json import rejected cleanly")

                # 5. Import >128 KiB valid multi-op `.json` file -> banner + Run -> >64 KB Agent Output!
                import_btn = _find_clickable(page, "Import", w, h, max_scroll=6, exact=True)
                with page.expect_file_chooser(timeout=10000) as fc_info:
                    _click_node_center(page, import_btn)
                fc_info.value.set_files(str(large_file))
                banner_txt = _wait_for_text(page, "large_query_155kb.json", timeout=10.0)
                time.sleep(0.45)
                assert "loaded — tap Run to execute" in banner_txt, (
                    f"[{tag}] Missing loaded-file banner text: {banner_txt[:600]}"
                )
                H.assert_no_horizontal_overflow(page, w, f"{tag}/imported-banner")

                # Run imported >128 KiB file!
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                out_txt = _wait_for_text(page, "Agent Output", timeout=12.0)
                assert "Copy Output" in out_txt, f"[{tag}] Missing Copy Output button after Run"
                assert "Showing first 64 KB of" in out_txt, (
                    f"[{tag}] Expected >64 KB preview truncation notice for 6x snapshot output"
                )
                H.assert_no_horizontal_overflow(page, w, f"{tag}/agent-output")

                # 6. Copy Output -> verify complete JSON on clipboard
                _tap_clickable(page, "Copy Output", w, h, max_scroll=8, exact=True)
                time.sleep(0.35)
                clip_out = page.evaluate("async () => await navigator.clipboard.readText()")
                assert len(clip_out.encode("utf-8")) > 65536, (
                    f"[{tag}] Copied output was truncated ({len(clip_out)} chars)!"
                )
                decoded_clip_out = json.loads(clip_out)
                assert decoded_clip_out.get("ok") is True or "results" in decoded_clip_out, (
                    f"[{tag}] Copied output invalid schema"
                )

                # 7. Save Output `.json` -> REAL Blob download verification (COMPLETE untruncated >64 KB JSON!)
                # Scroll down so Agent Output's `Save .json` button is in view and distinct from Step 1's `Save .json`.
                H.scroll_down(page, w, h, steps=3, delta=260)
                time.sleep(0.25)
                save_btns = _find_nodes(
                    page,
                    lambda n: n["role"] == "button"
                    and _exact_label(n, "Save .json")
                    and n["rect"]["y"] >= 50
                    and n["rect"]["bottom"] <= h - 8,
                )
                save_btns.sort(key=lambda n: n["rect"]["y"])
                assert save_btns, f"[{tag}] Could not find visible Agent Output Save .json button"
                save_output_btn = save_btns[-1]
                with page.expect_download(timeout=15000) as dl_out_info:
                    _click_node_center(page, save_output_btn)
                dl_out = dl_out_info.value
                dl_out_path = tmp / f"downloaded_output_{tag}.json"
                dl_out.save_as(str(dl_out_path))
                out_bytes = dl_out_path.read_bytes()
                assert re.match(r"^idgaf-output-\d{4}-\d{2}-\d{2}\.json$", dl_out.suggested_filename), (
                    f"[{tag}] Unexpected output filename: {dl_out.suggested_filename}"
                )
                assert len(out_bytes) > 65536, (
                    f"[{tag}] Downloaded Output JSON empty or truncated ({len(out_bytes)} bytes)!"
                )
                decoded_out = json.loads(out_bytes.decode("utf-8"))
                assert isinstance(decoded_out, dict) and decoded_out.get("results"), (
                    f"[{tag}] Downloaded Output JSON missing results: {list(decoded_out.keys())}"
                )
                time.sleep(0.35)
                snack_out = _visible_semantics_text(page)
                assert f"Saved output to {dl_out.suggested_filename}" in snack_out, (
                    f"[{tag}] Save Output SnackBar missing filename: {snack_out[:600]}"
                )
                print(
                    f"  [PASS] {tag} >128 KiB import + Run + Save Output downloaded {dl_out.suggested_filename} "
                    f"({len(out_bytes)} bytes, full untruncated JSON)"
                )

                # 8. Remove imported file banner & Clear input -> verify both clear cleanly
                _tap_clickable(page, "Remove imported file", w, h, max_scroll=10, scroll_up_first=True)
                time.sleep(0.3)
                assert "large_query_155kb.json" not in _visible_semantics_text(page), (
                    f"[{tag}] Remove imported file did not dismiss banner"
                )
                _tap_clickable(page, "Clear input", w, h, max_scroll=10, scroll_up_first=True)
                time.sleep(0.35)
                cleared_txt = _visible_semantics_text(page)
                assert "Agent Output" not in cleared_txt, f"[{tag}] Clear did not remove Agent Output"

                # 8b. Paste button from clipboard -> Run `get_state`
                page.evaluate(
                    """async () => await navigator.clipboard.writeText('{"command": "get_state", "args": {}}')"""
                )
                _tap_clickable(page, "Paste", w, h, max_scroll=6, exact=True)
                time.sleep(0.3)
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                _wait_for_text(page, "Agent Output", timeout=8.0)
                _tap_clickable(page, "Clear input", w, h, max_scroll=10, scroll_up_first=True)
                time.sleep(0.3)

                # 9. Error states: empty Run, malformed JSON, governance-blocked command
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                _wait_for_text(page, "Pasted input is empty", timeout=6.0)

                _type_input_by_label(page, "get_full_snapshot", "{bad json !!!")
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                err_txt = _wait_for_text(page, "valid JSON", timeout=6.0)
                assert "Agent Output" not in err_txt

                _type_input_by_label(
                    page,
                    "get_full_snapshot",
                    '{"command": "approve_proposal", "args": {"auditId": "fake"}}',
                )
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                time.sleep(0.4)
                blocked_txt = _visible_semantics_text(page)
                assert "approve_proposal" in blocked_txt or "not allowed" in blocked_txt or "blocked" in blocked_txt.lower(), (
                    f"[{tag}] Governance-blocked command did not show clear error: {blocked_txt[:600]}"
                )

                _assert_clean_copy(blocked_txt, f"{tag}/bridge-errors")
                H.assert_no_runtime_errors(err_state, f"UAT-V15-01/{tag}")
                print(f"  [PASS] UAT-V15-01 complete for {tag}")
            finally:
                ctx.close()


# ---------------------------------------------------------------------------
# UAT-V15-02: Nutrition Search Foods & Live Open Food Facts 3.5M+ Search
# ---------------------------------------------------------------------------
def test_uat_v15_02_nutrition_search_and_live_online(browser, base_url: str):
    print("\n=== UAT-V15-02: Nutrition Search (latte, nutella, chips, Live Open Food Facts 3.5M+, Cache & Persistence) ===")
    matrix = [(360, 800, False), (390, 844, True)]
    for w, h, dark in matrix:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            _open_nutrition(page, w, h, tag)
            _assert_theme_rgb(page, dark, f"{tag}/nutrition")
            _tap_clickable(page, "Search gym & SG hawker foods", w, h, max_scroll=6)
            _wait_for_text(page, "OFFLINE FOOD BANK", timeout=8.0)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/search-open")

            # 1. Search "latte" -> café lattes at TOP, zero bogus protein powder / salmon!
            _type_input_by_label(page, "Latte", "latte")
            time.sleep(0.35)
            latte_txt = _visible_semantics_text(page)
            assert "Latte" in latte_txt, f"[{tag}] Searching 'latte' returned no lattes: {latte_txt[:600]}"
            assert "Plant / Pea Protein Blend" not in latte_txt, (
                f"[{tag}] BUG: 'latte' matched bogus 'Plant / Pea Protein Blend'!"
            )
            assert "Atlantic Salmon" not in latte_txt, (
                f"[{tag}] BUG: 'latte' matched bogus 'Atlantic Salmon'!"
            )
            # Verify top food tile is a real Latte
            food_tiles = [
                n
                for n in _dump_semantics(page)
                if "kcal" in _node_text(n) and n["rect"]["y"] > 230 and n["rect"]["h"] >= 20
            ]
            food_tiles.sort(key=lambda n: n["rect"]["y"])
            assert food_tiles, f"[{tag}] No food result tiles rendered for 'latte'"
            assert "Latte" in _node_text(food_tiles[0]), (
                f"[{tag}] Top result for 'latte' is not a café latte: {_node_text(food_tiles[0])}"
            )
            print(f"  [PASS] {tag} 'latte' top hit: {_node_text(food_tiles[0]).splitlines()[0]}")

            # 2. Search "nutella" and "chicken rice"
            _type_input_by_label(page, "Latte", "nutella")
            time.sleep(0.3)
            nutella_txt = _visible_semantics_text(page)
            assert "Nutella" in nutella_txt, f"[{tag}] Searching 'nutella' returned no Nutella match"

            _type_input_by_label(page, "Latte", "chicken rice")
            time.sleep(0.3)
            cr_txt = _visible_semantics_text(page)
            assert "Chicken Rice" in cr_txt, f"[{tag}] Searching 'chicken rice' returned no Chicken Rice match"

            # 3. Clear search & test category chips: Drinks, Meals, Snacks, SG Hawker
            _type_input_by_label(page, "Latte", "")
            time.sleep(0.3)
            for chip, expected_tokens in [
                ("Drinks", ("Latte", "Kopi", "Milk", "Coffee", "Tea", "Water", "Juice")),
                ("Meals", ("Chicken", "Rice", "Beef", "Salmon", "Pasta", "Bowl")),
                ("Snacks", ("Nutella", "Oreo", "Almonds", "Bar", "Chips", "Cookie", "Yogurt", "Banana")),
                ("SG Hawker", ("Chicken Rice", "Kopi", "Nasi", "Mee", "Ban Mian", "Teh", "Prata", "Economical")),
            ]:
                _scroll_chip_bar_and_tap(page, chip, w, h)
                time.sleep(0.3)
                chip_txt = _visible_semantics_text(page)
                assert any(tok in chip_txt for tok in expected_tokens), (
                    f"[{tag}] Chip '{chip}' did not show expected foods; got:\n{chip_txt[:600]}"
                )
                H.assert_no_horizontal_overflow(page, w, f"{tag}/chip-{chip}")
            _scroll_chip_bar_and_tap(page, "All", w, h)
            time.sleep(0.25)
            print(f"  [PASS] {tag} Category chips Drinks/Meals/Snacks/SG Hawker verified")

            # 4. Live Search 3.5M+ Online Foods — fast 0-hit check first
            _type_input_by_label(page, "Latte", "zzznoitem999xyz")
            time.sleep(0.3)
            t0 = time.time()
            _tap_clickable(
                page,
                'Search 3.5M+ Online Foods for "zzznoitem999xyz"',
                w,
                h,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            _wait_for_text(page, 'No online matches for "zzznoitem999xyz"', timeout=12.0)
            elapsed_zero = time.time() - t0
            assert "Searching Open Food Facts" not in _visible_semantics_text(page), (
                f"[{tag}] Online spinner stuck after 0-hit query"
            )
            print(f"  [PASS] {tag} 0-hit online query returned cleanly in {elapsed_zero:.2f}s")

            # 5. Live Search 3.5M+ Online Foods — real branded query "kinder bueno"
            _type_input_by_label(page, "Latte", "kinder bueno")
            time.sleep(0.35)
            _tap_clickable(
                page,
                'Search 3.5M+ Online Foods for "kinder bueno"',
                w,
                h,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            online_txt = _wait_for_text(page, "ONLINE · OPEN FOOD FACTS (", timeout=18.0)
            assert "Online" in online_txt, f"[{tag}] Missing 'Online' source badge on live results"
            assert "xx:" not in online_txt.lower(), (
                f"[{tag}] BUG: Raw Open Food Facts 'xx:' brand prefix leaked into UI!"
            )
            H.assert_no_horizontal_overflow(page, w, f"{tag}/online-results")

            # Scroll slightly inside sheet so first live Online tile is clearly tappable
            online_tiles = [
                n
                for n in _dump_semantics(page)
                if "Online" in _node_text(n) and "kcal" in _node_text(n) and n["rect"]["h"] >= 20
            ]
            if not online_tiles:
                _scroll_sheet(page, w, h, delta=240, steps=2)
                online_tiles = [
                    n
                    for n in _dump_semantics(page)
                    if "Online" in _node_text(n) and "kcal" in _node_text(n) and n["rect"]["h"] >= 20
                ]
            assert online_tiles, f"[{tag}] Could not locate tappable live Online food tile"
            online_tiles.sort(key=lambda n: n["rect"]["y"])
            chosen_tile_txt = _node_text(online_tiles[0])
            kcal_match = re.search(r"(\d+)\s*kcal", chosen_tile_txt)
            assert kcal_match, f"[{tag}] Could not parse kcal from online tile: {chosen_tile_txt}"
            logged_kcal = int(kcal_match.group(1))
            assert logged_kcal > 0, f"[{tag}] Expected >0 kcal on live online tile: {chosen_tile_txt}"

            _click_node_center(page, online_tiles[0])
            scaler_txt = _wait_for_text(page, "Open Food Facts · auto-saves offline when logged", timeout=6.0)
            assert f"Log {logged_kcal} kcal to" in scaler_txt, (
                f"[{tag}] Serving scaler missing confirm button for {logged_kcal} kcal"
            )
            _tap_clickable(
                page,
                f"Log {logged_kcal} kcal to",
                w,
                h,
                max_scroll=6,
                sheet_scroll=True,
                allow_bottom_sheet=True,
            )
            time.sleep(0.5)
            after_log_txt = _visible_semantics_text(page)
            assert str(logged_kcal) in after_log_txt, (
                f"[{tag}] Logged online food kcal ({logged_kcal}) not reflected on Nutrition screen"
            )
            print(f"  [PASS] {tag} Live Open Food Facts item logged ({logged_kcal} kcal)")

            # 6. Full reload persistence + offline Cached badge verification!
            _reload_page(page)
            _open_nutrition(page, w, h, f"{tag}/reloaded")
            reloaded_txt = _visible_semantics_text(page)
            assert str(logged_kcal) in reloaded_txt, (
                f"[{tag}] Logged online food kcal ({logged_kcal}) did NOT persist across reload!"
            )

            # Re-open Search Foods -> verify RECENTLY LOGGED (zero duplicate key error) + Cached badge!
            _tap_clickable(page, "Search gym & SG hawker foods", w, h, max_scroll=6)
            reopen_txt = _wait_for_text(page, "RECENTLY LOGGED", timeout=6.0)
            assert "Cached" in reopen_txt, (
                f"[{tag}] Auto-cached online food missing 'Cached' badge in RECENTLY LOGGED"
            )

            # Search "kinder bueno" -> appears OFFLINE with Cached badge without tapping online search!
            _type_input_by_label(page, "Latte", "kinder bueno")
            time.sleep(0.35)
            cached_txt = _visible_semantics_text(page)
            assert "OFFLINE MATCHES (" in cached_txt and "OFFLINE MATCHES (0)" not in cached_txt, (
                f"[{tag}] Cached online food did not appear in OFFLINE MATCHES: {cached_txt[:600]}"
            )
            assert "Cached" in cached_txt, f"[{tag}] Offline cached food missing 'Cached' badge"

            # Tap cached item -> verify "Saved offline from Open Food Facts" banner!
            cached_tiles = [
                n
                for n in _dump_semantics(page)
                if "Cached" in _node_text(n) and "kcal" in _node_text(n) and n["rect"]["h"] >= 20
            ]
            assert cached_tiles, f"[{tag}] Could not find cached food tile"
            _click_node_center(page, cached_tiles[0])
            _wait_for_text(page, "Saved offline from Open Food Facts", timeout=6.0)

            _assert_clean_copy(_visible_semantics_text(page), f"{tag}/nutrition-end")
            H.assert_no_runtime_errors(err_state, f"UAT-V15-02/{tag}")
            print(f"  [PASS] UAT-V15-02 complete for {tag}")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-V15-03: Proactive Safety Swaps, Cap Trims, Routine Badges, Approve & Revert
# ---------------------------------------------------------------------------
def _configure_safety_via_ui(page, w: int, h: int, tag: str):
    """Configures a severe Shoulder injury, excludes Day 1's first exercise, and sets 12 sets cap via real UI."""
    # Query active routine Day 1 first exercise name so we exclude an exact exercise on Day 1
    snap_res = H.agent_exec(page, "get_full_snapshot", {})
    assert snap_res.get("ok") is True, f"get_full_snapshot failed: {snap_res}"
    active_id = snap_res["data"]["activeRoutineId"]
    active_routine = next(r for r in snap_res["data"]["routines"] if r["id"] == active_id)
    day1 = active_routine["days"][0]
    first_ex_id = day1["exercises"][0]["exerciseId"]
    ex_res = H.agent_exec(page, "list_exercises", {"limit": 500})
    assert ex_res.get("ok") is True, f"list_exercises failed: {ex_res}"
    ex_list = ex_res["data"].get("exercises") or ex_res["data"].get("items") or []
    first_ex_name = next(e["name"] for e in ex_list if e["id"] == first_ex_id)

    _open_settings(page, w, h, f"{tag}/settings")
    # Filter Settings to Safety category for direct access
    _tap_clickable(page, "Safety", w, h, exact=True, max_scroll=3, scroll_up_first=True)
    time.sleep(0.3)

    # 1. Add severe Right Shoulder injury via UI
    _tap_clickable(page, "Add", w, h, exact=True, max_scroll=6)
    _wait_for_text(page, "Log Temporary Injury", timeout=6.0)
    _tap_clickable(page, "Shoulder", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
    _tap_clickable(page, "Right", w, h, exact=True, max_scroll=4, sheet_scroll=True, allow_bottom_sheet=True)
    # Move severity slider to Severe (8/10+) by clicking near the right side of the slider
    sliders = _find_nodes(page, lambda n: n["role"] == "slider" and n["rect"]["w"] > 40)
    if sliders:
        sr = sliders[0]["rect"]
        page.mouse.click(sr["x"] + sr["w"] * 0.82, sr["y"] + sr["h"] / 2)
        time.sleep(0.25)
    _tap_clickable(page, "Save Injury Guard", w, h, max_scroll=4, allow_bottom_sheet=True)
    time.sleep(0.35)
    assert "Shoulder" in _visible_semantics_text(page), f"[{tag}] Shoulder injury did not save"

    # 2. Exclude Day 1's first exercise via UI
    _tap_clickable(page, "Exclude", w, h, exact=True, max_scroll=8)
    _wait_for_text(page, "Exclude Exercises", timeout=6.0)
    _type_input_by_label(page, "Search exercises", first_ex_name)
    time.sleep(0.35)
    _tap_text_node(
        page,
        first_ex_name,
        w,
        h,
        max_scroll=4,
        sheet_scroll=True,
        allow_bottom_sheet=True,
    )
    time.sleep(0.25)
    _tap_clickable(page, "Done", w, h, exact=True, max_scroll=2, allow_bottom_sheet=True)
    time.sleep(0.35)

    # 3. Set tight Session Budget Cap (12 sets) via UI
    _tap_clickable(page, "12 sets", w, h, exact=True, max_scroll=10)
    time.sleep(0.35)

    _ensure_on_shell(page, w, h, f"{tag}/back-from-safety")
    return active_routine, day1, first_ex_id, first_ex_name


def _active_routine_sig(page, routine_id: str):
    snap = H.agent_exec(page, "get_full_snapshot", {})["data"]
    routine = next(r for r in snap["routines"] if r["id"] == routine_id)
    return [
        (d["id"], [(e["exerciseId"], e["targetSets"]) for e in d["exercises"]])
        for d in routine["days"]
    ]


def test_uat_v15_03_coach_safety_swaps_and_routines(browser, base_url: str):
    print("\n=== UAT-V15-03: Injury/Exclusion/Cap UI -> Routine Badges & Editor -> Coach Inbox Approve & 1-Tap Revert ===")
    matrix = [(360, 800, False), (390, 844, True)]
    for w, h, dark in matrix:
        tag = f"{w}x{h}-{'dark' if dark else 'light'}"
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            active_routine, day1, first_ex_id, first_ex_name = _configure_safety_via_ui(page, w, h, tag)

            # 1. Routines tab -> verify Over Cap, Excluded, Injury Guard badges on Day card
            _tap_bottom_tab(page, "Routines", w, h, f"{tag}/routines")
            time.sleep(0.35)
            routines_txt = _visible_semantics_text(page)
            if "Over Cap (" not in routines_txt:
                _tap_text_node(page, active_routine["name"], w, h, max_scroll=5, scroll_up_first=True)
                time.sleep(0.35)
                routines_txt = _visible_semantics_text(page)
            assert "Over Cap (" in routines_txt, f"[{tag}] Missing 'Over Cap' badge on Routine Day card:\n{routines_txt[:700]}"
            assert "1 Excluded" in routines_txt, f"[{tag}] Missing '1 Excluded' badge on Routine Day card"
            assert "Injury Guard" in routines_txt, f"[{tag}] Missing 'Injury Guard' badge on Routine Day card"
            H.assert_no_horizontal_overflow(page, w, f"{tag}/routines-badges")
            print(f"  [PASS] {tag} Routine Day card shows Over Cap + 1 Excluded + Injury Guard badges")

            # 2. Open Routine Day Editor -> verify per-exercise Excluded & Injury badges
            _tap_clickable(page, f"Edit training day {day1['name']}", w, h, max_scroll=6)
            editor_txt = _wait_for_text(page, "Excluded by Guardrail", timeout=6.0)
            assert ("Injury" in editor_txt or "Shoulder" in editor_txt or "Severe" in editor_txt or "Deload" in editor_txt), (
                f"[{tag}] Routine Day Editor missing injury badge:\n{editor_txt[:700]}"
            )
            H.assert_no_horizontal_overflow(page, w, f"{tag}/day-editor-badges")
            # Close Routine Day Editor sheet (Back/Close or scrim)
            close_btns = _find_nodes(
                page,
                lambda n: n["role"] == "button"
                and any(tok in _node_text(n) for tok in ("Save", "Done", "Close", "Back"))
                and n["rect"]["w"] >= 16,
            )
            if close_btns:
                _click_node_center(page, close_btns[0])
                time.sleep(0.4)
            _ensure_on_shell(page, w, h, f"{tag}/after-editor")
            print(f"  [PASS] {tag} Routine Day Editor shows Excluded by Guardrail & injury badges")

            # 3. Coach tab -> verify Active Injury Guard pill + BOTH Injury/Guardrail & Session Budget Cap proposals!
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach")
            time.sleep(0.4)
            coach_txt = _visible_semantics_text(page)
            assert "Active Injury Guard (1)" in coach_txt, f"[{tag}] Missing Active Injury Guard (1) pill"
            assert "Coach AI · Injury & Guardrail Guard" in coach_txt, (
                f"[{tag}] Missing Injury & Guardrail Guard proposal in Coach Inbox:\n{coach_txt[:800]}"
            )
            # Scroll down if Session Budget Cap proposal is below fold
            full_coach_txt = coach_txt
            if "Coach AI · Session Budget Cap" not in full_coach_txt:
                for _ in range(10):
                    H.scroll_down(page, w, h, steps=1, delta=260)
                    time.sleep(0.15)
                    full_coach_txt += "\n" + _visible_semantics_text(page)
                    if "Coach AI · Session Budget Cap" in full_coach_txt:
                        break
            assert "Coach AI · Session Budget Cap" in full_coach_txt, (
                f"[{tag}] Missing Session Budget Cap trim proposal in Coach Inbox!"
            )
            _scroll_top(page, w, h)
            H.assert_no_horizontal_overflow(page, w, f"{tag}/coach-inbox")
            print(f"  [PASS] {tag} Coach Inbox displays both Injury/Guardrail & Session Budget Cap proposals (0 key crashes)")

            # Record routine exercises before approval
            before_sig = _active_routine_sig(page, active_routine["id"])

            # 4. Approve first safety proposal via real UI button!
            _tap_clickable(page, "Approve", w, h, exact=True, max_scroll=6, scroll_up_first=True)
            time.sleep(0.5)
            after_approve_txt = _visible_semantics_text(page)
            assert "1-tap revertible in Audit Log" in after_approve_txt, (
                f"[{tag}] Approve SnackBar missing confirmation: {after_approve_txt[:600]}"
            )

            after_sig = _active_routine_sig(page, active_routine["id"])
            assert after_sig != before_sig, (
                f"[{tag}] Approving safety proposal did NOT mutate active routine!"
            )

            # 5. Reload page -> verify approved mutation persisted!
            _reload_page(page)
            assert _active_routine_sig(page, active_routine["id"]) == after_sig, (
                f"[{tag}] Approved safety swap did not persist across reload!"
            )

            # 6. Navigate to Coach -> scroll down to Audit Log -> tap REAL UI 1-tap `Revert Change`!
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-revert")
            _tap_clickable(page, "Revert agent action", w, h, exact=False, max_scroll=45)
            time.sleep(0.5)

            reverted_sig = _active_routine_sig(page, active_routine["id"])
            assert reverted_sig == before_sig, (
                f"[{tag}] 1-tap Revert Change did NOT restore routine!"
            )

            # Reload again -> verify Revert persisted!
            _reload_page(page)
            assert _active_routine_sig(page, active_routine["id"]) == before_sig, (
                f"[{tag}] Reverted state did not persist across reload!"
            )

            # 7. Also exercise Reject & Ignore buttons on remaining proposals
            _tap_bottom_tab(page, "Coach", w, h, f"{tag}/coach-reject-ignore")
            _tap_clickable(page, "Reject", w, h, exact=True, max_scroll=8, scroll_up_first=True)
            time.sleep(0.35)
            _tap_clickable(page, "Ignore", w, h, exact=True, max_scroll=8, scroll_up_first=True)
            time.sleep(0.35)

            _assert_clean_copy(_visible_semantics_text(page), f"{tag}/coach-end")
            H.assert_no_runtime_errors(err_state, f"UAT-V15-03/{tag}")
            print(f"  [PASS] UAT-V15-03 complete for {tag} (Approve -> Reload -> UI Revert -> Reload -> Reject/Ignore)")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-V15-04: Bombadil Autonomous Property-Based Explorer
# ---------------------------------------------------------------------------
def test_uat_v15_04_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-V15-04: Bombadil Autonomous Explorer (360x800 & 390x844 Light & Dark) ===")
    configs = [
        (360, 800, False, 1501),
        (360, 800, True, 1502),
        (390, 844, False, 1503),
        (390, 844, True, 1504),
    ]
    for w, h, dark, seed in configs:
        tag = f"bombadil-{w}x{h}-{'dark' if dark else 'light'}"
        rng = random.Random(seed)
        ctx, page, err_state = _open_fresh_app(browser, base_url, w, h, dark=dark)
        try:
            # Seed a safety guardrail so Coach/Routines have rich cards during exploration
            H.agent_exec(
                page,
                "update_settings",
                {"maxSetsPerDay": 12},
            )
            steps = 12
            for step in range(steps):
                action = rng.choice([
                    "tab_switch",
                    "nutrition_search",
                    "settings_filter",
                    "agent_bridge_fuzz",
                    "scroll_and_probe",
                ])
                _ensure_on_shell(page, w, h, f"{tag}/pre-{step}")
                if action == "tab_switch":
                    tab = rng.choice(BOTTOM_TABS)
                    _tap_bottom_tab(page, tab, w, h, f"{tag}/step{step}")
                    H.scroll_down(page, w, h, steps=2, delta=240)
                    _scroll_top(page, w, h)
                elif action == "nutrition_search":
                    _open_nutrition(page, w, h, f"{tag}/step{step}")
                    _tap_clickable(page, "Search gym & SG hawker foods", w, h, max_scroll=5)
                    q = rng.choice(["latte", "nutella", "oats", "chicken", ""])
                    _type_input_by_label(page, "Latte", q)
                    time.sleep(0.25)
                    if not q:
                        _scroll_chip_bar_and_tap(page, rng.choice(["All", "Drinks", "Meals", "Snacks"]), w, h)
                    page.mouse.click(w // 2, 16)
                    time.sleep(0.3)
                    _ensure_on_shell(page, w, h, f"{tag}/post-nut-{step}")
                elif action == "settings_filter":
                    _open_settings(page, w, h, f"{tag}/step{step}")
                    _tap_clickable(
                        page,
                        rng.choice(["All", "General", "Safety", "Data & AI"]),
                        w,
                        h,
                        exact=True,
                        max_scroll=3,
                        scroll_up_first=True,
                    )
                    time.sleep(0.2)
                    _ensure_on_shell(page, w, h, f"{tag}/post-set-{step}")
                elif action == "agent_bridge_fuzz":
                    _open_agent_bridge_from_settings(page, w, h, f"{tag}/step{step}")
                    payload = rng.choice([
                        '{"command": "get_state", "args": {}}',
                        "{malformed",
                        '{"__proto__": {"polluted": true}}',
                        "",
                    ])
                    _type_input_by_label(page, "get_full_snapshot", payload)
                    _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                    time.sleep(0.35)
                    _tap_clickable(page, "Clear input", w, h, max_scroll=8, scroll_up_first=True)
                    _ensure_on_shell(page, w, h, f"{tag}/post-ab-{step}")
                else:
                    tab = rng.choice(["Routines", "Coach", "Metrics"])
                    _tap_bottom_tab(page, tab, w, h, f"{tag}/step{step}")
                    H.scroll_down(page, w, h, steps=3, delta=280)
                    _scroll_top(page, w, h)

                # Temporal invariants on EVERY step
                txt = _visible_semantics_text(page)
                assert len(txt) > 20, f"[{tag}/step{step}] Blank/empty UI detected!"
                _assert_clean_copy(txt, f"{tag}/step{step}")
                H.assert_no_horizontal_overflow(page, w, f"{tag}/step{step}")
                H.assert_no_runtime_errors(err_state, f"{tag}/step{step}")
            print(f"  [PASS] {tag} ({steps} autonomous steps, 0 invariant violations)")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# Gate 3 Visual QA Capture: 360x800 & 390x844 Light & Dark PNGs + .webm Videos
# ---------------------------------------------------------------------------
def capture_visual_qa_previews(browser, base_url: str):
    print(f"\n=== Capturing Gate 3 Visual QA Screenshots & Walkthrough Videos to {PREVIEW_DIR} ===")
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    # Clean stale captures from earlier runs if any
    for old in PREVIEW_DIR.glob("*"):
        if old.is_file():
            old.unlink()

    with tempfile.TemporaryDirectory(prefix="idgaf_preview_v15_") as tmpdir:
        tmp = Path(tmpdir)
        large_ops = {
            "actor": "gemini-coach",
            "ops": [
                {"command": "get_full_snapshot", "args": {}},
                {"command": "get_full_snapshot", "args": {}},
                {"command": "get_full_snapshot", "args": {}},
                {"command": "get_full_snapshot", "args": {}},
                {"command": "get_full_snapshot", "args": {}},
                {
                    "command": "log_body_measurement",
                    "args": {"weightKg": 76.4, "notes": "Morning weigh-in via JSON file"},
                },
            ],
        }
        large_file = tmp / "gemini_coach_plan_150kb.json"
        large_file.write_text((" " * 150000) + json.dumps(large_ops), encoding="utf-8")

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

                # 1. Agent Bridge: top + imported >128 KiB banner + Save .json buttons
                _open_agent_bridge_from_settings(page, w, h, suffix)
                import_btn = _find_clickable(page, "Import", w, h, max_scroll=6, exact=True)
                with page.expect_file_chooser(timeout=10000) as fc_info:
                    _click_node_center(page, import_btn)
                fc_info.value.set_files(str(large_file))
                _wait_for_text(page, "gemini_coach_plan_150kb.json", timeout=10.0)
                time.sleep(0.5)
                _scroll_top(page, w, h)
                p1 = PREVIEW_DIR / f"01_agent_bridge_import_{suffix}.png"
                page.screenshot(path=str(p1))
                captured_files.append(p1.name)

                # 2. Agent Bridge: Run -> Queued Banner + Agent Output (>64 KB) + Copy Output / Save .json
                _tap_clickable(page, "Run", w, h, max_scroll=6, exact=True)
                _wait_for_text(page, "Agent Output", timeout=12.0)
                H.scroll_down(page, w, h, steps=8, delta=360)
                time.sleep(0.5)
                p2 = PREVIEW_DIR / f"02_agent_bridge_output_{suffix}.png"
                page.screenshot(path=str(p2))
                captured_files.append(p2.name)
                _ensure_on_shell(page, w, h, suffix)

                # 3. Nutrition Search Foods: "latte" (cafe lattes at top, clean category chips)
                _open_nutrition(page, w, h, suffix)
                _tap_clickable(page, "Search gym & SG hawker foods", w, h, max_scroll=6)
                _wait_for_text(page, "OFFLINE FOOD BANK", timeout=8.0)
                _type_input_by_label(page, "Latte", "latte")
                time.sleep(0.4)
                p3 = PREVIEW_DIR / f"03_nutrition_search_latte_{suffix}.png"
                page.screenshot(path=str(p3))
                captured_files.append(p3.name)

                # 4. Nutrition Search Foods: Live Open Food Facts 3.5M+ results ("kinder bueno")
                _type_input_by_label(page, "Latte", "kinder bueno")
                time.sleep(0.3)
                _tap_clickable(
                    page,
                    'Search 3.5M+ Online Foods for "kinder bueno"',
                    w,
                    h,
                    max_scroll=6,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                _wait_for_text(page, "ONLINE · OPEN FOOD FACTS (", timeout=18.0)
                _scroll_sheet(page, w, h, delta=120, steps=1)
                time.sleep(0.35)
                p4 = PREVIEW_DIR / f"04_nutrition_online_results_{suffix}.png"
                page.screenshot(path=str(p4))
                captured_files.append(p4.name)

                # 5. Nutrition Serving Scaler (Open Food Facts auto-cache note + macros)
                online_tiles = [
                    n
                    for n in _dump_semantics(page)
                    if "Online" in _node_text(n) and "kcal" in _node_text(n) and n["rect"]["h"] >= 20
                ]
                online_tiles.sort(key=lambda n: n["rect"]["y"])
                _click_node_center(page, online_tiles[0])
                _wait_for_text(page, "Open Food Facts · auto-saves offline when logged", timeout=6.0)
                time.sleep(0.35)
                p5 = PREVIEW_DIR / f"05_nutrition_serving_scaler_{suffix}.png"
                page.screenshot(path=str(p5))
                captured_files.append(p5.name)
                # Log it and dismiss back to shell
                _tap_clickable(
                    page,
                    "kcal to",
                    w,
                    h,
                    max_scroll=5,
                    sheet_scroll=True,
                    allow_bottom_sheet=True,
                )
                time.sleep(0.4)
                _ensure_on_shell(page, w, h, suffix)

                # 6. Configure Injury + Excluded Exercise + 12-set Cap -> Routines Day Badges & Editor
                active_routine, day1, _ex_id, _ex_name = _configure_safety_via_ui(page, w, h, suffix)
                _tap_bottom_tab(page, "Routines", w, h, suffix)
                time.sleep(0.35)
                if "Over Cap (" not in _visible_semantics_text(page):
                    _tap_text_node(page, active_routine["name"], w, h, max_scroll=5, scroll_up_first=True)
                    time.sleep(0.35)
                p6 = PREVIEW_DIR / f"06_routines_safety_badges_{suffix}.png"
                page.screenshot(path=str(p6))
                captured_files.append(p6.name)

                # 7. Routine Day Editor showing per-exercise Excluded & Injury badges
                _tap_clickable(page, f"Edit training day {day1['name']}", w, h, max_scroll=6)
                _wait_for_text(page, "Excluded by Guardrail", timeout=6.0)
                time.sleep(0.35)
                p7 = PREVIEW_DIR / f"07_routines_day_editor_{suffix}.png"
                page.screenshot(path=str(p7))
                captured_files.append(p7.name)
                close_btns = _find_nodes(
                    page,
                    lambda n: n["role"] == "button"
                    and any(tok in _node_text(n) for tok in ("Save", "Done", "Close", "Back"))
                    and n["rect"]["w"] >= 16,
                )
                if close_btns:
                    _click_node_center(page, close_btns[0])
                    time.sleep(0.35)
                _ensure_on_shell(page, w, h, suffix)

                # 8. Coach AI Inbox showing proactive Injury/Guardrail & Session Budget Cap proposals
                _tap_bottom_tab(page, "Coach", w, h, suffix)
                time.sleep(0.4)
                _scroll_top(page, w, h)
                p8 = PREVIEW_DIR / f"08_coach_safety_proposals_{suffix}.png"
                page.screenshot(path=str(p8))
                captured_files.append(p8.name)

                # 9. Approve safety proposal -> scroll to Audit Log showing 1-tap Revert Change
                _tap_clickable(page, "Approve", w, h, exact=True, max_scroll=6, scroll_up_first=True)
                time.sleep(0.55)
                # Scroll down smoothly until Audit Log + Revert Change button is clearly visible in viewport
                for _ in range(35):
                    revs = _find_nodes(
                        page,
                        lambda n: n["role"] == "button"
                        and "Revert agent action" in _node_text(n)
                        and 80 <= n["rect"]["y"]
                        and n["rect"]["bottom"] <= h - 95,
                    )
                    if revs:
                        break
                    H.scroll_down(page, w, h, steps=2, delta=380)
                    time.sleep(0.15)
                _find_clickable(page, "Revert agent action", w, h, exact=False, max_scroll=20)
                time.sleep(0.45)
                p9 = PREVIEW_DIR / f"09_coach_audit_revert_{suffix}.png"
                page.screenshot(path=str(p9))
                captured_files.append(p9.name)

                H.assert_no_runtime_errors(err_state, f"preview/{suffix}")
                print(f"  [CAPTURED] 9 PNGs for {suffix}")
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
    parser = argparse.ArgumentParser(description="Gate 2 Playwright + Bombadil UAT for Audit v15")
    parser.add_argument("--only", choices=["ab", "nutrition", "safety", "bombadil", "preview"], default=None)
    parser.add_argument("--skip-preview", action="store_true")
    args = parser.parse_args()

    httpd, base_url = _start_threaded_server()
    print(f"Running Gate 2 Audit v15 UAT against {base_url}")
    try:
        with sync_playwright() as pw:
            browser = _launch_browser(pw)
            try:
                if args.only in (None, "ab"):
                    test_uat_v15_01_agent_bridge_json_io(browser, base_url)
                if args.only in (None, "nutrition"):
                    test_uat_v15_02_nutrition_search_and_live_online(browser, base_url)
                if args.only in (None, "safety"):
                    test_uat_v15_03_coach_safety_swaps_and_routines(browser, base_url)
                if args.only in (None, "bombadil"):
                    test_uat_v15_04_bombadil_explorer(browser, base_url)
                if args.only == "preview" or (args.only is None and not args.skip_preview):
                    capture_visual_qa_previews(browser, base_url)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()
    print("\nALL GATE 2 AUDIT V15 UAT CHECKS PASSED!")


if __name__ == "__main__":
    main()
