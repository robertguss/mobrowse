## MoBrowse Live Canvas Viewer server (`mo serve viewer/main.mo --port 8090 --data .mobrowse-data`).
## Runs the entire browser engine in pure Mo and streams only computed PaintCmd display lists to `<canvas>`.
module Main
use Api
use Http
use Json
use Mobrowse.Cookie
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Gzip
use Mobrowse.Html
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Mcp
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
use Mobrowse.Session
use Mobrowse.Style
use Mobrowse.Url
use Ui

struct NavInput
  url: Text
end

struct ClickInput
  x: Float
  y: Float
end

struct InputUpdate
  node_id: Int
  value: Text
end

struct SubmitInput
  form_node_id: Int
end

struct ResizeInput
  width: Float
  height: Float
end

struct NewTabInput
  url: Option(Text)
end

struct TabIdInput
  id: Text
end

struct EvalInput
  code: Text
end

struct PressKeyInput
  key: Text
  ref_id: Option(Int)
end

struct ActInput
  action: Text
  ref_id: Option(Int)
  text: Option(Text)
  value: Option(Text)
  url: Option(Text)
  code: Option(Text)
  scroll_y: Option(Float)
  delta_y: Option(Float)
end

struct TabSummary
  id: Text
  title: Text
  url: Text
  active?: Bool
end

struct ViewerFrame
  active_tab_id: Text
  tabs: List(TabSummary)
  url: Text
  title: Text
  status: Int
  can_back?: Bool
  can_forward?: Bool
  viewport_w: Float
  viewport_h: Float
  content_height: Float
  scroll_y: Float
  broken_assets: List(Text)
  node_count: Int
  rule_count: Int
  box_count: Int
  overflow_count: Int
  network_stats: Session.NetworkStats
  pending_stylesheets: Int
  pending_images: Int
  console_logs: List(Text)
  script_errors: List(Text)
  display_list: Paint.DisplayList
end

struct InspectLinkItem
  label: Text
  href: Text
end

struct InspectPayload
  dom_outline: Text
  layout_outline: Text
  overflow_count: Int
  links: List(InspectLinkItem)
  forms: List(Dom.FormSpec)
end

struct NodeInspectInfo
  found?: Bool
  node_id: Int
  tag: Text
  id_attr: Text
  classes: List(Text)
  attrs: List((Text, Text))
  text_preview: Text
  content_box: Layout.Rect
  padding_box: Layout.Rect
  border_box: Layout.Rect
  margin_box: Layout.Rect
  display: Text
  position: Text
  z_index: Text
  color: Text
  background: Text
  font_size: Float
  overflow_hidden?: Bool
  flex_summary: Text
  grid_summary: Text
  custom_props: List((Text, Text))
end

enum ViewerError
  BadAction(reason: Text)
  ServerError(reason: Text)
end

api
  port 8090
  sqlite db from "mobrowse.sqlite"

  get "/" home
  get "/api/state" get_state
  get "/api/tabs" get_tabs
  post "/api/tabs/new" post_tab_new
  post "/api/tabs/switch" post_tab_switch
  post "/api/tabs/close" post_tab_close
  post "/api/navigate" post_navigate
  post "/api/click" post_click
  post "/api/input" post_input
  post "/api/submit" post_submit
  post "/api/back" post_back
  post "/api/forward" post_forward
  post "/api/reload" post_reload
  post "/api/load_stylesheets" post_load_stylesheets
  post "/api/load_images" post_load_images
  post "/api/resize" post_resize
  get "/api/snapshot" get_snapshot
  post "/api/act" post_act
  post "/api/eval" post_eval
  post "/api/press-key" post_press_key
  get "/api/inspect" get_inspect
  post "/api/inspect_at" post_inspect_at
  get "/api/svg" get_svg
  get "/api/screenshot" get_screenshot
  post "/mcp" post_mcp

  status BadAction(_) = 400
  status ServerError(_) = 500
end

fn viewer_fetch_config() : Net.FetchConfig
  Net.FetchConfig(
    max_redirects: 5,
    timeout: 15.seconds,
    max_body_bytes: 2097152,
    max_decompressed_bytes: 1048576,
    max_stylesheet_bytes: 65536,
    max_total_stylesheet_bytes: 98304,
    max_stylesheets: 6,
    max_images: 0,
    max_image_bytes: 65536,
    max_total_image_bytes: 131072,
    max_image_pixels: 32768,
    max_image_out_dim: 128,
    user_agent: "MoBrowse/0.8 (Pure-Mo Browser Engine)"
  )
end

fn viewer_stylesheet_config() : Net.FetchConfig
  var c = viewer_fetch_config()
  c.max_decompressed_bytes = 524288
  c.max_stylesheet_bytes = 524288
  c.max_total_stylesheet_bytes = 1048576
  c
end

fn viewer_image_config() : Net.FetchConfig
  Net.FetchConfig(
    max_redirects: 5,
    timeout: 15.seconds,
    max_body_bytes: 2097152,
    max_decompressed_bytes: 262144,
    max_stylesheet_bytes: 65536,
    max_total_stylesheet_bytes: 98304,
    max_stylesheets: 6,
    max_images: 8,
    max_image_bytes: 131072,
    max_total_image_bytes: 262144,
    max_image_pixels: 65536,
    max_image_out_dim: 96,
    user_agent: "MoBrowse/0.8 (Pure-Mo Browser Engine)"
  )
end

fn unsupported_ext?(path: Text) : Bool
  low = path.ascii_lowercase
  low.ends_with?(".avif") or low.ends_with?(".ico") or low.ends_with?(".bmp")
end

fn ensure_schema(db: Sqlite.Database) : Result(Unit, ViewerError)
  _1 = try db.run(
    "CREATE TABLE IF NOT EXISTS browser_tabs (id TEXT PRIMARY KEY, title TEXT NOT NULL, url TEXT NOT NULL, sort_order INTEGER NOT NULL, state_json TEXT NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  _2 = try db.run(
    "CREATE TABLE IF NOT EXISTS browser_tab_cache (id TEXT PRIMARY KEY, tabs_sig TEXT NOT NULL, frame_json TEXT NOT NULL, inspect_json TEXT NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  _3 = try db.run(
    "CREATE TABLE IF NOT EXISTS browser_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  _4 = db.run(
    "CREATE TABLE IF NOT EXISTS browser_http_cache (url TEXT PRIMARY KEY, kind TEXT NOT NULL, etag TEXT NOT NULL, last_modified TEXT NOT NULL, body_text TEXT NOT NULL, seq INTEGER NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  _4
end

fn sql_text(val: Option(Sqlite.Value)) : Option(Text)
  case val
    Some(Sqlite.String(s)): Some(s)
    Some(Sqlite.Integer(_)) | Some(Sqlite.Real(_)) | Some(Sqlite.Blob(_)) | Some(Sqlite.Null) | None: None
  end
end

fn get_meta(db: Sqlite.Database, key: Text) : Result(Option(Text), ViewerError)
  rows = try db.query("SELECT value FROM browser_meta WHERE key = ?", [Sqlite.String(key)])
    .map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None: Ok(None)
    Some(row): Ok(sql_text(row.first))
  end
end

fn set_meta(db: Sqlite.Database, key: Text, value: Text) : Result(Unit, ViewerError)
  _ = try db.run(
    "INSERT INTO browser_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
    [Sqlite.String(key), Sqlite.String(value)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  Ok(Unit)
end

fn alloc_tab_seq(db: Sqlite.Database) : Result(Int, ViewerError)
  cur_s = (try get_meta(db, "next_seq")) or "1"
  seq = case cur_s.to_int
    Some(n) if n > 0: n
    Some(_) | None: 1
  end
  try set_meta(db, "next_seq", "#{seq + 1}")
  Ok(seq)
end

fn cache_get(db: Sqlite.Database, url: Text, want_kind: Text) : Result(
  Option(Net.CachedHttpAsset),
  ViewerError
)
  rows = try db.query(
    "SELECT kind, etag, last_modified, body_text FROM browser_http_cache WHERE url = ?",
    [Sqlite.String(url)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None: Ok(None)
    Some(row):
      k = sql_text(row.get(0)) or ""
      if k != want_kind
        Ok(None)
      else
        Ok(
          Some(
            Net.CachedHttpAsset(
              etag: sql_text(row.get(1)) or "",
              last_modified: sql_text(row.get(2)) or "",
              body: sql_text(row.get(3)) or ""
            )
          )
        )
      end
  end
end

fn cache_put(
  db: Sqlite.Database,
  url: Text,
  kind: Text,
  etag: Text,
  last_modified: Text,
  body_text: Text
) : Result(Unit, ViewerError)
  return Ok(Unit) if body_text.byte_count > 262144
  cur_s = (try get_meta(db, "cache_seq")) or "1"
  seq = case cur_s.to_int
    Some(n) if n > 0: n
    Some(_) | None: 1
  end
  try set_meta(db, "cache_seq", "#{seq + 1}")
  _1 = try db.run(
    "INSERT INTO browser_http_cache (url, kind, etag, last_modified, body_text, seq) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(url) DO UPDATE SET kind = excluded.kind, etag = excluded.etag, last_modified = excluded.last_modified, body_text = excluded.body_text, seq = excluded.seq",
    [
      Sqlite.String(url),
      Sqlite.String(kind),
      Sqlite.String(etag),
      Sqlite.String(last_modified),
      Sqlite.String(body_text),
      Sqlite.Integer(seq)
    ]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  if seq > 200 and seq.floor_mod(20) == 0
    _2 = try db.run("DELETE FROM browser_http_cache WHERE seq < ?", [Sqlite.Integer(seq - 200)])
      .map_error(fn(e) ServerError(reason: "#{e}") end)
  end
  if kind == "img"
    try set_meta(db, "has_img_cache", "1")
  else if kind == "img_skip"
    try set_meta(db, "has_img_skip", "1")
  end
  Ok(Unit)
end

fn collect_pending_stylesheet_urls(doc: Dom.Document, st: Session.TabState, cfg: Net.FetchConfig) : List(
  Text
)
  return [] if not st.url.starts_with?("http")
  base_url = case Url.parse(st.url)
    Ok(u): u
    Error(_): return []
  end
  var loaded_urls = {}
  for (u, _) in st.stylesheets
    loaded_urls = loaded_urls.set(u, true)
  end
  for b in st.broken_assets
    loaded_urls = loaded_urls.set(b, true)
  end
  var seen = {}
  var out = []
  var total = 0
  for href in Dom.stylesheet_hrefs(doc)
    break if total >= cfg.max_stylesheets
    if Url.resolve(base_url, href) is Ok(css_u)
      continue if css_u.scheme != "http" and css_u.scheme != "https"
      abs = Url.to_text(css_u)
      continue if seen.has?(abs)
      seen = seen.set(abs, true)
      total += 1
      if not loaded_urls.has?(abs)
        out = out.append(abs)
      end
    end
  end
  out
end

fn count_pending_stylesheets(doc: Dom.Document, st: Session.TabState, cfg: Net.FetchConfig) : Int
  collect_pending_stylesheet_urls(doc, st, cfg).size
end

fn collect_pending_image_srcs(
  db: Sqlite.Database,
  doc: Dom.Document,
  bg_urls: List(Text),
  st: Session.TabState
) : Result(List(Text), ViewerError)
  return Ok([]) if not st.url.starts_with?("http") or st.images.size >= 8
  base_url = case Url.parse(st.url)
    Ok(u): u
    Error(_): return Ok([])
  end
  var skip_map = {}
  for ci in st.images
    skip_map = skip_map.set(ci.src, true)
  end
  for b in st.broken_assets
    skip_map = skip_map.set(b, true)
  end
  has_skip? = (try get_meta(db, "has_img_skip")) == Some("1")
  var raw_list = if st.html.contains?("<img") or st.html.contains?("<IMG")
    Dom.image_srcs(doc)
  else
    []
  end
  for bg in bg_urls
    raw_list = raw_list.append(bg)
  end
  var rasters = []
  var svgs = []
  for raw_src in raw_list
    src = raw_src.trim
    continue if src.empty? or skip_map.has?(src)
    low = src.ascii_lowercase
    continue if low.starts_with?("data:")
    continue if not Dom.supported_image_url?(src)
    if Url.resolve(base_url, src) is Ok(target)
      continue if target.scheme != "http" and target.scheme != "https"
      continue if unsupported_ext?(target.path)
      skip_map = skip_map.set(src, true)
      abs_url = Url.to_text(target)
      if has_skip?
        if (try cache_get(db, abs_url, "img_skip")) is Some(_)
          continue
        end
      end
      if target.path.ascii_lowercase.ends_with?(".svg")
        svgs = svgs.append(src)
      else
        rasters = rasters.append(src)
      end
    end
  end
  Ok(rasters.concat(svgs))
end

fn count_pending_images(
  db: Sqlite.Database,
  doc: Dom.Document,
  styles: Style.StyleTree,
  st: Session.TabState
) : Result(Int, ViewerError)
  rem = 8 - st.images.size
  return Ok(0) if rem <= 0
  srcs = try collect_pending_image_srcs(db, doc, Style.collect_bg_image_urls(styles), st)
  Ok(if srcs.size > rem: rem else: srcs.size)
end

fn list_tab_summaries(db: Sqlite.Database, active_id: Text) : Result(List(TabSummary), ViewerError)
  rows = try db.query("SELECT id, title, url FROM browser_tabs ORDER BY sort_order ASC, id ASC", [])
    .map_error(fn(e) ServerError(reason: "#{e}") end)
  var out = []
  for row in rows.rows
    tid = sql_text(row.get(0)) or ""
    ttl = sql_text(row.get(1)) or "Tab"
    url = sql_text(row.get(2)) or ""
    continue if tid.empty?
    out = out.append(
      TabSummary(id: tid, title: if ttl.empty?: url else: ttl, url: url, active?: tid == active_id)
    )
  end
  Ok(out)
end

fn make_tabs_sig(active_id: Text, tabs: List(TabSummary)) : Text
  tab_parts = tabs.map(fn(t) "#{t.id}=#{t.title}|#{t.url}" end).join(";")
  "#{active_id}##{tab_parts}"
end

fn to_frame(
  active_id: Text,
  tabs: List(TabSummary),
  view: Session.PageView,
  pending_stylesheets: Int,
  pending_images: Int
) : ViewerFrame
  ovs = Layout.overflows_viewport_x(view.layout)
  ViewerFrame(
    active_tab_id: active_id,
    tabs: tabs,
    url: view.state.url,
    title: view.doc.title,
    status: view.state.status,
    can_back?: not view.state.back_stack.empty?,
    can_forward?: not view.state.forward_stack.empty?,
    viewport_w: view.layout.viewport_w,
    viewport_h: view.layout.viewport_h,
    content_height: view.layout.content_height,
    scroll_y: view.state.scroll_y,
    broken_assets: view.state.broken_assets,
    node_count: view.doc.nodes.size,
    rule_count: view.styles.rule_count,
    box_count: view.layout.boxes.size,
    overflow_count: ovs.size,
    network_stats: view.state.network_stats,
    pending_stylesheets: pending_stylesheets,
    pending_images: pending_images,
    console_logs: view.state.js_state.console_logs,
    script_errors: view.state.js_state.errors,
    display_list: view.display_list
  )
end

fn to_inspect(view: Session.PageView) : InspectPayload
  ovs = Layout.overflows_viewport_x(view.layout)
  links = Dom.links(view.doc).map(fn(l) InspectLinkItem(label: l.1, href: l.2) end)
  InspectPayload(
    dom_outline: Dom.to_outline(view.doc, 250),
    layout_outline: Layout.to_outline(view.layout, 250),
    overflow_count: ovs.size,
    links: links,
    forms: Dom.forms(view.doc)
  )
end

fn jq(s: Text) : Text
  Json.to_text(Json.String(s))
end

fn jb(b: Bool) : Text
  if b: "true" else: "false"
end

fn jopt_str(o: Option(Text)) : Text
  case o
    Some(s): jq(s)
    None: "null"
  end
end

fn encode_paint_cmd_json(cmd: Paint.PaintCmd) : Text
  case cmd
    Paint.FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): "{\"fill_rect\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"color\":#{jq(
      c
    )},\"radius\":#{r}}}"
    Paint.FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: ang, stops: stops):
      var st_j = []
      for (pos, col) in stops
        st_j = st_j.append("[#{pos},#{jq(col)}]")
      end
      "{\"fill_linear_gradient\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"radius\":#{r},\"angle_deg\":#{ang},\"stops\":[#{st_j
        .join(",")}]}}"
    Paint.StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): "{\"stroke_rect\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"color\":#{jq(
      c
    )},\"line_width\":#{lw},\"radius\":#{r}}}"
    Paint.DrawText(
      x: x,
      y: y,
      text: t,
      color: c,
      font_size: fs,
      bold?: bo,
      italic?: it,
      monospace?: mo,
      underline?: un
    ): "{\"draw_text\":{\"x\":#{x},\"y\":#{y},\"text\":#{jq(t)},\"color\":#{jq(c)},\"font_size\":#{fs},\"bold?\":#{jb(
      bo
    )},\"italic?\":#{jb(it)},\"monospace?\":#{jb(mo)},\"underline?\":#{jb(un)}}}"
    Paint.DrawTextFont(
      x: x,
      y: y,
      text: t,
      font_family: _,
      color: c,
      font_size: fs,
      bold?: bo,
      italic?: it,
      monospace?: mo,
      underline?: un
    ): "{\"draw_text\":{\"x\":#{x},\"y\":#{y},\"text\":#{jq(t)},\"color\":#{jq(c)},\"font_size\":#{fs},\"bold?\":#{jb(
      bo
    )},\"italic?\":#{jb(it)},\"monospace?\":#{jb(mo)},\"underline?\":#{jb(un)}}}"
    Paint.DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): "{\"draw_line\":{\"x1\":#{x1},\"y1\":#{y1},\"x2\":#{x2},\"y2\":#{y2},\"color\":#{jq(
      c
    )},\"line_width\":#{lw}}}"
    Paint.PushClip(x: x, y: y, w: w, h: h, radius: r): "{\"push_clip\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"radius\":#{r}}}"
    Paint.PopClip: "\"pop_clip\""
    Paint.PushOpacity(alpha: a): "{\"push_opacity\":{\"alpha\":#{a}}}"
    Paint.PopOpacity: "\"pop_opacity\""
    Paint.BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: dx, dy: dy, blur: bl, color: c): "{\"box_shadow\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"radius\":#{r},\"dx\":#{dx},\"dy\":#{dy},\"blur\":#{bl},\"color\":#{jq(
      c
    )}}}"
    Paint.FillCircle(cx: cx, cy: cy, r: r, color: c): "{\"fill_circle\":{\"cx\":#{cx},\"cy\":#{cy},\"r\":#{r},\"color\":#{jq(
      c
    )}}}"
    Paint.StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): "{\"stroke_circle\":{\"cx\":#{cx},\"cy\":#{cy},\"r\":#{r},\"color\":#{jq(
      c
    )},\"line_width\":#{lw}}}"
    Paint.DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl):
      var ps = []
      for (px, py) in pts
        ps = ps.append("[#{px},#{py}]")
      end
      "{\"draw_polyline\":{\"points\":[#{ps.join(",")}],\"fill_color\":#{jopt_str(fc)},\"stroke_color\":#{jopt_str(
        sc
      )},\"line_width\":#{lw},\"closed?\":#{jb(cl)}}}"
    Paint.DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: b64, alt: alt): "{\"draw_image\":{\"x\":#{x},\"y\":#{y},\"w\":#{w},\"h\":#{h},\"img_w\":#{iw},\"img_h\":#{ih},\"rgba_b64\":#{jq(
      b64
    )},\"alt\":#{jq(alt)}}}"
  end
end

fn encode_hit_region_json(hr: Paint.HitRegion) : Text
  kind_j = case hr.kind
    Paint.HitLink(href: h): "{\"hit_link\":{\"href\":#{jq(h)}}}"
    Paint.HitInput(name: n, input_type: it, value: v, placeholder: ph): "{\"hit_input\":{\"name\":#{jq(
      n
    )},\"input_type\":#{jq(it)},\"value\":#{jq(v)},\"placeholder\":#{jq(ph)}}}"
    Paint.HitCheckbox(name: n, value: v, checked?: ch): "{\"hit_checkbox\":{\"name\":#{jq(n)},\"value\":#{jq(
      v
    )},\"checked?\":#{jb(ch)}}}"
    Paint.HitToggleDetails(details_node_id: did, open?: op): "{\"hit_toggle_details\":{\"details_node_id\":#{did},\"open?\":#{jb(
      op
    )}}}"
    Paint.HitSubmit(form_node_id: fid, name: n, value: v): "{\"hit_submit\":{\"form_node_id\":#{fid},\"name\":#{jq(
      n
    )},\"value\":#{jq(v)}}}"
    Paint.HitButton(name: n, value: v): "{\"hit_button\":{\"name\":#{jq(n)},\"value\":#{jq(v)}}}"
  end
  "{\"node_id\":#{hr.node_id},\"x\":#{hr.x},\"y\":#{hr.y},\"w\":#{hr.w},\"h\":#{hr.h},\"kind\":#{kind_j},\"label\":#{jq(
    hr.label
  )}}"
end

fn encode_str_list(items: List(Text)) : Text
  parts = items.map(fn(s) jq(s) end)
  "[#{parts.join(",")}]"
end

fn encode_frame_json(f: ViewerFrame) : Text
  var ts = []
  for t in f.tabs
    ts = ts.append(
      "{\"id\":#{jq(t.id)},\"title\":#{jq(t.title)},\"url\":#{jq(t.url)},\"active?\":#{jb(t.active?)}}"
    )
  end
  var bs = []
  for b in f.broken_assets
    bs = bs.append(jq(b))
  end
  cl_j = encode_str_list(f.console_logs)
  se_j = encode_str_list(f.script_errors)
  ns = f.network_stats
  ns_j = "{\"wire_bytes\":#{ns.wire_bytes},\"decoded_bytes\":#{ns.decoded_bytes},\"content_encoding\":#{jq(
    ns.content_encoding
  )},\"stylesheet_count\":#{ns.stylesheet_count},\"image_count\":#{ns.image_count},\"cache_hits\":#{ns
    .cache_hits}}"
  dl = f.display_list
  var cs = []
  for cmd in dl.commands
    cs = cs.append(encode_paint_cmd_json(cmd))
  end
  var hs = []
  for hr in dl.hit_regions
    hs = hs.append(encode_hit_region_json(hr))
  end
  var srs = []
  for sr in dl.scroll_regions
    srs = srs.append(
      "{\"node_id\":#{sr.node_id},\"x\":#{sr.x},\"y\":#{sr.y},\"w\":#{sr.w},\"h\":#{sr.h},\"content_w\":#{sr
        .content_w},\"content_h\":#{sr.content_h}}"
    )
  end
  dl_j = "{\"width\":#{dl.width},\"height\":#{dl.height},\"bg_color\":#{jq(dl.bg_color)},\"commands\":[#{cs
    .join(",")}],\"hit_regions\":[#{hs.join(",")}],\"scroll_regions\":[#{srs.join(",")}],\"has_sticky?\":#{jb(
      dl.has_sticky?
    )}}"
  "{\"active_tab_id\":#{jq(f.active_tab_id)},\"tabs\":[#{ts.join(",")}],\"url\":#{jq(f.url)},\"title\":#{jq(
    f.title
  )},\"status\":#{f.status},\"can_back?\":#{jb(f.can_back?)},\"can_forward?\":#{jb(f.can_forward?)},\"viewport_w\":#{f
    .viewport_w},\"viewport_h\":#{f.viewport_h},\"content_height\":#{f.content_height},\"scroll_y\":#{f
    .scroll_y},\"broken_assets\":[#{bs.join(",")}],\"node_count\":#{f.node_count},\"rule_count\":#{f
    .rule_count},\"box_count\":#{f.box_count},\"overflow_count\":#{f.overflow_count},\"network_stats\":#{ns_j},\"pending_stylesheets\":#{f
    .pending_stylesheets},\"pending_images\":#{f.pending_images},\"console_logs\":#{cl_j},\"script_errors\":#{se_j},\"display_list\":#{dl_j}}"
end

fn json_ok(raw: Text) : Result(Api.Response, ViewerError)
  Ok(Api.response(200, [("Content-Type", "application/json; charset=utf-8")], raw.bytes))
end

fn ensure_active_tab(db: Sqlite.Database) : Result(Text, ViewerError)
  try ensure_schema(db)
  active_opt = try get_meta(db, "active_tab_id")
  tabs = try list_tab_summaries(db, active_opt or "")
  if not tabs.empty?
    if active_opt is Some(aid) and tabs.any?(fn(t) t.id == aid end)
      return Ok(aid)
    end
    first_id = (tabs.first or TabSummary(id: "tab-1", title: "Start", url: "", active?: true)).id
    try set_meta(db, "active_tab_id", first_id)
    return Ok(first_id)
  end

  seq = try alloc_tab_seq(db)
  tab_id = "tab-#{seq}"
  v0 = Session.default_tab(1100.0, 800.0)
  ttl = if v0.doc.title.empty?: v0.state.url else: v0.doc.title
  tabs_now = [TabSummary(id: tab_id, title: ttl, url: v0.state.url, active?: true)]
  frame = to_frame(tab_id, tabs_now, v0, 0, 0)
  state_json = Json.encode(v0.state)
  frame_json = encode_frame_json(frame)
  _ = try db.run(
    "INSERT INTO browser_tabs (id, title, url, sort_order, state_json) VALUES (?, ?, ?, ?, ?)",
    [
      Sqlite.String(tab_id),
      Sqlite.String(ttl),
      Sqlite.String(v0.state.url),
      Sqlite.Integer(seq),
      Sqlite.String(state_json)
    ]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  sig = make_tabs_sig(tab_id, tabs_now)
  _ = try db.run(
    "INSERT INTO browser_tab_cache (id, tabs_sig, frame_json, inspect_json) VALUES (?, ?, ?, ?)",
    [Sqlite.String(tab_id), Sqlite.String(sig), Sqlite.String(frame_json), Sqlite.String("")]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  try set_meta(db, "active_tab_id", tab_id)
  Ok(tab_id)
end

fn save_tab_frame_json(
  db: Sqlite.Database,
  tab_id: Text,
  view: Session.PageView,
  allow_hydrate?: Bool
) : Result(Text, ViewerError)
  try ensure_schema(db)
  ttl = if view.doc.title.empty?: view.state.url else: view.doc.title
  state_json = Json.encode(view.state)
  existing = try db.query(
    "SELECT sort_order FROM browser_tabs WHERE id = ?",
    [Sqlite.String(tab_id)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  if existing.rows.empty?
    seq = try alloc_tab_seq(db)
    _ = try db.run(
      "INSERT INTO browser_tabs (id, title, url, sort_order, state_json) VALUES (?, ?, ?, ?, ?)",
      [
        Sqlite.String(tab_id),
        Sqlite.String(ttl),
        Sqlite.String(view.state.url),
        Sqlite.Integer(seq),
        Sqlite.String(state_json)
      ]
    ).map_error(fn(e) ServerError(reason: "#{e}") end)
  else
    _ = try db.run(
      "UPDATE browser_tabs SET title = ?, url = ?, state_json = ? WHERE id = ?",
      [
        Sqlite.String(ttl),
        Sqlite.String(view.state.url),
        Sqlite.String(state_json),
        Sqlite.String(tab_id)
      ]
    ).map_error(fn(e) ServerError(reason: "#{e}") end)
  end
  try set_meta(db, "active_tab_id", tab_id)
  tabs = try list_tab_summaries(db, tab_id)
  pend_css = if allow_hydrate?
    count_pending_stylesheets(view.doc, view.state, viewer_fetch_config())
  else
    0
  end
  pend_img = if allow_hydrate?
    try count_pending_images(db, view.doc, view.styles, view.state)
  else
    0
  end
  frame = to_frame(tab_id, tabs, view, pend_css, pend_img)
  frame_json = encode_frame_json(frame)
  sig = make_tabs_sig(tab_id, tabs)
  _ = try db.run(
    "INSERT INTO browser_tab_cache (id, tabs_sig, frame_json, inspect_json) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET tabs_sig = excluded.tabs_sig, frame_json = excluded.frame_json, inspect_json = excluded.inspect_json",
    [Sqlite.String(tab_id), Sqlite.String(sig), Sqlite.String(frame_json), Sqlite.String("")]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  Ok(frame_json)
end

fn save_tab_view_for(
  db: Sqlite.Database,
  tab_id: Text,
  view: Session.PageView,
  allow_hydrate?: Bool
) : Result(Api.Response, ViewerError)
  frame_json = try save_tab_frame_json(db, tab_id, view, allow_hydrate?)
  json_ok(frame_json)
end

fn load_tab_state_for(db: Sqlite.Database, tab_id: Text) : Result(Session.TabState, ViewerError)
  rows = try db.query("SELECT state_json FROM browser_tabs WHERE id = ?", [Sqlite.String(tab_id)])
    .map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None: Error(BadAction(reason: "tab '#{tab_id}' not found"))
    Some(row):
      case sql_text(row.first)
        Some(raw_json): Json.decode[Session.TabState](raw_json).map_error(
          fn(e) ServerError(reason: "corrupt tab state: #{e.to_text}") end
        )
        None: Error(ServerError(reason: "unexpected sqlite value in browser_tabs.state_json"))
      end
  end
end

fn load_cached_frame_json(db: Sqlite.Database, tab_id: Text) : Result(
  Option((Text, Text)),
  ViewerError
)
  rows = try db.query(
    "SELECT tabs_sig, frame_json FROM browser_tab_cache WHERE id = ?",
    [Sqlite.String(tab_id)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None: Ok(None)
    Some(row):
      sig = sql_text(row.get(0)) or ""
      fj = sql_text(row.get(1)) or ""
      if fj.empty?: Ok(None) else: Ok(Some((sig, fj)))
  end
end

fn load_cached_frame(db: Sqlite.Database, tab_id: Text) : Result(Option(ViewerFrame), ViewerError)
  case try load_cached_frame_json(db, tab_id)
    None: Ok(None)
    Some((_, raw_json)):
      case Json.decode[ViewerFrame](raw_json)
        Ok(f): Ok(Some(f))
        Error(_): Ok(None)
      end
  end
end

fn load_cached_inspect_json(db: Sqlite.Database, tab_id: Text) : Result(Option(Text), ViewerError)
  rows = try db.query(
    "SELECT inspect_json FROM browser_tab_cache WHERE id = ?",
    [Sqlite.String(tab_id)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None: Ok(None)
    Some(row):
      case sql_text(row.first)
        Some(raw_json) if not raw_json.empty?: Ok(Some(raw_json))
        Some(_) | None: Ok(None)
      end
  end
end

## Serves the thin zero-dependency `<canvas>` viewer HTML page.
fn home() : Api.Response
  Api.html_response(200, Ui.viewer_html())
end

## Lists all open browser tabs.
fn get_tabs(db: Sqlite.Database) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  tabs = try list_tab_summaries(db, active_id)
  json_ok(Json.encode(tabs))
end

## Returns the active tab's rendered `ViewerFrame`.
fn get_state(db: Sqlite.Database) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  tabs = try list_tab_summaries(db, active_id)
  cur_sig = make_tabs_sig(active_id, tabs)
  if try load_cached_frame_json(db, active_id) is Some((sig, raw_json))
    if sig == cur_sig
      return json_ok(raw_json)
    end
    if Json.decode[ViewerFrame](raw_json) is Ok(cached)
      var updated = cached
      updated.active_tab_id = active_id
      updated.tabs = tabs
      upd_json = encode_frame_json(updated)
      _ = try db.run(
        "UPDATE browser_tab_cache SET tabs_sig = ?, frame_json = ? WHERE id = ?",
        [Sqlite.String(cur_sig), Sqlite.String(upd_json), Sqlite.String(active_id)]
      ).map_error(fn(e) ServerError(reason: "#{e}") end)
      return json_ok(upd_json)
    end
  end
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)
  save_tab_view_for(db, active_id, view, false)
end

fn empty_tab_state(viewport_w: Float, viewport_h: Float) : Session.TabState
  Session.TabState(
    url: "",
    status: 200,
    content_type: "text/html",
    html: "",
    mutated_doc: None,
    js_state: Js.empty_state(),
    stylesheets: [],
    images: [],
    broken_assets: [],
    network_stats: Session.empty_network_stats(),
    cookies: Cookie.empty(),
    back_stack: [],
    forward_stack: [],
    form_values: {},
    checked_boxes: [],
    open_details: [],
    viewport_w: viewport_w,
    viewport_h: viewport_h,
    scroll_y: 0.0,
    loaded_fonts: [],
    container_scrolls: {}
  )
end

fn resolve_viewer_url(base_raw: Text, raw_url: Text) : Result(Url.Url, Text)
  trimmed = raw_url.trim
  return Error("empty URL") if trimmed.empty?
  if trimmed.starts_with?("http://") or
    trimmed.starts_with?("https://") or
    trimmed.starts_with?("about:")
    Url.parse(trimmed)
  else if base_raw.starts_with?("http://") or base_raw.starts_with?("https://")
    if trimmed.starts_with?("/") or
      trimmed.starts_with?("?") or
      trimmed.starts_with?("#") or
      trimmed.starts_with?("./") or
      trimmed.starts_with?("../")
      base = try Url.parse(base_raw)
      Url.resolve(base, trimmed)
    else if trimmed.contains?(".")
      Url.parse("https://#{trimmed}")
    else
      base = try Url.parse(base_raw)
      Url.resolve(base, trimmed)
    end
  else
    Url.parse("https://#{trimmed}")
  end
end

fn same_viewer_doc_fragment?(cur_raw: Text, target: Url.Url) : Bool
  return false if cur_raw.empty? or target.fragment.empty?
  case Url.parse(cur_raw)
    Error(_): false
    Ok(cur): cur.scheme == target.scheme and
      cur.host == target.host and
      cur.port == target.port and
      cur.path == target.path and
      cur.query == target.query
  end
end

struct JsInitState
  doc: Dom.Document
  mutated_doc: Option(Dom.Document)
  js_state: Js.JsState
  form_values: Map(Text, Text)
  checked_boxes: List(Int)
  html: Text
end

fn init_page_scripts(
  db: Sqlite.Database,
  network: Network,
  jar0: Cookie.CookieJar,
  final_u: Url.Url,
  is_html: Bool,
  page_html: Text,
  doc: Dom.Document,
  final_url_s: Text,
  revalidate?: Bool,
  cfg: Net.FetchConfig,
  crc_tbl0: Option(Gzip.CrcTables)
) : Result((JsInitState, Cookie.CookieJar, Int), ViewerError)
  if not is_html or page_html.byte_count > 65536
    return Ok((
      JsInitState(
        doc: doc,
        mutated_doc: None,
        js_state: Js.empty_state(),
        form_values: {},
        checked_boxes: [],
        html: page_html
      ),
      jar0,
      0
    ))
  end
  entries = Dom.script_entries(doc)
  has_src? = entries.any?(fn(e) e.src is Some(_) end)
  if not has_src? and not Js.has_page_scripts?(page_html)
    return Ok((
      JsInitState(
        doc: doc,
        mutated_doc: None,
        js_state: Js.empty_state(),
        form_values: {},
        checked_boxes: [],
        html: page_html
      ),
      jar0,
      0
    ))
  end
  var cur_jar = jar0
  var cur_tbl = crc_tbl0
  var ext_map = {}
  var js_cache_hits = 0
  var js_count = 0
  var total_js_bytes = 0
  for entry in entries
    if entry.src is Some(raw_src)
      src = raw_src.trim
      continue if src.empty? or ext_map.get(src) is Some(_)
      break if js_count >= 6
      rem = 98304 - total_js_bytes
      break if rem <= 0
      case Url.resolve(final_u, src)
        Error(_): js_count += 1
        Ok(js_u):
          continue if js_u.scheme != "http" and js_u.scheme != "https"
          js_count += 1
          abs_js = Url.to_text(js_u)
          cached_opt = try cache_get(db, abs_js, "js")
          served_direct? = case cached_opt
            Some(_) if not revalidate?: true
            Some(_) | None: false
          end
          if served_direct?
            ce = cached_opt or Net.CachedHttpAsset(etag: "", last_modified: "", body: "")
            total_js_bytes += ce.body.byte_count
            ext_map = ext_map.set(src, ce.body)
            js_cache_hits += 1
          else
            cap = if 32768 < rem: 32768 else: rem
            (f_res, nj, ntbl) = Net.fetch_one_script_conditional(
              network,
              cur_jar,
              final_u,
              src,
              cached_opt,
              cap,
              cfg,
              cur_tbl
            )
            cur_jar = nj
            cur_tbl = ntbl
            if f_res is Ok(fs)
              total_js_bytes += fs.bytes
              ext_map = ext_map.set(src, fs.code)
              if fs.from_cache?
                js_cache_hits += 1
              end
              _ = try cache_put(db, abs_js, "js", fs.etag, fs.last_modified, fs.code)
            end
          end
      end
    end
  end
  var ordered_scripts = []
  for entry in entries
    if entry.inline_code is Some(code)
      ordered_scripts = ordered_scripts.append(code)
    else if entry.src is Some(raw_src)
      if ext_map.get(raw_src.trim) is Some(code)
        ordered_scripts = ordered_scripts.append(code)
      end
    end
  end
  if ordered_scripts.empty? and not Js.has_page_scripts?(page_html)
    return Ok((
      JsInitState(
        doc: doc,
        mutated_doc: None,
        js_state: Js.empty_state(),
        form_values: {},
        checked_boxes: [],
        html: page_html
      ),
      cur_jar,
      js_cache_hits
    ))
  end
  r0 = Js.run_scripts_with_fetch(
    doc,
    final_url_s,
    ordered_scripts,
    {},
    [],
    true,
    Js.viewer_config()
  )
  jres = Session.drain_session_fetches(network, final_url_s, cur_jar, cfg, Js.viewer_config(), r0)
  mut_opt = if jres.doc_mutated?: Some(jres.doc) else: None
  h_out = if jres.doc_mutated?: Dom.to_html(jres.doc) else: page_html
  Ok((
    JsInitState(
      doc: jres.doc,
      mutated_doc: mut_opt,
      js_state: jres.state,
      form_values: jres.form_values,
      checked_boxes: jres.checked_boxes,
      html: h_out
    ),
    cur_jar,
    js_cache_hits
  ))
end

fn viewer_navigate(
  db: Sqlite.Database,
  network: Network,
  base_state: Session.TabState,
  raw_url: Text,
  push_history?: Bool,
  revalidate?: Bool
) : Result(Session.PageView, ViewerError)
  try ensure_schema(db)
  target = try resolve_viewer_url(base_state.url, raw_url).map_error(fn(e) BadAction(reason: e) end)
  if target.scheme == "about" or (
    not revalidate? and
      not base_state.html.empty? and
      same_viewer_doc_fragment?(base_state.url, target)
  )
    return Session.navigate_with_config(network, base_state, raw_url, viewer_fetch_config())
      .map_error(fn(e) BadAction(reason: e) end)
  end

  cfg = viewer_fetch_config()
  var next_back = base_state.back_stack
  var next_fwd = base_state.forward_stack
  if push_history? and not base_state.url.empty?
    prev_title = Session.extract_title_fast(base_state.html)
    cur_t = if prev_title.empty?: base_state.url else: prev_title
    next_back = next_back.append(Session.HistoryEntry(url: base_state.url, title: cur_t))
    next_fwd = []
  end

  ref_opt = if base_state.url.starts_with?("http"): Some(base_state.url) else: None
  (raw_resp, jar1) = try Net.fetch_raw(
    network,
    base_state.cookies,
    "GET",
    target,
    None,
    ref_opt,
    [],
    cfg,
    "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8"
  ).map_error(fn(e) BadAction(reason: e) end)
  raw_ce_hdr = Session.header_value(raw_resp.headers, "Content-Encoding")
  low_ce = (raw_ce_hdr or "").trim.ascii_lowercase
  ce_label = if low_ce.empty?: "identity" else: low_ce
  wire_len = raw_resp.body.size
  req_u = Url.to_request_url(raw_resp.final_url)
  ct = (Session.header_value(raw_resp.headers, "Content-Type") or "text/html").ascii_lowercase
  html_hint? = ct.contains?("html") or ct.contains?("xhtml") or ct.contains?("xml")
  use_gzip_prefix? = if html_hint? and (low_ce == "gzip" or low_ce == "x-gzip")
    case Gzip.gzip_isize_hint(raw_resp.body)
      Some(hint): hint > 163840 and hint <= cfg.max_decompressed_bytes
      None: false
    end
  else
    false
  end
  (decoded_body, full_decoded_bytes, crc_tbl) = if use_gzip_prefix?
    (pref, full_n) = try Gzip.decompress_gzip_prefix(raw_resp.body, 131072).map_error(
      fn(e) BadAction(reason: "decompression failed for #{req_u}: #{e}") end
    )
    (pref, full_n, None)
  else
    (dec_all, next_tbl) = try Net.decompress_http_all(
      raw_ce_hdr,
      raw_resp.body,
      cfg.max_decompressed_bytes,
      None
    ).map_error(fn(e) BadAction(reason: "decompression failed for #{req_u}: #{e}") end)
    (dec_all, dec_all.size, next_tbl)
  end
  var final_u = raw_resp.final_url
  if final_u.fragment.empty? and not target.fragment.empty?
    final_u.fragment = target.fragment
  end
  raw_text = Url.lossy_utf8(decoded_body)
  is_html = ct.contains?("html") or
    ct.contains?("xhtml") or
    ct.contains?("xml") or
    raw_text.trim_start.starts_with?("<")
  large_page? = is_html and full_decoded_bytes > 131072
  page_html = if is_html
    limit_b = if large_page?: 131072 else: 131072
    Html.trim_to_parse_window(raw_text, limit_b)
  else
    "<html><head><title>#{Url.to_text(final_u)}</title></head><body><pre>#{raw_text}</pre></body></html>"
  end
  doc = if large_page?: Html.parse_with_limits(page_html, 131072, 1600) else: Html.parse(page_html)

  var sheets = []
  var broken_css = []
  var cur_jar = jar1
  var cur_tbl = crc_tbl
  var total_css_bytes = 0
  var css_count = 0
  var cache_hits = 0

  if page_html.byte_count <= 49152
    for href in Dom.stylesheet_hrefs(doc)
      break if css_count >= cfg.max_stylesheets
      rem = cfg.max_total_stylesheet_bytes - total_css_bytes
      break if rem <= 0
      case Url.resolve(final_u, href)
        Error(_): broken_css = broken_css.append(href)
        Ok(css_u):
          continue if css_u.scheme != "http" and css_u.scheme != "https"
          css_count += 1
          abs_css = Url.to_text(css_u)
          cached_opt = try cache_get(db, abs_css, "css")
          served_direct? = case cached_opt
            Some(_) if not revalidate?: true
            Some(_) | None: false
          end
          if served_direct?
            ce = cached_opt or Net.CachedHttpAsset(etag: "", last_modified: "", body: "")
            total_css_bytes += ce.body.byte_count
            sheets = sheets.append((abs_css, ce.body))
            cache_hits += 1
          else
            cap = if cfg.max_stylesheet_bytes < rem: cfg.max_stylesheet_bytes else: rem
            (f_res, nj, ntbl) = Net.fetch_one_stylesheet_conditional(
              network,
              cur_jar,
              final_u,
              href,
              cached_opt,
              cap,
              cfg,
              cur_tbl
            )
            cur_jar = nj
            cur_tbl = ntbl
            case f_res
              Ok(fc):
                total_css_bytes += fc.css.byte_count
                sheets = sheets.append((fc.url, fc.css))
                if fc.from_cache?
                  cache_hits += 1
                end
                _ = try cache_put(db, abs_css, "css", fc.etag, fc.last_modified, fc.css)
              Error(bad):
                if bad != "skip non-HTTP stylesheet" and not bad.starts_with?("too_large:")
                  broken_css = broken_css.append(abs_css)
                end
            end
          end
      end
    end
  end

  # Attach any already-cached external images synchronously in Phase 1 (0 network, 0 decode)!
  var cached_imgs = []
  var seen_img_srcs = {}
  has_img_cache? = if is_html: (try get_meta(db, "has_img_cache")) == Some("1") else: false
  if is_html and has_img_cache?
    var probed = 0
    for raw_src in Dom.image_srcs(doc)
      break if cached_imgs.size >= 8 or probed >= 16
      src = raw_src.trim
      continue if src.empty? or seen_img_srcs.has?(src)
      low_s = src.ascii_lowercase
      continue if low_s.starts_with?("data:")
      continue if not Dom.supported_image_url?(src)
      if Url.resolve(final_u, src) is Ok(img_u)
        continue if img_u.scheme != "http" and img_u.scheme != "https"
        continue if unsupported_ext?(img_u.path)
        seen_img_srcs = seen_img_srcs.set(src, true)
        probed += 1
        abs_img = Url.to_text(img_u)
        if (try cache_get(db, abs_img, "img")) is Some(ca)
          if Json.decode[Paint.LoadedImage](ca.body) is Ok(asset)
            cached_imgs = cached_imgs.append(Session.CachedImage(src: src, asset: asset))
            cache_hits += 1
          end
        end
      end
    end
  end

  (jinit, cur_jar2, js_hits) = try init_page_scripts(
    db,
    network,
    cur_jar,
    final_u,
    is_html,
    page_html,
    doc,
    Url.to_text(final_u),
    revalidate?,
    cfg,
    cur_tbl
  )
  stats = Session.NetworkStats(
    wire_bytes: wire_len,
    decoded_bytes: full_decoded_bytes,
    content_encoding: ce_label,
    stylesheet_count: sheets.size,
    image_count: cached_imgs.size,
    cache_hits: cache_hits + js_hits
  )
  next_st = Session.TabState(
    url: Url.to_text(final_u),
    status: raw_resp.status,
    content_type: ct,
    html: jinit.html,
    mutated_doc: jinit.mutated_doc,
    js_state: jinit.js_state,
    stylesheets: sheets,
    images: cached_imgs,
    broken_assets: broken_css,
    network_stats: stats,
    cookies: cur_jar2,
    back_stack: next_back,
    forward_stack: next_fwd,
    form_values: jinit.form_values,
    checked_boxes: jinit.checked_boxes,
    open_details: Dom.initial_open_details(jinit.doc),
    viewport_w: base_state.viewport_w,
    viewport_h: base_state.viewport_h,
    scroll_y: 0.0,
    loaded_fonts: [],
    container_scrolls: {}
  )
  view0 = Session.render_with_doc(next_st, jinit.doc)
  if not final_u.fragment.empty?
    if Session.find_anchor_y(view0, final_u.fragment) is Some(ay)
      var upd = view0
      var ust = upd.state
      ust.scroll_y = ay
      upd.state = ust
      return Ok(upd)
    end
  end
  Ok(view0)
end

## Creates a new tab (up to 12 open tabs), switches to it, and navigates to optional `input.url`.
fn post_tab_new(db: Sqlite.Database, network: Network, input: NewTabInput) : Result(
  Api.Response,
  ViewerError
)
  try ensure_schema(db)
  existing = try list_tab_summaries(db, "")
  if existing.size >= 12
    return Error(BadAction(reason: "maximum 12 open tabs allowed"))
  end
  seq = try alloc_tab_seq(db)
  new_id = "tab-#{seq}"
  hydrate? = case input.url
    Some(raw) if not raw.trim.empty?: true
    Some(_) | None: false
  end
  next_view = case input.url
    Some(raw) if not raw.trim.empty?: try viewer_navigate(
      db,
      network,
      empty_tab_state(1100.0, 800.0),
      raw,
      false,
      false
    )
    Some(_) | None: Session.default_tab(1100.0, 800.0)
  end
  save_tab_view_for(db, new_id, next_view, hydrate?)
end

## Switches active tab to `input.id` and returns its rendered frame.
fn post_tab_switch(db: Sqlite.Database, input: TabIdInput) : Result(Api.Response, ViewerError)
  try ensure_schema(db)
  _ = try load_tab_state_for(db, input.id)
  try set_meta(db, "active_tab_id", input.id)
  get_state(db)
end

## Closes tab `input.id`, activates a remaining tab (or opens a fresh start tab), and returns its frame.
fn post_tab_close(db: Sqlite.Database, input: TabIdInput) : Result(Api.Response, ViewerError)
  cur_active = try ensure_active_tab(db)
  _ = try db.run("DELETE FROM browser_tabs WHERE id = ?", [Sqlite.String(input.id)]).map_error(
    fn(e) ServerError(reason: "#{e}") end
  )
  _ = try db.run("DELETE FROM browser_tab_cache WHERE id = ?", [Sqlite.String(input.id)]).map_error(
    fn(e) ServerError(reason: "#{e}") end
  )
  if cur_active == input.id
    try set_meta(db, "active_tab_id", "")
  end
  get_state(db)
end

## Navigates the active tab to `input.url`.
fn post_navigate(db: Sqlite.Database, network: Network, input: NavInput) : Result(
  Api.Response,
  ViewerError
)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  view = try viewer_navigate(db, network, st, input.url, true, false)
  save_tab_view_for(db, active_id, view, true)
end

## Hit-tests `(x, y)` on the active tab display list and navigates, toggles checkboxes/details, or submits forms.
fn post_click(db: Sqlite.Database, network: Network, input: ClickInput) : Result(
  Api.Response,
  ViewerError
)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  cfg = viewer_fetch_config()
  if try load_cached_frame_json(db, active_id) is Some((_, raw_json))
    if Json.decode[ViewerFrame](raw_json) is Ok(cached_frame)
      case Paint.hit_test(cached_frame.display_list, input.x, input.y)
        None: return get_state(db)
        Some(hr):
          case hr.kind
            Paint.HitLink(href: href):
              if st.js_state.listeners.empty?
                next_view = try viewer_navigate(db, network, st, href, true, false)
                return save_tab_view_for(db, active_id, next_view, true)
              end
            Paint.HitInput(name: _, input_type: _, value: _, placeholder: _): return get_state(db)
            Paint.HitButton(name: _, value: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint
              .HitToggleDetails(details_node_id: _, open?: _) | Paint.HitSubmit(
                form_node_id: _,
                name: _,
                value: _
              ): Unit
          end
      end
    end
  end
  view = Session.render_state(st)
  (next_view, _) = try Session.click_at_with_config(network, view, input.x, input.y, cfg).map_error(
    fn(e) BadAction(reason: e) end
  )
  save_tab_view_for(db, active_id, next_view, true)
end

## Updates an input box value in the active tab's form state.
fn post_input(db: Sqlite.Database, input: InputUpdate) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)
  next_view = Session.set_input_value(view, input.node_id, input.value)
  save_tab_view_for(db, active_id, next_view, false)
end

## Submits a form on the active tab.
fn post_submit(db: Sqlite.Database, network: Network, input: SubmitInput) : Result(
  Api.Response,
  ViewerError
)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)
  next_view = try Session.submit_form_with_config(
    network,
    view,
    input.form_node_id,
    None,
    None,
    viewer_fetch_config()
  ).map_error(fn(e) BadAction(reason: e) end)
  save_tab_view_for(db, active_id, next_view, true)
end

## Navigates backward in active tab history.
fn post_back(db: Sqlite.Database, network: Network) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  next_view = try Session.back_with_config(network, st, viewer_fetch_config()).map_error(
    fn(e) BadAction(reason: e) end
  )
  save_tab_view_for(db, active_id, next_view, true)
end

## Navigates forward in active tab history.
fn post_forward(db: Sqlite.Database, network: Network) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  next_view = try Session.forward_with_config(network, st, viewer_fetch_config()).map_error(
    fn(e) BadAction(reason: e) end
  )
  save_tab_view_for(db, active_id, next_view, true)
end

## Reloads the active tab URL with conditional cache revalidation (`304 Not Modified`).
fn post_reload(db: Sqlite.Database, network: Network) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  next_view = if st.url.starts_with?("http")
    try viewer_navigate(db, network, st, st.url, false, true)
  else
    try Session.reload_with_config(network, st, viewer_fetch_config()).map_error(
      fn(e) BadAction(reason: e) end
    )
  end
  save_tab_view_for(db, active_id, next_view, true)
end

## Hydrates deferred external CSS stylesheets with compaction & SQLite caching, splitting large cold fetches across calls.
fn post_load_stylesheets(db: Sqlite.Database, network: Network) : Result(Api.Response, ViewerError)
  try ensure_schema(db)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  if not st.url.starts_with?("http")
    return get_state(db)
  end
  base_url = try Url.parse(st.url).map_error(fn(e) BadAction(reason: e) end)
  doc = Session.doc_of_state(st)
  css_cfg = viewer_stylesheet_config()
  pending_urls = collect_pending_stylesheet_urls(doc, st, css_cfg)
  if pending_urls.empty?
    return get_state(db)
  end

  var new_sheets = []
  var broken_css = []
  var cur_jar = st.cookies
  var cur_tbl = None
  var total_css_bytes = 0
  for (_, existing_css) in st.stylesheets
    total_css_bytes += existing_css.byte_count
  end
  var new_cache_hits = 0
  var cold_cached = 0
  var cold_raw_bytes = 0

  for abs_css in pending_urls
    cached_opt = try cache_get(db, abs_css, "css")
    if cached_opt is Some(ca)
      new_sheets = new_sheets.append((abs_css, ca.body))
      total_css_bytes += ca.body.byte_count
      new_cache_hits += 1
      continue
    end
    rem = css_cfg.max_total_stylesheet_bytes - total_css_bytes
    break if rem <= 0
    cap = if css_cfg.max_stylesheet_bytes < rem: css_cfg.max_stylesheet_bytes else: rem
    (f_res, nj, ntbl) = Net.fetch_one_stylesheet_conditional(
      network,
      cur_jar,
      base_url,
      abs_css,
      None,
      cap,
      css_cfg,
      cur_tbl
    )
    cur_jar = nj
    cur_tbl = ntbl
    case f_res
      Ok(fc):
        raw_len = fc.css.byte_count
        comp = Css.compact_stylesheet(fc.css, st.viewport_w)
        total_css_bytes += comp.byte_count
        _ = try cache_put(db, abs_css, "css", fc.etag, fc.last_modified, comp)
        if comp.byte_count <= 262144
          cold_cached += 1
          cold_raw_bytes += raw_len
        end
        if st.html.byte_count > 49152 and cold_raw_bytes > 49152
          return get_state(db)
        end
        new_sheets = new_sheets.append((abs_css, comp))
      Error(bad):
        if bad != "skip non-HTTP stylesheet"
          broken_css = broken_css.append(abs_css)
        end
    end
  end

  if st.html.byte_count > 49152 and cold_cached > 0
    return get_state(db)
  end

  all_sheets = st.stylesheets.concat(new_sheets)
  all_broken = st.broken_assets.concat(broken_css)
  var next_st = st
  next_st.stylesheets = all_sheets
  next_st.broken_assets = all_broken
  next_st.cookies = cur_jar
  next_st.network_stats = Session.NetworkStats(
    wire_bytes: st.network_stats.wire_bytes,
    decoded_bytes: st.network_stats.decoded_bytes,
    content_encoding: st.network_stats.content_encoding,
    stylesheet_count: all_sheets.size,
    image_count: st.network_stats.image_count,
    cache_hits: st.network_stats.cache_hits + new_cache_hits
  )
  next_view = Session.render_with_doc(next_st, doc)
  save_tab_view_for(db, active_id, next_view, true)
end

fn css_has_non_data_url?(raw: Text) : Bool
  return false if not raw.contains?("url(") and not raw.contains?("URL(")
  for seg in raw.ascii_lowercase.split("url(").drop(1)
    t = seg.trim_start
    s = if t.starts_with?("\"") or t.starts_with?("'")
      bs = t.bytes
      (bs.slice(1, bs.size).decode_utf8 or "").trim_start
    else
      t
    end
    if not s.starts_with?("data:") and not s.starts_with?(")")
      return true
    end
  end
  false
end

fn collect_bg_urls_if_needed(doc: Dom.Document, st: Session.TabState) : List(Text)
  dom_count = if st.html.contains?("<img") or st.html.contains?("<IMG")
    Dom.image_srcs(doc).size
  else
    0
  end
  return [] if dom_count >= 8
  has_url? = css_has_non_data_url?(st.html) or
    st.stylesheets.any?(fn(s) css_has_non_data_url?(s.1) end)
  return [] if not has_url?
  summary = Style.analyze_doc(doc)
  ptags = summary.present_tags
  pclasses = summary.present_classes
  pids = summary.present_ids
  pattrs = summary.present_attrs
  var author_sheets = []
  for (_, css_text) in st.stylesheets
    author_sheets = author_sheets.append(
      Css.parse_stylesheet_for_doc(css_text, st.viewport_w, ptags, pclasses, pids, pattrs)
    )
  end
  for inline_css in Dom.style_texts(doc)
    author_sheets = author_sheets.append(
      Css.parse_stylesheet_for_doc(inline_css, st.viewport_w, ptags, pclasses, pids, pattrs)
    )
  end
  styles = Style.compute_styles_with_summary(doc, summary, author_sheets)
  Style.collect_bg_image_urls(styles)
end

## Hydrates deferred external PNG/JPEG/SVG images for the active tab using SQLite HTTP cache & multi-batch conditional fetch.
fn post_load_images(db: Sqlite.Database, network: Network) : Result(Api.Response, ViewerError)
  try ensure_schema(db)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  if not st.url.starts_with?("http")
    return get_state(db)
  end
  base_url = try Url.parse(st.url).map_error(fn(e) BadAction(reason: e) end)
  doc = Session.doc_of_state(st)
  bg_urls = collect_bg_urls_if_needed(doc, st)
  pending_srcs = try collect_pending_image_srcs(db, doc, bg_urls, st)
  if pending_srcs.empty?
    return save_tab_view_for(db, active_id, Session.render_with_doc(st, doc), true)
  end

  cfg = viewer_image_config()
  batch_limit = if st.html.byte_count > 49152: 2 else: 3
  rem_slots = 8 - st.images.size
  var new_imgs = []
  var broken_imgs = []
  var cur_jar = st.cookies
  var cur_tbl = None
  var fetched_cnt = 0
  var heavy_raster = 0
  var total_dec = 0
  var new_cache_hits = 0
  var cold_cached = 0

  for raw_src in pending_srcs
    break if new_imgs.size >= rem_slots
    src = raw_src.trim
    if Url.resolve(base_url, src) is Ok(img_u)
      abs_img = Url.to_text(img_u)
      if (try cache_get(db, abs_img, "img_skip")) is Some(_)
        continue
      end
      cached_opt = try cache_get(db, abs_img, "img")
      if cached_opt is Some(ca)
        if Json.decode[Paint.LoadedImage](ca.body) is Ok(asset)
          new_imgs = new_imgs.append(Session.CachedImage(src: src, asset: asset))
          new_cache_hits += 1
          continue
        end
      end
      break if fetched_cnt >= batch_limit or
        heavy_raster >= 1 or (fetched_cnt >= 1 and total_dec >= 12000)
      rem = cfg.max_total_image_bytes - total_dec
      break if rem <= 0
      cap = if cfg.max_image_bytes < rem: cfg.max_image_bytes else: rem
      (f_res, nj, ntbl) = Net.fetch_one_image_conditional(
        network,
        cur_jar,
        base_url,
        src,
        None,
        cap,
        cfg,
        cur_tbl
      )
      cur_jar = nj
      cur_tbl = ntbl
      case f_res
        Ok((fi, dec_len)):
          fetched_cnt += 1
          total_dec += dec_len
          case fi.asset
            Paint.ImgRaster(width: rw, height: rh, rgba_b64: _):
              if rw * rh >= 3000
                heavy_raster += 1
              end
            Paint.ImgSvg(xml: _): Unit
          end
          new_imgs = new_imgs.append(Session.CachedImage(src: src, asset: fi.asset))
          enc_asset = Json.encode(fi.asset)
          _ = try cache_put(db, abs_img, "img", fi.etag, fi.last_modified, enc_asset)
          if enc_asset.byte_count <= 262144
            cold_cached += 1
          end
        Error(bad):
          if not bad.starts_with?("skip ") and bad != "image body too large"
            broken_imgs = broken_imgs.append(src)
            if st.html.byte_count > 49152
              break
            end
          else
            _ = try cache_put(db, abs_img, "img_skip", "", "", "SKIP")
            fetched_cnt += 1
            cold_cached += 1
          end
      end
    else
      broken_imgs = broken_imgs.append(src)
      if st.html.byte_count > 49152
        break
      end
    end
  end

  if st.html.byte_count > 49152 and cold_cached > 0
    return get_state(db)
  end

  if new_imgs.empty? and broken_imgs.empty?
    rem_srcs = try collect_pending_image_srcs(db, doc, bg_urls, st)
    rem_cap = 8 - st.images.size
    rem_pend = if rem_srcs.size > rem_cap: rem_cap else: rem_srcs.size
    if try load_cached_frame(db, active_id) is Some(cf)
      var upd_f = cf
      upd_f.pending_stylesheets = count_pending_stylesheets(doc, st, viewer_fetch_config())
      upd_f.pending_images = rem_pend
      upd_json = encode_frame_json(upd_f)
      _ = try db.run(
        "UPDATE browser_tab_cache SET frame_json = ? WHERE id = ?",
        [Sqlite.String(upd_json), Sqlite.String(active_id)]
      ).map_error(fn(e) ServerError(reason: "#{e}") end)
      return json_ok(upd_json)
    end
  end

  all_imgs = st.images.concat(new_imgs)
  all_broken = st.broken_assets.concat(broken_imgs)
  var next_st = st
  next_st.images = all_imgs
  next_st.broken_assets = all_broken
  next_st.cookies = cur_jar
  next_st.network_stats = Session.NetworkStats(
    wire_bytes: st.network_stats.wire_bytes,
    decoded_bytes: st.network_stats.decoded_bytes,
    content_encoding: st.network_stats.content_encoding,
    stylesheet_count: st.network_stats.stylesheet_count,
    image_count: all_imgs.size,
    cache_hits: st.network_stats.cache_hits + new_cache_hits
  )
  next_view = Session.render_with_doc(next_st, doc)
  save_tab_view_for(db, active_id, next_view, true)
end

## Resizes the virtual viewport of the active tab and re-runs media queries + layout without network access.
fn post_resize(db: Sqlite.Database, input: ResizeInput) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  w = if input.width > 120.0: input.width else: 120.0
  h = if input.height > 120.0: input.height else: 120.0
  next_view = Session.resize(st, w, h)
  save_tab_view_for(db, active_id, next_view, false)
end

## Returns the active (or `?tab=`) tab's interactive `Session.AgentSnapshot` as JSON or `?format=text`.
fn get_snapshot(req: Api.Request, db: Sqlite.Database) : Result(Api.Response, ViewerError)
  tab_id = case req.query_param("tab")
    Some(tid) if not tid.trim.empty?: tid.trim
    Some(_) | None: try ensure_active_tab(db)
  end
  st = try load_tab_state_for(db, tab_id)
  snap = Session.agent_snapshot(Session.render_state(st))
  fmt = (req.query_param("format") or "").ascii_lowercase
  if fmt == "text"
    Ok(
      Api.response(
        200,
        [("Content-Type", "text/plain; charset=utf-8")],
        Session.format_agent_snapshot(snap).bytes
      )
    )
  else
    json_ok(Json.encode(snap))
  end
end

## Executes an agent ref action (`click_ref`, `type_ref`, `select_ref`, `scroll`, `back`, `forward`, `reload`, `navigate`).
fn post_act(db: Sqlite.Database, network: Network, input: ActInput) : Result(
  Api.Response,
  ViewerError
)
  act = input.action.trim.ascii_lowercase
  if act == "back"
    return post_back(db, network)
  else if act == "forward"
    return post_forward(db, network)
  else if act == "reload"
    return post_reload(db, network)
  else if act == "navigate"
    raw_u = try input.url.or_fail(BadAction(reason: "missing url"))
    return post_navigate(db, network, NavInput(url: raw_u))
  else if act == "eval_js"
    raw_c = try (
      case input.code
        Some(c): Some(c)
        None: input.text
      end
    ).or_fail(BadAction(reason: "missing code for eval_js"))
    (_, jres, frame_json) = try eval_on_active_tab(db, network, raw_c)
    if jres.error is Some(err)
      return Error(BadAction(reason: err))
    end
    return json_ok(frame_json)
  end

  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)

  if act == "scroll"
    next_y = case input.scroll_y
      Some(y): if y > 0.0: y else: 0.0
      None:
        cand = st.scroll_y + (input.delta_y or 0.0)
        if cand > 0.0: cand else: 0.0
    end
    var upd_st = st
    upd_st.scroll_y = next_y
    return save_tab_view_for(db, active_id, Session.render_with_doc(upd_st, view.doc), true)
  end

  want_ref = try input.ref_id.or_fail(BadAction(reason: "missing ref_id for '#{input.action}'"))
  snap = Session.agent_snapshot(view)
  r = try snap.refs.find(fn(item) item.ref_id == want_ref end).or_fail(
    BadAction(reason: "unknown ref_id #{want_ref}")
  )

  if act == "click_ref"
    if r.role == "link" and not Js.has_click_handler?(view.doc, view.state.js_state, r.node_id)
      if r.href is Some(href)
        next_view = try viewer_navigate(db, network, st, href, true, false)
        return save_tab_view_for(db, active_id, next_view, true)
      end
    end
    cx = r.x + r.w / 2.0
    cy = r.y + r.h / 2.0
    (next_view, _) = try Session.click_at_with_config(network, view, cx, cy, viewer_fetch_config())
      .map_error(fn(e) BadAction(reason: e) end)
    return save_tab_view_for(db, active_id, next_view, true)
  else if act == "type_ref"
    val = input.text or (input.value or "")
    next_view = Session.set_input_value(view, r.node_id, val)
    return save_tab_view_for(db, active_id, next_view, false)
  else if act == "select_ref"
    val_opt = case input.value
      Some(v): Some(v)
      None: input.text
    end
    val_or_lbl = try val_opt.or_fail(BadAction(reason: "missing value"))
    if Dom.tag_of(view.doc, r.node_id) != Some("select")
      return Error(BadAction(reason: "ref #{want_ref} is not a <select>"))
    end
    opts = Dom.select_options(view.doc, r.node_id)
    q_low = val_or_lbl.trim.ascii_lowercase
    var chosen = None
    for (ov, _, _) in opts
      if ov == val_or_lbl
        chosen = Some(ov)
        break
      end
    end
    if chosen is None
      for (ov, olbl, _) in opts
        if olbl.trim.ascii_lowercase == q_low
          chosen = Some(ov)
          break
        end
      end
    end
    sel_v = try chosen.or_fail(BadAction(reason: "no option matching '#{val_or_lbl}'"))
    next_view = Session.set_input_value(view, r.node_id, sel_v)
    return save_tab_view_for(db, active_id, next_view, false)
  end
  Error(BadAction(reason: "unknown action '#{input.action}'"))
end

## Returns DOM outline, layout box outline, links, and forms for the DevTools Inspector.
fn get_inspect(db: Sqlite.Database) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  if try load_cached_inspect_json(db, active_id) is Some(raw_json)
    return json_ok(raw_json)
  end
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)
  inspect_json = Json.encode(to_inspect(view))
  tabs = try list_tab_summaries(db, active_id)
  sig = make_tabs_sig(active_id, tabs)
  if try load_cached_frame_json(db, active_id) is Some(_)
    _ = try db.run(
      "UPDATE browser_tab_cache SET inspect_json = ? WHERE id = ?",
      [Sqlite.String(inspect_json), Sqlite.String(active_id)]
    ).map_error(fn(e) ServerError(reason: "#{e}") end)
  else
    frame_json = encode_frame_json(to_frame(active_id, tabs, view, 0, 0))
    _ = try db.run(
      "INSERT INTO browser_tab_cache (id, tabs_sig, frame_json, inspect_json) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET tabs_sig = excluded.tabs_sig, frame_json = excluded.frame_json, inspect_json = excluded.inspect_json",
      [
        Sqlite.String(active_id),
        Sqlite.String(sig),
        Sqlite.String(frame_json),
        Sqlite.String(inspect_json)
      ]
    ).map_error(fn(e) ServerError(reason: "#{e}") end)
  end
  json_ok(inspect_json)
end

fn display_name(d: Style.Display) : Text
  case d
    Style.DisplayBlock: "block"
    Style.DisplayInline: "inline"
    Style.DisplayInlineBlock: "inline-block"
    Style.DisplayFlex: "flex"
    Style.DisplayGrid: "grid"
    Style.DisplayInlineGrid: "inline-grid"
    Style.DisplayTable: "table"
    Style.DisplayTableRow: "table-row"
    Style.DisplayTableCell: "table-cell"
    Style.DisplayListItem: "list-item"
    Style.DisplayNone: "none"
  end
end

fn position_name(p: Css.Position) : Text
  case p
    Css.PosStatic: "static"
    Css.PosRelative: "relative"
    Css.PosAbsolute: "absolute"
    Css.PosFixed: "fixed"
    Css.PosSticky: "sticky"
  end
end

## Inspects the deepest DOM element at canvas coordinate `(input.x, input.y)` for DevTools highlight & computed styles.
fn post_inspect_at(db: Sqlite.Database, input: ClickInput) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  st_tab = try load_tab_state_for(db, active_id)
  view = Session.render_state(st_tab)
  var best = None
  for lb in view.layout.boxes
    continue if lb.node_id == 0
    bb = lb.border_box
    continue if bb.w <= 0.0 or bb.h <= 0.0
    if input.x >= bb.x and input.x <= bb.x + bb.w and input.y >= bb.y and input.y <= bb.y + bb.h
      best = Some(lb)
    end
  end
  case best
    None:
      z_r = Layout.Rect(x: 0.0, y: 0.0, w: 0.0, h: 0.0)
      return json_ok(
        Json.encode(
          NodeInspectInfo(
            found?: false,
            node_id: 0,
            tag: "",
            id_attr: "",
            classes: [],
            attrs: [],
            text_preview: "",
            content_box: z_r,
            padding_box: z_r,
            border_box: z_r,
            margin_box: z_r,
            display: "",
            position: "",
            z_index: "auto",
            color: "",
            background: "",
            font_size: 16.0,
            overflow_hidden?: false,
            flex_summary: "",
            grid_summary: "",
            custom_props: []
          )
        )
      )
    Some(raw_box):
      target_nid = if Dom.tag_of(view.doc, raw_box.node_id) is Some(_)
        raw_box.node_id
      else
        case view.doc.nodes.get(raw_box.node_id)
          Some(dn): dn.parent or raw_box.node_id
          None: raw_box.node_id
        end
      end
      elem_box = Layout.box_for_node(view.layout, target_nid) or raw_box
      st = Style.style_of(view.styles, target_nid)
      tag = Dom.tag_of(view.doc, target_nid) or "#text"
      id_a = Dom.id_attr(view.doc, target_nid) or ""
      clss = Dom.classes(view.doc, target_nid)
      attrs = Dom.attrs_of(view.doc, target_nid).take(12)
      txt = Dom.inner_text(view.doc, target_nid)
      preview = if txt.byte_count > 120
        "#{txt.bytes.slice(0, 120).decode_utf8 or txt}..."
      else
        txt
      end
      zi = case st.z_index
        Some(z): "#{z}"
        None: "auto"
      end
      bg = case st.bg_color
        Some(c): Css.color_to_css(c)
        None: "transparent"
      end
      f_sum = if st.display == Style.DisplayFlex
        dir = case st.flex_dir
          Style.FlexRow: "row"
          Style.FlexColumn: "column"
        end
        wrap = if st.flex_wrap?: "wrap" else: "nowrap"
        "#{dir} / #{wrap} / gap=#{st.gap} / grow=#{st.flex_grow} / shrink=#{st.flex_shrink}"
      else
        ""
      end
      g_sum = if st.display == Style.DisplayGrid or st.display == Style.DisplayInlineGrid
        "cols=#{st.grid_template_columns.size} / rows=#{st.grid_template_rows.size} / gap=#{st
          .row_gap}x#{st.column_gap}"
      else
        ""
      end
      var cprops = []
      for (k, v) in st.custom_props
        cprops = cprops.append((k, v))
        break if cprops.size >= 24
      end
      json_ok(
        Json.encode(
          NodeInspectInfo(
            found?: true,
            node_id: target_nid,
            tag: tag,
            id_attr: id_a,
            classes: clss,
            attrs: attrs,
            text_preview: preview,
            content_box: elem_box.content,
            padding_box: elem_box.padding_box,
            border_box: elem_box.border_box,
            margin_box: elem_box.margin_box,
            display: display_name(st.display),
            position: position_name(st.position),
            z_index: zi,
            color: Css.color_to_css(st.color),
            background: bg,
            font_size: st.font_size,
            overflow_hidden?: st.overflow_hidden?,
            flex_summary: f_sum,
            grid_summary: g_sum,
            custom_props: cprops
          )
        )
      )
  end
end

## Exports the active tab's display list as an `image/svg+xml` download.
fn get_svg(db: Sqlite.Database) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  dl = case try load_cached_frame(db, active_id)
    Some(cached): cached.display_list
    None:
      st = try load_tab_state_for(db, active_id)
      view = Session.render_state(st)
      _ = try save_tab_view_for(db, active_id, view, false)
      view.display_list
  end
  svg = Paint.to_svg(dl)
  Ok(Api.response(200, [("Content-Type", "image/svg+xml; charset=utf-8")], svg.bytes))
end

fn clamp_raster_dim(raw_opt: Option(Text), def_val: Int, lo: Int, hi: Int) : Int
  case raw_opt
    None: def_val
    Some(s):
      case s.trim.to_int
        None: def_val
        Some(v): if v < lo: lo else if v > hi: hi else: v
      end
  end
end

## Rasterizes the active tab's display list into a pure-Mo `image/png` response.
fn get_screenshot(req: Api.Request, db: Sqlite.Database) : Result(Api.Response, ViewerError)
  active_id = try ensure_active_tab(db)
  dl = case try load_cached_frame(db, active_id)
    Some(cached): cached.display_list
    None:
      st = try load_tab_state_for(db, active_id)
      view = Session.render_state(st)
      _ = try save_tab_view_for(db, active_id, view, false)
      view.display_list
  end
  mw = clamp_raster_dim(req.query_param("max_width"), 800, 64, 1280)
  mh = clamp_raster_dim(req.query_param("max_height"), 600, 64, 1200)
  fp_s = (req.query_param("full_page") or "").trim.ascii_lowercase
  fp? = fp_s == "1" or fp_s == "true"
  rcfg = Raster.RasterConfig(
    max_width: mw,
    max_height: mh,
    scale: 1.0,
    full_page?: fp?,
    background_rgba: 4294967295
  )
  png_bs = Raster.to_png(dl, rcfg)
  Ok(
    Api.response(
      200,
      [("Content-Type", "image/png"), ("Content-Disposition", "inline; filename=\"mobrowse.png\"")],
      png_bs
    )
  )
end

## Dispatches a `keydown` event on the active tab (optionally focusing `input.ref_id` first).
fn post_press_key(db: Sqlite.Database, network: Network, input: PressKeyInput) : Result(
  Api.Response,
  ViewerError
)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  var view = Session.render_state(st)
  if input.ref_id is Some(rid)
    view = try Mcp.apply_focus_ref(view, rid).map_error(fn(e) BadAction(reason: e) end)
  end
  (nv, _) = try Session.press_key_with_config(network, view, input.key, viewer_fetch_config())
    .map_error(fn(e) BadAction(reason: e) end)
  save_tab_view_for(db, active_id, nv, true)
end

fn verr_text(e: ViewerError) : Text
  case e
    BadAction(reason: r) | ServerError(reason: r): r
  end
end

fn eval_on_active_tab(db: Sqlite.Database, network: Network, code: Text) : Result(
  (Session.PageView, Js.JsResult, Text),
  ViewerError
)
  active_id = try ensure_active_tab(db)
  st = try load_tab_state_for(db, active_id)
  view = Session.render_state(st)
  (nv, jres) = try Session.eval_js_with_nav(network, view, code, viewer_fetch_config()).map_error(
    fn(e) BadAction(reason: e) end
  )
  frame_json = try save_tab_frame_json(db, active_id, nv, true)
  Ok((nv, jres, frame_json))
end

## Evaluates JavaScript in the active tab and returns result, console logs, errors, and updated frame.
fn post_eval(db: Sqlite.Database, network: Network, input: EvalInput) : Result(
  Api.Response,
  ViewerError
)
  (nv, jres, frame_json) = try eval_on_active_tab(db, network, input.code)
  cl_j = encode_str_list(nv.state.js_state.console_logs)
  se_j = encode_str_list(nv.state.js_state.errors)
  res_j = jq(Js.val_to_text(jres.value))
  err_j = jopt_str(jres.error)
  json_ok(
    "{\"result\":#{res_j},\"error\":#{err_j},\"console_logs\":#{cl_j},\"script_errors\":#{se_j},\"frame\":#{frame_json}}"
  )
end

fn mcp_load_active(db: Sqlite.Database) : Result((Text, Session.TabState, Session.PageView), Text)
  active_id = try ensure_active_tab(db).map_error(verr_text)
  st = try load_tab_state_for(db, active_id).map_error(verr_text)
  Ok((active_id, st, Session.render_state(st)))
end

fn mcp_find_ref(view: Session.PageView, ref_id: Int) : Result(
  (Session.AgentRef, Float, Float),
  Text
)
  snap = Session.agent_snapshot(view)
  for r in snap.refs
    if r.ref_id == ref_id
      dx = if r.w >= 4.0: r.w / 2.0 else: 1.0
      dy = if r.h >= 4.0: r.h / 2.0 else: 1.0
      return Ok((r, r.x + dx, r.y + dy))
    end
  end
  Error("ref [#{ref_id}] not found on current page")
end

fn mcp_v_navigate(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(Text, Text)
  url = try Mcp.arg_text(args, "url")
  (active_id, st, _) = try mcp_load_active(db)
  nv = try viewer_navigate(db, network, st, url, true, false).map_error(verr_text)
  _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, None))
end

fn mcp_v_snapshot(db: Sqlite.Database) : Result(Text, Text)
  (_, _, view) = try mcp_load_active(db)
  Ok(Mcp.format_page_summary(view, None))
end

fn mcp_v_click(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(Text, Text)
  (active_id, st, view) = try mcp_load_active(db)
  if try Mcp.opt_int(args, "ref") is Some(rid)
    (r, cx, cy) = try mcp_find_ref(view, rid)
    if r.role == "link" and not Js.has_click_handler?(view.doc, view.state.js_state, r.node_id)
      if r.href is Some(href)
        nv = try viewer_navigate(db, network, st, href, true, false).map_error(verr_text)
        _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
        return Ok(Mcp.format_page_summary(nv, Some("Click outcome: navigated")))
      end
    end
    (nv, act) = try Session.click_at_with_config(network, view, cx, cy, viewer_fetch_config())
    _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
    return Ok(Mcp.format_page_summary(nv, Some("Click outcome: #{act}")))
  end
  x_opt = try Mcp.opt_float(args, "x")
  y_opt = try Mcp.opt_float(args, "y")
  case (x_opt, y_opt)
    (Some(xv), Some(yv)):
      (nv, act) = try Session.click_at_with_config(network, view, xv, yv, viewer_fetch_config())
      _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
      Ok(Mcp.format_page_summary(nv, Some("Click outcome: #{act}")))
    (None, _) | (_, None): Error("provide 'ref' or both numeric 'x' and 'y'")
  end
end

fn mcp_v_type(db: Sqlite.Database, args: Map(Text, Json)) : Result(Text, Text)
  rid = try Mcp.arg_int(args, "ref")
  val = try Mcp.arg_text(args, "value")
  (active_id, _, view) = try mcp_load_active(db)
  (r, _, _) = try mcp_find_ref(view, rid)
  nv = Session.set_input_value(view, r.node_id, val)
  _ = try save_tab_frame_json(db, active_id, nv, false).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, Some("Typed '#{val}' into [#{rid}] #{r.role}")))
end

fn mcp_v_submit(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(Text, Text)
  (active_id, _, view) = try mcp_load_active(db)
  if try Mcp.opt_int(args, "button_ref") is Some(brid)
    (_, cx, cy) = try mcp_find_ref(view, brid)
    (nv, act) = try Session.click_at_with_config(network, view, cx, cy, viewer_fetch_config())
    _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
    return Ok(Mcp.format_page_summary(nv, Some("Submitted via [#{brid}]: #{act}")))
  end
  fid = case try Mcp.opt_int(args, "form_node_id")
    Some(id): id
    None:
      case Dom.forms(view.doc).first
        Some(f): f.form_id
        None: return Error("no <form> found on current page")
      end
  end
  nv = try Session.submit_form_with_config(network, view, fid, None, None, viewer_fetch_config())
  _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, Some("Submitted form ##{fid}")))
end

fn mcp_v_eval(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(Text, Text)
  code = try Mcp.arg_text(args, "code")
  (nv, jres, _) = try eval_on_active_tab(db, network, code).map_error(verr_text)
  if jres.error is Some(err)
    return Error("JS error: #{err}")
  end
  Ok(Mcp.format_page_summary(nv, Some("JS result: #{Js.val_to_text(jres.value)}")))
end

fn mcp_v_back(db: Sqlite.Database, network: Network) : Result(Text, Text)
  (active_id, st, _) = try mcp_load_active(db)
  nv = try Session.back_with_config(network, st, viewer_fetch_config())
  _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, None))
end

fn mcp_v_forward(db: Sqlite.Database, network: Network) : Result(Text, Text)
  (active_id, st, _) = try mcp_load_active(db)
  nv = try Session.forward_with_config(network, st, viewer_fetch_config())
  _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, None))
end

fn mcp_v_tabs_list(db: Sqlite.Database) : Result(Text, Text)
  active_id = try ensure_active_tab(db).map_error(verr_text)
  tabs = try list_tab_summaries(db, active_id).map_error(verr_text)
  rows = tabs.map(fn(t) (t.id, t.title, t.url, t.active?) end)
  Ok(Mcp.format_tabs_text(rows))
end

fn mcp_v_tab_new(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(Text, Text)
  _ = try post_tab_new(db, network, NewTabInput(url: Mcp.opt_text(args, "url"))).map_error(
    verr_text
  )
  (aid, _, view) = try mcp_load_active(db)
  Ok(Mcp.format_page_summary(view, Some("Opened active tab '#{aid}'")))
end

fn mcp_v_tab_switch(db: Sqlite.Database, args: Map(Text, Json)) : Result(Text, Text)
  tid = try Mcp.arg_text(args, "tab_id")
  _ = try post_tab_switch(db, TabIdInput(id: tid)).map_error(verr_text)
  (aid, _, view) = try mcp_load_active(db)
  Ok(Mcp.format_page_summary(view, Some("Switched to tab '#{aid}'")))
end

fn mcp_v_tab_close(db: Sqlite.Database, args: Map(Text, Json)) : Result(Text, Text)
  tid = try Mcp.arg_text(args, "tab_id")
  active_id = try ensure_active_tab(db).map_error(verr_text)
  tabs = try list_tab_summaries(db, active_id).map_error(verr_text)
  return Error("tab '#{tid}' not found") if not tabs.any?(fn(t) t.id == tid end)
  return Error("cannot close the last remaining tab") if tabs.size <= 1
  _ = try post_tab_close(db, TabIdInput(id: tid)).map_error(verr_text)
  (aid, _, view) = try mcp_load_active(db)
  Ok(Mcp.format_page_summary(view, Some("Closed '#{tid}'; active tab is '#{aid}'")))
end

fn mcp_v_screenshot(db: Sqlite.Database, args: Map(Text, Json)) : Result(Text, Text)
  active_id = try ensure_active_tab(db).map_error(verr_text)
  (dl, page_url) = case try load_cached_frame(db, active_id).map_error(verr_text)
    Some(cached): (cached.display_list, cached.url)
    None:
      st = try load_tab_state_for(db, active_id).map_error(verr_text)
      view = Session.render_state(st)
      _ = try save_tab_view_for(db, active_id, view, false).map_error(verr_text)
      (view.display_list, view.state.url)
  end
  Mcp.tool_screenshot_from_dl(dl, page_url, args)
end

fn mcp_v_press_key(db: Sqlite.Database, network: Network, args: Map(Text, Json)) : Result(
  Text,
  Text
)
  key = try Mcp.arg_text(args, "key")
  (active_id, _, cur_view) = try mcp_load_active(db)
  var v0 = cur_view
  if try Mcp.opt_int(args, "ref") is Some(rid)
    v0 = try Mcp.apply_focus_ref(v0, rid)
  end
  (nv, act) = try Session.press_key_with_config(network, v0, key, viewer_fetch_config())
  _ = try save_tab_frame_json(db, active_id, nv, true).map_error(verr_text)
  Ok(Mcp.format_page_summary(nv, Some("Key '#{key}' outcome: #{act}")))
end

fn dispatch_viewer_mcp_tool(
  db: Sqlite.Database,
  network: Network,
  name: Text,
  args: Map(Text, Json)
) : Text
  if name == "mobrowse_screenshot"
    return case mcp_v_screenshot(db, args)
      Ok(res_j): res_j
      Error(msg): Mcp.tool_result_text(msg, true)
    end
  end
  res = if name == "mobrowse_navigate"
    mcp_v_navigate(db, network, args)
  else if name == "mobrowse_snapshot"
    mcp_v_snapshot(db)
  else if name == "mobrowse_click"
    mcp_v_click(db, network, args)
  else if name == "mobrowse_type"
    mcp_v_type(db, args)
  else if name == "mobrowse_submit"
    mcp_v_submit(db, network, args)
  else if name == "mobrowse_eval_js"
    mcp_v_eval(db, network, args)
  else if name == "mobrowse_back"
    mcp_v_back(db, network)
  else if name == "mobrowse_forward"
    mcp_v_forward(db, network)
  else if name == "mobrowse_tabs_list"
    mcp_v_tabs_list(db)
  else if name == "mobrowse_tab_new"
    mcp_v_tab_new(db, network, args)
  else if name == "mobrowse_tab_switch"
    mcp_v_tab_switch(db, args)
  else if name == "mobrowse_tab_close"
    mcp_v_tab_close(db, args)
  else if name == "mobrowse_press_key"
    mcp_v_press_key(db, network, args)
  else
    Error("unknown tool '#{name}'")
  end
  case res
    Ok(body): Mcp.tool_result_text(body, false)
    Error(msg): Mcp.tool_result_text(msg, true)
  end
end

## Streamable HTTP MCP endpoint (`POST /mcp`, JSON-RPC 2.0 `2025-03-26`) backed by the live multi-tab SQLite session.
fn post_mcp(req: Api.Request, db: Sqlite.Database, network: Network) : Result(
  Api.Response,
  ViewerError
)
  raw = Url.lossy_utf8(req.body)
  case Mcp.handle_protocol(raw)
    Mcp.Notification: Ok(Api.response(202, [], "".bytes))
    Mcp.Handled(json: j): json_ok(j)
    Mcp.ToolCall(id_json: id_j, name: name, args: args):
      if Mcp.is_known_tool?(name)
        result_json = dispatch_viewer_mcp_tool(db, network, name, args)
        json_ok(Mcp.encode_result(id_j, result_json))
      else
        json_ok(Mcp.encode_error(Some(id_j), -32601, "Unknown tool: #{name}"))
      end
  end
end

test "canvas viewer API supports multi-tab navigation, inspect_at, clicks, resize, and SVG export"
  logo_png = Png.encode_rgba_png(
    2,
    2,
    Bytes.from_hex("ff0000ff00ff00ff0000ffffffffffff") or Bytes.empty
  )
  jpg_bytes = Bytes.from_hex(
    "ffd8ffe000104a46494600010100000000000000ffdb0043000201010101010201010102020202020403020202020504040304060506060605060606070908060709070606080b08090a0a0a0a0a06080b0c0b0a0c090a0a0affdb004301020202020202050303050a0706070a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0affc00011080008000803011100021101031101ffc40014000100000000000000000000000000000007ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000809ffc40014110100000000000000000000000000000000ffda000c03010002110311003f000f1dd481ffd9"
  ) or
    Bytes.empty
  net = Network.fake_scripted([
    (
      "GET",
      "/hello",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Fake Site</title><link rel=\"stylesheet\" href=\"/app.css\"></head><body><h1 id=\"hero\">Hello World</h1><img src=\"/logo.png\" alt=\"Logo\" width=\"20\" height=\"20\"/><img src=\"/photo.jpg\" alt=\"Photo\" width=\"16\" height=\"16\"/><svg width=\"16\" height=\"16\" viewBox=\"0 0 16 16\"><circle cx=\"8\" cy=\"8\" r=\"6\" fill=\"#0284c7\"/></svg><a href=\"/two\">Go Two</a></body></html>"
              .bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/app.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css"), ("ETag", "\"app-1\"")],
            body: "h1 { opacity: 0.75; }".bytes
          )
        ),
        Network.Respond(
          response: Http.Response(status: 304, headers: [("ETag", "\"app-1\"")], body: "".bytes)
        )
      ]
    ),
    (
      "GET",
      "/logo.png",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/png"), ("ETag", "\"png-1\"")],
            body: logo_png
          )
        )
      ]
    ),
    (
      "GET",
      "/photo.jpg",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/jpeg"), ("ETag", "\"jpg-1\"")],
            body: jpg_bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/two",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Page Two</title><link rel=\"stylesheet\" href=\"/app.css\"></head><body><img src=\"/logo.png\" alt=\"Logo\"/><div style=\"height: 300px;\">Spacer</div><h2 id=\"bottom\">Bottom</h2></body></html>"
              .bytes
          )
        ),
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Page Two</title><link rel=\"stylesheet\" href=\"/app.css\"></head><body><p>Reloaded</p></body></html>"
              .bytes
          )
        )
      ]
    )
  ])
  sql = Sqlite.in_memory()
  app = ApiTest.start(Main, sql, net)

  ui_res = app.send(Api.get("/"))
  assert ui_res.status == 200
  assert ui_res.text.contains?("<canvas") and ui_res.text.contains?("tab-bar")

  s0 = app.send(Api.get("/api/state"))
  assert s0.status == 200
  assert Json.decode[ViewerFrame](s0.text) is Ok(f0)
  assert f0.url == "about:mobrowse"
  assert f0.tabs.size == 1
  assert not f0.display_list.commands.empty?

  # Open a second tab directly to /hello (with inline <svg>)
  t2_res = app.send(
    Api.post("/api/tabs/new").with_json(NewTabInput(url: Some("http://example.org/hello")))
  )
  assert t2_res.status == 200
  assert Json.decode[ViewerFrame](t2_res.text) is Ok(f_t2)
  assert f_t2.title == "Fake Site"
  assert f_t2.tabs.size == 2
  assert f_t2.active_tab_id != f0.active_tab_id
  assert f_t2.network_stats.decoded_bytes > 0
  assert f_t2.pending_images == 2
  assert f_t2.display_list.commands.contains?(Paint.PushOpacity(alpha: 0.75))

  # Hydrate deferred PNG + JPEG images via /api/load_images
  img_res = app.send(Api.post("/api/load_images"))
  assert img_res.status == 200
  assert Json.decode[ViewerFrame](img_res.text) is Ok(f_img)
  assert f_img.pending_images == 0
  assert f_img.network_stats.image_count == 2
  has_draw_img = f_img.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 2, img_h: 2, rgba_b64: _, alt: _)
  end)
  has_draw_jpg = f_img.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 8, img_h: 8, rgba_b64: _, alt: _)
  end)
  assert has_draw_img and has_draw_jpg

  # Inspect at the #hero heading
  h_hr = f_t2.display_list.commands.find(fn(c)
    case c
      Paint.DrawText(
        x: _,
        y: _,
        text: txt,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | Paint.DrawTextFont(
        x: _,
        y: _,
        text: txt,
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): txt.contains?("Hello World")
      Paint.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | Paint.FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | Paint.StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | Paint
        .DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | Paint.PushClip(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _
        ) | Paint.PopClip | Paint.PushOpacity(alpha: _) | Paint.PopOpacity | Paint.BoxShadow(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _,
          dx: _,
          dy: _,
          blur: _,
          color: _
        ) | Paint.FillCircle(cx: _, cy: _, r: _, color: _) | Paint.StrokeCircle(
          cx: _,
          cy: _,
          r: _,
          color: _,
          line_width: _
        ) | Paint.DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _) | Paint
        .DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _): false
    end
  end)
  (hx, hy) = case h_hr
    Some(
      Paint.DrawText(
        x: px,
        y: py,
        text: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
    ): (px, py)
    Some(
      Paint.DrawTextFont(
        x: px,
        y: py,
        text: _,
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
    ): (px, py)
    None | Some(Paint.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _)) | Some(
      Paint.FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: _, stops: _)
    ) | Some(Paint.StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _)) | Some(
      Paint.DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _)
    ) | Some(Paint.PushClip(x: _, y: _, w: _, h: _, radius: _)) | Some(Paint.PopClip) | Some(
      Paint.PushOpacity(alpha: _)
    ) | Some(Paint.PopOpacity) | Some(
      Paint.BoxShadow(x: _, y: _, w: _, h: _, radius: _, dx: _, dy: _, blur: _, color: _)
    ) | Some(Paint.FillCircle(cx: _, cy: _, r: _, color: _)) | Some(
      Paint.StrokeCircle(cx: _, cy: _, r: _, color: _, line_width: _)
    ) | Some(
      Paint.DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _)
    ) | Some(Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _)): stop "h_hr"
  end
  iat_res = app.send(Api.post("/api/inspect_at").with_json(ClickInput(x: hx + 4.0, y: hy + 4.0)))
  assert iat_res.status == 200
  assert Json.decode[NodeInspectInfo](iat_res.text) is Ok(info)
  assert info.found? and info.tag == "h1" and info.id_attr == "hero"

  # Click the link hit region to /two: hits SQLite HTTP cache for BOTH /app.css and /logo.png (cache_hits == 2, 0 pending images)!
  link_hr = f_t2.display_list.hit_regions.find(fn(hr) hr.label == "Go Two" end) or stop "link hr"
  clk_res = app.send(
    Api.post("/api/click").with_json(ClickInput(x: link_hr.x + 2.0, y: link_hr.y + 2.0))
  )
  assert clk_res.status == 200
  assert Json.decode[ViewerFrame](clk_res.text) is Ok(f2)
  assert f2.title == "Page Two"
  assert f2.network_stats.cache_hits == 2
  assert f2.pending_images == 0

  # Same-document #fragment jump scrolls to #bottom with 0 network calls!
  frag_res = app.send(Api.post("/api/navigate").with_json(NavInput(url: "#bottom")))
  assert frag_res.status == 200
  assert Json.decode[ViewerFrame](frag_res.text) is Ok(f_frag)
  assert f_frag.scroll_y >= 290.0

  # Reload triggers conditional 304 Not Modified revalidation for /app.css
  rel_res = app.send(Api.post("/api/reload").with_json(NavInput(url: "")))
  assert rel_res.status == 200
  assert Json.decode[ViewerFrame](rel_res.text) is Ok(f_rel)
  assert f_rel.network_stats.cache_hits >= 1

  # Switch back to tab 1, then close tab 2
  sw_res = app.send(Api.post("/api/tabs/switch").with_json(TabIdInput(id: f0.active_tab_id)))
  assert sw_res.status == 200
  assert Json.decode[ViewerFrame](sw_res.text) is Ok(f_sw)
  assert f_sw.active_tab_id == f0.active_tab_id
  assert f_sw.url == "about:mobrowse"

  cl_res = app.send(Api.post("/api/tabs/close").with_json(TabIdInput(id: f_t2.active_tab_id)))
  assert cl_res.status == 200
  assert Json.decode[ViewerFrame](cl_res.text) is Ok(f_cl)
  assert f_cl.tabs.size == 1

  # Resize to mobile viewport and check inspect & svg
  rsz_res = app.send(Api.post("/api/resize").with_json(ResizeInput(width: 390.0, height: 844.0)))
  assert rsz_res.status == 200
  assert Json.decode[ViewerFrame](rsz_res.text) is Ok(f3)
  assert f3.viewport_w == 390.0

  insp_res = app.send(Api.get("/api/inspect"))
  assert insp_res.status == 200
  assert Json.decode[InspectPayload](insp_res.text) is Ok(ip)
  assert ip.dom_outline.contains?("MoBrowse")

  svg_res = app.send(Api.get("/api/svg"))
  assert svg_res.status == 200
  assert svg_res.text.starts_with?("<svg ") and svg_res.text.contains?("data:image/png;base64,")

  # Live Viewer Agent API: GET /api/snapshot (JSON + ?format=text) and POST /api/act
  snap_nav = app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "navigate",
        ref_id: None,
        text: None,
        value: None,
        url: Some("about:showcase"),
        code: None,
        scroll_y: None,
        delta_y: None
      )
    )
  )
  assert snap_nav.status == 200
  assert Json.decode[ViewerFrame](snap_nav.text) is Ok(f_show)
  assert f_show.url == "about:showcase"
  assert f_show.display_list.commands.any?(fn(c)
    c is Paint.FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: _, stops: _)
  end)

  snap_json_res = app.send(Api.get("/api/snapshot"))
  assert snap_json_res.status == 200
  assert Json.decode[Session.AgentSnapshot](snap_json_res.text) is Ok(live_snap)
  assert live_snap.url == "about:showcase"
  q_ref = live_snap.refs.find(fn(r) r.name == Some("query") end) or stop "q_ref"
  sel_ref = live_snap.refs.find(fn(r) r.role == "select" end) or stop "sel_ref"
  sum_ref = live_snap.refs.find(fn(r) r.role == "summary" end) or stop "sum_ref"
  assert not live_snap.text.contains?("without external browser engines")

  snap_txt_res = app.send(Api.get("/api/snapshot?format=text"))
  assert snap_txt_res.status == 200
  assert snap_txt_res.text.contains?("summary [closed]")

  # type_ref, select_ref, click_ref (<details>), scroll
  assert app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "type_ref",
        ref_id: Some(q_ref.ref_id),
        text: Some("agent query"),
        value: None,
        url: None,
        code: None,
        scroll_y: None,
        delta_y: None
      )
    )
  ).status ==
    200
  assert app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "select_ref",
        ref_id: Some(sel_ref.ref_id),
        text: None,
        value: Some("svg"),
        url: None,
        code: None,
        scroll_y: None,
        delta_y: None
      )
    )
  ).status ==
    200
  assert app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "click_ref",
        ref_id: Some(sum_ref.ref_id),
        text: None,
        value: None,
        url: None,
        code: None,
        scroll_y: None,
        delta_y: None
      )
    )
  ).status ==
    200
  scr_res = app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "scroll",
        ref_id: None,
        text: None,
        value: None,
        url: None,
        code: None,
        scroll_y: Some(125.0),
        delta_y: None
      )
    )
  )
  assert scr_res.status == 200
  assert Json.decode[ViewerFrame](scr_res.text) is Ok(f_scr)
  assert f_scr.scroll_y == 125.0

  snap_after = app.send(Api.get("/api/snapshot?format=text"))
  assert snap_after.status == 200
  assert snap_after.text.contains?("without external browser engines")
  assert snap_after.text.contains?("summary [open]")
  assert snap_after.text.contains?("Vector SVG Export")

  # Deferred large HTML stylesheet hydration + compaction + 2-call SQLite split
  big_html = "<html><head><title>Large</title><link rel=\"stylesheet\" href=\"/big.css\"></head><body><p class=\"lead\">Hi</p>#{"<span>x</span>"
    .repeat(3600)}</body></html>"
  big_css = "/* comment */ @media print { .nope { color: red; } } .unused { margin: 99px; } #{".lead { color: #0284c7; } "
    .repeat(2800)}"
  big_net = Network.fake_scripted([
    (
      "GET",
      "/big",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: big_html.bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/big.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css"), ("ETag", "\"big-1\"")],
            body: big_css.bytes
          )
        )
      ]
    )
  ])
  big_app = ApiTest.start(Main, Sqlite.in_memory(), big_net)
  b_nav = big_app.send(Api.post("/api/navigate").with_json(NavInput(url: "http://example.org/big")))
  assert b_nav.status == 200
  assert Json.decode[ViewerFrame](b_nav.text) is Ok(fb0)
  assert fb0.pending_stylesheets == 1 and fb0.rule_count == 65

  # Call 1 fetches + compacts + caches in SQLite; Call 2 hits SQLite cache & renders compacted CSS
  b_css1 = big_app.send(Api.post("/api/load_stylesheets"))
  assert b_css1.status == 200
  b_css2 = big_app.send(Api.post("/api/load_stylesheets"))
  assert b_css2.status == 200
  assert Json.decode[ViewerFrame](b_css2.text) is Ok(fb2)
  assert fb2.pending_stylesheets == 0 and fb2.rule_count > 65
end

test "canvas viewer v0.6: /api/eval, about:showcase JS click, and Streamable HTTP /mcp"
  js_page = "<html><head><title>Viewer JS Page</title></head><body><h1>Counter Page</h1><p id=\"v-cnt\">0</p><button id=\"v-inc\" type=\"button\">+1</button><script>var n=0;document.getElementById('v-inc').addEventListener('click',function(){n=n+1;document.getElementById('v-cnt').textContent=''+n;console.log('v='+n);});</script></body></html>"
  tab2_page = "<html><head><title>Second Viewer Tab</title></head><body><p>Hello Tab 2</p></body></html>"
  net = Network.fake_scripted([
    (
      "GET",
      "/page",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: js_page.bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/tab2",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: tab2_page.bytes
          )
        )
      ]
    )
  ])
  app = ApiTest.start(Main, Sqlite.in_memory(), net)

  # Navigate to about:showcase and click +1 button via /api/act, then verify /api/eval
  assert app.send(Api.post("/api/navigate").with_json(NavInput(url: "about:showcase"))).status ==
    200
  sc_snap_res = app.send(Api.get("/api/snapshot"))
  assert Json.decode[Session.AgentSnapshot](sc_snap_res.text) is Ok(sc_snap)
  inc_ref = sc_snap.refs.find(fn(r) r.role == "button" and r.label == "+1" end) or stop "inc_ref"
  clk_res = app.send(
    Api.post("/api/act").with_json(
      ActInput(
        action: "click_ref",
        ref_id: Some(inc_ref.ref_id),
        text: None,
        value: None,
        url: None,
        code: None,
        scroll_y: None,
        delta_y: None
      )
    )
  )
  assert clk_res.status == 200
  assert Json.decode[ViewerFrame](clk_res.text) is Ok(f_after_clk)
  assert f_after_clk.console_logs == ["count=1"]

  ev_res = app.send(
    Api.post("/api/eval").with_json(
      EvalInput(code: "document.getElementById('js-count').textContent;")
    )
  )
  assert ev_res.status == 200
  assert ev_res.text.contains?("\"result\":\"1\"")

  # Streamable HTTP MCP endpoint: POST /mcp
  init_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}".bytes,
      "application/json"
    )
  )
  assert init_r.status == 200 and init_r.text.contains?("2025-03-26")

  notif_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}".bytes,
      "application/json"
    )
  )
  assert notif_r.status == 202

  list_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}".bytes,
      "application/json"
    )
  )
  assert list_r.status == 200 and list_r.text.contains?("mobrowse_eval_js")

  nav_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_navigate\",\"arguments\":{\"url\":\"http://viewer.local/page\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert nav_r.status == 200 and nav_r.text.contains?("Viewer JS Page")

  mclk_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_click\",\"arguments\":{\"ref\":1}}}"
        .bytes,
      "application/json"
    )
  )
  assert mclk_r.status == 200 and mclk_r.text.contains?("v=1")

  mev_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_eval_js\",\"arguments\":{\"code\":\"document.getElementById('v-cnt').textContent\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert mev_r.status == 200 and mev_r.text.contains?("JS result: 1")

  tnew_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_new\",\"arguments\":{\"url\":\"http://viewer.local/tab2\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert tnew_r.status == 200 and tnew_r.text.contains?("Hello Tab 2")

  tl_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tabs_list\",\"arguments\":{}}}"
        .bytes,
      "application/json"
    )
  )
  assert tl_r.status == 200 and tl_r.text.contains?("tab-2")

  tsw_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_switch\",\"arguments\":{\"tab_id\":\"tab-1\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert tsw_r.status == 200 and tsw_r.text.contains?("Viewer JS Page")

  tcl_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_close\",\"arguments\":{\"tab_id\":\"tab-2\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert tcl_r.status == 200 and tcl_r.text.contains?("Closed 'tab-2'")

  tlast_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_close\",\"arguments\":{\"tab_id\":\"tab-1\"}}}"
        .bytes,
      "application/json"
    )
  )
  assert tlast_r.status == 200 and tlast_r.text.contains?("\"isError\":true")
end

test "canvas viewer v0.7: /api/screenshot PNG, /api/press-key, cached external <script src>, and MCP 14 tools"
  ext_js = "document.getElementById('ext-js').textContent = 'cached-js-ok';"
  page = """
    <html>
      <head><title>v0.7 Viewer</title><script src="/app.js"></script></head>
      <body>
        <h1 id="ext-js">pending</h1>
        <form id="f" action="/submit">
          <input id="q" name="q" value="abc"/>
        </form>
        <p id="kout"></p>
        <script>
          document.getElementById('q').addEventListener('keydown', function(e) {
            if (e.key === 'Enter') {
              e.preventDefault();
              document.getElementById('kout').textContent = 'k:' + e.key;
            }
          });
        </script>
      </body>
    </html>
    """
  net = Network.fake_scripted([
    ("GET", "/v07", [Network.Respond(response: Http.reply(200, page))]),
    (
      "GET",
      "/app.js",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/javascript"), ("ETag", "\"js-1\"")],
            body: ext_js.bytes
          )
        )
      ]
    )
  ])
  app = ApiTest.start(Main, Sqlite.in_memory(), net)

  nav = app.send(Api.post("/api/navigate").with_json(NavInput(url: "http://v07.local/v07")))
  assert nav.status == 200
  assert Json.decode[ViewerFrame](nav.text) is Ok(f0)
  assert f0.display_list.commands.any?(fn(c)
    (
      c is
        Paint.DrawText(
          x: _,
          y: _,
          text: t,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) and
        t.contains?("cached-js-ok")
    ) or (
      c is
        Paint.DrawTextFont(
          x: _,
          y: _,
          text: t,
          font_family: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) and
        t.contains?("cached-js-ok")
    )
  end)

  # PNG raster screenshot endpoint
  png_res = app.send(Api.get("/api/screenshot?max_width=320&max_height=200"))
  assert png_res.status == 200
  assert Session.header_value(png_res.headers, "Content-Type") == Some("image/png")
  assert Png.decode_png(png_res.body, 2000000, 1280) is Ok(dec_png)
  assert dec_png.width == 320 and dec_png.height == 200

  # Keydown dispatch with ref focus via /api/press-key
  pk_res = app.send(
    Api.post("/api/press-key").with_json(PressKeyInput(key: "Enter", ref_id: Some(1)))
  )
  assert pk_res.status == 200
  assert Json.decode[ViewerFrame](pk_res.text) is Ok(f_pk)
  assert f_pk.display_list.commands.any?(fn(c)
    (
      c is
        Paint.DrawText(
          x: _,
          y: _,
          text: t,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) and
        t.contains?("k:Enter")
    ) or (
      c is
        Paint.DrawTextFont(
          x: _,
          y: _,
          text: t,
          font_family: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) and
        t.contains?("k:Enter")
    )
  end)

  # HTTP MCP tools/list == 14 and mobrowse_screenshot returns ImageContent
  l_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":100,\"method\":\"tools/list\"}".bytes,
      "application/json"
    )
  )
  assert l_r.status == 200 and
    l_r.text.contains?("mobrowse_screenshot") and
    l_r.text.contains?("mobrowse_press_key")
  shot_r = app.send(
    Api.post("/mcp").with_bytes(
      "{\"jsonrpc\":\"2.0\",\"id\":101,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_screenshot\",\"arguments\":{\"max_width\":240,\"max_height\":160}}}"
        .bytes,
      "application/json"
    )
  )
  assert shot_r.status == 200 and
    shot_r.text.contains?("\"type\":\"image\"") and
    shot_r.text.contains?("\"mimeType\":\"image/png\"")
end
