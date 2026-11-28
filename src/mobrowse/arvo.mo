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
inertia_partial,
select_option,
toggle_details,
assert_matches_snapshot,
assert_matches_display_list,
assert_responsive_layout,
eval_js,
eval_js_with_app,
press_key,
console_logs,
script_errors,
to_svg,
screenshot_image,
screenshot_png,
diff_screenshots,
assert_matches_screenshot
use Api
use Json
use Mobrowse.Cookie
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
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

fn arvo_status_text(code: Int) : Text
  case code
    200: "OK"
    201: "Created"
    202: "Accepted"
    204: "No Content"
    301: "Moved Permanently"
    302: "Found"
    303: "See Other"
    400: "Bad Request"
    401: "Unauthorized"
    403: "Forbidden"
    404: "Not Found"
    422: "Unprocessable Entity"
    500: "Internal Server Error"
    _: ""
  end
end

fn same_origin?(a: Url.Url, b: Url.Url) : Bool
  a.scheme == b.scheme and a.host == b.host and a.port == b.port
end

fn arvo_base_url(b: ArvoBrowser) : Result(Url.Url, Text)
  case Url.parse(b.view.state.url)
    Ok(u) if u.scheme != "about": Ok(u)
    Ok(_): Url.parse(b.origin)
    Error(_): Url.parse(b.origin)
  end
end

fn execute_arvo_fetch(
  b: ArvoBrowser,
  app: ApiTest.App,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  req: Js.JsFetchReq
) : Result(Js.JsFetchResp, Text)
  target = try Url.resolve(base_url, req.url)
  if not same_origin?(base_url, target)
    return Error("fetch blocked cross-origin URL: #{Url.to_text(target)}")
  end
  var body_opt = None
  var req_ct = "text/plain; charset=utf-8"
  var extra_hdrs = []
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
  var api_req = build_api_request(b, jar, req.method, target, body_opt, false, b.csrf_enabled?)
  for (ek, ev) in extra_hdrs
    api_req = api_req.with_header(ek, ev)
  end
  res = app.send(api_req)
  body_bs = if res.body.size > 65536: res.body.slice(0, 65536) else: res.body
  Ok(
    Js.JsFetchResp(
      status: res.status,
      status_text: arvo_status_text(res.status),
      url: Url.to_text(target),
      headers: res.headers,
      body: Url.lossy_utf8(body_bs)
    )
  )
end

fn drain_arvo_fetches(
  b: ArvoBrowser,
  app: ApiTest.App,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  url_str: Text,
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
      outcome = execute_arvo_fetch(b, app, jar, base_url, pf.req)
      settled = settled.append((pf.promise_id, outcome))
    end
    nxt = Js.resume_fetches(
      cur.doc,
      url_str,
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

fn fetch_app_scripts(
  b: ArvoBrowser,
  app: ApiTest.App,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  srcs: List(Text)
) : (Map(Text, Text), Cookie.CookieJar)
  var loaded = {}
  var cur_jar = jar
  var count = 0
  var total_bytes = 0
  for raw_src in srcs
    src = raw_src.trim
    continue if src.empty? or loaded.get(src) is Some(_)
    break if count >= 6
    rem = 98304 - total_bytes
    break if rem <= 0
    cap = if 32768 < rem: 32768 else: rem
    case Url.resolve(base_url, src)
      Error(_): count += 1
      Ok(target):
        continue if not same_origin?(base_url, target)
        count += 1
        req = build_api_request(b, cur_jar, "GET", target, None, false, false)
        res = app.send(req)
        cur_jar = Cookie.absorb_headers(cur_jar, target, res.headers)
        if res.status >= 200 and res.status < 300 and res.body.size <= cap
          ct = (Session.header_value(res.headers, "Content-Type") or "").ascii_lowercase
          lim = if res.body.size < 64: res.body.size else: 64
          head = Url.lossy_utf8(res.body.slice(0, lim)).trim_start
          if not ct.contains?("text/html") and
            not ct.contains?("application/xhtml") and
            not head.starts_with?("<")
            total_bytes += res.body.size
            loaded = loaded.set(src, Url.lossy_utf8(res.body))
          end
        end
    end
  end
  (loaded, cur_jar)
end

fn assemble_arvo_scripts(doc: Dom.Document, ext_map: Map(Text, Text)) : List(Text)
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
      Html.trim_to_parse_window(raw_text, 262144)
    else
      "<html><head><title>#{Url.path_and_query(cur_url)}</title></head><body><pre>#{raw_text}</pre></body></html>"
    end
    doc0 = Html.parse(page_html)
    (sheets, broken, next_jar) = if is_html
      fetch_app_stylesheets(b, app, cur_jar, cur_url, Dom.stylesheet_hrefs(doc0))
    else
      ([], [], cur_jar)
    end
    ext_srcs = if is_html: Dom.script_entries(doc0).filter_map(fn(e) e.src end) else: []
    (ext_scripts, next_jar2) = if is_html and not ext_srcs.empty?
      fetch_app_scripts(b, app, next_jar, cur_url, ext_srcs)
    else
      ({}, next_jar)
    end
    cur_url_txt = Url.to_text(cur_url)
    init_chk0 = initial_checked_boxes(doc0)
    ordered_scripts = if is_html: assemble_arvo_scripts(doc0, ext_scripts) else: []
    (doc, final_html, mut_doc, js_st, fv, chk) = if is_html and (
      not ordered_scripts.empty? or Js.has_page_scripts?(page_html)
    )
      r0 = Js.run_scripts_with_fetch(
        doc0,
        cur_url_txt,
        ordered_scripts,
        {},
        init_chk0,
        true,
        Js.default_config()
      )
      jres = drain_arvo_fetches(b, app, next_jar2, cur_url, cur_url_txt, Js.default_config(), r0)
      if jres.doc_mutated?
        (
          jres.doc,
          Dom.to_html(jres.doc),
          Some(jres.doc),
          jres.state,
          jres.form_values,
          jres.checked_boxes
        )
      else
        (doc0, page_html, None, jres.state, jres.form_values, jres.checked_boxes)
      end
    else
      (doc0, page_html, None, Js.empty_state(), {}, init_chk0)
    end
    tab = Session.TabState(
      url: cur_url_txt,
      status: res.status,
      content_type: ct,
      html: final_html,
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
      cookies: next_jar2,
      back_stack: b.view.state.back_stack,
      forward_stack: [],
      form_values: fv,
      checked_boxes: chk,
      open_details: Dom.initial_open_details(doc),
      mutated_doc: mut_doc,
      js_state: js_st,
      viewport_w: b.view.state.viewport_w,
      viewport_h: b.view.state.viewport_h,
      scroll_y: 0.0,
      loaded_fonts: [],
      container_scrolls: {}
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
  vw = Session.set_input_value(b.view, nid, value)
  var st = vw.state
  var jst = st.js_state
  jst.focused_node_id = Some(nid)
  st.js_state = jst
  var vw2 = vw
  vw2.state = st
  out.view = vw2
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
  var cur_b = b
  if Js.has_event_handler?(cur_b.view.doc, cur_b.view.state.js_state, form_id, "submit")
    base_u = try arvo_base_url(cur_b)
    r0 = Js.dispatch_event_with_detail(
      cur_b.view.doc,
      cur_b.view.state.url,
      cur_b.view.state.js_state,
      cur_b.view.state.form_values,
      cur_b.view.state.checked_boxes,
      form_id,
      "submit",
      {},
      true,
      Js.default_config()
    )
    jres = drain_arvo_fetches(
      cur_b,
      app,
      cur_b.view.state.cookies,
      base_u,
      cur_b.view.state.url,
      Js.default_config(),
      r0
    )
    updated = apply_arvo_js(cur_b, jres)
    if jres.navigate_to is Some(nav_u)
      return visit(updated, app, nav_u)
    end
    cur_b = updated
    if jres.default_prevented?
      return Ok(cur_b)
    end
  end
  form = try Dom.forms(cur_b.view.doc).find(fn(f) f.form_id == form_id end).or_fail(
    "form not found"
  )
  var pairs = []
  checked_set = cur_b.view.state.checked_boxes.to_set
  for ctrl in form.controls
    continue if ctrl.disabled? or ctrl.name.empty?
    if ctrl.input_type == "submit" or ctrl.input_type == "button" or ctrl.input_type == "reset"
      continue
    else if ctrl.input_type == "checkbox" or ctrl.input_type == "radio"
      if checked_set.has?(ctrl.node_id)
        pairs = pairs.append((ctrl.name, ctrl.value))
      end
    else
      val = cur_b.view.state.form_values.get("#{ctrl.node_id}") or ctrl.value
      pairs = pairs.append((ctrl.name, val))
    end
  end
  if submit_name is Some(sn)
    if not sn.empty?
      pairs = pairs.append((sn, submit_value or ""))
    end
  end
  action = if form.action.empty?: Url.path_and_query(try Url.parse(cur_b.view.state.url)) else: form
    .action
  encoded = Url.encode_form(pairs)
  if form.method == "POST"
    send_request(
      cur_b,
      app,
      "POST",
      action,
      Some((encoded.bytes, "application/x-www-form-urlencoded"))
    )
  else
    sep = if action.contains?("?"): "&" else: "?"
    full_target = if encoded.empty?: action else: "#{action}#{sep}#{encoded}"
    send_request(cur_b, app, "GET", full_target, None)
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

fn apply_arvo_js(b: ArvoBrowser, res: Js.JsResult) : ArvoBrowser
  var st = b.view.state
  st.js_state = res.state
  st.form_values = res.form_values
  st.checked_boxes = res.checked_boxes
  next_doc = if res.doc_mutated?
    st.mutated_doc = Some(res.doc)
    st.html = Dom.to_html(res.doc)
    res.doc
  else
    b.view.doc
  end
  var out = b
  out.view = Session.render_with_doc(st, next_doc)
  out
end

## Evaluates JavaScript `code` in `b`'s current DOM & JS state, returning updated browser and result text.
fn eval_js(b: ArvoBrowser, code: Text) : Result((ArvoBrowser, Text), Text)
  res = Js.eval(
    b.view.doc,
    b.view.state.url,
    b.view.state.js_state,
    b.view.state.form_values,
    b.view.state.checked_boxes,
    code,
    Js.default_config()
  )
  updated = apply_arvo_js(b, res)
  case res.error
    Some(msg): Error(msg)
    None: Ok((updated, Js.val_to_text(res.value)))
  end
end

## Evaluates JavaScript `code` with in-memory `fetch()` backed by `app`, following `window.location` navigation if triggered.
fn eval_js_with_app(b: ArvoBrowser, app: ApiTest.App, code: Text) : Result(
  (ArvoBrowser, Text),
  Text
)
  base_u = try arvo_base_url(b)
  r0 = Js.eval_with_fetch(
    b.view.doc,
    b.view.state.url,
    b.view.state.js_state,
    b.view.state.form_values,
    b.view.state.checked_boxes,
    code,
    true,
    Js.default_config()
  )
  res = drain_arvo_fetches(
    b,
    app,
    b.view.state.cookies,
    base_u,
    b.view.state.url,
    Js.default_config(),
    r0
  )
  updated = apply_arvo_js(b, res)
  if res.error is Some(msg)
    return Error(msg)
  end
  if res.navigate_to is Some(nav_u)
    nv = try visit(updated, app, nav_u)
    return Ok((nv, Js.val_to_text(res.value)))
  end
  Ok((updated, Js.val_to_text(res.value)))
end

## Returns accumulated `console.log` / `warn` / `error` output lines on the current page.
fn console_logs(b: ArvoBrowser) : List(Text)
  b.view.state.js_state.console_logs
end

## Returns uncaught script errors collected on the current page.
fn script_errors(b: ArvoBrowser) : List(Text)
  b.view.state.js_state.errors
end

fn dispatch_arvo_click(b: ArvoBrowser, app: ApiTest.App, node_id: Int) : Result(
  (ArvoBrowser, Bool),
  Text
)
  base_u = try arvo_base_url(b)
  r0 = Js.dispatch_event_with_detail(
    b.view.doc,
    b.view.state.url,
    b.view.state.js_state,
    b.view.state.form_values,
    b.view.state.checked_boxes,
    node_id,
    "click",
    {},
    true,
    Js.default_config()
  )
  jres = drain_arvo_fetches(
    b,
    app,
    b.view.state.cookies,
    base_u,
    b.view.state.url,
    Js.default_config(),
    r0
  )
  updated = apply_arvo_js(b, jres)
  if jres.navigate_to is Some(nav_u)
    nv = try visit(updated, app, nav_u)
    return Ok((nv, true))
  end
  Ok((updated, jres.default_prevented?))
end

## Dispatches a `keydown` event on the focused element (or `<body>`), submitting an enclosing form on unprevented `Enter`.
fn press_key(b: ArvoBrowser, app: ApiTest.App, key: Text) : Result(ArvoBrowser, Text)
  target_nid = case b.view.state.js_state.focused_node_id
    Some(nid): nid
    None: (Dom.find_by_tag(b.view.doc, "body").first) or b.view.doc.root
  end
  base_u = try arvo_base_url(b)
  r0 = Js.dispatch_event_with_detail(
    b.view.doc,
    b.view.state.url,
    b.view.state.js_state,
    b.view.state.form_values,
    b.view.state.checked_boxes,
    target_nid,
    "keydown",
    {"key": Js.JsStr(val: key), "code": Js.JsStr(val: key)},
    true,
    Js.default_config()
  )
  jres = drain_arvo_fetches(
    b,
    app,
    b.view.state.cookies,
    base_u,
    b.view.state.url,
    Js.default_config(),
    r0
  )
  updated = apply_arvo_js(b, jres)
  if jres.navigate_to is Some(nav_u)
    return visit(updated, app, nav_u)
  end
  return Ok(updated) if jres.default_prevented?
  if key == "Enter"
    fid_opt = if Dom.tag_of(updated.view.doc, target_nid) == Some("form")
      Some(target_nid)
    else
      enclosing_form(updated.view.doc, target_nid)
    end
    if fid_opt is Some(fid)
      return submit_form_node(updated, app, fid, None, None)
    end
  end
  Ok(updated)
end

## Clicks a `<button>` or `<input type="submit|button">` matched by label text or CSS selector.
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
          var cur = b
          if Js.has_click_handler?(cur.view.doc, cur.view.state.js_state, c.node_id)
            (after_js, stopped?) = try dispatch_arvo_click(cur, app, c.node_id)
            cur = after_js
            return Ok(cur) if stopped? or c.input_type != "submit"
          else if c.input_type != "submit"
            return Ok(cur)
          end
          sn = if c.name.empty?: None else: Some(c.name)
          sv = if c.name.empty?: None else: Some(c.value)
          return submit_form_node(cur, app, f.form_id, sn, sv)
        end
      end
    end
  end
  for bid in Dom.find_by_tag(b.view.doc, "button")
    lbl = Dom.inner_text(b.view.doc, bid).trim
    if lbl.ascii_lowercase == q_low or lbl.ascii_lowercase.contains?(q_low)
      btype = (Dom.attr(b.view.doc, bid, "type") or "submit").trim.ascii_lowercase
      if Js.has_click_handler?(b.view.doc, b.view.state.js_state, bid)
        (after_js, stopped?) = try dispatch_arvo_click(b, app, bid)
        if stopped? or btype != "submit"
          return Ok(after_js)
        end
      else if btype != "submit"
        return Ok(b)
      end
    end
  end
  if Selector.query_selector(b.view.doc, label_or_selector) is Some(nid)
    var cur = b
    if Js.has_click_handler?(cur.view.doc, cur.view.state.js_state, nid)
      (after_js, stopped?) = try dispatch_arvo_click(cur, app, nid)
      cur = after_js
      if stopped?
        return Ok(cur)
      end
    end
    btype = if Dom.tag_of(cur.view.doc, nid) == Some("button")
      (Dom.attr(cur.view.doc, nid, "type") or "submit").trim.ascii_lowercase
    else
      (Dom.attr(cur.view.doc, nid, "type") or "").trim.ascii_lowercase
    end
    if btype == "submit" or (Dom.tag_of(cur.view.doc, nid) == Some("button") and btype.empty?)
      if enclosing_form(cur.view.doc, nid) is Some(fid)
        cname = Dom.attr(cur.view.doc, nid, "name") or ""
        cval = Dom.attr(cur.view.doc, nid, "value") or ""
        sn = if cname.empty?: None else: Some(cname)
        sv = if cname.empty?: None else: Some(cval)
        return submit_form_node(cur, app, fid, sn, sv)
      end
    end
    return Ok(cur)
  end
  Error("no button matching '#{label_or_selector}'")
end

## Hit-tests `(x, y)` on the laid-out page and triggers any JS handler, link, checkbox, details, or submit button there.
fn click_at(b: ArvoBrowser, app: ApiTest.App, x: Float, y: Float) : Result(ArvoBrowser, Text)
  hr = try Paint.hit_test(b.view.display_list, x, y).or_fail("nothing clickable at (#{x}, #{y})")
  var cur = b
  var stopped? = false
  has_js? = hr.kind is Paint.HitButton(name: _, value: _) or
    Js.has_click_handler?(cur.view.doc, cur.view.state.js_state, hr.node_id)
  if has_js?
    (after_js, prev?) = try dispatch_arvo_click(cur, app, hr.node_id)
    cur = after_js
    stopped? = prev?
    if after_js.view.state.url != b.view.state.url
      return Ok(after_js)
    end
  end
  if hr.kind is Paint.HitButton(name: _, value: _) or stopped?
    return Ok(cur)
  end
  case hr.kind
    Paint.HitLink(href: href): visit(cur, app, href)
    Paint.HitCheckbox(name: _, value: _, checked?: _):
      var out = cur
      out.view = Session.toggle_checkbox(cur.view, hr.node_id)
      Ok(out)
    Paint.HitToggleDetails(details_node_id: det_id, open?: _):
      var out = cur
      out.view = Session.toggle_details(cur.view, det_id)
      Ok(out)
    Paint.HitInput(name: _, input_type: _, value: _, placeholder: _):
      var st_f = cur.view.state
      var js_f = st_f.js_state
      js_f.focused_node_id = Some(hr.node_id)
      st_f.js_state = js_f
      var v_f = cur.view
      v_f.state = st_f
      var out = cur
      out.view = v_f
      Ok(out)
    Paint.HitButton(name: _, value: _): Ok(cur)
    Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
      sn = if sname.empty?: None else: Some(sname)
      sv = if sname.empty?: None else: Some(sval)
      submit_form_node(cur, app, fid, sn, sv)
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

## Returns the rendered plain text of the page (excluding `display: none` and closed `<details>` subtrees).
fn text(b: ArvoBrowser) : Text
  Paint.to_plain_text_with_details(b.view.doc, b.view.styles, b.view.state.open_details.to_set)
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

## Decodes an Inertia v2 page from either an `X-Inertia: true` / JSON response or real DOM `#app[data-page]`.
fn inertia_page(b: ArvoBrowser) : Result(InertiaPage, Text)
  ct = (Session.header_value(b.last_headers, "Content-Type") or "").ascii_lowercase
  raw_txt = Url.lossy_utf8(b.last_raw_body)
  if Session.header_value(b.last_headers, "X-Inertia") == Some("true") or
    ct.contains?("json") or
    raw_txt.trim_start.starts_with?("{")
    Json.decode[InertiaPage](raw_txt).map_error(fn(e) e.to_text end)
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

fn round_i_clamped(v: Float, lo: Int, hi: Int) : Int
  raw = case v.round.to_decimal
    Some(d): d.to_int or lo
    None: lo
  end
  if raw < lo: lo else if raw > hi: hi else: raw
end

fn arvo_raster_cfg(b: ArvoBrowser) : Raster.RasterConfig
  Raster.RasterConfig(
    max_width: round_i_clamped(b.view.state.viewport_w, 1, 1280),
    max_height: round_i_clamped(b.view.state.viewport_h, 1, 900),
    scale: 1.0,
    full_page?: false,
    background_rgba: 4294967295
  )
end

## Rasterizes the current browser frame to an in-memory RGBA `Raster.RasterImage`.
fn screenshot_image(b: ArvoBrowser) : Raster.RasterImage
  Raster.rasterize(b.view.display_list, arvo_raster_cfg(b))
end

## Rasterizes the current browser frame to encoded PNG bytes.
fn screenshot_png(b: ArvoBrowser) : Bytes
  Raster.to_png(b.view.display_list, arvo_raster_cfg(b))
end

## Compares two `Raster.RasterImage` frames using per-channel threshold `tolerance`.
fn diff_screenshots(a: Raster.RasterImage, b_img: Raster.RasterImage, tolerance: Int) : Raster
  .PixelDiff
  Raster.diff_images(a, b_img, tolerance)
end

## Asserts that `b`'s rasterized screenshot matches `baseline` within `max_diff_ratio` (`0.0..1.0`) and channel `tolerance`.
fn assert_matches_screenshot(
  b: ArvoBrowser,
  baseline: Raster.RasterImage,
  max_diff_ratio: Float,
  tolerance: Int
) : Result(Raster.PixelDiff, Text)
  actual = screenshot_image(b)
  if actual.width != baseline.width or actual.height != baseline.height
    return Error(
      "screenshot size mismatch: expected #{baseline.width}x#{baseline.height}, got #{actual.width}x#{actual
        .height}"
    )
  end
  d = Raster.diff_images(baseline, actual, tolerance)
  if d.diff_ratio <= max_diff_ratio
    Ok(d)
  else
    Error(
      "screenshot mismatch: #{d.diff_pixels}/#{d.total_pixels} pixels differed (ratio #{d.diff_ratio} > max #{max_diff_ratio}, max channel diff #{d
        .max_channel_diff})"
    )
  end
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

## Selects an `<option>` by `value` or visible label inside a `<select>` matched by `<label>`, `name`, `id`, or selector.
fn select_option(b: ArvoBrowser, target: Text, value_or_label: Text) : Result(ArvoBrowser, Text)
  nid = try resolve_input_id(b.view.doc, target).or_fail("no <select> matching '#{target}'")
  if Dom.tag_of(b.view.doc, nid) != Some("select")
    return Error("element matching '#{target}' is not a <select>")
  end
  opts = Dom.select_options(b.view.doc, nid)
  q_low = value_or_label.trim.ascii_lowercase
  var chosen = None
  for (opt_val, _, _) in opts
    if opt_val == value_or_label
      chosen = Some(opt_val)
      break
    end
  end
  if chosen is None
    for (opt_val, opt_lbl, _) in opts
      if opt_lbl.trim.ascii_lowercase == q_low
        chosen = Some(opt_val)
        break
      end
    end
  end
  val = try chosen.or_fail("select '#{target}' has no option matching '#{value_or_label}'")
  var out = b
  out.view = Session.set_input_value(b.view, nid, val)
  Ok(out)
end

fn find_details_target_id(doc: Dom.Document, target: Text) : Option(Int)
  if Selector.query_selector(doc, target) is Some(nid)
    t = Dom.tag_of(doc, nid)
    if t == Some("details")
      return Some(nid)
    else if t == Some("summary")
      if doc.nodes.get(nid) is Some(n)
        if n.parent is Some(pid) and Dom.tag_of(doc, pid) == Some("details")
          return Some(pid)
        end
      end
    end
  end
  q_low = target.trim.ascii_lowercase
  for sid in Dom.find_by_tag(doc, "summary")
    stxt = Dom.inner_text(doc, sid).trim.ascii_lowercase
    if stxt == q_low or stxt.contains?(q_low)
      if doc.nodes.get(sid) is Some(sn)
        if sn.parent is Some(pid) and Dom.tag_of(doc, pid) == Some("details")
          return Some(pid)
        end
      end
    end
  end
  None
end

## Toggles a `<details>` element matched by `<details>`/`<summary>` CSS selector or summary text.
fn toggle_details(b: ArvoBrowser, target: Text) : Result(ArvoBrowser, Text)
  det_id = try find_details_target_id(b.view.doc, target).or_fail(
    "no <details> or <summary> matching '#{target}'"
  )
  var out = b
  out.view = Session.toggle_details(b.view, det_id)
  Ok(out)
end

## Sends an Inertia v2 partial-reload request (`X-Inertia-Partial-Component` + `X-Inertia-Partial-Data`).
fn inertia_partial(
  b: ArvoBrowser,
  app: ApiTest.App,
  target: Text,
  component: Text,
  only_props: List(Text)
) : Result(ArvoBrowser, Text)
  base_url = case Url.parse(b.view.state.url)
    Ok(u) if u.scheme != "about": u
    Ok(_): try Url.parse(b.origin)
    Error(_): try Url.parse(b.origin)
  end
  target_url = try Url.resolve(base_url, target)
  var req = build_api_request(b, b.view.state.cookies, "GET", target_url, None, true, false)
  if b.inertia_version is None
    req = req.with_header("X-Inertia", "true")
  end
  req = req.with_header("X-Inertia-Partial-Component", component)
  if not only_props.empty?
    req = req.with_header("X-Inertia-Partial-Data", only_props.join(","))
  end
  res = app.send(req)
  next_jar = Cookie.absorb_headers(b.view.state.cookies, target_url, res.headers)
  next_hist = b.history_log.append((Url.path_and_query(target_url), res.status))
  ct = (Session.header_value(res.headers, "Content-Type") or "application/json").ascii_lowercase
  raw_text = Url.lossy_utf8(res.body)
  is_html = ct.contains?("html") or ct.contains?("xhtml") or raw_text.trim_start.starts_with?("<")
  page_html = if is_html
    raw_text
  else
    "<html><head><title>#{Url.path_and_query(target_url)}</title></head><body><pre>#{raw_text}</pre></body></html>"
  end
  doc = Html.parse(page_html)
  tab = Session.TabState(
    url: Url.to_text(target_url),
    status: res.status,
    content_type: ct,
    html: page_html,
    stylesheets: b.view.state.stylesheets,
    images: [],
    broken_assets: [],
    network_stats: Session.NetworkStats(
      wire_bytes: res.body.size,
      decoded_bytes: res.body.size,
      content_encoding: "identity",
      stylesheet_count: b.view.state.stylesheets.size,
      image_count: 0,
      cache_hits: 0
    ),
    cookies: next_jar,
    back_stack: b.view.state.back_stack,
    forward_stack: [],
    form_values: {},
    checked_boxes: initial_checked_boxes(doc),
    open_details: Dom.initial_open_details(doc),
    mutated_doc: None,
    js_state: b.view.state.js_state,
    viewport_w: b.view.state.viewport_w,
    viewport_h: b.view.state.viewport_h,
    scroll_y: 0.0,
    loaded_fonts: [],
    container_scrolls: {}
  )
  Ok(
    ArvoBrowser(
      view: Session.render_with_doc(tab, doc),
      inertia_version: b.inertia_version,
      csrf_enabled?: b.csrf_enabled?,
      origin: b.origin,
      last_status: res.status,
      last_headers: res.headers,
      last_raw_body: res.body,
      history_log: next_hist
    )
  )
end

fn trim_line_end(line: Text) : Text
  bs = line.bytes
  var end_i = bs.size
  while end_i > 0
    c = (bs.get(end_i - 1) or 0).to_int
    break if c != 32 and c != 9 and c != 13
    end_i -= 1
  end
  if end_i == bs.size
    line
  else
    bs.slice(0, end_i).decode_utf8 or line
  end
end

fn normalize_snapshot_lines(raw: Text) : List(Text)
  var lines = raw.replace("\r\n", "\n").split("\n").map(fn(ln) trim_line_end(ln) end)
  while not lines.empty? and (lines.last or "").empty?
    lines = lines.take(lines.size - 1)
  end
  lines
end

## Asserts that `snapshot_text(b)` matches `expected_text` (normalized line endings and trailing whitespace).
fn assert_matches_snapshot(b: ArvoBrowser, expected_text: Text) : Result(Unit, Text)
  exp_lines = normalize_snapshot_lines(expected_text)
  act_lines = normalize_snapshot_lines(snapshot_text(b))
  return Ok(Unit) if exp_lines == act_lines
  max_len = if exp_lines.size > act_lines.size: exp_lines.size else: act_lines.size
  var diffs = []
  var i = 0
  while i < max_len
    el = exp_lines.get(i)
    al = act_lines.get(i)
    if el != al
      diffs = diffs.append("line #{i + 1}:")
      if el is Some(es)
        diffs = diffs.append("  - #{es}")
      end
      if al is Some(as_txt)
        diffs = diffs.append("  + #{as_txt}")
      end
      break if diffs.size >= 12
    end
    i += 1
  end
  Error("snapshot mismatch:\n#{diffs.join("\n")}")
end

## Asserts that `b.view.display_list` matches `expected` in dimensions, command count, and command sequence.
fn assert_matches_display_list(b: ArvoBrowser, expected: Paint.DisplayList) : Result(Unit, Text)
  actual = b.view.display_list
  d = Paint.diff_display_lists(expected, actual)
  if d.equal? and
    expected.commands == actual.commands and
    (expected.width - actual.width).abs <= 0.5 and
    (expected.height - actual.height).abs <= 0.5
    Ok(Unit)
  else
    Error(
      "display list mismatch: #{d.summary} (expected #{expected.commands.size} cmds #{expected.width
        .round}x#{expected.height.round}, got #{actual.commands.size} cmds #{actual.width.round}x#{actual
        .height.round})"
    )
  end
end

## Asserts zero horizontal overflow across every viewport width in `widths` (and zero sibling overlap in `sibling_container_selector`).
fn assert_responsive_layout(
  b: ArvoBrowser,
  widths: List(Float),
  sibling_container_selector: Option(Text)
) : Result(Unit, Text)
  for w in widths
    resized = with_viewport(b, w, b.view.state.viewport_h)
    ovs = Layout.overflows_viewport_x(resized.view.layout)
    if not ovs.empty?
      return Error("horizontal overflow at width #{w.round}px: #{ovs.size} node(s)")
    end
    if sibling_container_selector is Some(sel)
      try assert_no_overlapping_siblings(resized, sel).map_error(
        fn(e) "at width #{w.round}px: #{e}" end
      )
    end
  end
  Ok(Unit)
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

  # Display list & snapshot assertions
  assert assert_matches_display_list(b, b.view.display_list) == Ok(Unit)
  assert assert_matches_display_list(b, ov.view.display_list) is Error(_)
  expected_snap = "#{snapshot_text(b).replace("\n", "\r\n")}   \n\n"
  assert assert_matches_snapshot(b, expected_snap) == Ok(Unit)
  assert assert_matches_snapshot(b, "wrong snapshot") is Error(_)

  # Select option, details toggle, and responsive check
  var b2 = new()
  rhtml = """
    <html>
      <head>
        <style>
          .grid { display: flex; flex-wrap: wrap; gap: 10px; }
          .card { width: 120px; }
          @media (max-width: 500px) { .grid { flex-direction: column; } }
        </style>
      </head>
      <body>
        <form action="/go" method="GET">
          <label for="lang-sel">Language</label>
          <select id="lang-sel" name="lang">
            <option value="en" selected>English</option>
            <option value="es">Spanish</option>
          </select>
        </form>
        <details id="det">
          <summary>Advanced</summary>
          <p>Hidden details panel</p>
        </details>
        <div class="grid"><div class="card">One</div><div class="card">Two</div></div>
      </body>
    </html>
    """
  rdoc = Html.parse(rhtml)
  var st2 = b2.view.state
  st2.html = rhtml
  st2.open_details = Dom.initial_open_details(rdoc)
  b2.view = Session.render_with_doc(st2, rdoc)
  assert assert_responsive_layout(b2, [1200.0, 390.0], Some(".grid")) == Ok(Unit)
  assert not visible?(b2, "Hidden details panel")
  assert toggle_details(b2, "Advanced") is Ok(b2_open)
  assert visible?(b2_open, "Hidden details panel")
  assert select_option(b2_open, "Language", "Spanish") is Ok(b2_sel)
  sel_id = query(b2_sel, "#lang-sel") or stop "sel_id"
  assert b2_sel.view.state.form_values.get("#{sel_id}") == Some("es")

  # JS eval + console logs on synthetic document
  assert eval_js(b2_sel, "console.log('arvo-eval'); 6 * 7") is Ok((b3, "42"))
  assert console_logs(b3) == ["arvo-eval"]
  assert script_errors(b3).empty?

  # v0.7 screenshot_image, screenshot_png, diff_screenshots, and assert_matches_screenshot
  var b_vis = b
  var st_bv = b_vis.view.state
  st_bv.mutated_doc = Some(d7)
  b_vis.view = Session.render_with_doc(st_bv, d7)
  small_b = with_viewport(b_vis, 240.0, 120.0)
  img0 = screenshot_image(small_b)
  assert img0.width == 240 and img0.height > 0 and img0.height <= 120
  assert Png.decode_png(screenshot_png(small_b), 2000000, 1280) is Ok(dec_shot)
  assert dec_shot.width == 240
  assert assert_matches_screenshot(small_b, img0, 0.0, 0) is Ok(diff0)
  assert diff0.diff_pixels == 0
  var ov_vis = ov
  var st_ovv = ov_vis.view.state
  st_ovv.mutated_doc = Some(d7)
  ov_vis.view = Session.render_with_doc(st_ovv, d7)
  small_ov = with_viewport(ov_vis, 240.0, 120.0)
  assert diff_screenshots(img0, screenshot_image(small_ov), 4).diff_pixels > 0
  assert assert_matches_screenshot(small_ov, img0, 0.0, 0) is Error(_)
end
