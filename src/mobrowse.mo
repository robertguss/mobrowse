## MoBrowse: A pure-Mo web browser engine, headless/agent browser, live canvas viewer,
## and zero-socket Arvo E2E test driver.
module Mobrowse
expose version, render_html, to_svg, render_text, query_text
use Mobrowse.Cookie
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Js
use Mobrowse.Paint
use Mobrowse.Selector
use Mobrowse.Session

## MoBrowse engine version string.
version = "0.6.0"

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
    scroll_y: 0.0
  )
  Session.render_with_doc(st, doc)
end

## Renders HTML + CSS to a standalone SVG string.
fn to_svg(html: Text, css: Text, viewport_w: Float, viewport_h: Float) : Text
  view = render_html(html, css, viewport_w, viewport_h)
  Paint.to_svg(view.display_list)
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
  assert query_text(html, "p.lead") == ["Rendered from pure Mo."]
end
