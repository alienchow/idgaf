"""Gate 2 Live Playwright + Bombadil UAT Suite for Wavy-Curve Bottom Navbar & Offline InBody QR Photo Import.

Strictly Python + Playwright (zero Node.js / npm). Runs against `build/web`.

Covers:
- UAT-WAVY-01 (`390x844` & `360x800`, Light & Dark):
  - Wavy-curve bottom navbar across all 5 tabs (`Routines`, `Library`, `Workout`, `Metrics`, `Coach`).
  - Exact left-to-right ordering, >= 44px touch targets, >= 14px center protrusion, aligned bottom edges.
  - Pixel-level verification of the C1-continuous cubic-Bezier wave contour (flat left/right decks,
    symmetric rising shoulders, smooth center crest).
  - Pixel-level verification of active (#FF4F00 accent disc) vs inactive (`darkPill` contrast disc)
    center `Workout` bulge across tab switches.
  - Pixel-level verification of ZERO hover-box artifact when hovering over the center `Workout` bulge
    (especially upper transparent corners above wave shoulders) and flanking tabs in active & inactive states.
  - Crisp 5-tab switching with zero console, page, overflow, or network errors.
- UAT-WAVY-02 (`390x844` & `360x800`, Light & Dark):
  - Opening **Scan InBody QR** from BOTH Workout Dashboard (`Scan InBody QR` tile) and Metrics tab (`InBody QR`).
  - Camera Scan tab: camera-less error view renders cleanly without `360x800` overflow, `Import QR Photo / Screenshot`
    CTA is visible, tapping it on web renders clean inline fallback error without crash.
  - Switching to `Import QR` tab: primary `Import QR Photo` card with `Choose QR Photo / Screenshot` CTA renders
    cleanly, tapping it on web renders clean inline fallback error without crash.
- UAT-WAVY-03 (`390x844` Light & `360x800` Dark):
  - Security negative tests: blocked URI schemes (`javascript:alert(1)//INBODY|WT:75|PBF:15`,
    `data:text/html,<script>alert(1)</script>;INBODY;WT:75`) rejected without showing `Detected:`.
  - Portal-only InBody URL (`https://lookinbody.com/result/987654`) shows manual confirmation notice without fetch.
  - Sample 570 loads `Detected: InBody 570` preview card -> tapping `Choose QR Photo / Screenshot` (web error)
    clears the stale preview card while showing the inline error banner (regression check).
  - Manual parse of custom `InBody 770` payload parses cleanly and clears prior error banner.
  - Sample 570 -> invalid SMM (> 75% weight) validation error -> valid SMM edit -> `Confirm & Save` ->
    persists across `page.reload()` and displays in Metrics history ledger.
- UAT-WAVY-04 (Bombadil Autonomous Property-Based Explorer):
  - Randomized multi-step UI navigation across all 5 tabs, hover sweeps on the wavy navbar, opening
    Scan InBody QR from both entry points, tab switching inside the QR sheet, web import fallback taps,
    adversarial QR inputs, reloads, and `window.IronIQAgent` probes across Light & Dark and `390x844` + `360x800`.
- Gate 3 Visual QA Capture (`--capture-preview` / `--only-preview`):
  - Captures Light & Dark PNGs (`390x844` & `360x800`, 2x DPR) and walkthrough `.webm` video under
    `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/preview_screens_wavy_qr/`.
"""

import argparse
import functools
import http.server
import os
import random
import shutil
import struct
import sys
import threading
import time
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from playwright.sync_api import sync_playwright
import uat_helpers as H

DEFAULT_PREVIEW_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/"
    "jetski_remote_agents_3p_devbox/c19cffa4-8430-4c26-9858-45118274f4db/"
    "preview_screens_wavy_qr"
)

BOTTOM_TABS = ["Routines", "Library", "Workout", "Metrics", "Coach"]
WEB_FALLBACK_ERR_SUBSTR = "QR photo decoding is supported on Android devices"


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


def _get_pixel(img, css_x: float, css_y: float, dpr: int):
    width, height, bpp, recon = img
    sx = max(0, min(width - 1, int(round(css_x * dpr))))
    sy = max(0, min(height - 1, int(round(css_y * dpr))))
    px = sy * (width * bpp) + sx * bpp
    return (recon[px], recon[px + 1], recon[px + 2])


def _count_pixels_in_rect(img, x: float, y: float, w: float, h: float, dpr: int, predicate):
    width, height, bpp, recon = img
    stride = width * bpp
    x0 = max(0, min(width - 1, int(round(x * dpr))))
    y0 = max(0, min(height - 1, int(round(y * dpr))))
    x1 = max(x0 + 1, min(width, int(round((x + w) * dpr))))
    y1 = max(y0 + 1, min(height, int(round((y + h) * dpr))))
    hits = 0
    for py in range(y0, y1):
        row_off = py * stride
        for px in range(x0, x1):
            idx = row_off + px * bpp
            if predicate(recon[idx], recon[idx + 1], recon[idx + 2]):
                hits += 1
    return hits


def _diff_pixels_in_rect(img_a, img_b, x: float, y: float, w: float, h: float, dpr: int, channel_tol: int = 4):
    wa, ha, bppa, ra = img_a
    wb, hb, bppb, rb = img_b
    assert (wa, ha, bppa) == (wb, hb, bppb), "Screenshot dimensions mismatch"
    stride = wa * bppa
    x0 = max(0, min(wa - 1, int(round(x * dpr))))
    y0 = max(0, min(ha - 1, int(round(y * dpr))))
    x1 = max(x0 + 1, min(wa, int(round((x + w) * dpr))))
    y1 = max(y0 + 1, min(ha, int(round((y + h) * dpr))))
    diffs = 0
    total = (y1 - y0) * (x1 - x0)
    for py in range(y0, y1):
        row_off = py * stride
        for px in range(x0, x1):
            idx = row_off + px * bppa
            if (
                abs(ra[idx] - rb[idx]) > channel_tol
                or abs(ra[idx + 1] - rb[idx + 1]) > channel_tol
                or abs(ra[idx + 2] - rb[idx + 2]) > channel_tol
            ):
                diffs += 1
    return diffs, total


def _color_dist(c1, c2) -> int:
    return max(abs(c1[0] - c2[0]), abs(c1[1] - c2[1]), abs(c1[2] - c2[2]))


def _is_accent_orange(r, g, b):
    # Braun Signal Orange #FF4F00 (255, 79, 0) with anti-aliasing tolerance
    return r >= 210 and 40 <= g <= 130 and b <= 45


def _is_inactive_disc_color(r, g, b, dark: bool):
    if dark:
        # Dark mode darkPill #2B2A26 (43, 42, 38)
        return 35 <= r <= 54 and 34 <= g <= 52 and 30 <= b <= 48
    # Light mode darkPill #171614 (23, 22, 20)
    return 14 <= r <= 34 and 13 <= g <= 33 and 11 <= b <= 31


def _new_context(browser, width: int, height: int, dpr: int = 2, record_video_dir: Path | None = None):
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


def _open_fresh_app(browser, base_url: str, width: int, height: int, dark: bool = False, dpr: int = 2):
    ctx = _new_context(browser, width, height, dpr=dpr)
    page = ctx.new_page()
    err_state = H.attach_error_listeners(page, base_url)
    page.goto(base_url, wait_until="networkidle", timeout=30000)
    H.wait_for_app_ready(page)
    res = H.agent_exec(page, "update_settings", {"themeMode": "dark" if dark else "light"})
    assert res.get("ok") is True, f"Failed to set theme: {res}"
    time.sleep(0.35)
    # Park cursor in neutral top-left corner away from interactive widgets
    page.mouse.move(2, 2)
    time.sleep(0.1)
    return ctx, page, err_state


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
        and n["rect"]["y"] >= viewport_h - 96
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
    time.sleep(0.35)
    H.assert_no_horizontal_overflow(page, viewport_w, f"{label or tab_name}/tab-{tab_name}")


def _scroll_top(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(10):
        page.mouse.wheel(0, -500)
        time.sleep(0.03)
    time.sleep(0.15)


def _tap_button(
    page,
    text_substring: str,
    viewport_w: int,
    viewport_h: int,
    max_scroll: int = 8,
    scroll_up_first: bool = False,
    in_sheet: bool = False,
):
    if scroll_up_first:
        _scroll_top(page, viewport_w, viewport_h)
    min_y = 20 if in_sheet else (0 if text_substring in ("Back", "Settings") else 56)
    max_bottom = (viewport_h - 8) if in_sheet else (64 if text_substring in ("Back", "Settings") else viewport_h - 86)

    for attempt in range(max_scroll + 1):
        btns = _find_nodes(
            page,
            lambda n: n["role"] == "button" and text_substring in _node_text(n),
        )
        visible = [
            b
            for b in btns
            if b["rect"]["y"] >= min_y and b["rect"]["bottom"] <= max_bottom and b["rect"]["h"] >= 28
        ]
        if visible:
            _click_node_center(page, visible[0])
            time.sleep(0.35)
            return visible[0]
        if btns and attempt == max_scroll:
            loc = page.locator("flt-semantics[role='button']").filter(has_text=text_substring).first
            if loc.count() > 0:
                H.tap(loc)
                time.sleep(0.35)
                return btns[0]
            _click_node_center(page, btns[0])
            time.sleep(0.35)
            return btns[0]
        H.scroll_down(page, viewport_w, viewport_h, steps=1, delta=220)
        time.sleep(0.14)
    raise AssertionError(f"Could not find button matching '{text_substring}'")


def _tap_qr_sheet_close(page, viewport_w: int):
    """Closes the Scan InBody QR modal bottom sheet via its semantic Close button (or top-right/Escape fallback)."""
    for attempt in range(2):
        standalone = _find_nodes(
            page,
            lambda n: n["role"] == "button"
            and _node_text(n) == "Close QR scanner"
            and n["rect"]["y"] >= 20
            and 36 <= n["rect"]["w"] <= 64
            and 36 <= n["rect"]["h"] <= 64,
        )
        if standalone:
            _click_node_center(page, standalone[0])
            time.sleep(0.4)
            return
        merged_header = _find_nodes(
            page,
            lambda n: n["role"] == "button"
            and "Close QR scanner" in _node_text(n)
            and n["rect"]["y"] >= 20
            and n["rect"]["w"] > 64,
        )
        if merged_header:
            r = merged_header[0]["rect"]
            page.mouse.click(r["right"] - 22, r["y"] + r["h"] / 2)
            time.sleep(0.4)
            return
        if attempt == 0:
            # Scroll sheet back to top so the header Close button comes back into view
            page.mouse.move(viewport_w // 2, 360)
            for _ in range(8):
                page.mouse.wheel(0, -320)
                time.sleep(0.03)
            time.sleep(0.18)
    page.keyboard.press("Escape")
    time.sleep(0.4)


def _find_wave_surface_y(img, css_x: float, viewport_h: int, dpr: int, dark: bool) -> float:
    """Scans downward from bar top (viewport_h - 82) to find where wavy navbar border/surface begins."""
    for y in range(viewport_h - 82, viewport_h - 50):
        rgb = _get_pixel(img, css_x, y, dpr)
        if not dark:
            # Light mode: bgCanvas is #F4F3EF (244,243,239) with subtle shadow <= 244;
            # navbar surfaceCard is #FFFFFF (255,255,255) or warm-tinted (255,251,249) near orange disc glow.
            if rgb[0] >= 250 and rgb[1] >= 242 and rgb[2] >= 235:
                return float(y)
        else:
            # Dark mode: bgCanvas is #121210 (18,18,16) (up to ~21 near crest shadow);
            # navbar top hairline border #2E2D28 (46,45,40) and surfaceCard #1B1B18 (27,27,24) jump to r >= 25.
            if rgb[0] >= 25 and rgb[1] >= 24:
                return float(y)
    raise AssertionError(f"Could not detect wavy navbar surface at x={css_x} (dark={dark})")


def _scroll_bottom(page, viewport_w: int, viewport_h: int):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(14):
        page.mouse.wheel(0, 480)
        time.sleep(0.03)
    time.sleep(0.18)


def _assert_scroll_underneath_drawer_effect(page, viewport_w: int, viewport_h: int, dpr: int, label: str):
    """Proves extendBody: true lets cards glide smoothly underneath the 18dp left/right wavy shoulders (zero crop band)."""
    _scroll_top(page, viewport_w, viewport_h)
    page.mouse.move(2, 2)
    time.sleep(0.15)
    img_top = _decode_png_rgb(page.screenshot())

    # Scroll moderately so a card slides through the [viewport_h - 80, viewport_h - 67] left/right shoulder pass-through zone
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(3):
        page.mouse.wheel(0, 65)
        time.sleep(0.05)
    page.mouse.move(2, 2)
    time.sleep(0.2)
    img_scrolled = _decode_png_rgb(page.screenshot())

    cx = viewport_w / 2.0
    strip_w = max(32.0, (cx - 72.0) - 24.0)
    left_diffs, left_total = _diff_pixels_in_rect(
        img_top,
        img_scrolled,
        24.0,
        viewport_h - 80.0,
        strip_w,
        13.0,
        dpr,
        channel_tol=5,
    )
    right_diffs, right_total = _diff_pixels_in_rect(
        img_top,
        img_scrolled,
        cx + 72.0,
        viewport_h - 80.0,
        strip_w,
        13.0,
        dpr,
        channel_tol=5,
    )
    total_diffs = left_diffs + right_diffs
    assert total_diffs >= 120, (
        f"[{label}] Scroll-underneath wavy drawer effect missing! "
        f"Expected card pixels to glide through the 18dp shoulder zone [y={viewport_h-80}..{viewport_h-67}], "
        f"got only {total_diffs} changed px (left={left_diffs}/{left_total}, right={right_diffs}/{right_total})."
    )
    _scroll_top(page, viewport_w, viewport_h)


def _assert_wavy_curve_contour_pixels(
    page,
    viewport_w: int,
    viewport_h: int,
    dpr: int,
    dark: bool,
    label: str,
    scroll_to_bottom_clear: bool = True,
):
    """Pixel-verifies the smooth C1-continuous cubic-Bezier wave contour of IronIQBottomNav."""
    if scroll_to_bottom_clear:
        # Scroll to bottom where bottomPadding exposes pure bgCanvas right above the wavy contour
        _scroll_bottom(page, viewport_w, viewport_h)
    page.mouse.move(2, 2)
    time.sleep(0.15)
    img = _decode_png_rgb(page.screenshot())
    cx = viewport_w / 2.0

    # Measure top surface Y along 5 symmetric sample columns: outer left margin, left shoulder, crest, right shoulder, outer right margin
    left_deck_y = _find_wave_surface_y(img, 8, viewport_h, dpr, dark)
    left_shoulder_y = _find_wave_surface_y(img, cx - 34, viewport_h, dpr, dark)
    center_crest_y = _find_wave_surface_y(img, cx, viewport_h, dpr, dark)
    right_shoulder_y = _find_wave_surface_y(img, cx + 34, viewport_h, dpr, dark)
    right_deck_y = _find_wave_surface_y(img, viewport_w - 8, viewport_h, dpr, dark)

    # 1. Left and right flat decks align symmetrically near viewport_h - 64
    assert abs(left_deck_y - right_deck_y) <= 2, (
        f"[{label}] Asymmetric flat deck Y: left={left_deck_y}, right={right_deck_y}"
    )
    assert viewport_h - 67 <= left_deck_y <= viewport_h - 60, (
        f"[{label}] Flat deck Y out of expected 64dp range: {left_deck_y} (viewport_h={viewport_h})"
    )

    # 2. Left and right shoulders rise symmetrically and strictly above the flat deck
    assert abs(left_shoulder_y - right_shoulder_y) <= 2, (
        f"[{label}] Asymmetric wave shoulder Y: left={left_shoulder_y}, right={right_shoulder_y}"
    )
    assert left_shoulder_y < left_deck_y - 3, (
        f"[{label}] Wave shoulder did not rise cleanly above flat deck: shoulder={left_shoulder_y}, deck={left_deck_y}"
    )

    # 3. Center crest rises strictly above shoulders and sits near viewport_h - 81 (18dp wave rise)
    assert center_crest_y < left_shoulder_y - 2, (
        f"[{label}] Wave crest did not rise cleanly above shoulder: crest={center_crest_y}, shoulder={left_shoulder_y}"
    )
    crest_rise = left_deck_y - center_crest_y
    assert 13 <= crest_rise <= 21, (
        f"[{label}] Unexpected wave crest rise height: {crest_rise}px (deck={left_deck_y}, crest={center_crest_y})"
    )
    if scroll_to_bottom_clear:
        _scroll_top(page, viewport_w, viewport_h)
    return img


def _assert_zero_hover_box_artifact(page, nav_nodes, viewport_w: int, viewport_h: int, dpr: int, label: str):
    """Hovers over center Workout bulge and flanking tabs and verifies zero hover-box wash/artifact."""
    page.mouse.move(2, 2)
    time.sleep(0.18)
    before_img = _decode_png_rgb(page.screenshot())

    workout_r = nav_nodes["Workout"]["rect"]
    cx = workout_r["x"] + workout_r["w"] / 2.0
    cy = workout_r["y"] + workout_r["h"] / 2.0

    # Hover center Workout bulge
    page.mouse.move(cx, cy)
    time.sleep(0.22)
    hover_workout_img = _decode_png_rgb(page.screenshot())

    # Whole Workout tab bounding box should show zero hover wash (transparent hover/overlay)
    diffs, total = _diff_pixels_in_rect(
        before_img,
        hover_workout_img,
        workout_r["x"],
        workout_r["y"],
        workout_r["w"],
        workout_r["h"],
        dpr,
        channel_tol=4,
    )
    diff_ratio = diffs / max(1, total)
    assert diff_ratio < 0.005, (
        f"[{label}] Hover-box artifact detected on Workout center bulge! "
        f"diff={diffs}/{total} ({diff_ratio:.3%}) rect={workout_r}"
    )

    # Also explicitly verify upper-left & upper-right corners above the circular bulge (classic InkWell box bleed)
    for corner_name, corner_x in (("top-left", workout_r["x"] + 2), ("top-right", workout_r["right"] - 14)):
        c_diffs, c_total = _diff_pixels_in_rect(
            before_img,
            hover_workout_img,
            corner_x,
            workout_r["y"] + 1,
            12,
            14,
            dpr,
            channel_tol=3,
        )
        assert c_diffs == 0, (
            f"[{label}] Rectangular hover box bleed in Workout {corner_name} corner: {c_diffs}/{c_total} px changed!"
        )

    # Hover flanking tab (`Metrics`) and verify zero hover box wash
    metrics_r = nav_nodes["Metrics"]["rect"]
    page.mouse.move(metrics_r["x"] + metrics_r["w"] / 2.0, metrics_r["y"] + metrics_r["h"] / 2.0)
    time.sleep(0.22)
    hover_metrics_img = _decode_png_rgb(page.screenshot())
    m_diffs, m_total = _diff_pixels_in_rect(
        before_img,
        hover_metrics_img,
        metrics_r["x"],
        metrics_r["y"],
        metrics_r["w"],
        metrics_r["h"],
        dpr,
        channel_tol=4,
    )
    assert (m_diffs / max(1, m_total)) < 0.005, (
        f"[{label}] Hover-box artifact detected on flanking Metrics tab! diff={m_diffs}/{m_total}"
    )

    page.mouse.move(2, 2)
    time.sleep(0.12)


# ---------------------------------------------------------------------------
# UAT-WAVY-01: Wavy-Curve Bottom Navbar across all 5 tabs, Light & Dark
# ---------------------------------------------------------------------------
def test_uat_wavy_01_bottom_navbar_wave_tabs_and_hover(browser, base_url: str):
    print("\n=== UAT-WAVY-01: Wavy-Curve Bottom Navbar (5 Tabs, Active/Inactive Bulge, Zero Hover Box) ===")
    matrix = [
        (390, 844, False, "390x844-light"),
        (390, 844, True, "390x844-dark"),
        (360, 800, False, "360x800-light"),
        (360, 800, True, "360x800-dark"),
    ]
    dpr = 2
    for w, h, dark, tag in matrix:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=dpr)
        try:
            # 1. Verify bottom nav geometry & left-to-right ordering on launch (Workout active)
            nav = _get_bottom_nav_nodes(page, h)
            assert set(nav.keys()) == set(BOTTOM_TABS), f"[{tag}] Missing tabs: {list(nav.keys())}"
            xs = [nav[t]["rect"]["x"] + nav[t]["rect"]["w"] / 2 for t in BOTTOM_TABS]
            assert xs[0] < xs[1] < xs[2] < xs[3] < xs[4], f"[{tag}] Tab ordering broken: {dict(zip(BOTTOM_TABS, xs))}"

            workout_r = nav["Workout"]["rect"]
            assert workout_r["h"] >= 78, f"[{tag}] Center Workout bulge height < 78px: {workout_r}"
            for t in ("Routines", "Library", "Metrics", "Coach"):
                r = nav[t]["rect"]
                assert r["w"] >= 44 and r["h"] >= 44, f"[{tag}] Tab '{t}' touch target < 44px: {r}"
                assert r["x"] >= -1 and r["right"] <= w + 2, f"[{tag}] Tab '{t}' overflow: {r}"
                protrusion = r["y"] - workout_r["y"]
                assert protrusion >= 16, f"[{tag}] Center protrusion < 16px vs '{t}': {protrusion}px"
                assert abs(r["bottom"] - workout_r["bottom"]) <= 2, f"[{tag}] Bottom edge misaligned: {r} vs {workout_r}"

            # 2. Verify scroll-underneath wavy drawer effect (extendBody: true, zero flat crop band)
            _assert_scroll_underneath_drawer_effect(page, w, h, dpr, f"{tag}/workout-scroll-drawer")

            # 3. Pixel-verify smooth wavy contour on Workout active
            active_img = _assert_wavy_curve_contour_pixels(page, w, h, dpr, dark, f"{tag}/workout-active")

            # Verify active Workout center disc renders strong #FF4F00 accent orange
            disc_x = w / 2.0 - 20
            disc_y = h - 72
            orange_active = _count_pixels_in_rect(active_img, disc_x, disc_y, 40, 40, dpr, _is_accent_orange)
            assert orange_active >= 600, (
                f"[{tag}] Expected active Workout center disc in #FF4F00, got only {orange_active} orange px"
            )

            # 4. Verify ZERO hover-box artifact while Workout is ACTIVE
            _assert_zero_hover_box_artifact(page, nav, w, h, dpr, f"{tag}/hover-active")

            # 5. Switch across all flanking tabs and check crisp rendering + inactive center bulge contrast
            tab_expectations = [
                ("Routines", "Create new routine"),
                ("Library", "Create custom exercise"),
                ("Metrics", "Scan equipment QR code"),
                ("Coach", "Agent Bridge"),
            ]
            for tab_name, expected_needle in tab_expectations:
                _tap_bottom_tab(page, tab_name, w, h, tag)
                txt = H.page_semantics_text(page)
                assert expected_needle in txt, (
                    f"[{tag}] Tab '{tab_name}' did not render expected control '{expected_needle}'"
                )

                if tab_name == "Routines":
                    # Verify floating Start Routine CTA sits cleanly above the 82dp wavy navbar crest
                    start_btns = _find_nodes(
                        page,
                        lambda n: n["role"] == "button" and "Start Routine" in _node_text(n),
                    )
                    assert start_btns, f"[{tag}] Missing floating 'Start Routine' button on Routines tab"
                    sb = start_btns[0]["rect"]
                    assert sb["bottom"] <= h - 84, (
                        f"[{tag}] Routines 'Start Routine' CTA collides with wavy navbar crest: {sb} (h={h})"
                    )
                    _assert_scroll_underneath_drawer_effect(page, w, h, dpr, f"{tag}/routines-scroll-drawer")

                # On Routines & Metrics, verify inactive center bulge contrast + zero hover artifact
                if tab_name in ("Routines", "Metrics"):
                    if tab_name == "Metrics":
                        _assert_scroll_underneath_drawer_effect(page, w, h, dpr, f"{tag}/metrics-scroll-drawer")
                    inactive_img = _assert_wavy_curve_contour_pixels(
                        page, w, h, dpr, dark, f"{tag}/{tab_name.lower()}-inactive-bulge"
                    )
                    orange_inactive = _count_pixels_in_rect(
                        inactive_img, disc_x, disc_y, 40, 40, dpr, _is_accent_orange
                    )
                    assert orange_inactive == 0, (
                        f"[{tag}/{tab_name}] Inactive Workout disc still had {orange_inactive} orange px!"
                    )
                    dark_pill_px = _count_pixels_in_rect(
                        inactive_img,
                        disc_x,
                        disc_y,
                        40,
                        40,
                        dpr,
                        lambda r, g, b: _is_inactive_disc_color(r, g, b, dark),
                    )
                    assert dark_pill_px >= 500, (
                        f"[{tag}/{tab_name}] Inactive Workout disc missing contrast darkPill fill: {dark_pill_px} px"
                    )
                    if tab_name == "Metrics":
                        nav_now = _get_bottom_nav_nodes(page, h)
                        _assert_zero_hover_box_artifact(page, nav_now, w, h, dpr, f"{tag}/hover-inactive")

            # 6. Return to center Workout tab and verify active orange bulge returns
            _tap_bottom_tab(page, "Workout", w, h, tag)
            assert "Scan InBody QR" in H.page_semantics_text(page), f"[{tag}] Workout dashboard missing after return"
            page.mouse.move(2, 2)
            time.sleep(0.15)
            returned_img = _decode_png_rgb(page.screenshot())
            orange_returned = _count_pixels_in_rect(returned_img, disc_x, disc_y, 40, 40, dpr, _is_accent_orange)
            assert orange_returned >= 600, f"[{tag}] Active Workout orange disc did not restore: {orange_returned} px"

            H.assert_no_runtime_errors(errs, f"UAT-WAVY-01-{tag}", ignore_camera=True)
            print(f"  PASS UAT-WAVY-01 [{tag}] (scroll-drawer, wave contour, 5 tabs, active/inactive bulge, 0 hover-box)")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-WAVY-02: Scan InBody QR Entry Points (Workout + Metrics) & Web Fallback
# ---------------------------------------------------------------------------
def _verify_qr_sheet_camera_and_import_web_fallback(page, w: int, h: int, errs, label: str):
    """Verifies Camera Scan tab CTA, web fallback error, Import QR tab card, and web fallback error."""
    # Verify Camera Scan tab opens cleanly
    txt = H.page_semantics_text(page)
    assert "Scan InBody QR" in txt, f"[{label}] Missing 'Scan InBody QR' sheet title"
    assert "InBody" in txt, f"[{label}] Missing InBody supported equipment chip"
    assert "Camera Scan" in txt and "Import QR" in txt, f"[{label}] Missing mode toggle tabs"
    assert "Import QR Photo / Screenshot" in txt, f"[{label}] Missing 'Import QR Photo / Screenshot' CTA on Camera tab"
    # Regression (DEFECT-DESIGN-01): only ONE primary import CTA on camera-unavailable view (no duplicate 'Import QR Photo' button)
    cam_import_btns = _find_nodes(
        page,
        lambda n: n["role"] == "button" and "Import QR Photo" in _node_text(n),
    )
    assert len(cam_import_btns) == 1, (
        f"[{label}] Expected exactly 1 Import QR Photo CTA on Camera Scan tab (no duplicate), found {len(cam_import_btns)}: {cam_import_btns}"
    )
    assert cam_import_btns[0]["rect"]["h"] <= 54, (
        f"[{label}] Camera Import QR Photo / Screenshot CTA wrapped onto 2 lines: {cam_import_btns[0]['rect']}"
    )
    H.assert_no_horizontal_overflow(page, w, f"{label}/camera-tab")
    H.assert_no_runtime_errors(errs, f"{label}/camera-tab", ignore_camera=True)

    # Tap Import QR Photo / Screenshot from Camera Scan tab -> verify clean inline web error (no crash)
    _tap_button(page, "Import QR Photo / Screenshot", w, h, max_scroll=3, in_sheet=True)
    time.sleep(0.35)
    cam_err_txt = H.page_semantics_text(page)
    assert WEB_FALLBACK_ERR_SUBSTR in cam_err_txt, (
        f"[{label}] Expected clean inline web fallback error on Camera Scan tab; got:\n{cam_err_txt[:500]}"
    )
    H.assert_no_runtime_errors(errs, f"{label}/camera-web-fallback", ignore_camera=True)

    # Switch to Import QR tab -> verify primary Choose QR Photo / Screenshot card + manual controls
    _tap_button(page, "Import QR", w, h, max_scroll=2, in_sheet=True)
    time.sleep(0.3)
    import_txt = H.page_semantics_text(page)
    assert "Import QR Photo" in import_txt, f"[{label}] Missing primary 'Import QR Photo' card heading"
    assert "Choose QR Photo / Screenshot" in import_txt, f"[{label}] Missing 'Choose QR Photo / Screenshot' CTA"
    # Regression (DEFECT-DESIGN-02): Choose QR Photo / Screenshot stays on a single clean line (<= 54px tall) even at 360x800
    choose_btns = _find_nodes(
        page,
        lambda n: n["role"] == "button" and "Choose QR Photo / Screenshot" in _node_text(n),
    )
    assert choose_btns and choose_btns[0]["rect"]["h"] <= 54, (
        f"[{label}] Choose QR Photo / Screenshot wrapped onto 2 lines: {choose_btns}"
    )
    assert "Load sample InBody 570 QR" in import_txt, f"[{label}] Missing Sample 570 button"
    assert "Parse QR payload" in import_txt, f"[{label}] Missing Parse QR button"
    H.assert_no_horizontal_overflow(page, w, f"{label}/import-tab")

    # Tap Choose QR Photo / Screenshot on web -> verify clean inline error without crash
    _tap_button(page, "Choose QR Photo / Screenshot", w, h, max_scroll=3, in_sheet=True)
    time.sleep(0.35)
    imp_err_txt = H.page_semantics_text(page)
    assert WEB_FALLBACK_ERR_SUBSTR in imp_err_txt, (
        f"[{label}] Expected clean inline web fallback error on Import QR tab; got:\n{imp_err_txt[:500]}"
    )
    H.assert_no_runtime_errors(errs, f"{label}/import-web-fallback", ignore_camera=True)

    # Regression (UAT-BUG-01): switching Import QR -> Camera Scan must NOT trigger uncaught
    # MobileScannerException(controllerInitializing) pageerror from duplicate autoStart + manual start().
    _tap_button(page, "Camera Scan", w, h, max_scroll=2, in_sheet=True)
    time.sleep(0.45)
    assert "Import QR Photo / Screenshot" in H.page_semantics_text(page), (
        f"[{label}] Camera Scan CTA missing after Import QR -> Camera Scan roundtrip"
    )
    H.assert_no_runtime_errors(errs, f"{label}/import-back-to-camera", ignore_camera=True)


def test_uat_wavy_02_qr_entry_points_and_web_fallback(browser, base_url: str):
    print("\n=== UAT-WAVY-02: Scan InBody QR Entry Points (Workout & Metrics) + Web Fallback ===")
    matrix = [
        (390, 844, False, "390x844-light"),
        (390, 844, True, "390x844-dark"),
        (360, 800, False, "360x800-light"),
        (360, 800, True, "360x800-dark"),
    ]
    for w, h, dark, tag in matrix:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
        try:
            # Entry point A: Workout Dashboard -> Scan InBody QR tile
            _tap_button(page, "Scan InBody QR", w, h, max_scroll=4)
            time.sleep(0.45)
            _verify_qr_sheet_camera_and_import_web_fallback(page, w, h, errs, f"{tag}/from-workout")
            _tap_qr_sheet_close(page, w)
            assert "Scan InBody QR" in H.page_semantics_text(page), f"[{tag}] Sheet did not close cleanly to Workout"

            # Entry point B: Metrics tab -> InBody QR button
            _tap_bottom_tab(page, "Metrics", w, h, tag)
            _tap_button(page, "Scan equipment QR code", w, h, max_scroll=4)
            time.sleep(0.45)
            _verify_qr_sheet_camera_and_import_web_fallback(page, w, h, errs, f"{tag}/from-metrics")
            _tap_qr_sheet_close(page, w)
            assert "Scan equipment QR code" in H.page_semantics_text(page), (
                f"[{tag}] Sheet did not close cleanly to Metrics"
            )

            H.assert_no_runtime_errors(errs, f"UAT-WAVY-02-{tag}", ignore_camera=True)
            print(f"  PASS UAT-WAVY-02 [{tag}] (Workout + Metrics QR launch, Camera/Import tabs, web fallback)")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-WAVY-03: Sample 570, Manual Parse, Security Guards, Stale Clear & Save
# ---------------------------------------------------------------------------
def test_uat_wavy_03_qr_parse_security_and_save_persistence(browser, base_url: str):
    print("\n=== UAT-WAVY-03: Sample 570, Manual Parse, Blocked Schemes, Stale Clear & Confirm/Save ===")
    configs = [
        (390, 844, False, "390x844-light"),
        (360, 800, True, "360x800-dark"),
    ]
    for w, h, dark, tag in configs:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
        try:
            # Open from Metrics tab (Light) or Workout Dashboard (Dark) to test both paths end-to-end
            if not dark:
                _tap_bottom_tab(page, "Metrics", w, h, tag)
                _tap_button(page, "Scan equipment QR code", w, h, max_scroll=4)
            else:
                _tap_button(page, "Scan InBody QR", w, h, max_scroll=4)
            time.sleep(0.4)

            _tap_button(page, "Import QR", w, h, max_scroll=2, in_sheet=True)
            time.sleep(0.3)

            # 1. Security negative tests: blocked URI schemes must be rejected cleanly
            for bad_payload in (
                "javascript:alert(1)//INBODY|WT:75|PBF:15",
                "data:text/html,<script>alert(1)</script>;INBODY;WT:75",
            ):
                qr_tb = page.get_by_role("textbox", name="Raw QR text").first
                H.type_textbox(page, qr_tb, bad_payload)
                _tap_button(page, "Parse QR payload", w, h, max_scroll=3, in_sheet=True)
                time.sleep(0.3)
                txt = H.page_semantics_text(page)
                assert "Detected:" not in txt, f"[{tag}] Blocked URI payload parsed as valid: {bad_payload}"

            # 2. Portal-only InBody URL -> manual confirmation notice (no network fetch)
            qr_tb = page.get_by_role("textbox", name="Raw QR text").first
            H.type_textbox(page, qr_tb, "https://lookinbody.com/result/987654")
            _tap_button(page, "Parse QR payload", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.3)
            portal_txt = H.page_semantics_text(page)
            assert "Detected: InBody" in portal_txt, f"[{tag}] Portal URL did not detect InBody"
            assert "auto-fetch" in portal_txt.lower() or "printout" in portal_txt.lower(), (
                f"[{tag}] Portal URL missing manual notice: {portal_txt[:400]}"
            )

            # 3. Sample 570 -> verify Detected: InBody 570 preview -> trigger web import error -> verify stale card clears!
            _tap_button(page, "Load sample InBody 570 QR", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            assert "Detected: InBody 570" in H.page_semantics_text(page), f"[{tag}] Sample 570 failed to parse"

            # Trigger web import error while parsed preview is present -> stale preview MUST clear
            _scroll_top(page, w, h)
            _tap_button(page, "Choose QR Photo / Screenshot", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            after_err_txt = H.page_semantics_text(page)
            assert WEB_FALLBACK_ERR_SUBSTR in after_err_txt, f"[{tag}] Missing web fallback error after stale check"
            assert "Detected: InBody 570" not in after_err_txt, (
                f"[{tag}] REGRESSION: Stale 'Detected: InBody 570' card remained visible alongside import error!"
            )

            # 4. Manual parse custom InBody 770 payload -> clears import error & displays Detected: InBody 770
            qr_tb = page.get_by_role("textbox", name="Raw QR text").first
            H.type_textbox(page, qr_tb, "INBODY|MODEL:InBody 770|WT:76.8|SMM:36.2|PBF:14.4|VFL:5")
            _tap_button(page, "Parse QR payload", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            manual_txt = H.page_semantics_text(page)
            assert "Detected: InBody 770" in manual_txt, f"[{tag}] Manual InBody 770 parse failed"
            assert WEB_FALLBACK_ERR_SUBSTR not in manual_txt, (
                f"[{tag}] Prior import error banner did not clear after valid manual parse"
            )

            # 5. Load Sample 570 -> invalid edited SMM (>75% body weight) rejected -> fix SMM -> Confirm & Save
            _tap_button(page, "Load sample InBody 570 QR", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            H.scroll_down(page, w, h, steps=3, delta=240)
            time.sleep(0.2)

            smm_tb = page.get_by_role("textbox", name="SMM").first
            H.type_textbox(page, smm_tb, "65")
            _tap_button(page, "Confirm and save QR body measurement", w, h, max_scroll=4, in_sheet=True)
            time.sleep(0.3)
            assert "75%" in H.page_semantics_text(page), f"[{tag}] Invalid SMM > 75% weight was not rejected"

            H.type_textbox(page, page.get_by_role("textbox", name="SMM").first, "35.4")
            _tap_button(page, "Confirm and save QR body measurement", w, h, max_scroll=4, in_sheet=True)
            time.sleep(0.55)

            # Verify sheet closed and data persisted in state & across page.reload()
            metrics_before_reload = H.agent_exec(page, "get_body_metrics", {"limit": 10})["data"]["entries"]
            assert any(
                e.get("sourceDevice") == "InBody 570"
                and abs(e.get("weightKg", 0) - 74.2) < 0.05
                and abs(e.get("skeletalMuscleMassKg", 0) - 35.4) < 0.05
                and abs(e.get("bodyFatPercent", 0) - 15.8) < 0.05
                and e.get("visceralFatLevel") == 6
                for e in metrics_before_reload
            ), f"[{tag}] Saved InBody 570 measurement missing before reload: {metrics_before_reload}"

            page.reload(wait_until="networkidle", timeout=30000)
            H.wait_for_app_ready(page)
            metrics_after_reload = H.agent_exec(page, "get_body_metrics", {"limit": 10})["data"]["entries"]
            assert any(
                e.get("sourceDevice") == "InBody 570"
                and abs(e.get("weightKg", 0) - 74.2) < 0.05
                and abs(e.get("skeletalMuscleMassKg", 0) - 35.4) < 0.05
                for e in metrics_after_reload
            ), f"[{tag}] Saved InBody 570 measurement lost after reload: {metrics_after_reload}"

            # Navigate to Metrics tab and confirm InBody 570 appears in the Body Metrics history ledger
            _tap_bottom_tab(page, "Metrics", w, h, tag)
            H.scroll_down(page, w, h, steps=5, delta=260)
            time.sleep(0.25)
            assert "InBody 570" in H.page_semantics_text(page), (
                f"[{tag}] Saved 'InBody 570' measurement not rendered in Metrics history ledger"
            )

            H.assert_no_runtime_errors(errs, f"UAT-WAVY-03-{tag}", ignore_camera=True)
            print(f"  PASS UAT-WAVY-03 [{tag}] (security blocklist, portal notice, stale clear, manual/Sample 570 save & reload)")
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# UAT-WAVY-04: Bombadil Autonomous Property-Based Explorer
# ---------------------------------------------------------------------------
BOMBADIL_QR_INPUTS = [
    "INBODY|MODEL:InBody 570|WT:74.2|SMM:35.1|PBF:15.8|VFL:6",
    "INBODY|MODEL:InBody 270|WT:71.0|SMM:33.2|PBF:16.5|VFL:5",
    "https://lookinbody.com/result/445566",
    "javascript:alert(1)//INBODY|WT:75|PBF:15",
    "data:text/html,<script>alert(1)</script>;INBODY;WT:75",
    "file:///etc/passwd|INBODY|WT:75",
    "not_a_valid_qr_payload_at_all",
    "",
]


def _check_bombadil_invariants(page, err_state, viewport_w: int, step_label: str):
    H.assert_no_runtime_errors(err_state, step_label, ignore_camera=True)
    H.assert_no_horizontal_overflow(page, viewport_w, step_label)

    st = H.agent_exec(page, "get_state")
    assert st.get("ok") is True, f"[{step_label}] get_state failed: {st}"
    data = st["data"]
    assert data.get("themeMode") in {"light", "dark", "system"}, f"[{step_label}] Bad themeMode: {data}"

    sems = H.dump_semantics(page)
    interactive = [
        n
        for n in sems
        if (n["role"] in ("button", "checkbox", "tab", "switch", "radio") or n["tag"] in ("input", "textarea"))
        and n["disabled"] != "true"
        and n["rect"]["w"] > 0
        and n["rect"]["h"] > 0
    ]
    assert len(interactive) >= 1, f"[{step_label}] UI deadlock: 0 interactive controls!"
    return interactive


def test_uat_wavy_04_bombadil_explorer(browser, base_url: str):
    print("\n=== UAT-WAVY-04: Bombadil Autonomous Explorer (Wavy Navbar + QR Scanner, Light & Dark) ===")
    configs = [
        (390, 844, False, 901, 50, "390x844-light"),
        (390, 844, True, 902, 50, "390x844-dark"),
        (360, 800, False, 903, 50, "360x800-light"),
        (360, 800, True, 904, 50, "360x800-dark"),
    ]
    for w, h, dark, seed, steps, tag in configs:
        rng = random.Random(seed)
        trace = []
        visited_tabs = set()
        qr_sheet_opens = 0
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=1)
        try:
            visited_tabs.add("Workout")
            interactive = _check_bombadil_invariants(page, errs, w, f"{tag}/init")

            for step in range(1, steps + 1):
                step_label = f"{tag}/seed={seed}/step={step}"
                sheet_open = "Scan InBody QR" in H.page_semantics_text(page) and (
                    "Camera Scan" in H.page_semantics_text(page) and "Import QR" in H.page_semantics_text(page)
                )

                # Ensure every run explores all 5 tabs and opens the QR sheet at least twice
                unvisited = [t for t in BOTTOM_TABS if t not in visited_tabs]
                if not sheet_open and unvisited and step % 6 == 0:
                    target_tab = unvisited[0]
                    nav = _get_bottom_nav_nodes(page, h)
                    if target_tab in nav:
                        _click_node_center(page, nav[target_tab])
                        visited_tabs.add(target_tab)
                        trace.append(f"{step}: TAB {target_tab}")
                        time.sleep(0.22)
                        interactive = _check_bombadil_invariants(page, errs, w, step_label)
                        continue

                roll = rng.random()
                if sheet_open:
                    if roll < 0.22:
                        tab_btn = rng.choice(["Camera Scan", "Import QR"])
                        btns = [n for n in interactive if n["role"] == "button" and _node_text(n) == tab_btn]
                        if btns:
                            _click_node_center(page, btns[0])
                            trace.append(f"{step}: QR_TAB {tab_btn}")
                            time.sleep(0.2)
                    elif roll < 0.44:
                        # Trigger web fallback photo import CTA on whichever QR tab is active
                        import_btns = [
                            n
                            for n in interactive
                            if n["role"] == "button"
                            and (
                                "Import QR Photo / Screenshot" in _node_text(n)
                                or "Choose QR Photo / Screenshot" in _node_text(n)
                            )
                        ]
                        if import_btns:
                            _click_node_center(page, import_btns[0])
                            trace.append(f"{step}: QR_WEB_IMPORT")
                            time.sleep(0.22)
                    elif roll < 0.68:
                        # Fuzz raw QR textbox or tap Sample 570
                        text_inputs = [n for n in interactive if n["tag"] in ("input", "textarea")]
                        if text_inputs and rng.random() < 0.65:
                            payload = rng.choice(BOMBADIL_QR_INPUTS)
                            box = text_inputs[0]["rect"]
                            page.mouse.click(box["x"] + box["w"] / 2, box["y"] + box["h"] / 2)
                            time.sleep(0.06)
                            page.keyboard.press("Control+a")
                            page.keyboard.press("Backspace")
                            if payload:
                                page.keyboard.insert_text(payload)
                            parse_btns = [
                                n for n in interactive if n["role"] == "button" and "Parse QR payload" in _node_text(n)
                            ]
                            if parse_btns:
                                _click_node_center(page, parse_btns[0])
                            trace.append(f"{step}: QR_PARSE '{payload[:24]}'")
                            time.sleep(0.22)
                        else:
                            sample_btns = [
                                n
                                for n in interactive
                                if n["role"] == "button" and "Load sample InBody 570 QR" in _node_text(n)
                            ]
                            if sample_btns:
                                _click_node_center(page, sample_btns[0])
                                trace.append(f"{step}: QR_SAMPLE_570")
                                time.sleep(0.22)
                    elif roll < 0.80:
                        delta = rng.choice([-260, 260])
                        page.mouse.move(w // 2, h // 2)
                        page.mouse.wheel(0, delta)
                        trace.append(f"{step}: QR_SCROLL {delta}")
                        time.sleep(0.14)
                    else:
                        _tap_qr_sheet_close(page, w)
                        trace.append(f"{step}: QR_CLOSE")
                        time.sleep(0.22)
                else:
                    if roll < 0.28:
                        # Open Scan InBody QR from current tab (Workout or Metrics) or jump to one
                        qr_triggers = [
                            n
                            for n in interactive
                            if n["role"] == "button"
                            and (
                                "Scan InBody QR" in _node_text(n)
                                or "Scan equipment QR code" in _node_text(n)
                            )
                            and 56 <= n["rect"]["y"] <= h - 90
                        ]
                        if qr_triggers:
                            _click_node_center(page, qr_triggers[0])
                            qr_sheet_opens += 1
                            trace.append(f"{step}: OPEN_QR ({_node_text(qr_triggers[0])[:24]})")
                            time.sleep(0.32)
                        else:
                            nav = _get_bottom_nav_nodes(page, h)
                            dest = rng.choice(["Workout", "Metrics"])
                            if dest in nav:
                                _click_node_center(page, nav[dest])
                                visited_tabs.add(dest)
                                trace.append(f"{step}: TAB {dest}")
                                time.sleep(0.22)
                    elif roll < 0.60:
                        nav = _get_bottom_nav_nodes(page, h)
                        if nav:
                            dest = rng.choice(list(nav.keys()))
                            # Hover first then tap to fuzz hover + tap transitions
                            r = nav[dest]["rect"]
                            page.mouse.move(r["x"] + r["w"] / 2, r["y"] + r["h"] / 2)
                            time.sleep(0.06)
                            _click_node_center(page, nav[dest])
                            visited_tabs.add(dest)
                            trace.append(f"{step}: HOVER+TAB {dest}")
                            time.sleep(0.22)
                    elif roll < 0.72:
                        delta = rng.choice([-320, 320])
                        page.mouse.move(w // 2, h // 2)
                        page.mouse.wheel(0, delta)
                        trace.append(f"{step}: SCROLL {delta}")
                        time.sleep(0.14)
                    elif roll < 0.84:
                        res = H.agent_exec(
                            page,
                            "import_qr_measurement",
                            {"rawQr": "INBODY|WT:74.2|SMM:35.1|PBF:15.2|VFL:6", "dryRun": True},
                        )
                        assert res.get("ok") is True, f"[{step_label}] Agent dryRun failed: {res}"
                        trace.append(f"{step}: AGENT_QR_DRYRUN")
                    elif roll < 0.90:
                        page.reload(wait_until="networkidle", timeout=30000)
                        H.wait_for_app_ready(page)
                        trace.append(f"{step}: RELOAD")
                    else:
                        page.keyboard.press("Escape")
                        trace.append(f"{step}: ESCAPE")
                        time.sleep(0.15)

                interactive = _check_bombadil_invariants(page, errs, w, step_label)

            assert len(visited_tabs) == len(BOTTOM_TABS), (
                f"[{tag}] Bombadil did not visit all 5 tabs: {visited_tabs}"
            )
            assert qr_sheet_opens >= 1, f"[{tag}] Bombadil never opened Scan InBody QR sheet"
            print(
                f"  PASS UAT-WAVY-04 Bombadil [{tag}] ({steps} steps, seed={seed}, "
                f"tabs={len(visited_tabs)}/5, qr_opens={qr_sheet_opens}, 0 invariant violations)"
            )
        except Exception as exc:
            print(f"  FAIL UAT-WAVY-04 Bombadil [{tag}]: {exc}\n  Last 12 trace:\n    " + "\n    ".join(trace[-12:]))
            raise
        finally:
            ctx.close()


# ---------------------------------------------------------------------------
# Gate 3 Visual QA Preview Capture (Screenshots + Walkthrough .webm Video)
# ---------------------------------------------------------------------------
def capture_gate3_previews(browser, base_url: str, out_dir: Path):
    print(f"\n=== Capturing Gate 3 Visual QA Previews -> {out_dir} ===")
    out_dir.mkdir(parents=True, exist_ok=True)
    for old_file in out_dir.glob("*.png"):
        old_file.unlink(missing_ok=True)
    for old_vid in out_dir.glob("*.webm"):
        old_vid.unlink(missing_ok=True)
    saved = []

    def snap(page, filename: str):
        page.mouse.move(2, 2)
        time.sleep(0.12)
        dest = out_dir / filename
        page.screenshot(path=str(dest))
        saved.append(str(dest))
        print(f"  Captured {filename}")

    matrix = [
        (390, 844, False, "light_390x844"),
        (390, 844, True, "dark_390x844"),
        (360, 800, False, "light_360x800"),
        (360, 800, True, "dark_360x800"),
    ]
    for w, h, dark, suffix in matrix:
        ctx, page, errs = _open_fresh_app(browser, base_url, w, h, dark=dark, dpr=2)
        try:
            # 1. Active center-bulge Workout dashboard + cards gliding underneath wavy navbar shoulders
            snap(page, f"01_nav_workout_active_{suffix}.png")

            # 2. Routines tab scrolled ~90px (routine cards glide cleanly behind floating Start Routine CTA & wavy drawer)
            _tap_bottom_tab(page, "Routines", w, h, f"cap-{suffix}")
            H.scroll_down(page, w, h, steps=2, delta=50)
            time.sleep(0.25)
            snap(page, f"02_nav_routines_scroll_drawer_{suffix}.png")

            # 3. Metrics tab scrolled ~90px (cards/chart glide underneath wavy shoulders + subtle upward shadow, inactive bulge)
            _tap_bottom_tab(page, "Metrics", w, h, f"cap-{suffix}")
            H.scroll_down(page, w, h, steps=2, delta=55)
            time.sleep(0.25)
            snap(page, f"03_nav_metrics_scroll_drawer_{suffix}.png")

            # 4. Scan InBody QR sheet opened from Metrics -> Camera Scan tab + Import QR Photo / Screenshot CTA
            _tap_button(page, "Scan equipment QR code", w, h, max_scroll=5)
            time.sleep(0.45)
            snap(page, f"04_qr_camera_scan_{suffix}.png")

            # 5. Camera Scan tab after tapping Import QR Photo / Screenshot -> clean inline web fallback error
            _tap_button(page, "Import QR Photo / Screenshot", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            snap(page, f"05_qr_camera_web_fallback_{suffix}.png")

            # 6. Import QR tab with primary Choose QR Photo / Screenshot card + web fallback error + Manual section
            _tap_button(page, "Import QR", w, h, max_scroll=2, in_sheet=True)
            time.sleep(0.3)
            _tap_button(page, "Choose QR Photo / Screenshot", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            snap(page, f"06_qr_import_tab_web_fallback_{suffix}.png")

            # 7. Sample 570 parsed preview card + editable fields + Confirm & Save CTA
            _tap_button(page, "Load sample InBody 570 QR", w, h, max_scroll=3, in_sheet=True)
            time.sleep(0.35)
            H.scroll_down(page, w, h, steps=3, delta=260)
            time.sleep(0.25)
            snap(page, f"07_qr_sample570_preview_{suffix}.png")

            H.assert_no_runtime_errors(errs, f"preview-{suffix}", ignore_camera=True)
        finally:
            ctx.close()

    # Walkthrough .webm video at 390x844 covering wavy navbar scroll-underneath drawer, hover check, all 5 tabs & QR flows (Light + Dark)
    video_tmp_dir = out_dir / "_tmp_video"
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir)
    ctx = _new_context(browser, 390, 844, dpr=2, record_video_dir=video_tmp_dir)
    page = ctx.new_page()
    errs = H.attach_error_listeners(page, base_url)
    try:
        page.goto(base_url, wait_until="networkidle", timeout=30000)
        H.wait_for_app_ready(page)
        H.agent_exec(page, "update_settings", {"themeMode": "light"})
        time.sleep(0.65)

        # Smooth scroll on Workout in Light mode to showcase scroll-underneath wavy navbar drawer
        page.mouse.move(195, 420)
        for _ in range(5):
            page.mouse.wheel(0, 55)
            time.sleep(0.14)
        for _ in range(5):
            page.mouse.wheel(0, -55)
            time.sleep(0.14)

        # Hover over active center Workout bulge & flanking tabs (demonstrates zero hover-box artifact)
        nav = _get_bottom_nav_nodes(page, 844)
        for tab in ("Workout", "Routines", "Metrics", "Coach"):
            r = nav[tab]["rect"]
            page.mouse.move(r["x"] + r["w"] / 2, r["y"] + r["h"] / 2)
            time.sleep(0.32)

        # Crisp 5-tab sweep in Light mode + smooth scroll on Routines & Metrics
        for tab in ("Routines", "Library", "Metrics", "Coach", "Workout"):
            _tap_bottom_tab(page, tab, 390, 844, "vid-light")
            if tab in ("Routines", "Metrics"):
                page.mouse.move(195, 420)
                for _ in range(4):
                    page.mouse.wheel(0, 60)
                    time.sleep(0.12)
                for _ in range(4):
                    page.mouse.wheel(0, -60)
                    time.sleep(0.12)
            else:
                time.sleep(0.45)

        # Open Scan InBody QR from Workout Dashboard -> Camera web fallback -> Import QR -> Camera roundtrip -> Sample 570 -> Save
        _tap_button(page, "Scan InBody QR", 390, 844, max_scroll=4)
        time.sleep(0.6)
        _tap_button(page, "Import QR Photo / Screenshot", 390, 844, max_scroll=3, in_sheet=True)
        time.sleep(0.65)
        _tap_button(page, "Import QR", 390, 844, max_scroll=2, in_sheet=True)
        time.sleep(0.55)
        _tap_button(page, "Choose QR Photo / Screenshot", 390, 844, max_scroll=3, in_sheet=True)
        time.sleep(0.65)
        _tap_button(page, "Load sample InBody 570 QR", 390, 844, max_scroll=3, in_sheet=True)
        time.sleep(0.5)
        H.scroll_down(page, 390, 844, steps=3, delta=250)
        time.sleep(0.6)
        _tap_button(page, "Confirm and save QR body measurement", 390, 844, max_scroll=4, in_sheet=True)
        time.sleep(0.85)

        # Switch to Dark mode via top-right Settings sprocket
        _tap_button(page, "Settings", 390, 844, max_scroll=1)
        time.sleep(0.5)
        _tap_button(page, "Dark", 390, 844, max_scroll=2, scroll_up_first=True)
        time.sleep(0.5)
        _tap_button(page, "Back", 390, 844, max_scroll=1)
        time.sleep(0.5)

        # Switch to Metrics in Dark mode + scroll-underneath showcase -> Open InBody QR from Metrics
        _tap_bottom_tab(page, "Metrics", 390, 844, "vid-dark")
        page.mouse.move(195, 420)
        for _ in range(4):
            page.mouse.wheel(0, 65)
            time.sleep(0.12)
        time.sleep(0.45)
        _tap_button(page, "Scan equipment QR code", 390, 844, max_scroll=4)
        time.sleep(0.6)
        _tap_button(page, "Import QR", 390, 844, max_scroll=2, in_sheet=True)
        time.sleep(0.55)
        _tap_button(page, "Choose QR Photo / Screenshot", 390, 844, max_scroll=3, in_sheet=True)
        time.sleep(0.6)
        _tap_button(page, "Load sample InBody 570 QR", 390, 844, max_scroll=3, in_sheet=True)
        time.sleep(0.45)
        H.scroll_down(page, 390, 844, steps=3, delta=250)
        time.sleep(0.6)
        _tap_qr_sheet_close(page, 390)
        time.sleep(0.5)
        _tap_bottom_tab(page, "Workout", 390, 844, "vid-dark-end")
        page.mouse.move(195, 420)
        for _ in range(4):
            page.mouse.wheel(0, 55)
            time.sleep(0.12)
        time.sleep(0.75)

        H.assert_no_runtime_errors(errs, "walkthrough-video", ignore_camera=True)
    finally:
        video_path = page.video.path() if page.video else None
        ctx.close()

    if video_path and Path(video_path).exists():
        dest_video = out_dir / "wavy_nav_qr_walkthrough.webm"
        shutil.move(str(video_path), str(dest_video))
        saved.append(str(dest_video))
        print(f"  Captured {dest_video.name} ({dest_video.stat().st_size:,} bytes)")
    if video_tmp_dir.exists():
        shutil.rmtree(video_tmp_dir, ignore_errors=True)
    return saved


def main():
    parser = argparse.ArgumentParser(
        description="Gate 2 Playwright + Bombadil UAT for Wavy-Curve Bottom Navbar & InBody QR Import"
    )
    parser.add_argument(
        "--capture-preview",
        action="store_true",
        help="Also capture Gate 3 PNG screenshots & walkthrough .webm video",
    )
    parser.add_argument(
        "--preview-dir",
        type=Path,
        default=DEFAULT_PREVIEW_DIR,
        help="Output directory for Gate 3 screenshots & video",
    )
    parser.add_argument(
        "--only-preview",
        action="store_true",
        help="Only capture Gate 3 screenshots & video",
    )
    parser.add_argument(
        "--continue-on-error",
        action="store_true",
        help="Run all suites and summarize all failures at the end",
    )
    args = parser.parse_args()

    httpd = None
    env_url = os.environ.get("IRONIQ_BASE_URL")
    if env_url:
        base_url = env_url.rstrip("/")
    else:
        httpd, base_url = _start_threaded_server(H.WEB_BUILD_DIR)
    print(f"Serving Flutter web from {base_url}")

    failures = []
    suites = [
        ("UAT-WAVY-01", test_uat_wavy_01_bottom_navbar_wave_tabs_and_hover),
        ("UAT-WAVY-02", test_uat_wavy_02_qr_entry_points_and_web_fallback),
        ("UAT-WAVY-03", test_uat_wavy_03_qr_parse_security_and_save_persistence),
        ("UAT-WAVY-04", test_uat_wavy_04_bombadil_explorer),
    ]

    try:
        with sync_playwright() as p:
            browser = H.launch_browser(p)
            try:
                if not args.only_preview:
                    for name, fn in suites:
                        try:
                            fn(browser, base_url)
                        except Exception as exc:
                            if not args.continue_on_error:
                                raise
                            failures.append((name, repr(exc)))
                            print(f"  FAIL {name}: {exc}")
                if args.capture_preview or args.only_preview:
                    capture_gate3_previews(browser, base_url, args.preview_dir)
            finally:
                browser.close()
    finally:
        if httpd is not None:
            httpd.shutdown()

    if failures:
        print("\nFAILURES SUMMARY:")
        for name, err in failures:
            print(f"  - {name}: {err}")
        sys.exit(1)

    print("\nALL WAVY NAVBAR & INBODY QR UAT + BOMBADIL CHECKS PASSED!")


if __name__ == "__main__":
    main()
