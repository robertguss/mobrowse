## MoBrowse: A pure-Mo web browser engine, headless/agent browser, live canvas viewer,
## and zero-socket Arvo E2E test driver.
module Mobrowse
expose version, render_html, to_svg, to_png, render_text, query_text
use Mobrowse.Cookie
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Js
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
use Mobrowse.Selector
use Mobrowse.Session

## MoBrowse engine version string.
version = "0.8.0"

## Renders raw HTML and CSS into a full `Session.PageView` without network access.
fn render_html(html: Text, css: Text, viewport_w: Float, viewport_h: Float) : Session.PageView
  sheets = if css.trim.empty?: [] else: [("inline.css", css)]
  doc = Html.parse(html)
  st = Session.TabState(
    url: "about:blank",
    status: 200,
    content_type: "text/html",
    html: html,
    stylesheets: sheets,
    images: [],
    broken_assets: [],
    network_stats: Session.empty_network_stats(),
    cookies: Cookie.empty(),
    back_stack: [],
    forward_stack: [],
    form_values: {},
    checked_boxes: [],
    open_details: Dom.initial_open_details(doc),
    mutated_doc: None,
    js_state: Js.empty_state(),
    viewport_w: viewport_w,
    viewport_h: viewport_h,
    scroll_y: 0.0,
    loaded_fonts: [],
    container_scrolls: {}
  )
  Session.render_with_doc(st, doc)
end

## Renders HTML + CSS to a standalone SVG string.
fn to_svg(html: Text, css: Text, viewport_w: Float, viewport_h: Float) : Text
  view = render_html(html, css, viewport_w, viewport_h)
  Paint.to_svg(view.display_list)
end

fn round_i(v: Float) : Int
  case v.round.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

## Renders HTML + CSS to an encoded PNG screenshot byte buffer via MoBrowse's pure-Mo software rasterizer.
fn to_png(html: Text, css: Text, viewport_w: Float, viewport_h: Float) : Bytes
  view = render_html(html, css, viewport_w, viewport_h)
  wi = round_i(viewport_w)
  hi = round_i(viewport_h)
  w = if wi < 1: 1 else if wi > 1280: 1280 else: wi
  h = if hi < 1: 1 else if hi > 1200: 1200 else: hi
  rcfg = Raster.RasterConfig(
    max_width: w,
    max_height: h,
    scale: 1.0,
    full_page?: false,
    background_rgba: 4294967295
  )
  Raster.to_png(view.display_list, rcfg)
end

## Renders HTML + CSS to clean readable plain text respecting `display: none`.
fn render_text(html: Text, css: Text) : Text
  view = render_html(html, css, 1280.0, 800.0)
  Paint.to_plain_text(view.doc, view.styles)
end

## Queries `html` with a CSS selector and returns `inner_text` for each matching element.
fn query_text(html: Text, selector: Text) : List(Text)
  doc = Html.parse(html)
  Selector.query_selector_all(doc, selector).map(fn(nid) Dom.inner_text(doc, nid) end)
end

test "top-level render_html produces SVG, plain text, and CSS selector results"
  html = """
    <html>
      <head><title>Hi</title></head>
      <body>
        <h1>Hello MoBrowse</h1>
        <p class="lead">Rendered from pure Mo.</p>
        <p class="hidden">Should stay hidden</p>
      </body>
    </html>
    """
  css = ".hidden { display: none; } .lead { color: #0b57d0; }"
  assert render_text(html, css) == "Hello MoBrowse\nRendered from pure Mo."
  assert to_svg(html, css, 800.0, 600.0).contains?("Hello MoBrowse")
  assert Png.decode_png(to_png(html, css, 240.0, 120.0), 2000000, 1280) is Ok(png_dec)
  assert png_dec.width == 240 and png_dec.height == 120
  assert query_text(html, "p.lead") == ["Rendered from pure Mo."]
end
