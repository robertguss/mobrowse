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
editor_handle_key_mode,
editor_handle_text_input,
editor_handle_text_input_mode,
CaretGeometry(..),
editor_caret_geometry,
editor_index_from_point,
editor_word_bounds_at,
editor_select_word_at,
editor_scroll_offsets,
editor_scroll_for_hit,
editor_click_index_in_hit,
EditorPaintOpts(..),
default_editor_paint_opts,
SelectPopup(..),
open_select_popup,
render_select_popup,
hit_test_select_popup,
paint_color,
calibrate_window_metrics,
paint_to_display_cmds,
paint_to_display_cmds_with_window,
paint_to_display_cmds_ex,
hit_test,
cursor_for_hit,
DesktopAppSpec(..),
default_app_spec,
DesktopAppOptions(..),
default_app_options,
AppEvent(..),
DesktopAction(..),
run_html_app,
run_html_app_with_options,
run_html_app_with_window,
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

fn filter_printable_mode(raw: Text, multiline?: Bool) : Text
  normalized = if multiline?
    raw.replace("\r\n", "\n").replace("\r", "\n")
  else
    raw
  end
  var parts = []
  for ch in utf8_char_slices(normalized)
    if ch == "\n"
      if multiline?
        parts = parts.append("\n")
      end
      continue
    end
    if ch.byte_count == 1
      b = ((ch.bytes).get(0) or 0).to_int
      continue if b < 32 or b == 127
    end
    parts = parts.append(ch)
  end
  parts.join("")
end

fn filter_printable_text(raw: Text) : Text
  filter_printable_mode(raw, false)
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

## Inserts `inserted` at the caret with optional multi-line `\n` retention.
fn editor_insert_mode(ed: TextInputEditor, inserted: Text, multiline?: Bool) : TextInputEditor
  clean = filter_printable_mode(inserted, multiline?)
  return ed if clean.empty?
  chars = utf8_char_slices(ed.text)
  (lo, hi) = selection_bounds(ed, chars.size)
  ins_chars = utf8_char_slices(clean)
  prefix = join_char_range(chars, 0, lo)
  suffix = join_char_range(chars, hi, chars.size)
  next_cursor = lo + ins_chars.size
  TextInputEditor(text: "#{prefix}#{clean}#{suffix}", cursor: next_cursor, anchor: next_cursor)
end

## Inserts `inserted` at the caret, replacing any active selection.
fn editor_insert(ed: TextInputEditor, inserted: Text) : TextInputEditor
  editor_insert_mode(ed, inserted, false)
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

fn editor_line_bounds(chars: List(Text)) : List((Int, Int))
  var out = []
  var start = 0
  var i = 0
  while i < chars.size
    if chars.get(i) == Some("\n")
      out = out.append((start, i))
      start = i + 1
    end
    i += 1
  end
  out.append((start, chars.size))
end

fn editor_line_col_at(chars: List(Text), pos: Int) : (Int, Int, Int, Int)
  c = clamp_i(pos, 0, chars.size)
  bounds = editor_line_bounds(chars)
  var idx = 0
  for (ls, le) in bounds
    if c >= ls and c <= le
      return (idx, c - ls, ls, le)
    end
    idx += 1
  end
  (0, c, 0, chars.size)
end

fn editor_move_vertical(ed: TextInputEditor, delta_lines: Int, extend_sel?: Bool) : TextInputEditor
  chars = utf8_char_slices(ed.text)
  bounds = editor_line_bounds(chars)
  (line_idx, col, _, _) = editor_line_col_at(chars, ed.cursor)
  target_idx = clamp_i(line_idx + delta_lines, 0, bounds.size - 1)
  (ls, le) = bounds.get(target_idx) or (0, chars.size)
  target_pos = clamp_i(ls + col, ls, le)
  editor_move_to(ed, target_pos, extend_sel?)
end

fn editor_move_home_mode(ed: TextInputEditor, extend_sel?: Bool, multiline?: Bool) : TextInputEditor
  if not multiline?
    return editor_move_home(ed, extend_sel?)
  end
  chars = utf8_char_slices(ed.text)
  (_, _, ls, _) = editor_line_col_at(chars, ed.cursor)
  editor_move_to(ed, ls, extend_sel?)
end

fn editor_move_end_mode(ed: TextInputEditor, extend_sel?: Bool, multiline?: Bool) : TextInputEditor
  if not multiline?
    return editor_move_end(ed, extend_sel?)
  end
  chars = utf8_char_slices(ed.text)
  (_, _, _, le) = editor_line_col_at(chars, ed.cursor)
  editor_move_to(ed, le, extend_sel?)
end

## Handles `Display.KeyDown` with explicit single-line vs multi-line `<textarea>` mode.
fn editor_handle_key_mode(
  win: Display.Window,
  ed: TextInputEditor,
  key: Text,
  mods: Display.Modifiers,
  multiline?: Bool
) : (TextInputEditor, EditorOutcome)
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
          next_ed = editor_insert_mode(ed, clip, multiline?)
          changed? = next_ed.text != ed.text
          (next_ed, if changed?: EditorChanged else: EditorUnchanged)
        Error(_): (ed, EditorUnchanged)
      end
    end
  end

  if key == "Enter"
    if multiline? and not shortcut?
      next_ed = editor_insert_mode(ed, "\n", true)
      (next_ed, EditorChanged)
    else
      (ed, EditorSubmitted)
    end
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
  else if key == "ArrowUp" and multiline?
    (editor_move_vertical(ed, -1, mods.shift?), EditorUnchanged)
  else if key == "ArrowDown" and multiline?
    (editor_move_vertical(ed, 1, mods.shift?), EditorUnchanged)
  else if key == "Home"
    (editor_move_home_mode(ed, mods.shift?, multiline?), EditorUnchanged)
  else if key == "End"
    (editor_move_end_mode(ed, mods.shift?, multiline?), EditorUnchanged)
  else
    (ed, EditorUnchanged)
  end
end

## Handles `Display.KeyDown` including selection, clipboard (Ctrl/Cmd + A/C/X/V), Enter, and Escape.
fn editor_handle_key(win: Display.Window, ed: TextInputEditor, key: Text, mods: Display.Modifiers) : (
  TextInputEditor,
  EditorOutcome
)
  editor_handle_key_mode(win, ed, key, mods, false)
end

## Handles `Display.TextInput`, inserting printable text into `ed` with optional `\n` support.
fn editor_handle_text_input_mode(ed: TextInputEditor, raw_text: Text, multiline?: Bool) : (
  TextInputEditor,
  EditorOutcome
)
  next_ed = editor_insert_mode(ed, raw_text, multiline?)
  if next_ed.text != ed.text
    (next_ed, EditorChanged)
  else
    (ed, EditorUnchanged)
  end
end

## Handles `Display.TextInput`, inserting printable text into `ed`.
fn editor_handle_text_input(ed: TextInputEditor, raw_text: Text) : (TextInputEditor, EditorOutcome)
  editor_handle_text_input_mode(ed, raw_text, false)
end

## Box-local caret line, column, and pixel offsets `(x, y)`.
struct CaretGeometry
  line: Int
  col: Int
  x: Float
  y: Float
end

fn measure_text_width(
  win_opt: Option(Display.Window),
  txt: Text,
  font_size: Float,
  monospace?: Bool
) : Float
  return 0.0 if txt.empty?
  case win_opt
    Some(win): (Display.measure_text(win, txt, font_size, false, false, monospace?)).width
    None: txt.char_count.to_float * (font_size * 0.54)
  end
end

## Computes exact caret `(line, col, x, y)` relative to the text origin inside `ed`.
fn editor_caret_geometry(
  win_opt: Option(Display.Window),
  text: Text,
  cursor: Int,
  font_size: Float,
  monospace?: Bool
) : CaretGeometry
  normalized = text.replace("\r\n", "\n").replace("\r", "\n")
  chars = utf8_char_slices(normalized)
  (line_idx, col, start_idx, _) = editor_line_col_at(chars, cursor)
  before = join_char_range(chars, start_idx, start_idx + col)
  cx = measure_text_width(win_opt, before, font_size, monospace?)
  cy = line_idx.to_float * (font_size * 1.35)
  CaretGeometry(line: line_idx, col: col, x: cx, y: cy)
end

fn editor_word_char?(ch: Text) : Bool
  return false if ch.empty?
  return true if ch.byte_count > 1
  b = ((ch.bytes).get(0) or 0).to_int
  (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95
end

fn editor_ws_char?(ch: Text) : Bool
  ch == " " or ch == "\t" or ch == "\n"
end

## Returns `[lo, hi)` UTF-8 character bounds of the word, whitespace run, or punctuation token at `index`.
fn editor_word_bounds_at(text: Text, index: Int) : (Int, Int)
  normalized = text.replace("\r\n", "\n").replace("\r", "\n")
  chars = utf8_char_slices(normalized)
  return (0, 0) if chars.empty?
  pos = clamp_i(index, 0, chars.size - 1)
  ch = chars.get(pos) or ""
  var lo = pos
  var hi = pos + 1
  if editor_word_char?(ch)
    while lo > 0 and editor_word_char?(chars.get(lo - 1) or "")
      lo -= 1
    end
    while hi < chars.size and editor_word_char?(chars.get(hi) or "")
      hi += 1
    end
  else if editor_ws_char?(ch)
    while lo > 0 and editor_ws_char?(chars.get(lo - 1) or "")
      lo -= 1
    end
    while hi < chars.size and editor_ws_char?(chars.get(hi) or "")
      hi += 1
    end
  end
  (lo, hi)
end

## Selects the entire word around character `index` (used on double-click).
fn editor_select_word_at(ed: TextInputEditor, index: Int) : TextInputEditor
  (lo, hi) = editor_word_bounds_at(ed.text, index)
  TextInputEditor(text: ed.text, cursor: hi, anchor: lo)
end

## Maps local `(local_x, local_y)` relative to text origin to the nearest UTF-8 character index.
fn editor_index_from_point(
  win_opt: Option(Display.Window),
  text: Text,
  local_x: Float,
  local_y: Float,
  font_size: Float,
  monospace?: Bool,
  multiline?: Bool
) : Int
  normalized = text.replace("\r\n", "\n").replace("\r", "\n")
  chars = utf8_char_slices(normalized)
  bounds = editor_line_bounds(chars)
  return 0 if bounds.empty?
  line_h = max_f(font_size * 1.35, 1.0)
  var li = 0
  if multiline?
    var acc_y = line_h
    while acc_y <= local_y and li + 1 < bounds.size
      acc_y += line_h
      li += 1
    end
  end
  (ls, le) = bounds.get(li) or (0, chars.size)
  return ls if local_x <= 0.0 or ls >= le
  len = le - ls
  var prev_w = 0.0
  var col = 1
  while col <= len
    seg = join_char_range(chars, ls, ls + col)
    w = measure_text_width(win_opt, seg, font_size, monospace?)
    mid = (prev_w + w) * 0.5
    return ls + col - 1 if local_x < mid
    prev_w = w
    col += 1
  end
  le
end

## Computes horizontal and vertical scroll-into-view offsets `(scroll_x, scroll_y)` keeping the caret visible.
fn editor_scroll_offsets(
  win_opt: Option(Display.Window),
  text: Text,
  cursor: Int,
  font_size: Float,
  monospace?: Bool,
  multiline?: Bool,
  box_w: Float,
  box_h: Float
) : (Float, Float)
  cg = editor_caret_geometry(win_opt, text, cursor, font_size, monospace?)
  vis_w = max_f(box_w - 16.0, 20.0)
  sx = if cg.x > vis_w: cg.x - vis_w + 8.0 else: 0.0
  line_h = max_f(font_size * 1.35, 12.0)
  vis_h = max_f(box_h - 12.0, line_h)
  sy = if multiline? and cg.y + line_h > vis_h: cg.y + line_h - vis_h else: 0.0
  (sx, sy)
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

## Active native dropdown menu overlay opened by clicking a `<select>` control.
struct SelectPopup
  node_id: Int
  name: Text
  anchor_x: Float
  anchor_y: Float
  anchor_w: Float
  anchor_h: Float
  selected_value: Text
  options: List((Text, Text, Bool))
  hover_index: Option(Int)
end

fn popup_geometry(popup: SelectPopup, win_w: Float, win_h: Float) : (
  Float,
  Float,
  Float,
  Float,
  Float
)
  row_h = 28.0
  pw = max_f(popup.anchor_w, 160.0)
  row_cnt = if popup.options.empty?: 1 else: popup.options.size
  ph = row_cnt.to_float * row_h + 8.0
  below_y = popup.anchor_y + popup.anchor_h + 2.0
  above_y = popup.anchor_y - ph - 2.0
  raw_y = if below_y + ph <= win_h - 6.0 or above_y < 6.0: below_y else: above_y
  px = clamp_f(popup.anchor_x, 4.0, max_f(win_w - pw - 4.0, 4.0))
  py = clamp_f(raw_y, 4.0, max_f(win_h - ph - 4.0, 4.0))
  (px, py, pw, ph, row_h)
end

## Opens a `SelectPopup` positioned for `hr` in window coordinates (`offset_x`, `offset_y - scroll_y`).
fn open_select_popup(
  doc: Dom.Document,
  hr: Paint.HitRegion,
  form_values: Map(Text, Text),
  offset_x: Float,
  offset_y: Float,
  scroll_y: Float
) : Option(SelectPopup)
  opts = Dom.select_options(doc, hr.node_id)
  return None if opts.empty?
  cur_val = case form_values.get("#{hr.node_id}")
    Some(v): v
    None:
      var def_v = ""
      for (ov, _, sel?) in opts
        if def_v.empty? or sel?
          def_v = ov
        end
      end
      def_v
  end
  var hover_idx = Some(0)
  var i = 0
  for (ov, _, _) in opts
    if ov == cur_val
      hover_idx = Some(i)
      break
    end
    i += 1
  end
  sname = case hr.kind
    Paint.HitInput(name: n, input_type: _, value: _, placeholder: _): n
    Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
      name: _,
      value: _
    ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
      details_node_id: _,
      open?: _
    ): ""
  end
  Some(
    SelectPopup(
      node_id: hr.node_id,
      name: sname,
      anchor_x: hr.x + offset_x,
      anchor_y: hr.y + offset_y - scroll_y,
      anchor_w: hr.w,
      anchor_h: hr.h,
      selected_value: cur_val,
      options: opts,
      hover_index: hover_idx
    )
  )
end

## Renders an open `SelectPopup` menu overlay in window coordinates.
fn render_select_popup(popup: SelectPopup, win_w: Float, win_h: Float) : List(Display.DrawCmd)
  (px, py, pw, ph, row_h) = popup_geometry(popup, win_w, win_h)
  var cmds = [
    Display.BoxShadow(
      x: px,
      y: py,
      w: pw,
      h: ph,
      radius: 6.0,
      dx: 0.0,
      dy: 4.0,
      blur: 12.0,
      color: Display.rgba(15, 23, 42, 48)
    ),
    Display.FillRect(x: px, y: py, w: pw, h: ph, color: Display.hex(0xFFFFFF), radius: 6.0),
    Display.StrokeRect(
      x: px,
      y: py,
      w: pw,
      h: ph,
      color: Display.hex(0xCBD5E1),
      line_width: 1.0,
      radius: 6.0
    ),
    Display.PushClip(
      x: px + 1.0,
      y: py + 1.0,
      w: max_f(pw - 2.0, 1.0),
      h: max_f(ph - 2.0, 1.0),
      radius: 6.0
    )
  ]
  var idx = 0
  for (opt_val, opt_lbl, _) in popup.options
    ry = py + 4.0 + idx.to_float * row_h
    sel? = opt_val == popup.selected_value
    hov? = popup.hover_index == Some(idx)
    if sel? or hov?
      bg_col = if sel?: Display.hex(0xDBEAFE) else: Display.hex(0xF1F5F9)
      cmds = cmds.append(
        Display.FillRect(
          x: px + 4.0,
          y: ry,
          w: max_f(pw - 8.0, 4.0),
          h: row_h,
          color: bg_col,
          radius: 4.0
        )
      )
    end
    lbl_text = if opt_lbl.empty?: opt_val else: opt_lbl
    shown = if sel?: "✓ #{lbl_text}" else: "  #{lbl_text}"
    cmds = cmds.append(
      Display.DrawText(
        x: px + 10.0,
        y: ry + 7.0,
        text: shown,
        color: if sel?: Display.hex(0x1E3A8A) else: Display.hex(0x0F172A),
        font_size: 13.0,
        bold?: sel?,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
    idx += 1
  end
  cmds.append(Display.PopClip)
end

## Hit-tests `(mx, my)` inside an open `SelectPopup`, returning `Some((idx, value, label))`.
fn hit_test_select_popup(popup: SelectPopup, win_w: Float, win_h: Float, mx: Float, my: Float) : Option(
  (Int, Text, Text)
)
  (px, py, pw, ph, row_h) = popup_geometry(popup, win_w, win_h)
  return None if mx < px or mx > px + pw or my < py or my > py + ph
  var idx = 0
  for (opt_val, opt_lbl, _) in popup.options
    ry = py + 4.0 + idx.to_float * row_h
    if my >= ry and my < ry + row_h
      return Some((idx, opt_val, opt_lbl))
    end
    idx += 1
  end
  None
end

fn find_input_draw_origin(dl: Paint.DisplayList, hr: Paint.HitRegion, itype: Text, raw_text: Text) : (
  Float,
  Float,
  Float,
  Bool
)
  var leading_empty = 0
  if itype == "textarea" and not raw_text.empty?
    for ln in raw_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
      if ln.empty?
        leading_empty += 1
      else
        break
      end
    end
  end
  for cmd in dl.commands
    case cmd
      Paint.DrawText(
        x: tx,
        y: ty,
        text: txt,
        color: _,
        font_size: fs,
        bold?: _,
        italic?: _,
        monospace?: mo?,
        underline?: _
      ) | Paint.DrawTextFont(
        x: tx,
        y: ty,
        text: txt,
        font_family: _,
        color: _,
        font_size: fs,
        bold?: _,
        italic?: _,
        monospace?: mo?,
        underline?: _
      ):
        if txt != "▾" and
          tx >= hr.x + 1.0 and
          tx <= hr.x + hr.w and
          ty >= hr.y + 1.0 and
          ty <= hr.y + hr.h
          oy = ty - hr.y - leading_empty.to_float * (fs * 1.35)
          return (tx - hr.x, max_f(oy, 4.0), fs, mo?)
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
  (8.0, 6.0, 14.0, false)
end

## Painting options for focused text inputs (blinking caret + inner scroll offsets).
struct EditorPaintOpts
  caret_visible?: Bool
  scroll_x: Float
  scroll_y: Float
end

## Default editor painting options (`caret_visible? = true`, `(scroll_x, scroll_y) = (0.0, 0.0)`).
fn default_editor_paint_opts() : EditorPaintOpts
  EditorPaintOpts(caret_visible?: true, scroll_x: 0.0, scroll_y: 0.0)
end

fn append_editor_overlay(
  win_opt: Option(Display.Window),
  dl: Paint.DisplayList,
  cmds_in: List(Display.DrawCmd),
  hr: Paint.HitRegion,
  fx: Float,
  fy: Float,
  ed: TextInputEditor,
  itype: Text,
  ed_opts: EditorPaintOpts
) : List(Display.DrawCmd)
  (off_x, off_y, font_sz, mono?) = find_input_draw_origin(dl, hr, itype, ed.text)
  masked = if itype == "password" and not ed.text.empty?
    "•".repeat(clamp_i(utf8_char_slices(ed.text).size, 0, 24))
  else
    ed.text.replace("\r\n", "\n").replace("\r", "\n")
  end
  chars = utf8_char_slices(masked)
  (sel_lo, sel_hi) = selection_bounds(ed, chars.size)
  line_h = font_sz * 1.35
  origin_x = fx + off_x - ed_opts.scroll_x
  origin_y = fy + off_y - ed_opts.scroll_y
  var cmds = cmds_in.append(
    Display.PushClip(
      x: fx + 1.0,
      y: fy + 1.0,
      w: max_f(hr.w - 2.0, 1.0),
      h: max_f(hr.h - 2.0, 1.0),
      radius: 2.0
    )
  )
  if (ed_opts.scroll_x > 0.0 or ed_opts.scroll_y > 0.0) and not masked.empty?
    cmds = cmds.append(
      Display.FillRect(
        x: fx + 2.0,
        y: fy + 2.0,
        w: max_f(hr.w - 4.0, 1.0),
        h: max_f(hr.h - 4.0, 1.0),
        color: Display.hex(0xFFFFFF),
        radius: 2.0
      )
    )
    var ln_idx = 0
    for (ls, le) in editor_line_bounds(chars)
      ln_txt = join_char_range(chars, ls, le)
      if not ln_txt.empty?
        cmds = cmds.append(
          Display.DrawText(
            x: origin_x,
            y: origin_y + ln_idx.to_float * line_h,
            text: ln_txt,
            color: Display.hex(0x0F172A),
            font_size: font_sz,
            bold?: false,
            italic?: false,
            monospace?: mono?,
            underline?: false
          )
        )
      end
      ln_idx += 1
    end
  end
  if sel_lo < sel_hi
    bounds = editor_line_bounds(chars)
    var li = 0
    for (ls, le) in bounds
      seg_lo = if sel_lo > ls: sel_lo else: ls
      seg_hi = if sel_hi < le: sel_hi else: le
      if seg_lo < seg_hi or (sel_lo <= le and sel_hi > le and le >= ls)
        pre = join_char_range(chars, ls, seg_lo)
        sel_seg = join_char_range(chars, seg_lo, seg_hi)
        sx = origin_x + measure_text_width(win_opt, pre, font_sz, mono?)
        sw_base = measure_text_width(win_opt, sel_seg, font_sz, mono?)
        sw = sw_base + (if sel_hi > le: font_sz * 0.35 else: 0.0)
        ly = origin_y + li.to_float * line_h - 1.0
        cmds = cmds.append(
          Display.FillRect(
            x: sx,
            y: ly,
            w: max_f(sw, 3.0),
            h: line_h,
            color: Display.rgba(37, 99, 235, 64),
            radius: 2.0
          )
        )
      end
      li += 1
    end
  end
  if ed_opts.caret_visible?
    cg = editor_caret_geometry(win_opt, masked, ed.cursor, font_sz, mono?)
    caret_x = clamp_f(origin_x + cg.x, fx + 4.0, fx + max_f(hr.w - 3.0, 4.0))
    caret_y1 = origin_y + cg.y - 1.0
    caret_y2 = caret_y1 + max_f(font_sz * 1.25, 14.0)
    cmds = cmds.append(
      Display.DrawLine(
        x1: caret_x,
        y1: caret_y1,
        x2: caret_x,
        y2: caret_y2,
        color: Display.hex(0x1E293B),
        line_width: 1.5
      )
    )
  end
  cmds.append(Display.PopClip)
end

fn paint_to_display_cmds_inner(
  win_opt: Option(Display.Window),
  dl: Paint.DisplayList,
  offset_x: Float,
  offset_y: Float,
  scroll_y: Float,
  clip_w: Float,
  clip_h: Float,
  cache: ImageCache,
  focus_node: Option(Int),
  active_editor: Option(TextInputEditor),
  ed_opts: EditorPaintOpts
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
      Paint.DrawTextFont(
        x: x,
        y: y,
        text: txt,
        font_family: ff,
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
            Display.DrawTextFont(
              x: x + dx,
              y: y + dy,
              text: txt,
              font_family: ff,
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
        cmds = append_editor_overlay(win_opt, dl, cmds, hr, fx, fy, ed, itype, ed_opts)
      end
      break
    end
  end

  cmds = cmds.append(Display.PopClip)
  (cmds, next_cache)
end

## Translates `dl` into clipped, scroll-adjusted `Display.DrawCmd`s without window text measurement.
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
  paint_to_display_cmds_inner(
    None,
    dl,
    offset_x,
    offset_y,
    scroll_y,
    clip_w,
    clip_h,
    cache,
    focus_node,
    active_editor,
    default_editor_paint_opts()
  )
end

## Translates `dl` into clipped `Display.DrawCmd`s with exact window-measured caret placement.
fn paint_to_display_cmds_with_window(
  win: Display.Window,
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
  paint_to_display_cmds_inner(
    Some(win),
    dl,
    offset_x,
    offset_y,
    scroll_y,
    clip_w,
    clip_h,
    cache,
    focus_node,
    active_editor,
    default_editor_paint_opts()
  )
end

## Translates `dl` into clipped `Display.DrawCmd`s with custom editor blink and scroll offsets.
fn paint_to_display_cmds_ex(
  win_opt: Option(Display.Window),
  dl: Paint.DisplayList,
  offset_x: Float,
  offset_y: Float,
  scroll_y: Float,
  clip_w: Float,
  clip_h: Float,
  cache: ImageCache,
  focus_node: Option(Int),
  active_editor: Option(TextInputEditor),
  ed_opts: EditorPaintOpts
) : (List(Display.DrawCmd), ImageCache)
  paint_to_display_cmds_inner(
    win_opt,
    dl,
    offset_x,
    offset_y,
    scroll_y,
    clip_w,
    clip_h,
    cache,
    focus_node,
    active_editor,
    ed_opts
  )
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

## Optional runtime extensions for `run_html_app_with_options`.
struct DesktopAppOptions
  menus: List(Display.Menu)
  tick_interval_ms: Int
  custom_fonts: List(Bytes)
end

## Default empty options matching legacy `run_html_app` behavior.
fn default_app_options() : DesktopAppOptions
  DesktopAppOptions(menus: [], tick_interval_ms: 0, custom_fonts: [])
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
  AppMenuTriggered(id: Text)
  AppTick(tick: Int)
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

fn input_name_for_hit(hr_opt: Option(Paint.HitRegion)) : Text
  case hr_opt
    Some(hr):
      case hr.kind
        Paint.HitInput(name: n, input_type: _, value: _, placeholder: _): n
        Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
          name: _,
          value: _
        ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
          details_node_id: _,
          open?: _
        ): ""
      end
    None: ""
  end
end

fn is_text_editor_hit(hr_opt: Option(Paint.HitRegion)) : Option(Text)
  case hr_opt
    Some(hr):
      case hr.kind
        Paint.HitInput(name: _, input_type: itype, value: iv, placeholder: _):
          if itype == "select" or itype == "checkbox" or itype == "radio"
            None
          else
            Some(iv)
          end
        Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
          name: _,
          value: _
        ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
          details_node_id: _,
          open?: _
        ): None
      end
    None: None
  end
end

fn is_select_hit(hr_opt: Option(Paint.HitRegion)) : Bool
  case hr_opt
    Some(hr):
      case hr.kind
        Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _): itype == "select"
        Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
          name: _,
          value: _
        ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
          details_node_id: _,
          open?: _
        ): false
      end
    None: false
  end
end

fn is_multiline_hit(hr_opt: Option(Paint.HitRegion)) : Bool
  case hr_opt
    Some(hr):
      case hr.kind
        Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _): itype == "textarea"
        Paint.HitLink(href: _) | Paint.HitCheckbox(name: _, value: _, checked?: _) | Paint.HitButton(
          name: _,
          value: _
        ) | Paint.HitSubmit(form_node_id: _, name: _, value: _) | Paint.HitToggleDetails(
          details_node_id: _,
          open?: _
        ): false
      end
    None: false
  end
end

enum PopupKeyResult
  PopupKeyUnchanged
  PopupKeyMove(popup: SelectPopup)
  PopupKeyCommit(node_id: Int, name: Text, value: Text)
  PopupKeyClose
end

fn popup_handle_key(popup: SelectPopup, key: Text) : PopupKeyResult
  return PopupKeyClose if key == "Escape"
  return PopupKeyClose if popup.options.empty?
  if key == "ArrowDown"
    cur = popup.hover_index or 0
    nxt = clamp_i(cur + 1, 0, popup.options.size - 1)
    var upd = popup
    upd.hover_index = Some(nxt)
    return PopupKeyMove(popup: upd)
  else if key == "ArrowUp"
    cur = popup.hover_index or 0
    nxt = clamp_i(cur - 1, 0, popup.options.size - 1)
    var upd = popup
    upd.hover_index = Some(nxt)
    return PopupKeyMove(popup: upd)
  else if key == "Enter" or key == " "
    idx = clamp_i(popup.hover_index or 0, 0, popup.options.size - 1)
    return case popup.options.get(idx)
      Some((opt_val, _, _)): PopupKeyCommit(
        node_id: popup.node_id,
        name: popup.name,
        value: opt_val
      )
      None: PopupKeyClose
    end
  end
  PopupKeyUnchanged
end

struct HtmlAppRuntime(S)
  win: Display.Window
  view_fn: fn(S) : Text
  on_event: fn(Display.Window, S, AppEvent) : DesktopAction(S)
  text_scale: Layout.TextMetricScale
  app_state: S
  cur_html: Text
  cur_doc: Dom.Document
  tab_st: Session.TabState
  page_view: Session.PageView
  vw: Float
  vh: Float
  scroll_y: Float
  focus_node: Option(Int)
  active_editor: Option(TextInputEditor)
  select_popup: Option(SelectPopup)
  menus: List(Display.Menu)
  open_menu_idx: Option(Int)
  dragging_editor?: Bool
  drag_hit: Option(Paint.HitRegion)
  last_click_node: Option(Int)
  last_click_x: Float
  last_click_y: Float
  last_mx: Float
  last_my: Float
  click_ticks_ago: Int
  caret_tick: Int
  tick_interval_ms: Int
  tick_accum_ms: Int
  app_tick: Int
  cache: ImageCache
  last_cursor: Display.Cursor
  running?: Bool
  dirty?: Bool
  exit_code: Int
end

fn rt_menu_bar_h(rt: HtmlAppRuntime(S)) : Float
  if rt.menus.empty?: 0.0 else: 26.0
end

fn rt_page_vh(rt: HtmlAppRuntime(S)) : Float
  max_f(rt.vh - rt_menu_bar_h(rt), 1.0)
end

fn menu_header_rects(win: Display.Window, menus: List(Display.Menu)) : List((Int, Float, Float))
  var x = 8.0
  var i = 0
  var out = []
  for m in menus
    tw = (Display.measure_text(win, m.label, 12.5, false, false, false)).width
    w = max_f(tw + 18.0, 44.0)
    out = out.append((i, x, w))
    x += w + 4.0
    i += 1
  end
  out
end

fn menu_dropdown_rect(win: Display.Window, menus: List(Display.Menu), idx: Int, vw: Float) : Option(
  (Float, Float, Float, Float)
)
  m = case menus.get(idx)
    Some(x): x
    None: return None
  end
  rects = menu_header_rects(win, menus)
  hx = case rects.get(idx)
    Some((_, rx, _)): rx
    None: 8.0
  end
  var max_w = 180.0
  var total_h = 8.0
  for item in m.items
    if item.separator?
      total_h += 9.0
    else
      label_w = (Display.measure_text(win, item.label, 12.5, false, false, false)).width
      sc_w = if item.shortcut.empty?
        0.0
      else
        (Display.measure_text(win, item.shortcut, 11.5, false, false, false)).width + 20.0
      end
      max_w = max_f(max_w, label_w + sc_w + 32.0)
      total_h += 24.0
    end
  end
  dx = clamp_f(hx, 4.0, max_f(vw - max_w - 4.0, 4.0))
  Some((dx, 26.0, max_w, total_h))
end

fn render_menu_bar_cmds(
  win: Display.Window,
  menus: List(Display.Menu),
  open_idx: Option(Int),
  vw: Float
) : List(Display.DrawCmd)
  return [] if menus.empty?
  var cmds = [
    Display.FillRect(x: 0.0, y: 0.0, w: vw, h: 26.0, color: Display.hex(0xF8FAFC), radius: 0.0),
    Display.DrawLine(
      x1: 0.0,
      y1: 25.5,
      x2: vw,
      y2: 25.5,
      color: Display.hex(0xE2E8F0),
      line_width: 1.0
    )
  ]
  rects = menu_header_rects(win, menus)
  for (i, hx, hw) in rects
    if menus.get(i) is Some(m)
      active? = open_idx == Some(i)
      if active?
        cmds = cmds.append(
          Display.FillRect(x: hx, y: 3.0, w: hw, h: 20.0, color: Display.hex(0xE2E8F0), radius: 4.0)
        )
      end
      cmds = cmds.append(
        Display.DrawText(
          x: hx + 9.0,
          y: 6.0,
          text: m.label,
          color: Display.hex(0x0F172A),
          font_size: 12.5,
          bold?: active?,
          italic?: false,
          monospace?: false,
          underline?: false
        )
      )
    end
  end
  if open_idx is Some(oidx) and menus.get(oidx) is Some(m)
    if menu_dropdown_rect(win, menus, oidx, vw) is Some((dx, dy, dw, dh))
      cmds = cmds.append(
        Display.BoxShadow(
          x: dx,
          y: dy,
          w: dw,
          h: dh,
          radius: 6.0,
          dx: 0.0,
          dy: 3.0,
          blur: 8.0,
          color: Display.rgba(15, 23, 42, 48)
        )
      ).append(
        Display.FillRect(x: dx, y: dy, w: dw, h: dh, color: Display.hex(0xFFFFFF), radius: 6.0)
      ).append(
        Display.StrokeRect(
          x: dx,
          y: dy,
          w: dw,
          h: dh,
          color: Display.hex(0xCBD5E1),
          line_width: 1.0,
          radius: 6.0
        )
      )
      var iy = dy + 4.0
      for item in m.items
        if item.separator?
          cmds = cmds.append(
            Display.DrawLine(
              x1: dx + 8.0,
              y1: iy + 4.0,
              x2: dx + dw - 8.0,
              y2: iy + 4.0,
              color: Display.hex(0xE2E8F0),
              line_width: 1.0
            )
          )
          iy += 9.0
        else
          col = if item.enabled?: Display.hex(0x0F172A) else: Display.hex(0x94A3B8)
          cmds = cmds.append(
            Display.DrawText(
              x: dx + 10.0,
              y: iy + 4.0,
              text: item.label,
              color: col,
              font_size: 12.5,
              bold?: false,
              italic?: false,
              monospace?: false,
              underline?: false
            )
          )
          if not item.shortcut.empty?
            sw = (Display.measure_text(win, item.shortcut, 11.5, false, false, false)).width
            cmds = cmds.append(
              Display.DrawText(
                x: max_f(dx + dw - sw - 10.0, dx + 12.0),
                y: iy + 5.0,
                text: item.shortcut,
                color: Display.hex(0x64748B),
                font_size: 11.5,
                bold?: false,
                italic?: false,
                monospace?: false,
                underline?: false
              )
            )
          end
          iy += 24.0
        end
      end
    end
  end
  cmds
end

enum MenuBarClick
  MenuClickHeader(index: Int)
  MenuClickItem(id: Text)
  MenuClickBackdrop
end

fn hit_test_menu_bar(
  win: Display.Window,
  menus: List(Display.Menu),
  open_idx: Option(Int),
  mx: Float,
  my: Float,
  vw: Float
) : Option(MenuBarClick)
  return None if menus.empty?
  if open_idx is Some(oidx) and menus.get(oidx) is Some(m)
    if menu_dropdown_rect(win, menus, oidx, vw) is Some((dx, dy, dw, dh))
      if mx >= dx and mx <= dx + dw and my >= dy and my <= dy + dh
        var iy = dy + 4.0
        for item in m.items
          if item.separator?
            iy += 9.0
          else
            if my >= iy and my < iy + 24.0
              if item.enabled? and not item.id.empty?
                return Some(MenuClickItem(id: item.id))
              else
                return Some(MenuClickBackdrop)
              end
            end
            iy += 24.0
          end
        end
        return Some(MenuClickBackdrop)
      end
    end
  end
  if my >= 0.0 and my < 26.0
    for (i, hx, hw) in menu_header_rects(win, menus)
      if mx >= hx and mx <= hx + hw
        return Some(MenuClickHeader(index: i))
      end
    end
    return Some(MenuClickBackdrop)
  end
  None
end

fn rt_rerender(rt: HtmlAppRuntime(S)) : HtmlAppRuntime(S)
  var out = rt
  out.page_view = Session.render_with_doc_metrics(out.tab_st, out.cur_doc, out.text_scale)
  out.scroll_y = clamp_scroll(out.scroll_y, out.page_view, rt_page_vh(out))
  out
end

fn rt_apply_action(
  rt: HtmlAppRuntime(S),
  ev: AppEvent,
  force_rerender?: Bool,
  reset_scroll_on_nav?: Bool
) : HtmlAppRuntime(S)
  act = rt.on_event(rt.win, rt.app_state, ev)
  (cont?, ecode, nstate, nhtml, ndoc, nst, nfocus, ned, ch?) = apply_desktop_action(
    rt.win,
    act,
    rt.cur_html,
    rt.view_fn,
    rt.tab_st,
    rt.vw,
    rt.vh,
    rt.text_scale,
    rt.focus_node,
    rt.active_editor
  )
  var out = rt
  html_changed? = nhtml != rt.cur_html
  out.running? = cont?
  out.exit_code = ecode
  out.app_state = nstate
  if html_changed?
    out.cur_html = nhtml
    out.cur_doc = ndoc
    out.select_popup = None
    if reset_scroll_on_nav?
      out.scroll_y = 0.0
    end
  end
  out.tab_st = nst
  out.focus_node = nfocus
  out.active_editor = ned
  if force_rerender? or ch? or html_changed?
    out = rt_rerender(out)
    out.dirty? = true
  end
  out
end

fn rt_commit_select(rt: HtmlAppRuntime(S), pid: Int, pname: Text, opt_val: Text) : HtmlAppRuntime(S)
  var out = rt
  out.tab_st.form_values = out.tab_st.form_values.set("#{pid}", opt_val)
  out.select_popup = None
  out = rt_rerender(out)
  out.dirty? = true
  rt_apply_action(out, AppInputChanged(name: pname, value: opt_val), false, false)
end

## Computes `(scroll_x, scroll_y)` keeping the active caret inside a painted page input/textarea box.
fn editor_scroll_for_hit(
  win_opt: Option(Display.Window),
  dl: Paint.DisplayList,
  hr: Paint.HitRegion,
  ed: TextInputEditor,
  itype: Text
) : (Float, Float)
  (_, _, font_sz, mono?) = find_input_draw_origin(dl, hr, itype, ed.text)
  masked = if itype == "password" and not ed.text.empty?
    "•".repeat(clamp_i(utf8_char_slices(ed.text).size, 0, 24))
  else
    ed.text
  end
  editor_scroll_offsets(win_opt, masked, ed.cursor, font_sz, mono?, itype == "textarea", hr.w, hr.h)
end

## Maps window click coordinates `(mx, my)` inside viewport `(vp_x, vp_y)` to a character index in `hr`.
fn editor_click_index_in_hit(
  win_opt: Option(Display.Window),
  dl: Paint.DisplayList,
  hr: Paint.HitRegion,
  ed: TextInputEditor,
  itype: Text,
  vp_x: Float,
  vp_y: Float,
  scroll_y: Float,
  mx: Float,
  my: Float
) : Int
  (off_x, off_y, font_sz, mono?) = find_input_draw_origin(dl, hr, itype, ed.text)
  (esx, esy) = editor_scroll_for_hit(win_opt, dl, hr, ed, itype)
  doc_x = mx - vp_x
  doc_y = my - vp_y + scroll_y
  lx = doc_x - (hr.x + off_x) + esx
  ly = doc_y - (hr.y + off_y) + esy
  masked = if itype == "password" and not ed.text.empty?
    "•".repeat(clamp_i(utf8_char_slices(ed.text).size, 0, 24))
  else
    ed.text
  end
  editor_index_from_point(win_opt, masked, lx, ly, font_sz, mono?, itype == "textarea")
end

fn rt_editor_scroll(rt: HtmlAppRuntime(S), hr: Paint.HitRegion, ed: TextInputEditor, itype: Text) : (
  Float,
  Float
)
  editor_scroll_for_hit(Some(rt.win), rt.page_view.display_list, hr, ed, itype)
end

fn rt_editor_click_index(
  rt: HtmlAppRuntime(S),
  hr: Paint.HitRegion,
  ed: TextInputEditor,
  itype: Text,
  mx: Float,
  my: Float
) : Int
  editor_click_index_in_hit(
    Some(rt.win),
    rt.page_view.display_list,
    hr,
    ed,
    itype,
    0.0,
    rt_menu_bar_h(rt),
    rt.scroll_y,
    mx,
    my
  )
end

fn rt_handle_mouse_move(rt: HtmlAppRuntime(S), mx: Float, my: Float) : HtmlAppRuntime(S)
  var out = rt
  if out.dragging_editor? and
    out.focus_node is Some(_) and
    out.active_editor is Some(ed) and
    out.drag_hit is Some(hr)
    if hr.kind is Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _)
      idx = rt_editor_click_index(out, hr, ed, itype, mx, my)
      if idx != ed.cursor
        out.active_editor = Some(TextInputEditor(text: ed.text, cursor: idx, anchor: ed.anchor))
        out.caret_tick = 0
        out.dirty? = true
      end
      return out
    end
  end
  menu_h = rt_menu_bar_h(out)
  next_cur = if hit_test_menu_bar(out.win, out.menus, out.open_menu_idx, mx, my, out.vw) is Some(_)
    Display.CursorPointer
  else if out.select_popup is Some(pop)
    case hit_test_select_popup(pop, out.vw, out.vh, mx, my)
      Some((idx, _, _)):
        if pop.hover_index != Some(idx)
          var upd = pop
          upd.hover_index = Some(idx)
          out.select_popup = Some(upd)
          out.dirty? = true
        end
        Display.CursorPointer
      None: Display.CursorDefault
    end
  else if my >= menu_h
    cursor_for_hit(hit_test(out.page_view.display_list, mx, my - menu_h, out.scroll_y))
  else
    Display.CursorDefault
  end
  if next_cur != out.last_cursor
    out.last_cursor = next_cur
    _sc = Display.set_cursor(out.win, next_cur)
  end
  out
end

fn rt_handle_mouse_down(rt: HtmlAppRuntime(S), mx: Float, my: Float, btn: Display.MouseButton) : HtmlAppRuntime(
  S
)
  return rt if btn != Display.MouseLeft
  var out = rt
  out.caret_tick = 0
  if hit_test_menu_bar(out.win, out.menus, out.open_menu_idx, mx, my, out.vw) is Some(mclick)
    return case mclick
      MenuClickHeader(index: hi):
        out.open_menu_idx = if out.open_menu_idx == Some(hi): None else: Some(hi)
        out.select_popup = None
        out.dirty? = true
        out
      MenuClickItem(id: mid):
        out.open_menu_idx = None
        out.select_popup = None
        out.dirty? = true
        rt_apply_action(out, AppMenuTriggered(id: mid), false, false)
      MenuClickBackdrop:
        out.open_menu_idx = None
        out.dirty? = true
        out
    end
  end
  if out.open_menu_idx is Some(_)
    out.open_menu_idx = None
    out.dirty? = true
  end
  menu_h = rt_menu_bar_h(out)
  if out.select_popup is Some(pop)
    return case hit_test_select_popup(pop, out.vw, out.vh, mx, my)
      Some((_, opt_val, _)): rt_commit_select(out, pop.node_id, pop.name, opt_val)
      None:
        out.select_popup = None
        out.dirty? = true
        out
    end
  end
  case hit_test(out.page_view.display_list, mx, my - menu_h, out.scroll_y)
    None:
      out.dragging_editor? = false
      out.drag_hit = None
      if out.focus_node is Some(_)
        out.focus_node = None
        out.active_editor = None
        out.dirty? = true
      end
      out
    Some(hr):
      case hr.kind
        Paint.HitLink(href: href):
          out.focus_node = None
          out.active_editor = None
          out.dragging_editor? = false
          out.dirty? = true
          rt_apply_action(out, AppLinkClicked(href: href), true, true)
        Paint.HitButton(name: bname, value: bval):
          out.focus_node = Some(hr.node_id)
          out.active_editor = None
          out.dirty? = true
          rt_apply_action(out, AppButtonClicked(name: bname, value: bval), true, true)
        Paint.HitSubmit(form_node_id: fid, name: sname, value: sval):
          out.focus_node = Some(hr.node_id)
          out.active_editor = None
          (act_url, method, fields) = collect_form_payload(
            out.cur_doc,
            fid,
            out.tab_st.form_values,
            out.tab_st.checked_boxes,
            Some(sname),
            Some(sval)
          )
          out.dirty? = true
          rt_apply_action(
            out,
            AppFormSubmitted(action: act_url, method: method, fields: fields),
            true,
            true
          )
        Paint.HitCheckbox(name: cname, value: cval, checked?: _):
          out.focus_node = Some(hr.node_id)
          out.active_editor = None
          now_chk? = not out.tab_st.checked_boxes.contains?(hr.node_id)
          out.tab_st.checked_boxes = if now_chk?
            out.tab_st.checked_boxes.append(hr.node_id)
          else
            out.tab_st.checked_boxes.filter(fn(id) id != hr.node_id end)
          end
          out = rt_rerender(out)
          out.dirty? = true
          rt_apply_action(
            out,
            AppCheckboxToggled(name: cname, value: cval, checked?: now_chk?),
            false,
            false
          )
        Paint.HitToggleDetails(details_node_id: did, open?: _):
          out.focus_node = Some(hr.node_id)
          out.active_editor = None
          out.tab_st.open_details = if out.tab_st.open_details.contains?(did)
            out.tab_st.open_details.filter(fn(id) id != did end)
          else
            out.tab_st.open_details.append(did)
          end
          out = rt_rerender(out)
          out.dirty? = true
          out
        Paint.HitInput(name: _, input_type: itype, value: iv, placeholder: _):
          out.focus_node = Some(hr.node_id)
          if itype == "select"
            out.active_editor = None
            out.dragging_editor? = false
            out.drag_hit = None
            out.select_popup = open_select_popup(
              out.cur_doc,
              hr,
              out.tab_st.form_values,
              0.0,
              menu_h,
              out.scroll_y
            )
          else
            out.select_popup = None
            cur_v = out.tab_st.form_values.get("#{hr.node_id}") or iv
            base_ed = if out.focus_node == Some(hr.node_id) and
              out.active_editor is Some(prev_ed) and
              prev_ed.text == cur_v
              prev_ed
            else
              editor_from_text(cur_v)
            end
            idx = rt_editor_click_index(out, hr, base_ed, itype, mx, my)
            dx = mx - out.last_click_x
            dy = my - out.last_click_y
            dbl? = out.last_click_node == Some(hr.node_id) and
              out.click_ticks_ago <= 18 and
              dx * dx + dy * dy <= 36.0
            next_ed = if dbl?
              editor_select_word_at(base_ed, idx)
            else
              TextInputEditor(text: cur_v, cursor: idx, anchor: idx)
            end
            out.active_editor = Some(next_ed)
            out.dragging_editor? = not dbl?
            out.drag_hit = Some(hr)
            out.last_click_node = Some(hr.node_id)
            out.last_click_x = mx
            out.last_click_y = my
            out.click_ticks_ago = 0
          end
          out.dirty? = true
          out
      end
  end
end

fn rt_commit_editor(
  rt: HtmlAppRuntime(S),
  fnid: Int,
  hr_opt: Option(Paint.HitRegion),
  next_ed: TextInputEditor
) : HtmlAppRuntime(S)
  var out = rt
  out.active_editor = Some(next_ed)
  out.tab_st.form_values = out.tab_st.form_values.set("#{fnid}", next_ed.text)
  out = rt_rerender(out)
  out.dirty? = true
  iname = input_name_for_hit(hr_opt)
  rt_apply_action(out, AppInputChanged(name: iname, value: next_ed.text), false, false)
end

fn rt_handle_text_input(rt: HtmlAppRuntime(S), raw_txt: Text) : HtmlAppRuntime(S)
  case (rt.focus_node, rt.active_editor)
    (Some(fnid), Some(ed)):
      hr_opt = hit_region_for_node(rt.page_view.display_list, fnid)
      ml? = is_multiline_hit(hr_opt)
      (next_ed, out) = editor_handle_text_input_mode(ed, raw_txt, ml?)
      if out == EditorChanged
        var nxt = rt
        nxt.caret_tick = 0
        rt_commit_editor(nxt, fnid, hr_opt, next_ed)
      else
        rt
      end
    (_, _): rt
  end
end

fn rt_handle_key_down(rt: HtmlAppRuntime(S), k: Text, mods: Display.Modifiers) : HtmlAppRuntime(S)
  var out = rt
  if out.select_popup is Some(pop)
    return case popup_handle_key(pop, k)
      PopupKeyUnchanged: out
      PopupKeyClose:
        out.select_popup = None
        out.dirty? = true
        out
      PopupKeyMove(popup: next_pop):
        out.select_popup = Some(next_pop)
        out.dirty? = true
        out
      PopupKeyCommit(node_id: pid, name: pname, value: opt_val): rt_commit_select(
        out,
        pid,
        pname,
        opt_val
      )
    end
  end
  if k == "Tab"
    next_nid = next_focusable_node(out.page_view.display_list, out.focus_node, mods.shift?)
    out.focus_node = next_nid
    out.active_editor = case next_nid
      Some(nid):
        case is_text_editor_hit(hit_region_for_node(out.page_view.display_list, nid))
          Some(iv): Some(editor_from_text(out.tab_st.form_values.get("#{nid}") or iv))
          None: None
        end
      None: None
    end
    out.dirty? = true
    return out
  end
  if out.focus_node is Some(fnid) and out.active_editor is None and (k == "Enter" or k == " ")
    hr_opt = hit_region_for_node(out.page_view.display_list, fnid)
    if is_select_hit(hr_opt) and hr_opt is Some(hr)
      out.select_popup = open_select_popup(
        out.cur_doc,
        hr,
        out.tab_st.form_values,
        0.0,
        0.0,
        out.scroll_y
      )
      out.dirty? = true
      return out
    end
  end
  if out.focus_node is Some(fnid) and out.active_editor is Some(ed)
    hr_opt = hit_region_for_node(out.page_view.display_list, fnid)
    ml? = is_multiline_hit(hr_opt)
    (next_ed, res_out) = editor_handle_key_mode(out.win, ed, k, mods, ml?)
    return case res_out
      EditorChanged: rt_commit_editor(out, fnid, hr_opt, next_ed)
      EditorUnchanged:
        if next_ed != ed
          out.active_editor = Some(next_ed)
          out.dirty? = true
        end
        out
      EditorCancelled:
        out.focus_node = None
        out.active_editor = None
        out.dirty? = true
        out
      EditorSubmitted:
        case enclosing_form_node(out.cur_doc, fnid)
          Some(fid):
            (act_url, method, fields) = collect_form_payload(
              out.cur_doc,
              fid,
              out.tab_st.form_values,
              out.tab_st.checked_boxes,
              None,
              None
            )
            rt_apply_action(
              out,
              AppFormSubmitted(action: act_url, method: method, fields: fields),
              true,
              true
            )
          None: out
        end
    end
  end
  step = if k == "PageDown"
    out.vh * 0.85
  else if k == "PageUp"
    0.0 - out.vh * 0.85
  else if k == "ArrowDown"
    48.0
  else if k == "ArrowUp"
    0.0 - 48.0
  else if k == "Home"
    0.0 - out.scroll_y
  else if k == "End"
    max_scroll_for(out.page_view, out.vh)
  else
    0.0
  end
  if step != 0.0
    next_sy = clamp_scroll(out.scroll_y + step, out.page_view, out.vh)
    if next_sy != out.scroll_y
      out.scroll_y = next_sy
      out.page_view = Session.repaint_for_scroll(out.page_view, next_sy)
      out.tab_st = out.page_view.state
      out.dirty? = true
    end
  end
  rt_apply_action(out, AppKeyPressed(key: k, modifiers: mods), false, true)
end

fn rt_step_event(rt: HtmlAppRuntime(S), ev: Display.Event) : HtmlAppRuntime(S)
  var out = rt
  case ev
    Display.CloseRequested:
      out.running? = false
      out
    Display.RedrawRequested:
      out.dirty? = true
      out
    Display.FocusChanged(focused?: _): out
    Display.Resized(width: w, height: h, scale: _):
      out.vw = max_f(w.to_float, 120.0)
      out.vh = max_f(h.to_float, 120.0)
      out.tab_st.viewport_w = out.vw
      out.tab_st.viewport_h = out.vh
      out.select_popup = None
      out.open_menu_idx = None
      out.dragging_editor? = false
      rt_apply_action(out, AppResized(width: w, height: h), true, false)
    Display.MouseMove(x: mx, y: my, modifiers: _):
      out.last_mx = mx
      out.last_my = my
      rt_handle_mouse_move(out, mx, my)
    Display.MouseUp(x: _, y: _, button: _, modifiers: _):
      out.dragging_editor? = false
      out
    Display.Scroll(dx: sdx, dy: sdy, modifiers: _):
      menu_h = rt_menu_bar_h(out)
      if out.last_my >= menu_h
        (pv_sub, moved?) = Session.scroll_container_at(
          out.page_view,
          out.last_mx,
          out.last_my - menu_h + out.scroll_y,
          0.0 - sdx * 36.0,
          0.0 - sdy * 36.0
        )
        if moved?
          out.page_view = pv_sub
          out.tab_st = pv_sub.state
          out.dirty? = true
          return out
        end
      end
      next_sy = clamp_scroll(out.scroll_y - sdy * 36.0, out.page_view, rt_page_vh(out))
      if next_sy != out.scroll_y
        out.scroll_y = next_sy
        out.page_view = Session.repaint_for_scroll(out.page_view, next_sy)
        out.tab_st = out.page_view.state
        out.dirty? = true
      end
      out
    Display.MouseDown(x: mx, y: my, button: btn, modifiers: _):
      out.last_mx = mx
      out.last_my = my
      rt_handle_mouse_down(out, mx, my, btn)
    Display.TextInput(text: raw_txt): rt_handle_text_input(out, raw_txt)
    Display.KeyDown(key: k, modifiers: mods, repeat?: _):
      out.caret_tick = 0
      rt_handle_key_down(out, k, mods)
    Display.KeyUp(key: _, modifiers: _): out
    Display.FileDropped(path: fpath): rt_apply_action(out, AppFileDropped(path: fpath), false, true)
    Display.MenuTriggered(id: mid):
      out.open_menu_idx = None
      rt_apply_action(out, AppMenuTriggered(id: mid), false, false)
  end
end

fn rt_current_editor_opts(rt: HtmlAppRuntime(S)) : EditorPaintOpts
  vis? = ((rt.caret_tick / 30) % 2) == 0
  if rt.focus_node is Some(fnid) and rt.active_editor is Some(ed)
    if hit_region_for_node(rt.page_view.display_list, fnid) is Some(hr)
      if hr.kind is Paint.HitInput(name: _, input_type: itype, value: _, placeholder: _) and
        itype != "select" and
        itype != "checkbox" and
        itype != "radio"
        (sx, sy) = rt_editor_scroll(rt, hr, ed, itype)
        return EditorPaintOpts(caret_visible?: vis?, scroll_x: sx, scroll_y: sy)
      end
    end
  end
  EditorPaintOpts(caret_visible?: vis?, scroll_x: 0.0, scroll_y: 0.0)
end

## Opens a native HTML/CSS desktop window with custom menus, fonts, ticks, and `Display.Window` access in `on_event`.
fn run_html_app_with_window(
  display: Display,
  spec: DesktopAppSpec,
  opts: DesktopAppOptions,
  initial: S,
  view: fn(S) : Text,
  on_event: fn(Display.Window, S, AppEvent) : DesktopAction(S)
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
  if not opts.menus.empty?
    _sm = Display.set_menu(win, opts.menus)
  end
  for fbytes in opts.custom_fonts
    _lf = Display.load_font(win, fbytes)
  end
  text_scale = calibrate_window_metrics(win)
  vw = spec.width.to_float
  vh = spec.height.to_float
  cur_html = view(initial)
  cur_doc = Html.parse(cur_html)
  (init_vals, init_chks) = initial_form_state(cur_doc)
  var tab_st = (Session.default_tab(vw, max_f(vh - (if opts.menus.empty?: 0.0 else: 26.0), 1.0)))
    .state
  tab_st.html = cur_html
  tab_st.form_values = init_vals
  tab_st.checked_boxes = init_chks
  init_view = Session.render_with_doc_metrics(tab_st, cur_doc, text_scale)
  var rt = HtmlAppRuntime(
    win: win,
    view_fn: view,
    on_event: on_event,
    text_scale: text_scale,
    app_state: initial,
    cur_html: cur_html,
    cur_doc: cur_doc,
    tab_st: tab_st,
    page_view: init_view,
    vw: vw,
    vh: vh,
    scroll_y: 0.0,
    focus_node: None,
    active_editor: None,
    select_popup: None,
    menus: opts.menus,
    open_menu_idx: None,
    dragging_editor?: false,
    drag_hit: None,
    last_click_node: None,
    last_click_x: 0.0,
    last_click_y: 0.0,
    last_mx: 0.0,
    last_my: 0.0,
    click_ticks_ago: 999,
    caret_tick: 0,
    tick_interval_ms: opts.tick_interval_ms,
    tick_accum_ms: 0,
    app_tick: 0,
    cache: empty_image_cache(),
    last_cursor: Display.CursorDefault,
    running?: true,
    dirty?: true,
    exit_code: 0
  )

  while rt.running?
    if rt.dirty?
      menu_h = rt_menu_bar_h(rt)
      ed_opts = rt_editor_paint_opts_wrap(rt)
      (base_cmds, next_cache) = paint_to_display_cmds_ex(
        Some(rt.win),
        rt.page_view.display_list,
        0.0,
        menu_h,
        rt.scroll_y,
        rt.vw,
        max_f(rt.vh - menu_h, 1.0),
        rt.cache,
        rt.focus_node,
        rt.active_editor,
        ed_opts
      )
      var cmds = base_cmds
      if rt.select_popup is Some(pop)
        for pcmd in render_select_popup(pop, rt.vw, rt.vh)
          cmds = cmds.append(pcmd)
        end
      end
      for mcmd in render_menu_bar_cmds(rt.win, rt.menus, rt.open_menu_idx, rt.vw)
        cmds = cmds.append(mcmd)
      end
      rt.cache = next_cache
      case Display.present(rt.win, cmds)
        Ok(_): Unit
        Error(err):
          Display.close(rt.win)
          return Error(err)
      end
      rt.dirty? = false
    end

    events = case Display.poll_events(rt.win, 16.milliseconds)
      Ok(evs): evs
      Error(Display.DisplayClosed):
        rt.running? = false
        []
      Error(err):
        Display.close(rt.win)
        return Error(err)
    end

    for ev in events
      break if not rt.running?
      rt = rt_step_event(rt, ev)
    end
    if rt.running?
      rt.click_ticks_ago += 1
      if rt.focus_node is Some(_) and rt.active_editor is Some(_)
        prev_vis? = ((rt.caret_tick / 30) % 2) == 0
        rt.caret_tick += 1
        next_vis? = ((rt.caret_tick / 30) % 2) == 0
        if prev_vis? != next_vis?
          rt.dirty? = true
        end
      end
      if rt.tick_interval_ms > 0
        rt.tick_accum_ms += 16
        if rt.tick_accum_ms >= rt.tick_interval_ms
          rt.tick_accum_ms = 0
          rt.app_tick += 1
          rt = rt_apply_action(rt, AppTick(tick: rt.app_tick), false, false)
        end
      end
    end
  end

  Display.close(rt.win)
  Ok((rt.exit_code, rt.app_state))
end

fn rt_editor_paint_opts_wrap(rt: HtmlAppRuntime(S)) : EditorPaintOpts
  rt_current_editor_opts(rt)
end

## Opens a native HTML/CSS desktop window with custom menus, fonts, and periodic tick options.
fn run_html_app_with_options(
  display: Display,
  spec: DesktopAppSpec,
  opts: DesktopAppOptions,
  initial: S,
  view: fn(S) : Text,
  on_event: fn(S, AppEvent) : DesktopAction(S)
) : Result((Int, S), Display.DisplayError)
  run_html_app_with_window(display, spec, opts, initial, view, fn(_win, s, ev) on_event(s, ev) end)
end

## Opens a native HTML/CSS desktop window and dispatches UI events into `on_event`.
fn run_html_app(
  display: Display,
  spec: DesktopAppSpec,
  initial: S,
  view: fn(S) : Text,
  on_event: fn(S, AppEvent) : DesktopAction(S)
) : Result((Int, S), Display.DisplayError)
  run_html_app_with_options(display, spec, default_app_options(), initial, view, on_event)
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
        Display.MenuTriggered(id: _): Unit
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
    ],
    scroll_regions: [],
    has_sticky?: false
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
        ) | AppResized(width: _, height: _) | AppMenuTriggered(id: _) | AppTick(tick: _): Keep(
          state: st
        )
      end
    end
  )
  assert res == Ok((0, "world"))
end

test "multiline textarea editing, pixel-exact caret geometry, and select popup overlay work end to end"
  disp = Display.fake([])
  assert Display.open(disp, Display.window_spec("Editor Multiline", 320, 200)) is Ok(win)
  nomod = Display.no_modifiers()
  ed0 = editor_from_text("iii")
  (ed1, out1) = editor_handle_key_mode(win, ed0, "Enter", nomod, true)
  assert out1 == EditorChanged
  (ed2, out2) = editor_handle_text_input_mode(ed1, "mmm", true)
  assert out2 == EditorChanged
  assert ed2.text == "iii\nmmm"

  cg_end = editor_caret_geometry(Some(win), ed2.text, ed2.cursor, 14.0, false)
  cg_narrow = editor_caret_geometry(Some(win), ed2.text, 3, 14.0, false)
  assert cg_narrow.line == 0 and cg_end.line == 1
  assert cg_end.y > 14.0
  # Proportional font width for "mmm" exceeds "iii", unlike fixed char_est.
  assert cg_end.x > cg_narrow.x

  (ed_up, _) = editor_handle_key_mode(win, ed2, "ArrowUp", nomod, true)
  assert ed_up.cursor == 3
  (ed_down, _) = editor_handle_key_mode(win, ed_up, "ArrowDown", nomod, true)
  assert ed_down.cursor == 7
  (ed_home, _) = editor_handle_key_mode(win, ed_down, "Home", nomod, true)
  assert ed_home.cursor == 4

  (_, sub_out) = editor_handle_key_mode(
    win,
    ed2,
    "Enter",
    Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false),
    true
  )
  assert sub_out == EditorSubmitted
  Display.close(win)

  app_events = [
    Display.MouseDown(x: 40.0, y: 24.0, button: Display.MouseLeft, modifiers: nomod),
    Display.KeyDown(key: "ArrowDown", modifiers: nomod, repeat?: false),
    Display.KeyDown(key: "Enter", modifiers: nomod, repeat?: false),
    Display.KeyDown(key: "Tab", modifiers: nomod, repeat?: false),
    Display.KeyDown(key: "Enter", modifiers: nomod, repeat?: false),
    Display.TextInput(text: "there"),
    Display.KeyDown(
      key: "Enter",
      modifiers: Display.Modifiers(shift?: false, ctrl?: true, alt?: false, meta?: false),
      repeat?: false
    ),
    Display.CloseRequested
  ]
  res = run_html_app(
    Display.fake(app_events),
    default_app_spec("Select+Textarea", 480, 320),
    ("", ""),
    fn(_)
      """
        <!doctype html>
        <html>
          <body style="margin: 0; padding: 10px;">
            <form action="/send">
              <select name="tone" style="display: block; width: 140px; height: 28px; margin-bottom: 10px;">
                <option value="calm">Calm</option>
                <option value="bold">Bold</option>
              </select>
              <textarea name="msg" style="display: block; width: 220px; height: 80px;">hi</textarea>
              <button type="submit">Go</button>
            </form>
          </body>
        </html>
      """
    end,
    fn(st, ev)
      case ev
        AppFormSubmitted(action: _, method: _, fields: flds): Update(
          state: (flds.get("tone") or st.0, flds.get("msg") or st.1)
        )
        AppLinkClicked(href: _) | AppButtonClicked(name: _, value: _) | AppInputChanged(
          name: _,
          value: _
        ) | AppCheckboxToggled(name: _, value: _, checked?: _) | AppKeyPressed(key: _, modifiers: _) | AppFileDropped(
          path: _
        ) | AppResized(width: _, height: _) | AppMenuTriggered(id: _) | AppTick(tick: _): Keep(
          state: st
        )
      end
    end
  )
  assert res == Ok((0, ("bold", "hi\nthere")))
end

test "editor click index, double-click word select, scroll offsets, and blinking caret"
  disp = Display.fake([])
  assert Display.open(disp, Display.window_spec("Editor UX", 360, 220)) is Ok(win)
  txt = "hello world mo"
  idx0 = editor_index_from_point(Some(win), txt, 0.0, 2.0, 14.0, true, false)
  idx_mid = editor_index_from_point(Some(win), txt, 50.0, 2.0, 14.0, true, false)
  idx_end = editor_index_from_point(Some(win), txt, 400.0, 2.0, 14.0, true, false)
  assert idx0 == 0
  assert idx_mid > 0 and idx_mid < txt.char_count
  assert idx_end == txt.char_count

  assert editor_word_bounds_at(txt, 7) == (6, 11)
  word_ed = editor_select_word_at(editor_from_text(txt), 7)
  assert word_ed.anchor == 6 and word_ed.cursor == 11
  assert editor_selected_text(word_ed) == "world"

  ml = "line1\nline2\nline3\nline4\nline5"
  (sx, sy) = editor_scroll_offsets(Some(win), ml, ml.char_count, 14.0, false, true, 160.0, 48.0)
  assert sx == 0.0
  assert sy > 0.0

  long_line = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
  (lsx, lsy) = editor_scroll_offsets(
    Some(win),
    long_line,
    long_line.char_count,
    14.0,
    true,
    false,
    120.0,
    32.0
  )
  assert lsx > 0.0 and lsy == 0.0

  doc = Html.parse(
    "<input type=\"text\" name=\"q\" value=\"hello world\" style=\"width: 200px; height: 30px;\">"
  )
  st = (Session.default_tab(360.0, 220.0)).state
  pv = Session.render_with_doc_metrics(st, doc, calibrate_window_metrics(win))
  hit = (pv.display_list.hit_regions.first) or stop "expected hit"
  (cmds_on, _) = paint_to_display_cmds_ex(
    Some(win),
    pv.display_list,
    0.0,
    0.0,
    0.0,
    360.0,
    220.0,
    empty_image_cache(),
    Some(hit.node_id),
    Some(word_ed),
    EditorPaintOpts(caret_visible?: true, scroll_x: 0.0, scroll_y: 0.0)
  )
  (cmds_off, _) = paint_to_display_cmds_ex(
    Some(win),
    pv.display_list,
    0.0,
    0.0,
    0.0,
    360.0,
    220.0,
    empty_image_cache(),
    Some(hit.node_id),
    Some(word_ed),
    EditorPaintOpts(caret_visible?: false, scroll_x: 0.0, scroll_y: 0.0)
  )
  lines_on = cmds_on.count(
    fn(c) c is Display.DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) end
  )
  lines_off = cmds_off.count(
    fn(c) c is Display.DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) end
  )
  assert lines_on == lines_off + 1
  Display.close(win)
end

test "run_html_app_with_options supports top menu bar clicks, MenuTriggered shortcuts, drag selection, and AppTick"
  nomod = Display.no_modifiers()
  menus = [
    Display.menu(
      "File",
      [
        Display.menu_item("file.open", "Open", "CmdOrCtrl+O"),
        Display.menu_item("file.quit", "Quit", "CmdOrCtrl+Q")
      ]
    )
  ]
  # Test menu click (header at x=16,y=12 -> dropdown item 1 at x=24,y=36) + drag selection + MenuTriggered.
  disp1 = Display.fake([
    Display.MouseDown(x: 16.0, y: 12.0, button: Display.MouseLeft, modifiers: nomod),
    Display.MouseDown(x: 24.0, y: 36.0, button: Display.MouseLeft, modifiers: nomod),
    Display.MenuTriggered(id: "file.quit")
  ])
  opts1 = DesktopAppOptions(menus: menus, tick_interval_ms: 0, custom_fonts: [])
  r1 = run_html_app_with_options(
    disp1,
    default_app_spec("Menu Test", 400, 240),
    opts1,
    [],
    fn(_) "<p>Hello</p>" end,
    fn(log, ev)
      case ev
        AppMenuTriggered(id: mid):
          next = log.append(mid)
          if mid == "file.quit": Quit(exit_code: 0, state: next) else: Keep(state: next)
        AppLinkClicked(href: _) | AppButtonClicked(name: _, value: _) | AppFormSubmitted(
          action: _,
          method: _,
          fields: _
        ) | AppInputChanged(name: _, value: _) | AppCheckboxToggled(name: _, value: _, checked?: _) | AppKeyPressed(
          key: _,
          modifiers: _
        ) | AppFileDropped(path: _) | AppResized(width: _, height: _) | AppTick(tick: _): Keep(
          state: log
        )
      end
    end
  )
  assert r1 == Ok((0, ["file.open", "file.quit"]))

  # Test AppTick periodic events + drag-to-select on text input.
  disp2 = Display.fake([
    Display.MouseDown(x: 22.0, y: 20.0, button: Display.MouseLeft, modifiers: nomod),
    Display.MouseMove(x: 110.0, y: 20.0, modifiers: nomod),
    Display.MouseUp(x: 110.0, y: 20.0, button: Display.MouseLeft, modifiers: nomod),
    Display.TextInput(text: "X")
  ])
  opts2 = DesktopAppOptions(menus: [], tick_interval_ms: 16, custom_fonts: [])
  r2 = run_html_app_with_options(
    disp2,
    default_app_spec("Tick+Drag", 360, 200),
    opts2,
    ("", 0),
    fn(_)
      """
        <body style="margin: 0; padding: 10px;">
          <input type="text" name="q" value="abcdef" style="width: 140px; height: 28px;" />
        </body>
      """
    end,
    fn(st, ev)
      case ev
        AppInputChanged(name: _, value: v): Update(state: (v, st.1))
        AppTick(tick: t): if t >= 5: Quit(exit_code: 0, state: (st.0, t)) else: Keep(
          state: (st.0, t)
        )
        AppLinkClicked(href: _) | AppButtonClicked(name: _, value: _) | AppFormSubmitted(
          action: _,
          method: _,
          fields: _
        ) | AppCheckboxToggled(name: _, value: _, checked?: _) | AppKeyPressed(key: _, modifiers: _) | AppFileDropped(
          path: _
        ) | AppResized(width: _, height: _) | AppMenuTriggered(id: _): Keep(state: st)
      end
    end
  )
  assert r2 is Ok((0, (replaced_txt, final_tick)))
  assert replaced_txt.contains?("X") and replaced_txt.char_count < 7
  assert final_tick == 5
end

test "run_html_app_with_window supports open_file_dialog and clipboard_set with Display.fake_with_dialogs"
  menus = [
    Display.menu(
      "File",
      [
        Display.menu_item("file.open", "Open", "CmdOrCtrl+O"),
        Display.menu_item("edit.copy", "Copy", "CmdOrCtrl+C"),
        Display.menu_item("file.quit", "Quit", "CmdOrCtrl+Q")
      ]
    )
  ]
  disp = Display.fake_with_dialogs(
    [
      Display.MenuTriggered(id: "file.open"),
      Display.MenuTriggered(id: "edit.copy"),
      Display.MenuTriggered(id: "file.quit")
    ],
    [Some("picked.modb")]
  )
  opts = DesktopAppOptions(menus: menus, tick_interval_ms: 0, custom_fonts: [])
  res = run_html_app_with_window(
    disp,
    default_app_spec("Window Callback Test", 400, 260),
    opts,
    ("", ""),
    fn(st) "<p>#{st.0} | #{st.1}</p>" end,
    fn(win, st, ev)
      case ev
        AppMenuTriggered(id: mid):
          if mid == "file.open"
            case Display.open_file_dialog(win, "Open DB", "modb")
              Ok(Some(p)): Update(state: (p, st.1))
              Ok(None) | Error(_): Keep(state: st)
            end
          else if mid == "edit.copy"
            _c = Display.clipboard_set(win, st.0)
            copied = case Display.clipboard_get(win)
              Ok(txt): txt
              Error(_): ""
            end
            Update(state: (st.0, copied))
          else if mid == "file.quit"
            Quit(exit_code: 0, state: st)
          else
            Keep(state: st)
          end
        AppLinkClicked(href: _) | AppButtonClicked(name: _, value: _) | AppFormSubmitted(
          action: _,
          method: _,
          fields: _
        ) | AppInputChanged(name: _, value: _) | AppCheckboxToggled(name: _, value: _, checked?: _) | AppKeyPressed(
          key: _,
          modifiers: _
        ) | AppFileDropped(path: _) | AppResized(width: _, height: _) | AppTick(tick: _): Keep(
          state: st
        )
      end
    end
  )
  assert res == Ok((0, ("picked.modb", "picked.modb")))
end
