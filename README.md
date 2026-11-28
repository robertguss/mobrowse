# MoBrowse

A web browser engine built from scratch in pure **Mo** — zero Chromium, zero FFI, and capability-sandboxed by construction.

MoBrowse is designed around a clean **Display List** boundary so the same pure-Mo browser engine powers four workflows:

1. **Native Desktop Browser & App Framework (`desktop/main.mo` & `Mobrowse.Desktop`):** Pure-Mo desktop browser and HTML/CSS GUI shell running directly on Mo's `Display` capability (`tiny-skia` + `cosmic-text` + `winit` + `softbuffer`) with calibrated system font metrics, native top menu bars & global shortcuts (`set_menu`, `MenuTriggered`), native file open/save dialogs (`save_file_dialog`, `open_file_dialog`), `@font-face` + pure-Mo WOFF 1.0 custom font loading (`Display.load_font`), multi-tab chrome + tab reopen (`Ctrl/Cmd+Shift+T`) + quick tab switching (`Ctrl/Cmd+1..9`) + session restore (`desktop/storage.mo`), right-click context menu, click/drag/double-click/blinking caret editing, URL/Find bars with viewport Find-in-Page match highlights & scroll-to-match (`Ctrl/Cmd+F`), scrollable `overflow: auto/scroll` containers + `position: sticky` headers, SQLite bookmarks/history/downloads/per-origin `localStorage` (`about:bookmarks`, `about:history`, `about:downloads`, `Ctrl/Cmd+D/B/H/J`, `Ctrl/Cmd+Shift+S`), zoom (`Ctrl/Cmd+=/+/0/-/_` with status-bar badge), native `<select>` dropdown popups, multi-line `<textarea>` editing, link hover URL preview, DevTools drawer (`DOM/A11y`, `Console`, `Network`), PNG export, periodic `AppTick`, and native `.app`/`.desktop` packaging via `mo install --app --standalone`.
2. **Live Visual Canvas Viewer** (`viewer/main.mo`): multi-tab browser engine in pure Mo under `mo serve` that streams computed drawing primitives (`FillRect`, `FillLinearGradient`, `StrokeRect`, `DrawText`, `DrawLine`, `FillCircle`, `StrokeCircle`, `DrawPolyline`, `BoxShadow`, `PushClip`/`PopClip`, `PushOpacity`/`PopOpacity`, `DrawImage`) to a thin `<canvas>` shell AND exposes pure-Mo raster PNG screenshots (`GET /api/screenshot` + toolbar **PNG** button), SQLite HTTP caching, deferred CSS compaction (`POST /api/load_stylesheets`), multi-batch progressive image hydration (`POST /api/load_images`), `Ctrl+F` find-in-page, `#fragment` scrolling, click-to-inspect box-model DevTools, a live JavaScript **Console** tab (`POST /api/eval`), keyboard events (`POST /api/press-key`), and AI-agent automation via both the **Live Viewer Agent API** (`GET /api/snapshot`, `POST /api/act`) and **Streamable HTTP MCP** (`POST /mcp`) — untrusted website HTML/CSS/JS runs inside the sandboxed Mo engine and never enters the viewer DOM.
3. **CLI, REPL, & Stdio MCP Server** (`cmd/mobrowse.mo`): headless/terminal browser with `fetch`, `text`, `snapshot [--json]`, `links`, `query`, `eval <url> <code>`, `layout`, `svg`, `screenshot <url> <out.png>`, `inspect --json`, an interactive `repl` (`snapshot`, `click <ref>`, `type <ref> <val>`, `press <key>`, `screenshot <out.png>`, `eval <js>`, `console`), and a 14-tool line-delimited JSON-RPC 2.0 MCP server (`mcp`) returning native `image/png` screenshots (`mobrowse_screenshot`) for AI coding agents, enforcing Mo's monotonic `Network.allow_hosts([...])` capability allowlists.
4. **Zero-Socket Arvo E2E Test Driver** (`Mobrowse.Arvo`): Playwright-style full-stack E2E testing directly in memory against `ApiTest.App` inside `mo test` — handling cookies, `XSRF-TOKEN`, redirects, `multipart/form-data` uploads, external CSS & `<script src>` assets, HTML forms, `<select>` / `<details>` controls (`select_option`, `toggle_details`), sandboxed async `<script>` (`Promise`, timers, in-memory `fetch()`, `keydown` via `press_key`) + persistent listeners + `eval_js_with_app`, pure-Mo pixel visual regression (`screenshot_image`, `screenshot_png`, `diff_screenshots`, `assert_matches_screenshot`), layout visibility/overlap/responsive assertions (`assert_no_overlap`, `assert_no_overlapping_siblings`, `assert_responsive_layout`), display-list & snapshot assertions, accessibility snapshots, and Inertia v2 partial reloads (`inertia_page`, `inertia_partial`) in milliseconds.

---

## Architecture

```text
  Network (TCP + TLS) / ApiTest.App (zero-socket in-memory)
                       │
                       ▼
  Mobrowse.Net + Brotli + Gzip + Cookie + Png + Jpeg + Gif + Webp + Svg
  (redirects, br/gzip/deflate, ETag/304 cache, PNG/JPEG/GIF/WebP/SVG)
                       │
                       ▼
           Mobrowse.Html → Mobrowse.Dom
      (forgiving HTML5 tokenizer + mutable arena DOM)
                       │
                       ▼
           Mobrowse.Js (sandboxed JS + DOM runtime)
     (inline & <script src>, Promise, fetch, timers, events)
                       │
                       ▼
    Mobrowse.Css + Selector + Style Cascade
  (@layer/@supports, var(), calc(), ::before/::after)
                       │
                       ▼
               Mobrowse.Layout
  (Block, Inline+chrome, Floats, Flex, Grid, Table, Pos)
                       │
                       ▼
         Mobrowse.Paint → Mobrowse.Raster / Display
  (DisplayList, Clip, Opacity, Shadows, SVG, PNG Raster & 2D Window)
     │             │              │              │             │
     ▼             ▼              ▼              ▼             ▼
CLI / REPL   Mobrowse.Arvo   Viewer + UI   Mobrowse.Mcp  Native Desktop
(cmd/mobrowse) (E2E tests)    (mo serve)   (Stdio/HTTP)  (Desktop + App)
```

---

## Quickstart

### 1. Native Desktop Browser & Desktop Apps

```sh
# Launch the standalone MoBrowse desktop browser
cd desktop && mo run main.mo about:mobrowse

# Launch the SQLite + HTML/CSS Notes example app
cd examples && mo run desktop-notes-app.mo

# Bundle as a standalone desktop app (.app on macOS, .desktop on Linux)
cd desktop && mo install --app --standalone --name MoBrowse main.mo
```

### 2. Live Visual Browser (Canvas Viewer)

```sh
mkdir -p /tmp/mobrowse-data
mo serve viewer/main.mo --port 8090 --data /tmp/mobrowse-data
```

Open `http://127.0.0.1:8090` in any browser to open multiple tabs, browse `about:mobrowse`, `about:showcase`, `https://en.wikipedia.org/wiki/Web_browser`, `https://simple.wikipedia.org/wiki/Web_browser`, `https://example.com`, or `https://news.ycombinator.com` visually, resize between **Desktop / Tablet / Mobile** viewports, use **Pick** to highlight element box models + computed CSS on canvas, inspect **DOM / Element / Layout / Network / Links / Console / DisplayList** panels (including live JS evaluation in **Console**), or export **SVG** / raster **PNG** (`/api/screenshot`). AI agents can connect to Streamable HTTP MCP directly at `http://127.0.0.1:8090/mcp`.

### 3. CLI, REPL & MCP Agent Server

```sh
# Render clean text (respecting display: none)
mo run cmd/mobrowse.mo text https://example.com

# Rasterize a pure-Mo PNG screenshot (Zero Chromium, zero FFI!)
mo run --root /tmp cmd/mobrowse.mo screenshot https://example.com example.png

# Emit numbered interactive [ref] snapshot for AI agents
mo run cmd/mobrowse.mo snapshot https://example.com --json

# Evaluate sandboxed JavaScript against the page DOM
mo run cmd/mobrowse.mo eval about:showcase "document.getElementById('js-count').textContent"

# Start MCP JSON-RPC 2.0 server over stdio (14 multimodal browser tools)
mo run cmd/mobrowse.mo --allow-hosts example.com mcp

# List resolved links (with monotonic host confinement!)
mo run cmd/mobrowse.mo --allow-hosts news.ycombinator.com links https://news.ycombinator.com

# Query CSS selectors
mo run cmd/mobrowse.mo query https://news.ycombinator.com "a.titlelink, span.titleline > a"

# Export computed display list as standalone SVG
mo run --root /tmp cmd/mobrowse.mo svg https://example.com example.svg

# Full JSON snapshot for AI agents
mo run cmd/mobrowse.mo inspect https://example.com --json

# Interactive terminal REPL
mo run cmd/mobrowse.mo repl about:mobrowse
```

### 4. Zero-Socket Arvo E2E Tests

Add `mobrowse` to your Arvo app's `mo.toml`:

```toml
[dependencies]
mobrowse = { path = "../mobrowse" }
```

Write Playwright-style browser tests that run directly inside `mo test`:

```mo
use Mobrowse.Arvo

test "user logs in, creates a task, and passes mobile layout check"
  sql = Sqlite.in_memory()
  app = ApiTest.start(MyApp, sql)
  assert Arvo.visit(Arvo.new(), app, "/tasks") is Ok(b1)
  assert Arvo.path(b1) == "/login"

  assert Arvo.fill(b1, "Email", "ada@household.local") is Ok(b2)
  assert Arvo.fill(b2, "Password", "secret-password") is Ok(b3)
  assert Arvo.click_button(b3, app, "Sign in") is Ok(b4)

  assert Arvo.path(b4) == "/tasks"
  assert Arvo.visible?(b4, "Signed in as Ada Lovelace")
  assert not Arvo.visible?(b4, ".hidden-banner")
  assert not Arvo.has_horizontal_overflow?(Arvo.with_viewport(b4, 390.0, 844.0))
end
```

Run the included Arvo demo suite:

```sh
mo test examples/arvo-e2e-demo.mo
```

---

## Test Suite

```sh
for f in src/mobrowse/*.mo; do mo test "$f"; done
mo test src/mobrowse.mo
mo test tests/test-mobrowse.mo
mo test examples/arvo-e2e-demo.mo
(cd examples && mo test desktop-notes-app.mo)
(cd desktop && mo test storage.mo && mo test chrome.mo && mo test main.mo)
mo test cmd/mobrowse.mo
mo test viewer/main.mo
```

---

## Supported Web Standards & Current Scope (v0.9)

- **Native Desktop GUI Shell & Standalone Browser (`Mobrowse.Desktop` + `desktop/`):** Pure-Mo `Display` backend integration (`tiny-skia` + `cosmic-text` + `winit` + `softbuffer`), host font metric calibration (`Layout.calibrate_text_metrics` / `Layout.compute_layout_with_metrics` / `Session.render_with_doc_metrics`), cached `ImageCache` RGBA blits, native top menu bars + global shortcuts (`set_menu` / `AppMenuTriggered`), native file dialogs (`save_file_dialog`), `@font-face` WOFF 1.0/SFNT custom runtime fonts (`load_font` / `DrawTextFont`), click/drag/double-click/blinking caret UX (`editor_index_from_point`, `editor_select_word_at`, `editor_scroll_offsets`), periodic `AppTick`, UTF-8 single-line & multi-line `<textarea>` editing, native `<select>` dropdown popups (`SelectPopup`), interactive HTML/CSS desktop apps (`run_html_app_with_options`, `examples/desktop-notes-app.mo` with SQLite), standalone multi-tab MoBrowse browser (`desktop/{storage,chrome,main}.mo`) with URL/Find/DevTools chrome, right-click context menu, session tab restore, `Ctrl/Cmd+Shift+T`, `Ctrl/Cmd+1..9`, SQLite bookmarks/history/downloads/per-origin `localStorage` (`about:bookmarks`, `about:history`, `about:downloads`, `Ctrl/Cmd+D/B/H/J`, `Save Page As...` / `Download Link As...` via `Ctrl/Cmd+Shift+S`), viewport Find-in-Page highlights & scroll-to-match (`Ctrl/Cmd+F`), container & sticky scroll, page zoom (`Ctrl/Cmd +/-/0`), link hover URL preview, and `mo install --app [--standalone] [--icon]` packaging.
- **Sandboxed JavaScript & DOM Runtime (`Mobrowse.Js`):** Pure-Mo lexer, recursive-descent parser, and tree-walking evaluator with instruction-budget guards, external `<script src>` loading (6 files / 32 KiB each / 96 KiB total), lexical closures, `Promise` (`resolve`, `reject`, `all`, `.then`, `.catch`, `.finally`), `queueMicrotask`, `setTimeout`/`clearTimeout`/`requestAnimationFrame`/`cancelAnimationFrame`, `URLSearchParams`, `FormData`, capability-sandboxed async `fetch()`, `el.click()`/`focus()`/`blur()`, `document.activeElement`, `localStorage` (with SQLite per-origin persistence in `desktop/`), `console.log`/`warn`/`error`, `window.location`, mutable arena DOM bindings, persistent event listeners (`input`, `change`, `submit`, `keydown`, `click`, bubbling, `preventDefault`), and `eval_js` / `eval_js_with_nav` / `eval_js_with_app`.
- **Model Context Protocol Server (`Mobrowse.Mcp`):** JSON-RPC 2.0 (`2025-03-26`) protocol shared between headless stdio (`mo run cmd/mobrowse.mo mcp`) and Viewer Streamable HTTP (`POST /mcp`, synced with live SQLite tabs) exposing **14 agent tools** (`mobrowse_navigate`, `mobrowse_snapshot`, `mobrowse_click`, `mobrowse_type`, `mobrowse_submit`, `mobrowse_eval_js`, `mobrowse_back`, `mobrowse_forward`, `mobrowse_tabs_list`, `mobrowse_tab_new`, `mobrowse_tab_switch`, `mobrowse_tab_close`, `mobrowse_screenshot` returning `image/png` `ImageContent`, and `mobrowse_press_key`).
- **Networking, Compression, & Caching:** HTTP/1.1 & TLS 1.2+ (`rustls`), **pure-Mo RFC 7932 Brotli (`Content-Encoding: br`, canonical 122 KiB dictionary + 121 transforms)**, pure-Mo RFC 1951 DEFLATE, RFC 1952 `gzip`, RFC 1950 `zlib` (`deflate`), pure-Mo WOFF 1.0 → SFNT font unpacking (`woff_to_sfnt`), conditional `If-None-Match` / `If-Modified-Since` (`304 Not Modified`), SQLite HTTP cache (`browser_http_cache` for CSS, images, and `<script src>`), CSS compaction & deferred large-stylesheet loading, UTF-8-safe parse-window trimming (`1 MiB` decompressed budget for full multi-hundred-KiB articles like Wikipedia), redirects (`301`/`302`/`303`/`307`/`308`), RFC 6265-style cookie jar.
- **Images & Vector Graphics (`Mobrowse.Png` + `Mobrowse.Jpeg` + `Mobrowse.Gif` + `Mobrowse.Webp` + `Mobrowse.Svg`):** Pure-Mo PNG, baseline **and progressive (`SOF0`/`SOF1`/`SOF2`)** JPEG, **GIF87a/89a** (LZW, transparency, interlaced, data URIs), **WebP** (`VP8L` lossless, `VP8` lossy keyframe w/ `B_PRED`, `VP8X`+`ALPH`, `ANMF` first frame, data URIs), responsive `<picture><source>` + `srcset`, and pure-Mo SVG parser + export.
- **HTML & DOM:** Forgiving HTML5 tokenizer, auto-closing tags, named + numeric character entities, external `<script src>` + inline JS retention, `<select>`/`<option>`, `<details>`/`<summary>`, mutable arena DOM & HTML serializer.
- **CSS & Selectors:** `@font-face`, `@layer` & `@supports` unwrapping, CSS Custom Properties (`--*`), `var(--name, fallback)`, `calc()`, comments, specificity, `!important`, inline `style=""`, `@media`, combinators, attributes, `:nth-child` / `:not` / `:is` / `:where`, `::before` / `::after`, `float` / `clear`, `opacity`, `text-overflow: ellipsis`, `overflow: auto/scroll`, `position: sticky`, multi-layer `background-image`.
- **Layout & Paint:** Block formatting, inline formatting + proportional ASCII `32..126` advance metrics, CSS Grid, Flexbox, Positioning (`relative`/`absolute`/`fixed`/`sticky`) + `z-index`, `overflow: hidden/scroll/auto` scrollable regions + scrollbars, opacity layers, `box-shadow`, HTML tables, form controls, `DisplayList` + `diff_display_lists` + SVG + plain text.
- **Multi-Tab Canvas Viewer (`viewer/main.mo` + `viewer/ui.mo`):** SQLite tabs, HTTP cache, deferred CSS & image hydration, `GET /api/screenshot` (`image/png` + **PNG** button), `POST /api/press-key`, `GET /api/snapshot`, `POST /api/act`, DevTools **Console** + **Pick** inspector, `Ctrl+F`, `#fragment` scrolling, and Streamable HTTP `POST /mcp`.
- **Arvo E2E Driver (`Mobrowse.Arvo`):** Zero-socket `ApiTest.App` testing with cookies, auto-CSRF, redirects, multipart uploads, external CSS & `<script src>`, in-memory JS `fetch()` (`eval_js_with_app`, `press_key`), pixel visual regression (`screenshot_image`, `screenshot_png`, `diff_screenshots`, `assert_matches_screenshot`), layout overlap & responsive checks, and Inertia v2 helpers.
- **Out of scope in v0.9 (future roadmap):** Full ES6 modules / React & large SPA framework bundles, HTTP/2, AVIF decoding, WOFF2 Brotli font reconstruction, and HTML5 `<canvas>`/WebGL scripting (for Inertia SPA apps, `Mobrowse.Arvo.inertia_page` / `inertia_partial` decode `data-page` and XHR payloads directly).
