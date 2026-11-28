## Standalone native desktop MoBrowse browser driving `Mobrowse.Session` directly in-process.
module Main
expose BrowserTab(..), BrowserApp(..), normalize_url, run_browser
use Chrome
use Display
use Mobrowse.Desktop
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Session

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
  width: Float
  height: Float
  focus: Chrome.ChromeFocus
  url_editor: Desktop.TextInputEditor
  find_open?: Bool
  find_editor: Desktop.TextInputEditor
  find_match_index: Int
  find_match_total: Int
  devtools_open?: Bool
  devtools_tab: Chrome.DevToolsTab
  devjs_editor: Desktop.TextInputEditor
  dev_output: Text
  status_msg: Text
  text_scale: Layout.TextMetricScale
  image_cache: Desktop.ImageCache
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

fn calibrate_view(pv: Session.PageView, text_scale: Layout.TextMetricScale) : Session.PageView
  Session.render_with_doc_metrics(pv.state, pv.doc, text_scale)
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

fn current_tab(app: BrowserApp) : BrowserTab
  app.tabs.get(app.active_tab) or
    BrowserTab(view: Session.default_tab(app.width, 600.0), scroll_y: 0.0, page_editor: None)
end

fn update_find_counts(app: BrowserApp, tab: BrowserTab) : BrowserApp
  var out = app
  if out.find_open?
    out.find_match_total = Chrome.count_find_matches(tab.view.doc, out.find_editor.text)
    out.find_match_index = if out.find_match_total > 0: 1 else: 0
  end
  out
end

fn replace_current_tab(app: BrowserApp, tab: BrowserTab) : BrowserApp
  var out = app
  if out.tabs.set(app.active_tab, tab) is Some(updated)
    out.tabs = updated
  end
  update_find_counts(out, tab)
end

fn current_vp_h(app: BrowserApp) : Float
  Chrome.viewport_h(app.height, app.find_open?, app.devtools_open?)
end

fn clamp_tab_scroll(sy: Float, pv: Session.PageView, vp_h: Float) : Float
  max_s = Chrome.max_f(pv.layout.content_height - vp_h, 0.0)
  Chrome.min_f(Chrome.max_f(sy, 0.0), max_s)
end

fn make_tab(vw: Float, vh: Float, text_scale: Layout.TextMetricScale) : BrowserTab
  pv0 = Session.default_tab(vw, vh)
  BrowserTab(view: calibrate_view(pv0, text_scale), scroll_y: 0.0, page_editor: None)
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
    status_msg: app.status_msg
  )
end

fn resize_all_tabs(app: BrowserApp) : BrowserApp
  var out = app
  vp_h = current_vp_h(app)
  var next_tabs = []
  for tb in app.tabs
    var st = tb.view.state
    st.viewport_w = app.width
    st.viewport_h = vp_h
    pv = calibrate_view(
      Session.render_with_doc_metrics(st, tb.view.doc, app.text_scale),
      app.text_scale
    )
    next_tabs = next_tabs.append(
      BrowserTab(view: pv, scroll_y: clamp_tab_scroll(tb.scroll_y, pv, vp_h), page_editor: None)
    )
  end
  out.tabs = next_tabs
  out
end

fn navigate_active_tab(win: Display.Window, net: Network, app: BrowserApp, raw_url: Text) : BrowserApp
  target = normalize_url(raw_url)
  cur = current_tab(app)
  case Session.navigate(net, cur.view.state, target)
    Ok(pv_raw):
      pv = calibrate_view(pv_raw, app.text_scale)
      vp_h = current_vp_h(app)
      sy = case url_fragment(pv.state.url)
        Some(frag): clamp_tab_scroll(Session.find_anchor_y(pv, frag) or 0.0, pv, vp_h)
        None: 0.0
      end
      upd_tab = BrowserTab(view: pv, scroll_y: sy, page_editor: None)
      var next = replace_current_tab(app, upd_tab)
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.focus = Chrome.FocusNone
      next.status_msg = "HTTP #{pv.state.status} — #{pv.state.url}"
      sync_window_title(win, next)
      next
    Error(err):
      var next = app
      next.url_editor = Desktop.editor_from_text(target)
      next.status_msg = "Navigation failed: #{err}"
      next
  end
end

fn switch_active_tab(win: Display.Window, app: BrowserApp, idx: Int) : BrowserApp
  return app if idx < 0 or idx >= app.tabs.size
  var next = app
  next.active_tab = idx
  next.focus = Chrome.FocusNone
  act = current_tab(next)
  next.url_editor = Desktop.editor_from_text(act.view.state.url)
  next = update_find_counts(next, act)
  next.status_msg = act.view.state.url
  sync_window_title(win, next)
  next
end

fn open_new_tab(win: Display.Window, app: BrowserApp) : BrowserApp
  vp_h = current_vp_h(app)
  nt = make_tab(app.width, vp_h, app.text_scale)
  var next = app
  next.tabs = next.tabs.append(nt)
  next.active_tab = next.tabs.size - 1
  next.url_editor = Desktop.editor_select_all(Desktop.editor_from_text(nt.view.state.url))
  next.focus = Chrome.FocusUrl
  next.status_msg = "New tab"
  sync_window_title(win, next)
  next
end

fn close_tab_at(win: Display.Window, app: BrowserApp, idx: Int) : (BrowserApp, Bool)
  if app.tabs.size <= 1
    return (app, true)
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
  next.tabs = kept
  if next.active_tab >= next.tabs.size
    next.active_tab = next.tabs.size - 1
  else if idx < next.active_tab
    next.active_tab -= 1
  end
  (switch_active_tab(win, next, next.active_tab), false)
end

fn run_history_back(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  case Session.back(net, cur.view.state)
    Ok(pv_raw):
      pv = calibrate_view(pv_raw, app.text_scale)
      var next = replace_current_tab(app, BrowserTab(view: pv, scroll_y: 0.0, page_editor: None))
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.focus = Chrome.FocusNone
      next.status_msg = "Back -> #{pv.state.url}"
      sync_window_title(win, next)
      next
    Error(err):
      var next = app
      next.status_msg = "Back unavailable: #{err}"
      next
  end
end

fn run_history_forward(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  case Session.forward(net, cur.view.state)
    Ok(pv_raw):
      pv = calibrate_view(pv_raw, app.text_scale)
      var next = replace_current_tab(app, BrowserTab(view: pv, scroll_y: 0.0, page_editor: None))
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.focus = Chrome.FocusNone
      next.status_msg = "Forward -> #{pv.state.url}"
      sync_window_title(win, next)
      next
    Error(err):
      var next = app
      next.status_msg = "Forward unavailable: #{err}"
      next
  end
end

fn run_reload(win: Display.Window, net: Network, app: BrowserApp) : BrowserApp
  cur = current_tab(app)
  case Session.reload(net, cur.view.state)
    Ok(pv_raw):
      pv = calibrate_view(pv_raw, app.text_scale)
      vp_h = current_vp_h(app)
      sy = clamp_tab_scroll(cur.scroll_y, pv, vp_h)
      var next = replace_current_tab(app, BrowserTab(view: pv, scroll_y: sy, page_editor: None))
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.focus = Chrome.FocusNone
      next.status_msg = "Reloaded #{pv.state.url}"
      sync_window_title(win, next)
      next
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
  case Session.eval_js_with_nav(net, cur.view, code, Net.default_config())
    Ok((pv_raw, jres)):
      pv = calibrate_view(pv_raw, app.text_scale)
      vp_h = current_vp_h(app)
      var next = replace_current_tab(
        app,
        BrowserTab(view: pv, scroll_y: clamp_tab_scroll(cur.scroll_y, pv, vp_h), page_editor: None)
      )
      next.url_editor = Desktop.editor_from_text(pv.state.url)
      next.dev_output = case jres.error
        Some(err): "Error: #{err}"
        None: js_val_to_text(jres.value)
      end
      next.status_msg = "Evaluated JS"
      sync_window_title(win, next)
      next
    Error(err):
      var next = app
      next.dev_output = "Error: #{err}"
      next.status_msg = "JS error: #{err}"
      next
  end
end

fn step_find_match(app: BrowserApp, forward?: Bool) : BrowserApp
  return app if app.find_match_total <= 0
  var next = app
  next.find_match_index = if forward?
    if app.find_match_index >= app.find_match_total: 1 else: app.find_match_index + 1
  else if app.find_match_index <= 1
    app.find_match_total
  else
    app.find_match_index - 1
  end
  next
end

fn render_browser_frame(app: BrowserApp) : (List(Display.DrawCmd), Desktop.ImageCache)
  act = current_tab(app)
  vp_y = Chrome.viewport_y(app.find_open?)
  vp_h = current_vp_h(app)
  (focus_nid, page_ed) = case app.focus
    Chrome.FocusPage(node_id: nid): (Some(nid), act.page_editor)
    Chrome.FocusNone | Chrome.FocusUrl | Chrome.FocusFind | Chrome.FocusDevJs: (None, None)
  end
  (page_cmds, upd_cache) = Desktop.paint_to_display_cmds(
    act.view.display_list,
    0.0,
    vp_y,
    act.scroll_y,
    app.width,
    vp_h,
    app.image_cache,
    focus_nid,
    page_ed
  )
  snap_txt = if app.devtools_open? and app.devtools_tab == Chrome.DevDom
    Session.format_agent_snapshot(Session.agent_snapshot(act.view))
  else
    ""
  end
  chrome_cmds = Chrome.render_chrome(to_chrome_state(app), act.view, snap_txt)
  base_cmds = [Display.Clear(color: Display.hex(0xFFFFFF))].concat(page_cmds).concat(chrome_cmds)
  (base_cmds, upd_cache)
end

fn export_png_screenshot(win: Display.Window, files: Files, app: BrowserApp) : BrowserApp
  (cmds_now, c_now) = render_browser_frame(app)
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
      .HitForward | Chrome.HitReload | Chrome.HitGo | Chrome.HitFindToggle | Chrome
      .HitDevToolsToggle | Chrome.HitSavePng | Chrome.HitFindPrev | Chrome.HitFindNext | Chrome
      .HitFindClose | Chrome.HitDevTab(tab: _) | Chrome.HitDevJsRun: Display.CursorPointer
  end
end

fn handle_page_click(win: Display.Window, net: Network, app: BrowserApp, vx: Float, vy: Float) : BrowserApp
  cur = current_tab(app)
  doc_y = vy + cur.scroll_y
  case Desktop.hit_test(cur.view.display_list, vx, vy, cur.scroll_y)
    None:
      var next = app
      next.focus = Chrome.FocusNone
      next
    Some(hr):
      if hr.kind is Paint.HitInput(name: _, input_type: _, value: iv, placeholder: _)
        cur_v = cur.view.state.form_values.get("#{hr.node_id}") or iv
        ed = Desktop.editor_from_text(cur_v)
        var next = replace_current_tab(
          app,
          BrowserTab(view: cur.view, scroll_y: cur.scroll_y, page_editor: Some(ed))
        )
        next.focus = Chrome.FocusPage(node_id: hr.node_id)
        next
      else
        var next = app
        next.focus = Chrome.FocusNone
        case Session.click_at(net, cur.view, vx, doc_y)
          Ok((pv_raw, msg)):
            pv = calibrate_view(pv_raw, app.text_scale)
            vp_h = current_vp_h(app)
            next_sy = if pv.state.url != cur.view.state.url
              0.0
            else
              clamp_tab_scroll(cur.scroll_y, pv, vp_h)
            end
            next = replace_current_tab(
              next,
              BrowserTab(view: pv, scroll_y: next_sy, page_editor: None)
            )
            next.url_editor = Desktop.editor_from_text(pv.state.url)
            next.status_msg = "Clicked (#{msg}) — #{pv.state.url}"
            sync_window_title(win, next)
          Error(err): next.status_msg = "Click failed: #{err}"
        end
        next
      end
  end
end

fn handle_chrome_click(
  win: Display.Window,
  net: Network,
  files: Files,
  app: BrowserApp,
  hit: Chrome.ChromeHit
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
      var next = app
      next.focus = Chrome.FocusUrl
      next.url_editor = Desktop.editor_select_all(app.url_editor)
      (next, true)
    Chrome.HitGo: (navigate_active_tab(win, net, app, app.url_editor.text), true)
    Chrome.HitFindToggle:
      var next = app
      next.find_open? = not app.find_open?
      if next.find_open?
        next.focus = Chrome.FocusFind
        next = update_find_counts(next, current_tab(next))
      else
        next.focus = Chrome.FocusNone
      end
      (resize_all_tabs(next), true)
    Chrome.HitDevToolsToggle:
      var next = app
      next.devtools_open? = not app.devtools_open?
      (resize_all_tabs(next), true)
    Chrome.HitSavePng: (export_png_screenshot(win, files, app), true)
    Chrome.HitFindInput:
      var next = app
      next.focus = Chrome.FocusFind
      (next, true)
    Chrome.HitFindPrev: (step_find_match(app, false), true)
    Chrome.HitFindNext: (step_find_match(app, true), true)
    Chrome.HitFindClose:
      var next = app
      next.find_open? = false
      next.focus = Chrome.FocusNone
      (resize_all_tabs(next), true)
    Chrome.HitDevTab(tab: dtab):
      var next = app
      next.devtools_tab = dtab
      if dtab == Chrome.DevConsole
        next.focus = Chrome.FocusDevJs
      end
      (next, true)
    Chrome.HitDevJsInput:
      var next = app
      next.focus = Chrome.FocusDevJs
      (next, true)
    Chrome.HitDevJsRun: (run_devtools_eval(win, net, app), true)
    Chrome.HitChromeEmpty:
      var next = app
      next.focus = Chrome.FocusNone
      (next, true)
    Chrome.HitViewport(x: vx, y: vy): (handle_page_click(win, net, app, vx, vy), true)
  end
end

fn handle_browser_text_input(app: BrowserApp, raw_txt: Text) : (BrowserApp, Bool)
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
      next = update_find_counts(next, current_tab(next))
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
          (next_ed, out) = Desktop.editor_handle_text_input(ped, raw_txt)
          return (app, false) if out != Desktop.EditorChanged
          pv = calibrate_view(Session.set_input_value(cur.view, fnid, next_ed.text), app.text_scale)
          (
            replace_current_tab(
              app,
              BrowserTab(view: pv, scroll_y: cur.scroll_y, page_editor: Some(next_ed))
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
          resize_all_tabs(upd)
        Desktop.EditorSubmitted: step_find_match(app, true)
        Desktop.EditorChanged | Desktop.EditorUnchanged:
          var upd = app
          upd.find_editor = next_ed
          update_find_counts(upd, current_tab(upd))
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
      case cur.page_editor
        Some(ped):
          (next_ed, out) = Desktop.editor_handle_key(win, ped, k, mods)
          case out
            Desktop.EditorChanged:
              pv = calibrate_view(
                Session.set_input_value(cur.view, fnid, next_ed.text),
                app.text_scale
              )
              (
                replace_current_tab(
                  app,
                  BrowserTab(view: pv, scroll_y: cur.scroll_y, page_editor: Some(next_ed))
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
                  pv = calibrate_view(pv_raw, app.text_scale)
                  var upd = replace_current_tab(
                    app,
                    BrowserTab(view: pv, scroll_y: 0.0, page_editor: None)
                  )
                  upd.focus = Chrome.FocusNone
                  upd.url_editor = Desktop.editor_from_text(pv.state.url)
                  sync_window_title(win, upd)
                  (upd, true)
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
        nsy = clamp_tab_scroll(cur.scroll_y + step, cur.view, vp_h)
        if nsy != cur.scroll_y
          return (
            replace_current_tab(
              app,
              BrowserTab(view: cur.view, scroll_y: nsy, page_editor: cur.page_editor)
            ),
            true
          )
        end
      end
      (app, false)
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
  short? = mods.ctrl? or mods.meta?
  low = k.ascii_lowercase
  if short? and low == "l"
    var next = app
    next.focus = Chrome.FocusUrl
    next.url_editor = Desktop.editor_select_all(app.url_editor)
    return (next, true, true)
  else if short? and low == "t"
    return (open_new_tab(win, app), true, true)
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
    next = update_find_counts(next, current_tab(next))
    return (resize_all_tabs(next), true, true)
  else if k == "F12" or (short? and mods.shift? and low == "i")
    var next = app
    next.devtools_open? = not app.devtools_open?
    return (resize_all_tabs(next), true, true)
  else if short? and low == "s"
    return (export_png_screenshot(win, files, app), true, true)
  else if short? and low == "q"
    return (app, false, false)
  end
  (next, changed?) = handle_focused_key(win, net, app, k, mods)
  (next, true, changed?)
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
    Display.FocusChanged(focused?: _) | Display.MouseUp(x: _, y: _, button: _, modifiers: _) | Display
      .KeyUp(key: _, modifiers: _) | Display.FileDropped(path: _): (app, last_cursor, true, false)
    Display.Resized(width: w, height: h, scale: _):
      var next = app
      next.width = Chrome.max_f(w.to_float, 320.0)
      next.height = Chrome.max_f(h.to_float, 240.0)
      (resize_all_tabs(next), last_cursor, true, true)
    Display.MouseMove(x: mx, y: my, modifiers: _):
      next_cur = hover_cursor_for(app, mx, my)
      if next_cur != last_cursor
        _sc = Display.set_cursor(win, next_cur)
      end
      (app, next_cur, true, false)
    Display.Scroll(dx: _, dy: dy, modifiers: _):
      cur = current_tab(app)
      nsy = clamp_tab_scroll(cur.scroll_y - dy * 40.0, cur.view, current_vp_h(app))
      if nsy != cur.scroll_y
        (
          replace_current_tab(
            app,
            BrowserTab(view: cur.view, scroll_y: nsy, page_editor: cur.page_editor)
          ),
          last_cursor,
          true,
          true
        )
      else
        (app, last_cursor, true, false)
      end
    Display.MouseDown(x: mx, y: my, button: btn, modifiers: _):
      if btn == Display.MouseLeft
        hit = Chrome.hit_test_chrome(to_chrome_state(app), mx, my)
        (next, cont?) = handle_chrome_click(win, net, files, app, hit)
        (next, last_cursor, cont?, true)
      else
        (app, last_cursor, true, false)
      end
    Display.TextInput(text: raw_txt):
      (next, dirty?) = handle_browser_text_input(app, raw_txt)
      (next, last_cursor, true, dirty?)
    Display.KeyDown(key: k, modifiers: mods, repeat?: _):
      (next, cont?, dirty?) = handle_browser_key_down(win, net, files, app, k, mods)
      (next, last_cursor, cont?, dirty?)
  end
end

## Runs the interactive desktop browser loop until quit or close.
fn run_browser(display: Display, net: Network, files: Files, args: Args) : Int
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
  scale = Desktop.calibrate_window_metrics(win)
  vp_h0 = Chrome.viewport_h(init_h.to_float, false, false)
  first_tab = make_tab(init_w.to_float, vp_h0, scale)
  var app = BrowserApp(
    tabs: [first_tab],
    active_tab: 0,
    width: init_w.to_float,
    height: init_h.to_float,
    focus: Chrome.FocusNone,
    url_editor: Desktop.editor_from_text(first_tab.view.state.url),
    find_open?: false,
    find_editor: Desktop.editor_new(),
    find_match_index: 0,
    find_match_total: 0,
    devtools_open?: false,
    devtools_tab: Chrome.DevDom,
    devjs_editor: Desktop.editor_new(),
    dev_output: "",
    status_msg: "Ready — about:mobrowse",
    text_scale: scale,
    image_cache: Desktop.empty_image_cache()
  )
  if args.list.first is Some(start_arg) and not start_arg.trim.empty?
    app = navigate_active_tab(win, net, app, start_arg)
  else
    sync_window_title(win, app)
  end

  var last_cursor = Display.CursorDefault
  var running? = true
  var dirty? = true

  while running?
    if dirty?
      (cmds, next_cache) = render_browser_frame(app)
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
      break if not running?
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
  end

  Display.close(win)
  0
end

fn main(display: Display, net: Network, files: Files, args: Args) : Int
  run_browser(display, net, files, args)
end

test "standalone desktop browser navigates, manages tabs/find/devtools, and exports PNG"
  assert normalize_url("about:mobrowse") == "about:mobrowse"
  assert normalize_url("example.com/docs") == "https://example.com/docs"
  assert normalize_url("") == "about:mobrowse"

  ctrl = Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  events = [
    Display.KeyDown(key: "l", modifiers: ctrl, repeat?: false),
    Display.TextInput(text: "about:showcase"),
    Display.KeyDown(key: "Enter", modifiers: Display.no_modifiers(), repeat?: false),
    Display.KeyDown(key: "f", modifiers: ctrl, repeat?: false),
    Display.TextInput(text: "MoBrowse"),
    Display.KeyDown(key: "F12", modifiers: Display.no_modifiers(), repeat?: false),
    Display.Scroll(dx: 0.0, dy: 0.0 - 3.0, modifiers: Display.no_modifiers()),
    Display.KeyDown(key: "t", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "s", modifiers: ctrl, repeat?: false),
    Display.KeyDown(key: "q", modifiers: ctrl, repeat?: false)
  ]
  disp = Display.fake(events)
  net = Network.fake({})
  files = Files.in_memory({})
  args = Args.of(["about:mobrowse"])
  assert run_browser(disp, net, files, args) == 0
  assert files.read_bytes("mobrowse-screenshot.png") is Ok(png_bs)
  assert png_bs.slice(0, 4).to_hex == "89504e47"
end
