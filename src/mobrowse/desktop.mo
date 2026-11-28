## Desktop GUI framework bridging Mobrowse HTML/CSS + Arvo apps onto native `Display` windows.
module Mobrowse.Desktop
expose ImageCache(..),
empty_image_cache,
EditorOutcome(..),
TextInputEditor(..),
editor_new,
editor_from_text,
editor_set_text,
editor_select_all,
editor_insert,
editor_backspace,
editor_delete,
editor_move_left,
editor_move_right,
editor_move_home,
editor_move_end,
editor_selected_text,
editor_handle_key,
editor_handle_text_input,
paint_color,
calibrate_window_metrics,
paint_to_display_cmds,
hit_test,
cursor_for_hit,
DesktopAppSpec(..),
default_app_spec,
AppEvent(..),
DesktopAction(..),
run_html_app,
run_arvo_app
use Display
use Mobrowse.Arvo
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Layout
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Session

## Decoded RGBA image cache keyed by `Paint.DrawImage.rgba_b64`.
struct ImageCache
  entries: Map(Text, Bytes)
end

## Returns an empty `ImageCache`.
fn empty_image_cache() : ImageCache
  ImageCache(entries: {})
end

## Outcome of feeding a key or text event into `TextInputEditor`.
enum EditorOutcome
  EditorUnchanged
  EditorChanged
  EditorSubmitted
  EditorCancelled
end

## Single-line UTF-8-aware text input editor with selection and clipboard support.
struct TextInputEditor
  text: Text
  cursor: Int
  anchor: Int
end

## Creates an empty `TextInputEditor`.
fn editor_new() : TextInputEditor
  TextInputEditor(text: "", cursor: 0, anchor: 0)
end

fn utf8_char_slices(t: Text) : List(Text)
  bs = t.bytes
  n = bs.size
  var out = []
  var i = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    step = if b < 128
      1
    else if b < 224
      2
    else if b < 240
      3
    else
      4
    end
    j = if i + step <= n: i + step else: n
    chunk = bs.slice(i, j).decode_utf8 or ""
    if not chunk.empty?
      out = out.append(chunk)
    end
    i = j
  end
  out
end

fn clamp_i(v: Int, lo: Int, hi: Int) : Int
  if v < lo
    lo
  else if v > hi
    hi
  else
    v
  end
end

fn join_char_range(chars: List(Text), start: Int, finish: Int) : Text
  lo = clamp_i(start, 0, chars.size)
  hi = clamp_i(finish, lo, chars.size)
  var parts = []
  var i = lo
  while i < hi
    parts = parts.append(chars.get(i) or "")
    i += 1
  end
  parts.join("")
end

fn selection_bounds(ed: TextInputEditor, total_chars: Int) : (Int, Int)
  c = clamp_i(ed.cursor, 0, total_chars)
  a = clamp_i(ed.anchor, 0, total_chars)
  if a <= c: (a, c) else: (c, a)
end

fn filter_printable_text(raw: Text) : Text
  var parts = []
  for ch in utf8_char_slices(raw)
    if ch.byte_count == 1
      b = ((ch.bytes).get(0) or 0).to_int
      continue if b < 32 or b == 127
    end
    parts = parts.append(ch)
  end
  parts.join("")
end

## Creates a `TextInputEditor` containing `text` with caret at the end.
fn editor_from_text(text: Text) : TextInputEditor
  chars = utf8_char_slices(text)
  len = chars.size
  TextInputEditor(text: text, cursor: len, anchor: len)
end

## Replaces editor text and moves caret to the end.
fn editor_set_text(_ed: TextInputEditor, text: Text) : TextInputEditor
  editor_from_text(text)
end

## Selects all characters in `ed`.
fn editor_select_all(ed: TextInputEditor) : TextInputEditor
  len = utf8_char_slices(ed.text).size
  TextInputEditor(text: ed.text, cursor: len, anchor: 0)
end

## Returns the currently selected substring (or `""` if selection is collapsed).
fn editor_selected_text(ed: TextInputEditor) : Text
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  return "" if lo == hi
  join_char_range(chars, lo, hi)
end

## Inserts `inserted` at the caret, replacing any active selection.
fn editor_insert(ed: TextInputEditor, inserted: Text) : TextInputEditor
  clean = filter_printable_text(inserted)
  return ed if clean.empty?
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  ins_chars = utf8_char_slices(clean)
  prefix = join_char_range(chars, 0, lo)
  suffix = join_char_range(chars, hi, chars.size)
  next_cursor = lo + ins_chars.size
  TextInputEditor(text: "#{prefix}#{clean}#{suffix}", cursor: next_cursor, anchor: next_cursor)
end

fn editor_delete_range(ed: TextInputEditor, lo: Int, hi: Int) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  a = clamp_i(lo, 0, chars.size)
  b = clamp_i(hi, a, chars.size)
  return ed if a == b
  prefix = join_char_range(chars, 0, a)
  suffix = join_char_range(chars, b, chars.size)
  TextInputEditor(text: "#{prefix}#{suffix}", cursor: a, anchor: a)
end

## Deletes the current selection or one character before the caret.
fn editor_backspace(ed: TextInputEditor) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  if lo < hi
    editor_delete_range(ed, lo, hi)
  else if lo > 0
    editor_delete_range(ed, lo - 1, lo)
  else
    ed
  end
end

## Deletes the current selection or one character after the caret.
fn editor_delete(ed: TextInputEditor) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  if lo < hi
    editor_delete_range(ed, lo, hi)
  else if lo < chars.size
    editor_delete_range(ed, lo, lo + 1)
  else
    ed
  end
end

fn editor_move_to(ed: TextInputEditor, target: Int, keep_anchor?: Bool) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  next_c = clamp_i(target, 0, chars.size)
  next_a = if keep_anchor?: clamp_i(ed.anchor, 0, chars.size) else: next_c
  TextInputEditor(text: ed.text, cursor: next_c, anchor: next_a)
end

## Moves caret left (collapsing selection unless `extend_sel?` is true).
fn editor_move_left(ed: TextInputEditor, extend_sel?: Bool) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  if not extend_sel? and lo < hi
    editor_move_to(ed, lo, false)
  else
    editor_move_to(ed, clamp_i(ed.cursor, 0, chars.size) - 1, extend_sel?)
  end
end

## Moves caret right (collapsing selection unless `extend_sel?` is true).
fn editor_move_right(ed: TextInputEditor, extend_sel?: Bool) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  if not extend_sel? and lo < hi
    editor_move_to(ed, hi, false)
  else
    editor_move_to(ed, clamp_i(ed.cursor, 0, chars.size) + 1, extend_sel?)
  end
end

## Moves caret to the start of the line.
fn editor_move_home(ed: TextInputEditor, extend_sel?: Bool) : TextInputEditor
  editor_move_to(ed, 0, extend_sel?)
end

## Moves caret to the end of the line.
fn editor_move_end(ed: TextInputEditor, extend_sel?: Bool) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  editor_move_to(ed, chars.size, extend_sel?)
end

## Handles `Display.KeyDown` including selection, clipboard (Ctrl/Cmd + A/C/X/V), Enter, and Escape.
fn editor_handle_key(win: Display.Window, ed: TextInputEditor, key: Text, mods: Display.Modifiers) : (
  TextInputEditor,
  EditorOutcome
)
  shortcut? = mods.ctrl? or mods.meta?
  low = key.ascii_lowercase
  if shortcut?
    if low == "a"
      return (editor_select_all(ed), EditorUnchanged)
    else if low == "c"
      sel = editor_selected_text(ed)
      if not sel.empty?
        _ignore = Display.clipboard_set(win, sel)
      end
      return (ed, EditorUnchanged)
    else if low == "x"
      sel = editor_selected_text(ed)
      if not sel.empty?
        _ignore = Display.clipboard_set(win, sel)
        chars = utf8_char_slices(ed.text)
        (lo, hi) = selection_bounds(ed, chars.size)
        return (editor_delete_range(ed, lo, hi), EditorChanged)
      end
      return (ed, EditorUnchanged)
    else if low == "v"
      return case Display.clipboard_get(win)
        Ok(clip):
          next_ed = editor_insert(ed, clip)
          changed? = next_ed.text != ed.text
          (next_ed, if changed?: EditorChanged else: EditorUnchanged)
        Error(_): (ed, EditorUnchanged)
      end
    end
  end

  if key == "Enter"
    (ed, EditorSubmitted)
  else if key == "Escape"
    (ed, EditorCancelled)
  else if key == "Backspace"
    next_ed = editor_backspace(ed)
    out = if next_ed.text != ed.text: EditorChanged else: EditorUnchanged
    (next_ed, out)
  else if key == "Delete"
    next_ed = editor_delete(ed)
    out = if next_ed.text != ed.text: EditorChanged else: EditorUnchanged
    (next_ed, out)
  else if key == "ArrowLeft"
    (editor_move_left(ed, mods.shift?), EditorUnchanged)
  else if key == "ArrowRight"
    (editor_move_right(ed, mods.shift?), EditorUnchanged)
  else if key == "Home"
    (editor_move_home(ed, mods.shift?), EditorUnchanged)
  else if key == "End"
    (editor_move_end(ed, mods.shift?), EditorUnchanged)
  else
    (ed, EditorUnchanged)
  end
end

## Handles `Display.TextInput`, inserting printable text into `ed`.
fn editor_handle_text_input(ed: TextInputEditor, raw_text: Text) : (TextInputEditor, EditorOutcome)
  next_ed = editor_insert(ed, raw_text)
  if next_ed.text != ed.text
    (next_ed, EditorChanged)
  else
    (ed, EditorUnchanged)
  end
end

## Converts a CSS color string via `Css.parse_color` into `Display.Color`.
fn paint_color(raw: Text) : Option(Display.Color)
  case Css.parse_color(raw)
    Some(c): Some(Display.rgba(c.r, c.g, c.b, c.a))
    None: None
  end
end

## Measures `cosmic-text` width ratios on `win` and builds a `Layout.TextMetricScale`.
fn calibrate_window_metrics(win: Display.Window) : Layout.TextMetricScale
  sample = "The quick brown fox jumps over 0123456789"
  m_reg = Display.measure_text(win, sample, 16.0, false, false, false)
  m_bold = Display.measure_text(win, sample, 16.0, true, false, false)
  m_mono = Display.measure_text(win, sample, 16.0, false, false, true)
  Layout.calibrate_text_metrics(sample, 16.0, m_reg.width, m_bold.width, m_mono.width)
end

fn resolve_cached_image(cache: ImageCache, key: Text) : (Option(Bytes), ImageCache)
  return (None, cache) if key.empty?
  case cache.entries.get(key)
    Some(bs): (Some(bs), cache)
    None:
      case Png.base64_to_bytes(key)
        Some(decoded):
          next_cache = ImageCache(entries: cache.entries.set(key, decoded))
          (Some(decoded), next_cache)
        None: (None, cache)
      end
  end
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

## Translates `dl` into clipped, scroll-adjusted `Display.DrawCmd`s and caches decoded images.
fn paint_to_display_cmds(
  dl: Paint.DisplayList,
  offset_x: Float,
  offset_y: Float,
  scroll_y: Float,
  clip_w: Float,
  clip_h: Float,
  cache: ImageCache,
  focus_node: Option(Int),
  active_editor: Option(TextInputEditor)
) : (List(Display.DrawCmd), ImageCache)
  dx = offset_x
  dy = offset_y - scroll_y
  vw = max_f(clip_w, 0.0)
  vh = max_f(clip_h, 0.0)
  bg = paint_color(dl.bg_color) or Display.hex(0xFFFFFF)
  var cmds = [
    Display.PushClip(x: offset_x, y: offset_y, w: vw, h: vh, radius: 0.0),
    Display.FillRect(x: offset_x, y: offset_y, w: vw, h: vh, color: bg, radius: 0.0)
  ]
  var next_cache = cache

  for pcmd in dl.commands
    case pcmd
      Paint.FillRect(x: x, y: y, w: w, h: h, color: col, radius: r):
        c = paint_color(col) or Display.rgba(0, 0, 0, 0)
        if c.a > 0
          cmds = cmds.append(
            Display.FillRect(x: x + dx, y: y + dy, w: w, h: h, color: c, radius: r)
          )
        end
      Paint.FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: ang, stops: stops):
        var gstops = []
        for (pos, raw_c) in stops
          c = paint_color(raw_c) or Display.rgba(0, 0, 0, 0)
          gstops = gstops.append(Display.GradientStop(pos: pos, color: c))
        end
        if not gstops.empty?
          cmds = cmds.append(
            Display.FillLinearGradient(
              x: x + dx,
              y: y + dy,
              w: w,
              h: h,
              radius: r,
              angle_deg: ang,
              stops: gstops
            )
          )
        end
      Paint.StrokeRect(x: x, y: y, w: w, h: h, color: col, line_width: lw, radius: r):
        c = paint_color(col) or Display.rgba(0, 0, 0, 0)
        if c.a > 0
          cmds = cmds.append(
            Display.StrokeRect(
              x: x + dx,
              y: y + dy,
              w: w,
              h: h,
              color: c,
              line_width: lw,
              radius: r
            )
          )
        end
      Paint.DrawText(
        x: x,
        y: y,
        text: txt,
        color: col,
        font_size: fs,
        bold?: b?,
        italic?: it?,
        monospace?: mo?,
        underline?: ul?
      ):
        c = paint_color(col) or Display.hex(0x0F172A)
        if c.a > 0 and not txt.empty?
          cmds = cmds.append(
            Display.DrawText(
              x: x + dx,
              y: y + dy,
              text: txt,
              color: c,
              font_size: fs,
              bold?: b?,
              italic?: it?,
              monospace?: mo?,
              underline?: ul?
            )
          )
        end
      Paint.DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: col, line_width: lw):
        c = paint_color(col) or Display.rgba(0, 0, 0, 0)
        if c.a > 0
          cmds = cmds.append(
            Display.DrawLine(
              x1: x1 + dx,
              y1: y1 + dy,
              x2: x2 + dx,
              y2: y2 + dy,
              color: c,
              line_width: lw
            )
          )
        end
      Paint.PushClip(x: x, y: y, w: w, h: h, radius: r): cmds = cmds.append(
        Display.PushClip(x: x + dx, y: y + dy, w: w, h: h, radius: r)
      )
      Paint.PopClip: cmds = cmds.append(Display.PopClip)
      Paint.PushOpacity(alpha: a): cmds = cmds.append(
        Display.PushOpacity(alpha: clamp_f(a, 0.0, 1.0))
      )
      Paint.PopOpacity: cmds = cmds.append(Display.PopOpacity)
      Paint.BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: sdx, dy: sdy, blur: blur, color: col):
        c = paint_color(col) or Display.rgba(0, 0, 0, 64)
        if c.a > 0
          cmds = cmds.append(
            Display.BoxShadow(
              x: x + dx,
              y: y + dy,
              w: w,
              h: h,
              radius: r,
              dx: sdx,
              dy: sdy,
              blur: blur,
              color: c
            )
          )
        end
      Paint.FillCircle(cx: cx, cy: cy, r: r, color: col):
        c = paint_color(col) or Display.rgba(0, 0, 0, 0)
        if c.a > 0
          cmds = cmds.append(Display.FillCircle(cx: cx + dx, cy: cy + dy, r: r, color: c))
        end
      Paint.StrokeCircle(cx: cx, cy: cy, r: r, color: col, line_width: lw):
        c = paint_color(col) or Display.rgba(0, 0, 0, 0)
        if c.a > 0
          cmds = cmds.append(
            Display.StrokeCircle(cx: cx + dx, cy: cy + dy, r: r, color: c, line_width: lw)
          )
        end
      Paint.DrawPolyline(
        points: pts,
        fill_color: fc,
        stroke_color: sc,
        line_width: lw,
        closed?: closed?
      ):
        var shifted = []
        for (px, py) in pts
          shifted = shifted.append((px + dx, py + dy))
        end
        if not shifted.empty?
          f_col = case fc
            Some(raw_f): paint_color(raw_f)
            None: None
          end
          s_col = case sc
            Some(raw_s): paint_color(raw_s)
            None: None
          end
          cmds = cmds.append(
            Display.DrawPolyline(
              points: shifted,
              fill_color: f_col,
              stroke_color: s_col,
              line_width: lw,
              closed?: closed?
            )
          )
        end
      Paint.DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: b64, alt: alt):
        (opt_rgba, upd_cache) = resolve_cached_image(next_cache, b64)
        next_cache = upd_cache
        needed_bytes = iw * ih * 4
        drawn? = if iw > 0 and ih > 0 and needed_bytes > 0
          case opt_rgba
            Some(rgba_bs):
              if rgba_bs.size >= needed_bytes
                img_slice = if rgba_bs.size == needed_bytes
                  rgba_bs
                else
                  rgba_bs.slice(0, needed_bytes)
                end
                cmds = cmds.append(
                  Display.DrawImage(
                    x: x + dx,
                    y: y + dy,
                    w: w,
                    h: h,
                    img_w: iw,
                    img_h: ih,
                    rgba: img_slice
                  )
                )
                true
              else
                false
              end
            None: false
          end
        else
          false
        end
        if not drawn?
          cmds = cmds.append(
            Display.StrokeRect(
              x: x + dx,
              y: y + dy,
              w: max_f(w, 8.0),
              h: max_f(h, 8.0),
              color: Display.hex(0x94A3B8),
              line_width: 1.0,
              radius: 4.0
            )
          )
          if not alt.empty?
            cmds = cmds.append(
              Display.DrawText(
                x: x + dx + 6.0,
                y: y + dy + 6.0,
                text: alt,
                color: Display.hex(0x475569),
                font_size: 12.0,
                bold?: false,
                italic?: false,
                monospace?: false,
                underline?: false
              )
            )
          end
        end
    end
  end

  if focus_node is Some(fnid)
    for hr in dl.hit_regions
      continue if hr.node_id != fnid
      fx = hr.x + dx
      fy = hr.y + dy
      cmds = cmds.append(
        Display.StrokeRect(
          x: fx - 1.5,
          y: fy - 1.5,
          w: hr.w + 3.0,
          h: hr.h + 3.0,
          color: Display.hex(0x2563EB),
          line_width: 2.0,
          radius: 4.0
        )
      )
      if active_editor is Some(ed) and
        hr.kind is Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _) and
        itype != "select" and
        itype != "checkbox" and
        itype != "radio"
        chars = utf8_char_slices(ed.text)
        (sel_lo, sel_hi) = selection_bounds(ed, chars.size)
        before_cursor = join_char_range(chars, 0, clamp_i(ed.cursor, 0, chars.size))
        font_sz = 14.0
        text_pad_x = 8.0
        char_est = font_sz * 0.54
        if sel_lo < sel_hi
          sel_start_x = fx +
            text_pad_x +
            (join_char_range(chars, 0, sel_lo).char_count).to_float * char_est
          sel_end_x = fx +
            text_pad_x +
            (join_char_range(chars, 0, sel_hi).char_count).to_float * char_est
          sel_w = clamp_f(sel_end_x - sel_start_x, 2.0, max_f(hr.w - 10.0, 2.0))
          cmds = cmds.append(
            Display.FillRect(
              x: min_f(sel_start_x, fx + hr.w - 4.0),
              y: fy + 4.0,
              w: sel_w,
              h: max_f(hr.h - 8.0, 12.0),
              color: Display.rgba(37, 99, 235, 64),
              radius: 2.0
            )
          )
        end
        caret_x = min_f(
          fx + text_pad_x + (before_cursor.char_count).to_float * char_est,
          fx + hr.w - 6.0
        )
        cmds = cmds.append(
          Display.DrawLine(
            x1: caret_x,
            y1: fy + 5.0,
            x2: caret_x,
            y2: fy + max_f(hr.h - 5.0, 14.0),
            color: Display.hex(0x1E293B),
            line_width: 1.5
          )
        )
      end
      break
    end
  end

  cmds = cmds.append(Display.PopClip)
  (cmds, next_cache)
end

## Hit-tests document-space hit regions in `dl` adjusted by viewport `scroll_y`.
fn hit_test(dl: Paint.DisplayList, x: Float, y: Float, scroll_y: Float) : Option(Paint.HitRegion)
  Paint.hit_test(dl, x, y + scroll_y)
end

## Chooses an appropriate desktop pointer cursor for a hit target.
fn cursor_for_hit(hit: Option(Paint.HitRegion)) : Display.Cursor
  case hit
    None: Display.CursorDefault
    Some(hr):
      case hr.kind
        Paint.HitLink(href: _): Display.CursorPointer
        Paint.HitButton(name: _, value: _): Display.CursorPointer
        Paint.HitSubmit(form_node_id: _, name: _, value: _): Display.CursorPointer
        Paint.HitCheckbox(name: _, value: _, checked?: _): Display.CursorPointer
        Paint.HitToggleDetails(details_node_id: _, open?: _): Display.CursorPointer
        Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _):
          if itype == "select" or
            itype == "checkbox" or
            itype == "radio" or
            itype == "button" or
            itype == "submit" or
            itype == "reset"
            Display.CursorPointer
          else
            Display.CursorText
          end
      end
  end
end

## Configuration for opening a `Mobrowse.Desktop` window.
struct DesktopAppSpec
  title: Text
  width: Int
  height: Int
  min_width: Int
  min_height: Int
  resizable?: Bool
end

## Returns default resizable `DesktopAppSpec` with `min_width = 480`, `min_height = 360`.
fn default_app_spec(title: Text, width: Int, height: Int) : DesktopAppSpec
  DesktopAppSpec(
    title: title,
    width: width,
    height: height,
    min_width: if width < 480: width else: 480,
    min_height: if height < 360: height else: 360,
    resizable?: true
  )
end

## Semantic UI event dispatched by `run_html_app` from rendered HTML interactions.
enum AppEvent
  AppLinkClicked(href: Text)
  AppButtonClicked(name: Text, value: Text)
  AppFormSubmitted(action: Text, method: Text, fields: Map(Text, Text))
  AppInputChanged(name: Text, value: Text)
  AppCheckboxToggled(name: Text, value: Text, checked?: Bool)
  AppKeyPressed(key: Text, modifiers: Display.Modifiers)
  AppFileDropped(path: Text)
  AppResized(width: Int, height: Int)
end

## Action returned by an app's `on_event` handler inside `run_html_app`.
enum DesktopAction(S)
  Keep(state: S)
  Update(state: S)
  SetTitle(title: Text, state: S)
  Quit(exit_code: Int, state: S)
end

fn initial_form_state(doc: Dom.Document) : (Map(Text, Text), List(Int))
  var fvals = {}
  var chks = []
  for f in Dom.forms(doc)
    for c in f.controls
      if not c.name.empty? and
        c.tag != "button" and
        c.input_type != "submit" and
        c.input_type != "checkbox" and
        c.input_type != "radio"
        fvals = fvals.set("#{c.node_id}", c.value)
      end
      if c.checked? and not chks.contains?(c.node_id)
        chks = chks.append(c.node_id)
      end
    end
  end
  (fvals, chks)
end

fn collect_form_payload(
  doc: Dom.Document,
  form_node_id: Int,
  form_values: Map(Text, Text),
  checked_boxes: List(Int),
  sub_name: Option(Text),
  sub_val: Option(Text)
) : (Text, Text, Map(Text, Text))
  var action = ""
  var method = "GET"
  var fields = {}
  for f in Dom.forms(doc)
    continue if f.form_id != form_node_id
    action = f.action
    method = f.method
    for c in f.controls
      continue if c.disabled? or c.name.empty?
      continue if c.tag == "button" or
        c.input_type == "submit" or
        c.input_type == "button" or
        c.input_type == "reset"
      if c.input_type == "checkbox" or c.input_type == "radio"
        if checked_boxes.contains?(c.node_id)
          fields = fields.set(c.name, if c.value.empty?: "on" else: c.value)
        end
      else
        val = form_values.get("#{c.node_id}") or c.value
        fields = fields.set(c.name, val)
      end
    end
    break
  end
  if sub_name is Some(sn) and not sn.empty?
    fields = fields.set(sn, sub_val or "")
  end
  (action, method, fields)
end

fn enclosing_form_node(doc: Dom.Document, node_id: Int) : Option(Int)
  var cur = Some(node_id)
  var steps = 0
  while steps < 64
    cid = case cur
      Some(id): id
      None: return None
    end
    if Dom.tag_of(doc, cid) == Some("form")
      return Some(cid)
    end
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    steps += 1
  end
  None
end

fn next_focusable_node(dl: Paint.DisplayList, cur: Option(Int), backwards?: Bool) : Option(Int)
  var ids = []
  for hr in dl.hit_regions
    if hr.kind is Paint.HitInput(name: _, input_type: _, value: _, placeholder: _) or
      hr.kind is Paint.HitCheckbox(name: _, value: _, checked?: _) or
      hr.kind is Paint.HitButton(name: _, value: _) or
      hr.kind is Paint.HitSubmit(form_node_id: _, name: _, value: _) or
      hr.kind is Paint.HitLink(href: _)
      if not ids.contains?(hr.node_id)
        ids = ids.append(hr.node_id)
      end
    end
  end
  return None if ids.empty?
  case cur
    None: if backwards?: ids.last else: ids.first
    Some(cid):
      var found_idx = -1
      var i = 0
      while i < ids.size
        if ids.get(i) == Some(cid)
          found_idx = i
          break
        end
        i += 1
      end
      if found_idx < 0
        ids.first
      else
        delta = if backwards?: ids.size - 1 else: 1
        ids.get((found_idx + delta).floor_mod(ids.size))
      end
  end
end

fn hit_region_for_node(dl: Paint.DisplayList, node_id: Int) : Option(Paint.HitRegion)
  for hr in dl.hit_regions
    return Some(hr) if hr.node_id == node_id
  end
  None
end

fn max_scroll_for(view: Session.PageView, viewport_h: Float) : Float
  max_f(view.layout.content_height - viewport_h, 0.0)
end

fn clamp_scroll(y: Float, view: Session.PageView, viewport_h: Float) : Float
  clamp_f(y, 0.0, max_scroll_for(view, viewport_h))
end

fn apply_desktop_action(
  win: Display.Window,
  act: DesktopAction(S),
  cur_html: Text,
  view_fn: fn(S) : Text,
  tab_st: Session.TabState,
  vw: Float,
  vh: Float,
  text_scale: Layout.TextMetricScale,
  focus_node: Option(Int),
  active_editor: Option(TextInputEditor)
) : (Bool, Int, S, Text, Dom.Document, Session.TabState, Option(Int), Option(TextInputEditor), Bool)
  case act
    Keep(state: st): (
      true,
      0,
      st,
      cur_html,
      Html.parse(cur_html),
      tab_st,
      focus_node,
      active_editor,
      false
    )
    Update(state: st):
      next_html = view_fn(st)
      if next_html != cur_html
        next_doc = Html.parse(next_html)
        (fvals, chks) = initial_form_state(next_doc)
        var next_st = tab_st
        next_st.html = next_html
        next_st.form_values = fvals
        next_st.checked_boxes = chks
        next_st.open_details = []
        next_st.viewport_w = vw
        next_st.viewport_h = vh
        (true, 0, st, next_html, next_doc, next_st, None, None, true)
      else
        (true, 0, st, cur_html, Html.parse(cur_html), tab_st, focus_node, active_editor, true)
      end
    SetTitle(title: ttl, state: st):
      _t = Display.set_title(win, ttl)
      next_html = view_fn(st)
      if next_html != cur_html
        next_doc = Html.parse(next_html)
        (fvals, chks) = initial_form_state(next_doc)
        var next_st = tab_st
        next_st.html = next_html
        next_st.form_values = fvals
        next_st.checked_boxes = chks
        next_st.open_details = []
        next_st.viewport_w = vw
        next_st.viewport_h = vh
        (true, 0, st, next_html, next_doc, next_st, None, None, true)
      else
        _ts = text_scale
        (true, 0, st, cur_html, Html.parse(cur_html), tab_st, focus_node, active_editor, true)
      end
    Quit(exit_code: code, state: st): (
      false,
      code,
      st,
      cur_html,
      Html.parse(cur_html),
      tab_st,
      focus_node,
      active_editor,
      false
    )
  end
end

## Opens a native HTML/CSS desktop window and dispatches UI events into `on_event`.
fn run_html_app(
  display: Display,
  spec: DesktopAppSpec,
  initial: S,
  view: fn(S) : Text,
  on_event: fn(S, AppEvent) : DesktopAction(S)
) : Result((Int, S), Display.DisplayError)
  win_spec = Display.WindowSpec(
    title: spec.title,
    width: spec.width,
    height: spec.height,
    min_width: spec.min_width,
    min_height: spec.min_height,
    resizable?: spec.resizable?
  )
  win = try Display.open(display, win_spec)
  text_scale = calibrate_window_metrics(win)
  var app_state = initial
  var vw = spec.width.to_float
  var vh = spec.height.to_float
  var cur_html = view(app_state)
  var cur_doc = Html.parse(cur_html)
  (init_vals, init_chks) = initial_form_state(cur_doc)
  var tab_st = (Session.default_tab(vw, vh)).state
  tab_st.html = cur_html
  tab_st.form_values = init_vals
  tab_st.checked_boxes = init_chks
  var page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
  var scroll_y = 0.0
  var focus_node = None
  var active_editor = None
  var cache = empty_image_cache()
  var last_cursor = Display.CursorDefault
  var running? = true
  var dirty? = true
  var exit_code = 0

  while running?
    if dirty?
      (cmds, next_cache) = paint_to_display_cmds(
        page_view.display_list,
        0.0,
        0.0,
        scroll_y,
        vw,
        vh,
        cache,
        focus_node,
        active_editor
      )
      cache = next_cache
      case Display.present(win, cmds)
        Ok(_): Unit
        Error(err):
          Display.close(win)
          return Error(err)
      end
      dirty? = false
    end

    events = case Display.poll_events(win, 16.milliseconds)
      Ok(evs): evs
      Error(Display.DisplayClosed):
        running? = false
        []
      Error(err):
        Display.close(win)
        return Error(err)
    end

    for ev in events
      break if not running?
      case ev
        Display.CloseRequested: running? = false
        Display.RedrawRequested: dirty? = true
        Display.FocusChanged(focused?: _): Unit
        Display.Resized(width: w, height: h, scale: _):
          vw = max_f(w.to_float, 120.0)
          vh = max_f(h.to_float, 120.0)
          tab_st.viewport_w = vw
          tab_st.viewport_h = vh
          act = on_event(app_state, AppResized(width: w, height: h))
          (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, _) = apply_desktop_action(
            win,
            act,
            cur_html,
            view,
            tab_st,
            vw,
            vh,
            text_scale,
            focus_node,
            active_editor
          )
          running? = cont?
          exit_code = ecode
          app_state = nstate
          cur_html = nhtml
          cur_doc = if nhtml == tab_st.html: cur_doc else: ndoc
          tab_st = nst
          focus_node = nfocus
          active_editor = ned
          page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
          scroll_y = clamp_scroll(scroll_y, page_view, vh)
          dirty? = true
        Display.MouseMove(x: mx, y: my, modifiers: _):
          next_cur = cursor_for_hit(hit_test(page_view.display_list, mx, my, scroll_y))
          if next_cur != last_cursor
            last_cursor = next_cur
            _sc = Display.set_cursor(win, next_cur)
          end
        Display.MouseUp(x: _, y: _, button: _, modifiers: _): Unit
        Display.Scroll(dx: _, dy: dy, modifiers: _):
          next_sy = clamp_scroll(scroll_y - dy * 36.0, page_view, vh)
          if next_sy != scroll_y
            scroll_y = next_sy
            dirty? = true
          end
        Display.MouseDown(x: mx, y: my, button: btn, modifiers: _):
          if btn == Display.MouseLeft
            case hit_test(page_view.display_list, mx, my, scroll_y)
              None:
                if focus_node is Some(_)
                  focus_node = None
                  active_editor = None
                  dirty? = true
                end
              Some(hr):
                case hr.kind
                  Paint.HitLink(href: href):
                    focus_node = None
                    active_editor = None
                    act = on_event(app_state, AppLinkClicked(href: href))
                    (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, _) = apply_desktop_action(
                      win,
                      act,
                      cur_html,
                      view,
                      tab_st,
                      vw,
                      vh,
                      text_scale,
                      focus_node,
                      active_editor
                    )
                    running? = cont?
                    exit_code = ecode
                    app_state = nstate
                    if nhtml != cur_html
                      cur_html = nhtml
                      cur_doc = ndoc
                      scroll_y = 0.0
                    end
                    tab_st = nst
                    focus_node = nfocus
                    active_editor = ned
                    page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    scroll_y = clamp_scroll(scroll_y, page_view, vh)
                    dirty? = true
                  Paint.HitButton(name: bname, value: bval):
                    focus_node = Some(hr.node_id)
                    active_editor = None
                    act = on_event(app_state, AppButtonClicked(name: bname, value: bval))
                    (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
                      win,
                      act,
                      cur_html,
                      view,
                      tab_st,
                      vw,
                      vh,
                      text_scale,
                      focus_node,
                      active_editor
                    )
                    running? = cont?
                    exit_code = ecode
                    app_state = nstate
                    if nhtml != cur_html
                      cur_html = nhtml
                      cur_doc = ndoc
                      scroll_y = 0.0
                    end
                    tab_st = nst
                    focus_node = nfocus
                    active_editor = ned
                    if ch? or nhtml != tab_st.html
                      page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    end
                    scroll_y = clamp_scroll(scroll_y, page_view, vh)
                    dirty? = true
                  Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
                    focus_node = Some(hr.node_id)
                    active_editor = None
                    (act_url, method, fields) = collect_form_payload(
                      cur_doc,
                      fid,
                      tab_st.form_values,
                      tab_st.checked_boxes,
                      Some(sname),
                      Some(sval)
                    )
                    act = on_event(
                      app_state,
                      AppFormSubmitted(action: act_url, method: method, fields: fields)
                    )
                    (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, _) = apply_desktop_action(
                      win,
                      act,
                      cur_html,
                      view,
                      tab_st,
                      vw,
                      vh,
                      text_scale,
                      focus_node,
                      active_editor
                    )
                    running? = cont?
                    exit_code = ecode
                    app_state = nstate
                    if nhtml != cur_html
                      cur_html = nhtml
                      cur_doc = ndoc
                      scroll_y = 0.0
                    end
                    tab_st = nst
                    focus_node = nfocus
                    active_editor = ned
                    page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    scroll_y = clamp_scroll(scroll_y, page_view, vh)
                    dirty? = true
                  Paint.HitCheckbox(name: cname, value: cval, checked?: _):
                    focus_node = Some(hr.node_id)
                    active_editor = None
                    now_chk? = not tab_st.checked_boxes.contains?(hr.node_id)
                    if now_chk?
                      tab_st.checked_boxes = tab_st.checked_boxes.append(hr.node_id)
                    else
                      tab_st.checked_boxes = tab_st.checked_boxes.filter(
                        fn(id) id != hr.node_id end
                      )
                    end
                    page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    act = on_event(
                      app_state,
                      AppCheckboxToggled(name: cname, value: cval, checked?: now_chk?)
                    )
                    (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
                      win,
                      act,
                      cur_html,
                      view,
                      tab_st,
                      vw,
                      vh,
                      text_scale,
                      focus_node,
                      active_editor
                    )
                    running? = cont?
                    exit_code = ecode
                    app_state = nstate
                    if nhtml != cur_html
                      cur_html = nhtml
                      cur_doc = ndoc
                    end
                    tab_st = nst
                    focus_node = nfocus
                    active_editor = ned
                    if ch?
                      page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    end
                    dirty? = true
                  Paint.HitToggleDetails(details_node_id: did, open?: _):
                    focus_node = Some(hr.node_id)
                    active_editor = None
                    if tab_st.open_details.contains?(did)
                      tab_st.open_details = tab_st.open_details.filter(fn(id) id != did end)
                    else
                      tab_st.open_details = tab_st.open_details.append(did)
                    end
                    page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                    scroll_y = clamp_scroll(scroll_y, page_view, vh)
                    dirty? = true
                  Paint.HitInput(name: _, input_type: _, value: iv, placeholder: _):
                    cur_v = tab_st.form_values.get("#{hr.node_id}") or iv
                    focus_node = Some(hr.node_id)
                    active_editor = Some(editor_from_text(cur_v))
                    dirty? = true
                end
            end
          end
        Display.TextInput(text: raw_txt):
          case (focus_node, active_editor)
            (Some(fnid), Some(ed)):
              (next_ed, out) = editor_handle_text_input(ed, raw_txt)
              if out == EditorChanged
                active_editor = Some(next_ed)
                tab_st.form_values = tab_st.form_values.set("#{fnid}", next_ed.text)
                page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                if hit_region_for_node(page_view.display_list, fnid) is Some(hr)
                  iname = case hr.kind
                    Paint.HitInput(name: n, input_type: _, value: _, placeholder: _): n
                    Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint
                      .HitButton(name: _, value: _) | Paint.HitSubmit(
                        form_node_id: _,
                        name: _,
                        value: _
                      ) | Paint.HitToggleDetails(details_node_id: _, open?: _): ""
                  end
                  act = on_event(app_state, AppInputChanged(name: iname, value: next_ed.text))
                  (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
                    win,
                    act,
                    cur_html,
                    view,
                    tab_st,
                    vw,
                    vh,
                    text_scale,
                    focus_node,
                    active_editor
                  )
                  running? = cont?
                  exit_code = ecode
                  app_state = nstate
                  if nhtml != cur_html
                    cur_html = nhtml
                    cur_doc = ndoc
                  end
                  tab_st = nst
                  focus_node = nfocus
                  active_editor = ned
                  if ch?
                    page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                  end
                end
                dirty? = true
              end
            (_, _): Unit
          end
        Display.KeyDown(key: k, modifiers: mods, repeat?: _):
          if k == "Tab"
            next_nid = next_focusable_node(page_view.display_list, focus_node, mods.shift?)
            focus_node = next_nid
            active_editor = case next_nid
              Some(nid):
                case hit_region_for_node(page_view.display_list, nid)
                  Some(hr):
                    case hr.kind
                      Paint.HitInput(name: _, input_type: _, value: iv, placeholder: _): Some(
                        editor_from_text(tab_st.form_values.get("#{nid}") or iv)
                      )
                      Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint
                        .HitButton(name: _, value: _) | Paint.HitSubmit(
                          form_node_id: _,
                          name: _,
                          value: _
                        ) | Paint.HitToggleDetails(details_node_id: _, open?: _): None
                    end
                  None: None
                end
              None: None
            end
            dirty? = true
          else if focus_node is Some(fnid) and active_editor is Some(ed)
            (next_ed, out) = editor_handle_key(win, ed, k, mods)
            case out
              EditorChanged:
                active_editor = Some(next_ed)
                tab_st.form_values = tab_st.form_values.set("#{fnid}", next_ed.text)
                page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                dirty? = true
              EditorUnchanged:
                if next_ed != ed
                  active_editor = Some(next_ed)
                  dirty? = true
                end
              EditorCancelled:
                focus_node = None
                active_editor = None
                dirty? = true
              EditorSubmitted:
                if enclosing_form_node(cur_doc, fnid) is Some(fid)
                  (act_url, method, fields) = collect_form_payload(
                    cur_doc,
                    fid,
                    tab_st.form_values,
                    tab_st.checked_boxes,
                    None,
                    None
                  )
                  act = on_event(
                    app_state,
                    AppFormSubmitted(action: act_url, method: method, fields: fields)
                  )
                  (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, _) = apply_desktop_action(
                    win,
                    act,
                    cur_html,
                    view,
                    tab_st,
                    vw,
                    vh,
                    text_scale,
                    focus_node,
                    active_editor
                  )
                  running? = cont?
                  exit_code = ecode
                  app_state = nstate
                  if nhtml != cur_html
                    cur_html = nhtml
                    cur_doc = ndoc
                    scroll_y = 0.0
                  end
                  tab_st = nst
                  focus_node = nfocus
                  active_editor = ned
                  page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
                  scroll_y = clamp_scroll(scroll_y, page_view, vh)
                  dirty? = true
                end
            end
          else
            step = if k == "PageDown"
              vh * 0.85
            else if k == "PageUp"
              0.0 - vh * 0.85
            else if k == "ArrowDown"
              48.0
            else if k == "ArrowUp"
              0.0 - 48.0
            else if k == "Home"
              0.0 - scroll_y
            else if k == "End"
              max_scroll_for(page_view, vh)
            else
              0.0
            end
            if step != 0.0
              next_sy = clamp_scroll(scroll_y + step, page_view, vh)
              if next_sy != scroll_y
                scroll_y = next_sy
                dirty? = true
              end
            end
            act = on_event(app_state, AppKeyPressed(key: k, modifiers: mods))
            (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
              win,
              act,
              cur_html,
              view,
              tab_st,
              vw,
              vh,
              text_scale,
              focus_node,
              active_editor
            )
            running? = cont?
            exit_code = ecode
            app_state = nstate
            if nhtml != cur_html
              cur_html = nhtml
              cur_doc = ndoc
              scroll_y = 0.0
            end
            tab_st = nst
            focus_node = nfocus
            active_editor = ned
            if ch?
              page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
              scroll_y = clamp_scroll(scroll_y, page_view, vh)
              dirty? = true
            end
          end
        Display.KeyUp(key: _, modifiers: _): Unit
        Display.FileDropped(path: fpath):
          act = on_event(app_state, AppFileDropped(path: fpath))
          (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
            win,
            act,
            cur_html,
            view,
            tab_st,
            vw,
            vh,
            text_scale,
            focus_node,
            active_editor
          )
          running? = cont?
          exit_code = ecode
          app_state = nstate
          if nhtml != cur_html
            cur_html = nhtml
            cur_doc = ndoc
            scroll_y = 0.0
          end
          tab_st = nst
          focus_node = nfocus
          active_editor = ned
          if ch?
            page_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
            scroll_y = clamp_scroll(scroll_y, page_view, vh)
            dirty? = true
          end
      end
    end
  end

  Display.close(win)
  Ok((exit_code, app_state))
end

fn rerender_arvo(b: Arvo.ArvoBrowser, text_scale: Layout.TextMetricScale) : Arvo.ArvoBrowser
  var out = b
  out.view = Session.render_with_doc_metrics(b.view.state, b.view.doc, text_scale)
  out
end

## Runs an interactive in-process Arvo web app inside a native `Display` window.
fn run_arvo_app(display: Display, spec: DesktopAppSpec, app: ApiTest.App, start_path: Text) : Result(
  (Int, Arvo.ArvoBrowser),
  Display.DisplayError
)
  win_spec = Display.WindowSpec(
    title: spec.title,
    width: spec.width,
    height: spec.height,
    min_width: spec.min_width,
    min_height: spec.min_height,
    resizable?: spec.resizable?
  )
  win = try Display.open(display, win_spec)
  text_scale = calibrate_window_metrics(win)
  var vw = spec.width.to_float
  var vh = spec.height.to_float
  init_b = Arvo.with_viewport(Arvo.new(), vw, vh)
  var browser = case Arvo.visit(init_b, app, start_path)
    Ok(b1): rerender_arvo(b1, text_scale)
    Error(_): rerender_arvo(init_b, text_scale)
  end
  page_t = Arvo.title(browser)
  if not page_t.empty?
    _st = Display.set_title(win, page_t)
  end
  var scroll_y = 0.0
  var focus_node = None
  var active_editor = None
  var cache = empty_image_cache()
  var last_cursor = Display.CursorDefault
  var running? = true
  var dirty? = true

  while running?
    if dirty?
      (cmds, next_cache) = paint_to_display_cmds(
        browser.view.display_list,
        0.0,
        0.0,
        scroll_y,
        vw,
        vh,
        cache,
        focus_node,
        active_editor
      )
      cache = next_cache
      case Display.present(win, cmds)
        Ok(_): Unit
        Error(err):
          Display.close(win)
          return Error(err)
      end
      dirty? = false
    end

    events = case Display.poll_events(win, 16.milliseconds)
      Ok(evs): evs
      Error(Display.DisplayClosed):
        running? = false
        []
      Error(err):
        Display.close(win)
        return Error(err)
    end

    for ev in events
      break if not running?
      case ev
        Display.CloseRequested: running? = false
        Display.RedrawRequested: dirty? = true
        Display.FocusChanged(focused?: _): Unit
        Display.FileDropped(path: _): Unit
        Display.KeyUp(key: _, modifiers: _): Unit
        Display.Resized(width: w, height: h, scale: _):
          vw = max_f(w.to_float, 120.0)
          vh = max_f(h.to_float, 120.0)
          browser = rerender_arvo(Arvo.with_viewport(browser, vw, vh), text_scale)
          scroll_y = clamp_scroll(scroll_y, browser.view, vh)
          dirty? = true
        Display.MouseMove(x: mx, y: my, modifiers: _):
          next_cur = cursor_for_hit(hit_test(browser.view.display_list, mx, my, scroll_y))
          if next_cur != last_cursor
            last_cursor = next_cur
            _sc = Display.set_cursor(win, next_cur)
          end
        Display.MouseUp(x: _, y: _, button: _, modifiers: _): Unit
        Display.Scroll(dx: _, dy: dy, modifiers: _):
          next_sy = clamp_scroll(scroll_y - dy * 36.0, browser.view, vh)
          if next_sy != scroll_y
            scroll_y = next_sy
            dirty? = true
          end
        Display.MouseDown(x: mx, y: my, button: btn, modifiers: _):
          if btn == Display.MouseLeft
            case hit_test(browser.view.display_list, mx, my, scroll_y)
              None:
                focus_node = None
                active_editor = None
                dirty? = true
              Some(hr):
                if hr.kind is Paint.HitInput(name: _, input_type: _, value: iv, placeholder: _)
                  cur_v = browser.view.state.form_values.get("#{hr.node_id}") or iv
                  focus_node = Some(hr.node_id)
                  active_editor = Some(editor_from_text(cur_v))
                  dirty? = true
                else
                  focus_node = None
                  active_editor = None
                  prev_url = Arvo.url(browser)
                  case Arvo.click_at(browser, app, mx, my + scroll_y)
                    Ok(nb):
                      browser = rerender_arvo(nb, text_scale)
                      if Arvo.url(browser) != prev_url
                        scroll_y = 0.0
                        nt = Arvo.title(browser)
                        if not nt.empty?
                          _t = Display.set_title(win, nt)
                        end
                      else
                        scroll_y = clamp_scroll(scroll_y, browser.view, vh)
                      end
                    Error(_): Unit
                  end
                  dirty? = true
                end
            end
          end
        Display.TextInput(text: raw_txt):
          case (focus_node, active_editor)
            (Some(fnid), Some(ed)):
              (next_ed, out) = editor_handle_text_input(ed, raw_txt)
              if out == EditorChanged
                active_editor = Some(next_ed)
                var cur_b = browser
                cur_b.view = Session.set_input_value(browser.view, fnid, next_ed.text)
                browser = rerender_arvo(cur_b, text_scale)
                dirty? = true
              end
            (_, _): Unit
          end
        Display.KeyDown(key: k, modifiers: mods, repeat?: _):
          if focus_node is Some(fnid) and active_editor is Some(ed)
            (next_ed, out) = editor_handle_key(win, ed, k, mods)
            case out
              EditorChanged:
                active_editor = Some(next_ed)
                var cur_b = browser
                cur_b.view = Session.set_input_value(browser.view, fnid, next_ed.text)
                browser = rerender_arvo(cur_b, text_scale)
                dirty? = true
              EditorUnchanged:
                if next_ed != ed
                  active_editor = Some(next_ed)
                  dirty? = true
                end
              EditorCancelled:
                focus_node = None
                active_editor = None
                dirty? = true
              EditorSubmitted:
                case Arvo.press_key(browser, app, "Enter")
                  Ok(nb):
                    browser = rerender_arvo(nb, text_scale)
                    scroll_y = 0.0
                    focus_node = None
                    active_editor = None
                    nt = Arvo.title(browser)
                    if not nt.empty?
                      _t = Display.set_title(win, nt)
                    end
                    dirty? = true
                  Error(_): Unit
                end
            end
          else
            case Arvo.press_key(browser, app, k)
              Ok(nb):
                browser = rerender_arvo(nb, text_scale)
                dirty? = true
              Error(_): Unit
            end
          end
      end
    end
  end

  Display.close(win)
  Ok((0, browser))
end

test "paint_to_display_cmds translates all PaintCmd variants, caches images, and renders PNG"
  raw_rgba = Bytes.from_hex("ff0000ff00ff00ff") or stop "rgba"
  img_b64 = Png.rgba_to_base64(raw_rgba)
  dl = Paint.DisplayList(
    width: 320.0,
    height: 180.0,
    bg_color: "#f8fafc",
    commands: [
      Paint.FillRect(x: 8.0, y: 8.0, w: 300.0, h: 160.0, color: "#ffffff", radius: 8.0),
      Paint.BoxShadow(
        x: 8.0,
        y: 8.0,
        w: 300.0,
        h: 160.0,
        radius: 8.0,
        dx: 0.0,
        dy: 4.0,
        blur: 10.0,
        color: "rgba(15, 23, 42, 0.2)"
      ),
      Paint.FillLinearGradient(
        x: 16.0,
        y: 16.0,
        w: 280.0,
        h: 36.0,
        radius: 6.0,
        angle_deg: 90.0,
        stops: [(0.0, "#1e293b"), (1.0, "#0284c7")]
      ),
      Paint.StrokeRect(
        x: 8.0,
        y: 8.0,
        w: 300.0,
        h: 160.0,
        color: "#cbd5e1",
        line_width: 1.0,
        radius: 8.0
      ),
      Paint.DrawText(
        x: 24.0,
        y: 24.0,
        text: "Mobrowse Desktop",
        color: "#ffffff",
        font_size: 16.0,
        bold?: true,
        italic?: false,
        monospace?: false,
        underline?: false
      ),
      Paint.DrawLine(x1: 16.0, y1: 64.0, x2: 296.0, y2: 64.0, color: "#94a3b8", line_width: 1.0),
      Paint.PushClip(x: 16.0, y: 70.0, w: 280.0, h: 90.0, radius: 4.0),
      Paint.PushOpacity(alpha: 0.9),
      Paint.FillCircle(cx: 40.0, cy: 100.0, r: 14.0, color: "#0ea5e9"),
      Paint.StrokeCircle(cx: 80.0, cy: 100.0, r: 14.0, color: "#0369a1", line_width: 2.0),
      Paint.DrawPolyline(
        points: [(110.0, 90.0), (140.0, 110.0), (170.0, 88.0)],
        fill_color: Some("#bae6fd"),
        stroke_color: Some("#0284c7"),
        line_width: 2.0,
        closed?: true
      ),
      Paint.DrawImage(
        x: 190.0,
        y: 84.0,
        w: 40.0,
        h: 20.0,
        img_w: 2,
        img_h: 1,
        rgba_b64: img_b64,
        alt: "sample"
      ),
      Paint.PopOpacity,
      Paint.PopClip
    ],
    hit_regions: [
      Paint.HitRegion(
        node_id: 5,
        x: 20.0,
        y: 120.0,
        w: 180.0,
        h: 28.0,
        kind: Paint.HitInput(name: "q", input_type: "text", value: "abc", placeholder: "Search"),
        label: "Query"
      )
    ]
  )
  ed = editor_select_all(editor_from_text("abc"))
  (cmds, cache1) = paint_to_display_cmds(
    dl,
    0.0,
    40.0,
    10.0,
    320.0,
    180.0,
    empty_image_cache(),
    Some(5),
    Some(ed)
  )
  assert cache1.entries.has?(img_b64)
  assert cmds.any?(
    fn(c) c is Display.DrawImage(x: _, y: _, w: _, h: _, img_w: 2, img_h: 1, rgba: _) end
  )
  assert cmds.any?(
    fn(c) c is Display.FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: _, stops: _) end
  )

  # Second pass reuses cache and adjusts for scroll_y.
  (cmds2, cache2) = paint_to_display_cmds(dl, 0.0, 0.0, 0.0, 320.0, 180.0, cache1, None, None)
  assert cache2.entries.size == 1

  disp = Display.fake([])
  assert Display.open(disp, Display.window_spec("Paint Test", 320, 180)) is Ok(win)
  _cal = calibrate_window_metrics(win)
  assert Display.present(win, cmds2) == Ok(Unit)
  assert Display.render_png(win) is Ok(png)
  assert png.slice(0, 4).to_hex == "89504e47"
  Display.close(win)
end

test "TextInputEditor supports UTF-8 editing, selection, and clipboard operations"
  disp = Display.fake([])
  assert Display.open(disp, Display.window_spec("Editor Test", 200, 100)) is Ok(win)
  ed0 = editor_from_text("hello")
  (ed1, o1) = editor_handle_key(
    win,
    ed0,
    "a",
    Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  )
  assert o1 == EditorUnchanged
  assert editor_selected_text(ed1) == "hello"

  (ed2, o2) = editor_handle_key(
    win,
    ed1,
    "c",
    Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  )
  assert o2 == EditorUnchanged
  assert Display.clipboard_get(win) == Ok("hello")

  ed3 = editor_move_end(ed2, false)
  (ed4, o4) = editor_handle_text_input(ed3, " ☕")
  assert o4 == EditorChanged
  assert ed4.text == "hello ☕"
  ed5 = editor_backspace(ed4)
  assert ed5.text == "hello "
  (ed6, o6) = editor_handle_key(
    win,
    ed5,
    "v",
    Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false)
  )
  assert o6 == EditorChanged
  assert ed6.text == "hello hello"
  Display.close(win)
end

test "run_html_app handles input typing, form submission, and quit via Display.fake"
  events = [
    Display.MouseDown(
      x: 40.0,
      y: 32.0,
      button: Display.MouseLeft,
      modifiers: Display.no_modifiers()
    ),
    Display.TextInput(text: "world"),
    Display.KeyDown(key: "Enter", modifiers: Display.no_modifiers(), repeat?: false),
    Display.CloseRequested
  ]
  disp = Display.fake(events)
  spec = default_app_spec("HTML App", 480, 320)
  res = run_html_app(
    disp,
    spec,
    "",
    fn(last_sub)
      """
        <!doctype html>
        <html>
          <body style="margin: 0; padding: 16px;">
            <form action="/greet" method="post">
              <input type="text" name="name" value="#{last_sub}" style="width: 240px; height: 28px;" />
              <button type="submit">Go</button>
            </form>
          </body>
        </html>
      """
    end,
    fn(st, ev)
      case ev
        AppFormSubmitted(action: _, method: _, fields: flds): Update(state: flds.get("name") or st)
        AppLinkClicked(href: _) | AppButtonClicked(name: _, value: _) | AppInputChanged(
          name: _,
          value: _
        ) | AppCheckboxToggled(name: _, value: _, checked?: _) | AppKeyPressed(key: _, modifiers: _) | AppFileDropped(
          path: _
        ) | AppResized(width: _, height: _): Keep(state: st)
      end
    end
  )
  assert res == Ok((0, "world"))
end
