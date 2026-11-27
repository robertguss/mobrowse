# MoBrowse

A web browser engine built from scratch in pure **Mo** — zero Chromium, zero FFI, and capability-sandboxed by construction.

MoBrowse is designed around a clean **Display List** boundary so the same pure-Mo browser engine powers three workflows:

1. **Live Visual Canvas Viewer** (`viewer/main.mo`): multi-tab browser engine in pure Mo under `mo serve` that streams only computed drawing primitives (`FillRect`, `StrokeRect`, `DrawText`, `DrawLine`, `FillCircle`, `StrokeCircle`, `DrawPolyline`, `BoxShadow`, `PushClip`/`PopClip`, `PushOpacity`/`PopOpacity`, `DrawImage`) to a thin `<canvas>` shell with SQLite HTTP caching, `Ctrl+F` find-in-page, `#fragment` scrolling, and click-to-inspect box-model DevTools — untrusted website HTML/CSS/JS never enters the viewer DOM.
2. **CLI & Agent Browser** (`cmd/mobrowse.mo`): headless/terminal browser with `fetch`, `text`, `snapshot [--json]`, `links`, `query`, `layout`, `svg`, `inspect --json`, and an interactive `repl` (`snapshot`, `click <ref>`, `type <ref> <val>`), enforcing Mo's monotonic `Network.allow_hosts([...])` capability allowlists.
3. **Zero-Socket Arvo E2E Test Driver** (`Mobrowse.Arvo`): Playwright-style full-stack E2E testing directly in memory against `ApiTest.App` inside `mo test` — handling cookies, `XSRF-TOKEN`, redirects, `multipart/form-data` uploads, external CSS assets, HTML forms, layout visibility, overlap assertions (`assert_no_overlap`, `assert_no_overlapping_siblings`), display-list diffs, accessibility snapshots, responsive viewport overflow detection, and Inertia v2 `data-page` / XHR JSON in milliseconds.

---

## Architecture

```text
  Network (TCP + TLS) / ApiTest.App (zero-socket in-memory)
                       │
                       ▼
  Mobrowse.Net + Gzip + Cookie + Png + Jpeg + Svg
  (redirects, gzip/deflate, ETag/304 cache, PNG/JPEG/SVG)
                       │
                       ▼
           Mobrowse.Html → Mobrowse.Dom
      (forgiving HTML5 tokenizer + arena DOM)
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
               Mobrowse.Paint
  (DisplayList, Clip, Opacity, Shadows, Diff, Images, SVG)
         │             │               │
         ▼             ▼               ▼
   CLI / REPL    Mobrowse.Arvo    Multi-Tab Viewer
  (cmd/mobrowse) (Arvo E2E tests) (mo serve + DevTools)
```

---

## Quickstart

### 1. Live Visual Browser (Canvas Viewer)

```sh
mkdir -p /tmp/mobrowse-data
mo serve viewer/main.mo --port 8090 --data /tmp/mobrowse-data
```

Open `http://127.0.0.1:8090` in any browser to open multiple tabs, browse `about:mobrowse`, `about:showcase`, `https://simple.wikipedia.org/wiki/Web_browser`, `https://docs.python.org/3/`, `https://example.com`, or `https://news.ycombinator.com` visually, resize between **Desktop / Tablet / Mobile** viewports, use **Pick** to highlight element box models + computed CSS on canvas, view **DOM / Element / Layout / Network / Links / DisplayList** panels, or export SVG.

### 2. CLI & AI-Agent Browser

```sh
# Render clean text (respecting display: none)
mo run cmd/mobrowse.mo text https://example.com

# Emit numbered interactive [ref] snapshot for AI agents
mo run cmd/mobrowse.mo snapshot https://example.com --json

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

### 3. Zero-Socket Arvo E2E Tests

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
mo test cmd/mobrowse.mo
mo test viewer/main.mo
```

---

## Supported Web Standards & Current Scope (v0.4)

- **Networking, Compression, & Caching:** HTTP/1.1 & TLS 1.2+ (`rustls`), pure-Mo RFC 1951 DEFLATE (stored / fixed / dynamic Huffman with table-driven lookup), RFC 1952 `gzip` (header flags, concatenated members, SWAR CRC-32 & ISIZE validation), RFC 1950 `zlib` `Content-Encoding: deflate` with raw-DEFLATE fallback, conditional `If-None-Match` / `If-Modified-Since` (`304 Not Modified`), SQLite HTTP subresource cache (`browser_http_cache`), wire vs. decoded byte metrics, bomb guards, redirects (`301`/`302`/`303`/`307`/`308`), RFC 6265-style cookie jar, external `<link rel="stylesheet">` loading.
- **Images & Vector Graphics (`Mobrowse.Png` + `Mobrowse.Jpeg` + `Mobrowse.Svg`):** Pure-Mo PNG decoder (color types `0/2/3/4/6`, 1/2/4/8/16-bit, `PLTE` + `tRNS`, filters `0–4`, non-interlaced & Adam7, pixel-cap guards & downscaling), pure-Mo baseline DCT JPEG decoder (`SOF0`/`SOF1`, `DQT`, `DHT` LUT+fallback, `DRI` restart markers, separable integer IDCT, grayscale / `4:4:4` / `4:2:2` / `4:2:0`, streaming downscaling, `data:image/jpeg`), and pure-Mo SVG parser (`viewBox`, `<g>` style & `transform`, `currentColor`, `<rect>`, `<circle>`, `<ellipse>`, `<line>`, `<polyline>`, `<polygon>`, `<path>`, `<text>`), including data URIs and standalone SVG `<image>` export.
- **HTML & DOM:** Forgiving HTML5 tokenizer, auto-closing tags, named + numeric character entities, `<style>`/`<script>` raw-text handling, arena DOM.
- **CSS & Selectors:** `@layer` & `@supports` unwrapping, CSS Custom Properties (`--*`), `var(--name, fallback)` with nested resolution & cycle guard, `calc()` expressions, comments, specificity, `!important`, inline `style=""`, `@media (min-width / max-width)`, combinators (` `, `>`, `+`, `~`), attributes (`=`, `~=`, `^=`, `$=`, `*=`), pseudos (`:first-child`, `:last-child`, `:nth-child`, `:not(...)`, `:is(...)`, `:where(...)`, `:empty`, `:root`), `::before` / `::after` plain string `content`, `float` / `clear`, `opacity`, `text-transform`, `text-overflow: ellipsis`, hex/rgb/rgba/named colors, presentational HTML attributes (`bgcolor`, `width`, `align`, `cellpadding`).
- **Layout & Paint:** Block formatting context (`margin: 0 auto`, `box-sizing`, `min-width`/`max-width`, `min-height`/`max-height`, `float: left|right` + `clear`), inline formatting with background/border/padding pills (`<code>`, `.badge`, styled `<a>`), line-wrapping (`text-align`, `white-space: pre|nowrap`, `text-overflow: ellipsis`), CSS Grid (`grid-template-columns`/`rows`, `px`/`%`/`fr`/`auto`/`minmax`/`repeat`, `gap`/`row-gap`/`column-gap`, `grid-column`/`grid-row` spans), Flexbox (`row`/`column`, `flex-wrap: wrap`, `gap`, `flex-grow`, weighted `flex-shrink`, `justify-content`, `align-items`), Positioning (`static`/`relative`/`absolute`/`fixed`, `top`/`right`/`bottom`/`left`/`inset`), CSS `z-index` stacking contexts, `overflow: hidden` clipping (`PushClip`/`PopClip`), real `opacity` layer compositing (`PushOpacity`/`PopOpacity`), `box-shadow`, HTML tables, replaced form inputs/buttons/checkboxes/textareas/images/SVGs, DisplayList + structural `diff_display_lists` + hit-testing + SVG + plain text.
- **Multi-Tab Canvas Viewer (`viewer/main.mo` + `viewer/ui.mo`):** SQLite-backed browser tabs (`GET /api/tabs`, `POST /api/tabs/new`, `switch`, `close`) + `browser_http_cache`, progressive external PNG/JPEG/SVG hydration (`POST /api/load_images`), **Find-in-Page (`Ctrl+F`)**, `#fragment` anchor scrolling, **Pick** canvas element box-model overlay (`POST /api/inspect_at`), computed style & custom property inspector, and **Network** cache/compression/subresource inspector.
- **Arvo E2E Driver (`Mobrowse.Arvo`):** Zero-socket `ApiTest.App` testing with cookies, `with_csrf`, `visit`, `post_form`, `post_json`, `post_multipart` (`MultipartFile`), `patch_form`, `patch_json`, `delete`, `delete_json`, `follow_inertia_location`, `header`, `fill`, `check`, `submit`, `click_link`, `click_button`, `click_at`, `snapshot` / `snapshot_text`, `diff_display_lists`, `boxes_overlap?`, `overlapping_siblings`, `assert_no_overlap`, `assert_no_overlapping_siblings`, responsive `with_viewport`, `visible?`, `has_horizontal_overflow?`, and `inertia_page`.
- **Out of scope in v0.4 (future roadmap):** Client-side JavaScript execution (for React/SPA rendering, `Mobrowse.Arvo.inertia_page` decodes Inertia `data-page` and XHR payloads directly), HTTP/2, Brotli (`br`), progressive JPEG (`SOF2`), and animated GIF/WebP image decoding.
