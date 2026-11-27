## Zero-socket end-to-end browser test driver for Arvo and `Api` apps via `ApiTest.App`.
module Mobrowse.Arvo
expose InertiaPage(..),
MultipartFile(..),
ArvoBrowser(..),
new,
with_viewport,
with_csrf,
with_inertia,
without_inertia,
visit,
post_form,
post_json,
post_multipart,
patch_form,
patch_json,
delete,
delete_json,
follow_inertia_location,
fill,
check,
submit,
click_link,
click_button,
click_at,
status,
header,
url,
path,
title,
cookie,
text,
broken_assets,
query,
query_all,
text_of,
visible?,
box_of,
overflowing_nodes,
has_horizontal_overflow?,
boxes_overlap?,
overlapping_siblings,
assert_no_overlap,
assert_no_overlapping_siblings,
snapshot,
snapshot_text,
diff_display_lists,
inertia_page,
to_svg
use Api
use Json
use Mobrowse.Cookie
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Layout
use Mobrowse.Paint
use Mobrowse.Selector
use Mobrowse.Session
use Mobrowse.Url

## Decoded Inertia v2 page object extracted from either XHR JSON or real DOM `#app[data-page]`.
struct InertiaPage
  component: Text
  props: Map(Text, Json)
  url: Text
  version: Text
end

## File upload entry passed to `Arvo.post_multipart`.
struct MultipartFile
  field_name: Text
  filename: Text
  content_type: Text
  bytes: Bytes
end

## Stateful in-memory browser session driving an `ApiTest.App` with zero sockets.
struct ArvoBrowser
  view: Session.PageView
  inertia_version: Option(Text)
  csrf_enabled?: Bool
  origin: Text
  last_status: Int
  last_headers: List((Text, Text))
  last_raw_body: Bytes
  history_log: List((Text, Int))
end

## Creates an `ArvoBrowser` with a `1280x800` desktop viewport and empty cookie jar.
fn new() : ArvoBrowser
  ArvoBrowser(
    view: Session.default_tab(1280.0, 800.0),
    inertia_version: None,
    csrf_enabled?: true,
    origin: "http://localhost",
    last_status: 200,
    last_headers: [],
    last_raw_body: "".bytes,
    history_log: []
  )
end

## Resizes the browser viewport (e.g. `390.0, 844.0` for mobile responsive checks) and re-renders.
fn with_viewport(b: ArvoBrowser, w: Float, h: Float) : ArvoBrowser
  var out = b
  out.view = Session.resize(b.view.state, w, h)
  out
end

## Controls whether unsafe requests automatically inject the `X-XSRF-TOKEN` header from cookies.
fn with_csrf(b: ArvoBrowser, enabled?: Bool) : ArvoBrowser
  var out = b
  out.csrf_enabled? = enabled?
  out
end

## Enables Inertia XHR mode (`X-Inertia: true` and `X-Inertia-Version: version`).
fn with_inertia(b: ArvoBrowser, version: Text) : ArvoBrowser
  var out = b
  out.inertia_version = Some(version)
  out
end

## Disables Inertia XHR mode, returning to standard full-HTML document navigation.
fn without_inertia(b: ArvoBrowser) : ArvoBrowser
  var out = b
  out.inertia_version = None
  out
end

fn redirect_status?(code: Int) : Bool
  code == 301 or code == 302 or code == 303 or code == 307 or code == 308
end

fn build_api_request(
  b: ArvoBrowser,
  jar: Cookie.CookieJar,
  method: Text,
  target_url: Url.Url,
  body_opt: Option((Bytes, Text)),
  include_inertia?: Bool,
  inject_csrf?: Bool
) : Api.Request
  var req = Api.request(method, Url.path_and_query(target_url)).with_header("Host", target_url.host)
  if Cookie.header_for(jar, target_url) is Some(c_hdr)
    req = req.with_header("Cookie", c_hdr)
  end
  if include_inertia? and b.inertia_version is Some(ver)
    req = req.with_header("X-Inertia", "true")
    if not ver.empty?
      req = req.with_header("X-Inertia-Version", ver)
    end
  end
  is_safe = method == "GET" or method == "HEAD" or method == "OPTIONS"
  if inject_csrf? and not is_safe
    if Cookie.get(jar, "XSRF-TOKEN") is Some(xsrf)
      decoded = Api.percent_decode(xsrf, false) or xsrf
      if not decoded.empty?
        req = req.with_header("X-XSRF-TOKEN", decoded)
      end
    end
  end
  if body_opt is Some((bs, ct))
    req = req.with_bytes(bs, ct)
  end
  req
end

fn fetch_app_stylesheets(
  b: ArvoBrowser,
  app: ApiTest.App,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  hrefs: List(Text)
) : (List((Text, Text)), List(Text), Cookie.CookieJar)
  var sheets = []
  var broken = []
  var cur_jar = jar
  for href in hrefs.take(16)
    case Url.resolve(base_url, href)
      Error(_): broken = broken.append(href)
      Ok(target):
        req = build_api_request(b, cur_jar, "GET", target, None, false, false)
        res = app.send(req)
        cur_jar = Cookie.absorb_headers(cur_jar, target, res.headers)
        if res.status >= 200 and res.status < 300
          sheets = sheets.append((Url.to_text(target), Url.lossy_utf8(res.body)))
        else
          broken = broken.append(Url.to_text(target))
        end
    end
  end
  (sheets, broken, cur_jar)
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

fn send_request(
  b: ArvoBrowser,
  app: ApiTest.App,
  method: Text,
  raw_target: Text,
  body_opt: Option((Bytes, Text))
) : Result(ArvoBrowser, Text)
  base_url = case Url.parse(b.view.state.url)
    Ok(u) if u.scheme != "about": u
    Ok(_): try Url.parse(b.origin)
    Error(_): try Url.parse(b.origin)
  end
  var cur_url = try Url.resolve(base_url, raw_target)
  var cur_method = method.ascii_uppercase
  var cur_body = body_opt
  var cur_jar = b.view.state.cookies
  var cur_hist = b.history_log
  var hop = 0
  while hop <= 8
    req = build_api_request(b, cur_jar, cur_method, cur_url, cur_body, true, b.csrf_enabled?)
    res = app.send(req)
    cur_jar = Cookie.absorb_headers(cur_jar, cur_url, res.headers)
    cur_hist = cur_hist.append((Url.path_and_query(cur_url), res.status))

    if redirect_status?(res.status)
      if Session.header_value(res.headers, "Location") is Some(loc)
        cur_url = try Url.resolve(cur_url, loc)
        if res.status == 303 or ((res.status == 301 or res.status == 302) and cur_method == "POST")
          cur_method = "GET"
          cur_body = None
        end
        hop += 1
        continue
      end
    end

    ct = (Session.header_value(res.headers, "Content-Type") or "text/html").ascii_lowercase
    raw_text = Url.lossy_utf8(res.body)
    is_html = ct.contains?("html") or ct.contains?("xhtml") or raw_text.trim_start.starts_with?("<")
    page_html = if is_html
      raw_text
    else
      "<html><head><title>#{Url.path_and_query(cur_url)}</title></head><body><pre>#{raw_text}</pre></body></html>"
    end
    doc = Html.parse(page_html)
    (sheets, broken, next_jar) = if is_html
      fetch_app_stylesheets(b, app, cur_jar, cur_url, Dom.stylesheet_hrefs(doc))
    else
      ([], [], cur_jar)
    end
    tab = Session.TabState(
      url: Url.to_text(cur_url),
      status: res.status,
      content_type: ct,
      html: page_html,
      stylesheets: sheets,
      images: [],
      broken_assets: broken,
      network_stats: Session.NetworkStats(
        wire_bytes: res.body.size,
        decoded_bytes: res.body.size,
        content_encoding: "identity",
        stylesheet_count: sheets.size,
        image_count: 0,
        cache_hits: 0
      ),
      cookies: next_jar,
      back_stack: b.view.state.back_stack,
      forward_stack: [],
      form_values: {},
      checked_boxes: initial_checked_boxes(doc),
      viewport_w: b.view.state.viewport_w,
      viewport_h: b.view.state.viewport_h,
      scroll_y: 0.0
    )
    rendered = Session.render_with_doc(tab, doc)
    return Ok(
      ArvoBrowser(
        view: rendered,
        inertia_version: b.inertia_version,
        csrf_enabled?: b.csrf_enabled?,
        origin: b.origin,
        last_status: res.status,
        last_headers: res.headers,
        last_raw_body: res.body,
        history_log: cur_hist
      )
    )
  end
  Error("exceeded max redirects (8)")
end

## Visits `target` (`GET`), loading CSS assets, cookies, and layout in memory.
fn visit(b: ArvoBrowser, app: ApiTest.App, target: Text) : Result(ArvoBrowser, Text)
  send_request(b, app, "GET", target, None)
end

## Submits `pairs` directly via `POST` `application/x-www-form-urlencoded` with auto-CSRF.
fn post_form(b: ArvoBrowser, app: ApiTest.App, target: Text, pairs: List((Text, Text))) : Result(
  ArvoBrowser,
  Text
)
  encoded = Url.encode_form(pairs)
  send_request(b, app, "POST", target, Some((encoded.bytes, "application/x-www-form-urlencoded")))
end

## Sends a JSON `POST` payload to `target` with auto-CSRF and redirect following.
fn post_json(b: ArvoBrowser, app: ApiTest.App, target: Text, payload: Json) : Result(
  ArvoBrowser,
  Text
)
  send_request(b, app, "POST", target, Some((payload.to_text.bytes, "application/json")))
end

## Sends a `multipart/form-data` `POST` request with `fields` and `files`, auto-CSRF, and redirect following.
fn post_multipart(
  b: ArvoBrowser,
  app: ApiTest.App,
  target: Text,
  fields: List((Text, Text)),
  files: List(MultipartFile)
) : Result(ArvoBrowser, Text)
  boundary = "----MoBrowseBoundary7f9a2c"
  var parts = []
  for (fname, fval) in fields
    part = "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{fname}\"\r\n\r\n#{fval}\r\n"
    parts = parts.append(part.bytes)
  end
  for f in files
    hdr = "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{f.field_name}\"; filename=\"#{f
      .filename}\"\r\nContent-Type: #{f.content_type}\r\n\r\n"
    parts = parts.append(hdr.bytes).append(f.bytes).append("\r\n".bytes)
  end
  parts = parts.append("--#{boundary}--\r\n".bytes)
  body = Bytes.join(parts)
  send_request(b, app, "POST", target, Some((body, "multipart/form-data; boundary=#{boundary}")))
end

## Submits `pairs` via `PATCH` `application/x-www-form-urlencoded` with auto-CSRF.
fn patch_form(b: ArvoBrowser, app: ApiTest.App, target: Text, pairs: List((Text, Text))) : Result(
  ArvoBrowser,
  Text
)
  encoded = Url.encode_form(pairs)
  send_request(b, app, "PATCH", target, Some((encoded.bytes, "application/x-www-form-urlencoded")))
end

## Sends a JSON `PATCH` payload to `target` with auto-CSRF and redirect following.
fn patch_json(b: ArvoBrowser, app: ApiTest.App, target: Text, payload: Json) : Result(
  ArvoBrowser,
  Text
)
  send_request(b, app, "PATCH", target, Some((payload.to_text.bytes, "application/json")))
end

## Sends a `DELETE` request to `target` with auto-CSRF and redirect following.
fn delete(b: ArvoBrowser, app: ApiTest.App, target: Text) : Result(ArvoBrowser, Text)
  send_request(b, app, "DELETE", target, None)
end

## Sends a JSON `DELETE` payload to `target` with auto-CSRF and redirect following.
fn delete_json(b: ArvoBrowser, app: ApiTest.App, target: Text, payload: Json) : Result(
  ArvoBrowser,
  Text
)
  send_request(b, app, "DELETE", target, Some((payload.to_text.bytes, "application/json")))
end

## Follows an HTTP 409 `X-Inertia-Location` hard-reload header via full-document `GET`.
fn follow_inertia_location(b: ArvoBrowser, app: ApiTest.App) : Result(ArvoBrowser, Text)
  loc = try Session.header_value(b.last_headers, "X-Inertia-Location").or_fail(
    "response has no X-Inertia-Location header"
  )
  visit(without_inertia(b), app, loc)
end

fn label_matches?(lbl_text: Text, query: Text) : Bool
  t = lbl_text.trim.ascii_lowercase
  q = query.trim.ascii_lowercase
  t == q or t.starts_with?("#{q} ") or t.contains?(q)
end

fn find_control_descendant(doc: Dom.Document, root_id: Int) : Option(Int)
  n = try doc.nodes.get(root_id)
  for cid in n.children
    t = Dom.tag_of(doc, cid) or ""
    if t == "input" or t == "textarea" or t == "select"
      return Some(cid)
    end
    if find_control_descendant(doc, cid) is Some(found)
      return Some(found)
    end
  end
  None
end

fn resolve_input_id(doc: Dom.Document, target: Text) : Option(Int)
  # 1. Exact or matching <label for="..."> or wrapped control
  for lid in Dom.find_by_tag(doc, "label")
    ltxt = Dom.inner_text(doc, lid)
    if label_matches?(ltxt, target)
      if Dom.attr(doc, lid, "for") is Some(for_id)
        for n in doc.nodes
          if Dom.id_attr(doc, n.id) == Some(for_id)
            return Some(n.id)
          end
        end
      end
      if find_control_descendant(doc, lid) is Some(cid)
        return Some(cid)
      end
    end
  end
  # 2. Control name, id, or placeholder
  for f in Dom.forms(doc)
    for c in f.controls
      continue if c.input_type == "submit" or c.input_type == "button" or c.input_type == "hidden"
      return Some(c.node_id) if c.name == target
      return Some(c.node_id) if Dom.id_attr(doc, c.node_id) == Some(target)
      return Some(c.node_id) if c.placeholder == target
    end
  end
  # 3. CSS selector
  Selector.query_selector(doc, target)
end

## Fills a form input/textarea matched by `<label>`, `name`, `id`, `placeholder`, or CSS selector.
fn fill(b: ArvoBrowser, target: Text, value: Text) : Result(ArvoBrowser, Text)
  nid = try resolve_input_id(b.view.doc, target).or_fail("no input matching '#{target}'")
  var out = b
  out.view = Session.set_input_value(b.view, nid, value)
  Ok(out)
end

## Sets a checkbox matched by `<label>`, `name`, `id`, or CSS selector to `checked?`.
fn check(b: ArvoBrowser, target: Text, checked?: Bool) : Result(ArvoBrowser, Text)
  nid = try resolve_input_id(b.view.doc, target).or_fail("no checkbox matching '#{target}'")
  var out = b
  var st = b.view.state
  st.checked_boxes = st.checked_boxes.filter(fn(id) id != nid end)
  if checked?
    st.checked_boxes = st.checked_boxes.append(nid)
  end
  out.view = Session.render_with_doc(st, b.view.doc)
  Ok(out)
end

fn submit_form_node(
  b: ArvoBrowser,
  app: ApiTest.App,
  form_id: Int,
  submit_name: Option(Text),
  submit_value: Option(Text)
) : Result(ArvoBrowser, Text)
  form = try Dom.forms(b.view.doc).find(fn(f) f.form_id == form_id end).or_fail("form not found")
  var pairs = []
  checked_set = b.view.state.checked_boxes.to_set
  for ctrl in form.controls
    continue if ctrl.disabled? or ctrl.name.empty?
    if ctrl.input_type == "submit" or ctrl.input_type == "button" or ctrl.input_type == "reset"
      continue
    else if ctrl.input_type == "checkbox" or ctrl.input_type == "radio"
      if checked_set.has?(ctrl.node_id)
        pairs = pairs.append((ctrl.name, ctrl.value))
      end
    else
      val = b.view.state.form_values.get("#{ctrl.node_id}") or ctrl.value
      pairs = pairs.append((ctrl.name, val))
    end
  end
  if submit_name is Some(sn)
    if not sn.empty?
      pairs = pairs.append((sn, submit_value or ""))
    end
  end
  action = if form.action.empty?: Url.path_and_query(try Url.parse(b.view.state.url)) else: form
    .action
  encoded = Url.encode_form(pairs)
  if form.method == "POST"
    send_request(b, app, "POST", action, Some((encoded.bytes, "application/x-www-form-urlencoded")))
  else
    sep = if action.contains?("?"): "&" else: "?"
    full_target = if encoded.empty?: action else: "#{action}#{sep}#{encoded}"
    send_request(b, app, "GET", full_target, None)
  end
end

## Submits the form matching `form_selector` (or the first `<form>` when `None`).
fn submit(b: ArvoBrowser, app: ApiTest.App, form_selector: Option(Text)) : Result(ArvoBrowser, Text)
  fid = case form_selector
    Some(sel): try Selector.query_selector(b.view.doc, sel).or_fail("no form matching '#{sel}'")
    None:
      first_f = try Dom.forms(b.view.doc).first.or_fail("page has no <form>")
      first_f.form_id
  end
  submit_form_node(b, app, fid, None, None)
end

## Clicks an `<a href="...">` link matched by visible text or CSS selector.
fn click_link(b: ArvoBrowser, app: ApiTest.App, text_or_selector: Text) : Result(ArvoBrowser, Text)
  q_low = text_or_selector.trim.ascii_lowercase
  for (_, lbl, href) in Dom.links(b.view.doc)
    if lbl.trim.ascii_lowercase == q_low
      return visit(b, app, href)
    end
  end
  for (_, lbl, href) in Dom.links(b.view.doc)
    if lbl.ascii_lowercase.contains?(q_low)
      return visit(b, app, href)
    end
  end
  if Selector.query_selector(b.view.doc, text_or_selector) is Some(nid)
    if Dom.attr(b.view.doc, nid, "href") is Some(href)
      return visit(b, app, href)
    end
  end
  Error("no link matching '#{text_or_selector}'")
end

fn enclosing_form(doc: Dom.Document, node_id: Int) : Option(Int)
  var cur = case doc.nodes.get(node_id)
    Some(n): n.parent
    None: None
  end
  while cur is Some(pid)
    return Some(pid) if Dom.tag_of(doc, pid) == Some("form")
    cur = case doc.nodes.get(pid)
      Some(pn): pn.parent
      None: None
    end
  end
  None
end

## Clicks a submit `<button>` or `<input type="submit">` matched by label text or CSS selector.
fn click_button(b: ArvoBrowser, app: ApiTest.App, label_or_selector: Text) : Result(
  ArvoBrowser,
  Text
)
  q_low = label_or_selector.trim.ascii_lowercase
  for f in Dom.forms(b.view.doc)
    for c in f.controls
      if c.tag == "button" or c.input_type == "submit" or c.input_type == "button"
        lbl = if c.tag == "button": c.placeholder else: c.value
        if lbl.trim.ascii_lowercase == q_low or lbl.ascii_lowercase.contains?(q_low)
          sn = if c.name.empty?: None else: Some(c.name)
          sv = if c.name.empty?: None else: Some(c.value)
          return submit_form_node(b, app, f.form_id, sn, sv)
        end
      end
    end
  end
  if Selector.query_selector(b.view.doc, label_or_selector) is Some(nid)
    if enclosing_form(b.view.doc, nid) is Some(fid)
      cname = Dom.attr(b.view.doc, nid, "name") or ""
      cval = Dom.attr(b.view.doc, nid, "value") or ""
      sn = if cname.empty?: None else: Some(cname)
      sv = if cname.empty?: None else: Some(cval)
      return submit_form_node(b, app, fid, sn, sv)
    end
  end
  Error("no button matching '#{label_or_selector}'")
end

## Hit-tests `(x, y)` on the laid-out page and triggers any link, checkbox, or submit button there.
fn click_at(b: ArvoBrowser, app: ApiTest.App, x: Float, y: Float) : Result(ArvoBrowser, Text)
  hr = try Paint.hit_test(b.view.display_list, x, y).or_fail("nothing clickable at (#{x}, #{y})")
  case hr.kind
    Paint.HitLink(href: href): visit(b, app, href)
    Paint.HitCheckbox(name: _, value: _, checked?: _):
      var out = b
      out.view = Session.toggle_checkbox(b.view, hr.node_id)
      Ok(out)
    Paint.HitInput(name: _, input_type: _, value: _, placeholder: _): Ok(b)
    Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
      sn = if sname.empty?: None else: Some(sname)
      sv = if sname.empty?: None else: Some(sval)
      submit_form_node(b, app, fid, sn, sv)
  end
end

## Returns the HTTP status code of the final response.
fn status(b: ArvoBrowser) : Int
  b.last_status
end

## Looks up a response header value case-insensitively on the final response.
fn header(b: ArvoBrowser, name: Text) : Option(Text)
  Session.header_value(b.last_headers, name)
end

## Returns the current full URL.
fn url(b: ArvoBrowser) : Text
  b.view.state.url
end

## Returns the current `/path[?query]` string.
fn path(b: ArvoBrowser) : Text
  case Url.parse(b.view.state.url)
    Ok(u): Url.path_and_query(u)
    Error(_): b.view.state.url
  end
end

## Returns the parsed document `<title>`.
fn title(b: ArvoBrowser) : Text
  b.view.doc.title
end

## Looks up a cookie value currently stored in the browser's cookie jar.
fn cookie(b: ArvoBrowser, name: Text) : Option(Text)
  Cookie.get(b.view.state.cookies, name)
end

## Returns the rendered plain text of the page (excluding `display: none` subtrees).
fn text(b: ArvoBrowser) : Text
  Paint.to_plain_text(b.view.doc, b.view.styles)
end

## Returns any linked asset URLs that returned non-2xx status codes.
fn broken_assets(b: ArvoBrowser) : List(Text)
  b.view.state.broken_assets
end

## Returns the first DOM node matching `selector`.
fn query(b: ArvoBrowser, selector: Text) : Option(Int)
  Selector.query_selector(b.view.doc, selector)
end

## Returns all DOM nodes matching `selector`.
fn query_all(b: ArvoBrowser, selector: Text) : List(Int)
  Selector.query_selector_all(b.view.doc, selector)
end

## Returns `Dom.inner_text` of the first element matching `selector`.
fn text_of(b: ArvoBrowser, selector: Text) : Option(Text)
  nid = try Selector.query_selector(b.view.doc, selector)
  Some(Dom.inner_text(b.view.doc, nid))
end

## Returns `true` when `selector_or_text` matches a laid-out, visible element or visible page text.
fn visible?(b: ArvoBrowser, selector_or_text: Text) : Bool
  matches = Selector.query_selector_all(b.view.doc, selector_or_text)
  if not matches.empty?
    return matches.any?(fn(nid)
      Layout.visible?(b.view.doc, b.view.styles, b.view.layout, nid)
    end)
  end
  text(b).contains?(selector_or_text)
end

## Returns the laid-out `border_box` rectangle for the first element matching `selector`.
fn box_of(b: ArvoBrowser, selector: Text) : Option(Layout.Rect)
  nid = try Selector.query_selector(b.view.doc, selector)
  lb = try Layout.box_for_node(b.view.layout, nid)
  Some(lb.border_box)
end

## Returns `(node_id, border_box)` for any boxes extending outside the horizontal viewport.
fn overflowing_nodes(b: ArvoBrowser) : List((Int, Layout.Rect))
  Layout.overflows_viewport_x(b.view.layout)
end

## Returns `true` if any box extends past the current horizontal viewport width.
fn has_horizontal_overflow?(b: ArvoBrowser) : Bool
  not Layout.overflows_viewport_x(b.view.layout).empty?
end

## Decodes an Inertia v2 page from either an `X-Inertia: true` JSON response or real DOM `#app[data-page]`.
fn inertia_page(b: ArvoBrowser) : Result(InertiaPage, Text)
  ct = (Session.header_value(b.last_headers, "Content-Type") or "").ascii_lowercase
  if Session.header_value(b.last_headers, "X-Inertia") == Some("true") or
    ct.starts_with?("application/json")
    Json.decode[InertiaPage](Url.lossy_utf8(b.last_raw_body)).map_error(fn(e) e.to_text end)
  else
    raw_json = try Dom.extract_inertia_data_page(b.view.doc).or_fail(
      "DOM contains no Inertia data-page attribute"
    )
    Json.decode[InertiaPage](raw_json).map_error(fn(e) e.to_text end)
  end
end

## Exports the current browser frame as an SVG string.
fn to_svg(b: ArvoBrowser) : Text
  Paint.to_svg(b.view.display_list)
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn rect_overlap_strict?(a: Layout.Rect, b: Layout.Rect) : Bool
  ox = min_f(a.x + a.w, b.x + b.w) - max_f(a.x, b.x)
  oy = min_f(a.y + a.h, b.y + b.h) - max_f(a.y, b.y)
  ox > 1.0 and oy > 1.0
end

## Returns `true` when the laid-out border boxes for `sel_a` and `sel_b` overlap by more than `1px` on both axes.
fn boxes_overlap?(b: ArvoBrowser, sel_a: Text, sel_b: Text) : Bool
  ra = case box_of(b, sel_a)
    Some(r): r
    None: return false
  end
  rb = case box_of(b, sel_b)
    Some(r): r
    None: return false
  end
  rect_overlap_strict?(ra, rb)
end

## Returns pairs of direct visible element children under `parent_selector` whose border boxes overlap strictly (`> 1px`).
fn overlapping_siblings(b: ArvoBrowser, parent_selector: Text) : List((Int, Int))
  pid = case query(b, parent_selector)
    Some(id): id
    None: return []
  end
  parent_node = case b.view.doc.nodes.get(pid)
    Some(n): n
    None: return []
  end
  var items = []
  for cid in parent_node.children
    continue if Dom.tag_of(b.view.doc, cid) is None
    continue if not Layout.visible?(b.view.doc, b.view.styles, b.view.layout, cid)
    if Layout.box_for_node(b.view.layout, cid) is Some(lb)
      bb = lb.border_box
      if bb.w > 0.0 and bb.h > 0.0
        items = items.append((cid, bb))
      end
    end
  end
  var overlaps = []
  var i = 0
  while i < items.size
    (id_a, ba) = items.get(i) or (0, Layout.Rect(x: 0.0, y: 0.0, w: 0.0, h: 0.0))
    var j = i + 1
    while j < items.size
      (id_b, bb) = items.get(j) or (0, Layout.Rect(x: 0.0, y: 0.0, w: 0.0, h: 0.0))
      if rect_overlap_strict?(ba, bb)
        overlaps = overlaps.append((id_a, id_b))
      end
      j += 1
    end
    i += 1
  end
  overlaps
end

## Asserts that `sel_a` and `sel_b` do not overlap horizontally & vertically by more than `1px`.
fn assert_no_overlap(b: ArvoBrowser, sel_a: Text, sel_b: Text) : Result(Unit, Text)
  if boxes_overlap?(b, sel_a, sel_b)
    Error("expected no overlap between '#{sel_a}' and '#{sel_b}'")
  else
    Ok(Unit)
  end
end

## Asserts that no direct visible element children under `parent_selector` overlap strictly (`> 1px`).
fn assert_no_overlapping_siblings(b: ArvoBrowser, parent_selector: Text) : Result(Unit, Text)
  hits = overlapping_siblings(b, parent_selector)
  case hits.first
    Some((a, c)): Error("overlapping sibling nodes ##{a} and ##{c} under '#{parent_selector}'")
    None: Ok(Unit)
  end
end

## Returns the numbered `Session.AgentSnapshot` for the current frame.
fn snapshot(b: ArvoBrowser) : Session.AgentSnapshot
  Session.agent_snapshot(b.view)
end

## Returns the formatted numbered accessibility/control snapshot text for the current frame.
fn snapshot_text(b: ArvoBrowser) : Text
  Session.format_agent_snapshot(Session.agent_snapshot(b.view))
end

## Computes a `Paint.DisplayListDiff` comparing `before` and `after` frames.
fn diff_display_lists(before: ArvoBrowser, after: ArvoBrowser) : Paint.DisplayListDiff
  Paint.diff_display_lists(before.view.display_list, after.view.display_list)
end

test "arvo overlap assertions, agent snapshot, and display list diff"
  var b = new()
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, row_id) = Dom.add_element(d2, body_id, "div", [("id", "row")])
  (d4, a_id) = Dom.add_element(d3, row_id, "a", [("id", "a"), ("href", "/go")])
  (d5, _) = Dom.add_text(d4, a_id, "Go")
  (d6, b_id) = Dom.add_element(d5, row_id, "div", [("id", "b")])
  (d7, _) = Dom.add_text(d6, b_id, "Second")
  _ = b_id
  var st = b.view.state
  st.stylesheets = [
    ("test.css", "#row { display: flex; gap: 12px; } #a, #b { width: 80px; height: 24px; }")
  ]
  b.view = Session.render_with_doc(st, d7)
  assert assert_no_overlap(b, "#a", "#b") == Ok(Unit)
  assert assert_no_overlapping_siblings(b, "#row") == Ok(Unit)
  assert snapshot_text(b).contains?("[1] link \"Go\"")
  d_same = diff_display_lists(b, b)
  assert d_same.equal?

  # Induce overlap via negative margin and assert detection
  var ov = b
  var ost = ov.view.state
  ost.stylesheets = [
    (
      "ov.css",
      "#row { display: block; position: relative; } #a { position: absolute; top: 0; left: 0; width: 80px; height: 30px; } #b { width: 80px; height: 30px; }"
    )
  ]
  ov.view = Session.render_with_doc(ost, d7)
  assert boxes_overlap?(ov, "#a", "#b")
  assert not overlapping_siblings(ov, "#row").empty?
  assert assert_no_overlap(ov, "#a", "#b") is Error(_)
  assert assert_no_overlapping_siblings(ov, "#row") is Error(_)
  assert not diff_display_lists(b, ov).equal?
end
