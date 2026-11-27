# MoBrowse

A web browser engine built from scratch in pure **Mo** — zero Chromium, zero FFI, and capability-sandboxed by construction.

MoBrowse is designed around a clean **Display List** boundary so the same pure-Mo browser engine powers three workflows:

1. **Live Visual Canvas Viewer** (`viewer/main.mo`): runs the entire browser engine in pure Mo under `mo serve` and streams only computed drawing primitives (`FillRect`, `StrokeRect`, `DrawText`, `DrawLine`) to a thin `<canvas>` shell — untrusted website HTML/CSS/JS never enters the viewer DOM.
2. **CLI & Agent Browser** (`cmd/mobrowse.mo`): headless/terminal browser with `fetch`, `text`, `links`, `query`, `layout`, `svg`, `inspect --json`, and an interactive `repl`, enforcing Mo's monotonic `Network.allow_hosts([...])` capability allowlists.
3. **Zero-Socket Arvo E2E Test Driver** (`Mobrowse.Arvo`): Playwright-style full-stack E2E testing directly in memory against `ApiTest.App` inside `mo test` — handling cookies, `XSRF-TOKEN`, redirects, external CSS assets, HTML forms, layout visibility, responsive viewport overflow detection, and Inertia v2 `data-page` / XHR JSON in milliseconds.

---

## Architecture

```text
  Network (TCP + TLS) / ApiTest.App (zero-socket in-memory)
                       │
                       ▼
          Mobrowse.Net + Mobrowse.Cookie
         (redirects, cookies, CSS fetch)
                       │
                       ▼
           Mobrowse.Html → Mobrowse.Dom
      (forgiving HTML5 tokenizer + arena DOM)
                       │
                       ▼
    Mobrowse.Css + Selector + Style Cascade
  (specificity, @media width, inheritance, UA CSS)
                       │
                       ▼
               Mobrowse.Layout
     (Block, Inline wrapping, Flexbox, Table)
                       │
                       ▼
               Mobrowse.Paint
       (DisplayList + HitRegions + SVG + Text)
         │             │               │
         ▼             ▼               ▼
   CLI / REPL    Mobrowse.Arvo    Canvas Viewer
  (cmd/mobrowse) (Arvo E2E tests) (mo serve UI)
```

---

## Quickstart

### 1. Live Visual Browser (Canvas Viewer)

```sh
mkdir -p /tmp/mobrowse-data
mo serve viewer/main.mo --port 8090 --data /tmp/mobrowse-data
```

Open `http://127.0.0.1:8090` in any browser to browse `about:mobrowse`, `about:showcase`, `https://example.com`, or `https://news.ycombinator.com` visually, resize between **Desktop / Tablet / Mobile** viewports, open the **DOM / Layout / Links / DisplayList Inspector**, or export SVG.

### 2. CLI & AI-Agent Browser

```sh
# Render clean text (respecting display: none)
mo run cmd/mobrowse.mo text https://example.com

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
mo test src/mobrowse/*.mo
mo test src/mobrowse.mo
mo test tests/test-mobrowse.mo
mo test examples/arvo-e2e-demo.mo
mo test cmd/mobrowse.mo
mo test viewer/main.mo
```

---

## Supported Web Standards & Current Scope (v0.1)

- **Networking:** HTTP/1.1 & TLS 1.2+ (`rustls`), redirects (`301`/`302`/`303`/`307`/`308`), RFC 6265-style cookie jar, external `<link rel="stylesheet">` loading, `Accept-Encoding: identity`.
- **HTML & DOM:** Forgiving byte-indexed HTML5 tokenizer, auto-closing tags, named + numeric character entities, `<style>`/`<script>` raw-text handling, arena DOM.
- **CSS & Selectors:** Comments, specificity, `!important`, inline `style=""`, `@media (min-width / max-width)`, combinators (` `, `>`, `+`, `~`), attributes (`=`, `~=`, `^=`, `$=`, `*=`), pseudos (`:first-child`, `:last-child`, `:nth-child`, `:not(...)`, `:empty`, `:root`), hex/rgb/rgba/named colors, presentational HTML attributes (`bgcolor`, `width`, `align`, `cellpadding`).
- **Layout & Paint:** Block formatting context (`margin: 0 auto`, `box-sizing`, `max-width`), line-wrapped inline runs (`text-align`, `white-space: pre`), Flexbox (`row`/`column`, `gap`, `flex-grow`, `justify-content`, `align-items`), HTML tables, replaced form inputs/buttons/checkboxes/textareas/images, DisplayList + hit-testing + SVG + plain text.
- **Out of scope in v0.1 (future roadmap):** Client-side JavaScript execution (for React/SPA rendering, `Mobrowse.Arvo.inertia_page` decodes Inertia `data-page` and XHR payloads directly), HTTP/2, compressed `gzip`/`br` responses, CSS Grid, and raster image decoding (`<img>` renders styled alt-text / spacer boxes).
