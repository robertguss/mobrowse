## Standalone native desktop MoBrowse browser driving `Mobrowse.Session` directly in-process.
module Main
expose BrowserTab(..), BrowserApp(..), normalize_url, scale_display_list, run_browser
use Chrome
use Display
use Http
use Mobrowse.Desktop
use Mobrowse.Html
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Session
use Mobrowse.Url
use Storage

## Open browser tab pairing a `Session.PageView` with its scroll offset and active page input editor.
struct BrowserTab
  view: Session.PageView
  scroll_y: Float
  page_editor: Option(Desktop.TextInputEditor)
end

## Full mutable browser state for the MoBrowse desktop window.
struct BrowserApp
  tabs: List(BrowserTab)
  active_tab: Int
  closed_tabs: List(Text)
  width: Float
  height: Float
  focus: Chrome.ChromeFocus
  url_editor: Desktop.TextInputEditor
  find_open?: Bool
  find_editor: Desktop.TextInputEditor
  find_match_index: Int
  find_match_total: Int
  find_matches: List(Chrome.FindMatchRect)
  devtools_open?: Bool
  devtools_tab: Chrome.DevToolsTab
  devjs_editor: Desktop.TextInputEditor
  dev_output: Text
  status_msg: Text
  text_scale: Layout.TextMetricScale
  image_cache: Desktop.ImageCache
  loaded_font_urls: Set(Text)
  db: Option(Sqlite.Database)
  select_popup: Option(Desktop.SelectPopup)
  context_menu: Option(Chrome.ContextMenuState)
  hover_url: Option(Text)
  zoom_pct: Int
  last_mx: Float
  last_my: Float
  dragging_url?: Bool
  dragging_page_input?: Bool
  drag_page_hit: Option(Paint.HitRegion)
  last_click_x: Float
  last_click_y: Float
  click_ticks_ago: Int
  caret_tick: Int
end

## Normalizes user URL bar input into an `about:` or `http(s)://` target URL.
fn normalize_url(raw: Text) : Text
  t = raw.trim
  return "about:mobrowse" if t.empty?
  low = t.ascii_lowercase
  if low.starts_with?("http://") or low.starts_with?("https://") or low.starts_with?("about:")
    t
  else
    "https://#{t}"
  end
end

fn url_fragment(url: Text) : Option(Text)
  bs = url.bytes
  var i = 0
  while i < bs.size
    if (bs.get(i) or 0).to_int == 35
      frag = bs.slice(i + 1, bs.size).decode_utf8 or ""
      return if frag.empty?: None else: Some(frag)
    end
    i += 1
  end
  None
end

fn clamp_zoom_pct(pct: Int) : Int
  if pct < 50
    50
  else if pct > 200
    200
  else
    pct
  end
end

fn scale_paint_cmd(cmd: Paint.PaintCmd, z: Float) : Paint.PaintCmd
  case cmd
    Paint.FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): Paint.FillRect(
      x: x * z,
      y: y * z,
      w: w * z,
      h: h * z,
      color: c,
      radius: r * z
    )
    Paint.FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: ang, stops: stops): Paint
      .FillLinearGradient(
        x: x * z,
        y: y * z,
        w: w * z,
        h: h * z,
        radius: r * z,
        angle_deg: ang,
        stops: stops
      )
    Paint.StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): Paint.StrokeRect(
      x: x * z,
      y: y * z,
      w: w * z,
      h: h * z,
      color: c,
      line_width: lw * z,
      radius: r * z
    )
    Paint.DrawText(
      x: x,
      y: y,
      text: txt,
      color: c,
      font_size: fs,
      bold?: b?,
      italic?: it?,
      monospace?: mo?,
      underline?: ul?
    ): Paint.DrawText(
      x: x * z,
      y: y * z,
      text: txt,
      color: c,
      font_size: fs * z,
      bold?: b?,
      italic?: it?,
      monospace?: mo?,
      underline?: ul?
    )
    Paint.DrawTextFont(
      x: x,
      y: y,
      text: txt,
      font_family: ff,
      color: c,
      font_size: fs,
      bold?: b?,
      italic?: it?,
      monospace?: mo?,
      underline?: ul?
    ): Paint.DrawTextFont(
      x: x * z,
      y: y * z,
      text: txt,
      font_family: ff,
      color: c,
      font_size: fs * z,
      bold?: b?,
      italic?: it?,
      monospace?: mo?,
      underline?: ul?
    )
    Paint.DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): Paint.DrawLine(
      x1: x1 * z,
      y1: y1 * z,
      x2: x2 * z,
      y2: y2 * z,
      color: c,
      line_width: lw * z
    )
    Paint.PushClip(x: x, y: y, w: w, h: h, radius: r): Paint.PushClip(
      x: x * z,
      y: y * z,
      w: w * z,
      h: h * z,
      radius: r * z
    )
    Paint.PopClip: Paint.PopClip
    Paint.PushOpacity(alpha: a): Paint.PushOpacity(alpha: a)
    Paint.PopOpacity: Paint.PopOpacity
    Paint.BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: sdx, dy: sdy, blur: bl, color: c): Paint
      .BoxShadow(
        x: x * z,
        y: y * z,
        w: w * z,
        h: h * z,
        radius: r * z,
        dx: sdx * z,
        dy: sdy * z,
        blur: bl * z,
        color: c
      )
    Paint.FillCircle(cx: cx, cy: cy, r: r, color: c): Paint.FillCircle(
      cx: cx * z,
      cy: cy * z,
      r: r * z,
      color: c
    )
    Paint.StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): Paint.StrokeCircle(
      cx: cx * z,
      cy: cy * z,
      r: r * z,
      color: c,
      line_width: lw * z
    )
    Paint.DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl?): Paint
      .DrawPolyline(
        points: pts.map(fn(p) (p.0 * z, p.1 * z) end),
        fill_color: fc,
        stroke_color: sc,
        line_width: lw * z,
        closed?: cl?
      )
    Paint.DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: b64, alt: alt): Paint
      .DrawImage(
        x: x * z,
        y: y * z,
        w: w * z,
        h: h * z,
        img_w: iw,
        img_h: ih,
        rgba_b64: b64,
        alt: alt
      )
  end
end

## Scales all painted primitives and hit regions inside `dl` by zoom factor `z`.
fn scale_display_list(dl: Paint.DisplayList, z: Float) : Paint.DisplayList
  return dl if z == 1.0
  scaled_cmds = dl.commands.map(fn(c) scale_paint_cmd(c, z) end)
  scaled_hits = dl.hit_regions.map(fn(hr)
    Paint.HitRegion(
      node_id: hr.node_id,
      x: hr.x * z,
      y: hr.y * z,
      w: hr.w * z,
      h: hr.h * z,
      kind: hr.kind,
      label: hr.label
    )
  end)
  scaled_regs = dl.scroll_regions.map(fn(sr)
    Paint.ScrollRegion(
      node_id: sr.node_id,
      x: sr.x * z,
      y: sr.y * z,
      w: sr.w * z,
      h: sr.h * z,
      content_w: sr.content_w * z,
      content_h: sr.content_h * z
    )
  end)
  Paint.DisplayList(
    width: dl.width * z,
    height: dl.height * z,
    bg_color: dl.bg_color,
    commands: scaled_cmds,
    hit_regions: scaled_hits,
    scroll_regions: scaled_regs,
    has_sticky?: dl.has_sticky?
  )
end

fn calibrate_view_zoom(
  pv: Session.PageView,
  text_scale: Layout.TextMetricScale,
  vw: Float,
  vh: Float,
  zoom_pct: Int
) : Session.PageView
  pct = clamp_zoom_pct(zoom_pct)
  z = pct.to_float / 100.0
  var st = pv.state
  st.viewport_w = Chrome.max_f(vw / z, 120.0)
  st.viewport_h = Chrome.max_f(vh / z, 120.0)
  var out = Session.render_with_doc_metrics(st, pv.doc, text_scale)
  if pct != 100
    out.display_list = scale_display_list(out.display_list, z)
    out.layout.content_height = out.layout.content_height * z
  end
  out
end

fn js_val_to_text(v: Js.JsVal) : Text
  case v
    Js.JsUndefined: "undefined"
    Js.JsNull: "null"
    Js.JsBool(val: b): if b: "true" else: "false"
    Js.JsNum(val: n): "#{n}"
    Js.JsStr(val: s): s
    Js.JsArray(items: xs): "[#{xs.size} items]"
    Js.JsObject(fields: fs): "{#{fs.size} keys}"
    Js.JsDomNode(node_id: id): "<Node ##{id}>"
    Js.JsFuncRef(name: n): "fn #{n}"
  end
end

fn browser_menus() : List(Display.Menu)
  [
    Display.Menu(
      label: "File",
      items: [
        Display.MenuItem(
          id: "file.new_tab",
          label: "New Tab",
          shortcut: "CmdOrCtrl+T",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "file.reopen_tab",
          label: "Reopen Closed Tab",
          shortcut: "CmdOrCtrl+Shift+T",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "file.save_page",
          label: "Save Page As...",
          shortcut: "CmdOrCtrl+Shift+S",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "file.downloads",
          label: "Downloads",
          shortcut: "CmdOrCtrl+J",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "file.save_png",
          label: "Export Screenshot PNG",
          shortcut: "CmdOrCtrl+S",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(id: "", label: "", shortcut: "", enabled?: false, separator?: true),
        Display.MenuItem(
          id: "file.quit",
          label: "Quit MoBrowse",
          shortcut: "CmdOrCtrl+Q",
          enabled?: true,
          separator?: false
        )
      ]
    ),
    Display.Menu(
      label: "Edit",
      items: [
        Display.MenuItem(
          id: "edit.find",
          label: "Find in Page",
          shortcut: "CmdOrCtrl+F",
          enabled?: true,
          separator?: false
        )
      ]
    ),
    Display.Menu(
      label: "View",
      items: [
        Display.MenuItem(
          id: "view.reload",
          label: "Reload",
          shortcut: "CmdOrCtrl+R",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(id: "", label: "", shortcut: "", enabled?: false, separator?: true),
        Display.MenuItem(
          id: "view.zoom_in",
          label: "Zoom In",
          shortcut: "CmdOrCtrl+=",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "view.zoom_out",
          label: "Zoom Out",
          shortcut: "CmdOrCtrl+-",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "view.zoom_reset",
          label: "Actual Size",
          shortcut: "CmdOrCtrl+0",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(id: "", label: "", shortcut: "", enabled?: false, separator?: true),
        Display.MenuItem(
          id: "view.devtools",
          label: "Toggle DevTools",
          shortcut: "F12",
          enabled?: true,
          separator?: false
        )
      ]
    ),
    Display.Menu(
      label: "History",
      items: [
        Display.MenuItem(
          id: "history.back",
          label: "Back",
          shortcut: "Alt+Left",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "history.forward",
          label: "Forward",
          shortcut: "Alt+Right",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(id: "", label: "", shortcut: "", enabled?: false, separator?: true),
        Display.MenuItem(
          id: "history.bookmarks",
          label: "Bookmarks",
          shortcut: "CmdOrCtrl+B",
          enabled?: true,
          separator?: false
        ),
        Display.MenuItem(
          id: "history.history",
          label: "History",
          shortcut: "CmdOrCtrl+H",
          enabled?: true,
          separator?: false
        )
      ]
    )
  ]
end

fn filename_from_url(raw_url: Text, fallback: Text) : Text
  t = raw_url.trim
  no_frag = (t.split("#").first or t)
  no_q = (no_frag.split("?").first or no_frag)
  parts = no_q.split("/")
  last = (parts.last or "").trim
  if last.empty? or last.contains?(":")
    fallback
  else
    last
  end
end

fn resolve_target_url(base_raw: Text, raw_href: Text) : Text
  trimmed = raw_href.trim
  low = trimmed.ascii_lowercase
  if low.starts_with?("http://") or low.starts_with?("https://") or low.starts_with?("about:")
    return trimmed
  end
  if base_raw.starts_with?("http://") or base_raw.starts_with?("https://")
    if Url.parse(base_raw) is Ok(base_u)
      if Url.resolve(base_u, trimmed) is Ok(res_u)
        return Url.to_text(res_u)
      end
    end
  end
  normalize_url(trimmed)
end

fn save_view_storage(app: BrowserApp, pv: Session.PageView) : Unit
  org = Storage.origin_key(pv.state.url)
  if not org.empty? and not org.starts_with?("about:")
    Storage.save_origin_storage(app.db, org, Session.local_storage(pv.state))
  end
end

fn persist_session_tabs(app: BrowserApp) : Unit
  urls = app.tabs.map(fn(tb) tb.view.state.url end)
  Storage.save_session_tabs(app.db, urls, app.active_tab)
end

fn sync_loaded_fonts(win: Display.Window, app: BrowserApp, pv: Session.PageView) : BrowserApp
  var out = app
  for lf in Session.loaded_fonts(pv.state)
    fkey = "#{lf.family.ascii_lowercase}|#{lf.url}"
    if not out.loaded_font_urls.has?(fkey)
      out.loaded_font_urls = out.loaded_font_urls.add(fkey)
      _lf = Display.load_font(win, lf.data)
    end
  end
  out
end

fn build_synthetic_about_view(
  prev_state: Session.TabState,
  url: Text,
  html: Text,
  back_stack: List(Session.HistoryEntry),
  forward_stack: List(Session.HistoryEntry),
  vw: Float,
  vh: Float,
  zoom_pct: Int,
  text_scale: Layout.TextMetricScale
) : Session.PageView
  var st = (Session.default_tab(vw, vh)).state
  st.url = url
  st.status = 200
  st.content_type = "text/html"
  st.html = html
  st.cookies = prev_state.cookies
  st.back_stack = back_stack
  st.forward_stack = forward_stack
  doc = Html.parse(html)
  pv0 = Session.render_with_doc_metrics(st, doc, text_scale)
  calibrate_view_zoom(pv0, text_scale, vw, vh, zoom_pct)
end

fn current_tab(app: BrowserApp) : BrowserTab
  app.tabs.get(app.active_tab) or
    BrowserTab(view: Session.default_tab(app.width, 600.0), scroll_y: 0.0, page_editor: None)
end

fn current_vp_h(app: BrowserApp) : Float
  Chrome.viewport_h(app.height, app.find_open?, app.devtools_open?)
end

fn clamp_tab_scroll(sy: Float, pv: Session.PageView, vp_h: Float) : Float
  max_s = Chrome.max_f(pv.layout.content_height - vp_h, 0.0)
  Chrome.min_f(Chrome.max_f(sy, 0.0), max_s)
end

fn sync_find_state(
  win_opt: Option(Display.Window),
  app: BrowserApp,
  tab: BrowserTab,
  scroll_to_active?: Bool
) : BrowserApp
  var out = app
  if not out.find_open?
    out.find_matches = []
    out.find_match_total = 0
    out.find_match_index = 0
    return out
  end
  rects = Chrome.find_match_rects(win_opt, tab.view.display_list, out.find_editor.text)
  out.find_matches = rects
  out.find_match_total = rects.size
  if rects.empty?
    out.find_match_index = 0
    return out
  end
  if out.find_match_index < 1 or out.find_match_index > rects.size
    out.find_match_index = 1
  end
  if scroll_to_active?
    if rects.get(out.find_match_index - 1) is Some(m)
      vp_h = current_vp_h(out)
      target_sy = clamp_tab_scroll(m.y - vp_h * 0.35, tab.view, vp_h)
      var scrolled_tab = tab
      scrolled_tab.scroll_y = target_sy
      if out.tabs.set(out.active_tab, scrolled_tab) is Some(updated)
        out.tabs = updated
      end
    end
  end
  out
end

fn replace_current_tab(app: BrowserApp, tab: BrowserTab) : BrowserApp
  var out = app
  if out.tabs.set(app.active_tab, tab) is Some(updated)
    out.tabs = updated
  end
  sync_find_state(None, out, tab, false)
end

fn replace_current_tab_win(
  win: Display.Window,
  app: BrowserApp,
  tab: BrowserTab,
  scroll_find?: Bool
) : BrowserApp
  var out = app
  if out.tabs.set(app.active_tab, tab) is Some(updated)
    out.tabs = updated
  end
  sync_find_state(Some(win), out, tab, scroll_find?)
end

fn make_tab(vw: Float, vh: Float, text_scale: Layout.TextMetricScale, zoom_pct: Int) : BrowserTab
  pv0 = Session.default_tab(vw, vh)
  BrowserTab(
    view: calibrate_view_zoom(pv0, text_scale, vw, vh, zoom_pct),
    scroll_y: 0.0,
    page_editor: None
  )
end

fn sync_window_title(win: Display.Window, app: BrowserApp) : Unit
  t = current_tab(app)
  raw_title = Session.extract_title_fast(t.view.state.html)
  ttl = if raw_title.trim.empty?
    "MoBrowse — #{t.view.state.url}"
  else
    "#{raw_title} — MoBrowse"
  end
  _st = Display.set_title(win, ttl)
end

fn to_chrome_state(app: BrowserApp) : Chrome.ChromeState
  var infos = []
  for tb in app.tabs
    raw_t = Session.extract_title_fast(tb.view.state.html)
    title = if raw_t.trim.empty?: tb.view.state.url else: raw_t
    infos = infos.append(
      Chrome.ChromeTabInfo(title: title, url: tb.view.state.url, loading?: false)
    )
  end
  act = current_tab(app)
  Chrome.ChromeState(
    width: app.width,
    height: app.height,
    tabs: infos,
    active_tab: app.active_tab,
    can_back?: not act.view.state.back_stack.empty?,
    can_forward?: not act.view.state.forward_stack.empty?,
    focus: app.focus,
    url_editor: app.url_editor,
    find_open?: app.find_open?,
    find_editor: app.find_editor,
    find_match_index: app.find_match_index,
    find_match_total: app.find_match_total,
    devtools_open?: app.devtools_open?,
    devtools_tab: app.devtools_tab,
    devjs_editor: app.devjs_editor,
    dev_output: app.dev_output,
    status_msg: app.hover_url or app.status_msg,
    bookmarked?: Storage.is_bookmarked?(app.db, act.view.state.url),
    zoom_pct: app.zoom_pct
  )
end

fn resize_all_tabs_with_opt(win_opt: Option(Display.Window), app: BrowserApp) : BrowserApp
  var out = app
  out.select_popup = None
  out.context_menu = None
  out.hover_url = None
  out.dragging_url? = false
  out.dragging_page_input? = false
  out.drag_page_hit = None
  vp_h = current_vp_h(app)
  var next_tabs = []
  for tb in app.tabs
    pv = calibrate_view_zoom(tb.view, app.text_scale, app.width, vp_h, app.zoom_pct)
    next_tabs = next_tabs.append(
      BrowserTab(view: pv, scroll_y: clamp_tab_scroll(tb.scroll_y, pv, vp_h), page_editor: None)
    )
  end
  out.tabs = next_tabs
  sync_find_state(win_opt, out, current_tab(out), false)
end

fn adjust_zoom(win: Display.Window, app: BrowserApp, next_pct: Int) : BrowserApp
  clamped = clamp_zoom_pct(next_pct)
  var next = app
  next.zoom_pct = clamped
  next = resize_all_tabs_with_opt(Some(win), next)
  next.status_msg = "Zoom #{clamped}%"
  next
end

fn scroll_active_tab_to(win: Display.Window, app: BrowserApp, target_sy: Float) : BrowserApp
  cur = current_tab(app)
  vp_h = current_vp_h(app)
  nsy = clamp_tab_scroll(target_sy, cur.view, vp_h)
  return app if nsy == cur.scroll_y
  z = app.zoom_pct.to_float / 100.0
  var nxt_view = Session.repaint_for_scroll(cur.view, nsy / z)
  if cur.view.display_list.has_sticky? and app.zoom_pct != 100
    nxt_view.display_list = scale_display_list(nxt_view.display_list, z)
    nxt_view.layout.content_height = nxt_view.layout.content_height * z
  end
  nxt_view.state.scroll_y = nsy
  replace_current_tab_win(
    win,
    app,
    BrowserTab(view: nxt_view, scroll_y: nsy, page_editor: cur.page_editor),
    false
  )
end

fn apply_nav_view(
  win: Display.Window,
  app: BrowserApp,
  pv: Session.PageView,
  sy: Float,
  status: Text,
  record_hist?: Bool,
  save_storage?: Bool
) : BrowserApp
  upd_tab = BrowserTab(view: pv, scroll_y: sy, page_editor: None)
  var next = replace_current_tab_win(win, app, upd_tab, false)
  next.url_editor = Desktop.editor_from_text(pv.state.url)
  next.focus = Chrome.FocusNone
  next.select_popup = None
  next.context_menu = None
  next.hover_url = None
  next.dragging_url? = false
  next.dragging_page_input? = false
  next.drag_page_hit = None
  next.caret_tick = 0
  next.status_msg = status
  if record_hist?
    raw_t = Session.extract_title_fast(pv.state.html)
    Storage.record_history(next.db, pv.state.url, raw_t)
  end
  if save_storage?
    save_view_storage(next, pv)
  end
  next = sync_loaded_fonts(win, next, pv)
  sync_window_title(win, next)
  persist_session_tabs(next)
  next
end

fn navigate_active_tab(win: Display.Window, net: Network, app: BrowserApp, raw_url: Text) : BrowserApp
  target = normalize_url(raw_url)
  cur = current_tab(app)
  vp_h = current_vp_h(app)
  if Storage.synthetic_html_for_about(app.db, target) is Some((canon_u, html))
    prev_t = Session.extract_title_fast(cur.view.state.html)
    cur_label = if prev_t.empty?: cur.view.state.url else: prev_t
    next_back = if cur.view.state.url.empty?
      cur.view.state.back_stack
    else
      cur.view.state.back_stack.append(
        Session.HistoryEntry(url: cur.view.state.url, title: cur_label)
      )
    end
    pv = build_synthetic_about_view(
      cur.view.state,
      canon_u,
      html,
      next_back,
      [],
      app.width,
      vp_h,
      app.zoom_pct,
      app.text_scale
    )
    return apply_nav_view(win, app, pv, 0.0, "Loaded #{canon_u}", false, false)
  end
  seed = Storage.load_origin_storage(app.db, Storage.origin_key(target))
  case Session.navigate_with_storage(net, cur.view.state, target, Net.default_config(), seed)
    Ok(pv_raw):
      pv0 = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
      sy = case url_fragment(pv0.state.url)
        Some(frag): clamp_tab_scroll(Session.find_anchor_y(pv0, frag) or 0.0, pv0, vp_h)
        None: 0.0
      end
      var next = apply_nav_view(
        win,
        app,
        pv0,
        0.0,
        "HTTP #{pv0.state.status} — #{pv0.state.url}",
        true,
        true
      )
      if sy > 0.0
        next = scroll_active_tab_to(win, next, sy)
      end
      next
    Error(err):
      var next = app
      next.url_editor = Desktop.editor_from_text(target)
      next.select_popup = None
      next.context_menu = None
      next.status_msg = "Navigation failed: #{err}"
      next
  end
end

fn switch_active_tab(win: Display.Window, app: BrowserApp, idx: Int) : BrowserApp
  return app if idx < 0 or idx >= app.tabs.size
  var next = app
  next.active_tab = idx
  next.focus = Chrome.FocusNone
  next.select_popup = None
  next.context_menu = None
  next.hover_url = None
  next.dragging_url? = false
  next.dragging_page_input? = false
  next.drag_page_hit = None
  next.caret_tick = 0
  act = current_tab(next)
  next.url_editor = Desktop.editor_from_text(act.view.state.url)
  next = sync_loaded_fonts(win, next, act.view)
  next = sync_find_state(Some(win), next, act, false)
  next.status_msg = act.view.state.url
  sync_window_title(win, next)
  persist_session_tabs(next)
  next
end

fn open_new_tab(win: Display.Window, app: BrowserApp) : BrowserApp
  vp_h = current_vp_h(app)
  nt = make_tab(app.width, vp_h, app.text_scale, app.zoom_pct)
  var next = app
  next.tabs = next.tabs.append(nt)
  next.active_tab = next.tabs.size - 1
  next.url_editor = Desktop.editor_select_all(Desktop.editor_from_text(nt.view.state.url))
  next.focus = Chrome.FocusUrl
  next.select_popup = None
  next.context_menu = None
  next.hover_url = None
  next.dragging_url? = false
  next.dragging_page_input? = false
  next.drag_page_hit = None
  next.caret_tick = 0
  next.status_msg = "New tab"
  next = sync_find_state(Some(win), next, nt, false)
  sync_window_title(win, next)
  persist_session_tabs(next)
  next
end

fn close_tab_at(win: Display.Window, app: BrowserApp, idx: Int) : (BrowserApp, Bool)
  if app.tabs.size <= 1
    return (app, true)
  end
  closed_u = case app.tabs.get(idx)
    Some(t): t.view.state.url.trim
    None: ""
  end
  var kept = []
  var i = 0
  while i < app.tabs.size
    if i != idx
      if app.tabs.get(i) is Some(t)
        kept = kept.append(t)
      end
    end
    i += 1
  end
  var next = app
  if not closed_u.empty?
    var stk = next.closed_tabs.append(closed_u)
    if stk.size > 20
      stk = stk.drop(stk.size - 20)
    end
    next.closed_tabs = stk
  end
  next.tabs = kept
  if next.active_tab >= next.tabs.size
    next.active_tab = next.tabs.size - 1
  else if idx < next.active_tab
    next.active_tab -= 1
  end
  (switch_active_tab(win, next, next.active_tab), false)
end

fn reopen_closed_tab(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  last_u = case app.closed_tabs.last
    Some(u): u
    None: return app
  end
  var next = app
  next.closed_tabs = app.closed_tabs.take(app.closed_tabs.size - 1)
  next = open_new_tab(win, next)
  navigate_active_tab(win, net, next, last_u)
end

fn open_url_in_new_tab(win: Display.Window, net: Network, app: BrowserApp, raw_url: Text) : BrowserApp
  next = open_new_tab(win, app)
  navigate_active_tab(win, net, next, raw_url)
end

fn run_history_back(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  st = cur.view.state
  vp_h = current_vp_h(app)
  if st.back_stack.last is Some(target_entry)
    if Storage.synthetic_html_for_about(app.db, target_entry.url) is Some((canon_u, html))
      raw_t = Session.extract_title_fast(st.html)
      cur_lbl = if raw_t.empty?: st.url else: raw_t
      pv = build_synthetic_about_view(
        st,
        canon_u,
        html,
        st.back_stack.take(st.back_stack.size - 1),
        st.forward_stack.append(Session.HistoryEntry(url: st.url, title: cur_lbl)),
        app.width,
        vp_h,
        app.zoom_pct,
        app.text_scale
      )
      return apply_nav_view(win, app, pv, 0.0, "Back -> #{canon_u}", false, false)
    end
  end
  case Session.back(net, st)
    Ok(pv_raw):
      pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
      apply_nav_view(
        win,
        app,
        pv,
        0.0,
        "Back -> #{pv.state.url}",
        false,
        not Session.local_storage(pv.state).empty?
      )
    Error(err):
      var next = app
      next.status_msg = "Back unavailable: #{err}"
      next
  end
end

fn run_history_forward(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  st = cur.view.state
  vp_h = current_vp_h(app)
  if st.forward_stack.last is Some(target_entry)
    if Storage.synthetic_html_for_about(app.db, target_entry.url) is Some((canon_u, html))
      raw_t = Session.extract_title_fast(st.html)
      cur_lbl = if raw_t.empty?: st.url else: raw_t
      pv = build_synthetic_about_view(
        st,
        canon_u,
        html,
        st.back_stack.append(Session.HistoryEntry(url: st.url, title: cur_lbl)),
        st.forward_stack.take(st.forward_stack.size - 1),
        app.width,
        vp_h,
        app.zoom_pct,
        app.text_scale
      )
      return apply_nav_view(win, app, pv, 0.0, "Forward -> #{canon_u}", false, false)
    end
  end
  case Session.forward(net, st)
    Ok(pv_raw):
      pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
      apply_nav_view(
        win,
        app,
        pv,
        0.0,
        "Forward -> #{pv.state.url}",
        false,
        not Session.local_storage(pv.state).empty?
      )
    Error(err):
      var next = app
      next.status_msg = "Forward unavailable: #{err}"
      next
  end
end

fn run_reload(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  st = cur.view.state
  vp_h = current_vp_h(app)
  if Storage.synthetic_html_for_about(app.db, st.url) is Some((canon_u, html))
    pv = build_synthetic_about_view(
      st,
      canon_u,
      html,
      st.back_stack,
      st.forward_stack,
      app.width,
      vp_h,
      app.zoom_pct,
      app.text_scale
    )
    sy = clamp_tab_scroll(cur.scroll_y, pv, vp_h)
    return apply_nav_view(win, app, pv, sy, "Reloaded #{canon_u}", false, false)
  end
  case Session.reload(net, st)
    Ok(pv_raw):
      pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
      sy = clamp_tab_scroll(cur.scroll_y, pv, vp_h)
      apply_nav_view(win, app, pv, sy, "Reloaded #{pv.state.url}", false, true)
    Error(err):
      var next = app
      next.status_msg = "Reload failed: #{err}"
      next
  end
end

fn run_devtools_eval(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  code = app.devjs_editor.text.trim
  return app if code.empty?
  cur = current_tab(app)
  vp_h = current_vp_h(app)
  case Session.eval_js_with_nav(net, cur.view, code, Net.default_config())
    Ok((pv_raw, jres)):
      pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
      var next = replace_current_tab_win(
        win,
        app,
        BrowserTab(view: pv, scroll_y: clamp_tab_scroll(cur.scroll_y, pv, vp_h), page_editor: None),
        false
      )
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.dev_output = case jres.error
        Some(err): "Error: #{err}"
        None: js_val_to_text(jres.value)
      end
      next.status_msg = "Evaluated JS"
      save_view_storage(next, pv)
      next = sync_loaded_fonts(win, next, pv)
      sync_window_title(win, next)
      persist_session_tabs(next)
      next
    Error(err):
      var next = app
      next.dev_output = "Error: #{err}"
      next.status_msg = "JS error: #{err}"
      next
  end
end

fn step_find_match(win: Display.Window, app: BrowserApp, forward?: Bool) : BrowserApp
  return app if app.find_match_total <= 0
  var next = app
  next.find_match_index = if forward?
    if app.find_match_index >= app.find_match_total: 1 else: app.find_match_index + 1
  else if app.find_match_index <= 1
    app.find_match_total
  else
    app.find_match_index - 1
  end
  if next.find_matches.get(next.find_match_index - 1) is Some(m)
    vp_h = current_vp_h(next)
    next = scroll_active_tab_to(win, next, m.y - vp_h * 0.35)
  end
  next
end

fn current_page_editor_opts(
  win: Display.Window,
  dl: Paint.DisplayList,
  focus_nid: Option(Int),
  page_ed: Option(Desktop.TextInputEditor),
  caret_vis?: Bool
) : Desktop.EditorPaintOpts
  if focus_nid is Some(fnid) and page_ed is Some(ped)
    for hr in dl.hit_regions
      if hr.node_id == fnid
        if hr.kind is Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _) and
          itype != "select" and
          itype != "checkbox" and
          itype != "radio"
          (sx, sy) = Desktop.editor_scroll_for_hit(Some(win), dl, hr, ped, itype)
          return Desktop.EditorPaintOpts(caret_visible?: caret_vis?, scroll_x: sx, scroll_y: sy)
        end
      end
    end
  end
  Desktop.EditorPaintOpts(caret_visible?: caret_vis?, scroll_x: 0.0, scroll_y: 0.0)
end

fn render_browser_frame(win: Display.Window, app: BrowserApp) : (
  List(Display.DrawCmd),
  Desktop.ImageCache
)
  act = current_tab(app)
  vp_y = Chrome.viewport_y(app.find_open?)
  vp_h = current_vp_h(app)
  (focus_nid, page_ed) = case app.focus
    Chrome.FocusPage(node_id: nid): (Some(nid), act.page_editor)
    Chrome.FocusNone | Chrome.FocusUrl | Chrome.FocusFind | Chrome.FocusDevJs: (None, None)
  end
  caret_vis? = ((app.caret_tick / 30) % 2) == 0
  ed_opts = current_page_editor_opts(win, act.view.display_list, focus_nid, page_ed, caret_vis?)
  (page_cmds, upd_cache) = Desktop.paint_to_display_cmds_ex(
    Some(win),
    act.view.display_list,
    0.0,
    vp_y,
    act.scroll_y,
    app.width,
    vp_h,
    app.image_cache,
    focus_nid,
    page_ed,
    ed_opts
  )
  find_cmds = if app.find_open? and not app.find_matches.empty?
    Chrome.render_find_highlights(
      app.find_matches,
      app.find_match_index,
      vp_y,
      act.scroll_y,
      app.width,
      vp_h
    )
  else
    []
  end
  snap_txt = if app.devtools_open? and app.devtools_tab == Chrome.DevDom
    Session.format_agent_snapshot(Session.agent_snapshot(act.view))
  else
    ""
  end
  chrome_cmds = Chrome.render_chrome_ex(
    Some(win),
    to_chrome_state(app),
    act.view,
    snap_txt,
    caret_vis?
  )
  popup_cmds = case app.select_popup
    Some(pop): Desktop.render_select_popup(pop, app.width, app.height)
    None: []
  end
  ctx_cmds = case app.context_menu
    Some(cm): Chrome.render_context_menu(cm, app.width, app.height)
    None: []
  end
  base_cmds = [Display.Clear(color: Display.hex(0xFFFFFF))].concat(page_cmds).concat(find_cmds)
    .concat(chrome_cmds).concat(popup_cmds).concat(ctx_cmds)
  (base_cmds, upd_cache)
end

fn export_png_screenshot(win: Display.Window, files: Files, app: BrowserApp) : BrowserApp
  (cmds_now, c_now) = render_browser_frame(win, app)
  var next = app
  next.image_cache = c_now
  _p = Display.present(win, cmds_now)
  case Display.render_png(win)
    Ok(png_bs):
      case files.write_bytes("mobrowse-screenshot.png", png_bs)
        Ok(_): next.status_msg = "Saved mobrowse-screenshot.png (#{png_bs.size} bytes)"
        Error(_): next.status_msg = "PNG save failed"
      end
    Error(_): next.status_msg = "PNG render failed"
  end
  next
end

fn hover_cursor_for(app: BrowserApp, mx: Float, my: Float) : Display.Cursor
  case Chrome.hit_test_chrome(to_chrome_state(app), mx, my)
    Chrome.HitUrlBar | Chrome.HitFindInput | Chrome.HitDevJsInput: Display.CursorText
    Chrome.HitViewport(x: vx, y: vy):
      act = current_tab(app)
      Desktop.cursor_for_hit(Desktop.hit_test(act.view.display_list, vx, vy, act.scroll_y))
    Chrome.HitChromeEmpty: Display.CursorDefault
    Chrome.HitTab(index: _) | Chrome.HitTabClose(index: _) | Chrome.HitNewTab | Chrome.HitBack | Chrome
      .HitForward | Chrome.HitReload | Chrome.HitBookmarkToggle | Chrome.HitGo | Chrome
      .HitFindToggle | Chrome.HitDevToolsToggle | Chrome.HitSavePng | Chrome.HitFindPrev | Chrome
      .HitFindNext | Chrome.HitFindClose | Chrome.HitDevTab(tab: _) | Chrome.HitDevJsRun: Display
      .CursorPointer
  end
end

fn link_hover_at(app: BrowserApp, mx: Float, my: Float) : Option(Text)
  case Chrome.hit_test_chrome(to_chrome_state(app), mx, my)
    Chrome.HitViewport(x: vx, y: vy):
      act = current_tab(app)
      case Desktop.hit_test(act.view.display_list, vx, vy, act.scroll_y)
        Some(hr):
          case hr.kind
            Paint.HitLink(href: href): Some(href)
            Paint.HitInput(name: _, input_type: _, value: _, placeholder: _) | Paint.HitCheckbox(
              name: _,
              value: _,
              checked?: _
            ) | Paint.HitButton(name: _, value: _) | Paint.HitSubmit(
              form_node_id: _,
              name: _,
              value: _
            ) | Paint.HitToggleDetails(details_node_id: _, open?: _): None
          end
        None: None
      end
    Chrome.HitTab(index: _) | Chrome.HitTabClose(index: _) | Chrome.HitNewTab | Chrome.HitBack | Chrome
      .HitForward | Chrome.HitReload | Chrome.HitUrlBar | Chrome.HitBookmarkToggle | Chrome.HitGo | Chrome
      .HitFindToggle | Chrome.HitDevToolsToggle | Chrome.HitSavePng | Chrome.HitFindInput | Chrome
      .HitFindPrev | Chrome.HitFindNext | Chrome.HitFindClose | Chrome.HitDevTab(tab: _) | Chrome
      .HitDevJsInput | Chrome.HitDevJsRun | Chrome.HitChromeEmpty: None
  end
end

fn is_page_textarea(dl: Paint.DisplayList, node_id: Int) : Bool
  for hr in dl.hit_regions
    if hr.node_id == node_id
      return case hr.kind
        Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _): itype == "textarea"
        Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
          name: _,
          value: _
        ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
          details_node_id: _,
          open?: _
        ): false
      end
    end
  end
  false
end

fn commit_page_select(win: Display.Window, app: BrowserApp, nid: Int, opt_val: Text) : BrowserApp
  cur = current_tab(app)
  vp_h = current_vp_h(app)
  pv = calibrate_view_zoom(
    Session.set_input_value(cur.view, nid, opt_val),
    app.text_scale,
    app.width,
    vp_h,
    app.zoom_pct
  )
  var next = replace_current_tab_win(
    win,
    app,
    BrowserTab(view: pv, scroll_y: clamp_tab_scroll(cur.scroll_y, pv, vp_h), page_editor: None),
    false
  )
  next.select_popup = None
  next.focus = Chrome.FocusPage(node_id: nid)
  next.status_msg = "Selected: #{opt_val}"
  next
end

fn toggle_current_bookmark(app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  url = cur.view.state.url
  title = Session.extract_title_fast(cur.view.state.html)
  saved? = Storage.toggle_bookmark(app.db, url, title)
  var next = app
  next.select_popup = None
  next.context_menu = None
  next.status_msg = if saved?: "Bookmarked #{url}" else: "Removed bookmark #{url}"
  next
end

fn save_page_as(win: Display.Window, files: Files, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  base_name = filename_from_url(cur.view.state.url, "page.html")
  def_name = if base_name.contains?("."): base_name else: "#{base_name}.html"
  var next = app
  case Display.save_file_dialog(win, "Save Page As", def_name, "html")
    Ok(Some(path)):
      raw_bs = cur.view.state.html.bytes
      case files.write_bytes(path, raw_bs)
        Ok(_):
          Storage.record_download(next.db, cur.view.state.url, def_name, path, raw_bs.size, "saved")
          next.status_msg = "Saved page to #{path}"
        Error(_):
          Storage.record_download(next.db, cur.view.state.url, def_name, path, 0, "failed")
          next.status_msg = "Save page failed"
      end
    Ok(None): next.status_msg = "Save page cancelled"
    Error(_): next.status_msg = "Save dialog unavailable"
  end
  next
end

fn download_link_url(win: Display.Window, net: Network, files: Files, app: BrowserApp, href: Text) : BrowserApp
  cur = current_tab(app)
  abs_url = resolve_target_url(cur.view.state.url, href)
  fname = filename_from_url(abs_url, "download.bin")
  var next = app
  target_u = case Url.parse(abs_url)
    Ok(u): u
    Error(err):
      next.status_msg = "Invalid download URL: #{err}"
      return next
  end
  case Display.save_file_dialog(win, "Download As", fname, "")
    Ok(Some(path)):
      case Net.fetch(
        net,
        cur.view.state.cookies,
        "GET",
        target_u,
        None,
        Some(cur.view.state.url),
        [],
        Net.default_config()
      )
        Ok((resp, _)):
          case files.write_bytes(path, resp.body)
            Ok(_):
              Storage.record_download(
                next.db,
                Url.to_text(resp.final_url),
                fname,
                path,
                resp.body.size,
                "saved"
              )
              next.status_msg = "Downloaded #{fname} (#{resp.body.size} bytes)"
            Error(_):
              Storage.record_download(next.db, abs_url, fname, path, 0, "failed")
              next.status_msg = "Download write failed"
          end
        Error(err):
          Storage.record_download(next.db, abs_url, fname, path, 0, "failed")
          next.status_msg = "Download failed: #{err}"
      end
    Ok(None): next.status_msg = "Download cancelled"
    Error(_): next.status_msg = "Save dialog unavailable"
  end
  next
end

fn handle_page_click(win: Display.Window, net: Network, app: BrowserApp, vx: Float, vy: Float) : BrowserApp
  cur = current_tab(app)
  vp_h = current_vp_h(app)
  vp_y = Chrome.viewport_y(app.find_open?)
  doc_y = vy + cur.scroll_y
  case Desktop.hit_test(cur.view.display_list, vx, vy, cur.scroll_y)
    None:
      var next = app
      next.focus = Chrome.FocusNone
      next.select_popup = None
      next.dragging_page_input? = false
      next.drag_page_hit = None
      next
    Some(hr):
      case hr.kind
        Paint.HitInput(name: _, input_type: itype, value: iv, placeholder: _):
          if itype == "select"
            var next = replace_current_tab(
              app,
              BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: None)
            )
            next.focus = Chrome.FocusPage(node_id: hr.node_id)
            next.dragging_page_input? = false
            next.drag_page_hit = None
            next.select_popup = Desktop.open_select_popup(
              cur.view.doc,
              hr,
              cur.view.state.form_values,
              0.0,
              vp_y,
              cur.scroll_y
            )
            return next
          end
          cur_v = cur.view.state.form_values.get("#{hr.node_id}") or iv
          base_ed = if app.focus == Chrome.FocusPage(node_id: hr.node_id) and
            cur.page_editor is Some(prev_ed) and
            prev_ed.text == cur_v
            prev_ed
          else
            Desktop.editor_from_text(cur_v)
          end
          abs_y = vy + vp_y
          idx = Desktop.editor_click_index_in_hit(
            Some(win),
            cur.view.display_list,
            hr,
            base_ed,
            itype,
            0.0,
            vp_y,
            cur.scroll_y,
            vx,
            abs_y
          )
          dx = vx - app.last_click_x
          dy = abs_y - app.last_click_y
          dbl? = app.focus == Chrome.FocusPage(node_id: hr.node_id) and
            app.click_ticks_ago <= 18 and
            dx * dx + dy * dy <= 36.0
          ed = if dbl?
            Desktop.editor_select_word_at(base_ed, idx)
          else
            Desktop.TextInputEditor(text: cur_v, cursor: idx, anchor: idx)
          end
          var next = replace_current_tab(
            app,
            BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: Some(ed))
          )
          next.focus = Chrome.FocusPage(node_id: hr.node_id)
          next.select_popup = None
          next.dragging_page_input? = not dbl?
          next.drag_page_hit = Some(hr)
          next.last_click_x = vx
          next.last_click_y = abs_y
          next.click_ticks_ago = 0
          next.caret_tick = 0
          next
        Paint.HitLink(href: href):
          href_low = href.trim.ascii_lowercase
          cur_low = cur.view.state.url.trim.ascii_lowercase
          if href_low.starts_with?("about:") or cur_low.starts_with?("about:")
            return navigate_active_tab(win, net, app, href)
          end
          link_abs = resolve_target_url(cur.view.state.url, href)
          if Storage.origin_key(link_abs) != Storage.origin_key(cur.view.state.url)
            return navigate_active_tab(win, net, app, link_abs)
          end
          var next = app
          next.focus = Chrome.FocusNone
          next.select_popup = None
          next.dragging_page_input? = false
          next.drag_page_hit = None
          case Session.click_at(net, cur.view, vx, doc_y)
            Ok((pv_raw, msg)):
              pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
              navigated? = pv.state.url != cur.view.state.url
              next_sy = if navigated?
                0.0
              else
                clamp_tab_scroll(cur.scroll_y, pv, vp_h)
              end
              apply_nav_view(
                win,
                next,
                pv,
                next_sy,
                "Clicked (#{msg}) — #{pv.state.url}",
                navigated?,
                true
              )
            Error(err):
              next.status_msg = "Click failed: #{err}"
              next
          end
        Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(name: _, value: _) | Paint
          .HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
            details_node_id: _,
            open?: _
          ):
          var next = app
          next.focus = Chrome.FocusNone
          next.select_popup = None
          next.dragging_page_input? = false
          next.drag_page_hit = None
          case Session.click_at(net, cur.view, vx, doc_y)
            Ok((pv_raw, msg)):
              pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
              navigated? = pv.state.url != cur.view.state.url
              next_sy = if navigated?
                0.0
              else
                clamp_tab_scroll(cur.scroll_y, pv, vp_h)
              end
              apply_nav_view(
                win,
                next,
                pv,
                next_sy,
                "Clicked (#{msg}) — #{pv.state.url}",
                navigated?,
                true
              )
            Error(err):
              next.status_msg = "Click failed: #{err}"
              next
          end
      end
  end
end

fn handle_chrome_click(
  win: Display.Window,
  net: Network,
  files: Files,
  app: BrowserApp,
  hit: Chrome.ChromeHit,
  mx: Float,
  my: Float
) : (BrowserApp, Bool)
  case hit
    Chrome.HitTab(index: ti): (switch_active_tab(win, app, ti), true)
    Chrome.HitTabClose(index: ti):
      (next_app, quit?) = close_tab_at(win, app, ti)
      (next_app, not quit?)
    Chrome.HitNewTab: (open_new_tab(win, app), true)
    Chrome.HitBack: (run_history_back(win, net, app), true)
    Chrome.HitForward: (run_history_forward(win, net, app), true)
    Chrome.HitReload: (run_reload(win, net, app), true)
    Chrome.HitUrlBar:
      idx = Chrome.url_editor_click_index(Some(win), app.url_editor, app.width, mx)
      dx = mx - app.last_click_x
      dy = my - app.last_click_y
      dbl? = app.focus == Chrome.FocusUrl and
        app.click_ticks_ago <= 18 and
        dx * dx + dy * dy <= 36.0
      var next = app
      next.focus = Chrome.FocusUrl
      next.url_editor = if dbl?
        Desktop.editor_select_word_at(app.url_editor, idx)
      else
        Desktop.TextInputEditor(text: app.url_editor.text, cursor: idx, anchor: idx)
      end
      next.select_popup = None
      next.dragging_url? = not dbl?
      next.dragging_page_input? = false
      next.drag_page_hit = None
      next.last_click_x = mx
      next.last_click_y = my
      next.click_ticks_ago = 0
      next.caret_tick = 0
      (next, true)
    Chrome.HitBookmarkToggle: (toggle_current_bookmark(app), true)
    Chrome.HitGo: (navigate_active_tab(win, net, app, app.url_editor.text), true)
    Chrome.HitFindToggle:
      var next = app
      next.find_open? = not app.find_open?
      if next.find_open?
        next.focus = Chrome.FocusFind
      else
        next.focus = Chrome.FocusNone
      end
      next.caret_tick = 0
      (resize_all_tabs_with_opt(Some(win), next), true)
    Chrome.HitDevToolsToggle:
      var next = app
      next.devtools_open? = not app.devtools_open?
      (resize_all_tabs_with_opt(Some(win), next), true)
    Chrome.HitSavePng: (export_png_screenshot(win, files, app), true)
    Chrome.HitFindInput:
      var next = app
      next.focus = Chrome.FocusFind
      next.select_popup = None
      next.caret_tick = 0
      (next, true)
    Chrome.HitFindPrev: (step_find_match(win, app, false), true)
    Chrome.HitFindNext: (step_find_match(win, app, true), true)
    Chrome.HitFindClose:
      var next = app
      next.find_open? = false
      next.focus = Chrome.FocusNone
      (resize_all_tabs_with_opt(Some(win), next), true)
    Chrome.HitDevTab(tab: dtab):
      var next = app
      next.devtools_tab = dtab
      next.select_popup = None
      if dtab == Chrome.DevConsole
        next.focus = Chrome.FocusDevJs
        next.caret_tick = 0
      end
      (next, true)
    Chrome.HitDevJsInput:
      var next = app
      next.focus = Chrome.FocusDevJs
      next.select_popup = None
      next.caret_tick = 0
      (next, true)
    Chrome.HitDevJsRun: (run_devtools_eval(win, net, app), true)
    Chrome.HitChromeEmpty:
      var next = app
      next.focus = Chrome.FocusNone
      next.select_popup = None
      (next, true)
    Chrome.HitViewport(x: vx, y: vy): (handle_page_click(win, net, app, vx, vy), true)
  end
end

fn handle_browser_text_input(win: Display.Window, app: BrowserApp, raw_txt: Text) : (
  BrowserApp,
  Bool
)
  case app.focus
    Chrome.FocusUrl:
      (next_ed, out) = Desktop.editor_handle_text_input(app.url_editor, raw_txt)
      return (app, false) if out != Desktop.EditorChanged
      var next = app
      next.url_editor = next_ed
      (next, true)
    Chrome.FocusFind:
      (next_ed, out) = Desktop.editor_handle_text_input(app.find_editor, raw_txt)
      return (app, false) if out != Desktop.EditorChanged
      var next = app
      next.find_editor = next_ed
      next = sync_find_state(Some(win), next, current_tab(next), true)
      (next, true)
    Chrome.FocusDevJs:
      (next_ed, out) = Desktop.editor_handle_text_input(app.devjs_editor, raw_txt)
      return (app, false) if out != Desktop.EditorChanged
      var next = app
      next.devjs_editor = next_ed
      (next, true)
    Chrome.FocusPage(node_id: fnid):
      cur = current_tab(app)
      case cur.page_editor
        Some(ped):
          ml? = is_page_textarea(cur.view.display_list, fnid)
          (next_ed, out) = Desktop.editor_handle_text_input_mode(ped, raw_txt, ml?)
          return (app, false) if out != Desktop.EditorChanged
          vp_h = current_vp_h(app)
          pv = calibrate_view_zoom(
            Session.set_input_value(cur.view, fnid, next_ed.text),
            app.text_scale,
            app.width,
            vp_h,
            app.zoom_pct
          )
          (
            replace_current_tab_win(
              win,
              app,
              BrowserTab(view: pv, scroll_y: cur.scroll_y, page_editor: Some(next_ed)),
              false
            ),
            true
          )
        None: (app, false)
      end
    Chrome.FocusNone: (app, false)
  end
end

fn handle_focused_key(
  win: Display.Window,
  net: Network,
  app: BrowserApp,
  k: Text,
  mods: Display.Modifiers
) : (BrowserApp, Bool)
  case app.focus
    Chrome.FocusUrl:
      (next_ed, out) = Desktop.editor_handle_key(win, app.url_editor, k, mods)
      next = case out
        Desktop.EditorSubmitted: navigate_active_tab(win, net, app, next_ed.text)
        Desktop.EditorCancelled:
          var upd = app
          upd.focus = Chrome.FocusNone
          upd.url_editor = Desktop.editor_from_text((current_tab(app)).view.state.url)
          upd
        Desktop.EditorChanged | Desktop.EditorUnchanged:
          var upd = app
          upd.url_editor = next_ed
          upd
      end
      (next, true)
    Chrome.FocusFind:
      (next_ed, out) = Desktop.editor_handle_key(win, app.find_editor, k, mods)
      next = case out
        Desktop.EditorCancelled:
          var upd = app
          upd.find_open? = false
          upd.focus = Chrome.FocusNone
          resize_all_tabs_with_opt(Some(win), upd)
        Desktop.EditorSubmitted: step_find_match(win, app, not mods.shift?)
        Desktop.EditorChanged:
          var upd = app
          upd.find_editor = next_ed
          sync_find_state(Some(win), upd, current_tab(upd), true)
        Desktop.EditorUnchanged:
          var upd = app
          upd.find_editor = next_ed
          upd
      end
      (next, true)
    Chrome.FocusDevJs:
      (next_ed, out) = Desktop.editor_handle_key(win, app.devjs_editor, k, mods)
      var upd = app
      upd.devjs_editor = next_ed
      next = case out
        Desktop.EditorSubmitted: run_devtools_eval(win, net, upd)
        Desktop.EditorCancelled:
          upd.focus = Chrome.FocusNone
          upd
        Desktop.EditorChanged | Desktop.EditorUnchanged: upd
      end
      (next, true)
    Chrome.FocusPage(node_id: fnid):
      cur = current_tab(app)
      vp_h = current_vp_h(app)
      case cur.page_editor
        Some(ped):
          ml? = is_page_textarea(cur.view.display_list, fnid)
          (next_ed, out) = Desktop.editor_handle_key_mode(win, ped, k, mods, ml?)
          case out
            Desktop.EditorChanged:
              pv = calibrate_view_zoom(
                Session.set_input_value(cur.view, fnid, next_ed.text),
                app.text_scale,
                app.width,
                vp_h,
                app.zoom_pct
              )
              (
                replace_current_tab_win(
                  win,
                  app,
                  BrowserTab(view: pv, scroll_y: cur.scroll_y, page_editor: Some(next_ed)),
                  false
                ),
                true
              )
            Desktop.EditorUnchanged:
              if next_ed != ped
                (
                  replace_current_tab(
                    app,
                    BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: Some(next_ed))
                  ),
                  true
                )
              else
                (app, false)
              end
            Desktop.EditorCancelled:
              var upd = replace_current_tab(
                app,
                BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: None)
              )
              upd.focus = Chrome.FocusNone
              (upd, true)
            Desktop.EditorSubmitted:
              case Session.press_key(net, cur.view, "Enter")
                Ok((pv_raw, _)):
                  pv = calibrate_view_zoom(pv_raw, app.text_scale, app.width, vp_h, app.zoom_pct)
                  (
                    apply_nav_view(win, app, pv, 0.0, "Submitted — #{pv.state.url}", true, true),
                    true
                  )
                Error(_): (app, false)
              end
          end
        None: (app, false)
      end
    Chrome.FocusNone:
      cur = current_tab(app)
      vp_h = current_vp_h(app)
      step = if k == "PageDown"
        vp_h * 0.85
      else if k == "PageUp"
        0.0 - vp_h * 0.85
      else if k == "ArrowDown"
        48.0
      else if k == "ArrowUp"
        0.0 - 48.0
      else
        0.0
      end
      if step != 0.0
        next = scroll_active_tab_to(win, app, cur.scroll_y + step)
        if next.tabs.get(next.active_tab).map(fn(t) t.scroll_y end) != Some(cur.scroll_y)
          return (next, true)
        end
      end
      (app, false)
  end
end

fn clamp_opt_idx(i: Int, size: Int) : Int
  return 0 if size <= 0
  if i < 0
    0
  else if i >= size
    size - 1
  else
    i
  end
end

fn handle_popup_key_browser(win: Display.Window, app: BrowserApp, pop: Desktop.SelectPopup, k: Text) : (
  BrowserApp,
  Bool
)
  if k == "Escape" or pop.options.empty?
    var next = app
    next.select_popup = None
    return (next, true)
  end
  if k == "ArrowDown" or k == "ArrowUp"
    cur = pop.hover_index or 0
    nxt = clamp_opt_idx(if k == "ArrowDown": cur + 1 else: cur - 1, pop.options.size)
    var upd_pop = pop
    upd_pop.hover_index = Some(nxt)
    var next = app
    next.select_popup = Some(upd_pop)
    return (next, true)
  end
  if k == "Enter" or k == " "
    idx = clamp_opt_idx(pop.hover_index or 0, pop.options.size)
    return case pop.options.get(idx)
      Some((opt_val, _, _)): (commit_page_select(win, app, pop.node_id, opt_val), true)
      None:
        var next = app
        next.select_popup = None
        (next, true)
    end
  end
  (app, false)
end

fn execute_menu_command(
  win: Display.Window,
  net: Network,
  files: Files,
  app: BrowserApp,
  id: Text,
  link_href: Option(Text)
) : (BrowserApp, Bool)
  case id
    "file.new_tab": (open_new_tab(win, app), true)
    "file.reopen_tab": (reopen_closed_tab(win, net, app), true)
    "file.save_page" | "save_page": (save_page_as(win, files, app), true)
    "file.downloads": (navigate_active_tab(win, net, app, "about:downloads"), true)
    "file.save_png": (export_png_screenshot(win, files, app), true)
    "file.quit": (app, false)
    "edit.find":
      var next = app
      next.find_open? = true
      next.focus = Chrome.FocusFind
      next.caret_tick = 0
      (resize_all_tabs_with_opt(Some(win), next), true)
    "view.reload" | "reload": (run_reload(win, net, app), true)
    "view.zoom_in": (adjust_zoom(win, app, app.zoom_pct + 10), true)
    "view.zoom_out": (adjust_zoom(win, app, app.zoom_pct - 10), true)
    "view.zoom_reset": (adjust_zoom(win, app, 100), true)
    "view.devtools":
      var next = app
      next.devtools_open? = not app.devtools_open?
      (resize_all_tabs_with_opt(Some(win), next), true)
    "inspect":
      var next = app
      next.devtools_open? = true
      next.devtools_tab = Chrome.DevDom
      (resize_all_tabs_with_opt(Some(win), next), true)
    "history.back" | "back": (run_history_back(win, net, app), true)
    "history.forward" | "forward": (run_history_forward(win, net, app), true)
    "history.bookmarks": (navigate_active_tab(win, net, app, "about:bookmarks"), true)
    "history.history": (navigate_active_tab(win, net, app, "about:history"), true)
    "open_link_tab":
      case link_href
        Some(h):
          abs = resolve_target_url((current_tab(app)).view.state.url, h)
          (open_url_in_new_tab(win, net, app, abs), true)
        None: (app, true)
      end
    "copy_link":
      var next = app
      if link_href is Some(h)
        abs = resolve_target_url((current_tab(app)).view.state.url, h)
        _cb = Display.clipboard_set(win, abs)
        next.status_msg = "Copied link: #{abs}"
      end
      (next, true)
    "download_link":
      case link_href
        Some(h): (download_link_url(win, net, files, app, h), true)
        None: (app, true)
      end
    _: (app, true)
  end
end

fn handle_browser_key_down(
  win: Display.Window,
  net: Network,
  files: Files,
  app: BrowserApp,
  k: Text,
  mods: Display.Modifiers
) : (BrowserApp, Bool, Bool)
  if app.select_popup is Some(pop)
    (next_p, changed?) = handle_popup_key_browser(win, app, pop, k)
    return (next_p, true, changed?)
  end
  if k == "Escape" and app.context_menu is Some(_)
    var next = app
    next.context_menu = None
    return (next, true, true)
  end
  short? = mods.ctrl? or mods.meta?
  low = k.ascii_lowercase
  if short? and low == "l"
    var next = app
    next.focus = Chrome.FocusUrl
    next.url_editor = Desktop.editor_select_all(app.url_editor)
    next.caret_tick = 0
    return (next, true, true)
  else if short? and low == "d"
    return (toggle_current_bookmark(app), true, true)
  else if short? and low == "b"
    return (navigate_active_tab(win, net, app, "about:bookmarks"), true, true)
  else if short? and low == "h"
    return (navigate_active_tab(win, net, app, "about:history"), true, true)
  else if short? and low == "j"
    return (navigate_active_tab(win, net, app, "about:downloads"), true, true)
  else if short? and (k == "=" or k == "+")
    return (adjust_zoom(win, app, app.zoom_pct + 10), true, true)
  else if short? and (k == "-" or k == "_")
    return (adjust_zoom(win, app, app.zoom_pct - 10), true, true)
  else if short? and k == "0"
    return (adjust_zoom(win, app, 100), true, true)
  else if short? and mods.shift? and low == "t"
    return (reopen_closed_tab(win, net, app), true, true)
  else if short? and low == "t"
    return (open_new_tab(win, app), true, true)
  else if short? and k == "1"
    return (switch_active_tab(win, app, 0), true, true)
  else if short? and k == "2"
    return (switch_active_tab(win, app, 1), true, true)
  else if short? and k == "3"
    return (switch_active_tab(win, app, 2), true, true)
  else if short? and k == "4"
    return (switch_active_tab(win, app, 3), true, true)
  else if short? and k == "5"
    return (switch_active_tab(win, app, 4), true, true)
  else if short? and k == "6"
    return (switch_active_tab(win, app, 5), true, true)
  else if short? and k == "7"
    return (switch_active_tab(win, app, 6), true, true)
  else if short? and k == "8"
    return (switch_active_tab(win, app, 7), true, true)
  else if short? and k == "9"
    return (switch_active_tab(win, app, app.tabs.size - 1), true, true)
  else if short? and low == "w"
    (next_app, quit?) = close_tab_at(win, app, app.active_tab)
    return (next_app, not quit?, true)
  else if (short? and low == "r") or k == "F5"
    return (run_reload(win, net, app), true, true)
  else if (mods.alt? and k == "ArrowLeft") or (mods.meta? and k == "[")
    return (run_history_back(win, net, app), true, true)
  else if (mods.alt? and k == "ArrowRight") or (mods.meta? and k == "]")
    return (run_history_forward(win, net, app), true, true)
  else if short? and low == "f"
    var next = app
    next.find_open? = true
    next.focus = Chrome.FocusFind
    next.caret_tick = 0
    return (resize_all_tabs_with_opt(Some(win), next), true, true)
  else if k == "F12" or (short? and mods.shift? and low == "i")
    var next = app
    next.devtools_open? = not app.devtools_open?
    return (resize_all_tabs_with_opt(Some(win), next), true, true)
  else if short? and mods.shift? and low == "s"
    return (save_page_as(win, files, app), true, true)
  else if short? and low == "s"
    return (export_png_screenshot(win, files, app), true, true)
  else if short? and low == "q"
    return (app, false, false)
  end
  (next, changed?) = handle_focused_key(win, net, app, k, mods)
  (next, true, changed?)
end

fn browser_handle_mouse_move(
  win: Display.Window,
  app: BrowserApp,
  last_cursor: Display.Cursor,
  mx: Float,
  my: Float
) : (BrowserApp, Display.Cursor, Bool, Bool)
  var out = app
  out.last_mx = mx
  out.last_my = my
  if out.dragging_url? and out.focus == Chrome.FocusUrl
    idx = Chrome.url_editor_click_index(Some(win), out.url_editor, out.width, mx)
    if idx != out.url_editor.cursor
      out.url_editor = Desktop.TextInputEditor(
        text: out.url_editor.text,
        cursor: idx,
        anchor: out.url_editor.anchor
      )
      out.caret_tick = 0
      return (out, Display.CursorText, true, true)
    end
    return (out, Display.CursorText, true, false)
  end
  if out.dragging_page_input? and
    out.focus is Chrome.FocusPage(node_id: _fnid) and
    out.drag_page_hit is Some(hr)
    cur = current_tab(out)
    if cur.page_editor is Some(ped) and
      hr.kind is Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _)
      vp_y = Chrome.viewport_y(out.find_open?)
      idx = Desktop.editor_click_index_in_hit(
        Some(win),
        cur.view.display_list,
        hr,
        ped,
        itype,
        0.0,
        vp_y,
        cur.scroll_y,
        mx,
        my
      )
      if idx != ped.cursor
        next_ed = Desktop.TextInputEditor(text: ped.text, cursor: idx, anchor: ped.anchor)
        out = replace_current_tab(
          out,
          BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: Some(next_ed))
        )
        out.caret_tick = 0
        out.dragging_page_input? = true
        out.drag_page_hit = Some(hr)
        return (out, Display.CursorText, true, true)
      end
      return (out, Display.CursorText, true, false)
    end
  end
  if out.context_menu is Some(cm)
    return case Chrome.hit_test_context_menu(cm, out.width, out.height, mx, my)
      Some((idx, _)):
        if last_cursor != Display.CursorPointer
          _sc = Display.set_cursor(win, Display.CursorPointer)
        end
        if cm.hover_index != Some(idx)
          var upd_cm = cm
          upd_cm.hover_index = Some(idx)
          out.context_menu = Some(upd_cm)
          (out, Display.CursorPointer, true, true)
        else
          (out, Display.CursorPointer, true, false)
        end
      None:
        if last_cursor != Display.CursorDefault
          _sc = Display.set_cursor(win, Display.CursorDefault)
        end
        if cm.hover_index is Some(_)
          var upd_cm = cm
          upd_cm.hover_index = None
          out.context_menu = Some(upd_cm)
          (out, Display.CursorDefault, true, true)
        else
          (out, Display.CursorDefault, true, false)
        end
    end
  end
  if out.select_popup is Some(pop)
    return case Desktop.hit_test_select_popup(pop, out.width, out.height, mx, my)
      Some((idx, _, _)):
        if last_cursor != Display.CursorPointer
          _sc = Display.set_cursor(win, Display.CursorPointer)
        end
        if pop.hover_index != Some(idx)
          var upd_pop = pop
          upd_pop.hover_index = Some(idx)
          out.select_popup = Some(upd_pop)
          (out, Display.CursorPointer, true, true)
        else
          (out, Display.CursorPointer, true, false)
        end
      None:
        if last_cursor != Display.CursorDefault
          _sc = Display.set_cursor(win, Display.CursorDefault)
        end
        (out, Display.CursorDefault, true, false)
    end
  end
  next_cur = hover_cursor_for(out, mx, my)
  if next_cur != last_cursor
    _sc = Display.set_cursor(win, next_cur)
  end
  next_hover = link_hover_at(out, mx, my)
  if next_hover != out.hover_url
    out.hover_url = next_hover
    return (out, next_cur, true, true)
  end
  (out, next_cur, true, false)
end

fn browser_handle_scroll(
  win: Display.Window,
  app: BrowserApp,
  last_cursor: Display.Cursor,
  sdx: Float,
  sdy: Float
) : (BrowserApp, Display.Cursor, Bool, Bool)
  cur = current_tab(app)
  if Chrome.hit_test_chrome(to_chrome_state(app), app.last_mx, app.last_my) is
    Chrome.HitViewport(x: vx, y: vy) and
    not cur.view.display_list.scroll_regions.empty?
    z = app.zoom_pct.to_float / 100.0
    var unscaled_view = cur.view
    if app.zoom_pct != 100
      unscaled_view.display_list = scale_display_list(unscaled_view.display_list, 1.0 / z)
    end
    (pv_sub, moved?) = Session.scroll_container_at(
      unscaled_view,
      vx / z,
      (vy + cur.scroll_y) / z,
      (0.0 - sdx * 40.0) / z,
      (0.0 - sdy * 40.0) / z
    )
    if moved?
      var fin_pv = pv_sub
      if app.zoom_pct != 100
        fin_pv.display_list = scale_display_list(fin_pv.display_list, z)
        fin_pv.layout.content_height = fin_pv.layout.content_height * z
      end
      var next = replace_current_tab_win(
        win,
        app,
        BrowserTab(view: fin_pv, scroll_y: cur.scroll_y, page_editor: cur.page_editor),
        false
      )
      next.select_popup = None
      next.context_menu = None
      return (next, last_cursor, true, true)
    end
  end
  scrolled = scroll_active_tab_to(win, app, cur.scroll_y - sdy * 40.0)
  changed_sy? = (current_tab(scrolled)).scroll_y != cur.scroll_y
  if changed_sy? or app.select_popup is Some(_) or app.context_menu is Some(_)
    var next = scrolled
    next.select_popup = None
    next.context_menu = None
    (next, last_cursor, true, true)
  else
    (app, last_cursor, true, false)
  end
end

fn dispatch_browser_event(
  win: Display.Window,
  net: Network,
  files: Files,
  app: BrowserApp,
  last_cursor: Display.Cursor,
  ev: Display.Event
) : (BrowserApp, Display.Cursor, Bool, Bool)
  case ev
    Display.CloseRequested: (app, last_cursor, false, false)
    Display.RedrawRequested: (app, last_cursor, true, true)
    Display.FocusChanged(focused?: _) | Display.KeyUp(key: _, modifiers: _) | Display.FileDropped(
      path: _
    ): (app, last_cursor, true, false)
    Display.MouseUp(x: _, y: _, button: _, modifiers: _):
      var next = app
      next.dragging_url? = false
      next.dragging_page_input? = false
      next.drag_page_hit = None
      (next, last_cursor, true, false)
    Display.Resized(width: w, height: h, scale: _):
      var next = app
      next.width = Chrome.max_f(w.to_float, 320.0)
      next.height = Chrome.max_f(h.to_float, 240.0)
      (resize_all_tabs_with_opt(Some(win), next), last_cursor, true, true)
    Display.MouseMove(x: mx, y: my, modifiers: _): browser_handle_mouse_move(
      win,
      app,
      last_cursor,
      mx,
      my
    )
    Display.Scroll(dx: sdx, dy: sdy, modifiers: _): browser_handle_scroll(
      win,
      app,
      last_cursor,
      sdx,
      sdy
    )
    Display.MouseDown(x: mx, y: my, button: btn, modifiers: _):
      var next0 = app
      next0.last_mx = mx
      next0.last_my = my
      next0.caret_tick = 0
      if btn == Display.MouseRight
        next0.dragging_url? = false
        next0.dragging_page_input? = false
        next0.drag_page_hit = None
        next0.select_popup = None
        act = current_tab(next0)
        link_opt = link_hover_at(next0, mx, my)
        next0.context_menu = Some(
          Chrome.open_context_menu(
            mx,
            my,
            not act.view.state.back_stack.empty?,
            not act.view.state.forward_stack.empty?,
            link_opt
          )
        )
        return (next0, last_cursor, true, true)
      end
      if btn == Display.MouseLeft
        if next0.context_menu is Some(cm)
          next0.context_menu = None
          return case Chrome.hit_test_context_menu(cm, next0.width, next0.height, mx, my)
            Some((_, mid)):
              (next_m, cont?) = execute_menu_command(win, net, files, next0, mid, cm.link_href)
              (next_m, last_cursor, cont?, true)
            None: (next0, last_cursor, true, true)
          end
        end
        if next0.select_popup is Some(pop)
          return case Desktop.hit_test_select_popup(pop, next0.width, next0.height, mx, my)
            Some((_, opt_val, _)): (
              commit_page_select(win, next0, pop.node_id, opt_val),
              last_cursor,
              true,
              true
            )
            None:
              var next = next0
              next.select_popup = None
              (next, last_cursor, true, true)
          end
        end
        hit = Chrome.hit_test_chrome(to_chrome_state(next0), mx, my)
        (next, cont?) = handle_chrome_click(win, net, files, next0, hit, mx, my)
        (next, last_cursor, cont?, true)
      else
        (next0, last_cursor, true, false)
      end
    Display.TextInput(text: raw_txt):
      (next0, dirty?) = handle_browser_text_input(win, app, raw_txt)
      var next = next0
      next.caret_tick = 0
      (next, last_cursor, true, dirty?)
    Display.KeyDown(key: k, modifiers: mods, repeat?: _):
      var next0 = app
      next0.caret_tick = 0
      (next, cont?, dirty?) = handle_browser_key_down(win, net, files, next0, k, mods)
      (next, last_cursor, cont?, dirty?)
    Display.MenuTriggered(id: mid):
      var next0 = app
      next0.context_menu = None
      (next, cont?) = execute_menu_command(win, net, files, next0, mid, None)
      (next, last_cursor, cont?, true)
  end
end

fn build_restored_tab(
  net: Network,
  db_opt: Option(Sqlite.Database),
  vw: Float,
  vp_h: Float,
  scale: Layout.TextMetricScale,
  raw_u: Text
) : BrowserTab
  if Storage.synthetic_html_for_about(db_opt, raw_u) is Some((canon_u, html))
    empty_st = (Session.default_tab(vw, vp_h)).state
    pv = build_synthetic_about_view(empty_st, canon_u, html, [], [], vw, vp_h, 100, scale)
    return BrowserTab(view: pv, scroll_y: 0.0, page_editor: None)
  end
  seed = Storage.load_origin_storage(db_opt, Storage.origin_key(raw_u))
  empty_st = (Session.default_tab(vw, vp_h)).state
  case Session.navigate_with_storage(net, empty_st, raw_u, Net.default_config(), seed)
    Ok(pv_raw):
      pv = calibrate_view_zoom(pv_raw, scale, vw, vp_h, 100)
      BrowserTab(view: pv, scroll_y: 0.0, page_editor: None)
    Error(_): make_tab(vw, vp_h, scale, 100)
  end
end

## Runs the interactive desktop browser loop until quit or close.
fn run_browser(display: Display, net: Network, files: Files, sqlite: Sqlite, args: Args) : Int
  init_w = 1280
  init_h = 840
  win_spec = Display.WindowSpec(
    title: "MoBrowse",
    width: init_w,
    height: init_h,
    min_width: 640,
    min_height: 480,
    resizable?: true
  )
  win = case Display.open(display, win_spec)
    Ok(w): w
    Error(_): return 1
  end
  _sm = Display.set_menu(win, browser_menus())
  db_opt = Storage.open_storage(sqlite, "mobrowse-desktop.sqlite")
  scale = Desktop.calibrate_window_metrics(win)
  vp_h0 = Chrome.viewport_h(init_h.to_float, false, false)

  has_start_arg? = case args.list.first
    Some(s): not s.trim.empty?
    None: false
  end
  (init_tabs, init_active) = if has_start_arg?
    ([make_tab(init_w.to_float, vp_h0, scale, 100)], 0)
  else
    (saved_urls, saved_idx) = Storage.load_session_tabs(db_opt)
    if saved_urls.empty?
      ([make_tab(init_w.to_float, vp_h0, scale, 100)], 0)
    else
      var built = []
      for u in saved_urls
        built = built.append(build_restored_tab(net, db_opt, init_w.to_float, vp_h0, scale, u))
      end
      clamped_idx = if saved_idx < 0
        0
      else if saved_idx >= built.size
        built.size - 1
      else
        saved_idx
      end
      (built, clamped_idx)
    end
  end
  init_tab0 = init_tabs.get(init_active) or make_tab(init_w.to_float, vp_h0, scale, 100)
  var app = BrowserApp(
    tabs: init_tabs,
    active_tab: init_active,
    closed_tabs: [],
    width: init_w.to_float,
    height: init_h.to_float,
    focus: Chrome.FocusNone,
    url_editor: Desktop.editor_from_text(init_tab0.view.state.url),
    find_open?: false,
    find_editor: Desktop.editor_new(),
    find_match_index: 0,
    find_match_total: 0,
    find_matches: [],
    devtools_open?: false,
    devtools_tab: Chrome.DevDom,
    devjs_editor: Desktop.editor_new(),
    dev_output: "",
    status_msg: "Ready — #{init_tab0.view.state.url}",
    text_scale: scale,
    image_cache: Desktop.empty_image_cache(),
    loaded_font_urls: Set.empty,
    db: db_opt,
    select_popup: None,
    context_menu: None,
    hover_url: None,
    zoom_pct: 100,
    last_mx: 0.0,
    last_my: 0.0,
    dragging_url?: false,
    dragging_page_input?: false,
    drag_page_hit: None,
    last_click_x: 0.0,
    last_click_y: 0.0,
    click_ticks_ago: 999,
    caret_tick: 0
  )
  for tb in app.tabs
    app = sync_loaded_fonts(win, app, tb.view)
  end
  if args.list.first is Some(start_arg) and not start_arg.trim.empty?
    app = navigate_active_tab(win, net, app, start_arg)
  else
    sync_window_title(win, app)
    persist_session_tabs(app)
  end

  var last_cursor = Display.CursorDefault
  var running? = true
  var dirty? = true

  while running?
    if dirty?
      (cmds, next_cache) = render_browser_frame(win, app)
      app.image_cache = next_cache
      case Display.present(win, cmds)
        Ok(_): Unit
        Error(_):
          Display.close(win)
          return 2
      end
      dirty? = false
    end

    events = case Display.poll_events(win, 16.milliseconds)
      Ok(evs): evs
      Error(Display.DisplayClosed):
        running? = false
        []
      Error(_):
        Display.close(win)
        return 3
    end

    for ev in events
      break if not rt_running_ok(running?)
      (next_app, next_cur, cont?, need_redraw?) = dispatch_browser_event(
        win,
        net,
        files,
        app,
        last_cursor,
        ev
      )
      app = next_app
      last_cursor = next_cur
      running? = cont?
      if need_redraw?
        dirty? = true
      end
    end
    if running?
      app.click_ticks_ago += 1
      if app.focus != Chrome.FocusNone
        prev_v? = ((app.caret_tick / 30) % 2) == 0
        app.caret_tick += 1
        next_v? = ((app.caret_tick / 30) % 2) == 0
        if prev_v? != next_v?
          dirty? = true
        end
      end
    end
  end

  persist_session_tabs(app)
  Display.close(win)
  0
end

fn rt_running_ok(b?: Bool) : Bool
  b?
end

fn main(display: Display, net: Network, files: Files, sqlite: Sqlite, args: Args) : Int
  run_browser(display, net, files, sqlite, args)
end

test "standalone desktop browser navigates, bookmarks/history SQLite, highlights find matches, zoom, and exports PNG"
  assert normalize_url("about:mobrowse") == "about:mobrowse"
  assert normalize_url("example.com/docs") == "https://example.com/docs"
  assert normalize_url("") == "about:mobrowse"

  ctrl = Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  events = [
    Display.KeyDown(key: "d", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "l", modifiers: ctrl, repeat?: false),
    Display.TextInput(text: "about:showcase"),
    Display.KeyDown(key: "Enter", modifiers: Display.no_modifiers(), repeat?: false),
    Display.KeyDown(key: "f", modifiers: ctrl, repeat?: false),
    Display.TextInput(text: "MoBrowse"),
    Display.KeyDown(key: "Enter", modifiers: Display.no_modifiers(), repeat?: false),
    Display.KeyDown(key: "=", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "0", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "b", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "h", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "F12", modifiers: Display.no_modifiers(), repeat?: false),
    Display.Scroll(dx: 0.0, dy: 0.0 - 3.0, modifiers: Display.no_modifiers()),
    Display.KeyDown(key: "t", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "s", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "q", modifiers: ctrl, repeat?: false)
  ]
  disp = Display.fake(events)
  net = Network.fake({})
  files = Files.in_memory({})
  sqlite = Sqlite.in_memory()
  args = Args.of(["about:mobrowse"])
  assert run_browser(disp, net, files, sqlite, args) == 0
  assert files.read_bytes("mobrowse-screenshot.png") is Ok(png_bs)
  assert png_bs.slice(0, 4).to_hex == "89504e47"

  assert sqlite.open("mobrowse-desktop.sqlite") is Ok(db)
  assert db.query("SELECT url FROM bookmarks", []) is Ok(bm_rows)
  assert bm_rows.rows.any?(fn(r) r.first == Some(Sqlite.String("about:mobrowse")) end)
  assert db.query("SELECT url FROM history", []) is Ok(hist_rows)
  assert hist_rows.rows.any?(fn(r) r.first == Some(Sqlite.String("about:showcase")) end)
end

test "desktop browser handles hover links, zoom scale_display_list, and select/textarea interactions"
  nomod = Display.no_modifiers()
  ctrl = Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  form_html = """
    <!doctype html>
    <html>
      <head><title>Form Page</title></head>
      <body style="margin: 0; padding: 12px;">
        <a href="https://example.org/target" style="display: block; margin-bottom: 10px;">Example Target</a>
        <select name="mode" style="display: block; width: 160px; height: 28px; margin-bottom: 10px;">
          <option value="alpha">Alpha</option>
          <option value="beta">Beta</option>
        </select>
        <textarea name="notes" style="display: block; width: 220px; height: 80px;">a</textarea>
      </body>
    </html>
  """
  vp_top = Chrome.viewport_y(false)
  events = [
    Display.MouseMove(x: 40.0, y: vp_top + 20.0, modifiers: nomod),
    Display.MouseDown(x: 40.0, y: vp_top + 54.0, button: Display.MouseLeft, modifiers: nomod),
    Display.KeyDown(key: "ArrowDown", modifiers: nomod, repeat?: false),
    Display.KeyDown(key: "Enter", modifiers: nomod, repeat?: false),
    Display.MouseDown(x: 40.0, y: vp_top + 100.0, button: Display.MouseLeft, modifiers: nomod),
    Display.KeyDown(key: "Enter", modifiers: nomod, repeat?: false),
    Display.TextInput(text: "b"),
    Display.KeyDown(key: "=", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "s", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "q", modifiers: ctrl, repeat?: false)
  ]
  disp = Display.fake(events)
  net = Network.fake_scripted([
    (
      "GET",
      "/form",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: form_html.bytes
          )
        )
      ]
    )
  ])
  files = Files.in_memory({})
  sqlite = Sqlite.in_memory()
  assert run_browser(disp, net, files, sqlite, Args.of(["https://app.test/form"])) == 0
  assert files.read_bytes("mobrowse-screenshot.png") is Ok(png_bs)
  assert png_bs.slice(0, 4).to_hex == "89504e47"

  base_pv = Session.default_tab(800.0, 600.0)
  scaled_dl = scale_display_list(base_pv.display_list, 1.5)
  assert scaled_dl.width == base_pv.display_list.width * 1.5
  assert not Chrome.find_match_rects(None, scaled_dl, "MoBrowse").empty?
end

test "desktop browser v0.9: Ctrl+Shift+T, Ctrl+1..9, save_file_dialog + downloads, context menu, localStorage, session restore, container scroll"
  nomod = Display.no_modifiers()
  ctrl = Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  ctrl_shift = Display.Modifiers(shift?: true, ctrl?: true, alt?: false, meta?: false)
  v09_html = """
    <!doctype html>
    <html>
      <head>
        <title>v0.9 Desktop</title>
        <style>
          body { margin: 0; }
          .sticky { position: sticky; top: 0px; height: 24px; background: #1e293b; color: #fff; }
          .box { overflow: auto; width: 240px; height: 60px; }
          .inner { height: 220px; }
        </style>
      </head>
      <body>
        <div class="sticky">StickyTop</div>
        <a href="https://app.test/next" style="display: block; margin: 6px 0;">Next Page</a>
        <div class="box"><div class="inner">Scroll Content</div></div>
        <div id="ls-state"></div>
        <div style="height: 800px;">Spacer</div>
        <script>
          const prev = localStorage.getItem("visit") || "first";
          localStorage.setItem("visit", "returning");
          document.getElementById("ls-state").textContent = "visit:" + prev;
        </script>
      </body>
    </html>
    """
  next_html = """
    <!doctype html>
    <html><head><title>Next</title></head><body><p id="n-ls"></p>
      <script>document.getElementById("n-ls").textContent = localStorage.getItem("visit") || "empty";</script>
    </body></html>
    """
  vp_top = Chrome.viewport_y(false)
  events1 = [
    Display.KeyDown(key: "t", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "w", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "t", modifiers: ctrl_shift, repeat?: false),
    Display.KeyDown(key: "1", modifiers: ctrl, repeat?: false),
    Display.MenuTriggered(id: "file.save_page"),
    # Right-click over link -> open in new tab? Actually move over box first, scroll, then right-click & close
    Display.MouseMove(x: 40.0, y: vp_top + 60.0, modifiers: nomod),
    Display.Scroll(dx: 0.0, dy: 0.0 - 1.0, modifiers: nomod),
    Display.MouseDown(x: 40.0, y: vp_top + 32.0, button: Display.MouseRight, modifiers: nomod),
    Display.KeyDown(key: "Escape", modifiers: nomod, repeat?: false),
    Display.Scroll(dx: 0.0, dy: 0.0 - 4.0, modifiers: nomod),
    Display.KeyDown(key: "j", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "t", modifiers: ctrl, repeat?: false),
    Display.TextInput(text: "https://app.test/next"),
    Display.KeyDown(key: "Enter", modifiers: nomod, repeat?: false),
    Display.KeyDown(key: "q", modifiers: ctrl, repeat?: false)
  ]
  disp1 = Display.fake_with_dialogs(events1, [Some("saved-v09.html")])
  net = Network.fake_scripted([
    ("GET", "/v09", [Network.Respond(response: Http.reply(200, v09_html))]),
    ("GET", "/next", [Network.Respond(response: Http.reply(200, next_html))])
  ])
  files = Files.in_memory({})
  sqlite = Sqlite.in_memory()
  assert run_browser(disp1, net, files, sqlite, Args.of(["https://app.test/v09"])) == 0
  assert files.read_bytes("saved-v09.html") is Ok(saved_bs)
  assert (saved_bs.decode_utf8 or "").contains?("visit:first")

  # Check downloads & per-origin localStorage persisted to SQLite
  db_opt = Storage.open_storage(sqlite, "mobrowse-desktop.sqlite")
  assert Storage.list_downloads(db_opt).size == 1
  assert Storage.load_origin_storage(db_opt, "https://app.test").get("visit") == Some("returning")
  (restored_urls, _) = Storage.load_session_tabs(db_opt)
  assert restored_urls.contains?("https://app.test/next")

  # Second session with empty args restores previous session tabs and pre-seeds localStorage
  disp2 = Display.fake([
    Display.KeyDown(key: "s", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "q", modifiers: ctrl, repeat?: false)
  ])
  assert run_browser(disp2, net, files, sqlite, Args.of([])) == 0
  assert files.read_bytes("mobrowse-screenshot.png") is Ok(_)
end
