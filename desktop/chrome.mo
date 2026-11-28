## Browser chrome rendering, hit-testing, and find/DevTools helpers for `MoBrowse` desktop.
module Chrome
expose tab_bar_h,
toolbar_h,
find_bar_h,
status_bar_h,
devtools_h,
ChromeFocus(..),
DevToolsTab(..),
ChromeTabInfo(..),
ChromeState(..),
ChromeHit(..),
toolbar_y,
find_bar_y,
viewport_y,
viewport_h,
devtools_y,
status_bar_y,
url_bar_bounds,
url_editor_click_index,
max_f,
min_f,
FindMatchRect(..),
ContextMenuItem(..),
ContextMenuState(..),
open_context_menu,
render_context_menu,
hit_test_context_menu,
count_find_matches,
find_match_rects,
render_find_highlights,
render_chrome,
render_chrome_ex,
hit_test_chrome
use Display
use Mobrowse.Desktop
use Mobrowse.Dom
use Mobrowse.Paint
use Mobrowse.Session

tab_bar_h = 36.to_float
toolbar_h = 44.to_float
find_bar_h = 36.to_float
status_bar_h = 26.to_float
devtools_h = 220.to_float

## Identifies which browser chrome or page text input currently holds focus.
enum ChromeFocus
  FocusNone
  FocusUrl
  FocusFind
  FocusDevJs
  FocusPage(node_id: Int)
end

## Active tab inside the bottom DevTools drawer.
enum DevToolsTab
  DevDom
  DevConsole
  DevNetwork
end

## Lightweight metadata per open browser tab rendered in the top tab strip.
struct ChromeTabInfo
  title: Text
  url: Text
  loading?: Bool
end

## Snapshot of browser chrome UI state passed to `render_chrome` and `hit_test_chrome`.
struct ChromeState
  width: Float
  height: Float
  tabs: List(ChromeTabInfo)
  active_tab: Int
  can_back?: Bool
  can_forward?: Bool
  focus: ChromeFocus
  url_editor: Desktop.TextInputEditor
  find_open?: Bool
  find_editor: Desktop.TextInputEditor
  find_match_index: Int
  find_match_total: Int
  devtools_open?: Bool
  devtools_tab: DevToolsTab
  devjs_editor: Desktop.TextInputEditor
  dev_output: Text
  status_msg: Text
  bookmarked?: Bool
  zoom_pct: Int
end

## Semantic target hit by a pointer click in the browser window.
enum ChromeHit
  HitTab(index: Int)
  HitTabClose(index: Int)
  HitNewTab
  HitBack
  HitForward
  HitReload
  HitUrlBar
  HitBookmarkToggle
  HitGo
  HitFindToggle
  HitDevToolsToggle
  HitSavePng
  HitFindInput
  HitFindPrev
  HitFindNext
  HitFindClose
  HitDevTab(tab: DevToolsTab)
  HitDevJsInput
  HitDevJsRun
  HitViewport(x: Float, y: Float)
  HitChromeEmpty
end

## Returns the larger of `a` and `b`.
fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

## Returns the smaller of `a` and `b`.
fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn clamp_chars_fit(s: Text, max_px: Float, font_sz: Float) : Text
  return "" if max_px <= 8.0 or s.empty?
  approx_chars = case ((max_px - 6.0) / (font_sz * 0.54)).round.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
  return "" if approx_chars <= 0
  return s if s.char_count <= approx_chars
  take = if approx_chars > 2: approx_chars - 1 else: approx_chars
  bs = s.bytes
  var cut = if take < bs.size: take else: bs.size
  while cut > 0
    b = (bs.get(cut) or 0).to_int
    break if b < 128 or b >= 192
    cut -= 1
  end
  pre = bs.slice(0, cut).decode_utf8 or ""
  "#{pre}…"
end

fn point_in?(px: Float, py: Float, x: Float, y: Float, w: Float, h: Float) : Bool
  px >= x and px <= x + w and py >= y and py <= y + h
end

## Top y coordinate of the navigation toolbar.
fn toolbar_y() : Float
  tab_bar_h
end

## Top y coordinate of the find bar (directly below the toolbar when visible).
fn find_bar_y() : Float
  tab_bar_h + toolbar_h
end

## Top y coordinate of the HTML page viewport.
fn viewport_y(find_open?: Bool) : Float
  if find_open?: tab_bar_h + toolbar_h + find_bar_h else: tab_bar_h + toolbar_h
end

## Height reserved for the HTML page viewport given current window height and drawers.
fn viewport_h(win_h: Float, find_open?: Bool, devtools_open?: Bool) : Float
  top = viewport_y(find_open?)
  bottom = status_bar_h + (if devtools_open?: devtools_h else: 0.0)
  max_f(win_h - top - bottom, 120.0)
end

## Top y coordinate of the DevTools drawer (or status bar top if closed).
fn devtools_y(win_h: Float, find_open?: Bool, devtools_open?: Bool) : Float
  viewport_y(find_open?) + viewport_h(win_h, find_open?, devtools_open?)
end

## Top y coordinate of the bottom status bar.
fn status_bar_y(win_h: Float, find_open?: Bool, devtools_open?: Bool) : Float
  devtools_y(win_h, find_open?, devtools_open?) + (if devtools_open?: devtools_h else: 0.0)
end

fn tab_layout_slot(win_w: Float, count: Int) : Float
  n = if count < 1: 1 else: count
  avail = max_f(win_w - 56.0, 120.0)
  min_f(200.0, max_f(88.0, (avail - (n.to_float - 1.0) * 4.0) / n.to_float))
end

fn url_bar_bounds(win_w: Float) : (Float, Float, Float, Float)
  x = 120.0
  right_reserved = 224.0
  w = max_f(win_w - x - right_reserved, 120.0)
  (x, toolbar_y() + 7.0, w, 30.0)
end

## Maps window X coordinate `mx` to a character caret index inside the toolbar URL editor.
fn url_editor_click_index(
  win_opt: Option(Display.Window),
  ed: Desktop.TextInputEditor,
  win_w: Float,
  mx: Float
) : Int
  (ux, _, uw, uh) = url_bar_bounds(win_w)
  (sx, _) = Desktop.editor_scroll_offsets(
    win_opt,
    ed.text,
    ed.cursor,
    13.0,
    true,
    false,
    max_f(uw - 16.0, 12.0),
    uh
  )
  lx = mx - (ux + 10.0) + sx
  Desktop.editor_index_from_point(win_opt, ed.text, lx, 0.0, 13.0, true, false)
end

## One item in the browser right-click context menu.
struct ContextMenuItem
  id: Text
  label: Text
  enabled?: Bool
  separator?: Bool
end

## Right-click context menu popup state.
struct ContextMenuState
  x: Float
  y: Float
  items: List(ContextMenuItem)
  link_href: Option(Text)
  hover_index: Option(Int)
end

## Constructs the right-click context menu for viewport coordinates `(x, y)` and optional hovered link.
fn open_context_menu(
  x: Float,
  y: Float,
  can_back?: Bool,
  can_forward?: Bool,
  link_href: Option(Text)
) : ContextMenuState
  var items = [
    ContextMenuItem(id: "back", label: "Back", enabled?: can_back?, separator?: false),
    ContextMenuItem(id: "forward", label: "Forward", enabled?: can_forward?, separator?: false),
    ContextMenuItem(id: "reload", label: "Reload", enabled?: true, separator?: false),
    ContextMenuItem(id: "", label: "", enabled?: false, separator?: true)
  ]
  if link_href is Some(_)
    items = items.append(
      ContextMenuItem(
        id: "open_link_tab",
        label: "Open Link in New Tab",
        enabled?: true,
        separator?: false
      )
    ).append(
      ContextMenuItem(
        id: "copy_link",
        label: "Copy Link Address",
        enabled?: true,
        separator?: false
      )
    ).append(
      ContextMenuItem(
        id: "download_link",
        label: "Download Link As...",
        enabled?: true,
        separator?: false
      )
    ).append(ContextMenuItem(id: "", label: "", enabled?: false, separator?: true))
  end
  items = items.append(
    ContextMenuItem(id: "save_page", label: "Save Page As...", enabled?: true, separator?: false)
  ).append(
    ContextMenuItem(id: "inspect", label: "Inspect in DevTools", enabled?: true, separator?: false)
  )
  ContextMenuState(x: x, y: y, items: items, link_href: link_href, hover_index: None)
end

fn context_menu_bounds(menu: ContextMenuState, vw: Float, vh: Float) : (Float, Float, Float, Float)
  mw = 204.0
  var mh = 12.0
  for it in menu.items
    mh += if it.separator?: 9.0 else: 26.0
  end
  rx = max_f(4.0, min_f(menu.x, max_f(vw - mw - 4.0, 4.0)))
  ry = max_f(4.0, min_f(menu.y, max_f(vh - mh - 4.0, 4.0)))
  (rx, ry, mw, mh)
end

## Renders the floating right-click context menu clamped within window bounds `(vw, vh)`.
fn render_context_menu(menu: ContextMenuState, vw: Float, vh: Float) : List(Display.DrawCmd)
  (rx, ry, mw, mh) = context_menu_bounds(menu, vw, vh)
  var cmds = [
    Display.FillRect(
      x: rx + 2.0,
      y: ry + 3.0,
      w: mw,
      h: mh,
      color: Display.rgba(15, 23, 42, 42),
      radius: 8.0
    ),
    Display.FillRect(x: rx, y: ry, w: mw, h: mh, color: Display.hex(0xFFFFFF), radius: 8.0),
    Display.StrokeRect(
      x: rx,
      y: ry,
      w: mw,
      h: mh,
      color: Display.hex(0xCBD5E1),
      line_width: 1.0,
      radius: 8.0
    )
  ]
  var cy = ry + 6.0
  var idx = 0
  for it in menu.items
    if it.separator?
      cmds = cmds.append(
        Display.DrawLine(
          x1: rx + 8.0,
          y1: cy + 4.0,
          x2: rx + mw - 8.0,
          y2: cy + 4.0,
          color: Display.hex(0xE2E8F0),
          line_width: 1.0
        )
      )
      cy += 9.0
    else
      if it.enabled? and menu.hover_index == Some(idx)
        cmds = cmds.append(
          Display.FillRect(
            x: rx + 4.0,
            y: cy + 1.0,
            w: mw - 8.0,
            h: 24.0,
            color: Display.hex(0xE0F2FE),
            radius: 4.0
          )
        )
      end
      fg = if it.enabled?: Display.hex(0x0F172A) else: Display.hex(0x94A3B8)
      cmds = cmds.append(
        Display.DrawText(
          x: rx + 12.0,
          y: cy + 6.0,
          text: it.label,
          color: fg,
          font_size: 12.5,
          bold?: false,
          italic?: false,
          monospace?: false,
          underline?: false
        )
      )
      cy += 26.0
    end
    idx += 1
  end
  cmds
end

## Returns `(item_index, item_id)` when `(mx, my)` hits an enabled item inside `menu`.
fn hit_test_context_menu(menu: ContextMenuState, vw: Float, vh: Float, mx: Float, my: Float) : Option(
  (Int, Text)
)
  (rx, ry, mw, mh) = context_menu_bounds(menu, vw, vh)
  return None if not point_in?(mx, my, rx, ry, mw, mh)
  var cy = ry + 6.0
  var idx = 0
  for it in menu.items
    if it.separator?
      cy += 9.0
    else
      if my >= cy and my < cy + 26.0
        return if it.enabled? and not it.id.empty?: Some((idx, it.id)) else: None
      end
      cy += 26.0
    end
    idx += 1
  end
  None
end

## Document-space rectangle covering a single Find-in-Page text match.
struct FindMatchRect
  x: Float
  y: Float
  w: Float
  h: Float
end

fn measure_find_segment(
  win_opt: Option(Display.Window),
  txt: Text,
  font_size: Float,
  bold?: Bool,
  italic?: Bool,
  monospace?: Bool
) : Float
  return 0.0 if txt.empty?
  case win_opt
    Some(win): (Display.measure_text(win, txt, font_size, bold?, italic?, monospace?)).width
    None: txt.char_count.to_float * (if monospace?: font_size * 0.60 else: font_size * 0.54)
  end
end

fn find_match_offsets(hay_low: Text, needle_low: Text) : List(Int)
  return [] if needle_low.empty? or hay_low.empty?
  nlen = needle_low.byte_count
  hlen = hay_low.byte_count
  return [] if nlen > hlen
  hbs = hay_low.bytes
  nbs = needle_low.bytes
  var offsets = []
  var i = 0
  while i <= hlen - nlen
    var j = 0
    var match? = true
    while j < nlen
      if hbs.get(i + j) != nbs.get(j)
        match? = false
        break
      end
      j += 1
    end
    if match?
      offsets = offsets.append(i)
      i += nlen
    else
      i += 1
    end
  end
  offsets
end

fn count_substr(hay_low: Text, needle_low: Text) : Int
  find_match_offsets(hay_low, needle_low).size
end

## Counts case-insensitive occurrences of `query` in rendered text nodes of `doc`.
fn count_find_matches(doc: Dom.Document, query: Text) : Int
  q_low = query.trim.ascii_lowercase
  return 0 if q_low.empty?
  var total = 0
  for node in doc.nodes
    case node.kind
      Dom.NodeText(text: t): total += count_substr(t.ascii_lowercase, q_low)
      Dom.NodeDocument | Dom.NodeElement(tag: _, attrs: _) | Dom.NodeComment(text: _): Unit
    end
  end
  total
end

## Finds painted document-space bounding boxes for case-insensitive matches of `query` in `dl`.
fn find_match_rects(win_opt: Option(Display.Window), dl: Paint.DisplayList, query: Text) : List(
  FindMatchRect
)
  q_low = query.trim.ascii_lowercase
  return [] if q_low.empty?
  nlen = q_low.byte_count
  var out = []
  for cmd in dl.commands
    case cmd
      Paint.DrawText(
        x: tx,
        y: ty,
        text: t,
        color: _,
        font_size: fs,
        bold?: b?,
        italic?: it?,
        monospace?: mo?,
        underline?: _
      ) | Paint.DrawTextFont(
        x: tx,
        y: ty,
        text: t,
        font_family: _,
        color: _,
        font_size: fs,
        bold?: b?,
        italic?: it?,
        monospace?: mo?,
        underline?: _
      ):
        offsets = find_match_offsets(t.ascii_lowercase, q_low)
        if not offsets.empty?
          tbs = t.bytes
          for pos in offsets
            pre = tbs.slice(0, pos).decode_utf8 or ""
            seg = tbs.slice(pos, pos + nlen).decode_utf8 or q_low
            pre_w = measure_find_segment(win_opt, pre, fs, b?, it?, mo?)
            seg_w = measure_find_segment(win_opt, seg, fs, b?, it?, mo?)
            out = out.append(
              FindMatchRect(x: tx + pre_w, y: ty - 1.0, w: max_f(seg_w, 6.0), h: fs * 1.3)
            )
          end
        end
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
        .DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _): Unit
    end
  end
  out
end

## Renders viewport-clipped Find-in-Page highlight overlays (amber for active match, yellow for others).
fn render_find_highlights(
  matches: List(FindMatchRect),
  active_index: Int,
  vp_y: Float,
  scroll_y: Float,
  clip_w: Float,
  clip_h: Float
) : List(Display.DrawCmd)
  return [] if matches.empty?
  var cmds = [
    Display.PushClip(x: 0.0, y: vp_y, w: max_f(clip_w, 0.0), h: max_f(clip_h, 0.0), radius: 0.0)
  ]
  var idx = 0
  for m in matches
    sy = m.y + vp_y - scroll_y
    if sy + m.h >= vp_y and sy <= vp_y + clip_h
      if idx + 1 == active_index
        cmds = cmds.append(
          Display.FillRect(
            x: m.x,
            y: sy,
            w: m.w,
            h: m.h,
            color: Display.rgba(249, 115, 22, 145),
            radius: 2.0
          )
        ).append(
          Display.StrokeRect(
            x: m.x,
            y: sy,
            w: m.w,
            h: m.h,
            color: Display.hex(0xEA580C),
            line_width: 1.0,
            radius: 2.0
          )
        )
      else
        cmds = cmds.append(
          Display.FillRect(
            x: m.x,
            y: sy,
            w: m.w,
            h: m.h,
            color: Display.rgba(250, 204, 21, 120),
            radius: 2.0
          )
        )
      end
    end
    idx += 1
  end
  cmds.append(Display.PopClip)
end

fn draw_button(
  cmds: List(Display.DrawCmd),
  x: Float,
  y: Float,
  w: Float,
  h: Float,
  bg: Display.Color,
  border: Display.Color,
  label: Text,
  fg: Display.Color,
  font_sz: Float
) : List(Display.DrawCmd)
  out = cmds.append(Display.FillRect(x: x, y: y, w: w, h: h, color: bg, radius: 6.0)).append(
    Display.StrokeRect(x: x, y: y, w: w, h: h, color: border, line_width: 1.0, radius: 6.0)
  )
  tx = x + max_f((w - (label.char_count).to_float * font_sz * 0.54) / 2.0, 5.0)
  ty = y + max_f((h - font_sz * 1.25) / 2.0, 3.0)
  out.append(
    Display.DrawText(
      x: tx,
      y: ty,
      text: label,
      color: fg,
      font_size: font_sz,
      bold?: true,
      italic?: false,
      monospace?: false,
      underline?: false
    )
  )
end

fn draw_editor_box_ex(
  win_opt: Option(Display.Window),
  cmds: List(Display.DrawCmd),
  x: Float,
  y: Float,
  w: Float,
  h: Float,
  ed: Desktop.TextInputEditor,
  focused?: Bool,
  placeholder: Text,
  monospace?: Bool,
  caret_visible?: Bool
) : List(Display.DrawCmd)
  border_c = if focused?: Display.hex(0x0284C7) else: Display.hex(0xCBD5E1)
  border_w = if focused?: 2.0 else: 1.0
  var out = cmds.append(
    Display.FillRect(x: x, y: y, w: w, h: h, color: Display.hex(0xFFFFFF), radius: 6.0)
  ).append(
    Display.StrokeRect(x: x, y: y, w: w, h: h, color: border_c, line_width: border_w, radius: 6.0)
  ).append(
    Display.PushClip(x: x + 4.0, y: y + 2.0, w: max_f(w - 8.0, 4.0), h: h - 4.0, radius: 3.0)
  )

  font_sz = 13.0
  pad_x = 10.0
  txt_y = y + max_f((h - font_sz * 1.25) / 2.0, 4.0)
  (sx_off, _) = if focused?
    Desktop.editor_scroll_offsets(
      win_opt,
      ed.text,
      ed.cursor,
      font_sz,
      monospace?,
      false,
      max_f(w - 16.0, 12.0),
      h
    )
  else
    (0.0, 0.0)
  end
  text_base_x = x + pad_x - sx_off

  if focused?
    c = ed.cursor
    a = ed.anchor
    lo = if a <= c: a else: c
    hi = if a <= c: c else: a
    if lo < hi
      bs = ed.text.bytes
      pre = bs.slice(0, lo).decode_utf8 or ""
      sel = bs.slice(lo, hi).decode_utf8 or ""
      sx = text_base_x + measure_find_segment(win_opt, pre, font_sz, false, false, monospace?)
      sw = measure_find_segment(win_opt, sel, font_sz, false, false, monospace?)
      if sw > 1.0
        out = out.append(
          Display.FillRect(
            x: sx,
            y: y + 4.0,
            w: sw,
            h: max_f(h - 8.0, 10.0),
            color: Display.rgba(14, 165, 233, 60),
            radius: 2.0
          )
        )
      end
    end
  end

  if ed.text.empty? and not placeholder.empty?
    out = out.append(
      Display.DrawText(
        x: x + pad_x,
        y: txt_y,
        text: clamp_chars_fit(placeholder, w - 18.0, font_sz),
        color: Display.hex(0x94A3B8),
        font_size: font_sz,
        bold?: false,
        italic?: false,
        monospace?: monospace?,
        underline?: false
      )
    )
  else if not ed.text.empty?
    out = out.append(
      Display.DrawText(
        x: text_base_x,
        y: txt_y,
        text: ed.text,
        color: Display.hex(0x0F172A),
        font_size: font_sz,
        bold?: false,
        italic?: false,
        monospace?: monospace?,
        underline?: false
      )
    )
  end

  if focused? and caret_visible?
    pre_c = ed.text.bytes.slice(0, ed.cursor).decode_utf8 or ""
    cx = min_f(
      max_f(
        text_base_x + measure_find_segment(win_opt, pre_c, font_sz, false, false, monospace?),
        x + 6.0
      ),
      x + w - 6.0
    )
    out = out.append(
      Display.DrawLine(
        x1: cx,
        y1: y + 5.0,
        x2: cx,
        y2: y + h - 5.0,
        color: Display.hex(0x0F172A),
        line_width: 1.5
      )
    )
  end
  out.append(Display.PopClip)
end

fn draw_editor_box(
  cmds: List(Display.DrawCmd),
  x: Float,
  y: Float,
  w: Float,
  h: Float,
  ed: Desktop.TextInputEditor,
  focused?: Bool,
  placeholder: Text,
  monospace?: Bool
) : List(Display.DrawCmd)
  draw_editor_box_ex(None, cmds, x, y, w, h, ed, focused?, placeholder, monospace?, true)
end

fn split_lines(raw: Text, max_lines: Int) : List(Text)
  return [] if raw.empty?
  var out = []
  var cur = ""
  bs = raw.bytes
  var start = 0
  var i = 0
  while i <= bs.size
    at_end? = i == bs.size
    nl? = not at_end? and (bs.get(i) or 0).to_int == 10
    if at_end? or nl?
      cur = bs.slice(start, i).decode_utf8 or ""
      out = out.append(cur)
      return out if out.size >= max_lines
      start = i + 1
    end
    i += 1
  end
  out
end

## Renders all browser chrome bars, Find bar, DevTools drawer, and status bar with calibrated font metrics and caret blink.
fn render_chrome_ex(
  win_opt: Option(Display.Window),
  st: ChromeState,
  active_view: Session.PageView,
  snap_text: Text,
  caret_visible?: Bool
) : List(Display.DrawCmd)
  w = max_f(st.width, 320.0)
  h = max_f(st.height, 240.0)
  var cmds = []

  # 1. Tab bar
  cmds = cmds.append(
    Display.FillRect(x: 0.0, y: 0.0, w: w, h: tab_bar_h, color: Display.hex(0x0F172A), radius: 0.0)
  )
  tab_w = tab_layout_slot(w, st.tabs.size)
  var i = 0
  while i < st.tabs.size
    tinfo = st.tabs.get(i) or ChromeTabInfo(title: "Tab", url: "about:mobrowse", loading?: false)
    tx = 8.0 + i.to_float * (tab_w + 4.0)
    active? = i == st.active_tab
    tbg = if active?: Display.hex(0xF8FAFC) else: Display.hex(0x1E293B)
    tfg = if active?: Display.hex(0x0F172A) else: Display.hex(0xCBD5E1)
    cmds = cmds.append(
      Display.FillRect(x: tx, y: 5.0, w: tab_w, h: tab_bar_h - 5.0, color: tbg, radius: 6.0)
    )
    lbl_src = if tinfo.title.trim.empty?: tinfo.url else: tinfo.title
    lbl = clamp_chars_fit(lbl_src, tab_w - 30.0, 12.0)
    cmds = cmds.append(
      Display.DrawText(
        x: tx + 10.0,
        y: 12.0,
        text: lbl,
        color: tfg,
        font_size: 12.0,
        bold?: active?,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
    close_c = if active?: Display.hex(0x64748B) else: Display.hex(0x94A3B8)
    cmds = cmds.append(
      Display.DrawText(
        x: tx + tab_w - 18.0,
        y: 11.0,
        text: "×",
        color: close_c,
        font_size: 13.0,
        bold?: true,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
    i += 1
  end
  plus_x = 8.0 + (st.tabs.size).to_float * (tab_w + 4.0) + 4.0
  cmds = draw_button(
    cmds,
    plus_x,
    6.0,
    28.0,
    24.0,
    Display.hex(0x1E293B),
    Display.hex(0x334155),
    "+",
    Display.hex(0xE2E8F0),
    14.0
  )

  # 2. Toolbar (Back, Forward, Reload, URL bar, Go, Find, Dev, PNG)
  ty = toolbar_y()
  cmds = cmds.append(
    Display.FillRect(x: 0.0, y: ty, w: w, h: toolbar_h, color: Display.hex(0xF8FAFC), radius: 0.0)
  ).append(
    Display.DrawLine(
      x1: 0.0,
      y1: ty + toolbar_h - 1.0,
      x2: w,
      y2: ty + toolbar_h - 1.0,
      color: Display.hex(0xE2E8F0),
      line_width: 1.0
    )
  )

  back_fg = if st.can_back?: Display.hex(0x0F172A) else: Display.hex(0x94A3B8)
  fwd_fg = if st.can_forward?: Display.hex(0x0F172A) else: Display.hex(0x94A3B8)
  cmds = draw_button(
    cmds,
    8.0,
    ty + 7.0,
    32.0,
    30.0,
    Display.hex(0xFFFFFF),
    Display.hex(0xCBD5E1),
    "<",
    back_fg,
    13.0
  )
  cmds = draw_button(
    cmds,
    44.0,
    ty + 7.0,
    32.0,
    30.0,
    Display.hex(0xFFFFFF),
    Display.hex(0xCBD5E1),
    ">",
    fwd_fg,
    13.0
  )
  cmds = draw_button(
    cmds,
    80.0,
    ty + 7.0,
    32.0,
    30.0,
    Display.hex(0xFFFFFF),
    Display.hex(0xCBD5E1),
    "R",
    Display.hex(0x0F172A),
    12.0
  )

  (ux, uy, uw, uh) = url_bar_bounds(w)
  cmds = draw_editor_box_ex(
    win_opt,
    cmds,
    ux,
    uy,
    uw,
    uh,
    st.url_editor,
    st.focus == FocusUrl,
    "Enter URL (about:mobrowse, about:showcase, https://...)",
    true,
    caret_visible?
  )

  rx = ux + uw + 6.0
  star_bg = if st.bookmarked?: Display.hex(0xFEF3C7) else: Display.hex(0xFFFFFF)
  star_fg = if st.bookmarked?: Display.hex(0xD97706) else: Display.hex(0x475569)
  star_lbl = if st.bookmarked?: "★" else: "☆"
  cmds = draw_button(
    cmds,
    rx,
    uy,
    30.0,
    30.0,
    star_bg,
    Display.hex(0xCBD5E1),
    star_lbl,
    star_fg,
    13.0
  )
  cmds = draw_button(
    cmds,
    rx + 36.0,
    uy,
    38.0,
    30.0,
    Display.hex(0x0284C7),
    Display.hex(0x0369A1),
    "Go",
    Display.hex(0xFFFFFF),
    12.0
  )
  find_bg = if st.find_open?: Display.hex(0xE0F2FE) else: Display.hex(0xFFFFFF)
  cmds = draw_button(
    cmds,
    rx + 80.0,
    uy,
    42.0,
    30.0,
    find_bg,
    Display.hex(0xCBD5E1),
    "Find",
    Display.hex(0x0F172A),
    11.0
  )
  dev_bg = if st.devtools_open?: Display.hex(0xE0F2FE) else: Display.hex(0xFFFFFF)
  cmds = draw_button(
    cmds,
    rx + 128.0,
    uy,
    38.0,
    30.0,
    dev_bg,
    Display.hex(0xCBD5E1),
    "Dev",
    Display.hex(0x0F172A),
    11.0
  )
  cmds = draw_button(
    cmds,
    rx + 172.0,
    uy,
    40.0,
    30.0,
    Display.hex(0xFFFFFF),
    Display.hex(0xCBD5E1),
    "PNG",
    Display.hex(0x0F172A),
    11.0
  )

  # 3. Optional Find bar
  if st.find_open?
    fy = find_bar_y()
    cmds = cmds.append(
      Display.FillRect(
        x: 0.0,
        y: fy,
        w: w,
        h: find_bar_h,
        color: Display.hex(0xF1F5F9),
        radius: 0.0
      )
    ).append(
      Display.DrawLine(
        x1: 0.0,
        y1: fy + find_bar_h - 1.0,
        x2: w,
        y2: fy + find_bar_h - 1.0,
        color: Display.hex(0xCBD5E1),
        line_width: 1.0
      )
    )
    cmds = draw_editor_box_ex(
      win_opt,
      cmds,
      12.0,
      fy + 4.0,
      260.0,
      28.0,
      st.find_editor,
      st.focus == FocusFind,
      "Find in page...",
      false,
      caret_visible?
    )
    match_txt = if st.find_match_total == 0
      "0 matches"
    else
      "#{st.find_match_index}/#{st.find_match_total}"
    end
    cmds = cmds.append(
      Display.DrawText(
        x: 282.0,
        y: fy + 10.0,
        text: match_txt,
        color: Display.hex(0x475569),
        font_size: 12.0,
        bold?: false,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
    cmds = draw_button(
      cmds,
      368.0,
      fy + 5.0,
      28.0,
      26.0,
      Display.hex(0xFFFFFF),
      Display.hex(0xCBD5E1),
      "↑",
      Display.hex(0x0F172A),
      12.0
    )
    cmds = draw_button(
      cmds,
      400.0,
      fy + 5.0,
      28.0,
      26.0,
      Display.hex(0xFFFFFF),
      Display.hex(0xCBD5E1),
      "↓",
      Display.hex(0x0F172A),
      12.0
    )
    cmds = draw_button(
      cmds,
      432.0,
      fy + 5.0,
      28.0,
      26.0,
      Display.hex(0xFFFFFF),
      Display.hex(0xCBD5E1),
      "×",
      Display.hex(0x475569),
      13.0
    )
  end

  # 4. Optional DevTools drawer
  if st.devtools_open?
    dy = devtools_y(h, st.find_open?, true)
    cmds = cmds.append(
      Display.FillRect(
        x: 0.0,
        y: dy,
        w: w,
        h: devtools_h,
        color: Display.hex(0x0F172A),
        radius: 0.0
      )
    ).append(
      Display.FillRect(x: 0.0, y: dy, w: w, h: 32.0, color: Display.hex(0x1E293B), radius: 0.0)
    ).append(Display.PushClip(x: 0.0, y: dy, w: w, h: devtools_h, radius: 0.0))

    d_dom_bg = if st.devtools_tab == DevDom: Display.hex(0x0284C7) else: Display.hex(0x334155)
    d_con_bg = if st.devtools_tab == DevConsole: Display.hex(0x0284C7) else: Display.hex(0x334155)
    d_net_bg = if st.devtools_tab == DevNetwork: Display.hex(0x0284C7) else: Display.hex(0x334155)
    cmds = draw_button(
      cmds,
      8.0,
      dy + 4.0,
      88.0,
      24.0,
      d_dom_bg,
      Display.hex(0x475569),
      "DOM/A11y",
      Display.hex(0xFFFFFF),
      11.0
    )
    cmds = draw_button(
      cmds,
      102.0,
      dy + 4.0,
      78.0,
      24.0,
      d_con_bg,
      Display.hex(0x475569),
      "Console",
      Display.hex(0xFFFFFF),
      11.0
    )
    cmds = draw_button(
      cmds,
      186.0,
      dy + 4.0,
      78.0,
      24.0,
      d_net_bg,
      Display.hex(0x475569),
      "Network",
      Display.hex(0xFFFFFF),
      11.0
    )

    body_y = dy + 38.0
    case st.devtools_tab
      DevDom:
        lines = split_lines(snap_text, 9)
        var li = 0
        for ln in lines
          cmds = cmds.append(
            Display.DrawText(
              x: 12.0,
              y: body_y + li.to_float * 18.0,
              text: clamp_chars_fit(ln, w - 24.0, 12.0),
              color: Display.hex(0xE2E8F0),
              font_size: 12.0,
              bold?: false,
              italic?: false,
              monospace?: true,
              underline?: false
            )
          )
          li += 1
        end
      DevConsole:
        prompt_y = dy + devtools_h - 36.0
        eval_w = max_f(w - 86.0, 120.0)
        cmds = draw_editor_box_ex(
          win_opt,
          cmds,
          10.0,
          prompt_y,
          eval_w,
          28.0,
          st.devjs_editor,
          st.focus == FocusDevJs,
          "Evaluate JavaScript (document.title, ...) + Enter",
          true,
          caret_visible?
        )
        cmds = draw_button(
          cmds,
          10.0 + eval_w + 6.0,
          prompt_y,
          60.0,
          28.0,
          Display.hex(0x0284C7),
          Display.hex(0x0369A1),
          "Run",
          Display.hex(0xFFFFFF),
          12.0
        )
        var log_lines = active_view.state.js_state.console_logs
        for err_ln in active_view.state.js_state.errors
          log_lines = log_lines.append("ERR: #{err_ln}")
        end
        if not st.dev_output.empty?
          log_lines = log_lines.append("> #{st.dev_output}")
        end
        if log_lines.empty?
          log_lines = ["No console output yet."]
        end
        var li = 0
        for ln in log_lines
          break if li >= 7
          cmds = cmds.append(
            Display.DrawText(
              x: 12.0,
              y: body_y + li.to_float * 18.0,
              text: clamp_chars_fit(ln, w - 24.0, 12.0),
              color: Display.hex(0xA7F3D0),
              font_size: 12.0,
              bold?: false,
              italic?: false,
              monospace?: true,
              underline?: false
            )
          )
          li += 1
        end
      DevNetwork:
        ns = active_view.state.network_stats
        net_lines = [
          "URL: #{active_view.state.url}",
          "HTTP #{active_view.state.status} (#{active_view.state.content_type})",
          "Wire: #{ns.wire_bytes} B   Decoded: #{ns.decoded_bytes} B   Encoding: #{ns
            .content_encoding}",
          "Stylesheets: #{ns.stylesheet_count}   Images: #{ns.image_count}   Cache hits: #{ns
            .cache_hits}",
          "Hit regions: #{active_view.display_list.hit_regions.size}   Content height: #{active_view
            .layout.content_height.round} px"
        ]
        var li = 0
        for ln in net_lines
          cmds = cmds.append(
            Display.DrawText(
              x: 12.0,
              y: body_y + li.to_float * 20.0,
              text: clamp_chars_fit(ln, w - 24.0, 12.0),
              color: Display.hex(0xCBD5E1),
              font_size: 12.0,
              bold?: false,
              italic?: false,
              monospace?: true,
              underline?: false
            )
          )
          li += 1
        end
    end
    cmds = cmds.append(Display.PopClip)
  end

  # 5. Status bar
  sy = status_bar_y(h, st.find_open?, st.devtools_open?)
  status_max_w = if st.zoom_pct != 100: w - 76.0 else: w - 20.0
  cmds = cmds.append(
    Display.FillRect(
      x: 0.0,
      y: sy,
      w: w,
      h: status_bar_h,
      color: Display.hex(0xE2E8F0),
      radius: 0.0
    )
  ).append(
    Display.DrawText(
      x: 10.0,
      y: sy + 6.0,
      text: clamp_chars_fit(st.status_msg, status_max_w, 11.0),
      color: Display.hex(0x334155),
      font_size: 11.0,
      bold?: false,
      italic?: false,
      monospace?: false,
      underline?: false
    )
  )
  if st.zoom_pct != 100
    cmds = cmds.append(
      Display.DrawText(
        x: max_f(w - 54.0, 12.0),
        y: sy + 6.0,
        text: "#{st.zoom_pct}%",
        color: Display.hex(0x475569),
        font_size: 11.0,
        bold?: false,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
  end
  cmds
end

## Renders all browser chrome bars, Find bar, DevTools drawer, and status bar.
fn render_chrome(st: ChromeState, active_view: Session.PageView, snap_text: Text) : List(
  Display.DrawCmd
)
  render_chrome_ex(None, st, active_view, snap_text, true)
end

## Maps window coordinates `(px, py)` to a semantic `ChromeHit` matching `render_chrome`.
fn hit_test_chrome(st: ChromeState, px: Float, py: Float) : ChromeHit
  w = max_f(st.width, 320.0)
  h = max_f(st.height, 240.0)

  if py < tab_bar_h
    tab_w = tab_layout_slot(w, st.tabs.size)
    var i = 0
    while i < st.tabs.size
      tx = 8.0 + i.to_float * (tab_w + 4.0)
      if point_in?(px, py, tx, 4.0, tab_w, tab_bar_h - 4.0)
        if px >= tx + tab_w - 22.0
          return HitTabClose(index: i)
        end
        return HitTab(index: i)
      end
      i += 1
    end
    plus_x = 8.0 + (st.tabs.size).to_float * (tab_w + 4.0) + 4.0
    if point_in?(px, py, plus_x, 6.0, 28.0, 24.0)
      return HitNewTab
    end
    return HitChromeEmpty
  end

  ty = toolbar_y()
  if py < ty + toolbar_h
    if point_in?(px, py, 8.0, ty + 7.0, 32.0, 30.0)
      return HitBack
    else if point_in?(px, py, 44.0, ty + 7.0, 32.0, 30.0)
      return HitForward
    else if point_in?(px, py, 80.0, ty + 7.0, 32.0, 30.0)
      return HitReload
    end
    (ux, uy, uw, uh) = url_bar_bounds(w)
    if point_in?(px, py, ux, uy, uw, uh)
      return HitUrlBar
    end
    rx = ux + uw + 6.0
    if point_in?(px, py, rx, uy, 30.0, 30.0)
      return HitBookmarkToggle
    else if point_in?(px, py, rx + 36.0, uy, 38.0, 30.0)
      return HitGo
    else if point_in?(px, py, rx + 80.0, uy, 42.0, 30.0)
      return HitFindToggle
    else if point_in?(px, py, rx + 128.0, uy, 38.0, 30.0)
      return HitDevToolsToggle
    else if point_in?(px, py, rx + 172.0, uy, 40.0, 30.0)
      return HitSavePng
    end
    return HitChromeEmpty
  end

  vp_y = viewport_y(st.find_open?)
  if st.find_open? and py < vp_y
    fy = find_bar_y()
    if point_in?(px, py, 12.0, fy + 4.0, 260.0, 28.0)
      return HitFindInput
    else if point_in?(px, py, 368.0, fy + 5.0, 28.0, 26.0)
      return HitFindPrev
    else if point_in?(px, py, 400.0, fy + 5.0, 28.0, 26.0)
      return HitFindNext
    else if point_in?(px, py, 432.0, fy + 5.0, 28.0, 26.0)
      return HitFindClose
    end
    return HitChromeEmpty
  end

  vp_h = viewport_h(h, st.find_open?, st.devtools_open?)
  if py >= vp_y and py < vp_y + vp_h
    return HitViewport(x: px, y: py - vp_y)
  end

  if st.devtools_open?
    dy = devtools_y(h, st.find_open?, true)
    sy = status_bar_y(h, st.find_open?, true)
    if py >= dy and py < sy
      if point_in?(px, py, 8.0, dy + 4.0, 88.0, 24.0)
        return HitDevTab(tab: DevDom)
      else if point_in?(px, py, 102.0, dy + 4.0, 78.0, 24.0)
        return HitDevTab(tab: DevConsole)
      else if point_in?(px, py, 186.0, dy + 4.0, 78.0, 24.0)
        return HitDevTab(tab: DevNetwork)
      end
      if st.devtools_tab == DevConsole
        prompt_y = dy + devtools_h - 36.0
        eval_w = max_f(w - 86.0, 120.0)
        if point_in?(px, py, 10.0, prompt_y, eval_w, 28.0)
          return HitDevJsInput
        else if point_in?(px, py, 10.0 + eval_w + 6.0, prompt_y, 60.0, 28.0)
          return HitDevJsRun
        end
      end
      return HitChromeEmpty
    end
  end
  HitChromeEmpty
end

test "chrome hit testing and rendering cover tab strip, toolbar, find, devtools, and viewport"
  st = ChromeState(
    width: 1024.0,
    height: 760.0,
    tabs: [
      ChromeTabInfo(title: "Start", url: "about:mobrowse", loading?: false),
      ChromeTabInfo(title: "Showcase", url: "about:showcase", loading?: false)
    ],
    active_tab: 0,
    can_back?: false,
    can_forward?: false,
    focus: FocusUrl,
    url_editor: Desktop.editor_from_text("about:mobrowse"),
    find_open?: true,
    find_editor: Desktop.editor_from_text("Mo"),
    find_match_index: 1,
    find_match_total: 3,
    devtools_open?: true,
    devtools_tab: DevConsole,
    devjs_editor: Desktop.editor_from_text("document.title"),
    dev_output: "MoBrowse",
    status_msg: "Ready",
    bookmarked?: true,
    zoom_pct: 120
  )
  assert hit_test_chrome(st, 20.0, 18.0) == HitTab(index: 0)
  assert hit_test_chrome(st, 24.0, toolbar_y() + 18.0) == HitBack
  assert hit_test_chrome(st, 220.0, toolbar_y() + 18.0) == HitUrlBar
  assert hit_test_chrome(st, 816.0, toolbar_y() + 18.0) == HitBookmarkToggle
  assert hit_test_chrome(st, 850.0, toolbar_y() + 18.0) == HitGo
  assert hit_test_chrome(st, 40.0, find_bar_y() + 18.0) == HitFindInput
  assert hit_test_chrome(st, 100.0, viewport_y(true) + 40.0) == HitViewport(x: 100.0, y: 40.0)
  dy = devtools_y(760.0, true, true)
  assert hit_test_chrome(st, 130.0, dy + 14.0) == HitDevTab(tab: DevConsole)
  assert hit_test_chrome(st, 80.0, dy + devtools_h - 20.0) == HitDevJsInput

  pv = Session.default_tab(1024.0, 400.0)
  assert count_find_matches(pv.doc, "mobrowse") >= 1
  rects = find_match_rects(None, pv.display_list, "mobrowse")
  assert not rects.empty?
  hcmds = render_find_highlights(rects, 1, viewport_y(true), 0.0, 1024.0, 400.0)
  assert hcmds.any?(fn(c) c is Display.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) end)
  cmds = render_chrome(st, pv, Session.format_agent_snapshot(Session.agent_snapshot(pv)))
  assert not cmds.empty?
  assert cmds.any?(fn(c)
    c is
      Display.DrawText(
        x: _,
        y: _,
        text: "120%",
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
  end)

  # Right-click context menu positioning, clamping, hit testing, and URL click index
  cm = open_context_menu(980.0, 740.0, true, false, Some("https://example.org/doc"))
  cm_cmds = render_context_menu(cm, 1024.0, 760.0)
  assert cm_cmds.any?(fn(c)
    c is
      Display.DrawText(
        x: _,
        y: _,
        text: "Open Link in New Tab",
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
  end)
  # Clamped menu height ~238 -> ry ~518; item 0 ("back", enabled) is 524..550, item 1 ("forward", disabled) is 550..576
  assert hit_test_context_menu(cm, 1024.0, 760.0, 900.0, 530.0) == Some((0, "back"))
  # Disabled Forward item (index 1) returns None
  assert hit_test_context_menu(cm, 1024.0, 760.0, 900.0, 556.0) is None
  idx_u = url_editor_click_index(None, st.url_editor, 1024.0, 155.0)
  assert idx_u > 0 and idx_u < st.url_editor.text.char_count
end
