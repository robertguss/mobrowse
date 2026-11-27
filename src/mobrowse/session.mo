## Serializable browser tab state, rendering pipeline, built-in `about:` pages, and navigation.
module Mobrowse.Session
expose HistoryEntry(..),
TabState(..),
PageView(..),
default_tab,
render_state,
render_with_doc,
about_mobrowse_html,
about_showcase_html,
navigate,
navigate_with_config,
submit_form,
submit_form_with_config,
click_at,
click_at_with_config,
set_input_value,
toggle_checkbox,
back,
back_with_config,
forward,
forward_with_config,
reload,
reload_with_config,
resize,
header_value
use Api
use Mobrowse.Cookie
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Layout
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Style
use Mobrowse.Url

## Back/forward history record.
struct HistoryEntry
  url: Text
  title: Text
end

## Complete serializable state of one browser tab.
struct TabState
  url: Text
  status: Int
  content_type: Text
  html: Text
  stylesheets: List((Text, Text))
  broken_assets: List(Text)
  cookies: Cookie.CookieJar
  back_stack: List(HistoryEntry)
  forward_stack: List(HistoryEntry)
  form_values: Map(Text, Text)
  checked_boxes: List(Int)
  viewport_w: Float
  viewport_h: Float
  scroll_y: Float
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
          .hero { background-color: #0f172a; color: #f8fafc; padding: 24px; border-radius: 10px; margin-bottom: 20px; }
          .hero h1 { margin: 0 0 8px 0; color: #38bdf8; font-size: 28px; }
          .hero p { margin: 0; color: #cbd5e1; }
          .grid { display: flex; gap: 16px; margin-bottom: 20px; }
          .card { flex-grow: 1; background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 16px; }
          .card h2 { margin: 0 0 8px 0; font-size: 18px; color: #0f172a; }
          .card p { margin: 0 0 10px 0; color: #475569; font-size: 14px; }
          .links { background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 18px; }
          .links h2 { margin: 0 0 10px 0; font-size: 18px; }
          .links li { margin: 6px 0; }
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
            <h1>MoBrowse v0.2</h1>
            <p>A web browser engine built from scratch in pure Mo — zero Chromium, zero FFI, capability-sandboxed.</p>
          </div>
          <div class="grid">
            <div class="card">
              <h2>Pure-Mo Stack</h2>
              <p>HTTP/1.1 + TLS + gzip/deflate, cookie jar, HTML5 parser, @layer/var()/calc() CSS cascade, Grid + Flexbox + Table + z-index layout, and Display List.</p>
              <a href="about:showcase">Open Layout &amp; Form Showcase</a>
            </div>
            <div class="card">
              <h2>Canvas Isolation</h2>
              <p>This viewer paints only MoBrowse's computed PaintCmd display list — untrusted site HTML never touches your browser DOM.</p>
              <a href="https://example.com">Visit example.com</a>
            </div>
          </div>
          <div class="links">
            <h2>Quick Destinations</h2>
            <ul>
              <li><a href="about:showcase">about:showcase</a> — Interactive Flexbox, Table, Responsive Media Query, and Form Demo</li>
              <li><a href="https://example.com">https://example.com</a> — Classic IANA Example Domain over TLS</li>
              <li><a href="https://news.ycombinator.com">https://news.ycombinator.com</a> — Live Hacker News front page</li>
              <li><a href="https://info.cern.ch">https://info.cern.ch</a> — The first website in the world</li>
            </ul>
          </div>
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
          .topbar { display: flex; justify-content: space-between; align-items: center; background-color: #1e293b; color: #ffffff; padding: 14px 18px; border-radius: 8px; margin-bottom: 18px; }
          .topbar a { color: #7dd3fc; }
          .cards { display: flex; gap: 14px; margin-bottom: 18px; }
          .card { flex-grow: 1; background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 14px; }
          .card h3 { margin: 0 0 6px 0; color: #0369a1; }
          .panel { background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 16px; margin-bottom: 18px; }
          .notice { background-color: #dcfce7; border: 1px solid #16a34a; border-radius: 8px; padding: 14px; margin-bottom: 18px; color: #14532d; }
          table { width: 100%; margin-top: 8px; }
          th { background-color: #e2e8f0; text-align: left; padding: 6px 8px; }
          td { border-bottom: 1px solid #e2e8f0; padding: 6px 8px; }
          .field { margin-bottom: 10px; }
          label { font-weight: bold; display: block; margin-bottom: 4px; }
          button { background-color: #0284c7; color: #ffffff; border: 1px solid #0369a1; }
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
              <h3>Capabilities</h3>
              <p>Strict Network allowlists and isolated pure-Mo execution.</p>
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
                <label><input type="checkbox" name="fast" value="yes" checked> Fast pure-Mo layout</label>
              </div>
              <button type="submit" name="go" value="1">Submit Form</button>
            </form>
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

## Renders `state` with a pre-parsed `doc` (HTML -> DOM -> CSS -> Style -> Layout -> Paint).
fn render_with_doc(state: TabState, doc: Dom.Document) : PageView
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
  layout = Layout.compute_layout_with_forms(
    doc,
    styles,
    state.viewport_w,
    state.viewport_h,
    decode_form_map(state.form_values),
    checked_set
  )
  dl = Paint.paint(doc, styles, layout)
  PageView(state: state, doc: doc, styles: styles, layout: layout, display_list: dl)
end

## Renders `state` purely (HTML -> DOM -> CSS -> Style -> Layout -> Paint) into a `PageView`.
fn render_state(state: TabState) : PageView
  render_with_doc(state, Html.parse(state.html))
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
    broken_assets: [],
    cookies: Cookie.empty(),
    back_stack: [],
    forward_stack: [],
    form_values: {},
    checked_boxes: [],
    viewport_w: viewport_w,
    viewport_h: viewport_h,
    scroll_y: 0.0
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

fn load_url(
  network: Network,
  base_state: TabState,
  target_url: Url.Url,
  method: Text,
  body_opt: Option((Bytes, Text)),
  push_history?: Bool,
  cfg: Net.FetchConfig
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
    doc = Html.parse(html)
    st = TabState(
      url: Url.to_text(target_url),
      status: 200,
      content_type: "text/html",
      html: html,
      stylesheets: [],
      broken_assets: [],
      cookies: base_state.cookies,
      back_stack: next_back,
      forward_stack: next_fwd,
      form_values: {},
      checked_boxes: initial_checked_boxes(doc),
      viewport_w: base_state.viewport_w,
      viewport_h: base_state.viewport_h,
      scroll_y: 0.0
    )
    return Ok(render_with_doc(st, doc))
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
  page_html = if is_html: raw_text else: render_non_html(resp.final_url, ct, raw_text)
  doc = Html.parse(page_html)
  hrefs = Dom.stylesheet_hrefs(doc)
  (sheets, broken, jar2, _) = Net.fetch_stylesheets_with_crc_table(
    network,
    jar1,
    resp.final_url,
    hrefs,
    cfg,
    crc_tbl
  )
  st = TabState(
    url: Url.to_text(resp.final_url),
    status: resp.status,
    content_type: ct,
    html: page_html,
    stylesheets: sheets,
    broken_assets: broken,
    cookies: jar2,
    back_stack: next_back,
    forward_stack: next_fwd,
    form_values: {},
    checked_boxes: initial_checked_boxes(doc),
    viewport_w: base_state.viewport_w,
    viewport_h: base_state.viewport_h,
    scroll_y: 0.0
  )
  Ok(render_with_doc(st, doc))
end

## Navigates `state` to `raw_url` using custom `Net.FetchConfig` `cfg`.
fn navigate_with_config(network: Network, state: TabState, raw_url: Text, cfg: Net.FetchConfig) : Result(
  PageView,
  Text
)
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
  load_url(network, state, target, "GET", None, true, cfg)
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
    broken_assets: state.broken_assets,
    cookies: state.cookies,
    back_stack: state.back_stack.take(state.back_stack.size - 1),
    forward_stack: state.forward_stack.append(HistoryEntry(url: state.url, title: cur_title)),
    form_values: state.form_values,
    checked_boxes: state.checked_boxes,
    viewport_w: state.viewport_w,
    viewport_h: state.viewport_h,
    scroll_y: 0.0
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
    broken_assets: state.broken_assets,
    cookies: state.cookies,
    back_stack: state.back_stack.append(HistoryEntry(url: state.url, title: cur_title)),
    forward_stack: state.forward_stack.take(state.forward_stack.size - 1),
    form_values: state.form_values,
    checked_boxes: state.checked_boxes,
    viewport_w: state.viewport_w,
    viewport_h: state.viewport_h,
    scroll_y: 0.0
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
  load_url(network, state, target, "GET", None, false, cfg)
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

## Updates an input/textarea control's value and re-renders the `PageView`.
fn set_input_value(view: PageView, node_id: Int, value: Text) : PageView
  var st = view.state
  st.form_values = st.form_values.set("#{node_id}", value)
  render_state(st)
end

## Toggles a checkbox control's checked state and re-renders the `PageView`.
fn toggle_checkbox(view: PageView, node_id: Int) : PageView
  var st = view.state
  if st.checked_boxes.contains?(node_id)
    st.checked_boxes = st.checked_boxes.filter(fn(id) id != node_id end)
  else
    st.checked_boxes = st.checked_boxes.append(node_id)
  end
  render_state(st)
end

## Collects fields for `form_node_id` and submits over `network` using `cfg`.
fn submit_form_with_config(
  network: Network,
  view: PageView,
  form_node_id: Int,
  submit_name: Option(Text),
  submit_value: Option(Text),
  cfg: Net.FetchConfig
) : Result(PageView, Text)
  form = try Dom.forms(view.doc).find(fn(f) f.form_id == form_node_id end).or_fail(
    "form node #{form_node_id} not found"
  )
  var pairs = []
  checked_set = view.state.checked_boxes.to_set
  for ctrl in form.controls
    continue if ctrl.disabled? or ctrl.name.empty?
    if ctrl.input_type == "submit" or ctrl.input_type == "button" or ctrl.input_type == "reset"
      continue
    else if ctrl.input_type == "checkbox" or ctrl.input_type == "radio"
      if checked_set.has?(ctrl.node_id)
        pairs = pairs.append((ctrl.name, ctrl.value))
      end
    else
      val = view.state.form_values.get("#{ctrl.node_id}") or ctrl.value
      pairs = pairs.append((ctrl.name, val))
    end
  end
  if submit_name is Some(sn)
    if not sn.empty?
      pairs = pairs.append((sn, submit_value or ""))
    end
  end

  base = try Url.parse(view.state.url)
  action_href = if form.action.empty?: view.state.url else: form.action
  target0 = try Url.resolve(base, action_href)
  encoded = Url.encode_form(pairs)
  if form.method == "POST"
    load_url(
      network,
      view.state,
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
    load_url(network, view.state, target, "GET", None, true, cfg)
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
      case hr.kind
        Paint.HitLink(href: href):
          next_view = try navigate_with_config(network, view.state, href, cfg)
          Ok((next_view, "navigated"))
        Paint.HitCheckbox(name: _, value: _, checked?: _):
          next_view = toggle_checkbox(view, hr.node_id)
          Ok((next_view, "toggled"))
        Paint.HitInput(name: _, input_type: _, value: _, placeholder: _): Ok((
          view,
          "focus_input:#{hr.node_id}"
        ))
        Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
          sn = if sname.empty?: None else: Some(sname)
          sv = if sname.empty?: None else: Some(sval)
          next_view = try submit_form_with_config(network, view, fid, sn, sv, cfg)
          Ok((next_view, "submitted"))
      end
  end
end

## Hit-tests `(x, y)` on `view.display_list` and performs navigation, checkbox toggle, or form submit.
fn click_at(network: Network, view: PageView, x: Float, y: Float) : Result((PageView, Text), Text)
  click_at_with_config(network, view, x, y, Net.default_config())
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
end
