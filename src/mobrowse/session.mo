## Serializable browser tab state, rendering pipeline, built-in `about:` pages, and navigation.
module Mobrowse.Session
expose HistoryEntry(..),
CachedImage(..),
LoadedFont(..),
DecodedFont(..),
NetworkStats(..),
TabState(..),
PageView(..),
AgentRef(..),
AgentSnapshot(..),
default_tab,
empty_network_stats,
render_state,
render_state_with_metrics,
render_with_doc,
render_with_doc_metrics,
doc_of_state,
about_mobrowse_html,
about_showcase_html,
extract_title_fast,
navigate,
navigate_with_config,
navigate_with_storage,
local_storage,
loaded_fonts,
woff_to_sfnt,
scroll_container_at,
repaint_for_scroll,
find_anchor_y,
agent_snapshot,
format_agent_snapshot,
eval_js,
eval_js_with_nav,
submit_form,
submit_form_with_config,
click_at,
click_at_with_config,
press_key,
press_key_with_config,
set_input_value,
toggle_checkbox,
toggle_details,
back,
back_with_config,
forward,
forward_with_config,
reload,
reload_with_config,
resize,
header_value,
drain_session_fetches,
to_png,
to_png_default
use Api
use Http
use Mobrowse.Cookie
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Gif
use Mobrowse.Gzip
use Mobrowse.Html
use Mobrowse.Jpeg
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
use Mobrowse.Style
use Mobrowse.Svg
use Mobrowse.Url
use Mobrowse.Webp

## Back/forward history record.
struct HistoryEntry
  url: Text
  title: Text
end

## Cached decoded image associated with a DOM `src` attribute.
struct CachedImage
  src: Text
  asset: Paint.LoadedImage
end

## Cached serialized `@font-face` SFNT payload (base64-encoded TTF/OTF/TTC) stored in `TabState`.
struct LoadedFont
  family: Text
  url: Text
  data_b64: Text
end

## Decoded `@font-face` SFNT bytes ready for `Display.load_font`.
struct DecodedFont
  family: Text
  url: Text
  data: Bytes
end

## Wire/decompression, subresource, and SQLite cache-hit summary for the most recent navigation.
struct NetworkStats
  wire_bytes: Int
  decoded_bytes: Int
  content_encoding: Text
  stylesheet_count: Int
  image_count: Int
  cache_hits: Int
end

## Returns zeroed `NetworkStats` for synthetic or `about:` pages.
fn empty_network_stats() : NetworkStats
  NetworkStats(
    wire_bytes: 0,
    decoded_bytes: 0,
    content_encoding: "identity",
    stylesheet_count: 0,
    image_count: 0,
    cache_hits: 0
  )
end

## Complete serializable state of one browser tab.
struct TabState
  url: Text
  status: Int
  content_type: Text
  html: Text
  stylesheets: List((Text, Text))
  images: List(CachedImage)
  broken_assets: List(Text)
  network_stats: NetworkStats
  cookies: Cookie.CookieJar
  back_stack: List(HistoryEntry)
  forward_stack: List(HistoryEntry)
  form_values: Map(Text, Text)
  checked_boxes: List(Int)
  open_details: List(Int)
  mutated_doc: Option(Dom.Document)
  js_state: Js.JsState
  viewport_w: Float
  viewport_h: Float
  scroll_y: Float
  loaded_fonts: List(LoadedFont)
  container_scrolls: Map(Text, (Float, Float))
end

## Numbered interactive element entry emitted in an agent accessibility snapshot.
struct AgentRef
  ref_id: Int
  role: Text
  label: Text
  node_id: Int
  x: Float
  y: Float
  w: Float
  h: Float
  href: Option(Text)
  input_type: Option(Text)
  name: Option(Text)
  value: Option(Text)
  checked?: Bool
  form_node_id: Option(Int)
end

## Structured page snapshot with numbered interactive element references and rendered plain text.
struct AgentSnapshot
  url: Text
  title: Text
  status: Int
  viewport_w: Float
  viewport_h: Float
  content_height: Float
  refs: List(AgentRef)
  text: Text
end

## Rendered view pairing `TabState` with DOM, styles, layout boxes, and display list.
struct PageView
  state: TabState
  doc: Dom.Document
  styles: Style.StyleTree
  layout: Layout.LayoutTree
  display_list: Paint.DisplayList
end

fn escape_html(s: Text) : Text
  s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace(
    "'",
    "&#39;"
  )
end

## Built-in `about:mobrowse` start page HTML.
fn about_mobrowse_html() : Text
  """
    <!doctype html>
    <html>
      <head>
        <title>MoBrowse — Start</title>
        <style>
          body { margin: 0; padding: 28px; background-color: #f8fafc; color: #0f172a; font-size: 16px; }
          .wrap { max-width: 820px; margin: 0 auto; }
          .hero { background-color: #0f172a; background-image: linear-gradient(135deg, #0f172a 0%, #1e3a5f 55%, #0284c7 100%); color: #f8fafc; padding: 24px; border-radius: 10px; margin-bottom: 20px; box-shadow: 0 8px 20px rgba(15, 23, 42, 0.25); }
          .hero-row { display: flex; align-items: center; gap: 14px; margin-bottom: 8px; }
          .hero h1 { margin: 0; color: #38bdf8; font-size: 28px; }
          .hero p { margin: 0; color: #cbd5e1; }
          .grid { display: flex; flex-wrap: wrap; gap: 16px; margin-bottom: 20px; }
          .card { flex-grow: 1; background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 16px; box-shadow: 0 2px 6px rgba(15, 23, 42, 0.08); }
          .card h2 { margin: 0 0 8px 0; font-size: 18px; color: #0f172a; }
          .card p { margin: 0 0 10px 0; color: #475569; font-size: 14px; }
          .links { background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 18px; margin-bottom: 16px; }
          .links h2 { margin: 0 0 10px 0; font-size: 18px; }
          .links li { margin: 6px 0; }
          details { background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 14px 18px; }
          summary { font-weight: bold; color: #0f172a; }
          .badge-row { display: flex; align-items: center; gap: 8px; margin-top: 10px; font-size: 13px; color: #e2e8f0; }
          a { color: #0284c7; }
          @media (max-width: 640px) {
            body { padding: 14px; }
            .grid { flex-direction: column; }
          }
        </style>
      </head>
      <body>
        <div class="wrap">
          <div class="hero">
            <div class="hero-row">
              <svg width="36" height="36" viewBox="0 0 36 36">
                <rect x="2" y="2" width="32" height="32" rx="8" fill="#0284c7"/>
                <circle cx="18" cy="18" r="9" fill="#f8fafc"/>
                <circle cx="18" cy="18" r="4" fill="#0f172a"/>
              </svg>
               <h1>MoBrowse v0.7</h1>
             </div>
             <p>A web browser engine built from scratch in pure Mo — zero Chromium, zero FFI, capability-sandboxed.</p>
             <div class="badge-row">
               <img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAHElEQVR4nGOw2PvjP9/Sl/9x0Qz4JEE0w7AwAQDfXrDhGVYEAwAAAABJRU5ErkJggg==" width="16" height="16" alt="PNG"/>
               <span>Pure-Mo Raster PNG Screenshots + Brotli + GIF/WebP + Async JS + 14 MCP Tools</span>
             </div>
           </div>
           <div class="grid">
             <div class="card">
               <h2>Pure-Mo Stack</h2>
               <p>HTTP/1.1 + TLS + Brotli/gzip + SQLite cache, pure-Mo async JS/DOM, 14-tool stdio/HTTP MCP, PNG/JPEG/GIF/WebP/SVG, and pure-Mo 2D rasterizer.</p>
               <a href="about:showcase">Open Layout, JS &amp; Form Showcase</a>
             </div>
             <div class="card">
               <h2>Canvas Isolation</h2>
               <p>This viewer paints only MoBrowse's computed PaintCmd display list — untrusted site HTML/JS never touches your browser DOM.</p>
               <a href="https://example.com">Visit example.com</a>
             </div>
           </div>
           <div class="links">
             <h2>Quick Destinations</h2>
             <ul>
               <li><a href="about:showcase">about:showcase</a> — Interactive Flexbox, Select, Details, JS Widget &amp; Form Demo</li>
               <li><a href="https://example.com">https://example.com</a> — Classic IANA Example Domain over TLS (Brotli)</li>
               <li><a href="https://en.wikipedia.org/wiki/Web_browser">https://en.wikipedia.org/wiki/Web_browser</a> — Full Wikipedia Article + CSS/Image Engine</li>
               <li><a href="https://simple.wikipedia.org/wiki/Web_browser">https://simple.wikipedia.org/wiki/Web_browser</a> — Real-Web Vector-2022 CSS &amp; Multi-Batch Images</li>
               <li><a href="https://news.ycombinator.com">https://news.ycombinator.com</a> — Live Hacker News front page</li>
               <li><a href="https://info.cern.ch">https://info.cern.ch</a> — The first website in the world</li>
             </ul>
           </div>
           <details>
             <summary>Engine Capabilities &amp; Release v0.7.0 Details</summary>
             <p>MoBrowse v0.7 introduces a pure-Mo software rasterizer and multimodal PNG screenshots across MCP, CLI/REPL, Arvo, and Canvas Viewer, plus RFC 7932 Brotli, GIF/WebP decoding, proportional ASCII text metrics, external &lt;script src&gt;, Promises, timers, URLSearchParams/FormData, and sandboxed fetch().</p>
           </details>
        </div>
      </body>
    </html>
    """
end

## Built-in `about:showcase` interactive Flexbox, Table, Responsive, and Form page HTML.
fn about_showcase_html(query_str: Text) : Text
  params = Api.parse_query_string(query_str)
  submitted_banner = if params.empty?
    ""
  else
    rows_html = params.map(fn(kv)
      "<tr><td><code>#{escape_html(kv.0)}</code></td><td>#{escape_html(kv.1)}</td></tr>"
    end).join("")
    """
      <div class="notice">
        <strong>Form Submitted via MoBrowse!</strong>
        <table><tr><th>Field</th><th>Value</th></tr>#{rows_html}</table>
      </div>
      """
  end
  """
    <!doctype html>
    <html>
      <head>
        <title>MoBrowse — Showcase</title>
        <style>
          body { margin: 0; padding: 24px; background-color: #f1f5f9; color: #0f172a; font-size: 15px; }
          .shell { max-width: 860px; margin: 0 auto; }
          .topbar { display: flex; justify-content: space-between; align-items: center; background-color: #1e293b; background-image: linear-gradient(90deg, #1e293b, #0f766e); color: #ffffff; padding: 14px 18px; border-radius: 8px; margin-bottom: 18px; }
          .topbar a { color: #7dd3fc; }
          .cards { display: flex; flex-wrap: wrap; gap: 14px; margin-bottom: 18px; }
          .card { flex-grow: 1; background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 14px; box-shadow: 0 2px 6px rgba(15, 23, 42, 0.08); }
          .card h3 { margin: 0 0 6px 0; color: #0369a1; }
          .clip-demo { overflow: hidden; height: 28px; padding: 4px 8px; border-radius: 6px; background-color: #e0f2fe; border: 1px solid #38bdf8; }
          .panel { background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 16px; margin-bottom: 18px; }
          .notice { background-color: #dcfce7; border: 1px solid #16a34a; border-radius: 8px; padding: 14px; margin-bottom: 18px; color: #14532d; }
          table { width: 100%; margin-top: 8px; }
          th { background-color: #e2e8f0; text-align: left; padding: 6px 8px; }
          td { border-bottom: 1px solid #e2e8f0; padding: 6px 8px; }
          .field { margin-bottom: 10px; }
          label { font-weight: bold; display: block; margin-bottom: 4px; }
          button { background-color: #0284c7; color: #ffffff; border: 1px solid #0369a1; }
          .hidden { display: none; }
          @media (max-width: 600px) {
            body { padding: 12px; }
            .cards { flex-direction: column; }
          }
        </style>
      </head>
      <body>
        <div class="shell">
          <div class="topbar">
            <strong>MoBrowse Engine Showcase</strong>
            <a href="about:mobrowse">Back to Start</a>
          </div>
          #{submitted_banner}
          <div class="cards">
            <div class="card">
              <h3>Flexbox</h3>
              <p>Cards adapt side-by-side on desktop and stack vertically under 600px.</p>
            </div>
            <div class="card">
              <h3>CSS Cascade</h3>
              <p>Specificity, media queries, margins, borders, colors, and inheritance.</p>
            </div>
            <div class="card">
              <h3>Graphics &amp; Clipping</h3>
              <div style="display:flex;align-items:center;gap:8px;">
                <svg width="24" height="24" viewBox="0 0 24 24">
                  <rect x="2" y="2" width="20" height="20" rx="5" fill="#0284c7"/>
                  <polygon points="12,5 19,17 5,17" fill="#ffffff"/>
                </svg>
                <div class="clip-demo">Overflow clipped badge</div>
              </div>
            </div>
          </div>
          <div class="panel">
            <h2>Interactive Form Test</h2>
            <form action="about:showcase" method="GET">
              <div class="field">
                <label for="q-input">Query</label>
                <input id="q-input" type="text" name="query" placeholder="Type something..." value="">
              </div>
              <div class="field">
                <label for="mode-sel">Render Mode</label>
                <select id="mode-sel" name="mode">
                  <option value="canvas" selected>Canvas Display List</option>
                  <option value="svg">Vector SVG Export</option>
                  <option value="snapshot">Agent Snapshot</option>
                </select>
              </div>
              <div class="field">
                <label><input type="checkbox" name="fast" value="yes" checked> Fast pure-Mo layout</label>
              </div>
              <button type="submit" name="go" value="1">Submit Form</button>
            </form>
          </div>
          <div class="panel">
            <details>
              <summary>Interactive Disclosures &amp; Engine Architecture</summary>
              <p>All layout, style cascade, gzip decompression, PNG/JPEG/SVG decoding, and form controls run inside pure Mo without external browser engines.</p>
            </details>
          </div>
          <div class="panel">
            <h2>Interactive JavaScript Widget</h2>
            <p>Count: <strong id="js-count">0</strong></p>
            <div style="display:flex;gap:8px;margin:8px 0;">
              <button id="js-inc" type="button">+1</button>
              <button id="js-reset" type="button">Reset</button>
              <button id="js-toggle" type="button">Toggle Note</button>
            </div>
            <p id="js-note" class="hidden">JavaScript DOM toggle active!</p>
            <script>
              (function() {
                let count = 0;
                const out = document.getElementById("js-count");
                const note = document.getElementById("js-note");
                document.getElementById("js-inc").addEventListener("click", () => {
                  count += 1;
                  out.textContent = String(count);
                  console.log("count=" + count);
                });
                document.getElementById("js-reset").addEventListener("click", () => {
                  count = 0;
                  out.textContent = "0";
                  console.log("reset");
                });
                document.getElementById("js-toggle").addEventListener("click", () => {
                  note.classList.toggle("hidden");
                });
              })();
            </script>
          </div>
          <div class="panel">
            <h2>Engine Capabilities Table</h2>
            <table>
              <tr><th>Layer</th><th>Implementation</th><th>Status</th></tr>
              <tr><td>Network</td><td>HTTP/1.1 + rustls TLS + CookieJar</td><td>Active</td></tr>
              <tr><td>DOM</td><td>Arena DOM + Forgiving HTML5 Parser</td><td>Active</td></tr>
              <tr><td>Layout</td><td>Block + Inline + Flexbox + Table</td><td>Active</td></tr>
            </table>
          </div>
        </div>
      </body>
    </html>
    """
end

fn decode_form_map(raw: Map(Text, Text)) : Map(Int, Text)
  var out = {}
  for (k, v) in raw
    if k.to_int is Some(id)
      out = out.set(id, v)
    end
  end
  out
end

fn decode_data_uri_image(raw_src: Text) : Option(Paint.LoadedImage)
  low = raw_src.ascii_lowercase
  if low.starts_with?("data:image/png")
    if Png.decode_data_uri_png(raw_src, 131072, 160) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/jpeg") or low.starts_with?("data:image/jpg")
    if Jpeg.decode_data_uri_jpeg(raw_src, 131072, 160) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/gif")
    if Gif.decode_data_uri_gif(raw_src, 131072, 160) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/webp")
    if Webp.decode_data_uri_webp(raw_src, 131072, 160) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/svg+xml")
    if Svg.decode_data_uri_svg(raw_src) is Some(xml)
      return Some(Paint.ImgSvg(xml: xml))
    end
  end
  None
end

zero_byte = 0.to_byte or stop "zero_byte"

fn min_i(a: Int, b: Int) : Int
  if a < b: a else: b
end

fn max_i(a: Int, b: Int) : Int
  if a > b: a else: b
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn clamp_f(v: Float, lo: Float, hi: Float) : Float
  min_f(max_f(v, lo), hi)
end

fn read_u16_be(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  Some(b0.to_int * 256 + b1.to_int)
end

fn read_u32_be(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  b2 = try bs.get(at + 2)
  b3 = try bs.get(at + 3)
  Some(((b0.to_int * 256 + b1.to_int) * 256 + b2.to_int) * 256 + b3.to_int)
end

fn be_u16_bytes(v: Int) : Bytes
  u = v.floor_mod(65536)
  b0 = (u / 256).to_byte or zero_byte
  b1 = (u % 256).to_byte or zero_byte
  Bytes.from_list([b0, b1])
end

fn be_u32_bytes(v: Int) : Bytes
  u = v.floor_mod(4294967296)
  b3 = (u % 256).to_byte or zero_byte
  q1 = u / 256
  b2 = (q1 % 256).to_byte or zero_byte
  q2 = q1 / 256
  b1 = (q2 % 256).to_byte or zero_byte
  b0 = ((q2 / 256) % 256).to_byte or zero_byte
  Bytes.from_list([b0, b1, b2, b3])
end

fn zero_pad_bytes(count: Int) : Bytes
  if count == 1
    Bytes.from_list([zero_byte])
  else if count == 2
    Bytes.from_list([zero_byte, zero_byte])
  else if count == 3
    Bytes.from_list([zero_byte, zero_byte, zero_byte])
  else
    Bytes.empty
  end
end

## Passes through TTF/OTF/TTC font bytes or unpacks WOFF 1.0 (zlib tables) into standard SFNT `Bytes`.
fn woff_to_sfnt(raw: Bytes) : Option(Bytes)
  return None if raw.size < 12
  magic = try read_u32_be(raw, 0)
  # Pass through raw TTF (`\x00\x01\x00\x00` / `true` / `typ1`), OTF (`OTTO`), or TTC (`ttcf`)
  if magic == 0x00010000 or
    magic == 0x4F54544F or
    magic == 0x74727565 or
    magic == 0x74797031 or
    magic == 0x74746366
    return if raw.size <= 8388608: Some(raw) else: None
  end
  # WOFF 1.0 magic `wOFF` (`0x774F4646`), 44-byte header
  return None if magic != 0x774F4646 or raw.size < 44
  flavor = try read_u32_be(raw, 4)
  num_tables = try read_u16_be(raw, 12)
  return None if num_tables <= 0 or num_tables > 256
  dir_end = 44 + num_tables * 20
  return None if dir_end > raw.size

  var max_p2 = 1
  var es = 0
  while max_p2 * 2 <= num_tables
    max_p2 = max_p2 * 2
    es += 1
  end
  search_range = max_p2 * 16
  range_shift = num_tables * 16 - search_range

  var sfnt_off = 12 + num_tables * 16
  var dir_chunks = []
  var body_chunks = []
  var ti = 0
  while ti < num_tables
    e_off = 44 + ti * 20
    tag_bs = raw.slice(e_off, e_off + 4)
    tbl_off = try read_u32_be(raw, e_off + 4)
    comp_len = try read_u32_be(raw, e_off + 8)
    orig_len = try read_u32_be(raw, e_off + 12)
    orig_sum = try read_u32_be(raw, e_off + 16)
    return None if tbl_off < 44 or
      comp_len < 0 or
      orig_len < 0 or
      orig_len > 4194304 or
      comp_len > orig_len or
      tbl_off + comp_len > raw.size or
      sfnt_off + orig_len > 8388608
    comp_bs = raw.slice(tbl_off, tbl_off + comp_len)
    tbl_bs = if comp_len == orig_len
      comp_bs
    else
      case Gzip.decompress_zlib(comp_bs, 4194304)
        Ok(dec): dec
        Error(_): return None
      end
    end
    return None if tbl_bs.size != orig_len
    pad = (4 - orig_len.floor_mod(4)).floor_mod(4)
    dir_chunks = dir_chunks.append(tag_bs).append(be_u32_bytes(orig_sum)).append(
      be_u32_bytes(sfnt_off)
    ).append(be_u32_bytes(orig_len))
    body_chunks = body_chunks.append(tbl_bs)
    if pad > 0
      body_chunks = body_chunks.append(zero_pad_bytes(pad))
    end
    sfnt_off += orig_len + pad
    ti += 1
  end

  hdr = Bytes.join([
    be_u32_bytes(flavor),
    be_u16_bytes(num_tables),
    be_u16_bytes(search_range),
    be_u16_bytes(es),
    be_u16_bytes(range_shift)
  ])
  Some(Bytes.join([hdr, Bytes.join(dir_chunks), Bytes.join(body_chunks)]))
end

fn decode_data_uri_font(raw_src: Text) : Option(Bytes)
  trimmed = raw_src.trim
  return None if not trimmed.ascii_lowercase.starts_with?("data:")
  bs = trimmed.bytes
  var comma = -1
  var i = 0
  while i < bs.size
    if (bs.get(i) or zero_byte).to_int == 44
      comma = i
      break
    end
    i += 1
  end
  return None if comma < 5
  meta = (bs.slice(0, comma).decode_utf8 or "").ascii_lowercase
  return None if not meta.contains?(";base64")
  payload = bs.slice(comma + 1, bs.size).decode_utf8 or ""
  Png.base64_to_bytes(payload)
end

fn fetch_page_fonts(
  network: Network,
  jar: Cookie.CookieJar,
  final_url: Url.Url,
  sheets: List((Text, Text)),
  doc: Dom.Document,
  cfg: Net.FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (List(LoadedFont), Cookie.CookieJar, Option(Gzip.CrcTables))
  var rules_with_base = []
  for (sheet_url, css_text) in sheets
    base_u = case Url.parse(sheet_url)
      Ok(u): u
      Error(_): final_url
    end
    for rule in Css.parse_font_faces(css_text)
      rules_with_base = rules_with_base.append((rule, base_u))
    end
  end
  for inline_css in Dom.style_texts(doc)
    for rule in Css.parse_font_faces(inline_css)
      rules_with_base = rules_with_base.append((rule, final_url))
    end
  end
  return ([], jar, crc_tbl) if rules_with_base.empty?

  var font_cfg = cfg
  font_cfg.max_body_bytes = 4194304
  font_cfg.max_decompressed_bytes = 4194304

  var fonts = []
  var cur_jar = jar
  var cur_tbl = crc_tbl
  var seen = Set.empty
  for (rule, base_u) in rules_with_base
    break if fonts.size >= 8
    src = rule.src_url.trim
    fam = rule.family.trim
    continue if fam.empty? or src.empty?
    continue if rule.format.ascii_lowercase == "woff2"
    low_src = src.ascii_lowercase
    if low_src.starts_with?("data:")
      dedup_key = "#{fam.ascii_lowercase}|#{src}"
      continue if seen.has?(dedup_key)
      seen = seen.add(dedup_key)
      if decode_data_uri_font(src) is Some(raw_bs)
        if raw_bs.size <= 4194304
          if woff_to_sfnt(raw_bs) is Some(sfnt_bs)
            fonts = fonts.append(
              LoadedFont(family: fam, url: src, data_b64: Png.rgba_to_base64(sfnt_bs))
            )
          end
        end
      end
    else
      resolved_u = case Url.resolve(base_u, src)
        Ok(u): u
        Error(_): continue
      end
      continue if resolved_u.scheme != "http" and resolved_u.scheme != "https"
      resolved_s = Url.to_text(resolved_u)
      continue if resolved_s.ascii_lowercase.ends_with?(".woff2")
      dedup_key = "#{fam.ascii_lowercase}|#{resolved_s}"
      continue if seen.has?(dedup_key)
      seen = seen.add(dedup_key)
      case Net.fetch_with_crc_table(
        network,
        cur_jar,
        "GET",
        resolved_u,
        None,
        Some(Url.to_text(final_url)),
        [],
        font_cfg,
        cur_tbl
      )
        Error(_): Unit
        Ok((resp, next_jar, next_tbl)):
          cur_jar = next_jar
          cur_tbl = next_tbl
          if resp.status >= 200 and resp.status < 300 and resp.body.size <= 4194304
            if woff_to_sfnt(resp.body) is Some(sfnt_bs)
              fonts = fonts.append(
                LoadedFont(
                  family: fam,
                  url: Url.to_text(resp.final_url),
                  data_b64: Png.rgba_to_base64(sfnt_bs)
                )
              )
            end
          end
      end
    end
  end
  (fonts, cur_jar, cur_tbl)
end

fn decode_scroll_map(raw: Map(Text, (Float, Float))) : Map(Int, (Float, Float))
  var out = {}
  for (k, v) in raw
    if k.to_int is Some(id)
      out = out.set(id, v)
    end
  end
  out
end

fn build_image_map_and_dims(state: TabState, doc: Dom.Document, styles: Style.StyleTree) : (
  Map(Text, Paint.LoadedImage),
  Map(Text, (Int, Int))
)
  var image_map = {}
  var image_dims = {}
  for ci in state.images
    image_map = image_map.set(ci.src, ci.asset)
    case ci.asset
      Paint.ImgRaster(width: iw, height: ih, rgba_b64: _): image_dims = image_dims.set(
        ci.src,
        (iw, ih)
      )
      Paint.ImgSvg(xml: _): Unit
    end
  end
  if state.html.contains?("data:image/")
    for raw_src in Dom.image_srcs(doc)
      continue if image_map.has?(raw_src)
      if decode_data_uri_image(raw_src) is Some(asset)
        image_map = image_map.set(raw_src, asset)
        if asset is Paint.ImgRaster(width: iw, height: ih, rgba_b64: _)
          image_dims = image_dims.set(raw_src, (iw, ih))
        end
      end
    end
  end
  if state.html.contains?("data:image/") or
    state.stylesheets.any?(fn(s) s.1.contains?("data:image/") end)
    for bg_u in Style.collect_bg_image_urls(styles)
      trimmed_bg = bg_u.trim
      continue if trimmed_bg.empty? or image_map.has?(trimmed_bg)
      if trimmed_bg.ascii_lowercase.starts_with?("data:image/")
        if decode_data_uri_image(trimmed_bg) is Some(asset)
          image_map = image_map.set(trimmed_bg, asset)
          if asset is Paint.ImgRaster(width: iw, height: ih, rgba_b64: _)
            image_dims = image_dims.set(trimmed_bg, (iw, ih))
          end
        end
      end
    end
  end
  (image_map, image_dims)
end

## Renders `state` with a pre-parsed `doc` and calibrated text metrics (HTML -> DOM -> CSS -> Style -> Layout -> Paint).
fn render_with_doc_metrics(state: TabState, doc: Dom.Document, text_scale: Layout.TextMetricScale) : PageView
  summary = Style.analyze_doc(doc)
  ptags = summary.present_tags
  pclasses = summary.present_classes
  pids = summary.present_ids
  pattrs = summary.present_attrs
  var author_sheets = []
  for (_, css_text) in state.stylesheets
    author_sheets = author_sheets.append(
      Css.parse_stylesheet_for_doc(css_text, state.viewport_w, ptags, pclasses, pids, pattrs)
    )
  end
  for inline_css in Dom.style_texts(doc)
    author_sheets = author_sheets.append(
      Css.parse_stylesheet_for_doc(inline_css, state.viewport_w, ptags, pclasses, pids, pattrs)
    )
  end
  styles = Style.compute_styles_with_summary(doc, summary, author_sheets)
  checked_set = state.checked_boxes.to_set
  (image_map, image_dims) = build_image_map_and_dims(state, doc, styles)
  open_set = state.open_details.to_set
  layout = Layout.compute_layout_with_metrics(
    doc,
    styles,
    state.viewport_w,
    state.viewport_h,
    decode_form_map(state.form_values),
    checked_set,
    open_set,
    image_dims,
    text_scale
  )
  clickable = if state.html.contains?("onclick") or not state.js_state.listeners.empty?
    Js.clickable_node_ids(doc, state.js_state)
  else
    Set.empty
  end
  dl = Paint.paint_with_scroll(
    doc,
    styles,
    layout,
    image_map,
    open_set,
    clickable,
    decode_scroll_map(state.container_scrolls),
    state.scroll_y
  )
  PageView(state: state, doc: doc, styles: styles, layout: layout, display_list: dl)
end

fn repaint_only(view: PageView, next_state: TabState) : PageView
  (image_map, _) = build_image_map_and_dims(next_state, view.doc, view.styles)
  open_set = next_state.open_details.to_set
  clickable = if next_state.html.contains?("onclick") or not next_state.js_state.listeners.empty?
    Js.clickable_node_ids(view.doc, next_state.js_state)
  else
    Set.empty
  end
  dl = Paint.paint_with_scroll(
    view.doc,
    view.styles,
    view.layout,
    image_map,
    open_set,
    clickable,
    decode_scroll_map(next_state.container_scrolls),
    next_state.scroll_y
  )
  PageView(
    state: next_state,
    doc: view.doc,
    styles: view.styles,
    layout: view.layout,
    display_list: dl
  )
end

## Attempts to scroll an `overflow: auto/scroll` box containing CSS coordinates `(x, y)` by `(dx, dy)`.
fn scroll_container_at(view: PageView, x: Float, y: Float, dx: Float, dy: Float) : (PageView, Bool)
  regs = view.display_list.scroll_regions
  return (view, false) if regs.empty?
  var idx = regs.size - 1
  while idx >= 0
    if regs.get(idx) is Some(sr)
      if x >= sr.x and x <= sr.x + sr.w and y >= sr.y and y <= sr.y + sr.h
        max_sx = max_f(sr.content_w - sr.w, 0.0)
        max_sy = max_f(sr.content_h - sr.h, 0.0)
        key_s = "#{sr.node_id}"
        (raw_sx, raw_sy) = view.state.container_scrolls.get(key_s) or (0.0, 0.0)
        cur_sx = clamp_f(raw_sx, 0.0, max_sx)
        cur_sy = clamp_f(raw_sy, 0.0, max_sy)
        nxt_sx = clamp_f(cur_sx + dx, 0.0, max_sx)
        nxt_sy = clamp_f(cur_sy + dy, 0.0, max_sy)
        if (nxt_sx - cur_sx).abs > 0.01 or (nxt_sy - cur_sy).abs > 0.01
          var st = view.state
          st.container_scrolls = st.container_scrolls.set(key_s, (nxt_sx, nxt_sy))
          return (repaint_only(view, st), true)
        end
      end
    end
    idx -= 1
  end
  (view, false)
end

## Updates `scroll_y` on `view` and cheaply re-paints only when `position: sticky` boxes exist.
fn repaint_for_scroll(view: PageView, scroll_y: Float) : PageView
  var st = view.state
  st.scroll_y = scroll_y
  if view.display_list.has_sticky?
    repaint_only(view, st)
  else
    var out = view
    out.state = st
    out
  end
end

## Returns the decoded SFNT font payloads extracted from `@font-face` rules on `state`.
fn loaded_fonts(state: TabState) : List(DecodedFont)
  var out = []
  for lf in state.loaded_fonts
    if Png.base64_to_bytes(lf.data_b64) is Some(bs)
      out = out.append(DecodedFont(family: lf.family, url: lf.url, data: bs))
    end
  end
  out
end

## Returns the active tab's `localStorage` key/value pairs.
fn local_storage(state: TabState) : Map(Text, Text)
  state.js_state.storage
end

## Renders `state` with a pre-parsed `doc` (HTML -> DOM -> CSS -> Style -> Layout -> Paint).
fn render_with_doc(state: TabState, doc: Dom.Document) : PageView
  render_with_doc_metrics(state, doc, Layout.default_text_metric_scale())
end

## Returns `state.mutated_doc` when JavaScript mutated the DOM, otherwise parses `state.html`.
fn doc_of_state(state: TabState) : Dom.Document
  case state.mutated_doc
    Some(d): d
    None: Html.parse(state.html)
  end
end

## Renders `state` purely (HTML -> DOM -> CSS -> Style -> Layout -> Paint) into a `PageView`.
fn render_state(state: TabState) : PageView
  render_with_doc(state, doc_of_state(state))
end

## Renders `state` purely with calibrated text metrics into a `PageView`.
fn render_state_with_metrics(state: TabState, text_scale: Layout.TextMetricScale) : PageView
  render_with_doc_metrics(state, doc_of_state(state), text_scale)
end

fn match_ci_bytes(bs: Bytes, at: Int, lower: Bytes) : Bool
  return false if at + lower.size > bs.size
  var k = 0
  while k < lower.size
    b = (bs.get(at + k) or 0).to_int
    low = if b >= 65 and b <= 90: b + 32 else: b
    return false if low != (lower.get(k) or 0).to_int
    k += 1
  end
  true
end

fn extract_title_fast(html: Text) : Text
  bs = html.bytes
  scan_end = if bs.size > 16384: 16384 else: bs.size
  open_pat = "<title".bytes
  close_pat = "</title".bytes
  var i = 0
  while i + open_pat.size < scan_end
    if (bs.get(i) or 0).to_int == 60 and match_ci_bytes(bs, i, open_pat)
      after_tag = (bs.get(i + open_pat.size) or 0).to_int
      if after_tag == 62 or after_tag == 32 or after_tag == 9 or after_tag == 10 or after_tag == 13
        var gt = i + open_pat.size
        while gt < scan_end and (bs.get(gt) or 0).to_int != 62
          gt += 1
        end
        return "" if gt >= scan_end
        content_start = gt + 1
        var j = content_start
        while j + close_pat.size < scan_end
          if (bs.get(j) or 0).to_int == 60 and match_ci_bytes(bs, j, close_pat)
            after_close = (bs.get(j + close_pat.size) or 0).to_int
            if after_close == 62 or
              after_close == 32 or
              after_close == 9 or
              after_close == 10 or
              after_close == 13
              raw_title = bs.slice(content_start, j).decode_utf8 or ""
              return Html.decode_entities(raw_title).words.join(" ")
            end
          end
          j += 1
        end
        return ""
      end
    end
    i += 1
  end
  ""
end

## Builds the default initial `TabState` pointing to `about:mobrowse` and renders it.
fn default_tab(viewport_w: Float, viewport_h: Float) : PageView
  st = TabState(
    url: "about:mobrowse",
    status: 200,
    content_type: "text/html",
    html: about_mobrowse_html(),
    stylesheets: [],
    images: [],
    broken_assets: [],
    network_stats: empty_network_stats(),
    cookies: Cookie.empty(),
    back_stack: [],
    forward_stack: [],
    form_values: {},
    checked_boxes: [],
    open_details: [],
    mutated_doc: None,
    js_state: Js.empty_state(),
    viewport_w: viewport_w,
    viewport_h: viewport_h,
    scroll_y: 0.0,
    loaded_fonts: [],
    container_scrolls: {}
  )
  render_state(st)
end

## Looks up header `name` case-insensitively in `headers`.
fn header_value(headers: List((Text, Text)), name: Text) : Option(Text)
  low = name.ascii_lowercase
  for (k, v) in headers
    return Some(v) if k.ascii_lowercase == low
  end
  None
end

fn render_non_html(url: Url.Url, content_type: Text, body_text: Text) : Text
  """
    <!doctype html>
    <html>
      <head><title>#{escape_html(Url.to_text(url))}</title></head>
      <body>
        <h2>#{escape_html(Url.to_text(url))}</h2>
        <p><em>Content-Type: #{escape_html(content_type)}</em></p>
        <pre>#{escape_html(body_text)}</pre>
      </body>
    </html>
    """
end

fn initial_checked_boxes(doc: Dom.Document) : List(Int)
  var out = []
  for n in doc.nodes
    case n.kind
      Dom.NodeElement(tag: "input", attrs: attrs):
        for (k, _) in attrs
          if k == "checked"
            out = out.append(n.id)
            break
          end
        end
      Dom.NodeElement(tag: _, attrs: _) | Dom.NodeDocument | Dom.NodeText(text: _) | Dom.NodeComment(
        text: _
      ): Unit
    end
  end
  out
end

fn find_descendant_box(tree: Layout.LayoutTree, doc: Dom.Document, node_id: Int) : Option(
  Layout.LayoutBox
)
  if Layout.box_for_node(tree, node_id) is Some(lb)
    return Some(lb)
  end
  if doc.nodes.get(node_id) is Some(n)
    for cid in n.children
      if find_descendant_box(tree, doc, cid) is Some(cb)
        return Some(cb)
      end
    end
  end
  None
end

## Resolves a `#fragment` anchor id (or `<a name="...">`) to its vertical document `y` coordinate in `view.layout`.
fn find_anchor_y(view: PageView, raw_fragment: Text) : Option(Float)
  stripped = if raw_fragment.starts_with?("#")
    raw_fragment.bytes.slice(1, raw_fragment.bytes.size).decode_utf8 or ""
  else
    raw_fragment
  end
  frag = (Api.percent_decode(stripped, false) or stripped).trim
  return None if frag.empty?
  var target_nid = None
  for n in view.doc.nodes
    if Dom.id_attr(view.doc, n.id) == Some(frag)
      target_nid = Some(n.id)
      break
    end
    if Dom.tag_of(view.doc, n.id) == Some("a") and Dom.attr(view.doc, n.id, "name") == Some(frag)
      target_nid = Some(n.id)
      break
    end
  end
  case target_nid
    Some(nid):
      case find_descendant_box(view.layout, view.doc, nid)
        Some(lb): Some(lb.border_box.y)
        None:
          var cur = case view.doc.nodes.get(nid)
            Some(dn): dn.parent
            None: None
          end
          while cur is Some(pid)
            if Layout.box_for_node(view.layout, pid) is Some(plb)
              return Some(plb.border_box.y)
            end
            cur = case view.doc.nodes.get(pid)
              Some(dn): dn.parent
              None: None
            end
          end
          None
      end
    None: if frag.ascii_lowercase == "top": Some(0.0) else: None
  end
end

fn apply_js_result(st0: TabState, res: Js.JsResult) : TabState
  var st = st0
  st.js_state = res.state
  st.form_values = res.form_values
  st.checked_boxes = res.checked_boxes
  if res.doc_mutated?
    st.mutated_doc = Some(res.doc)
    st.html = Dom.to_html(res.doc)
  end
  st
end

fn http_status_text(code: Int) : Text
  case code
    200: "OK"
    201: "Created"
    202: "Accepted"
    204: "No Content"
    301: "Moved Permanently"
    302: "Found"
    303: "See Other"
    304: "Not Modified"
    400: "Bad Request"
    401: "Unauthorized"
    403: "Forbidden"
    404: "Not Found"
    422: "Unprocessable Entity"
    500: "Internal Server Error"
    _: ""
  end
end

fn execute_session_fetch(
  network: Network,
  base_url_str: Text,
  jar: Cookie.CookieJar,
  cfg: Net.FetchConfig,
  req: Js.JsFetchReq
) : Result(Js.JsFetchResp, Text)
  target = case Url.parse(base_url_str)
    Ok(base): try Url.resolve(base, req.url)
    Error(_): try Url.parse(req.url)
  end
  if target.scheme != "http" and target.scheme != "https"
    return Error("fetch blocked non-HTTP scheme: #{target.scheme}")
  end
  var body_opt = None
  var extra_hdrs = []
  var req_ct = "text/plain; charset=utf-8"
  for (k, v) in req.headers
    if k.trim.ascii_lowercase == "content-type"
      req_ct = v
    else
      extra_hdrs = extra_hdrs.append((k, v))
    end
  end
  if req.body is Some(btxt)
    body_opt = Some((btxt.bytes, req_ct))
  end
  var fcfg = cfg
  fcfg.max_decompressed_bytes = 65536
  ref_opt = if base_url_str.starts_with?("http"): Some(base_url_str) else: None
  (resp, _, _) = try Net.fetch_with_crc_table(
    network,
    jar,
    req.method,
    target,
    body_opt,
    ref_opt,
    extra_hdrs,
    fcfg,
    None
  )
  Ok(
    Js.JsFetchResp(
      status: resp.status,
      status_text: http_status_text(resp.status),
      url: Url.to_text(resp.final_url),
      headers: resp.headers,
      body: Url.lossy_utf8(resp.body)
    )
  )
end

## Resolves any queued JS `fetch()` calls over `network` and resumes microtasks and timers.
fn drain_session_fetches(
  network: Network,
  base_url_str: Text,
  jar: Cookie.CookieJar,
  cfg: Net.FetchConfig,
  js_cfg: Js.JsConfig,
  r0: Js.JsResult
) : Js.JsResult
  return r0 if r0.pending_fetches.empty? or r0.navigate_to is Some(_)
  var cur = r0
  var mutated? = r0.doc_mutated?
  var prevented? = r0.default_prevented?
  var err_acc = r0.error
  var fetch_cnt = r0.pending_fetches.size
  var round = 0
  while round < 4 and not cur.pending_fetches.empty? and cur.navigate_to is None
    var settled = []
    for pf in cur.pending_fetches
      outcome = execute_session_fetch(network, base_url_str, jar, cfg, pf.req)
      settled = settled.append((pf.promise_id, outcome))
    end
    nxt = Js.resume_fetches(
      cur.doc,
      base_url_str,
      cur.state,
      cur.form_values,
      cur.checked_boxes,
      settled,
      fetch_cnt,
      js_cfg
    )
    fetch_cnt += nxt.pending_fetches.size
    mutated? = mutated? or nxt.doc_mutated?
    prevented? = prevented? or nxt.default_prevented?
    if err_acc is None
      err_acc = nxt.error
    end
    cur = nxt
    round += 1
  end
  Js.JsResult(
    value: r0.value,
    doc: cur.doc,
    doc_mutated?: mutated?,
    state: cur.state,
    form_values: cur.form_values,
    checked_boxes: cur.checked_boxes,
    default_prevented?: prevented?,
    navigate_to: cur.navigate_to,
    pending_fetches: cur.pending_fetches,
    error: err_acc
  )
end

fn assemble_doc_scripts(doc: Dom.Document, ext_map: Map(Text, Text)) : List(Text)
  var out = []
  for entry in Dom.script_entries(doc)
    if entry.inline_code is Some(code)
      out = out.append(code)
    else if entry.src is Some(raw_src)
      if ext_map.get(raw_src.trim) is Some(code)
        out = out.append(code)
      end
    end
  end
  out
end

fn same_origin_url?(cur_url_str: Text, target: Url.Url) : Bool
  return false if cur_url_str.empty?
  case Url.parse(cur_url_str)
    Error(_): false
    Ok(cur): cur.scheme == target.scheme and cur.host == target.host and cur.port == target.port
  end
end

fn run_initial_js_live(
  network: Network,
  doc: Dom.Document,
  page_html: Text,
  url_str: Text,
  jar: Cookie.CookieJar,
  init_chk: List(Int),
  ext_scripts: Map(Text, Text),
  initial_storage: Map(Text, Text),
  cfg: Net.FetchConfig
) : (Dom.Document, Text, Option(Dom.Document), Js.JsState, Map(Text, Text), List(Int))
  scripts = assemble_doc_scripts(doc, ext_scripts)
  if scripts.empty? and not Js.has_page_scripts?(page_html)
    var st0 = Js.empty_state()
    st0.storage = initial_storage
    return (doc, page_html, None, st0, {}, init_chk)
  end
  js_cfg = if page_html.byte_count > 49152: Js.viewer_config() else: Js.default_config()
  r0 = Js.run_scripts_with_fetch_and_storage(
    doc,
    url_str,
    scripts,
    {},
    init_chk,
    true,
    initial_storage,
    js_cfg
  )
  res = drain_session_fetches(network, url_str, jar, cfg, js_cfg, r0)
  if res.doc_mutated?
    (res.doc, Dom.to_html(res.doc), Some(res.doc), res.state, res.form_values, res.checked_boxes)
  else
    (doc, page_html, None, res.state, res.form_values, res.checked_boxes)
  end
end

fn run_initial_js_for_doc(
  doc: Dom.Document,
  page_html: Text,
  url_str: Text,
  init_chk: List(Int),
  initial_storage: Map(Text, Text)
) : (Dom.Document, Text, Option(Dom.Document), Js.JsState, Map(Text, Text), List(Int))
  if not Js.has_page_scripts?(page_html)
    var st0 = Js.empty_state()
    st0.storage = initial_storage
    return (doc, page_html, None, st0, {}, init_chk)
  end
  js_cfg = if page_html.byte_count > 49152: Js.viewer_config() else: Js.default_config()
  res = Js.run_page_scripts_with_storage(doc, url_str, {}, init_chk, initial_storage, js_cfg)
  if res.doc_mutated?
    (res.doc, Dom.to_html(res.doc), Some(res.doc), res.state, res.form_values, res.checked_boxes)
  else
    (doc, page_html, None, res.state, res.form_values, res.checked_boxes)
  end
end

fn load_url_with_storage(
  network: Network,
  base_state: TabState,
  target_url: Url.Url,
  method: Text,
  body_opt: Option((Bytes, Text)),
  push_history?: Bool,
  cfg: Net.FetchConfig,
  opt_storage: Option(Map(Text, Text))
) : Result(PageView, Text)
  var next_back = base_state.back_stack
  var next_fwd = base_state.forward_stack
  if push_history? and not base_state.url.empty?
    parsed_title = extract_title_fast(base_state.html)
    cur_title = if parsed_title.empty?: base_state.url else: parsed_title
    next_back = next_back.append(HistoryEntry(url: base_state.url, title: cur_title))
    next_fwd = []
  end

  if target_url.scheme == "about"
    html = if target_url.host == "showcase"
      about_showcase_html(target_url.query)
    else if target_url.host == "blank"
      "<html><head><title>Blank</title></head><body></body></html>"
    else
      about_mobrowse_html()
    end
    doc0 = Html.parse(html)
    url_txt = Url.to_text(target_url)
    init_chk0 = initial_checked_boxes(doc0)
    about_st = opt_storage or {}
    (doc, html2, mut_doc, js_st, fv, chk) = run_initial_js_for_doc(
      doc0,
      html,
      url_txt,
      init_chk0,
      about_st
    )
    st = TabState(
      url: url_txt,
      status: 200,
      content_type: "text/html",
      html: html2,
      stylesheets: [],
      images: [],
      broken_assets: [],
      network_stats: empty_network_stats(),
      cookies: base_state.cookies,
      back_stack: next_back,
      forward_stack: next_fwd,
      form_values: fv,
      checked_boxes: chk,
      open_details: Dom.initial_open_details(doc),
      mutated_doc: mut_doc,
      js_state: js_st,
      viewport_w: base_state.viewport_w,
      viewport_h: base_state.viewport_h,
      scroll_y: 0.0,
      loaded_fonts: [],
      container_scrolls: {}
    )
    view0 = render_with_doc(st, doc)
    if not target_url.fragment.empty?
      if find_anchor_y(view0, target_url.fragment) is Some(ay)
        return Ok(repaint_for_scroll(view0, ay))
      end
    end
    return Ok(view0)
  end

  ref_opt = if base_state.url.starts_with?("http"): Some(base_state.url) else: None
  (resp, jar1, crc_tbl) = try Net.fetch_with_crc_table(
    network,
    base_state.cookies,
    method,
    target_url,
    body_opt,
    ref_opt,
    [],
    cfg,
    None
  )
  ct = (header_value(resp.headers, "Content-Type") or "text/html").ascii_lowercase
  raw_text = Url.lossy_utf8(resp.body)
  is_html = ct.contains?("html") or
    ct.contains?("xhtml") or
    ct.contains?("xml") or
    raw_text.trim_start.starts_with?("<")
  page_html = if is_html
    Html.trim_to_parse_window(raw_text, 262144)
  else
    render_non_html(resp.final_url, ct, raw_text)
  end
  doc = Html.parse(page_html)
  hrefs = Dom.stylesheet_hrefs(doc)
  (sheets, broken_css, jar2, crc_tbl2) = Net.fetch_stylesheets_with_crc_table(
    network,
    jar1,
    resp.final_url,
    hrefs,
    cfg,
    crc_tbl
  )
  (img_pairs, broken_imgs, jar3, crc_tbl3) = if is_html and cfg.max_images > 0
    var all_img_srcs = Dom.image_srcs(doc)
    has_css_url? = page_html.contains?("url(") or sheets.any?(fn(p) p.1.contains?("url(") end)
    if has_css_url?
      css_sum = Style.analyze_doc(doc)
      var bg_sheets = []
      for (_, css_text) in sheets
        bg_sheets = bg_sheets.append(
          Css.parse_stylesheet_for_doc(
            css_text,
            base_state.viewport_w,
            css_sum.present_tags,
            css_sum.present_classes,
            css_sum.present_ids,
            css_sum.present_attrs
          )
        )
      end
      for inline_css in Dom.style_texts(doc)
        bg_sheets = bg_sheets.append(
          Css.parse_stylesheet_for_doc(
            inline_css,
            base_state.viewport_w,
            css_sum.present_tags,
            css_sum.present_classes,
            css_sum.present_ids,
            css_sum.present_attrs
          )
        )
      end
      bg_styles = Style.compute_styles_with_summary(doc, css_sum, bg_sheets)
      for bg_u in Style.collect_bg_image_urls(bg_styles)
        if not all_img_srcs.contains?(bg_u)
          all_img_srcs = all_img_srcs.append(bg_u)
        end
      end
    end
    Net.fetch_images_with_crc_table(network, jar2, resp.final_url, all_img_srcs, cfg, crc_tbl2)
  else
    ([], [], jar2, crc_tbl2)
  end
  (fonts_loaded, jar4_fonts, crc_tbl4) = if is_html
    fetch_page_fonts(network, jar3, resp.final_url, sheets, doc, cfg, crc_tbl3)
  else
    ([], jar3, crc_tbl3)
  end
  ext_srcs = if is_html: Dom.script_entries(doc).filter_map(fn(e) e.src end) else: []
  (ext_scripts, jar4, _) = if is_html and not ext_srcs.empty?
    Net.fetch_scripts_with_crc_table(network, jar4_fonts, resp.final_url, ext_srcs, cfg, crc_tbl4)
  else
    ({}, jar4_fonts, crc_tbl4)
  end
  cached_imgs = img_pairs.map(fn(kv) CachedImage(src: kv.0, asset: kv.1) end)
  all_broken = broken_css.concat(broken_imgs)
  stats = NetworkStats(
    wire_bytes: resp.wire_bytes,
    decoded_bytes: resp.body.size,
    content_encoding: resp.content_encoding,
    stylesheet_count: sheets.size,
    image_count: cached_imgs.size,
    cache_hits: 0
  )
  var final_u = resp.final_url
  if final_u.fragment.empty? and not target_url.fragment.empty?
    final_u.fragment = target_url.fragment
  end
  final_url_txt = Url.to_text(final_u)
  seed_storage = case opt_storage
    Some(s): if same_origin_url?(Url.to_text(target_url), final_u): s else: {}
    None: if same_origin_url?(base_state.url, final_u): base_state.js_state.storage else: {}
  end
  init_chk = initial_checked_boxes(doc)
  (doc_js, page_html_js, mut_doc, js_st, fv, chk) = if is_html
    run_initial_js_live(
      network,
      doc,
      page_html,
      final_url_txt,
      jar4,
      init_chk,
      ext_scripts,
      seed_storage,
      cfg
    )
  else
    var empty_js = Js.empty_state()
    empty_js.storage = seed_storage
    (doc, page_html, None, empty_js, {}, init_chk)
  end
  st = TabState(
    url: final_url_txt,
    status: resp.status,
    content_type: ct,
    html: page_html_js,
    stylesheets: sheets,
    images: cached_imgs,
    broken_assets: all_broken,
    network_stats: stats,
    cookies: jar4,
    back_stack: next_back,
    forward_stack: next_fwd,
    form_values: fv,
    checked_boxes: chk,
    open_details: Dom.initial_open_details(doc_js),
    mutated_doc: mut_doc,
    js_state: js_st,
    viewport_w: base_state.viewport_w,
    viewport_h: base_state.viewport_h,
    scroll_y: 0.0,
    loaded_fonts: fonts_loaded,
    container_scrolls: {}
  )
  view0 = render_with_doc(st, doc_js)
  if not final_u.fragment.empty?
    if find_anchor_y(view0, final_u.fragment) is Some(ay)
      return Ok(repaint_for_scroll(view0, ay))
    end
  end
  Ok(view0)
end

fn load_url(
  network: Network,
  base_state: TabState,
  target_url: Url.Url,
  method: Text,
  body_opt: Option((Bytes, Text)),
  push_history?: Bool,
  cfg: Net.FetchConfig
) : Result(PageView, Text)
  load_url_with_storage(network, base_state, target_url, method, body_opt, push_history?, cfg, None)
end

fn same_doc_except_fragment?(cur_url_str: Text, target: Url.Url) : Bool
  return false if cur_url_str.empty? or target.fragment.empty?
  case Url.parse(cur_url_str)
    Error(_): false
    Ok(cur): cur.scheme == target.scheme and
      cur.host == target.host and
      cur.port == target.port and
      cur.path == target.path and
      cur.query == target.query
  end
end

## Navigates `state` to `raw_url` with custom `cfg` and pre-seeded `localStorage`.
fn navigate_with_storage(
  network: Network,
  state: TabState,
  raw_url: Text,
  cfg: Net.FetchConfig,
  initial_storage: Map(Text, Text)
) : Result(PageView, Text)
  trimmed = raw_url.trim
  return Error("empty URL") if trimmed.empty?
  target = if trimmed.starts_with?("http://") or
    trimmed.starts_with?("https://") or
    trimmed.starts_with?("about:")
    try Url.parse(trimmed)
  else if state.url.starts_with?("http://") or state.url.starts_with?("https://")
    if trimmed.starts_with?("/") or
      trimmed.starts_with?("?") or
      trimmed.starts_with?("#") or
      trimmed.starts_with?("./") or
      trimmed.starts_with?("../")
      base = try Url.parse(state.url)
      try Url.resolve(base, trimmed)
    else if trimmed.contains?(".")
      try Url.parse("https://#{trimmed}")
    else
      base = try Url.parse(state.url)
      try Url.resolve(base, trimmed)
    end
  else
    try Url.parse("https://#{trimmed}")
  end
  if not state.html.empty? and same_doc_except_fragment?(state.url, target)
    doc = doc_of_state(state)
    target_txt = Url.to_text(target)
    var next_st = state
    if target_txt != state.url
      parsed_title = extract_title_fast(state.html)
      cur_title = if parsed_title.empty?: state.url else: parsed_title
      next_st.back_stack = state.back_stack.append(HistoryEntry(url: state.url, title: cur_title))
      next_st.forward_stack = []
      next_st.url = target_txt
    end
    next_st.js_state.storage = initial_storage
    sy = if not target.fragment.empty?
      find_anchor_y(render_with_doc(next_st, doc), target.fragment) or 0.0
    else
      0.0
    end
    next_st.scroll_y = sy
    return Ok(render_with_doc(next_st, doc))
  end
  load_url_with_storage(network, state, target, "GET", None, true, cfg, Some(initial_storage))
end

## Navigates `state` to `raw_url` using custom `Net.FetchConfig` `cfg`.
fn navigate_with_config(network: Network, state: TabState, raw_url: Text, cfg: Net.FetchConfig) : Result(
  PageView,
  Text
)
  navigate_with_storage(network, state, raw_url, cfg, {})
end

## Navigates `state` to `raw_url` (pushing `state.url` onto `back_stack`).
fn navigate(network: Network, state: TabState, raw_url: Text) : Result(PageView, Text)
  navigate_with_config(network, state, raw_url, Net.default_config())
end

## Navigates back in history using custom `Net.FetchConfig` `cfg`.
fn back_with_config(network: Network, state: TabState, cfg: Net.FetchConfig) : Result(
  PageView,
  Text
)
  return Ok(render_state(state)) if state.back_stack.empty?
  entry = case state.back_stack.last
    Some(e): e
    None: return Ok(render_state(state))
  end
  parsed_title = extract_title_fast(state.html)
  cur_title = if parsed_title.empty?: state.url else: parsed_title
  trimmed_state = TabState(
    url: state.url,
    status: state.status,
    content_type: state.content_type,
    html: state.html,
    stylesheets: state.stylesheets,
    images: state.images,
    broken_assets: state.broken_assets,
    network_stats: state.network_stats,
    cookies: state.cookies,
    back_stack: state.back_stack.take(state.back_stack.size - 1),
    forward_stack: state.forward_stack.append(HistoryEntry(url: state.url, title: cur_title)),
    form_values: state.form_values,
    checked_boxes: state.checked_boxes,
    open_details: state.open_details,
    mutated_doc: state.mutated_doc,
    js_state: state.js_state,
    viewport_w: state.viewport_w,
    viewport_h: state.viewport_h,
    scroll_y: 0.0,
    loaded_fonts: state.loaded_fonts,
    container_scrolls: {}
  )
  target = try Url.parse(entry.url)
  load_url(network, trimmed_state, target, "GET", None, false, cfg)
end

## Navigates back in history, returning `state` unchanged if `back_stack` is empty.
fn back(network: Network, state: TabState) : Result(PageView, Text)
  back_with_config(network, state, Net.default_config())
end

## Navigates forward in history using custom `Net.FetchConfig` `cfg`.
fn forward_with_config(network: Network, state: TabState, cfg: Net.FetchConfig) : Result(
  PageView,
  Text
)
  return Ok(render_state(state)) if state.forward_stack.empty?
  entry = case state.forward_stack.last
    Some(e): e
    None: return Ok(render_state(state))
  end
  parsed_title = extract_title_fast(state.html)
  cur_title = if parsed_title.empty?: state.url else: parsed_title
  trimmed_state = TabState(
    url: state.url,
    status: state.status,
    content_type: state.content_type,
    html: state.html,
    stylesheets: state.stylesheets,
    images: state.images,
    broken_assets: state.broken_assets,
    network_stats: state.network_stats,
    cookies: state.cookies,
    back_stack: state.back_stack.append(HistoryEntry(url: state.url, title: cur_title)),
    forward_stack: state.forward_stack.take(state.forward_stack.size - 1),
    form_values: state.form_values,
    checked_boxes: state.checked_boxes,
    open_details: state.open_details,
    mutated_doc: state.mutated_doc,
    js_state: state.js_state,
    viewport_w: state.viewport_w,
    viewport_h: state.viewport_h,
    scroll_y: 0.0,
    loaded_fonts: state.loaded_fonts,
    container_scrolls: {}
  )
  target = try Url.parse(entry.url)
  load_url(network, trimmed_state, target, "GET", None, false, cfg)
end

## Navigates forward in history, returning `state` unchanged if `forward_stack` is empty.
fn forward(network: Network, state: TabState) : Result(PageView, Text)
  forward_with_config(network, state, Net.default_config())
end

## Reloads the current `state.url` using custom `Net.FetchConfig` `cfg`.
fn reload_with_config(network: Network, state: TabState, cfg: Net.FetchConfig) : Result(
  PageView,
  Text
)
  target = try Url.parse(state.url)
  load_url_with_storage(
    network,
    state,
    target,
    "GET",
    None,
    false,
    cfg,
    Some(state.js_state.storage)
  )
end

## Reloads the current `state.url`.
fn reload(network: Network, state: TabState) : Result(PageView, Text)
  reload_with_config(network, state, Net.default_config())
end

## Resizes viewport dimensions and re-runs media queries + layout + paint without re-fetching.
fn resize(state: TabState, viewport_w: Float, viewport_h: Float) : PageView
  var upd = state
  upd.viewport_w = viewport_w
  upd.viewport_h = viewport_h
  render_state(upd)
end

## Evaluates JavaScript `code` against `view`'s live DOM and `js_state`, returning the re-rendered `PageView`.
fn eval_js(view: PageView, code: Text) : (PageView, Js.JsResult)
  res = Js.eval(
    view.doc,
    view.state.url,
    view.state.js_state,
    view.state.form_values,
    view.state.checked_boxes,
    code,
    Js.default_config()
  )
  next_st = apply_js_result(view.state, res)
  next_doc = if res.doc_mutated?: res.doc else: view.doc
  (render_with_doc(next_st, next_doc), res)
end

## Evaluates JavaScript `code` and follows `window.location` navigation if triggered, with capability-sandboxed `fetch()`.
fn eval_js_with_nav(network: Network, view: PageView, code: Text, cfg: Net.FetchConfig) : Result(
  (PageView, Js.JsResult),
  Text
)
  r0 = Js.eval_with_fetch(
    view.doc,
    view.state.url,
    view.state.js_state,
    view.state.form_values,
    view.state.checked_boxes,
    code,
    true,
    Js.default_config()
  )
  res = drain_session_fetches(
    network,
    view.state.url,
    view.state.cookies,
    cfg,
    Js.default_config(),
    r0
  )
  next_st = apply_js_result(view.state, res)
  next_doc = if res.doc_mutated?: res.doc else: view.doc
  next_view = render_with_doc(next_st, next_doc)
  case res.navigate_to
    Some(nav_u):
      nv = try navigate_with_config(network, next_view.state, nav_u, cfg)
      Ok((nv, res))
    None: Ok((next_view, res))
  end
end

## Updates an input/textarea control's value (firing `input` and `change` JS events) and re-renders.
fn set_input_value(view: PageView, node_id: Int, value: Text) : PageView
  var st = view.state
  st.form_values = st.form_values.set("#{node_id}", value)
  var cur_doc = view.doc
  if Js.has_event_handler?(cur_doc, st.js_state, node_id, "input")
    r_inp = Js.dispatch_event(
      cur_doc,
      st.url,
      st.js_state,
      st.form_values,
      st.checked_boxes,
      node_id,
      "input",
      Js.default_config()
    )
    st = apply_js_result(st, r_inp)
    if r_inp.doc_mutated?
      cur_doc = r_inp.doc
    end
  end
  if Js.has_event_handler?(cur_doc, st.js_state, node_id, "change")
    r_chg = Js.dispatch_event(
      cur_doc,
      st.url,
      st.js_state,
      st.form_values,
      st.checked_boxes,
      node_id,
      "change",
      Js.default_config()
    )
    st = apply_js_result(st, r_chg)
    if r_chg.doc_mutated?
      cur_doc = r_chg.doc
    end
  end
  render_with_doc(st, cur_doc)
end

## Toggles a checkbox control's checked state and re-renders the `PageView`.
fn toggle_checkbox(view: PageView, node_id: Int) : PageView
  var st = view.state
  if st.checked_boxes.contains?(node_id)
    st.checked_boxes = st.checked_boxes.filter(fn(id) id != node_id end)
  else
    st.checked_boxes = st.checked_boxes.append(node_id)
  end
  render_with_doc(st, view.doc)
end

## Toggles a `<details>` element's open state and re-renders the `PageView`.
fn toggle_details(view: PageView, details_node_id: Int) : PageView
  var st = view.state
  if st.open_details.contains?(details_node_id)
    st.open_details = st.open_details.filter(fn(id) id != details_node_id end)
  else
    st.open_details = st.open_details.append(details_node_id)
  end
  render_with_doc(st, view.doc)
end

fn enclosing_form_node(doc: Dom.Document, start_id: Int) : Option(Int)
  var cur = Some(start_id)
  var guard = 0
  while cur is Some(cid) and guard <= doc.nodes.size
    return Some(cid) if Dom.tag_of(doc, cid) == Some("form")
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    guard += 1
  end
  None
end

## Collects fields for `form_node_id` and submits over `network` using `cfg` (dispatching JS `"submit"` first).
fn submit_form_with_config(
  network: Network,
  view: PageView,
  form_node_id: Int,
  submit_name: Option(Text),
  submit_value: Option(Text),
  cfg: Net.FetchConfig
) : Result(PageView, Text)
  var cur_view = view
  if Js.has_event_handler?(cur_view.doc, cur_view.state.js_state, form_node_id, "submit")
    r0 = Js.dispatch_event_with_detail(
      cur_view.doc,
      cur_view.state.url,
      cur_view.state.js_state,
      cur_view.state.form_values,
      cur_view.state.checked_boxes,
      form_node_id,
      "submit",
      {},
      true,
      Js.default_config()
    )
    jres = drain_session_fetches(
      network,
      cur_view.state.url,
      cur_view.state.cookies,
      cfg,
      Js.default_config(),
      r0
    )
    st_js = apply_js_result(cur_view.state, jres)
    if jres.navigate_to is Some(nav_u)
      return navigate_with_config(network, st_js, nav_u, cfg)
    end
    next_doc = if jres.doc_mutated?: jres.doc else: cur_view.doc
    cur_view = render_with_doc(st_js, next_doc)
    if jres.default_prevented?
      return Ok(cur_view)
    end
  end
  form = try Dom.forms(cur_view.doc).find(fn(f) f.form_id == form_node_id end).or_fail(
    "form node #{form_node_id} not found"
  )
  var pairs = []
  checked_set = cur_view.state.checked_boxes.to_set
  for ctrl in form.controls
    continue if ctrl.disabled? or ctrl.name.empty?
    if ctrl.input_type == "submit" or ctrl.input_type == "button" or ctrl.input_type == "reset"
      continue
    else if ctrl.input_type == "checkbox" or ctrl.input_type == "radio"
      if checked_set.has?(ctrl.node_id)
        pairs = pairs.append((ctrl.name, ctrl.value))
      end
    else
      val = cur_view.state.form_values.get("#{ctrl.node_id}") or ctrl.value
      pairs = pairs.append((ctrl.name, val))
    end
  end
  if submit_name is Some(sn)
    if not sn.empty?
      pairs = pairs.append((sn, submit_value or ""))
    end
  end

  base = try Url.parse(cur_view.state.url)
  action_href = if form.action.empty?: cur_view.state.url else: form.action
  target0 = try Url.resolve(base, action_href)
  encoded = Url.encode_form(pairs)
  if form.method == "POST"
    load_url(
      network,
      cur_view.state,
      target0,
      "POST",
      Some((encoded.bytes, "application/x-www-form-urlencoded")),
      true,
      cfg
    )
  else
    var target = target0
    target.query = if encoded.empty?
      target0.query
    else if target0.query.empty?
      encoded
    else
      "#{target0.query}&#{encoded}"
    end
    load_url(network, cur_view.state, target, "GET", None, true, cfg)
  end
end

## Collects fields for `form_node_id` and submits via GET or POST over `network`.
fn submit_form(
  network: Network,
  view: PageView,
  form_node_id: Int,
  submit_name: Option(Text),
  submit_value: Option(Text)
) : Result(PageView, Text)
  submit_form_with_config(
    network,
    view,
    form_node_id,
    submit_name,
    submit_value,
    Net.default_config()
  )
end

## Hit-tests `(x, y)` on `view.display_list` and performs navigation, checkbox toggle, or form submit using `cfg`.
fn click_at_with_config(network: Network, view: PageView, x: Float, y: Float, cfg: Net.FetchConfig) : Result(
  (PageView, Text),
  Text
)
  case Paint.hit_test(view.display_list, x, y)
    None: Ok((view, "none"))
    Some(hr):
      var cur_view = view
      var prevented? = false
      has_js? = hr.kind is Paint.HitButton(name: _, value: _) or
        Js.has_click_handler?(view.doc, view.state.js_state, hr.node_id)
      if has_js?
        r0 = Js.dispatch_event_with_detail(
          cur_view.doc,
          cur_view.state.url,
          cur_view.state.js_state,
          cur_view.state.form_values,
          cur_view.state.checked_boxes,
          hr.node_id,
          "click",
          {},
          true,
          Js.default_config()
        )
        jres = drain_session_fetches(
          network,
          cur_view.state.url,
          cur_view.state.cookies,
          cfg,
          Js.default_config(),
          r0
        )
        st_js = apply_js_result(cur_view.state, jres)
        if jres.navigate_to is Some(nav_u)
          nv = try navigate_with_config(network, st_js, nav_u, cfg)
          return Ok((nv, "navigated"))
        end
        next_doc = if jres.doc_mutated?: jres.doc else: cur_view.doc
        cur_view = render_with_doc(st_js, next_doc)
        prevented? = jres.default_prevented?
      end
      if hr.kind is Paint.HitButton(name: _, value: _)
        return Ok((cur_view, if prevented?: "script_handled" else: "clicked"))
      end
      if prevented?
        return Ok((cur_view, "script_handled"))
      end
      case hr.kind
        Paint.HitLink(href: href):
          next_view = try navigate_with_config(network, cur_view.state, href, cfg)
          Ok((next_view, "navigated"))
        Paint.HitCheckbox(name: _, value: _, checked?: _):
          next_view = toggle_checkbox(cur_view, hr.node_id)
          Ok((next_view, "toggled"))
        Paint.HitToggleDetails(details_node_id: det_id, open?: _):
          next_view = toggle_details(cur_view, det_id)
          Ok((next_view, "toggled_details"))
        Paint.HitInput(name: _, input_type: _, value: _, placeholder: _):
          var st_f = cur_view.state
          var js_f = st_f.js_state
          js_f.focused_node_id = Some(hr.node_id)
          st_f.js_state = js_f
          var v_f = cur_view
          v_f.state = st_f
          Ok((v_f, "focus_input:#{hr.node_id}"))
        Paint.HitButton(name: _, value: _): Ok((cur_view, "clicked"))
        Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
          sn = if sname.empty?: None else: Some(sname)
          sv = if sname.empty?: None else: Some(sval)
          next_view = try submit_form_with_config(network, cur_view, fid, sn, sv, cfg)
          Ok((next_view, "submitted"))
      end
  end
end

## Builds a numbered interactive `AgentSnapshot` (`[1] link ...`, `[2] input ...`, etc.) for agent navigation.
fn agent_snapshot(view: PageView) : AgentSnapshot
  base_res = Url.parse(view.state.url)
  var raw_refs = []
  var idx_by_nid = {}
  for hr in view.display_list.hit_regions
    case idx_by_nid.get(hr.node_id)
      Some(existing_i):
        if raw_refs.get(existing_i) is Some(prev)
          var upd = prev
          if not hr.label.trim.empty? and not prev.label.contains?(hr.label.trim)
            upd.label = if prev.label.empty?: hr.label.trim else: "#{prev.label} #{hr.label.trim}"
          end
          raw_refs = raw_refs.set(existing_i, upd) or stop "snap set"
        end
      None:
        pos = raw_refs.size
        idx_by_nid = idx_by_nid.set(hr.node_id, pos)
        entry = case hr.kind
          Paint.HitLink(href: raw_h):
            resolved = case base_res
              Ok(base):
                case Url.resolve(base, raw_h)
                  Ok(u): Url.to_text(u)
                  Error(_): raw_h
                end
              Error(_): raw_h
            end
            AgentRef(
              ref_id: pos + 1,
              role: "link",
              label: hr.label.trim,
              node_id: hr.node_id,
              x: hr.x,
              y: hr.y,
              w: hr.w,
              h: hr.h,
              href: Some(resolved),
              input_type: None,
              name: None,
              value: None,
              checked?: false,
              form_node_id: None
            )
          Paint.HitInput(name: n, input_type: it, value: v, placeholder: ph):
            lbl = if not ph.empty?: ph else if not n.empty?: n else: it
            role_n = if it == "select" or it == "textarea": it else: "input"
            AgentRef(
              ref_id: pos + 1,
              role: role_n,
              label: lbl,
              node_id: hr.node_id,
              x: hr.x,
              y: hr.y,
              w: hr.w,
              h: hr.h,
              href: None,
              input_type: Some(it),
              name: if n.empty?: None else: Some(n),
              value: Some(v),
              checked?: false,
              form_node_id: None
            )
          Paint.HitCheckbox(name: n, value: v, checked?: ch):
            lbl = if not n.empty?: n else: hr.label.trim
            AgentRef(
              ref_id: pos + 1,
              role: "checkbox",
              label: lbl,
              node_id: hr.node_id,
              x: hr.x,
              y: hr.y,
              w: hr.w,
              h: hr.h,
              href: None,
              input_type: Some("checkbox"),
              name: if n.empty?: None else: Some(n),
              value: Some(v),
              checked?: ch,
              form_node_id: None
            )
          Paint.HitToggleDetails(details_node_id: _, open?: op): AgentRef(
            ref_id: pos + 1,
            role: "summary",
            label: hr.label.trim,
            node_id: hr.node_id,
            x: hr.x,
            y: hr.y,
            w: hr.w,
            h: hr.h,
            href: None,
            input_type: None,
            name: None,
            value: None,
            checked?: op,
            form_node_id: None
          )
          Paint.HitButton(name: n, value: v): AgentRef(
            ref_id: pos + 1,
            role: "button",
            label: hr.label.trim,
            node_id: hr.node_id,
            x: hr.x,
            y: hr.y,
            w: hr.w,
            h: hr.h,
            href: None,
            input_type: Some("button"),
            name: if n.empty?: None else: Some(n),
            value: if v.empty?: None else: Some(v),
            checked?: false,
            form_node_id: None
          )
          Paint.HitSubmit(form_node_id: fid, name: n, value: v): AgentRef(
            ref_id: pos + 1,
            role: "button",
            label: hr.label.trim,
            node_id: hr.node_id,
            x: hr.x,
            y: hr.y,
            w: hr.w,
            h: hr.h,
            href: None,
            input_type: Some("submit"),
            name: if n.empty?: None else: Some(n),
            value: Some(v),
            checked?: false,
            form_node_id: Some(fid)
          )
        end
        raw_refs = raw_refs.append(entry)
    end
  end
  AgentSnapshot(
    url: view.state.url,
    title: view.doc.title,
    status: view.state.status,
    viewport_w: view.layout.viewport_w,
    viewport_h: view.layout.viewport_h,
    content_height: view.layout.content_height,
    refs: raw_refs,
    text: Paint.to_plain_text_with_details(view.doc, view.styles, view.state.open_details.to_set)
  )
end

## Formats `snap` into a concise human/LLM-readable snapshot with numbered `[ref]` controls and rendered text.
fn format_agent_snapshot(snap: AgentSnapshot) : Text
  var lines = [
    "URL: #{snap.url} [#{snap.status}]",
    "Title: #{snap.title}",
    "Viewport: #{snap.viewport_w.round}x#{snap.viewport_h.round} (content: #{snap.content_height
      .round}px)",
    "",
    "Refs:"
  ]
  if snap.refs.empty?
    lines = lines.append("  (none)")
  else
    for r in snap.refs
      desc = if r.role == "link"
        "[#{r.ref_id}] link \"#{r.label}\" -> #{r.href or ""}"
      else if r.role == "checkbox"
        mark = if r.checked?: "x" else: " "
        "[#{r.ref_id}] checkbox [#{mark}] \"#{r.label}\""
      else if r.role == "summary"
        mark = if r.checked?: "open" else: "closed"
        "[#{r.ref_id}] summary [#{mark}] \"#{r.label}\""
      else if r.role == "button"
        "[#{r.ref_id}] button \"#{r.label}\""
      else
        val_s = r.value or ""
        "[#{r.ref_id}] #{r.role} \"#{r.label}\" (#{r.input_type or "text"}, value=\"#{val_s}\")"
      end
      lines = lines.append("  #{desc}")
    end
  end
  lines = lines.append("").append("Text:").append(snap.text)
  lines.join("\n")
end

## Hit-tests `(x, y)` on `view.display_list` and performs navigation, checkbox toggle, or form submit.
fn click_at(network: Network, view: PageView, x: Float, y: Float) : Result((PageView, Text), Text)
  click_at_with_config(network, view, x, y, Net.default_config())
end

## Dispatches a `keydown` event on the currently focused node (or `<body>`), submitting an enclosing form on unprevented `Enter`.
fn press_key_with_config(network: Network, view: PageView, key: Text, cfg: Net.FetchConfig) : Result(
  (PageView, Text),
  Text
)
  target_nid = case view.state.js_state.focused_node_id
    Some(nid): nid
    None: (Dom.find_by_tag(view.doc, "body").first) or view.doc.root
  end
  r0 = Js.dispatch_event_with_detail(
    view.doc,
    view.state.url,
    view.state.js_state,
    view.state.form_values,
    view.state.checked_boxes,
    target_nid,
    "keydown",
    {"key": Js.JsStr(val: key), "code": Js.JsStr(val: key)},
    true,
    Js.default_config()
  )
  jres = drain_session_fetches(
    network,
    view.state.url,
    view.state.cookies,
    cfg,
    Js.default_config(),
    r0
  )
  st_js = apply_js_result(view.state, jres)
  if jres.navigate_to is Some(nav_u)
    nv = try navigate_with_config(network, st_js, nav_u, cfg)
    return Ok((nv, "navigated"))
  end
  next_doc = if jres.doc_mutated?: jres.doc else: view.doc
  cur_view = render_with_doc(st_js, next_doc)
  return Ok((cur_view, "script_handled")) if jres.default_prevented?
  if key == "Enter"
    if enclosing_form_node(cur_view.doc, target_nid) is Some(fid)
      nv = try submit_form_with_config(network, cur_view, fid, None, None, cfg)
      return Ok((nv, "submitted"))
    end
  end
  Ok((cur_view, "key_pressed"))
end

## Dispatches `keydown` using `Net.default_config()`.
fn press_key(network: Network, view: PageView, key: Text) : Result((PageView, Text), Text)
  press_key_with_config(network, view, key, Net.default_config())
end

## Rasterizes `view.display_list` to an encoded PNG byte buffer using `cfg`.
fn to_png(view: PageView, cfg: Raster.RasterConfig) : Bytes
  Raster.to_png(view.display_list, cfg)
end

## Rasterizes `view.display_list` to PNG bytes using `Raster.default_config()`.
fn to_png_default(view: PageView) : Bytes
  Raster.to_png(view.display_list, Raster.default_config())
end

test "session renders about:mobrowse, submits showcase form, and supports back/forward/resize"
  net = Network.fake({})
  v0 = default_tab(1100.0, 800.0)
  assert v0.doc.title == "MoBrowse — Start"
  assert not v0.display_list.hit_regions.empty?

  v1 = navigate(net, v0.state, "about:showcase")
  assert v1 is Ok(showcase)
  assert showcase.doc.title == "MoBrowse — Showcase"
  assert showcase.state.back_stack.size == 1

  # Fill input and submit form on about:showcase
  forms = Dom.forms(showcase.doc)
  form = forms.first or stop "form"
  inp = form.controls.find(fn(c) c.name == "query" end) or stop "query input"
  edited = set_input_value(showcase, inp.node_id, "pure mo")
  submitted = submit_form(net, edited, form.form_id, Some("go"), Some("1"))
  assert submitted is Ok(after_sub)
  assert Paint.to_plain_text(after_sub.doc, after_sub.styles).contains?("pure mo")

  # Resize to mobile viewport and check back navigation
  mobile = resize(after_sub.state, 390.0, 844.0)
  assert mobile.display_list.width == 390.0
  backed = back(net, mobile.state)
  assert backed is Ok(v_back)
  assert v_back.state.url == "about:showcase"

  # Agent snapshot emits numbered interactive refs and formats cleanly
  snap = agent_snapshot(showcase)
  assert not snap.refs.empty?
  assert snap.refs.any?(fn(r) r.role == "link" and r.label == "Back to Start" end)
  assert snap.refs.any?(fn(r) r.role == "button" and r.label == "Submit Form" end)
  fmt = format_agent_snapshot(snap)
  assert fmt.contains?("[1]") and fmt.contains?("Submit Form")

  # Fragment anchor resolution & same-document hash navigation (0 HTTP calls)
  hash_net = Network.fake_scripted([
    (
      "GET",
      "/doc",
      [
        Network.Respond(
          response: Http.reply(
            200,
            "<html><body><div style=\"height: 300px;\">Top</div><h2 id=\"sec\">Section</h2></body></html>"
          )
        )
      ]
    )
  ])
  assert navigate(hash_net, v0.state, "http://example.org/doc#sec") is Ok(hv1)
  assert hv1.state.scroll_y >= 290.0
  # Jumping to another section on the same page succeeds with zero network responses queued!
  assert navigate(hash_net, hv1.state, "#sec") is Ok(hv2)
  assert hv2.state.scroll_y >= 290.0
end

test "session supports details toggle, summary snapshot refs, select options, and css background-image data URIs"
  px_png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAHElEQVR4nGOw2PvjP9/Sl/9x0Qz4JEE0w7AwAQDfXrDhGVYEAwAAAABJRU5ErkJggg=="
  html = """
    <html>
      <head>
        <style>
          .hero { background-image: linear-gradient(90deg, #111827, #0284c7); background-image: url('#{px_png}'); width: 120px; height: 40px; }
        </style>
      </head>
      <body>
        <div class="hero">Banner</div>
        <select name="lang"><option value="en">English</option><option value="mo" selected>Mo</option></select>
        <details>
          <summary>More Info</summary>
          <p>Secret detail text</p>
        </details>
      </body>
    </html>
    """
  net = Network.fake_scripted([("GET", "/p", [Network.Respond(response: Http.reply(200, html))])])
  assert navigate(net, default_tab(800.0, 600.0).state, "http://example.org/p") is Ok(v)
  assert not Paint.to_plain_text_with_details(v.doc, v.styles, v.state.open_details.to_set)
    .contains?("Secret detail text")
  assert v.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _)
  end)

  snap0 = agent_snapshot(v)
  sum_ref = snap0.refs.find(fn(r) r.role == "summary" end) or stop "summary ref"
  assert not sum_ref.checked?
  assert format_agent_snapshot(snap0).contains?("summary [closed] \"More Info\"")
  sel_ref = snap0.refs.find(fn(r) r.role == "select" end) or stop "select ref"
  assert sel_ref.value == Some("Mo")
  v_en = set_input_value(v, sel_ref.node_id, "en")
  snap_en = agent_snapshot(v_en)
  assert (snap_en.refs.find(fn(r) r.role == "select" end) or stop "en select").value ==
    Some("English")

  assert click_at(net, v, sum_ref.x + 8.0, sum_ref.y + 6.0) is Ok((v_open, "toggled_details"))
  assert Paint.to_plain_text_with_details(
    v_open.doc,
    v_open.styles,
    v_open.state.open_details.to_set
  ).contains?("Secret detail text")
  snap1 = agent_snapshot(v_open)
  assert format_agent_snapshot(snap1).contains?("summary [open] \"More Info\"")

  # about:showcase JS widget (+1 / Reset / Toggle Note) + eval_js
  assert navigate(net, default_tab(900.0, 600.0).state, "about:showcase") is Ok(sc0)
  sc_snap0 = agent_snapshot(sc0)
  inc_ref = sc_snap0.refs.find(fn(r) r.role == "button" and r.label == "+1" end) or stop "inc ref"
  assert click_at(net, sc0, inc_ref.x + 4.0, inc_ref.y + 4.0) is Ok((sc1, "clicked"))
  assert Paint.to_plain_text(sc1.doc, sc1.styles).contains?("Count: 1")
  assert sc1.state.js_state.console_logs == ["count=1"]
  tog_ref = sc_snap0.refs.find(fn(r) r.role == "button" and r.label == "Toggle Note" end) or
    stop "tog ref"
  assert not Paint.to_plain_text(sc1.doc, sc1.styles).contains?("JavaScript DOM toggle active!")
  assert click_at(net, sc1, tog_ref.x + 4.0, tog_ref.y + 4.0) is Ok((sc2, "clicked"))
  assert Paint.to_plain_text(sc2.doc, sc2.styles).contains?("JavaScript DOM toggle active!")
  (sc3, eval_res) = eval_js(sc2, "document.getElementById('js-count').textContent;")
  assert eval_res.error is None and eval_res.value == Js.JsStr(val: "1")
  _ = sc3
end

test "session v0.7: external script src, fetch(), submit preventDefault, press_key, and to_png"
  ext_js = "window.__extLoaded = true; document.getElementById('ext-out').textContent = 'ext-ok';"
  page_html = """
    <html><head><title>v0.7 Session</title><script src="/app.js"></script></head><body>
      <p id="ext-out">init</p>
      <p id="api-out"></p>
      <form id="f" action="/after" method="GET">
        <input id="q" name="q" value="alpha"/>
        <button id="sub" type="submit">Go</button>
      </form>
      <script>
        document.getElementById('f').addEventListener('submit', function(e) {
          e.preventDefault();
          fetch('/data.json').then(function(r) { return r.json(); }).then(function(d) {
            document.getElementById('api-out').textContent = 'fetched:' + d.ok;
          });
        });
      </script>
    </body></html>
    """
  net = Network.fake_scripted([
    ("GET", "/v07", [Network.Respond(response: Http.reply(200, page_html))]),
    (
      "GET",
      "/app.js",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/javascript")],
            body: ext_js.bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/data.json",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/json")],
            body: "{\"ok\":\"yes\"}".bytes
          )
        )
      ]
    )
  ])
  assert navigate(net, default_tab(800.0, 600.0).state, "http://example.org/v07") is Ok(v1)
  assert Paint.to_plain_text(v1.doc, v1.styles).contains?("ext-ok")
  snap = agent_snapshot(v1)
  q_ref = snap.refs.find(fn(r) r.role == "input" end) or stop "q_ref"
  assert click_at(net, v1, q_ref.x + 4.0, q_ref.y + 4.0) is Ok((v2, _))
  assert press_key(net, v2, "Enter") is Ok((v3, "submitted"))
  assert Paint.to_plain_text(v3.doc, v3.styles).contains?("fetched:yes")
  assert v3.state.url == "http://example.org/v07"

  png_bs = to_png_default(v3)
  assert Png.decode_png(png_bs, 2000000, 1280) is Ok(dec)
  assert dec.width == 800
end

test "session v0.9: woff_to_sfnt, @font-face fetch, container scroll, sticky scroll, and navigate_with_storage"
  # 1. SFNT pass-through & invalid rejection
  raw_sfnt = Bytes.from_hex("000100000001001000000000") or stop "raw sfnt"
  assert woff_to_sfnt(raw_sfnt) == Some(raw_sfnt)
  assert woff_to_sfnt("wOF2000000000000".bytes) is None

  # 2. Construct valid WOFF 1.0 with 2 tables: raw `head` (5 bytes) + zlib-compressed `name` (64 bytes -> 12 bytes)
  t_head = "abcde".bytes
  t_name = "A".repeat(64).bytes
  z_name = Bytes.from_hex("789c7374a40c0000107e1041") or stop "z_name"
  # WOFF offsets: 44-byte hdr + 2 * 20-byte dirs = 84
  head_off = 84
  name_off = 89
  woff_bytes = Bytes.join([
    "wOFF".bytes,
    be_u32_bytes(0x00010000),
    be_u32_bytes(name_off + z_name.size),
    be_u16_bytes(2),
    be_u16_bytes(0),
    be_u32_bytes(12 + 32 + 8 + 64),
    be_u16_bytes(1),
    be_u16_bytes(0),
    be_u32_bytes(0),
    be_u32_bytes(0),
    be_u32_bytes(0),
    be_u32_bytes(0),
    be_u32_bytes(0),
    # Table 0: head (uncompressed)
    "head".bytes,
    be_u32_bytes(head_off),
    be_u32_bytes(t_head.size),
    be_u32_bytes(t_head.size),
    be_u32_bytes(0x11223344),
    # Table 1: name (zlib-compressed)
    "name".bytes,
    be_u32_bytes(name_off),
    be_u32_bytes(z_name.size),
    be_u32_bytes(t_name.size),
    be_u32_bytes(0x55667788),
    t_head,
    z_name
  ])
  sfnt = woff_to_sfnt(woff_bytes) or stop "woff_to_sfnt failed"
  assert read_u32_be(sfnt, 0) == Some(0x00010000)
  assert read_u16_be(sfnt, 4) == Some(2)
  # Padded table offsets: SFNT dir = 12 + 32 = 44; t0 padded to 8 => t1 at 52
  assert sfnt.slice(44, 49) == t_head
  assert sfnt.slice(52, 52 + 64) == t_name

  # 3. Fetch page with @font-face WOFF + overflow scroll + sticky + localStorage seed
  font_html = """
    <html>
      <head>
        <style>
          @font-face { font-family: "CustomMo"; src: url("/fonts/custom.woff") format("woff"); }
          body { margin: 0; font-family: "CustomMo", sans-serif; }
          .hdr { position: sticky; top: 0px; height: 24px; }
          .box { overflow: auto; width: 200px; height: 80px; }
          .tall { height: 240px; }
        </style>
      </head>
      <body>
        <div class="hdr">StickyHdr</div>
        <div class="box"><div class="tall"><a href="#end">BottomLink</a></div></div>
        <div id="ls-out"></div>
        <div style="height: 600px;">Spacer</div>
        <script>
          document.getElementById("ls-out").textContent = localStorage.getItem("k1") || "none";
          localStorage.setItem("k2", "saved");
        </script>
      </body>
    </html>
    """
  net = Network.fake_scripted([
    ("GET", "/v09", [Network.Respond(response: Http.reply(200, font_html))]),
    (
      "GET",
      "/fonts/custom.woff",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "font/woff")],
            body: woff_bytes
          )
        )
      ]
    )
  ])
  seed = {"k1": "hello"}
  assert navigate_with_storage(
    net,
    default_tab(800.0, 400.0).state,
    "http://v09.test/v09",
    Net.default_config(),
    seed
  ) is
    Ok(v0)
  assert loaded_fonts(v0.state).size == 1
  assert (loaded_fonts(v0.state).first or DecodedFont(family: "", url: "", data: Bytes.empty))
    .family ==
    "CustomMo"
  assert (loaded_fonts(v0.state).first or DecodedFont(family: "", url: "", data: Bytes.empty)).data ==
    sfnt
  assert Paint.to_plain_text(v0.doc, v0.styles).contains?("hello")
  assert local_storage(v0.state).get("k1") == Some("hello")
  assert local_storage(v0.state).get("k2") == Some("saved")
  assert not v0.display_list.scroll_regions.empty?
  assert v0.display_list.has_sticky?

  # Scroll inside overflow container at (50, 50)
  (v1, moved?) = scroll_container_at(v0, 50.0, 50.0, 0.0, 40.0)
  assert moved?
  sr0 = v0.display_list.scroll_regions.first or stop "sr0"
  assert v1.state.container_scrolls.get("#{sr0.node_id}") == Some((0.0, 40.0))

  # Sticky scroll repaint shifts sticky header down
  v2 = repaint_for_scroll(v1, 100.0)
  assert (v2.state.scroll_y - 100.0).abs < 0.01
end
