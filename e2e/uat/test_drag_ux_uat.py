"""Gate 2 Live Playwright UAT Suite for Collapse-on-Drag, Drop-Slot Indicator & Edge Auto-Scroll.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-DRAG-01 (`390x844` Light — 7-exercise Full Body A active workout):
  - Hold drag icon -> all cards collapse into 56dp (64dp w/ margin) thin rows, set rows disappear,
    floating proxy card elevates with shifted light contrast (#FCFBF8) + #FF4F00 border + shadow,
    and live #FF4F00 indicator line + dotted border outline (`Drop here`) appear.
  - Drag slowly down & back up -> live drop indicator moves down then back up with pixel-verified
    #FF4F00 line and dotted outline at the target slot.
  - Release -> locks into new slot, indicators clear, all cards expand back with normal colors &
    set rows, order persists across `page.reload()`, and post-drop set completion still works.
- UAT-DRAG-02 (`390x844` Light — Middle-item micro-jitter guard + Continuous Bidirectional Auto-Scroll):
  - Middle exercise (index 3) hold + 2px micro-jitter + release preserves exact order.
  - Bottom exercise (index 6) -> single continuous drag to top edge genuinely auto-scrolls the
    screen upward and drops at index 0; persists across `page.reload()`.
  - Top exercise (index 0) -> single continuous drag to bottom edge genuinely auto-scrolls the
    screen downward and drops at index 6; persists across `page.reload()`.
- UAT-DRAG-03 (`360x800` Dark — 7-exercise Full Body A active workout):
  - Dark mode collapse, shifted dark contrast proxy (#282722) + #FF4F00 border, live drop indicator
    line & dotted outline tracking down & up, expand-back, continuous bidirectional edge auto-scroll
    (6->0 and 0->6 in one drag each), and `page.reload()` persistence (including Dark theme).
- UAT-DRAG-04 (`360x800` Dark & `390x844` Light — Routine `_TrainingDayEditorSheet`):
  - Collapsible drag-to-reorder inside the Edit Training Day bottom sheet with live `Drop here`
    indicator line + dotted outline, expand-back, `Save Training Day`, and `page.reload()` persistence.
- UAT-DRAG-05 (Runtime & Layout Integrity):
  - 0 console errors, 0 page errors, 0 Flutter framework / RenderFlex overflow warnings,
    0 failed local requests, and 0 horizontal DOM overflows throughout.
"""

import functools
import http.server
import struct
import sys
import threading
import time
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H


FULL_BODY_A_IDS = [
    "ex_leg_press",
    "ex_incline_db_press",
    "ex_incline_db_curl",
    "ex_seated_cable_row",
    "ex_cable_lateral_raise",
    "ex_cable_crunch",
    "ex_lying_leg_curl",
]

ID_TO_NAME = {
    "ex_leg_press": "45-Degree Leg Press",
    "ex_incline_db_press": "Incline Dumbbell Press",
    "ex_incline_db_curl": "Incline Dumbbell Curl",
    "ex_seated_cable_row": "Seated Cable Row",
    "ex_cable_lateral_raise": "Single-Arm Cable Lateral Raise",
    "ex_cable_crunch": "Kneeling Cable Crunch",
    "ex_lying_leg_curl": "Lying Leg Curl",
}


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def _start_threaded_server(directory: Path = H.WEB_BUILD_DIR):
    assert directory.exists(), f"Missing Flutter web build at {directory}"
    handler = functools.partial(_QuietHandler, directory=str(directory))
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, f"http://127.0.0.1:{port}"


def _decode_png_rgb(png_bytes: bytes):
    """Decodes an 8-bit RGB/RGBA PNG into (width, height, bpp, bytearray) using stdlib only."""
    assert png_bytes[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG bytes"
    pos = 8
    width = height = color_type = 0
    idat = bytearray()
    while pos < len(png_bytes):
        length = struct.unpack(">I", png_bytes[pos : pos + 4])[0]
        ctype = png_bytes[pos + 4 : pos + 8]
        chunk = png_bytes[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, _bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    raw = zlib.decompress(bytes(idat))
    bpp = 4 if color_type == 6 else 3
    stride = width * bpp
    recon = bytearray(height * stride)
    for row in range(height):
        filt = raw[row * (stride + 1)]
        row_in = raw[row * (stride + 1) + 1 : (row + 1) * (stride + 1)]
        off = row * stride
        for i in range(stride):
            a = recon[off + i - bpp] if i >= bpp else 0
            b = recon[off - stride + i] if row > 0 else 0
            c = recon[off - stride + i - bpp] if (row > 0 and i >= bpp) else 0
            val = row_in[i]
            if filt == 0:
                recon[off + i] = val
            elif filt == 1:
                recon[off + i] = (val + a) & 0xFF
            elif filt == 2:
                recon[off + i] = (val + b) & 0xFF
            elif filt == 3:
                recon[off + i] = (val + ((a + b) >> 1)) & 0xFF
            elif filt == 4:
                pa_p = a + b - c
                pa, pb, pc = abs(pa_p - a), abs(pa_p - b), abs(pa_p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                recon[off + i] = (val + pr) & 0xFF
    return width, height, bpp, recon


def _count_pixels_in_rect(img, rect_css, dpr: int, predicate):
    """Counts pixels matching `predicate(r, g, b)` inside a CSS-coordinate rectangle."""
    width, height, bpp, recon = img
    stride = width * bpp
    x0 = max(0, min(width - 1, int(rect_css["x"] * dpr)))
    y0 = max(0, min(height - 1, int(rect_css["y"] * dpr)))
    x1 = max(x0 + 1, min(width, int((rect_css["x"] + rect_css["w"]) * dpr)))
    y1 = max(y0 + 1, min(height, int((rect_css["y"] + rect_css["h"]) * dpr)))
    hits = 0
    for y in range(y0, y1):
        row_off = y * stride
        for x in range(x0, x1):
            px = row_off + x * bpp
            if predicate(recon[px], recon[px + 1], recon[px + 2]):
                hits += 1
    return hits


def _is_accent_orange(r, g, b):
    # Braun Signal Orange #FF4F00 (255, 79, 0) with antialiasing/blending tolerance
    return r >= 210 and 45 <= g <= 130 and b <= 45


def _is_light_proxy_surface(r, g, b):
    # Braun Signal Ivory #FFF4EC (255, 244, 236) — distinct from #FFFFFF cards
    return 248 <= r <= 255 and 236 <= g <= 250 and 226 <= b <= 244


def _is_dark_proxy_surface(r, g, b):
    # #282722 (40, 39, 34) — distinctly lighter than dark card #1A1A18 (26, 26, 24)
    return 35 <= r <= 47 and 34 <= g <= 46 and 29 <= b <= 42


def _dump_all_semantics(page):
    return page.evaluate("""() => {
        const out = [];
        function walk(root) {
            for (const el of root.querySelectorAll('flt-semantics')) {
                const r = el.getBoundingClientRect();
                const lbl = el.getAttribute('aria-label') || '';
                const txt = (el.textContent || '').trim();
                const shortTxt = txt.length <= 160 ? txt : '';
                if (lbl || shortTxt) {
                    out.push({
                        id: el.id || '',
                        role: el.getAttribute('role') || '',
                        label: lbl,
                        text: shortTxt,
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
            for (const el of root.querySelectorAll('*')) {
                if (el.shadowRoot) walk(el.shadowRoot);
            }
        }
        walk(document);
        return out;
    }""")


def _find_drop_here_node(page):
    matches = []
    for s in _dump_all_semantics(page):
        if (s["text"] == "Drop here" or s["label"] == "Drop here") and s["rect"]["w"] > 100 and 40 <= s["rect"]["h"] <= 95:
            matches.append(s)
    if not matches:
        return None
    # Prefer the exact DottedDropSlotIndicator node (~76px tall)
    matches.sort(key=lambda m: abs(m["rect"]["h"] - 76))
    return matches[0]


def _count_set_row_nodes(page):
    sems = _dump_all_semantics(page)
    return sum(
        1
        for s in sems
        if (
            "Adjust set " in s["label"]
            or "Complete set " in s["label"]
            or s["text"] == "Add Set"
            or s["label"] == "Add Set"
        )
        and s["rect"]["h"] > 0
    )


def _find_compact_exercise_nodes(page):
    """Returns compact collapsed rows (`<Exercise Name>\\n3x10`) during drag."""
    out = []
    for s in _dump_all_semantics(page):
        txt = s["text"] or s["label"]
        if any(name in txt for name in ID_TO_NAME.values()) and "×" in txt and "Target:" not in txt:
            if s["rect"]["w"] > 200 and 30 <= s["rect"]["h"] <= 72:
                out.append(s)
    return out


def _find_warmup_y(page):
    for s in _dump_all_semantics(page):
        txt = s["text"] or s["label"]
        if "Warm-up:" in txt and s["rect"]["w"] > 80 and s["rect"]["h"] < 60:
            return s["rect"]["y"]
    return None


def _find_expanded_handle(page, exercise_name):
    for s in _dump_all_semantics(page):
        combined = (s["label"] or "") + "\n" + (s["text"] or "")
        if (
            s["role"] == "button"
            and f"Watch form video for {exercise_name}" in combined
            and s["rect"]["h"] > 0
            and s["rect"]["w"] < 340
        ):
            r = s["rect"]
            return (r["x"] - 22, r["y"] + r["h"] / 2), r
    return None, None


def _scroll_handle_into_view(page, exercise_name, vw, vh, top_limit=140, bottom_limit=None):
    if bottom_limit is None:
        bottom_limit = vh - 165
    page.mouse.move(vw // 2, vh // 2)
    for _ in range(50):
        center, rect = _find_expanded_handle(page, exercise_name)
        if center is not None:
            cx, cy = center
            if top_limit <= cy <= bottom_limit:
                return center, rect
            delta = 260 if cy > bottom_limit else -260
            page.mouse.wheel(0, delta)
            time.sleep(0.08)
        else:
            page.mouse.wheel(0, 340)
            time.sleep(0.08)
    raise AssertionError(f"Could not scroll drag handle for '{exercise_name}' into view")


def _active_order(page):
    snap = H.get_persisted_snapshot(page)
    assert snap and snap.get("activeSession"), "Expected activeSession in persisted snapshot"
    return [e["exerciseId"] for e in snap["activeSession"]["exercises"]]


def _start_full_body_a(page, vw, vh, dark: bool = False):
    if dark:
        H.tap(page.get_by_role("tab", name="Coach").first)
        time.sleep(0.35)
        H.tap(page.get_by_role("button", name="Dark").first)
        time.sleep(0.35)
        r, g, b = H.sample_screenshot_rgb(page, 6, 6)
        assert max(r, g, b) < 40, f"Expected dark background RGB < 40, got {(r, g, b)}"

    H.tap(page.get_by_role("tab", name="Routines").first)
    time.sleep(0.4)
    H.tap(page.get_by_role("button", name="Activate routine Full Body 3-Day").first)
    time.sleep(0.4)
    H.tap(page.get_by_role("tab", name="Workout").first)
    time.sleep(0.45)

    start_btn = page.get_by_role("button", name="Start Workout").first
    if start_btn.count() == 0:
        start_btn = page.get_by_text("Start Workout").first
    H.tap(start_btn)
    time.sleep(0.7)
    H.assert_no_horizontal_overflow(page, vw, f"start-full-body-a-{vw}x{vh}")
    order = _active_order(page)
    assert order == FULL_BODY_A_IDS, f"Expected 7 Full Body A lifts, got {order}"


def _is_dashed_outline_pixel(r, g, b, dark: bool):
    """Matches DottedDropOutlinePainter stroke pixels (both crisp #FF4F00 and accentSignalTint-blended)."""
    if dark:
        # Dark mode: #FF4F00 blended under 42% #3D1C0E -> approx (169, 58, 8) up to (255, 79, 0)
        return r >= 135 and (r - b) >= 110 and g <= 130
    # Light mode: #FF4F00 blended under 65% #FFEDE5 -> approx (253, 183, 150) up to (255, 79, 0)
    return r >= 225 and (r - b) >= 65 and g <= 205


def _count_horizontal_dash_runs(img, y_css: float, x_start_css: float, x_end_css: float, dpr: int, dark: bool):
    """Counts distinct contiguous horizontal dash runs across a 3px-tall strip to verify dashed cadence."""
    width, height, bpp, recon = img
    stride = width * bpp
    x0 = max(0, min(width - 1, int(x_start_css * dpr)))
    x1 = max(x0 + 1, min(width, int(x_end_css * dpr)))
    y_center = int(y_css * dpr)
    best_runs = 0
    for dy in range(-3, 4):
        y = y_center + dy
        if y < 0 or y >= height:
            continue
        row_off = y * stride
        runs = 0
        in_run = False
        run_len = 0
        for x in range(x0, x1):
            px = row_off + x * bpp
            hit = _is_dashed_outline_pixel(recon[px], recon[px + 1], recon[px + 2], dark)
            if hit:
                run_len += 1
                if not in_run:
                    in_run = True
            else:
                if in_run and 3 <= run_len <= 30:
                    runs += 1
                in_run = False
                run_len = 0
        if in_run and 3 <= run_len <= 30:
            runs += 1
        if runs > best_runs:
            best_runs = runs
    return best_runs


def _assert_drop_indicator_pixels(page, drop_rect, dpr: int, dark: bool, label: str, require_uncovered_dashes: bool = True):
    """Verifies BOTH the #FF4F00 top indicator line AND dashed/dotted border outline render."""
    img = _decode_png_rgb(page.screenshot())
    # Top 8px band of DottedDropSlotIndicator holds the 6px accent indicator line + circular caps
    line_band = {
        "x": drop_rect["x"],
        "y": drop_rect["y"],
        "w": drop_rect["w"],
        "h": 8,
    }
    line_orange = _count_pixels_in_rect(img, line_band, dpr, _is_accent_orange)
    assert line_orange >= 300, (
        f"[{label}] Expected crisp #FF4F00 drop indicator line pixels >= 300 in {line_band}, got {line_orange}"
    )

    if require_uncovered_dashes:
        # Check dashed outline cadence along the top edge (y + 12.75) and bottom edge (y + h - 8.75)
        x_start = drop_rect["x"] + 20
        x_end = drop_rect["x"] + drop_rect["w"] - 20
        top_runs = _count_horizontal_dash_runs(img, drop_rect["y"] + 12.75, x_start, x_end, dpr, dark)
        bot_runs = _count_horizontal_dash_runs(img, drop_rect["y"] + drop_rect["h"] - 8.75, x_start, x_end, dpr, dark)
        assert max(top_runs, bot_runs) >= 8, (
            f"[{label}] Expected >= 8 distinct dashed segments on dotted drop outline "
            f"(top_runs={top_runs}, bot_runs={bot_runs}, drop_rect={drop_rect})"
        )
    return img


def _assert_proxy_contrast_pixels(img, pointer_y: float, vw: int, dpr: int, dark: bool, label: str):
    """Verifies elevated floating proxy card renders shifted contrast surface + #FF4F00 border."""
    # Floating proxy is centered vertically around pointer_y, height=56, left~18, width~vw-36
    proxy_top = max(0, pointer_y - 28)
    proxy_interior = {"x": 110, "y": proxy_top + 6, "w": max(80, vw - 220), "h": 44}
    proxy_border = {"x": 14, "y": proxy_top - 2, "w": vw - 28, "h": 60}
    surface_pred = _is_dark_proxy_surface if dark else _is_light_proxy_surface
    surface_hits = _count_pixels_in_rect(img, proxy_interior, dpr, surface_pred)
    border_hits = _count_pixels_in_rect(img, proxy_border, dpr, _is_accent_orange)
    assert surface_hits >= 1500, (
        f"[{label}] Expected shifted-contrast proxy surface ({'dark #282722' if dark else 'light #FCFBF8'}) "
        f"pixels >= 1500, got {surface_hits}"
    )
    assert border_hits >= 600, (
        f"[{label}] Expected #FF4F00 border + accent pixels on floating proxy >= 600, got {border_hits}"
    )


def _run_active_workout_suite(browser, base_url: str, vw: int, vh: int, dark: bool):
    tag = f"{'dark' if dark else 'light'}_{vw}x{vh}"
    dpr = 2
    ctx = browser.new_context(viewport={"width": vw, "height": vh}, device_scale_factor=dpr)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)
        _start_full_body_a(page, vw, vh, dark=dark)

        # Pre-drag baseline: set rows present, no Drop here, expanded cards
        set_count_before = _count_set_row_nodes(page)
        assert set_count_before >= 4, f"[{tag}] Expected visible set rows before drag, got {set_count_before}"
        assert _find_drop_here_node(page) is None, f"[{tag}] Drop indicator must not exist before drag"

        # 1. Hold drag handle on exercise 0 (45-Degree Leg Press) -> collapse + elevate + indicators
        (cx, cy), _ = _scroll_handle_into_view(page, "45-Degree Leg Press", vw, vh)
        page.mouse.move(cx, cy)
        page.mouse.down()
        time.sleep(0.85)  # 500ms DelayedMultiDrag + 180ms collapse animation

        drop_hold = _find_drop_here_node(page)
        assert drop_hold is not None, f"[{tag}] Drop here indicator did not appear on hold"
        assert 70 <= drop_hold["rect"]["h"] <= 82, f"[{tag}] Expected 76dp drop slot height, got {drop_hold['rect']}"

        set_count_held = _count_set_row_nodes(page)
        assert set_count_held == 0, f"[{tag}] Expected 0 set rows while collapsed in drag mode, got {set_count_held}"

        compact_cards = _find_compact_exercise_nodes(page)
        assert len(compact_cards) >= 5, f"[{tag}] Expected >=5 collapsed compact cards visible simultaneously, got {len(compact_cards)}"
        for c in compact_cards:
            assert c["rect"]["h"] <= 68, f"[{tag}] Card did not collapse to compact row: {c}"

        img_hold = _assert_drop_indicator_pixels(
            page, drop_hold["rect"], dpr, dark, f"{tag}/hold", require_uncovered_dashes=False
        )
        _assert_proxy_contrast_pixels(img_hold, cy, vw, dpr, dark, f"{tag}/hold")

        # 2. Drag slowly DOWN -> Drop here moves down + pixels follow
        y_down_target = min(vh - 140, int(cy) + 250)
        for y in range(int(cy), y_down_target + 1, 14):
            page.mouse.move(cx, y)
            time.sleep(0.025)
        time.sleep(0.25)
        drop_down = _find_drop_here_node(page)
        assert drop_down is not None, f"[{tag}] Drop indicator missing after downward drag"
        assert drop_down["rect"]["y"] > drop_hold["rect"]["y"] + 90, (
            f"[{tag}] Expected drop slot Y to move down: hold={drop_hold['rect']['y']} -> down={drop_down['rect']['y']}"
        )
        img_down = _assert_drop_indicator_pixels(page, drop_down["rect"], dpr, dark, f"{tag}/down")
        _assert_proxy_contrast_pixels(img_down, y_down_target, vw, dpr, dark, f"{tag}/down")

        # 3. Drag slowly BACK UP -> Drop here moves back up to slot 1 (y~367)
        y_up_target = int(cy) + 25
        for y in range(y_down_target, y_up_target - 1, -14):
            page.mouse.move(cx, y)
            time.sleep(0.025)
        time.sleep(0.25)
        drop_up = _find_drop_here_node(page)
        assert drop_up is not None, f"[{tag}] Drop indicator missing after upward drag"
        assert drop_up["rect"]["y"] < drop_down["rect"]["y"] - 80, (
            f"[{tag}] Expected drop slot Y to move back up: down={drop_down['rect']['y']} -> up={drop_up['rect']['y']}"
        )
        # Settle pointer in lower half of the target slot (above next card's midpoint) so the floating proxy
        # does not occlude the top #FF4F00 indicator line or top dashed outline border.
        page.mouse.move(cx, drop_up["rect"]["y"] + 54)
        time.sleep(0.2)
        drop_up = _find_drop_here_node(page)
        assert drop_up is not None and drop_up["rect"]["y"] < drop_down["rect"]["y"] - 80, (
            f"[{tag}] Drop slot shifted unexpectedly while hovering slot lower half: {drop_up}"
        )
        _assert_drop_indicator_pixels(page, drop_up["rect"], dpr, dark, f"{tag}/up")

        # 4. Release -> locks into new slot, expands back, normal colors, persists across reload
        page.mouse.up()
        time.sleep(0.55)
        assert _find_drop_here_node(page) is None, f"[{tag}] Drop indicator lingered after release"
        assert _count_set_row_nodes(page) >= 4, f"[{tag}] Set rows did not expand back after release"
        H.assert_no_horizontal_overflow(page, vw, f"{tag}/after-drop")

        order_after_drop = _active_order(page)
        assert order_after_drop[0] != "ex_leg_press", (
            f"[{tag}] Expected 45-Degree Leg Press to move from index 0, got {order_after_drop}"
        )
        moved_idx = order_after_drop.index("ex_leg_press")
        assert 1 <= moved_idx <= 4, f"[{tag}] Unexpected moved index {moved_idx} in {order_after_drop}"

        # Reload and verify exact order & theme persisted!
        page.reload(wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)
        assert _active_order(page) == order_after_drop, (
            f"[{tag}] Order did not persist across reload: {_active_order(page)} vs {order_after_drop}"
        )
        if dark:
            r, g, b = H.sample_screenshot_rgb(page, 6, 6)
            assert max(r, g, b) < 40, f"[{tag}] Dark mode did not persist across reload: {(r, g, b)}"

        # 5. Middle-item (index 3) hold + 2px micro-jitter + release preserves exact order
        mid_id = order_after_drop[3]
        (mx, my), _ = _scroll_handle_into_view(page, ID_TO_NAME[mid_id], vw, vh)
        page.mouse.move(mx, my)
        page.mouse.down()
        time.sleep(0.85)
        assert _find_drop_here_node(page) is not None, f"[{tag}] Middle-item hold did not enter drag mode"
        page.mouse.move(mx, my + 2)  # < 6px jitter guard
        time.sleep(0.15)
        page.mouse.up()
        time.sleep(0.55)
        assert _find_drop_here_node(page) is None, f"[{tag}] Drop indicator lingered after micro-jitter release"
        assert _active_order(page) == order_after_drop, (
            f"[{tag}] Middle-item 2px micro-jitter accidentally reordered: {_active_order(page)} vs {order_after_drop}"
        )

        # 6. Continuous single-drag Edge Auto-Scroll: BOTTOM (index 6) -> TOP (index 0)
        # Scroll all the way down so the bottom lift sits in the upper-mid viewport (real bottom-of-workout position),
        # causing collapsed scrollOffset to start near maxScrollExtent with top cards scrolled off-top.
        bottom_id = order_after_drop[6]
        (bx, by), _ = _scroll_handle_into_view(
            page, ID_TO_NAME[bottom_id], vw, vh, top_limit=140, bottom_limit=340
        )
        page.mouse.move(bx, by)
        page.mouse.down()
        time.sleep(0.85)
        assert _find_drop_here_node(page) is not None, f"[{tag}] Bottom hold did not enter drag mode"
        first_id_before_up = order_after_drop[0]
        first_name_before_up = ID_TO_NAME[first_id_before_up]

        def _find_compact_card_y(ex_name):
            for s in _dump_all_semantics(page):
                txt = s["text"] or s["label"]
                if ex_name in txt and "×" in txt and "Target:" not in txt and s["rect"]["w"] > 200:
                    return s["rect"]["y"]
            return None

        top_card_y_before_up = _find_compact_card_y(first_name_before_up)
        # Drag continuously to top edge hot-zone (scroll viewport starts at y=81 -> hold at y=92)
        for y in range(int(by), 92, -16):
            page.mouse.move(bx, y)
            time.sleep(0.025)
        page.mouse.move(bx, 92)
        # Hold steady at top edge while EdgeDraggingAutoScroller scrolls screen upward
        time.sleep(1.5)
        top_card_y_after_up = _find_compact_card_y(first_name_before_up)
        assert top_card_y_after_up is not None, (
            f"[{tag}] Expected top exercise '{first_name_before_up}' visible after upward auto-scroll"
        )
        # Because top-edge auto-scroll scrolls viewport UP, existing cards shift DOWN on screen (+Y)
        assert top_card_y_before_up is None or top_card_y_after_up >= top_card_y_before_up + 120, (
            f"[{tag}] Expected top-edge auto-scroll to scroll viewport upward by >=120px "
            f"(card '{first_name_before_up}' y: {top_card_y_before_up} -> {top_card_y_after_up})"
        )
        drop_at_top = _find_drop_here_node(page)
        assert drop_at_top is not None and drop_at_top["rect"]["y"] < top_card_y_after_up, (
            f"[{tag}] Expected Drop here ABOVE '{first_name_before_up}' (y={top_card_y_after_up}), got {drop_at_top}"
        )
        _assert_drop_indicator_pixels(page, drop_at_top["rect"], dpr, dark, f"{tag}/autoscroll-top")
        print(
            f"  [{tag}] Upward auto-scroll verified: '{first_name_before_up}' y {top_card_y_before_up} -> {top_card_y_after_up}, "
            f"Drop here y={drop_at_top['rect']['y']}",
            flush=True,
        )

        page.mouse.up()
        time.sleep(0.55)
        order_after_b2t = _active_order(page)
        assert order_after_b2t[0] == bottom_id, (
            f"[{tag}] Expected bottom lift {bottom_id} at index 0 after single continuous drag, got {order_after_b2t}"
        )
        # Reload and verify index 0 persisted!
        page.reload(wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)
        assert _active_order(page) == order_after_b2t, f"[{tag}] Bottom->top order failed to persist reload"

        # 7. Continuous single-drag Edge Auto-Scroll: TOP (index 0) -> BOTTOM (index 6)
        top_id = order_after_b2t[0]
        second_name = ID_TO_NAME[order_after_b2t[1]]
        (tx, ty), _ = _scroll_handle_into_view(page, ID_TO_NAME[top_id], vw, vh)
        page.mouse.move(tx, ty)
        page.mouse.down()
        time.sleep(0.85)
        second_card_y_before_down = _find_compact_card_y(second_name)
        assert second_card_y_before_down is not None and second_card_y_before_down >= 200, (
            f"[{tag}] Expected '{second_name}' near top before downward auto-scroll, got y={second_card_y_before_down}"
        )

        # Drag continuously to bottom edge hot-zone (scroll viewport ends above bottom nav at vh - 67)
        bottom_edge_y = vh - 78
        for y in range(int(ty), bottom_edge_y, 16):
            page.mouse.move(tx, y)
            time.sleep(0.025)
        page.mouse.move(tx, bottom_edge_y)
        # Hold steady at bottom edge while EdgeDraggingAutoScroller scrolls screen downward
        time.sleep(1.5)
        second_card_y_after_down = _find_compact_card_y(second_name)
        # Downward auto-scroll shifts upper cards UP (-Y) or off-top (None)
        assert second_card_y_after_down is None or second_card_y_after_down <= second_card_y_before_down - 120, (
            f"[{tag}] Expected bottom-edge auto-scroll to scroll viewport downward by >=120px "
            f"(card '{second_name}' y: {second_card_y_before_down} -> {second_card_y_after_down})"
        )
        drop_at_bot = _find_drop_here_node(page)
        assert drop_at_bot is not None, f"[{tag}] Drop here missing at bottom slot after downward auto-scroll"
        _assert_drop_indicator_pixels(page, drop_at_bot["rect"], dpr, dark, f"{tag}/autoscroll-bottom")
        print(
            f"  [{tag}] Downward auto-scroll verified: '{second_name}' y {second_card_y_before_down} -> {second_card_y_after_down}, "
            f"Drop here y={drop_at_bot['rect']['y']}",
            flush=True,
        )

        page.mouse.up()
        time.sleep(0.55)
        order_after_t2b = _active_order(page)
        assert order_after_t2b[6] == top_id, (
            f"[{tag}] Expected top lift {top_id} at index 6 after single continuous drag, got {order_after_t2b}"
        )
        # Reload and verify index 6 persisted!
        page.reload(wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)
        assert _active_order(page) == order_after_t2b, f"[{tag}] Top->bottom order failed to persist reload"

        # 8. Post-reorder interactivity check: complete set 1 of the now-first exercise
        first_name = ID_TO_NAME[order_after_t2b[0]]
        set1_cb = page.get_by_role("checkbox", name=f"Complete set 1 of {first_name}").first
        H.tap(set1_cb)
        time.sleep(0.35)
        snap_done = H.get_persisted_snapshot(page)
        working_sets = [s for s in snap_done["activeSession"]["exercises"][0]["sets"] if not s.get("isWarmup")]
        assert working_sets[0]["completed"] is True, f"[{tag}] Set 1 check failed after drag reorder"

        H.assert_no_horizontal_overflow(page, vw, f"{tag}/final")
        H.assert_no_runtime_errors(errs, f"active-workout-{tag}")
        print(f"PASS active workout drag UX + bidirectional edge auto-scroll ({tag})", flush=True)
    finally:
        ctx.close()


def _run_routine_editor_suite(browser, base_url: str, vw: int, vh: int, dark: bool):
    tag = f"routine_{'dark' if dark else 'light'}_{vw}x{vh}"
    dpr = 2
    ctx = browser.new_context(viewport={"width": vw, "height": vh}, device_scale_factor=dpr)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)

        if dark:
            H.tap(page.get_by_role("tab", name="Coach").first)
            time.sleep(0.35)
            H.tap(page.get_by_role("button", name="Dark").first)
            time.sleep(0.35)

        H.tap(page.get_by_role("tab", name="Routines").first)
        time.sleep(0.4)

        # Scroll to Full Body 3-Day and tap card to expand
        page.mouse.move(vw // 2, vh // 2)
        expanded = False
        for _ in range(10):
            nodes = [
                s
                for s in H.dump_semantics(page)
                if "Full Body 3-Day" in (s["label"] + s["text"]) and s["rect"]["h"] > 40
            ]
            if nodes and 80 <= nodes[0]["rect"]["y"] <= vh - 200:
                r = nodes[0]["rect"]
                page.mouse.click(r["x"] + 80, r["y"] + 30)
                time.sleep(0.45)
                expanded = True
                break
            page.mouse.wheel(0, 280)
            time.sleep(0.08)
        assert expanded, f"[{tag}] Could not expand Full Body 3-Day card"

        H.tap(page.get_by_role("button", name="Edit training day Full Body A").first)
        time.sleep(0.55)

        # Scroll sheet down so Incline Dumbbell Press is cleanly visible
        page.mouse.move(vw // 2, vh // 2)
        for _ in range(10):
            page.mouse.wheel(0, 220)
            time.sleep(0.05)
        time.sleep(0.3)

        sems = H.dump_semantics(page)
        ex1 = [
            s
            for s in sems
            if "Incline Dumbbell Press" in s["label"] and s["rect"]["h"] > 100 and 110 <= s["rect"]["y"] <= vh - 220
        ]
        assert ex1, f"[{tag}] Could not locate expanded Incline Dumbbell Press card in routine editor"
        hx = 54  # 20 sheet padding + 12 card padding + 22 half-handle
        hy = ex1[0]["rect"]["y"] + 12 + 22

        page.mouse.move(hx, hy)
        page.mouse.down()
        time.sleep(0.85)

        drop_hold = _find_drop_here_node(page)
        assert drop_hold is not None, f"[{tag}] Routine editor Drop here indicator did not appear on hold"

        # Locate collapsed Incline Dumbbell Curl & Seated Cable Row to drag cleanly past them
        def _find_routine_compact_y(ex_name):
            for s in _dump_all_semantics(page):
                txt = s["text"] or s["label"]
                if ex_name in txt and "×" in txt and s["rect"]["w"] > 200 and s["rect"]["h"] <= 72:
                    return s["rect"]["y"]
            return None

        curl_y = _find_routine_compact_y("Incline Dumbbell Curl")
        row_y = _find_routine_compact_y("Seated Cable Row")
        assert curl_y is not None and row_y is not None, (
            f"[{tag}] Expected collapsed routine cards visible: curl_y={curl_y}, row_y={row_y}"
        )
        # Drag down past Seated Cable Row's midpoint so Incline Dumbbell Press moves from index 1 -> index 3
        target_y = min(vh - 95, row_y + 52)
        for y in range(int(hy), int(target_y) + 1, 14):
            page.mouse.move(hx, y)
            time.sleep(0.025)
        time.sleep(0.25)
        drop_moved = _find_drop_here_node(page)
        assert drop_moved is not None and drop_moved["rect"]["y"] >= curl_y + 40, (
            f"[{tag}] Routine editor Drop here did not move past Incline Dumbbell Curl (curl_y={curl_y}): {drop_moved}"
        )
        _assert_drop_indicator_pixels(page, drop_moved["rect"], dpr, dark, f"{tag}/moved")

        page.mouse.up()
        time.sleep(0.5)
        assert _find_drop_here_node(page) is None, f"[{tag}] Routine editor Drop here lingered after release"

        H.tap(page.get_by_role("button", name="Save Training Day").first)
        time.sleep(0.45)

        def _saved_fb_a_order():
            snap = H.get_persisted_snapshot(page)
            fb = [r for r in snap["routines"] if r["id"] == "routine_full_body"][0]
            return [e["exerciseId"] for e in fb["days"][0]["exercises"]]

        saved_order = _saved_fb_a_order()
        assert saved_order != FULL_BODY_A_IDS, f"[{tag}] Routine exercise order did not change: {saved_order}"
        assert saved_order.index("ex_incline_db_press") > 1, (
            f"[{tag}] Expected ex_incline_db_press to move past index 1, got {saved_order}"
        )

        # Persist across reload
        page.reload(wait_until="domcontentloaded", timeout=30000)
        H.wait_for_app_ready(page, timeout=45000)
        assert _saved_fb_a_order() == saved_order, (
            f"[{tag}] Routine exercise order did not persist reload: {_saved_fb_a_order()} vs {saved_order}"
        )

        H.assert_no_horizontal_overflow(page, vw, f"{tag}/final")
        H.assert_no_runtime_errors(errs, tag)
        print(f"PASS routine editor collapsible drag-reorder ({tag})", flush=True)
    finally:
        ctx.close()


def run_all():
    httpd, base_url = _start_threaded_server()
    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                _run_active_workout_suite(browser, base_url, 390, 844, dark=False)
                _run_active_workout_suite(browser, base_url, 360, 800, dark=True)
                _run_routine_editor_suite(browser, base_url, 390, 844, dark=False)
                _run_routine_editor_suite(browser, base_url, 360, 800, dark=True)
            finally:
                browser.close()
    finally:
        httpd.shutdown()
    print("\nALL GATE 2 DRAG UX UAT TESTS PASSED!", flush=True)


if __name__ == "__main__":
    run_all()
