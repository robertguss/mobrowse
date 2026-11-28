## Block, inline, flexbox, and table layout engine computing exact geometry boxes.
module Mobrowse.Layout
expose Rect(..),
BoxKind(..),
LayoutBox(..),
LayoutTree(..),
char_advance_em,
TextMetricScale(..),
default_text_metric_scale,
calibrate_text_metrics,
measure_text_width,
measure_text_width_scaled,
compute_layout,
compute_layout_with_forms,
compute_layout_with_assets,
compute_layout_with_state,
compute_layout_with_metrics,
box_for_node,
visible?,
overflows_viewport_x,
boxes_overlap?,
to_outline
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Style
use Mobrowse.Svg
use Unicode16

## Axis-aligned rectangle in CSS pixels.
struct Rect
  x: Float
  y: Float
  w: Float
  h: Float
end

## Kind of laid-out box.
enum BoxKind
  BoxBlock
  BoxInline
  BoxFlex
  BoxGrid
  BoxTable
  BoxTableRow
  BoxTableCell
  BoxText(text: Text)
  BoxInput(input_type: Text, name: Text, value: Text, placeholder: Text, checked?: Bool)
  BoxButton(label: Text, form_id: Option(Int), name: Text, value: Text)
  BoxImage(alt: Text, src: Text)
  BoxSvg(node_id: Int)
  BoxHr
  BoxListMarker(marker: Text)
end

## One laid-out CSS box model node (`content`, `padding_box`, `border_box`, `margin_box`).
struct LayoutBox
  id: Int
  node_id: Int
  kind: BoxKind
  content: Rect
  padding_box: Rect
  border_box: Rect
  margin_box: Rect
  children: List(Int)
end

## Complete laid-out tree for a document at a given viewport size.
struct LayoutTree
  root: Int
  viewport_w: Float
  viewport_h: Float
  content_height: Float
  boxes: List(LayoutBox)
  node_to_box: Map(Int, Int)
end

zero_edges = Style.zero_edges()

fn mk_zero_inline_edges() : ((Float, Float), (Float, Float, Float, Float))
  ((0.0, 0.0), (0.0, 0.0, 0.0, 0.0))
end

zero_inline_edges = mk_zero_inline_edges()

fn unpack_style(st: Style.ComputedStyle) : (
  (Style.Display, Css.Position, Style.BoxSizing, Bool),
  (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
  (
    (Css.Length, Css.Length),
    (Option(Css.Length), Option(Css.Length)),
    (Option(Css.Length), Option(Css.Length)),
    (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
  ),
  ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
  ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
  (
    ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
    (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
  )
)
  case st
    Style.ComputedStyle(
      display: disp,
      color: _,
      bg_color: bg_c,
      bg_gradient: _,
      bg_image_url: _,
      border_color: _,
      border_width: brd,
      border_radius: _,
      margin: mar,
      margin_left_auto?: mla?,
      margin_right_auto?: mra?,
      padding: pad,
      width: w,
      height: h,
      min_width: min_w,
      max_width: max_w,
      min_height: min_h,
      max_height: max_h,
      overflow_hidden?: ov_hid?,
      overflow_scroll?: _,
      font_size: fs,
      line_height: lh,
      bold?: b?,
      italic?: _,
      underline?: _,
      monospace?: mo?,
      font_family: _,
      text_align: ta,
      box_sizing: bs,
      flex_dir: f_dir,
      justify_content: j_cont,
      align_items: a_items,
      flex_wrap?: f_wrap?,
      gap: _,
      row_gap: rg,
      column_gap: cg,
      flex_grow: fgrow,
      flex_shrink: fshrink,
      box_shadow: _,
      grid_template_columns: gtc,
      grid_template_rows: gtr,
      grid_column: gcol,
      grid_row: grow,
      position: pos,
      top: top_l,
      right: right_l,
      bottom: bottom_l,
      left: left_l,
      z_index: _,
      opacity: _,
      white_space_pre?: wsp?,
      white_space_nowrap?: wsn?,
      text_transform: tt,
      text_overflow_ellipsis?: ellip?,
      float_mode: fm,
      clear_mode: cm,
      before_content: bc,
      after_content: ac,
      visibility_hidden?: _,
      custom_props: _
    ):
      chr? = (disp == Style.DisplayInline or disp == Style.DisplayInlineBlock) and (
        bg_c is Some(_) or
          pad.left > 0.0 or
          pad.right > 0.0 or
          pad.top > 0.0 or
          pad.bottom > 0.0 or
          brd.left > 0.0 or
          brd.right > 0.0 or
          brd.top > 0.0 or
          brd.bottom > 0.0 or
          mar.left > 0.0 or
          mar.right > 0.0
      )
      (
        (disp, pos, bs, chr?),
        (mar, pad, brd, mla?, mra?),
        ((w, h), (min_w, max_w), (min_h, max_h), (top_l, right_l, bottom_l, left_l)),
        ((fs, lh, b?, mo?), (ta, tt, wsp?, wsn?), (ov_hid?, ellip?)),
        ((fm, cm), (bc, ac)),
        (((f_dir, j_cont, a_items, f_wrap?), (rg, cg, fgrow, fshrink)), (gtc, gtr, gcol, grow))
      )
  end
end

default_lay_style = unpack_style(Style.default_style())

fn lay_style_of(
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  node_id: Int
) : (
  (Style.Display, Css.Position, Style.BoxSizing, Bool),
  (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
  (
    (Css.Length, Css.Length),
    (Option(Css.Length), Option(Css.Length)),
    (Option(Css.Length), Option(Css.Length)),
    (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
  ),
  ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
  ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
  (
    ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
    (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
  )
)
  lstyles.get(node_id) or default_lay_style
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

upper_ascii_table = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".bytes

fn capitalize_text(raw: Text) : Text
  return raw if raw.empty?
  bs = raw.bytes
  var out = []
  var cap_next? = true
  var i = 0
  while i < bs.size
    b = bs.get(i) or zero_u8
    bi = b.to_int
    if bi == 32 or bi == 9 or bi == 10 or bi == 13 or bi == 12
      cap_next? = true
      out = out.append(b)
    else
      if cap_next? and bi >= 97 and bi <= 122
        out = out.append(upper_ascii_table.get(bi - 97) or b)
      else
        out = out.append(b)
      end
      cap_next? = false
    end
    i += 1
  end
  Bytes.from_list(out).decode_utf8 or raw
end

zero_u8 = 0.to_byte or stop "layout zero_u8"

fn apply_text_transform(raw: Text, mode: Style.TextTransform) : Text
  case mode
    Style.TransformNone: raw
    Style.TransformUppercase: raw.ascii_uppercase
    Style.TransformLowercase: raw.ascii_lowercase
    Style.TransformCapitalize: capitalize_text(raw)
  end
end

## Estimates horizontal text advance width using Unicode display width and font metrics.
# Calibrated proportional ASCII advance table (codes 32..126) in em units.
fn build_ascii_advance_table() : List(Float)
  [
    0.28,
    0.30,
    0.38,
    0.58,
    0.56,
    0.86,
    0.68,
    0.24,
    0.34,
    0.34,
    0.42,
    0.58,
    0.28,
    0.34,
    0.28,
    0.34,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.56,
    0.30,
    0.30,
    0.58,
    0.58,
    0.58,
    0.50,
    0.90,
    0.68,
    0.66,
    0.68,
    0.72,
    0.62,
    0.58,
    0.74,
    0.72,
    0.30,
    0.46,
    0.66,
    0.56,
    0.86,
    0.74,
    0.76,
    0.64,
    0.76,
    0.68,
    0.62,
    0.62,
    0.72,
    0.66,
    0.94,
    0.66,
    0.64,
    0.62,
    0.34,
    0.34,
    0.34,
    0.50,
    0.54,
    0.34,
    0.54,
    0.56,
    0.50,
    0.56,
    0.54,
    0.36,
    0.56,
    0.56,
    0.26,
    0.28,
    0.52,
    0.26,
    0.84,
    0.56,
    0.56,
    0.56,
    0.56,
    0.38,
    0.48,
    0.36,
    0.56,
    0.50,
    0.76,
    0.50,
    0.50,
    0.48,
    0.36,
    0.28,
    0.36,
    0.58
  ]
end

ascii_advance_table = build_ascii_advance_table()

## Returns calibrated character advance width in `em` units for ASCII `code` (`32..126`), shared by layout and software rasterizer.
fn char_advance_em(code: Int, bold?: Bool, monospace?: Bool) : Float
  return 0.60 if monospace?
  base = if code >= 32 and code <= 126
    ascii_advance_table.get(code - 32) or 0.53
  else
    0.54
  end
  if bold?: base * 1.06 else: base
end

fn measure_text_width(text: Text, font_size: Float, bold?: Bool, monospace?: Bool) : Float
  return Unicode16.display_width(text).to_float * font_size * 0.60 if monospace?
  if text.byte_count == text.char_count and
    not text.contains?("\t") and
    not text.contains?("\n") and
    not text.contains?("\r")
    bs = text.bytes
    tbl = ascii_advance_table
    var acc = 0.0
    var i = 0
    while i < bs.size
      c = (bs.get(i) or 0).to_int
      acc += if c >= 32 and c <= 126: tbl.get(c - 32) or 0.53 else: 0.54
      i += 1
    end
    return acc * font_size * (if bold?: 1.06 else: 1.0)
  end
  cols = Unicode16.display_width(text).to_float
  factor = if bold?: 0.57 else: 0.53
  cols * font_size * factor
end

## Multipliers scaling baseline text metrics to match host font shaping.
struct TextMetricScale
  regular: Float
  bold: Float
  mono: Float
end

## Returns unscaled 1.0x text metric multipliers matching built-in layout defaults.
fn default_text_metric_scale() : TextMetricScale
  TextMetricScale(regular: 1.0, bold: 1.0, mono: 1.0)
end

fn safe_metric_ratio(measured: Float, baseline: Float) : Float
  if measured.nan? or measured.infinite? or measured <= 0.0 or baseline <= 0.0
    return 1.0
  end
  min_f(max_f(measured / baseline, 0.5), 2.5)
end

fn metric_scale_factor(scale: TextMetricScale, bold?: Bool, monospace?: Bool) : Float
  if monospace?: scale.mono else if bold?: scale.bold else: scale.regular
end

## Calibrates proportional, bold, and monospace multipliers against measured `sample` widths.
fn calibrate_text_metrics(
  sample: Text,
  font_size: Float,
  measured_regular_w: Float,
  measured_bold_w: Float,
  measured_mono_w: Float
) : TextMetricScale
  base_reg = measure_text_width(sample, font_size, false, false)
  base_bold = measure_text_width(sample, font_size, true, false)
  base_mono = measure_text_width(sample, font_size, false, true)
  TextMetricScale(
    regular: safe_metric_ratio(measured_regular_w, base_reg),
    bold: safe_metric_ratio(measured_bold_w, base_bold),
    mono: safe_metric_ratio(measured_mono_w, base_mono)
  )
end

## Measures `text` width in CSS pixels adjusted by `scale`.
fn measure_text_width_scaled(
  text: Text,
  font_size: Float,
  bold?: Bool,
  monospace?: Bool,
  scale: TextMetricScale
) : Float
  measure_text_width(text, font_size, bold?, monospace?) *
    metric_scale_factor(scale, bold?, monospace?)
end

fn state_text_scale(
  state: (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
) : TextMetricScale
  (state.3).1
end

fn resolve_length(len: Css.Length, ref_px: Float, font_size: Float) : Option(Float)
  case len
    Css.LenPx(v): Some(v)
    Css.LenEm(v): Some(v * font_size)
    Css.LenRem(v): Some(v * 16.0)
    Css.LenPercent(p): Some(ref_px * p / 100.0)
    Css.LenAuto: None
    Css.LenCalc(expr): Css.eval_calc(expr, Some(ref_px), font_size)
  end
end

fn make_boxes(content: Rect, pad: Style.Edges, brd: Style.Edges, mrg: Style.Edges) : (
  Rect,
  Rect,
  Rect
)
  pb = Rect(
    x: content.x - pad.left,
    y: content.y - pad.top,
    w: content.w + pad.left + pad.right,
    h: content.h + pad.top + pad.bottom
  )
  bb = Rect(
    x: pb.x - brd.left,
    y: pb.y - brd.top,
    w: pb.w + brd.left + brd.right,
    h: pb.h + brd.top + brd.bottom
  )
  mb = Rect(
    x: bb.x - mrg.left,
    y: bb.y - mrg.top,
    w: bb.w + mrg.left + mrg.right,
    h: bb.h + mrg.top + mrg.bottom
  )
  (pb, bb, mb)
end

fn rect_shift(r: Rect, dx: Float, dy: Float) : Rect
  case r
    Rect(x: rx, y: ry, w: rw, h: rh): Rect(x: rx + dx, y: ry + dy, w: rw, h: rh)
  end
end

fn make_box(
  id: Int,
  node_id: Int,
  kind: BoxKind,
  content: Rect,
  pad: Style.Edges,
  brd: Style.Edges,
  mrg: Style.Edges
) : LayoutBox
  (pb, bb, mb) = make_boxes(content, pad, brd, mrg)
  LayoutBox(
    id: id,
    node_id: node_id,
    kind: kind,
    content: content,
    padding_box: pb,
    border_box: bb,
    margin_box: mb,
    children: []
  )
end

fn append_boxes(dst: List(LayoutBox), src: List(LayoutBox)) : List(LayoutBox)
  return dst if src.empty?
  if dst.empty?: src else: dst.concat(src)
end

fn append_ints(dst: List(Int), src: List(Int)) : List(Int)
  return dst if src.empty?
  if dst.empty?: src else: dst.concat(src)
end

fn append_pairs(dst: List((Int, Int)), src: List((Int, Int))) : List((Int, Int))
  return dst if src.empty?
  if dst.empty?: src else: dst.concat(src)
end

fn append_rel_shifts(dst: List((Int, Float, Float)), src: List((Int, Float, Float))) : List(
  (Int, Float, Float)
)
  return dst if src.empty?
  if dst.empty?: src else: dst.concat(src)
end

fn empty_sublayout() : (
  List(LayoutBox),
  List(Int),
  List((Int, Int)),
  List(Int),
  List((Int, Float, Float))
)
  ([], [], [], [], [])
end

fn shift_subtree_offset(
  boxes: List(LayoutBox),
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  base_id: Int,
  box_id: Int,
  dx: Float,
  dy: Float,
  is_root_shift?: Bool
) : List(LayoutBox)
  return boxes if dx == 0.0 and dy == 0.0
  var bs = boxes
  var stack = [(box_id, is_root_shift?)]
  while not stack.empty?
    (cur_id, root_s?) = stack.last or (box_id, false)
    stack = stack.take(stack.size - 1)
    idx = cur_id - base_id
    if bs.get(idx) is Some(lb)
      (lb_nid, lb_kind, lb_c, lb_p, lb_b, lb_m, kids) = case lb
        LayoutBox(
          id: _,
          node_id: a,
          kind: b,
          content: c,
          padding_box: d,
          border_box: e,
          margin_box: f,
          children: g
        ): (a, b, c, d, e, f, g)
      end
      if not root_s? and (lay_style_of(lstyles, lb_nid).0).1 == Css.PosFixed
        continue
      end
      updated = LayoutBox(
        id: cur_id,
        node_id: lb_nid,
        kind: lb_kind,
        content: rect_shift(lb_c, dx, dy),
        padding_box: rect_shift(lb_p, dx, dy),
        border_box: rect_shift(lb_b, dx, dy),
        margin_box: rect_shift(lb_m, dx, dy),
        children: kids
      )
      bs = bs.set(idx, updated) or stop "layout set"
      for cid in kids
        stack = stack.append((cid, false))
      end
    end
  end
  bs
end

fn out_of_flow?(
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  node_id: Int
) : Bool
  pos = (lay_style_of(lstyles, node_id).0).1
  pos == Css.PosAbsolute or pos == Css.PosFixed
end

fn enclosing_form_id(doc: Dom.Document, node_id: Int) : Option(Int)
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

fn html_px_attr(doc: Dom.Document, node_id: Int, name: Text) : Option(Float)
  raw = (try Dom.attr(doc, node_id, name)).trim
  return None if raw.empty? or raw.ends_with?("%")
  case Css.parse_float_lenient(raw)
    Some(v): Some(max_f(v, 0.0))
    None:
      case Css.parse_length(raw)
        Some(Css.LenPx(v)): Some(max_f(v, 0.0))
        Some(_): None
        None: None
      end
  end
end

fn hidden_node?(
  doc: Dom.Document,
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  node_id: Int
) : Bool
  disp = (lay_style_of(lstyles, node_id).0).0
  return true if disp == Style.DisplayNone
  if Dom.tag_of(doc, node_id) == Some("input")
    itype = (Dom.attr(doc, node_id, "type") or "text").ascii_lowercase
    return true if itype == "hidden"
  end
  false
end

fn inline_node?(
  doc: Dom.Document,
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  node_id: Int
) : Bool
  case doc.nodes.get(node_id)
    None: false
    Some(n):
      case n.kind
        Dom.NodeText(text: _): true
        Dom.NodeComment(text: _) | Dom.NodeDocument: false
        Dom.NodeElement(tag: _, attrs: _):
          (disp, pos, _, _) = lay_style_of(lstyles, node_id).0
          return false if pos == Css.PosAbsolute or pos == Css.PosFixed
          disp == Style.DisplayInline or disp == Style.DisplayInlineBlock
      end
  end
end

fn compute_block_content_width(
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  avail_w: Float
) : Float
  ((_, _, bs, _), (mar, pad, brd, _, _), ((w_len, _), (min_w, max_w), _, _), (t_f, _, _), _, _) = lst
  (fs, _, _, _) = t_f
  h_pad = pad.left + pad.right + brd.left + brd.right
  h_mrg = mar.left + mar.right
  var w = case resolve_length(w_len, avail_w, fs)
    Some(explicit):
      if bs == Style.BorderBox
        max_f(explicit - h_pad, 0.0)
      else
        max_f(explicit, 0.0)
      end
    None: max_f(avail_w - h_pad - h_mrg, 0.0)
  end
  if max_w is Some(max_len)
    if resolve_length(max_len, avail_w, fs) is Some(mw)
      cap = if bs == Style.BorderBox: max_f(mw - h_pad, 0.0) else: max_f(mw, 0.0)
      w = min_f(w, cap)
    end
  end
  if min_w is Some(min_len)
    if resolve_length(min_len, avail_w, fs) is Some(mn)
      floor_w = if bs == Style.BorderBox: max_f(mn - h_pad, 0.0) else: max_f(mn, 0.0)
      w = max_f(w, floor_w)
    end
  end
  w
end

fn measure_button_or_input(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  node_id: Int,
  tag: Text,
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  avail_w: Float
) : (BoxKind, Float, Float)
  ((doc, _, _, _), (form_values, checked_boxes, _, (image_dims, text_scale))) = ctx
  (_, _, ((w_len, h_len), _, _, _), ((fs, _, _, _), _, _), _, _) = lst
  if tag == "input"
    itype = (Dom.attr(doc, node_id, "type") or "text").ascii_lowercase
    cname = Dom.attr(doc, node_id, "name") or ""
    cval = form_values.get(node_id) or (Dom.attr(doc, node_id, "value") or "")
    ph = Dom.attr(doc, node_id, "placeholder") or ""
    if itype == "checkbox" or itype == "radio"
      chk = if checked_boxes.has?(node_id)
        true
      else
        Dom.has_attr?(doc, node_id, "checked")
      end
      return (
        BoxInput(input_type: itype, name: cname, value: cval, placeholder: ph, checked?: chk),
        16.0,
        16.0
      )
    else if itype == "submit" or itype == "button" or itype == "reset"
      label = if cval.empty?: "Submit" else: cval
      raw_w = resolve_length(w_len, avail_w, fs) or (
        measure_text_width_scaled(label, fs, true, false, text_scale) + 24.0
      )
      w = min_f(max_f(raw_w, 48.0), max_f(avail_w, 48.0))
      h = max_f(resolve_length(h_len, avail_w, fs) or (fs * 1.4 + 12.0), 26.0)
      fid_opt = if itype == "submit": enclosing_form_id(doc, node_id) else: None
      return (BoxButton(label: label, form_id: fid_opt, name: cname, value: cval), w, h)
    else
      raw_w = resolve_length(w_len, avail_w, fs) or 220.0
      w = min_f(max_f(raw_w, 40.0), max_f(avail_w, 40.0))
      h = max_f(resolve_length(h_len, avail_w, fs) or (fs * 1.4 + 12.0), 28.0)
      return (
        BoxInput(input_type: itype, name: cname, value: cval, placeholder: ph, checked?: false),
        w,
        h
      )
    end
  else if tag == "textarea"
    cname = Dom.attr(doc, node_id, "name") or ""
    cval = form_values.get(node_id) or Dom.raw_text(doc, node_id)
    ph = Dom.attr(doc, node_id, "placeholder") or ""
    raw_w = resolve_length(w_len, avail_w, fs) or 260.0
    w = min_f(max_f(raw_w, 60.0), max_f(avail_w, 60.0))
    h = max_f(resolve_length(h_len, avail_w, fs) or 72.0, 40.0)
    return (
      BoxInput(input_type: "textarea", name: cname, value: cval, placeholder: ph, checked?: false),
      w,
      h
    )
  else if tag == "button"
    btype = (Dom.attr(doc, node_id, "type") or "submit").trim.ascii_lowercase
    cname = Dom.attr(doc, node_id, "name") or ""
    cval = Dom.attr(doc, node_id, "value") or ""
    raw_lbl = Dom.inner_text(doc, node_id)
    label = if raw_lbl.empty?: "Button" else: raw_lbl
    raw_w = resolve_length(w_len, avail_w, fs) or (
      measure_text_width_scaled(label, fs, true, false, text_scale) + 24.0
    )
    w = min_f(max_f(raw_w, 48.0), max_f(avail_w, 48.0))
    h = max_f(resolve_length(h_len, avail_w, fs) or (fs * 1.4 + 12.0), 28.0)
    fid_opt = if btype == "submit": enclosing_form_id(doc, node_id) else: None
    return (BoxButton(label: label, form_id: fid_opt, name: cname, value: cval), w, h)
  else if tag == "select"
    cname = Dom.attr(doc, node_id, "name") or ""
    opts = Dom.select_options(doc, node_id)
    chosen = case form_values.get(node_id)
      Some(fv):
        case opts.find(fn(o) o.0 == fv end)
          Some((_, lbl, _)): lbl
          None: fv
        end
      None:
        var def_lbl = ""
        for (_, lbl, sel?) in opts
          if def_lbl.empty? or sel?
            def_lbl = lbl
          end
        end
        def_lbl
    end
    raw_w = resolve_length(w_len, avail_w, fs) or 180.0
    w = min_f(max_f(raw_w, 60.0), max_f(avail_w, 60.0))
    h = max_f(resolve_length(h_len, avail_w, fs) or 30.0, 26.0)
    return (
      BoxInput(input_type: "select", name: cname, value: chosen, placeholder: "", checked?: false),
      w,
      h
    )
  else if tag == "svg"
    (nat_w, nat_h) = Svg.intrinsic_size(doc, node_id)
    w_opt = resolve_length(w_len, avail_w, fs)
    h_opt = resolve_length(h_len, avail_w, fs)
    (raw_w, raw_h) = case (w_opt, h_opt)
      (Some(ew), Some(eh)): (ew, eh)
      (Some(ew), None): (ew, if nat_w > 0.0: ew * nat_h / nat_w else: nat_h)
      (None, Some(eh)): (if nat_h > 0.0: eh * nat_w / nat_h else: nat_w, eh)
      (None, None): (nat_w, nat_h)
    end
    w = min_f(max_f(raw_w, 4.0), max_f(avail_w, 4.0))
    h = if raw_w > w and raw_w > 0.0: max_f(raw_h * w / raw_w, 4.0) else: max_f(raw_h, 4.0)
    return (BoxSvg(node_id: node_id), w, h)
  else
    # img
    alt = Dom.attr(doc, node_id, "alt") or ""
    src = Dom.resolve_img_src(doc, node_id).trim
    w_opt = resolve_length(w_len, avail_w, fs)
    h_opt = resolve_length(h_len, avail_w, fs)
    attr_w = html_px_attr(doc, node_id, "width")
    attr_h = html_px_attr(doc, node_id, "height")
    spec_w = if w_opt is Some(_): w_opt else: attr_w
    spec_h = if h_opt is Some(_): h_opt else: attr_h
    case image_dims.get(src)
      Some((nw_i, nh_i)) if nw_i > 0 and nh_i > 0:
        nw = nw_i.to_float
        nh = nh_i.to_float
        (raw_w, raw_h) = case (spec_w, spec_h)
          (Some(ew), Some(eh)): (ew, eh)
          (Some(ew), None): (ew, ew * nh / nw)
          (None, Some(eh)): (eh * nw / nh, eh)
          (None, None): (nw, nh)
        end
        w = min_f(max_f(raw_w, 4.0), max_f(avail_w, 4.0))
        h = if raw_w > w and raw_w > 0.0: max_f(raw_h * w / raw_w, 4.0) else: max_f(raw_h, 4.0)
        return (BoxImage(alt: alt, src: src), w, h)
      Some(_) | None: Unit
    end
    fallback_w = if alt.empty?
      24.0
    else
      min_f(
        max_f(measure_text_width_scaled(alt, 12.0, false, false, text_scale) + 16.0, 48.0),
        max_f(avail_w, 48.0)
      )
    end
    w = spec_w or fallback_w
    h = spec_h or (if alt.empty?: 24.0 else: 32.0)
    return (BoxImage(alt: alt, src: src), w, h)
  end
end

fn form_or_img_tag?(tag: Text) : Bool
  tag == "input" or
    tag == "textarea" or
    tag == "button" or
    tag == "select" or
    tag == "img" or
    tag == "svg"
end

fn split_text_tokens(raw: Text, pre?: Bool) : List(Text)
  if pre?
    var out = []
    lines = raw.split("\n")
    for (idx, ln) in lines.enumerate
      if not ln.empty?
        out = out.append(ln)
      end
      if idx + 1 < lines.size
        out = out.append("\n")
      end
    end
    return out
  end
  if raw.trim.empty?
    return if raw.empty?: [] else: [" "]
  end
  bs = raw.bytes
  n = bs.size
  var out = []
  var i = 0
  var pending_space = false
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 32 or b == 9 or b == 10 or b == 13 or b == 12
      pending_space = true
      i += 1
    else
      if pending_space
        out = out.append(" ")
        pending_space = false
      end
      start = i
      while i < n
        cur = (bs.get(i) or 0).to_int
        break if cur == 32 or cur == 9 or cur == 10 or cur == 13 or cur == 12
        i += 1
      end
      tok = bs.slice(start, i).decode_utf8 or ""
      if not tok.empty?
        out = out.append(tok)
      end
    end
  end
  if pending_space
    out = out.append(" ")
  end
  out
end

fn ascii_ws_byte?(b: Int) : Bool
  b == 32 or b == 9 or b == 10 or b == 13 or b == 12 or b == 11
end

fn emit_inline_text_items(
  node_id: Int,
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  raw_txt: Text,
  apply_chrome?: Bool,
  text_scale: TextMetricScale,
  out_in: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  )
) : List(
  (
    (Int, BoxKind),
    (Float, Float, Float),
    ((Float, Float), (Float, Float, Float, Float)),
    (Bool, Bool, Bool)
  )
)
  return out_in if raw_txt.empty?
  (
    (_, _, _, has_el_chr?),
    (mar, pad, brd, _, _),
    _,
    ((fs, lh, b?, mo?), (_, tt, wsp?, wsn?), _),
    _,
    _
  ) =
  lst
  transformed = if tt == Style.TransformNone
    raw_txt
  else
    apply_text_transform(raw_txt, tt)
  end
  var out = out_in
  line_h = fs * lh
  base_factor = if mo?
    0.60
  else if b?
    0.57
  else
    0.53
  end
  factor = base_factor * metric_scale_factor(text_scale, b?, mo?)
  char_w = fs * factor
  has_chr? = apply_chrome? and has_el_chr?
  chr_edges = if has_chr?
    (
      (mar.left, mar.right),
      (pad.left + pad.right, pad.top + pad.bottom, brd.left + brd.right, brd.top + brd.bottom)
    )
  else
    zero_inline_edges
  end
  var used_chr? = false

  if wsp?
    tokens = split_text_tokens(transformed, true)
    for tok in tokens
      if tok == "\n"
        out = out.append((
          (node_id, BoxText(text: "")),
          (0.0, line_h, 0.0),
          zero_inline_edges,
          (false, true, wsn?)
        ))
      else
        w = measure_text_width_scaled(tok, fs, b?, mo?, text_scale)
        add_c? = has_chr? and not used_chr?
        used_chr? = true
        out = out.append((
          (node_id, BoxText(text: tok)),
          (w, line_h, 0.0),
          if add_c?: chr_edges else: zero_inline_edges,
          (false, false, wsn?)
        ))
      end
    end
  else
    ws = transformed.words
    if ws.empty?
      out = out.append((
        (node_id, BoxText(text: " ")),
        (char_w, line_h, 0.0),
        chr_edges,
        (false, false, wsn?)
      ))
    else
      rbs = transformed.bytes
      raw_ascii? = transformed.byte_count == transformed.char_count
      lead_ws? = ascii_ws_byte?((rbs.get(0) or 0).to_int)
      trail_ws? = ascii_ws_byte?((rbs.get(rbs.size - 1) or 0).to_int)
      var first_w? = true
      if not has_chr?
        for tok in ws
          tw = if raw_ascii? or tok.byte_count == tok.char_count
            tok.byte_count.to_float * char_w
          else
            Unicode16.display_width(tok).to_float * char_w
          end
          sp_before? = not first_w? or lead_ws?
          first_w? = false
          out = out.append((
            (node_id, BoxText(text: tok)),
            (tw, line_h, if sp_before?: char_w else: 0.0),
            zero_inline_edges,
            (sp_before?, false, wsn?)
          ))
        end
      else
        for tok in ws
          tw = if raw_ascii? or tok.byte_count == tok.char_count
            tok.byte_count.to_float * char_w
          else
            Unicode16.display_width(tok).to_float * char_w
          end
          sp_before? = not first_w? or lead_ws?
          first_w? = false
          add_c? = not used_chr?
          used_chr? = true
          out = out.append((
            (node_id, BoxText(text: tok)),
            (tw, line_h, if sp_before?: char_w else: 0.0),
            if add_c?: chr_edges else: zero_inline_edges,
            (sp_before?, false, wsn?)
          ))
        end
      end
      if trail_ws?
        out = out.append((
          (node_id, BoxText(text: " ")),
          (char_w, line_h, 0.0),
          zero_inline_edges,
          (false, false, wsn?)
        ))
      end
    end
  end
  out
end

fn collect_inline_into(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  parent_box_id: Int,
  node_ids: List(Int),
  avail_w: Float,
  out_in: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  abs_in: List((Int, Int)),
  fix_in: List(Int)
) : (
  List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  List((Int, Int)),
  List(Int)
)
  ((doc, lstyles, _, _), (_, _, open_details, (_, text_scale))) = ctx
  var out = out_in
  var p_abs = abs_in
  var p_fix = fix_in
  for node_id in node_ids
    (n_kind, n_parent, n_children) = case doc.nodes.get(node_id)
      Some(Dom.Node(id: _, kind: nk, parent: np, children: nch)): (nk, np, nch)
      None: continue
    end
    lst = lay_style_of(lstyles, node_id)
    (
      (disp, pos, _, _),
      (mar, pad, brd, _, _),
      _,
      ((fs, lh, _, _), (_, _, _, wsn?), _),
      (_, (bc_opt, ac_opt)),
      _
    ) =
    lst
    continue if disp == Style.DisplayNone
    if pos == Css.PosFixed
      p_fix = p_fix.append(node_id)
      continue
    else if pos == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, node_id))
      continue
    end
    case n_kind
      Dom.NodeComment(text: _) | Dom.NodeDocument: Unit
      Dom.NodeText(text: raw_txt): out = emit_inline_text_items(
        node_id,
        lst,
        raw_txt,
        true,
        text_scale,
        out
      )
      Dom.NodeElement(tag: tag, attrs: attrs):
        if tag == "input"
          var hidden_inp? = false
          for (ak, av) in attrs
            if ak == "type"
              hidden_inp? = av.ascii_lowercase == "hidden"
              break
            end
          end
          continue if hidden_inp?
        end
        if bc_opt is Some(bt)
          out = emit_inline_text_items(node_id, lst, bt, n_children.empty?, text_scale, out)
        end
        if tag == "summary"
          if n_parent is Some(pid) and Dom.tag_of(doc, pid) == Some("details")
            ind = if open_details.has?(pid): "▼ " else: "▶ "
            out = emit_inline_text_items(node_id, lst, ind, false, text_scale, out)
          end
        end
        if tag == "br"
          line_h = fs * lh
          out = out.append((
            (node_id, BoxInline),
            (0.0, line_h, 0.0),
            zero_inline_edges,
            (false, true, wsn?)
          ))
        else if form_or_img_tag?(tag)
          (bk, w, h) = measure_button_or_input(ctx, node_id, tag, lst, avail_w)
          out = out.append((
            (node_id, bk),
            (w, h, 0.0),
            (
              (mar.left, mar.right),
              (
                pad.left + pad.right,
                pad.top + pad.bottom,
                brd.left + brd.right,
                brd.top + brd.bottom
              )
            ),
            (false, false, wsn?)
          ))
        else if not n_children.empty?
          (next_out, next_abs, next_fix) = collect_inline_into(
            ctx,
            parent_box_id,
            n_children,
            avail_w,
            out,
            p_abs,
            p_fix
          )
          out = next_out
          p_abs = next_abs
          p_fix = next_fix
        end
        if ac_opt is Some(at)
          out = emit_inline_text_items(node_id, lst, at, false, text_scale, out)
        end
    end
  end
  (out, p_abs, p_fix)
end

fn collect_inline_items_run(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  parent_box_id: Int,
  inline_node_ids: List(Int),
  avail_w: Float
) : (
  List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  List((Int, Int)),
  List(Int)
)
  collect_inline_into(ctx, parent_box_id, inline_node_ids, avail_w, [], [], [])
end

fn flush_text_run(
  merged: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  pending: Option(
    (
      (
        (Int, BoxKind),
        (Float, Float, Float),
        ((Float, Float), (Float, Float, Float, Float)),
        (Bool, Bool, Bool)
      ),
      List(Text),
      Float
    )
  )
) : List(
  (
    (Int, BoxKind),
    (Float, Float, Float),
    ((Float, Float), (Float, Float, Float, Float)),
    (Bool, Bool, Bool)
  )
)
  case pending
    None: merged
    Some((first, parts, w_sum)):
      ((fnid, _), (_, fh, _), fchr, (fsp?, fbb?, fnw?)) = first
      if parts.size == 1 and not fsp?
        merged.append(first)
      else
        combined = parts.join("")
        merged.append(((fnid, BoxText(text: combined)), (w_sum, fh, 0.0), fchr, (false, fbb?, fnw?)))
      end
  end
end

fn apply_ellipsis_truncation(
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  merged: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  avail_w: Float,
  text_scale: TextMetricScale
) : (
  List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  Float
)
  var out = []
  var used_w = 0.0
  for item in merged
    ((inid, ikind), (iw, ih, isw), ichr, iflags) = item
    ((iml, imr), (ipx, _, ibx, _)) = ichr
    chrome_w = iml + ibx + ipx + imr
    item_full_w = chrome_w + iw
    if used_w + item_full_w <= avail_w + 0.01
      out = out.append(item)
      used_w += item_full_w
      continue
    end
    case ikind
      BoxText(text: txt):
        (_, _, _, ((fs, _, b?, mo?), _, _), _, _) = lay_style_of(lstyles, inid)
        ell_w = measure_text_width_scaled("…", fs, b?, mo?, text_scale)
        budget_txt = max_f(avail_w - used_w - chrome_w - ell_w, 0.0)
        base_factor = if mo?
          0.60
        else if b?
          0.57
        else
          0.53
        end
        factor = base_factor * metric_scale_factor(text_scale, b?, mo?)
        char_w = max_f(fs * factor, 1.0)
        keep_chars = case (budget_txt / char_w).round.to_decimal
          Some(d):
            v = d.to_int or 0
            if v < 0: 0 else: v
          None: 0
        end
        var prefix = ""
        if keep_chars > 0 and txt.byte_count == txt.char_count
          take_n = if keep_chars < txt.byte_count: keep_chars else: txt.byte_count
          prefix = (txt.bytes.slice(0, take_n).decode_utf8 or "").trim_end
        else if keep_chars > 0
          bs_t = txt.bytes
          var cut = if keep_chars < bs_t.size: keep_chars else: bs_t.size
          while cut > 0
            cb = (bs_t.get(cut) or 0).to_int
            break if cb < 128 or cb >= 192
            cut -= 1
          end
          prefix = (bs_t.slice(0, cut).decode_utf8 or "").trim_end
        end
        truncated = "#{prefix}…"
        tw = measure_text_width_scaled(truncated, fs, b?, mo?, text_scale)
        out = out.append(((inid, BoxText(text: truncated)), (tw, ih, isw), ichr, iflags))
        used_w += chrome_w + tw
      BoxInline | BoxBlock | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxSvg(
        node_id: _
      ) | BoxHr | BoxListMarker(marker: _): Unit
    end
    break
  end
  (out, used_w)
end

fn flush_inline_line(
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  next_id: Int,
  line: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  start_x: Float,
  y: Float,
  avail_w: Float,
  text_align: Style.TextAlign,
  ellipsis?: Bool,
  text_scale: TextMetricScale
) : (List(LayoutBox), Float)
  return ([], y) if line.empty?
  var end_idx = line.size
  while end_idx > 0
    last_item = case line.get(end_idx - 1)
      Some(li): li
      None: break
    end
    if (last_item.0).1 is BoxText(text: t) and t == " "
      end_idx -= 1
    else
      break
    end
  end
  return ([], y) if end_idx == 0
  trimmed = if end_idx == line.size: line else: line.take(end_idx)

  var merged = []
  var pending = None
  var total_w = 0.0
  var line_h = 0.0
  for item in trimmed
    ((inid, ikind), (iw, ih_b, isw), ((iml, imr), (ipx, ipy, ibx, iby)), (isp?, _, _)) = item
    case ikind
      BoxText(text: t):
        piece = if isp?: " #{t}" else: t
        extra_c = iml + ibx + ipx + imr
        pw = isw + iw
        total_w += pw + extra_c
        ih = ih_b + ipy + iby
        if ih > line_h
          line_h = ih
        end
        case pending
          Some((first, parts, w_sum)) if (first.0).0 == inid: pending = Some((
            first,
            parts.append(piece),
            w_sum + pw
          ))
          Some(_) | None:
            merged = flush_text_run(merged, pending)
            pending = Some((item, [piece], pw))
        end
      BoxInline | BoxBlock | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxSvg(
        node_id: _
      ) | BoxHr | BoxListMarker(marker: _):
        merged = flush_text_run(merged, pending)
        pending = None
        merged = merged.append(item)
        total_w += iml + ibx + ipx + iw + imr
        ih = ih_b + ipy + iby
        if ih > line_h
          line_h = ih
        end
    end
  end
  merged = flush_text_run(merged, pending)

  (final_merged, final_w) = if ellipsis? and avail_w > 0.0 and total_w > avail_w + 0.01
    apply_ellipsis_truncation(lstyles, merged, avail_w, text_scale)
  else
    (merged, total_w)
  end

  offset_x = case text_align
    Style.AlignLeft: 0.0
    Style.AlignTextCenter: max_f((avail_w - final_w) / 2.0, 0.0)
    Style.AlignRight: max_f(avail_w - final_w, 0.0)
  end

  var out_boxes = []
  var bid = next_id
  var cx = start_x + offset_x
  for item in final_merged
    ((inid, ikind), (iw, ih_b, _), ((iml, imr), (ipx, ipy, ibx, iby)), _) = item
    item_h = ih_b + ipy + iby
    cy = y + (line_h - item_h) / 2.0
    lb = case ikind
      BoxText(text: _):
        if ipx > 0.0 or ipy > 0.0 or ibx > 0.0 or iby > 0.0 or iml > 0.0 or imr > 0.0
          (_, (mar, pad, brd, _, _), _, _, _, _) = lay_style_of(lstyles, inid)
          c_x = cx + iml + brd.left + pad.left
          c_y = cy + brd.top + pad.top
          make_box(bid, inid, ikind, Rect(x: c_x, y: c_y, w: iw, h: ih_b), pad, brd, mar)
        else
          r = Rect(x: cx, y: cy, w: iw, h: ih_b)
          LayoutBox(
            id: bid,
            node_id: inid,
            kind: ikind,
            content: r,
            padding_box: r,
            border_box: r,
            margin_box: r,
            children: []
          )
        end
      BoxInline | BoxBlock | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxSvg(
        node_id: _
      ) | BoxHr | BoxListMarker(marker: _):
        (_, (mar, pad, brd, _, _), _, _, _, _) = lay_style_of(lstyles, inid)
        content_x = cx + iml + brd.left + pad.left
        content_y = cy + brd.top + pad.top
        make_box(bid, inid, ikind, Rect(x: content_x, y: content_y, w: iw, h: ih_b), pad, brd, mar)
    end
    out_boxes = out_boxes.append(lb)
    bid += 1
    cx += iml + ibx + ipx + iw + imr
  end
  (out_boxes, y + line_h)
end

fn float_insets_at(lefts: List((Float, Float)), rights: List((Float, Float)), y: Float) : (
  Float,
  Float
)
  var li = 0.0
  for (by, edge_x) in lefts
    if by > y + 0.1 and edge_x > li
      li = edge_x
    end
  end
  var ri = 0.0
  for (by, edge_x) in rights
    if by > y + 0.1 and edge_x > ri
      ri = edge_x
    end
  end
  (li, ri)
end

fn layout_inline_items_band(
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  next_id: Int,
  items: List(
    (
      (Int, BoxKind),
      (Float, Float, Float),
      ((Float, Float), (Float, Float, Float, Float)),
      (Bool, Bool, Bool)
    )
  ),
  p_abs: List((Int, Int)),
  p_fix: List(Int),
  start_x: Float,
  start_y: Float,
  avail_w: Float,
  text_align: Style.TextAlign,
  nowrap?: Bool,
  ellipsis?: Bool,
  left_floats: List((Float, Float)),
  right_floats: List((Float, Float)),
  text_scale: TextMetricScale
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  if items.empty?
    return (([], [], p_abs, p_fix, []), start_y)
  end

  has_floats? = not left_floats.empty? or not right_floats.empty?
  var out_boxes = []
  var direct_kids = []
  var cur_next = next_id
  var cur_y = start_y
  var line = []
  var line_w = 0.0
  init_insets = if has_floats?
    float_insets_at(left_floats, right_floats, cur_y)
  else
    (0.0, 0.0)
  end
  cur_li = init_insets.0
  cur_ri = init_insets.1
  var cur_x = start_x + cur_li
  var cur_w = if has_floats?: max_f(avail_w - cur_li - cur_ri, 20.0) else: avail_w

  for item in items
    ((inid, ikind), (iw, ih_b, isw), ichr, (isp?, ibb?, inw?)) = item
    ((iml, imr), (ipx, _, ibx, _)) = ichr
    if ibb?
      (line_boxes, next_y) = flush_inline_line(
        lstyles,
        cur_next,
        line,
        cur_x,
        cur_y,
        cur_w,
        text_align,
        ellipsis?,
        text_scale
      )
      for lb in line_boxes
        direct_kids = direct_kids.append(lb.id)
      end
      out_boxes = append_boxes(out_boxes, line_boxes)
      cur_next += line_boxes.size
      cur_y = if line.empty?: cur_y + ih_b else: next_y
      line = []
      line_w = 0.0
      if has_floats?
        (nli, nri) = float_insets_at(left_floats, right_floats, cur_y)
        cur_x = start_x + nli
        cur_w = max_f(avail_w - nli - nri, 20.0)
      end
      continue
    end
    item_base_w = iml + ibx + ipx + iw + imr
    needed_w = isw + item_base_w
    suppress_wrap? = nowrap? or inw?
    if line.empty?
      if ikind is BoxText(text: t) and t == " "
        continue
      end
      first_item = if isp?
        ((inid, ikind), (iw, ih_b, 0.0), ichr, (false, ibb?, inw?))
      else
        item
      end
      line = line.append(first_item)
      line_w = item_base_w
    else if suppress_wrap? or line_w + needed_w <= cur_w + 0.01 or cur_w <= 0.0
      line = line.append(item)
      line_w += needed_w
    else
      (line_boxes, next_y) = flush_inline_line(
        lstyles,
        cur_next,
        line,
        cur_x,
        cur_y,
        cur_w,
        text_align,
        ellipsis?,
        text_scale
      )
      for lb in line_boxes
        direct_kids = direct_kids.append(lb.id)
      end
      out_boxes = append_boxes(out_boxes, line_boxes)
      cur_next += line_boxes.size
      cur_y = next_y
      if has_floats?
        (nli, nri) = float_insets_at(left_floats, right_floats, cur_y)
        cur_x = start_x + nli
        cur_w = max_f(avail_w - nli - nri, 20.0)
      end
      if ikind is BoxText(text: t) and t == " "
        line = []
        line_w = 0.0
      else
        wrapped = if isp?
          ((inid, ikind), (iw, ih_b, 0.0), ichr, (false, ibb?, inw?))
        else
          item
        end
        line = [wrapped]
        line_w = item_base_w
      end
    end
  end
  (last_boxes, final_y) = flush_inline_line(
    lstyles,
    cur_next,
    line,
    cur_x,
    cur_y,
    cur_w,
    text_align,
    ellipsis?,
    text_scale
  )
  for lb in last_boxes
    direct_kids = direct_kids.append(lb.id)
  end
  out_boxes = append_boxes(out_boxes, last_boxes)
  ((out_boxes, direct_kids, p_abs, p_fix, []), final_y)
end

fn layout_inline_run(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  parent_box_id: Int,
  inline_node_ids: List(Int),
  start_x: Float,
  start_y: Float,
  avail_w: Float,
  text_align: Style.TextAlign
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  ((_, lstyles, _, _), (_, _, _, (_, text_scale))) = ctx
  (items, p_abs, p_fix) = collect_inline_items_run(ctx, parent_box_id, inline_node_ids, avail_w)
  layout_inline_items_band(
    lstyles,
    next_id,
    items,
    p_abs,
    p_fix,
    start_x,
    start_y,
    avail_w,
    text_align,
    false,
    false,
    [],
    [],
    text_scale
  )
end

fn collect_table_rows(
  doc: Dom.Document,
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  node_id: Int
) : List(Int)
  var rows = []
  if doc.nodes.get(node_id) is Some(n)
    for cid in n.children
      continue if hidden_node?(doc, lstyles, cid)
      if (lay_style_of(lstyles, cid).0).0 == Style.DisplayTableRow
        rows = rows.append(cid)
      else
        tag = Dom.tag_of(doc, cid) or ""
        if tag == "tbody" or tag == "thead" or tag == "tfoot"
          rows = rows.concat(collect_table_rows(doc, lstyles, cid))
        end
      end
    end
  end
  rows
end

fn collect_row_cells(
  doc: Dom.Document,
  lstyles: List(
    (
      (Style.Display, Css.Position, Style.BoxSizing, Bool),
      (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
      (
        (Css.Length, Css.Length),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length)),
        (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
      ),
      ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
      ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
      (
        (
          (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
          (Float, Float, Float, Float)
        ),
        (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
      )
    )
  ),
  row_id: Int
) : List(Int)
  var cells = []
  if doc.nodes.get(row_id) is Some(n)
    for cid in n.children
      continue if hidden_node?(doc, lstyles, cid)
      if (lay_style_of(lstyles, cid).0).0 == Style.DisplayTableCell
        cells = cells.append(cid)
      end
    end
  end
  cells
end

fn measure_min_max_width(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  node_id: Int,
  avail_w: Float
) : Float
  ((doc, lstyles, _, _), (_, _, open_details, (_, text_scale))) = ctx
  (n_kind, n_children) = case doc.nodes.get(node_id)
    Some(Dom.Node(id: _, kind: nk, parent: _, children: nch)): (nk, nch)
    None: return 0.0
  end
  lst = lay_style_of(lstyles, node_id)
  (
    (disp, _, _, _),
    (mar, pad, brd, _, _),
    ((w_len, _), _, _, _),
    ((fs, _, b?, mo?), (_, tt, _, _), _),
    _,
    (flex_f, _)
  ) =
  lst
  return 0.0 if disp == Style.DisplayNone
  case n_kind
    Dom.NodeText(text: t):
      trimmed = t.trim
      return 0.0 if trimmed.empty?
      normalized = if trimmed.byte_count == trimmed.char_count and
        not trimmed.contains?("  ") and
        not trimmed.contains?("\n") and
        not trimmed.contains?("\t") and
        not trimmed.contains?("\r")
        trimmed
      else
        trimmed.words.join(" ")
      end
      transformed = if tt == Style.TransformNone
        normalized
      else
        apply_text_transform(normalized, tt)
      end
      if transformed.byte_count == transformed.char_count and
        not transformed.contains?("\t") and
        not transformed.contains?("\n") and
        not transformed.contains?("\r")
        base_factor = if mo?
          0.60
        else if b?
          0.57
        else
          0.53
        end
        factor = base_factor * metric_scale_factor(text_scale, b?, mo?)
        return transformed.byte_count.to_float * fs * factor
      end
      measure_text_width_scaled(transformed, fs, b?, mo?, text_scale)
    Dom.NodeComment(text: _) | Dom.NodeDocument: 0.0
    Dom.NodeElement(tag: tag, attrs: attrs):
      if tag == "input"
        for (ak, av) in attrs
          if ak == "type"
            return 0.0 if av.ascii_lowercase == "hidden"
            break
          end
        end
      end
      if resolve_length(w_len, avail_w, fs) is Some(ew)
        return ew + mar.left + mar.right
      end
      h_extra = pad.left + pad.right + brd.left + brd.right + mar.left + mar.right
      if form_or_img_tag?(tag)
        (_, w, _) = measure_button_or_input(ctx, node_id, tag, lst, avail_w)
        return w + h_extra
      end
      ((f_dir, _, _, _), (_, cg, _, _)) = flex_f
      if disp == Style.DisplayFlex and f_dir == Style.FlexRow
        var flex_sum = 0.0
        var flex_cnt = 0
        for cid in n_children
          continue if hidden_node?(doc, lstyles, cid)
          continue if grid_child_is_whitespace?(doc, cid)
          continue if out_of_flow?(lstyles, cid)
          flex_sum += measure_min_max_width(ctx, cid, avail_w)
          flex_cnt += 1
        end
        gap_w = if flex_cnt > 1: cg * (flex_cnt - 1).to_float else: 0.0
        return min_f(flex_sum + gap_w + h_extra, avail_w)
      end
      child_ids = if tag == "details" and not open_details.has?(node_id)
        case Dom.details_summary_id(doc, node_id)
          Some(sid): [sid]
          None: []
        end
      else
        n_children
      end
      var max_w = 0.0
      var inline_sum = 0.0
      for cid in child_ids
        cn_kind = case doc.nodes.get(cid)
          Some(Dom.Node(id: _, kind: nk, parent: _, children: _)): nk
          None: continue
        end
        (c_disp, c_pos, _, _) = lay_style_of(lstyles, cid).0
        continue if c_disp == Style.DisplayNone
        c_inline? = case cn_kind
          Dom.NodeText(text: _): true
          Dom.NodeComment(text: _) | Dom.NodeDocument: continue
          Dom.NodeElement(tag: ctag, attrs: cattrs):
            if ctag == "input"
              var hid? = false
              for (ak, av) in cattrs
                if ak == "type"
                  hid? = av.ascii_lowercase == "hidden"
                  break
                end
              end
              continue if hid?
            end
            c_pos != Css.PosAbsolute and
              c_pos != Css.PosFixed and (
                c_disp == Style.DisplayInline or c_disp == Style.DisplayInlineBlock
              )
        end
        cw = measure_min_max_width(ctx, cid, avail_w)
        if c_inline?
          inline_sum += cw
          if inline_sum > max_w
            max_w = inline_sum
          end
        else
          inline_sum = 0.0
          if cw > max_w
            max_w = cw
          end
        end
        break if max_w + h_extra >= avail_w
      end
      min_f(max_w + h_extra, avail_w)
  end
end

fn max_i(a: Int, b: Int) : Int
  if a > b: a else: b
end

fn min_i(a: Int, b: Int) : Int
  if a < b: a else: b
end

fn resolve_grid_line(line_opt: Option(Int), explicit_count: Int) : Option(Int)
  case line_opt
    None: None
    Some(n):
      if n > 0
        Some(n)
      else
        Some(max_i(explicit_count + 2 + n, 1))
      end
  end
end

fn resolve_grid_axis(gp: Css.GridPlacement, explicit_count: Int) : (Option(Int), Int)
  (gp_start, gp_end, gp_span) = case gp
    Css.GridPlacement(start: a, end_line: b, span: c): (a, b, c)
  end
  s_res = resolve_grid_line(gp_start, explicit_count)
  e_res = resolve_grid_line(gp_end, explicit_count)
  case (s_res, e_res)
    (Some(s), Some(e)):
      a_s = if e < s: e else: s
      a_e = if e < s: s else: e
      (Some(max_i(a_s - 1, 0)), max_i(a_e - a_s, 1))
    (Some(s), None): (Some(max_i(s - 1, 0)), max_i(gp_span, 1))
    (None, Some(e)):
      sp = max_i(gp_span, 1)
      (Some(max_i(e - 1 - sp, 0)), sp)
    (None, None): (None, max_i(gp_span, 1))
  end
end

struct GridItemSpec
  node_id: Int
  row_opt: Option(Int)
  row_span: Int
  col_opt: Option(Int)
  col_span: Int
end

struct GridPlacedItem
  node_id: Int
  row: Int
  col: Int
  row_span: Int
  col_span: Int
end

fn grid_cell_key(r: Int, c: Int) : Int
  r * 1024 + c
end

fn grid_fits?(occupied: Set(Int), r: Int, c: Int, rs: Int, cs: Int) : Bool
  var rr = r
  while rr < r + rs
    var cc = c
    while cc < c + cs
      return false if occupied.has?(grid_cell_key(rr, cc))
      cc += 1
    end
    rr += 1
  end
  true
end

fn grid_mark(occupied: Set(Int), r: Int, c: Int, rs: Int, cs: Int) : Set(Int)
  var occ = occupied
  var rr = r
  while rr < r + rs
    var cc = c
    while cc < c + cs
      k = grid_cell_key(rr, cc)
      if not occ.has?(k)
        occ = occ.add(k)
      end
      cc += 1
    end
    rr += 1
  end
  occ
end

fn resolve_grid_bound_px(b: Css.TrackBound, ref_px: Float, font_size: Float, auto_px: Float) : Float
  case b
    Css.BoundLength(len): resolve_length(len, ref_px, font_size) or auto_px
    Css.BoundAuto: auto_px
    Css.BoundFr(_): auto_px
  end
end

fn size_grid_columns(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  disp: Style.Display,
  fs: Float,
  gtc: List(Css.GridTrack),
  placed: List(GridPlacedItem),
  num_cols: Int,
  content_w: Float,
  col_gap: Float
) : List(Float)
  total_gap = col_gap * (if num_cols > 1: num_cols - 1 else: 0).to_float
  avail_track_w = max_f(content_w - total_gap, 0.0)

  var col_needs_auto = []
  var any_auto? = false
  var ci_chk = 0
  while ci_chk < num_cols
    na? = case gtc.get(ci_chk)
      Some(Css.TrackLength(len)): len == Css.LenAuto
      Some(Css.TrackFr(_)): false
      Some(Css.TrackAuto): true
      Some(Css.TrackMinMax(min_bound: mb, max_bound: xb)): mb == Css.BoundAuto or
        xb == Css.BoundAuto or
        mb == Css.BoundLength(Css.LenAuto) or
        xb == Css.BoundLength(Css.LenAuto)
      None: true
    end
    col_needs_auto = col_needs_auto.append(na?)
    if na?
      any_auto? = true
    end
    ci_chk += 1
  end

  var auto_widths = []
  var ci = 0
  while ci < num_cols
    auto_widths = auto_widths.append(0.0)
    ci += 1
  end
  if any_auto?
    for p in placed
      if p.col_span == 1 and
        p.col >= 0 and
        p.col < num_cols and (col_needs_auto.get(p.col) or false)
        iw = measure_min_max_width(ctx, p.node_id, avail_track_w)
        prev = auto_widths.get(p.col) or 0.0
        if iw > prev
          auto_widths = auto_widths.set(p.col, iw) or stop "layout set"
        end
      end
    end
  end

  var base_widths = []
  var fr_weights = []
  var is_auto_col = []
  var used_base = 0.0
  var total_fr = 0.0
  var auto_count = 0

  var c = 0
  while c < num_cols
    auto_w = auto_widths.get(c) or 0.0
    trk = gtc.get(c) or Css.TrackAuto
    var bw = 0.0
    var fr = 0.0
    var auto_flag = false
    case trk
      Css.TrackLength(len): bw = max_f(resolve_length(len, content_w, fs) or auto_w, 0.0)
      Css.TrackFr(w):
        bw = 0.0
        fr = w
      Css.TrackAuto:
        bw = max_f(auto_w, 0.0)
        auto_flag = true
      Css.TrackMinMax(min_bound: min_b, max_bound: max_b):
        min_px = max_f(resolve_grid_bound_px(min_b, content_w, fs, auto_w), 0.0)
        case max_b
          Css.BoundFr(w):
            bw = min_px
            fr = w
          Css.BoundLength(len): bw = max_f(resolve_length(len, content_w, fs) or auto_w, min_px)
          Css.BoundAuto:
            bw = max_f(auto_w, min_px)
            auto_flag = true
        end
    end
    base_widths = base_widths.append(bw)
    fr_weights = fr_weights.append(fr)
    is_auto_col = is_auto_col.append(auto_flag)
    used_base += bw
    total_fr += fr
    if auto_flag
      auto_count += 1
    end
    c += 1
  end

  var final_cols = base_widths
  if total_fr > 0.0
    var frozen = []
    var k = 0
    while k < num_cols
      frozen = frozen.append((fr_weights.get(k) or 0.0) <= 0.0)
      k += 1
    end
    var iter = 0
    while iter < num_cols + 1
      var fixed_sum = 0.0
      var rem_fr = 0.0
      var j = 0
      while j < num_cols
        if frozen.get(j) or true
          fixed_sum += base_widths.get(j) or 0.0
        else
          rem_fr += fr_weights.get(j) or 0.0
        end
        j += 1
      end
      break if rem_fr <= 0.0
      free_for_fr = max_f(avail_track_w - fixed_sum, 0.0)
      var newly_frozen = false
      j = 0
      while j < num_cols
        if not (frozen.get(j) or false)
          share = free_for_fr * ((fr_weights.get(j) or 0.0) / rem_fr)
          min_floor = base_widths.get(j) or 0.0
          if share < min_floor
            final_cols = final_cols.set(j, min_floor) or stop "layout set"
            frozen = frozen.set(j, true) or stop "layout set"
            newly_frozen = true
          else
            final_cols = final_cols.set(j, share) or stop "layout set"
          end
        end
        j += 1
      end
      break if not newly_frozen
      iter += 1
    end
  else if avail_track_w > used_base and auto_count > 0 and disp == Style.DisplayGrid
    extra_per_auto = (avail_track_w - used_base) / auto_count.to_float
    var j = 0
    while j < num_cols
      if is_auto_col.get(j) or false
        final_cols = final_cols.set(j, (base_widths.get(j) or 0.0) + extra_per_auto) or
          stop "layout set"
      end
      j += 1
    end
  end
  final_cols
end

fn grid_child_is_whitespace?(doc: Dom.Document, cid: Int) : Bool
  case doc.nodes.get(cid)
    Some(n):
      case n.kind
        Dom.NodeText(text: t): t.trim.empty?
        Dom.NodeComment(text: _) | Dom.NodeDocument: true
        Dom.NodeElement(tag: _, attrs: _): false
      end
    None: true
  end
end

fn resolve_pos_offset(len_opt: Option(Css.Length), ref_px: Float, font_size: Float) : Option(Float)
  len = try len_opt
  resolve_length(len, ref_px, font_size)
end

fn rel_shift_for_node(
  pos: Css.Position,
  top_l: Option(Css.Length),
  right_l: Option(Css.Length),
  bottom_l: Option(Css.Length),
  left_l: Option(Css.Length),
  fs: Float,
  avail_w: Float,
  vh: Float,
  box_id: Int,
  is_positioned_root?: Bool
) : List((Int, Float, Float))
  if is_positioned_root? or pos != Css.PosRelative
    return []
  end
  rx = (
    resolve_pos_offset(left_l, avail_w, fs) or -(resolve_pos_offset(right_l, avail_w, fs) or 0.0)
  )
  ry = (resolve_pos_offset(top_l, vh, fs) or -(resolve_pos_offset(bottom_l, vh, fs) or 0.0))
  if rx != 0.0 or ry != 0.0: [(box_id, rx, ry)] else: []
end

fn layout_node_inner(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  node_id: Int,
  x: Float,
  y: Float,
  avail_w: Float,
  is_positioned_root?: Bool
) : (List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float)))
  ((doc, lstyles, _, vh), (_, _, open_details, _)) = ctx
  lst = lay_style_of(lstyles, node_id)
  (
    (disp, pos, bs, _),
    (mar, pad, brd, mla?, mra?),
    ((_, h_len), _, (min_h, max_h), (top_l, right_l, bottom_l, left_l)),
    ((fs, lh, _, _), _, (ov_hid?, _)),
    (_, (bc_opt, _)),
    _
  ) =
  lst
  tag = Dom.tag_of(doc, node_id) or ""

  if tag == "hr"
    w = compute_block_content_width(lst, avail_w)
    var hbrd = brd
    if hbrd.top == 0.0
      hbrd.top = 1.0
    end
    cx = x + mar.left + hbrd.left + pad.left
    cy = y + mar.top + hbrd.top + pad.top
    lb = make_box(next_id, node_id, BoxHr, Rect(x: cx, y: cy, w: w, h: 0.0), pad, hbrd, mar)
    rel = rel_shift_for_node(
      pos,
      top_l,
      right_l,
      bottom_l,
      left_l,
      fs,
      avail_w,
      vh,
      next_id,
      is_positioned_root?
    )
    return ([lb], [next_id], [], [], rel)
  end

  if form_or_img_tag?(tag)
    (bk, w, h) = measure_button_or_input(ctx, node_id, tag, lst, avail_w)
    cx = x + mar.left + brd.left + pad.left
    cy = y + mar.top + brd.top + pad.top
    lb = make_box(next_id, node_id, bk, Rect(x: cx, y: cy, w: w, h: h), pad, brd, mar)
    rel = rel_shift_for_node(
      pos,
      top_l,
      right_l,
      bottom_l,
      left_l,
      fs,
      avail_w,
      vh,
      next_id,
      is_positioned_root?
    )
    return ([lb], [next_id], [], [], rel)
  end

  content_w = compute_block_content_width(lst, avail_w)
  h_chrome = pad.left + pad.right + brd.left + brd.right
  full_border_w = content_w + h_chrome
  auto_left_shift = if mla? and mra?
    max_f((avail_w - full_border_w) / 2.0, 0.0)
  else if mla?
    max_f(avail_w - full_border_w - mar.right, 0.0)
  else
    mar.left
  end
  content_x = x + auto_left_shift + brd.left + pad.left
  content_y = y + mar.top + brd.top + pad.top

  box_kind = case disp
    Style.DisplayFlex: BoxFlex
    Style.DisplayGrid | Style.DisplayInlineGrid: BoxGrid
    Style.DisplayTable: BoxTable
    Style.DisplayTableRow: BoxTableRow
    Style.DisplayTableCell: BoxTableCell
    Style.DisplayBlock | Style.DisplayInline | Style.DisplayInlineBlock | Style.DisplayListItem | Style
      .DisplayNone: BoxBlock
  end

  my_id = next_id
  is_li? = disp == Style.DisplayListItem
  child_next = next_id + (if is_li?: 2 else: 1)
  raw_children_ids = case doc.nodes.get(node_id)
    Some(n): n.children
    None: []
  end
  children_ids = if tag == "details" and not open_details.has?(node_id)
    case Dom.details_summary_id(doc, node_id)
      Some(sid): [sid]
      None: []
    end
  else
    raw_children_ids
  end
  var before_ov = bc_opt
  if tag == "summary"
    if doc.nodes.get(node_id) is Some(sn)
      if sn.parent is Some(pid) and Dom.tag_of(doc, pid) == Some("details")
        ind = if open_details.has?(pid): "▼ " else: "▶ "
        before_ov = Some(
          case bc_opt
            Some(bt): "#{ind}#{bt}"
            None: ind
          end
        )
      end
    end
  end

  (child_sub, end_y) = if disp == Style.DisplayFlex
    layout_flex_box(ctx, child_next, my_id, lst, children_ids, content_x, content_y, content_w)
  else if disp == Style.DisplayGrid or disp == Style.DisplayInlineGrid
    layout_grid_box(ctx, child_next, my_id, lst, children_ids, content_x, content_y, content_w)
  else if disp == Style.DisplayTable
    layout_table_box(ctx, child_next, node_id, content_x, content_y, content_w)
  else
    layout_flow_children(
      ctx,
      child_next,
      my_id,
      node_id,
      lst,
      before_ov,
      children_ids,
      content_x,
      content_y,
      content_w
    )
  end

  (cs_boxes, cs_kids, cs_abs, cs_fix, cs_rel) = child_sub
  intrinsic_h = max_f(end_y - content_y, 0.0)
  v_chrome = pad.top + pad.bottom + brd.top + brd.bottom
  var final_h = case resolve_length(h_len, vh, fs)
    Some(eh):
      eh_c = if bs == Style.BorderBox: max_f(eh - v_chrome, 0.0) else: max_f(eh, 0.0)
      if ov_hid?: eh_c else: max_f(eh_c, intrinsic_h)
    None: intrinsic_h
  end
  if min_h is Some(min_len)
    if resolve_length(min_len, vh, fs) is Some(mh)
      floor_h = if bs == Style.BorderBox: max_f(mh - v_chrome, 0.0) else: max_f(mh, 0.0)
      final_h = max_f(final_h, floor_h)
    end
  end
  if max_h is Some(max_len)
    if resolve_length(max_len, vh, fs) is Some(xh)
      cap_h = if bs == Style.BorderBox: max_f(xh - v_chrome, 0.0) else: max_f(xh, 0.0)
      final_h = min_f(final_h, cap_h)
    end
  end

  final_content = Rect(x: content_x, y: content_y, w: content_w, h: final_h)
  (pb, bb, mb) = make_boxes(final_content, pad, brd, mar)
  cb_rect = pb
  var my_boxes = if is_li?
    mid = my_id + 1
    mr = Rect(x: content_x - 14.0, y: content_y, w: 12.0, h: fs * lh)
    [
      LayoutBox(
        id: my_id,
        node_id: node_id,
        kind: box_kind,
        content: final_content,
        padding_box: pb,
        border_box: bb,
        margin_box: mb,
        children: [mid].concat(cs_kids)
      ),
      LayoutBox(
        id: mid,
        node_id: node_id,
        kind: BoxListMarker(marker: "•"),
        content: mr,
        padding_box: mr,
        border_box: mr,
        margin_box: mr,
        children: []
      )
    ]
  else
    [
      LayoutBox(
        id: my_id,
        node_id: node_id,
        kind: box_kind,
        content: final_content,
        padding_box: pb,
        border_box: bb,
        margin_box: mb,
        children: cs_kids
      )
    ]
  end

  my_boxes = append_boxes(my_boxes, cs_boxes)

  var out_fix = cs_fix
  var out_rel = cs_rel
  is_cb? = pos != Css.PosStatic
  var out_abs = []

  if is_cb?
    for (abs_parent_bid, abs_nid) in cs_abs
      pos_base = next_id + my_boxes.size
      (p_boxes, _, _, p_fix, p_rel) = layout_positioned_node(ctx, pos_base, abs_nid, cb_rect)
      if my_boxes.get(abs_parent_bid - next_id) is Some(pb_box)
        var upd = pb_box
        upd.children = upd.children.append(pos_base)
        my_boxes = my_boxes.set(abs_parent_bid - next_id, upd) or stop "layout set"
      end
      my_boxes = append_boxes(my_boxes, p_boxes)
      out_fix = append_ints(out_fix, p_fix)
      out_rel = append_rel_shifts(out_rel, p_rel)
    end
  else
    out_abs = cs_abs
  end

  rel_self = rel_shift_for_node(
    pos,
    top_l,
    right_l,
    bottom_l,
    left_l,
    fs,
    avail_w,
    vh,
    my_id,
    is_positioned_root?
  )
  if not rel_self.empty?
    out_rel = append_rel_shifts(out_rel, rel_self)
  end

  (my_boxes, [my_id], out_abs, out_fix, out_rel)
end

fn layout_node(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  node_id: Int,
  x: Float,
  y: Float,
  avail_w: Float
) : (List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float)))
  layout_node_inner(ctx, next_id, node_id, x, y, avail_w, false)
end

fn layout_positioned_node(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  node_id: Int,
  cb: Rect
) : (List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float)))
  ((_, lstyles, _, _), _) = ctx
  lst = lay_style_of(lstyles, node_id)
  (
    (_, _, bs, _),
    (mar, pad, brd, _, _),
    ((w_len, h_len), _, _, (top_l, right_l, bottom_l, left_l)),
    ((fs, _, _, _), _, _),
    _,
    _
  ) =
  lst
  (cb_x, cb_y, cb_w, cb_h) = case cb
    Rect(x: rx, y: ry, w: rw, h: rh): (rx, ry, rw, rh)
  end
  left_px = resolve_pos_offset(left_l, cb_w, fs)
  right_px = resolve_pos_offset(right_l, cb_w, fs)
  top_px = resolve_pos_offset(top_l, cb_h, fs)
  bottom_px = resolve_pos_offset(bottom_l, cb_h, fs)

  h_pad = pad.left + pad.right + brd.left + brd.right
  pos_avail_w = case resolve_length(w_len, cb_w, fs)
    Some(ew):
      content_plus = if bs == Style.BorderBox: max_f(ew, h_pad) else: ew + h_pad
      content_plus + mar.left + mar.right
    None:
      case (left_px, right_px)
        (Some(l), Some(r)): max_f(cb_w - l - r, 0.0)
        (_, _):
          intrinsic_w = measure_min_max_width(ctx, node_id, max_f(cb_w, 120.0))
          min_f(max_f(intrinsic_w, 1.0), max_f(cb_w, 1.0))
      end
  end

  (sub_boxes, sub_kids, sub_abs, sub_fix, sub_rel) = layout_node_inner(
    ctx,
    next_id,
    node_id,
    cb_x,
    cb_y,
    pos_avail_w,
    true
  )
  var pboxes = sub_boxes

  if h_len == Css.LenAuto
    case (top_px, bottom_px)
      (Some(t), Some(b)):
        target_border_h = max_f(cb_h - t - b - mar.top - mar.bottom, 0.0)
        if pboxes.get(0) is Some(cur_b)
          (cur_id, cur_nid, cur_kind, cur_c, cur_bb_h, cur_kids) = case cur_b
            LayoutBox(
              id: a,
              node_id: c,
              kind: d,
              content: e,
              padding_box: _,
              border_box: bb,
              margin_box: _,
              children: g
            ): (a, c, d, e, bb.h, g)
          end
          if target_border_h > cur_bb_h
            v_chrome = pad.top + pad.bottom + brd.top + brd.bottom
            upd_c = Rect(
              x: cur_c.x,
              y: cur_c.y,
              w: cur_c.w,
              h: max_f(target_border_h - v_chrome, cur_c.h)
            )
            (pb, bb, mb) = make_boxes(upd_c, pad, brd, mar)
            pboxes = pboxes.set(
              0,
              LayoutBox(
                id: cur_id,
                node_id: cur_nid,
                kind: cur_kind,
                content: upd_c,
                padding_box: pb,
                border_box: bb,
                margin_box: mb,
                children: cur_kids
              )
            ) or
              stop "layout set"
          end
        end
      (_, _): Unit
    end
  end

  if pboxes.get(0) is Some(lb)
    mb = case lb
      LayoutBox(
        id: _,
        node_id: _,
        kind: _,
        content: _,
        padding_box: _,
        border_box: _,
        margin_box: m,
        children: _
      ): m
    end
    dx = case left_px
      Some(l): (cb_x + l) - mb.x
      None:
        case right_px
          Some(r): (cb_x + cb_w - r - mb.w) - mb.x
          None: 0.0
        end
    end
    dy = case top_px
      Some(t): (cb_y + t) - mb.y
      None:
        case bottom_px
          Some(b): (cb_y + cb_h - b - mb.h) - mb.y
          None: 0.0
        end
    end
    pboxes = shift_subtree_offset(pboxes, lstyles, next_id, next_id, dx, dy, true)
  end

  (pboxes, sub_kids, sub_abs, sub_fix, sub_rel)
end

fn layout_grid_box(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  parent_box_id: Int,
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  ((doc, lstyles, _, vh), _) = ctx
  (
    (disp, _, _, _),
    _,
    _,
    ((fs, _, _, _), (ta, _, _, _), _),
    _,
    ((_, (row_gap, col_gap, _, _)), (gtc, gtr, _, _))
  ) =
  lst
  var grid_children = []
  var p_abs = []
  var p_fix = []
  for cid in children_ids
    continue if hidden_node?(doc, lstyles, cid)
    continue if grid_child_is_whitespace?(doc, cid)
    pos = (lay_style_of(lstyles, cid).0).1
    if pos == Css.PosFixed
      p_fix = p_fix.append(cid)
      continue
    else if pos == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, cid))
      continue
    end
    grid_children = grid_children.append(cid)
  end
  if grid_children.empty?
    return (([], [], p_abs, p_fix, []), content_y)
  end

  explicit_cols = max_i(gtc.size, 1)
  explicit_rows = max_i(gtr.size, 1)
  var num_cols = explicit_cols
  var specs = []
  for cid in grid_children
    (_, _, _, _, _, (_, (_, _, gcol, grow))) = lay_style_of(lstyles, cid)
    (c_opt, c_span) = resolve_grid_axis(gcol, explicit_cols)
    (r_opt, r_span) = resolve_grid_axis(grow, explicit_rows)
    needed_c = case c_opt
      Some(c0): c0 + c_span
      None: c_span
    end
    if needed_c > num_cols
      num_cols = needed_c
    end
    specs = specs.append(
      GridItemSpec(node_id: cid, row_opt: r_opt, row_span: r_span, col_opt: c_opt, col_span: c_span)
    )
  end

  var occupied = Set.empty
  var placed = []

  # Pass 1: explicit row and explicit col
  for sp in specs
    case (sp.row_opt, sp.col_opt)
      (Some(r0), Some(c0)):
        cs = min_i(sp.col_span, max_i(num_cols - c0, 1))
        occupied = grid_mark(occupied, r0, c0, sp.row_span, cs)
        placed = placed.append(
          GridPlacedItem(node_id: sp.node_id, row: r0, col: c0, row_span: sp.row_span, col_span: cs)
        )
      (_, _): Unit
    end
  end

  # Pass 2: explicit row, auto col
  for sp in specs
    case (sp.row_opt, sp.col_opt)
      (Some(r0), None):
        cs = min_i(sp.col_span, num_cols)
        var c = 0
        while c + cs <= num_cols
          break if grid_fits?(occupied, r0, c, sp.row_span, cs)
          c += 1
        end
        if c + cs > num_cols
          c = 0
        end
        occupied = grid_mark(occupied, r0, c, sp.row_span, cs)
        placed = placed.append(
          GridPlacedItem(node_id: sp.node_id, row: r0, col: c, row_span: sp.row_span, col_span: cs)
        )
      (_, _): Unit
    end
  end

  # Pass 3: auto row (with explicit or auto col)
  var cur_r = 0
  var cur_c = 0
  for sp in specs
    continue if sp.row_opt is Some(_)
    case sp.col_opt
      Some(c0):
        cs = min_i(sp.col_span, max_i(num_cols - c0, 1))
        var r = if c0 < cur_c: cur_r + 1 else: cur_r
        while not grid_fits?(occupied, r, c0, sp.row_span, cs)
          r += 1
        end
        occupied = grid_mark(occupied, r, c0, sp.row_span, cs)
        placed = placed.append(
          GridPlacedItem(node_id: sp.node_id, row: r, col: c0, row_span: sp.row_span, col_span: cs)
        )
        cur_r = r
        cur_c = c0 + cs
        if cur_c >= num_cols
          cur_r += 1
          cur_c = 0
        end
      None:
        cs = min_i(sp.col_span, num_cols)
        var r = cur_r
        var c = cur_c
        var found = false
        while not found
          if c + cs > num_cols
            r += 1
            c = 0
          end
          if grid_fits?(occupied, r, c, sp.row_span, cs)
            found = true
            break
          end
          c += 1
        end
        occupied = grid_mark(occupied, r, c, sp.row_span, cs)
        placed = placed.append(
          GridPlacedItem(node_id: sp.node_id, row: r, col: c, row_span: sp.row_span, col_span: cs)
        )
        cur_r = r
        cur_c = c + cs
        if cur_c >= num_cols
          cur_r += 1
          cur_c = 0
        end
    end
  end

  col_widths = size_grid_columns(ctx, disp, fs, gtc, placed, num_cols, content_w, col_gap)

  var col_xs = []
  var cx = content_x
  var cidx = 0
  while cidx < num_cols
    col_xs = col_xs.append(cx)
    cx += (col_widths.get(cidx) or 0.0) + col_gap
    cidx += 1
  end

  var num_rows = gtr.size
  for p in placed
    if p.row + p.row_span > num_rows
      num_rows = p.row + p.row_span
    end
  end
  if num_rows == 0
    return (([], [], p_abs, p_fix, []), content_y)
  end

  var row_heights = []
  var ri = 0
  while ri < num_rows
    base_rh = case gtr.get(ri)
      Some(Css.TrackLength(len)): max_f(resolve_length(len, vh, fs) or 0.0, 0.0)
      Some(Css.TrackMinMax(min_bound: mb, max_bound: _)): max_f(
        resolve_grid_bound_px(mb, vh, fs, 0.0),
        0.0
      )
      Some(Css.TrackFr(_)) | Some(Css.TrackAuto) | None: 0.0
    end
    row_heights = row_heights.append(base_rh)
    ri += 1
  end

  var boxes = []
  var direct_kids = []
  var p_rel = []
  var cur_next = next_id
  var cur_y = content_y
  var spanned_records = []
  var r = 0
  while r < num_rows
    var rh = row_heights.get(r) or 0.0
    for p in placed
      continue if p.row != r
      ix = col_xs.get(p.col) or content_x
      var span_w = 0.0
      var sc = 0
      while sc < p.col_span
        span_w += col_widths.get(p.col + sc) or 0.0
        if sc + 1 < p.col_span
          span_w += col_gap
        end
        sc += 1
      end
      var ih = 0.0
      if Dom.tag_of(doc, p.node_id) is Some(_)
        (s_boxes, s_kids, s_abs, s_fix, s_rel) = layout_node(
          ctx,
          cur_next,
          p.node_id,
          ix,
          cur_y,
          span_w
        )
        cur_next += s_boxes.size
        if s_boxes.first is Some(cb)
          ih = cb.margin_box.h
        end
        boxes = append_boxes(boxes, s_boxes)
        direct_kids = append_ints(direct_kids, s_kids)
        p_abs = append_pairs(p_abs, s_abs)
        p_fix = append_ints(p_fix, s_fix)
        p_rel = append_rel_shifts(p_rel, s_rel)
      else
        ((s_boxes, s_kids, s_abs, s_fix, _), end_iy) = layout_inline_run(
          ctx,
          cur_next,
          parent_box_id,
          [p.node_id],
          ix,
          cur_y,
          span_w,
          ta
        )
        cur_next += s_boxes.size
        ih = max_f(end_iy - cur_y, 0.0)
        boxes = append_boxes(boxes, s_boxes)
        direct_kids = append_ints(direct_kids, s_kids)
        p_abs = append_pairs(p_abs, s_abs)
        p_fix = append_ints(p_fix, s_fix)
      end
      if p.row_span == 1
        if ih > rh
          rh = ih
        end
      else
        spanned_records = spanned_records.append((p.row, p.row_span, ih))
      end
    end

    row_heights = row_heights.set(r, rh) or stop "layout set"
    for (sr, sspan, sih) in spanned_records
      if sr + sspan - 1 == r
        var cur_span_h = 0.0
        var rr = sr
        while rr <= r
          cur_span_h += row_heights.get(rr) or 0.0
          if rr < r
            cur_span_h += row_gap
          end
          rr += 1
        end
        if sih > cur_span_h
          rh += sih - cur_span_h
          row_heights = row_heights.set(r, rh) or stop "layout set"
        end
      end
    end

    cur_y += rh + (if r + 1 < num_rows: row_gap else: 0.0)
    r += 1
  end

  ((boxes, direct_kids, p_abs, p_fix, p_rel), cur_y)
end

fn clear_floats_y(
  lefts: List((Float, Float)),
  rights: List((Float, Float)),
  cur_y: Float,
  mode: Style.ClearMode
) : Float
  return cur_y if mode == Style.ClearNone
  var out_y = cur_y
  if mode == Style.ClearLeft or mode == Style.ClearBoth
    for (by, _) in lefts
      if by > out_y
        out_y = by
      end
    end
  end
  if mode == Style.ClearRight or mode == Style.ClearBoth
    for (by, _) in rights
      if by > out_y
        out_y = by
      end
    end
  end
  out_y
end

fn next_float_drop_y(lefts: List((Float, Float)), rights: List((Float, Float)), cur_y: Float) : Option(
  Float
)
  var best = None
  for (by, _) in lefts
    if by > cur_y + 0.1
      case best
        None: best = Some(by)
        Some(prev):
          if by < prev
            best = Some(by)
          end
      end
    end
  end
  for (by, _) in rights
    if by > cur_y + 0.1
      case best
        None: best = Some(by)
        Some(prev):
          if by < prev
            best = Some(by)
          end
      end
    end
  end
  best
end

fn layout_flow_children(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  parent_box_id: Int,
  container_node_id: Int,
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  before_ov: Option(Text),
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  ((doc, lstyles, _, _), _) = ctx
  (_, _, _, (_, (ta, _, _, nowrap?), (ov_hid?, ell_f?)), (_, (_, ac_opt)), _) = lst
  ellipsis? = ov_hid? and ell_f?
  var boxes = []
  var direct_kids = []
  var p_abs = []
  var p_fix = []
  var p_rel = []
  var cur_next = next_id
  var cursor_y = content_y
  var inline_run = []
  var left_floats = []
  var right_floats = []
  var has_floats? = false
  var extra_before_opt = before_ov

  for cid in children_ids
    cn_kind = case doc.nodes.get(cid)
      Some(Dom.Node(id: _, kind: nk, parent: _, children: _)): nk
      None: continue
    end
    clst = lay_style_of(lstyles, cid)
    (
      (c_disp, c_pos, c_bs, _),
      (c_mar, c_pad, c_brd, _, _),
      ((c_w_len, _), _, _, _),
      ((c_fs, _, _, _), _, _),
      ((c_fm, c_cm), _),
      _
    ) =
    clst
    continue if c_disp == Style.DisplayNone
    if c_pos == Css.PosFixed
      p_fix = p_fix.append(cid)
      continue
    else if c_pos == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, cid))
      continue
    end
    if c_fm != Style.FloatNone and cn_kind is Dom.NodeElement(tag: _, attrs: _)
      if not inline_run.empty? or extra_before_opt is Some(_)
        (run_items0, r_abs, r_fix) = collect_inline_items_run(
          ctx,
          parent_box_id,
          inline_run,
          content_w
        )
        run_items = case extra_before_opt
          Some(bt): emit_inline_text_items(
            container_node_id,
            lst,
            bt,
            false,
            state_text_scale(ctx.1),
            []
          ).concat(run_items0)
          None: run_items0
        end
        extra_before_opt = None
        ((ib, ik, ia, ifx, _), next_y) = layout_inline_items_band(
          lstyles,
          cur_next,
          run_items,
          r_abs,
          r_fix,
          content_x,
          cursor_y,
          content_w,
          ta,
          nowrap?,
          ellipsis?,
          left_floats,
          right_floats,
          state_text_scale(ctx.1)
        )
        cur_next += ib.size
        boxes = append_boxes(boxes, ib)
        direct_kids = append_ints(direct_kids, ik)
        p_abs = append_pairs(p_abs, ia)
        p_fix = append_ints(p_fix, ifx)
        cursor_y = next_y
        inline_run = []
      end
      if c_cm != Style.ClearNone and has_floats?
        cursor_y = clear_floats_y(left_floats, right_floats, cursor_y, c_cm)
      end
      f_chrome = c_pad.left + c_pad.right + c_brd.left + c_brd.right + c_mar.left + c_mar.right
      raw_fw = case resolve_length(c_w_len, content_w, c_fs)
        Some(ew):
          if c_bs == Style.BorderBox
            ew + c_mar.left + c_mar.right
          else
            ew + f_chrome
          end
        None: measure_min_max_width(ctx, cid, content_w)
      end
      fw = min_f(max_f(raw_fw, 16.0), max_f(content_w, 16.0))
      var fy = cursor_y
      var fi_loop = 0
      while has_floats? and fi_loop < 32
        (li, ri) = float_insets_at(left_floats, right_floats, fy)
        break if (li == 0.0 and ri == 0.0) or li + ri + fw <= content_w + 0.5
        case next_float_drop_y(left_floats, right_floats, fy)
          Some(ny): fy = ny
          None: break
        end
        fi_loop += 1
      end
      (fl_li, fl_ri) = if has_floats?: float_insets_at(left_floats, right_floats, fy) else: (
        0.0,
        0.0
      )
      fx = if c_fm == Style.FloatLeft
        content_x + fl_li
      else
        max_f(content_x + content_w - fl_ri - fw, content_x + fl_li)
      end
      (fb_boxes, fb_kids, fb_abs, fb_fix, fb_rel) = layout_node(ctx, cur_next, cid, fx, fy, fw)
      cur_next += fb_boxes.size
      if fb_boxes.first is Some(fb)
        mb = fb.margin_box
        if c_fm == Style.FloatLeft
          left_floats = left_floats.append((mb.y + mb.h, fl_li + mb.w))
        else
          right_floats = right_floats.append((mb.y + mb.h, fl_ri + mb.w))
        end
        has_floats? = true
      end
      boxes = append_boxes(boxes, fb_boxes)
      direct_kids = append_ints(direct_kids, fb_kids)
      p_abs = append_pairs(p_abs, fb_abs)
      p_fix = append_ints(p_fix, fb_fix)
      p_rel = append_rel_shifts(p_rel, fb_rel)
      continue
    end
    is_in? = case cn_kind
      Dom.NodeText(text: _): true
      Dom.NodeComment(text: _) | Dom.NodeDocument: continue
      Dom.NodeElement(tag: ctag, attrs: cattrs):
        if ctag == "input"
          var hidden_inp? = false
          for (ak, av) in cattrs
            if ak == "type"
              hidden_inp? = av.ascii_lowercase == "hidden"
              break
            end
          end
          continue if hidden_inp?
        end
        c_disp == Style.DisplayInline or c_disp == Style.DisplayInlineBlock
    end
    if is_in?
      inline_run = inline_run.append(cid)
    else
      if not inline_run.empty? or extra_before_opt is Some(_)
        (run_items0, r_abs, r_fix) = collect_inline_items_run(
          ctx,
          parent_box_id,
          inline_run,
          content_w
        )
        run_items = case extra_before_opt
          Some(bt): emit_inline_text_items(
            container_node_id,
            lst,
            bt,
            false,
            state_text_scale(ctx.1),
            []
          ).concat(run_items0)
          None: run_items0
        end
        extra_before_opt = None
        ((ib, ik, ia, ifx, _), next_y) = layout_inline_items_band(
          lstyles,
          cur_next,
          run_items,
          r_abs,
          r_fix,
          content_x,
          cursor_y,
          content_w,
          ta,
          nowrap?,
          ellipsis?,
          left_floats,
          right_floats,
          state_text_scale(ctx.1)
        )
        cur_next += ib.size
        boxes = append_boxes(boxes, ib)
        direct_kids = append_ints(direct_kids, ik)
        p_abs = append_pairs(p_abs, ia)
        p_fix = append_ints(p_fix, ifx)
        cursor_y = next_y
        inline_run = []
      end
      if c_cm != Style.ClearNone and has_floats?
        cursor_y = clear_floats_y(left_floats, right_floats, cursor_y, c_cm)
      end
      (blk_x, blk_w) = if has_floats?
        (bli, bri) = float_insets_at(left_floats, right_floats, cursor_y)
        rem_w = content_w - bli - bri
        req_w = resolve_length(c_w_len, content_w, c_fs) or 0.0
        if (bli > 0.0 or bri > 0.0) and (rem_w < 60.0 or (req_w > 0.0 and req_w > rem_w + 0.5))
          cursor_y = clear_floats_y(left_floats, right_floats, cursor_y, Style.ClearBoth)
          (content_x, content_w)
        else
          (content_x + bli, max_f(rem_w, 40.0))
        end
      else
        (content_x, content_w)
      end
      (bb_boxes, bb_kids, bb_abs, bb_fix, bb_rel) = layout_node(
        ctx,
        cur_next,
        cid,
        blk_x,
        cursor_y,
        blk_w
      )
      cur_next += bb_boxes.size
      if bb_boxes.first is Some(cb)
        cursor_y = max_f(cb.margin_box.y + cb.margin_box.h, cursor_y)
      end
      boxes = append_boxes(boxes, bb_boxes)
      direct_kids = append_ints(direct_kids, bb_kids)
      p_abs = append_pairs(p_abs, bb_abs)
      p_fix = append_ints(p_fix, bb_fix)
      p_rel = append_rel_shifts(p_rel, bb_rel)
    end
  end
  if not inline_run.empty? or extra_before_opt is Some(_) or ac_opt is Some(_)
    (run_items0, r_abs, r_fix) = collect_inline_items_run(ctx, parent_box_id, inline_run, content_w)
    block_text_scale = state_text_scale(ctx.1)
    var run_items = case extra_before_opt
      Some(bt): emit_inline_text_items(container_node_id, lst, bt, false, block_text_scale, [])
        .concat(run_items0)
      None: run_items0
    end
    if ac_opt is Some(at)
      run_items = emit_inline_text_items(
        container_node_id,
        lst,
        at,
        false,
        block_text_scale,
        run_items
      )
    end
    ((ib, ik, ia, ifx, _), next_y) = layout_inline_items_band(
      lstyles,
      cur_next,
      run_items,
      r_abs,
      r_fix,
      content_x,
      cursor_y,
      content_w,
      ta,
      nowrap?,
      ellipsis?,
      left_floats,
      right_floats,
      block_text_scale
    )
    boxes = append_boxes(boxes, ib)
    direct_kids = append_ints(direct_kids, ik)
    p_abs = append_pairs(p_abs, ia)
    p_fix = append_ints(p_fix, ifx)
    cursor_y = next_y
  end
  if has_floats?
    cursor_y = clear_floats_y(left_floats, right_floats, cursor_y, Style.ClearBoth)
  end
  ((boxes, direct_kids, p_abs, p_fix, p_rel), cursor_y)
end

fn layout_flex_box(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  parent_box_id: Int,
  lst: (
    (Style.Display, Css.Position, Style.BoxSizing, Bool),
    (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
    (
      (Css.Length, Css.Length),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length)),
      (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
    ),
    ((Float, Float, Bool, Bool), (Style.TextAlign, Style.TextTransform, Bool, Bool), (Bool, Bool)),
    ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
    (
      ((Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool), (Float, Float, Float, Float)),
      (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
    )
  ),
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  ((doc, lstyles, _, _), _) = ctx
  (_, _, _, _, _, (((f_dir, j_cont, a_items, f_wrap?), (row_gap, col_gap, _, _)), _)) = lst
  var visible_children = []
  var p_abs = []
  var p_fix = []
  for cid in children_ids
    continue if hidden_node?(doc, lstyles, cid)
    continue if grid_child_is_whitespace?(doc, cid)
    pos = (lay_style_of(lstyles, cid).0).1
    if pos == Css.PosFixed
      p_fix = p_fix.append(cid)
      continue
    else if pos == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, cid))
      continue
    end
    visible_children = visible_children.append(cid)
  end
  if visible_children.empty?
    return (([], [], p_abs, p_fix, []), content_y)
  end

  if f_dir == Style.FlexColumn
    var boxes = []
    var direct_kids = []
    var p_rel = []
    var cur_next = next_id
    var cy = content_y
    for (idx, cid) in visible_children.enumerate
      (sb, sk, sa, sf, sr) = layout_node(ctx, cur_next, cid, content_x, cy, content_w)
      cur_next += sb.size
      if sb.first is Some(cb)
        cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
      end
      if idx + 1 < visible_children.size
        cy += row_gap
      end
      boxes = append_boxes(boxes, sb)
      direct_kids = append_ints(direct_kids, sk)
      p_abs = append_pairs(p_abs, sa)
      p_fix = append_ints(p_fix, sf)
      p_rel = append_rel_shifts(p_rel, sr)
    end
    return ((boxes, direct_kids, p_abs, p_fix, p_rel), cy)
  end

  n_items = visible_children.size
  var flex_specs = []
  for cid in visible_children
    (
      _,
      (cmar, _, _, _, _),
      ((cw_len, _), _, _, _),
      ((cfs, _, _, _), _, _),
      _,
      ((_, (_, _, cfgrow, cfshrink)), _)
    ) =
    lay_style_of(lstyles, cid)
    w_res_opt = resolve_length(cw_len, content_w, cfs)
    explicit_w? = w_res_opt is Some(_)
    bw = case w_res_opt
      Some(explicit): explicit + cmar.left + cmar.right
      None:
        if not f_wrap? and
          n_items == 1 and
          cw_len == Css.LenAuto and
          cfgrow > 0.0 and
          cfshrink > 0.0
          content_w
        else
          measure_min_max_width(ctx, cid, content_w)
        end
    end
    flex_specs = flex_specs.append((cid, bw, cfgrow, cfshrink, explicit_w?))
  end

  # Partition into wrapped lines when flex-wrap: wrap is enabled, otherwise one line
  var lines = []
  if f_wrap?
    var cur_line = []
    var cur_w = 0.0
    for (cid, bw, g, s, _) in flex_specs
      needed = if cur_line.empty?: bw else: col_gap + bw
      if not cur_line.empty? and cur_w + needed > content_w + 0.5
        lines = lines.append(cur_line)
        cur_line = [(cid, bw, g, s)]
        cur_w = bw
      else
        cur_line = cur_line.append((cid, bw, g, s))
        cur_w += needed
      end
    end
    if not cur_line.empty?
      lines = lines.append(cur_line)
    end
  else
    var one_line = []
    for (cid, bw0, g0, s0, explicit_w?) in flex_specs
      bw = if g0 > 0.0 and not explicit_w?
        min_f(
          bw0,
          max_f(content_w - col_gap * (if n_items > 1: n_items - 1 else: 0).to_float, 0.0) /
            n_items.to_float
        )
      else
        bw0
      end
      one_line = one_line.append((cid, bw, g0, s0))
    end
    lines = [one_line]
  end

  var boxes = []
  var direct_kids = []
  var p_rel = []
  var cur_next = next_id
  var cur_y = content_y

  for (line_idx, line_items) in lines.enumerate
    ln_n = line_items.size
    ln_gap_cnt = if ln_n > 1: ln_n - 1 else: 0
    ln_total_gap = col_gap * ln_gap_cnt.to_float
    ln_avail = max_f(content_w - ln_total_gap, 0.0)
    var ln_basis = 0.0
    var ln_grow = 0.0
    var ln_shrink_w = 0.0
    for (_, bw, g, s) in line_items
      ln_basis += bw
      ln_grow += g
      ln_shrink_w += bw * s
    end
    extra = max_f(ln_avail - ln_basis, 0.0)
    overflow_w = max_f(ln_basis - ln_avail, 0.0)
    var item_widths = []
    for (_, bw, g, s) in line_items
      final_w = if ln_grow > 0.0 and extra > 0.0
        bw + extra * (g / ln_grow)
      else if overflow_w > 0.0 and ln_shrink_w > 0.0
        max_f(bw - overflow_w * ((bw * s) / ln_shrink_w), 0.0)
      else if overflow_w > 0.0 and ln_basis > 0.0
        bw * (ln_avail / ln_basis)
      else
        bw
      end
      floor_w = if s == 0.0: bw else: min_f(bw, 24.0)
      item_widths = item_widths.append(max_f(final_w, floor_w))
    end

    used_sum = item_widths.sum + ln_total_gap
    free_space = max_f(content_w - used_sum, 0.0)
    (lead_x, between_gap) = case j_cont
      Style.JustifyStart: (0.0, col_gap)
      Style.JustifyCenter: (free_space / 2.0, col_gap)
      Style.JustifyEnd: (free_space, col_gap)
      Style.JustifySpaceBetween: if ln_n > 1: (0.0, col_gap + free_space / (ln_n - 1).to_float) else: (
        0.0,
        col_gap
      )
      Style.JustifySpaceAround:
        pad_gap = free_space / ln_n.to_float
        (pad_gap / 2.0, col_gap + pad_gap)
    end

    var cx = content_x + lead_x
    var max_h = 0.0
    var item_entries = []
    for (idx, (cid, _, _, _)) in line_items.enumerate
      iw = item_widths.get(idx) or 80.0
      item_base = cur_next
      sub = layout_node(ctx, item_base, cid, cx, cur_y, iw)
      cur_next += sub.0.size
      ih = case sub.0.first
        Some(cb): cb.margin_box.h
        None: 0.0
      end
      if ih > max_h
        max_h = ih
      end
      item_entries = item_entries.append((item_base, sub, ih))
      cx += iw + between_gap
    end

    for (item_base, sub, ih) in item_entries
      (sb, sk, sa, sf, sr) = sub
      dy = case a_items
        Style.AlignCenter: (max_h - ih) / 2.0
        Style.AlignEnd: max_h - ih
        Style.AlignStart | Style.AlignStretch: 0.0
      end
      ibs = if dy > 0.0
        shift_subtree_offset(sb, lstyles, item_base, item_base, 0.0, dy, false)
      else
        sb
      end
      boxes = append_boxes(boxes, ibs)
      direct_kids = append_ints(direct_kids, sk)
      p_abs = append_pairs(p_abs, sa)
      p_fix = append_ints(p_fix, sf)
      p_rel = append_rel_shifts(p_rel, sr)
    end
    cur_y += max_h + (if line_idx + 1 < lines.size: row_gap else: 0.0)
  end

  ((boxes, direct_kids, p_abs, p_fix, p_rel), cur_y)
end

fn layout_table_box(
  ctx: (
    (
      Dom.Document,
      List(
        (
          (Style.Display, Css.Position, Style.BoxSizing, Bool),
          (Style.Edges, Style.Edges, Style.Edges, Bool, Bool),
          (
            (Css.Length, Css.Length),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length)),
            (Option(Css.Length), Option(Css.Length), Option(Css.Length), Option(Css.Length))
          ),
          (
            (Float, Float, Bool, Bool),
            (Style.TextAlign, Style.TextTransform, Bool, Bool),
            (Bool, Bool)
          ),
          ((Style.FloatMode, Style.ClearMode), (Option(Text), Option(Text))),
          (
            (
              (Style.FlexDir, Style.JustifyContent, Style.AlignItems, Bool),
              (Float, Float, Float, Float)
            ),
            (List(Css.GridTrack), List(Css.GridTrack), Css.GridPlacement, Css.GridPlacement)
          )
        )
      ),
      Float,
      Float
    ),
    (Map(Int, Text), Set(Int), Set(Int), (Map(Text, (Int, Int)), TextMetricScale))
  ),
  next_id: Int,
  table_node_id: Int,
  content_x: Float,
  content_y: Float,
  content_w: Float
) : ((List(LayoutBox), List(Int), List((Int, Int)), List(Int), List((Int, Float, Float))), Float)
  ((doc, lstyles, _, _), _) = ctx
  rows = collect_table_rows(doc, lstyles, table_node_id)
  return (empty_sublayout(), content_y) if rows.empty?

  var all_row_cells = []
  var max_cols = 0
  for rid in rows
    cells = collect_row_cells(doc, lstyles, rid)
    all_row_cells = all_row_cells.append(cells)
    if cells.size > max_cols
      max_cols = cells.size
    end
  end
  return (empty_sublayout(), content_y) if max_cols == 0

  final_cols = if max_cols == 1
    [content_w]
  else
    var col_widths = []
    for cells in all_row_cells
      for (ci, cid) in cells.enumerate
        if ci < col_widths.size and
          (col_widths.get(ci) or 0.0) >= content_w and
          ((lay_style_of(lstyles, cid).2).0).0 == Css.LenAuto
          continue
        end
        cw = max_f(measure_min_max_width(ctx, cid, content_w), 20.0)
        if ci >= col_widths.size
          col_widths = col_widths.append(cw)
        else
          prev = col_widths.get(ci) or 0.0
          if cw > prev
            col_widths = col_widths.set(ci, cw) or stop "layout set"
          end
        end
      end
    end
    total_w = col_widths.sum
    if total_w > content_w and total_w > 0.0
      scale = content_w / total_w
      col_widths.map(fn(w) max_f(w * scale, 12.0) end)
    else if total_w < content_w and total_w > 0.0
      tbl_w_len = ((lay_style_of(lstyles, table_node_id).2).0).0
      if tbl_w_len != Css.LenAuto
        scale = content_w / total_w
        col_widths.map(fn(w) w * scale end)
      else
        col_widths
      end
    else
      col_widths
    end
  end

  var boxes = []
  var direct_kids = []
  var p_abs = []
  var p_fix = []
  var p_rel = []
  var cur_next = next_id
  var cy = content_y
  row_w = final_cols.sum
  for (ri, rid) in rows.enumerate
    (_, (rmar, rpad, rbrd, _, _), _, _, _, _) = lay_style_of(lstyles, rid)
    row_box_id = cur_next
    row_start_idx = boxes.size
    boxes = boxes.append(
      make_box(
        row_box_id,
        rid,
        BoxTableRow,
        Rect(x: content_x, y: cy, w: row_w, h: 0.0),
        rpad,
        rbrd,
        rmar
      )
    )
    direct_kids = direct_kids.append(row_box_id)
    cur_next += 1

    cells = all_row_cells.get(ri) or []
    var cx = content_x
    var row_h = 0.0
    var row_cell_kids = []
    for (ci, cid) in cells.enumerate
      cw = final_cols.get(ci) or 40.0
      (sb, sk, sa, sf, sr) = layout_node(ctx, cur_next, cid, cx, cy, cw)
      cur_next += sb.size
      if sb.first is Some(cb)
        if cb.margin_box.h > row_h
          row_h = cb.margin_box.h
        end
      end
      boxes = append_boxes(boxes, sb)
      row_cell_kids = append_ints(row_cell_kids, sk)
      p_abs = append_pairs(p_abs, sa)
      p_fix = append_ints(p_fix, sf)
      p_rel = append_rel_shifts(p_rel, sr)
      cx += cw
    end
    r_content = Rect(x: content_x, y: cy, w: row_w, h: row_h)
    (pb, bb, mb) = make_boxes(r_content, rpad, rbrd, rmar)
    boxes = boxes.set(
      row_start_idx,
      LayoutBox(
        id: row_box_id,
        node_id: rid,
        kind: BoxTableRow,
        content: r_content,
        padding_box: pb,
        border_box: bb,
        margin_box: mb,
        children: row_cell_kids
      )
    ) or
      stop "layout set"
    cy += row_h
  end
  ((boxes, direct_kids, p_abs, p_fix, p_rel), cy)
end

## Computes the full `LayoutTree` for `doc` and `styles` at `viewport_w` x `viewport_h`.
fn compute_layout(doc: Dom.Document, styles: Style.StyleTree, viewport_w: Float, viewport_h: Float) : LayoutTree
  compute_layout_with_forms(doc, styles, viewport_w, viewport_h, {}, Set.empty)
end

## Computes layout taking live `form_values` and `checked_boxes` state into account.
fn compute_layout_with_forms(
  doc: Dom.Document,
  styles: Style.StyleTree,
  viewport_w: Float,
  viewport_h: Float,
  form_values: Map(Int, Text),
  checked_boxes: Set(Int)
) : LayoutTree
  compute_layout_with_assets(doc, styles, viewport_w, viewport_h, form_values, checked_boxes, {})
end

## Computes layout taking live form values, checkboxes, and decoded natural image dimensions into account.
fn compute_layout_with_assets(
  doc: Dom.Document,
  styles: Style.StyleTree,
  viewport_w: Float,
  viewport_h: Float,
  form_values: Map(Int, Text),
  checked_boxes: Set(Int),
  image_dims: Map(Text, (Int, Int))
) : LayoutTree
  compute_layout_with_state(
    doc,
    styles,
    viewport_w,
    viewport_h,
    form_values,
    checked_boxes,
    Dom.initial_open_details(doc).to_set,
    image_dims
  )
end

## Computes full layout with live form values, checkboxes, open `<details>` state, and image dimensions.
fn compute_layout_with_state(
  doc: Dom.Document,
  styles: Style.StyleTree,
  viewport_w: Float,
  viewport_h: Float,
  form_values: Map(Int, Text),
  checked_boxes: Set(Int),
  open_details: Set(Int),
  image_dims: Map(Text, (Int, Int))
) : LayoutTree
  compute_layout_with_metrics(
    doc,
    styles,
    viewport_w,
    viewport_h,
    form_values,
    checked_boxes,
    open_details,
    image_dims,
    default_text_metric_scale()
  )
end

## Computes full layout with live state, image dimensions, and calibrated text metric scaling.
fn compute_layout_with_metrics(
  doc: Dom.Document,
  styles: Style.StyleTree,
  viewport_w: Float,
  viewport_h: Float,
  form_values: Map(Int, Text),
  checked_boxes: Set(Int),
  open_details: Set(Int),
  image_dims: Map(Text, (Int, Int)),
  text_scale: TextMetricScale
) : LayoutTree
  vw = max_f(viewport_w, 120.0)
  vh = max_f(viewport_h, 120.0)
  raw_styles = case styles
    Style.StyleTree(styles: sl, rule_count: _): sl
  end
  var lstyles = []
  for st in raw_styles
    lstyles = lstyles.append(unpack_style(st))
  end
  ctx = (
    (doc, lstyles, vw, vh),
    (form_values, checked_boxes, open_details, (image_dims, text_scale))
  )
  root_box_id = 0
  var all_boxes = [
    make_box(
      root_box_id,
      doc.root,
      BoxBlock,
      Rect(x: 0.0, y: 0.0, w: vw, h: 0.0),
      zero_edges,
      zero_edges,
      zero_edges
    )
  ]
  var root_kids = []
  var rem_abs = []
  var rem_fixed = []
  var rem_rel = []
  var cur_next = 1
  var cy = 0.0

  root_children = case doc.nodes.get(doc.root)
    Some(rn): rn.children
    None: []
  end
  for cid in root_children
    continue if hidden_node?(doc, lstyles, cid)
    pos = (lay_style_of(lstyles, cid).0).1
    if pos == Css.PosFixed
      rem_fixed = rem_fixed.append(cid)
      continue
    else if pos == Css.PosAbsolute
      rem_abs = rem_abs.append((root_box_id, cid))
      continue
    end
    (sb, sk, sa, sf, sr) = layout_node(ctx, cur_next, cid, 0.0, cy, vw)
    cur_next += sb.size
    if sb.first is Some(cb)
      cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
    end
    all_boxes = append_boxes(all_boxes, sb)
    root_kids = append_ints(root_kids, sk)
    rem_abs = append_pairs(rem_abs, sa)
    rem_fixed = append_ints(rem_fixed, sf)
    rem_rel = append_rel_shifts(rem_rel, sr)
  end

  if all_boxes.get(0) is Some(rb0)
    var r_init = rb0
    r_init.children = root_kids
    all_boxes = all_boxes.set(0, r_init) or stop "layout set"
  end

  content_h = max_f(cy, vh)
  icb = Rect(x: 0.0, y: 0.0, w: vw, h: vh)

  for (abs_parent_bid, abs_nid) in rem_abs
    pos_base = all_boxes.size
    (pb_boxes, _, _, pb_fix, pb_rel) = layout_positioned_node(ctx, pos_base, abs_nid, icb)
    if all_boxes.get(abs_parent_bid) is Some(pb)
      var upd = pb
      upd.children = upd.children.append(pos_base)
      all_boxes = all_boxes.set(abs_parent_bid, upd) or stop "layout set"
    end
    all_boxes = append_boxes(all_boxes, pb_boxes)
    rem_fixed = append_ints(rem_fixed, pb_fix)
    rem_rel = append_rel_shifts(rem_rel, pb_rel)
  end

  for fixed_nid in rem_fixed
    pos_base = all_boxes.size
    (fx_boxes, _, _, _, fx_rel) = layout_positioned_node(ctx, pos_base, fixed_nid, icb)
    if all_boxes.get(0) is Some(rb)
      var upd = rb
      upd.children = upd.children.append(pos_base)
      all_boxes = all_boxes.set(0, upd) or stop "layout set"
    end
    all_boxes = append_boxes(all_boxes, fx_boxes)
    rem_rel = append_rel_shifts(rem_rel, fx_rel)
  end

  for (rel_bid, rdx, rdy) in rem_rel
    continue if rdx == 0.0 and rdy == 0.0
    var shift_stack = [(rel_bid, true)]
    while not shift_stack.empty?
      (cur_id, root_s?) = shift_stack.last or (rel_bid, false)
      shift_stack = shift_stack.take(shift_stack.size - 1)
      if all_boxes.get(cur_id) is Some(lb)
        (lb_nid, lb_kind, lb_c, lb_p, lb_b, lb_m, kids) = case lb
          LayoutBox(
            id: _,
            node_id: a,
            kind: b,
            content: c,
            padding_box: d,
            border_box: e,
            margin_box: f,
            children: g
          ): (a, b, c, d, e, f, g)
        end
        if not root_s? and (lay_style_of(lstyles, lb_nid).0).1 == Css.PosFixed
          continue
        end
        updated = LayoutBox(
          id: cur_id,
          node_id: lb_nid,
          kind: lb_kind,
          content: rect_shift(lb_c, rdx, rdy),
          padding_box: rect_shift(lb_p, rdx, rdy),
          border_box: rect_shift(lb_b, rdx, rdy),
          margin_box: rect_shift(lb_m, rdx, rdy),
          children: kids
        )
        all_boxes = all_boxes.set(cur_id, updated) or stop "layout set"
        for cid in kids
          shift_stack = shift_stack.append((cid, false))
        end
      end
    end
  end

  if all_boxes.get(0) is Some(rb)
    var r_upd = rb
    r_upd.content = Rect(x: 0.0, y: 0.0, w: vw, h: content_h)
    r_upd.padding_box = r_upd.content
    r_upd.border_box = r_upd.content
    r_upd.margin_box = r_upd.content
    all_boxes = all_boxes.set(0, r_upd) or stop "layout set"
  end

  var node_to_box = {}
  for lb in all_boxes
    (lb_id, lb_nid, lb_kind) = case lb
      LayoutBox(
        id: a,
        node_id: b,
        kind: c,
        content: _,
        padding_box: _,
        border_box: _,
        margin_box: _,
        children: _
      ): (a, b, c)
    end
    case lb_kind
      BoxListMarker(marker: _): Unit
      BoxBlock | BoxInline | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxHr | BoxText(
        text: _
      ) | BoxInput(input_type: _, name: _, value: _, placeholder: _, checked?: _) | BoxButton(
        label: _,
        form_id: _,
        name: _,
        value: _
      ) | BoxImage(alt: _, src: _) | BoxSvg(node_id: _):
        if not node_to_box.has?(lb_nid)
          node_to_box = node_to_box.set(lb_nid, lb_id)
        end
        var cur_p = case doc.nodes.get(lb_nid)
          Some(n): n.parent
          None: None
        end
        while cur_p is Some(pid)
          break if node_to_box.has?(pid)
          break if not inline_node?(doc, lstyles, pid)
          node_to_box = node_to_box.set(pid, lb_id)
          cur_p = case doc.nodes.get(pid)
            Some(pn): pn.parent
            None: None
          end
        end
    end
  end

  LayoutTree(
    root: root_box_id,
    viewport_w: vw,
    viewport_h: vh,
    content_height: content_h,
    boxes: all_boxes,
    node_to_box: node_to_box
  )
end

## Looks up the primary `LayoutBox` for DOM `node_id`.
fn box_for_node(tree: LayoutTree, node_id: Int) : Option(LayoutBox)
  bid = try tree.node_to_box.get(node_id)
  tree.boxes.get(bid)
end

## Returns `true` when `node_id` has non-hidden CSS visibility and a non-empty laid-out box.
fn visible?(doc: Dom.Document, styles: Style.StyleTree, tree: LayoutTree, node_id: Int) : Bool
  var cur = Some(node_id)
  while cur is Some(id)
    (disp, vh?, op) = case Style.style_of(styles, id)
      Style.ComputedStyle(
        display: a,
        color: _,
        bg_color: _,
        bg_gradient: _,
        bg_image_url: _,
        border_color: _,
        border_width: _,
        border_radius: _,
        margin: _,
        margin_left_auto?: _,
        margin_right_auto?: _,
        padding: _,
        width: _,
        height: _,
        min_width: _,
        max_width: _,
        min_height: _,
        max_height: _,
        overflow_hidden?: _,
        overflow_scroll?: _,
        font_size: _,
        line_height: _,
        bold?: _,
        italic?: _,
        underline?: _,
        monospace?: _,
        font_family: _,
        text_align: _,
        box_sizing: _,
        flex_dir: _,
        justify_content: _,
        align_items: _,
        flex_wrap?: _,
        gap: _,
        row_gap: _,
        column_gap: _,
        flex_grow: _,
        flex_shrink: _,
        box_shadow: _,
        grid_template_columns: _,
        grid_template_rows: _,
        grid_column: _,
        grid_row: _,
        position: _,
        top: _,
        right: _,
        bottom: _,
        left: _,
        z_index: _,
        opacity: b,
        white_space_pre?: _,
        white_space_nowrap?: _,
        text_transform: _,
        text_overflow_ellipsis?: _,
        float_mode: _,
        clear_mode: _,
        before_content: _,
        after_content: _,
        visibility_hidden?: c,
        custom_props: _
      ): (a, c, b)
    end
    if disp == Style.DisplayNone or vh? or op <= 0.0
      return false
    end
    cur = case doc.nodes.get(id)
      Some(n): n.parent
      None: None
    end
  end
  case box_for_node(tree, node_id)
    Some(lb): lb.border_box.w > 0.0 and lb.border_box.h > 0.0
    None: false
  end
end

## Returns `(node_id, border_box)` pairs for any boxes extending past `viewport_w` horizontally.
fn overflows_viewport_x(tree: LayoutTree) : List((Int, Rect))
  var out = []
  for lb in tree.boxes
    (nid, bb) = case lb
      LayoutBox(
        id: _,
        node_id: a,
        kind: _,
        content: _,
        padding_box: _,
        border_box: b,
        margin_box: _,
        children: _
      ): (a, b)
    end
    continue if nid == 0
    if bb.x + bb.w > tree.viewport_w + 1.0 or bb.x < -1.0
      out = out.append((nid, bb))
    end
  end
  out
end

## Returns `true` when rectangles `a` and `b` overlap with positive area.
fn boxes_overlap?(a: Rect, b: Rect) : Bool
  a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end

fn render_box_outline(tree: LayoutTree, box_id: Int, depth: Int, rem: Int, acc: List(Text)) : (
  Int,
  List(Text)
)
  return (0, acc) if rem <= 0
  case tree.boxes.get(box_id)
    None: (rem, acc)
    Some(lb):
      indent = "  ".repeat(depth)
      kind_name = case lb.kind
        BoxBlock: "Block"
        BoxInline: "Inline"
        BoxFlex: "Flex"
        BoxGrid: "Grid"
        BoxTable: "Table"
        BoxTableRow: "TableRow"
        BoxTableCell: "TableCell"
        BoxText(text: t): "Text(\"#{t}\")"
        BoxInput(input_type: it, name: n, value: _, placeholder: _, checked?: _): "Input(#{it}, #{n})"
        BoxButton(label: l, form_id: _, name: _, value: _): "Button(\"#{l}\")"
        BoxImage(alt: a, src: _): "Img(\"#{a}\")"
        BoxSvg(node_id: nid): "Svg(##{nid})"
        BoxHr: "Hr"
        BoxListMarker(marker: m): "Marker(#{m})"
      end
      bb = lb.border_box
      line = "#{indent}[node #{lb.node_id}] #{kind_name} @ (#{bb.x.round}, #{bb.y.round}, #{bb.w
        .round}x#{bb.h.round})"
      var next_rem = rem - 1
      var out = acc.append(line)
      for cid in lb.children
        break if next_rem <= 0
        (nr, no) = render_box_outline(tree, cid, depth + 1, next_rem, out)
        next_rem = nr
        out = no
      end
      (next_rem, out)
  end
end

## Formats an indented layout tree outline up to `max_boxes` lines.
fn to_outline(tree: LayoutTree, max_boxes: Int) : Text
  (_, lines) = render_box_outline(tree, tree.root, 0, max_boxes, [])
  lines.join("\n")
end

test "layout computes flexbox row, wrapping text, table cells, and overflow detection"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, flex_id) = Dom.add_element(d2, body_id, "div", [("class", "row")])
  (d4, c1) = Dom.add_element(d3, flex_id, "div", [("class", "card")])
  (d5, _) = Dom.add_text(d4, c1, "Alpha")
  (d6, c2) = Dom.add_element(d5, flex_id, "div", [("class", "card")])
  (d7, _) = Dom.add_text(d6, c2, "Beta")
  (d8, wide) = Dom.add_element(d7, body_id, "div", [("style", "width: 900px;")])
  (d9, _) = Dom.add_text(d8, wide, "Too wide")

  sheet = Css.parse_stylesheet(
    """
    .row { display: flex; gap: 16px; }
    .card { flex-grow: 1; padding: 10px; }
    """
  )
  st = Style.compute_styles(d9, [sheet])
  tree = compute_layout(d9, st, 400.0, 800.0)
  b1 = box_for_node(tree, c1) or stop "b1"
  b2 = box_for_node(tree, c2) or stop "b2"
  assert b1.border_box.y == b2.border_box.y
  assert b2.border_box.x > b1.border_box.x
  assert not boxes_overlap?(b1.border_box, b2.border_box)
  assert visible?(d9, st, tree, c1)
  overflows = overflows_viewport_x(tree)
  assert not overflows.empty?
end

test "CSS Grid layout handles repeat/minmax/fr/auto/px/% tracks, gaps, spans, and auto-placement"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, grid_id) = Dom.add_element(d2, body_id, "div", [("class", "grid")])
  (d4, g1) = Dom.add_element(d3, grid_id, "div", [("id", "g1")])
  (d5, _) = Dom.add_text(d4, g1, "Banner")
  (d6, g2) = Dom.add_element(d5, grid_id, "div", [("id", "g2")])
  (d7, _) = Dom.add_text(d6, g2, "Left")
  (d8, g3) = Dom.add_element(d7, grid_id, "div", [("id", "g3")])
  (d9, _) = Dom.add_text(d8, g3, "Mid")
  (d10, g4) = Dom.add_element(d9, grid_id, "div", [("id", "g4")])
  (d11, _) = Dom.add_text(d10, g4, "Right")

  sheet = Css.parse_stylesheet(
    """
    body { margin: 0; }
    .grid {
      display: grid;
      grid-template-columns: 100px repeat(2, minmax(0, 1fr));
      row-gap: 10px;
      column-gap: 20px;
      width: 540px;
    }
    #g1 { grid-column: span 2 / span 2; }
    #g4 { grid-column: 1 / -1; }
    """
  )
  st = Style.compute_styles(d11, [sheet])
  tree = compute_layout(d11, st, 800.0, 600.0)
  b1 = box_for_node(tree, g1) or stop "g1"
  b2 = box_for_node(tree, g2) or stop "g2"
  b3 = box_for_node(tree, g3) or stop "g3"
  b4 = box_for_node(tree, g4) or stop "g4"
  # Cols: 100px, 200px, 200px (540 - 40 gaps = 500 -> 100 + 200 + 200)
  # g1 spans col 0 + col 1 + col_gap = 100 + 200 + 20 = 320px
  assert b1.border_box.x == 0.0
  assert b1.border_box.w == 320.0
  # g2 auto-placed into col 2 on row 0: x = 100 + 20 + 200 + 20 = 340
  assert b2.border_box.y == b1.border_box.y
  assert b2.border_box.x == 340.0
  assert b2.border_box.w == 200.0
  # g3 wraps to row 1 col 0
  assert b3.border_box.y > b1.border_box.y
  assert b3.border_box.x == 0.0
  assert b3.border_box.w == 100.0
  # g4 spans all 3 columns (1 / -1) on row 2
  assert b4.border_box.y > b3.border_box.y
  assert b4.border_box.x == 0.0
  assert b4.border_box.w == 540.0
end

test "position relative, absolute containing block, and fixed viewport placement"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, rel_id) = Dom.add_element(d2, body_id, "div", [("id", "rel")])
  (d4, norm_id) = Dom.add_element(d3, rel_id, "div", [("id", "norm")])
  (d5, _) = Dom.add_text(d4, norm_id, "Normal")
  (d6, abs_id) = Dom.add_element(d5, rel_id, "div", [("id", "abs")])
  (d7, _) = Dom.add_text(d6, abs_id, "Badge")
  (d8, sib_id) = Dom.add_element(d7, body_id, "div", [("id", "sib")])
  (d9, _) = Dom.add_text(d8, sib_id, "Sibling")
  (d10, fix_id) = Dom.add_element(d9, body_id, "div", [("id", "fix")])
  (d11, _) = Dom.add_text(d10, fix_id, "Fixed")

  sheet = Css.parse_stylesheet(
    """
    body { margin: 0; }
    #rel { position: relative; top: 20px; left: 10px; width: 300px; height: 100px; padding: 10px; }
    #abs { position: absolute; top: 5px; right: 5px; width: 60px; height: 20px; }
    #sib { height: 30px; }
    #fix { position: fixed; bottom: 10px; right: 20px; width: 80px; height: 24px; }
    """
  )
  st = Style.compute_styles(d11, [sheet])
  tree = compute_layout(d11, st, 800.0, 600.0)
  rel_b = box_for_node(tree, rel_id) or stop "rel"
  abs_b = box_for_node(tree, abs_id) or stop "abs"
  sib_b = box_for_node(tree, sib_id) or stop "sib"
  fix_b = box_for_node(tree, fix_id) or stop "fix"

  # Sibling sits immediately below rel's original flow box (height 100 + 20 pad = 120), undisturbed by rel's top:20px!
  assert sib_b.border_box.y == 120.0
  # Rel is visually shifted to (10, 20)
  assert rel_b.border_box.x == 10.0
  assert rel_b.border_box.y == 20.0
  # Abs is positioned inside rel's shifted padding_box (x=10..330, y=20..140)
  assert abs_b.border_box.y == 25.0
  assert abs_b.border_box.x == 330.0 - 5.0 - 60.0
  # Fixed is positioned relative to 800x600 viewport
  assert fix_b.border_box.x == 800.0 - 20.0 - 80.0
  assert fix_b.border_box.y == 600.0 - 10.0 - 24.0
end

test "layout handles inline box chrome, floats/clear, ::before/::after content, text-transform, and ellipsis"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, p_code) = Dom.add_element(d2, body_id, "p", [])
  (d4, code_id) = Dom.add_element(d3, p_code, "code", [])
  (d5, code_txt) = Dom.add_text(d4, code_id, "mo test")
  (d6, fl_id) = Dom.add_element(d5, body_id, "div", [("id", "fl")])
  (d7, _) = Dom.add_text(d6, fl_id, "Float")
  (d8, fr_id) = Dom.add_element(d7, body_id, "div", [("id", "fr")])
  (d9, _) = Dom.add_text(d8, fr_id, "Right")
  (d10, mid_p) = Dom.add_element(d9, body_id, "p", [("id", "mid")])
  (d11, _) = Dom.add_text(d10, mid_p, "Between floats")
  (d12, clr_id) = Dom.add_element(d11, body_id, "div", [("id", "clr")])
  (d13, _) = Dom.add_text(d12, clr_id, "Cleared")
  (d14, ell_id) = Dom.add_element(d13, body_id, "div", [("id", "ell")])
  (d15, ell_txt) = Dom.add_text(d14, ell_id, "very long heading that overflows")
  (d16, badge_id) = Dom.add_element(d15, body_id, "span", [("id", "badge")])
  (d17, _) = Dom.add_text(d16, badge_id, "tag")

  sheet = Css.parse_stylesheet(
    """
    body { margin: 0; }
    #fl { float: left; width: 100px; height: 80px; }
    #fr { float: right; width: 120px; height: 90px; }
    #mid { margin: 0; }
    #clr { clear: both; height: 20px; }
    #ell { width: 120px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; text-transform: uppercase; }
    #badge::before { content: "#"; }
    #badge::after { content: "!"; }
    """
  )
  st = Style.compute_styles(d17, [sheet])
  tree = compute_layout(d17, st, 600.0, 600.0)

  # Inline <code> keeps UA padding (1px 4px) in border_box vs content box
  code_b = box_for_node(tree, code_txt) or stop "code_b"
  assert code_b.border_box.w > code_b.content.w
  assert code_b.border_box.h > code_b.content.h

  # Floats sit left and right on same y, #mid fits between them, #clr drops below both (90px)
  fl_b = box_for_node(tree, fl_id) or stop "fl_b"
  fr_b = box_for_node(tree, fr_id) or stop "fr_b"
  mid_b = box_for_node(tree, mid_p) or stop "mid_b"
  clr_b = box_for_node(tree, clr_id) or stop "clr_b"
  assert fl_b.border_box.x == 0.0 and fl_b.border_box.y == fr_b.border_box.y
  assert fr_b.border_box.x == 600.0 - 120.0
  assert mid_b.content.x == 100.0
  assert mid_b.content.w == 600.0 - 100.0 - 120.0
  assert clr_b.border_box.y >= fl_b.border_box.y + 90.0

  # Ellipsis + uppercase transforms and truncates to <= 120px
  ell_b = box_for_node(tree, ell_txt) or stop "ell_b"
  assert ell_b.border_box.w <= 120.01
  assert ell_b.kind is BoxText(text: et) and et.contains?("VERY") and et.ends_with?("…")

  # Pseudo-elements emit "#" and "!" text boxes alongside "tag"
  has_hash = tree.boxes.any?(fn(lb) lb.kind is BoxText(text: t) and t == "#" end)
  has_bang = tree.boxes.any?(fn(lb) lb.kind is BoxText(text: t) and t == "!" end)
  assert has_hash and has_bang
end

test "layout resolves srcset img, <select> value from form_values, and <details> open/closed visibility"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, pic_img) = Dom.add_element(
    d2,
    body_id,
    "img",
    [("src", "/skip.avif"), ("srcset", "/chosen.png 1x, /huge.png 2x"), ("alt", "Pic")]
  )
  (d4, sel_id) = Dom.add_element(d3, body_id, "select", [("name", "theme")])
  (d5, o1) = Dom.add_element(d4, sel_id, "option", [("value", "light")])
  (d6, _) = Dom.add_text(d5, o1, "Light Theme")
  (d7, o2) = Dom.add_element(d6, sel_id, "option", [("value", "dark")])
  (d8, _) = Dom.add_text(d7, o2, "Dark Theme")
  (d9, det_id) = Dom.add_element(d8, body_id, "details", [])
  (d10, sum_id) = Dom.add_element(d9, det_id, "summary", [])
  (d11, _) = Dom.add_text(d10, sum_id, "FAQ")
  (d12, body_p) = Dom.add_element(d11, det_id, "p", [])
  (d13, _) = Dom.add_text(d12, body_p, "Hidden Answer")
  _ = html_id

  st = Style.compute_styles(d13, [])
  closed_tree = compute_layout_with_state(
    d13,
    st,
    800.0,
    600.0,
    {sel_id: "dark"},
    Set.empty,
    Set.empty,
    {"/chosen.png": (40, 20)}
  )
  assert (box_for_node(closed_tree, pic_img) or stop "img").kind ==
    BoxImage(alt: "Pic", src: "/chosen.png")
  assert (box_for_node(closed_tree, sel_id) or stop "sel").kind ==
    BoxInput(
      input_type: "select",
      name: "theme",
      value: "Dark Theme",
      placeholder: "",
      checked?: false
    )
  assert box_for_node(closed_tree, sum_id) is Some(_)
  assert box_for_node(closed_tree, body_p) is None
  assert closed_tree.boxes.any?(fn(lb) lb.kind is BoxText(text: t) and t.contains?("▶") end)

  open_tree = compute_layout_with_state(d13, st, 800.0, 600.0, {}, Set.empty, [det_id].to_set, {})
  assert box_for_node(open_tree, body_p) is Some(_)
  assert open_tree.boxes.any?(fn(lb) lb.kind is BoxText(text: t) and t.contains?("▼") end)
end

test "calibrated text metrics preserve baseline and scale wrapping"
  def_s = default_text_metric_scale()
  sample = "The quick brown fox 0123456789"
  w_base = measure_text_width(sample, 16.0, false, false)
  w_bold = measure_text_width(sample, 16.0, true, false)
  w_mono = measure_text_width(sample, 16.0, false, true)
  assert def_s == TextMetricScale(regular: 1.0, bold: 1.0, mono: 1.0)
  assert measure_text_width_scaled(sample, 16.0, false, false, def_s) == w_base

  identity_cal = calibrate_text_metrics(sample, 16.0, w_base, w_bold, w_mono)
  assert identity_cal.regular > 0.99 and identity_cal.regular < 1.01
  assert identity_cal.bold > 0.99 and identity_cal.bold < 1.01
  assert identity_cal.mono > 0.99 and identity_cal.mono < 1.01

  wide_cal = calibrate_text_metrics(sample, 16.0, w_base * 1.5, w_bold * 1.4, w_mono * 1.25)
  assert wide_cal.regular > 1.49 and wide_cal.regular < 1.51
  assert wide_cal.mono > 1.24 and wide_cal.mono < 1.26
  scaled_w = measure_text_width_scaled("Hello world", 16.0, false, false, wide_cal)
  assert scaled_w > measure_text_width("Hello world", 16.0, false, false) * 1.4

  clamped = calibrate_text_metrics(sample, 16.0, 0.0 - 5.0, w_bold * 10.0, 0.0)
  assert clamped.regular == 1.0
  assert clamped.bold == 2.5
  assert clamped.mono == 1.0

  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, p_id) = Dom.add_element(d2, body_id, "p", [])
  (d4, _) = Dom.add_text(d3, p_id, "Alpha Bravo Charlie Delta Echo")
  (d5, btn_id) = Dom.add_element(d4, body_id, "button", [])
  (doc, _) = Dom.add_text(d5, btn_id, "Press")
  st = Style.compute_styles(doc, [])
  base_tree = compute_layout_with_state(doc, st, 220.0, 400.0, {}, Set.empty, Set.empty, {})
  wide_tree = compute_layout_with_metrics(
    doc,
    st,
    220.0,
    400.0,
    {},
    Set.empty,
    Set.empty,
    {},
    TextMetricScale(regular: 1.8, bold: 1.8, mono: 1.8)
  )
  assert wide_tree.content_height >= base_tree.content_height
  base_btn = box_for_node(base_tree, btn_id)
  wide_btn = box_for_node(wide_tree, btn_id)
  case (base_btn, wide_btn)
    (Some(bb), Some(wb)): assert wb.content.w > bb.content.w
    (_, _): assert false
  end
end
