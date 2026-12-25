"""Shared helpers for IronIQ Flutter Web Playwright UAT & Bombadil exploration."""

import functools
import http.server
import json
import os
import socketserver
import threading
import time
from pathlib import Path

WEB_BUILD_DIR = Path(__file__).resolve().parent.parent.parent / "build" / "web"
CHROME_PATH = "/opt/google/chrome/chrome"


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def start_static_server(directory: Path = WEB_BUILD_DIR):
    """Starts an ephemeral local HTTP server serving Flutter build/web."""
    assert directory.exists(), f"Missing Flutter web build at {directory}"
    handler = functools.partial(_QuietHandler, directory=str(directory))
    httpd = socketserver.TCPServer(("127.0.0.1", 0), handler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, f"http://127.0.0.1:{port}"


def get_base_url():
    """Returns (httpd_or_None, base_url). Uses IRONIQ_BASE_URL if set."""
    env_url = os.environ.get("IRONIQ_BASE_URL")
    if env_url:
        return None, env_url.rstrip("/")
    return start_static_server(WEB_BUILD_DIR)


def launch_browser(playwright):
    return playwright.chromium.launch(
        executable_path=CHROME_PATH if Path(CHROME_PATH).exists() else None,
        headless=True,
        args=["--no-sandbox", "--disable-dev-shm-usage"],
    )


def attach_error_listeners(page, base_url: str):
    """Attaches console, pageerror, and failed local network request collectors."""
    state = {
        "console_errors": [],
        "flutter_warnings": [],
        "page_errors": [],
        "failed_requests": [],
    }

    def on_console(msg):
        text = msg.text or ""
        lower = text.lower()
        if msg.type == "error":
            if "youtube" not in lower and "googlevideo" not in lower:
                state["console_errors"].append(text)
        if any(
            needle in lower
            for needle in (
                "renderflex overflowed",
                "a texteditingcontroller was used after being disposed",
                "exception caught by",
                "uncaught",
                "assert failed",
            )
        ):
            state["flutter_warnings"].append(f"[{msg.type}] {text}")

    def on_response(resp):
        if resp.url.startswith(base_url) and resp.status >= 400:
            state["failed_requests"].append(f"{resp.status} {resp.url}")

    page.on("console", on_console)
    page.on("pageerror", lambda err: state["page_errors"].append(str(err)))
    page.on("response", on_response)
    return state


import struct
import zlib


def assert_no_runtime_errors(err_state, context_label: str = "", ignore_camera: bool = False):
    prefix = f"[{context_label}] " if context_label else ""
    console_errs = err_state["console_errors"]
    if ignore_camera:
        console_errs = [
            e
            for e in console_errs
            if "camera" not in e.lower()
            and "mediadevices" not in e.lower()
            and "getusermedia" not in e.lower()
            and "notfounderror" not in e.lower()
        ]
    assert not err_state["page_errors"], f"{prefix}Page errors: {err_state['page_errors']}"
    assert not console_errs, f"{prefix}Console errors: {console_errs}"
    assert not err_state["flutter_warnings"], (
        f"{prefix}Flutter framework errors/overflows: {err_state['flutter_warnings']}"
    )
    assert not err_state["failed_requests"], (
        f"{prefix}Failed local network requests: {err_state['failed_requests']}"
    )


def enable_semantics(page, timeout: int = 15000):
    """Activates Flutter Web CanvasKit semantics tree without stalling when already enabled."""
    page.wait_for_function(
        "() => document.querySelectorAll('flt-semantics').length > 0 || document.querySelector('flt-semantics-placeholder') !== null",
        timeout=timeout,
    )
    if page.locator("flt-semantics").count() == 0:
        ph = page.locator("flt-semantics-placeholder").first
        if ph.count() > 0:
            ph.evaluate("el => el.click()")
            time.sleep(0.2)


def dismiss_splash(page):
    """Dismisses the IDGAF splash overlay if visible (race-safe against auto-dismiss)."""
    splash = page.get_by_text("Tap anywhere to lift").first
    if splash.count() > 0:
        try:
            splash.evaluate("el => el.click()", timeout=1500)
            time.sleep(0.45)
            return
        except Exception:
            pass
    time.sleep(0.2)


def wait_for_app_ready(page, timeout: int = 25000, dismiss_splash_overlay: bool = True):
    page.wait_for_function(
        "() => typeof window.IronIQAgent !== 'undefined'",
        timeout=timeout,
    )
    enable_semantics(page, timeout=timeout)
    page.wait_for_function(
        "() => document.querySelectorAll('flt-semantics').length > 2",
        timeout=timeout,
    )
    if dismiss_splash_overlay:
        dismiss_splash(page)
        page.wait_for_function(
            "() => document.querySelectorAll('flt-semantics').length > 4",
            timeout=timeout,
        )
    time.sleep(0.15)


def sample_screenshot_rgb(page, x: int = 4, y: int = 4):
    """Captures a PNG screenshot and samples (R, G, B) at pixel (x, y) using Python stdlib."""
    png_bytes = page.screenshot()
    assert png_bytes[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG screenshot"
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
    sx = min(max(0, x), width - 1)
    sy = min(max(0, y), height - 1)
    px = sy * stride + sx * bpp
    return (recon[px], recon[px + 1], recon[px + 2])


def tap(locator, timeout: int = 12000):
    """Reliably activates a Flutter Web flt-semantics interactive node."""
    locator.wait_for(state="attached", timeout=timeout)
    locator.evaluate("el => el.click()")


def type_textbox(page, locator, value: str, timeout: int = 12000):
    """Focuses a Flutter Web semantics textbox and enters text via real keyboard events."""
    locator.wait_for(state="attached", timeout=timeout)
    box = locator.bounding_box()
    if box and box["width"] > 0 and box["height"] > 0:
        page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
    else:
        locator.evaluate("el => { el.focus(); el.click(); }")
    time.sleep(0.15)
    page.keyboard.press("Control+a")
    page.keyboard.press("Backspace")
    if value:
        page.keyboard.type(value, delay=8)
    time.sleep(0.15)


def agent_exec(page, command: str, args=None):
    """Executes a command via window.IronIQAgent.execute and parses JSON response."""
    if args is None:
        args = {}
    raw = page.evaluate(
        "async ([cmd, payload]) => await window.IronIQAgent.execute(cmd, payload)",
        [command, args],
    )
    assert isinstance(raw, str), f"Expected JSON string from IronIQAgent.execute, got {type(raw)}"
    return json.loads(raw)


def agent_exec_json_str(page, command: str, args_json: str):
    """Executes a command passing a raw JSON string argument to verify string-arg interop."""
    raw = page.evaluate(
        "async ([cmd, payload]) => await window.IronIQAgent.execute(cmd, payload)",
        [command, args_json],
    )
    return json.loads(raw)


def get_persisted_snapshot(page):
    """Reads and decodes the persisted IronIQ snapshot from browser localStorage."""
    raw_map = page.evaluate("() => Object.assign({}, localStorage)")
    for k, v in raw_map.items():
        if "ironiq" in k.lower() and isinstance(v, str):
            decoded = json.loads(v)
            if isinstance(decoded, str):
                decoded = json.loads(decoded)
            if isinstance(decoded, dict):
                return decoded
    return None


def dump_semantics(page):
    """Collects all Flutter Web flt-semantics and input elements with bounding boxes."""
    return page.evaluate("""() => {
        function collect(root, out) {
            for (const el of root.querySelectorAll('*')) {
                const tag = el.tagName ? el.tagName.toLowerCase() : '';
                if (tag.startsWith('flt-semantics') || tag === 'input' || tag === 'textarea') {
                    if (tag === 'input' && el.type === 'submit') continue;
                    const r = el.getBoundingClientRect();
                    const role = el.getAttribute('role');
                    const label = el.getAttribute('aria-label');
                    const txt = el.children.length === 0 ? (el.textContent || '').trim() : '';
                    if (role || label || tag === 'input' || txt) {
                        out.push({
                            tag,
                            id: el.id || '',
                            role: role || '',
                            label: label || '',
                            text: txt,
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


def page_semantics_text(page) -> str:
    """Returns combined aria-label, textContent, and input/SelectableText values from all semantics nodes."""
    return page.evaluate("""() => {
        const parts = [];
        function walk(root) {
            for (const el of root.querySelectorAll('flt-semantics, input, textarea')) {
                const lbl = el.getAttribute('aria-label');
                if (lbl) parts.push(lbl);
                const txt = (el.textContent || '').trim();
                if (txt) parts.push(txt);
                if (typeof el.value === 'string' && el.value.trim()) parts.push(el.value.trim());
            }
            for (const el of root.querySelectorAll('*')) {
                if (el.shadowRoot) walk(el.shadowRoot);
            }
        }
        walk(document);
        return parts.join('\\n');
    }""")


def assert_no_horizontal_overflow(page, viewport_width: int, label: str = ""):
    dims = page.evaluate(
        "() => ({ scrollWidth: document.documentElement.scrollWidth, clientWidth: document.documentElement.clientWidth })"
    )
    assert dims["scrollWidth"] <= dims["clientWidth"] + 1, (
        f"DOM horizontal overflow ({label}): {dims}"
    )
    assert dims["scrollWidth"] <= viewport_width + 2, (
        f"DOM width exceeds viewport {viewport_width} ({label}): {dims}"
    )


def scroll_down(page, viewport_w: int = 412, viewport_h: int = 915, steps: int = 8, delta: int = 500):
    page.mouse.move(viewport_w // 2, viewport_h // 2)
    for _ in range(steps):
        page.mouse.wheel(0, delta)
        time.sleep(0.06)
