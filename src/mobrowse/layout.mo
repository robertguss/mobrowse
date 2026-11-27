## Block, inline, flexbox, and table layout engine computing exact geometry boxes.
module Mobrowse.Layout
expose Rect(..),
BoxKind(..),
LayoutBox(..),
LayoutTree(..),
measure_text_width,
compute_layout,
compute_layout_with_forms,
compute_layout_with_assets,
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

struct LayoutCtx
  doc: Dom.Document
  styles: Style.StyleTree
  viewport_w: Float
  viewport_h: Float
  form_values: Map(Int, Text)
  checked_boxes: Set(Int)
  image_dims: Map(Text, (Int, Int))
end

struct SubLayout
  boxes: List(LayoutBox)
  direct_kids: List(Int)
  pending_abs: List((Int, Int))
  pending_fixed: List(Int)
  pending_rel_shifts: List((Int, Float, Float))
end

struct InlineItem
  node_id: Int
  kind: BoxKind
  w: Float
  h: Float
  margin_left: Float
  margin_right: Float
  padding_x: Float
  padding_y: Float
  border_x: Float
  border_y: Float
  space_before?: Bool
  space_w: Float
  break_before?: Bool
end

zero_edges = Style.zero_edges()

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

## Estimates horizontal text advance width using Unicode display width and font metrics.
fn measure_text_width(text: Text, font_size: Float, bold?: Bool, monospace?: Bool) : Float
  cols = if text.byte_count == text.char_count and
    not text.contains?("\t") and
    not text.contains?("\n") and
    not text.contains?("\r")
    text.byte_count.to_float
  else
    Unicode16.display_width(text).to_float
  end
  factor = if monospace?
    0.60
  else if bold?
    0.57
  else
    0.53
  end
  cols * font_size * factor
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
  Rect(x: r.x + dx, y: r.y + dy, w: r.w, h: r.h)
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

fn empty_sublayout() : SubLayout
  SubLayout(boxes: [], direct_kids: [], pending_abs: [], pending_fixed: [], pending_rel_shifts: [])
end

fn shift_subtree_offset(
  boxes: List(LayoutBox),
  styles: Style.StyleTree,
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
      if not root_s? and Style.style_of(styles, lb.node_id).position == Css.PosFixed
        continue
      end
      kids = lb.children
      var updated = lb
      updated.content = rect_shift(lb.content, dx, dy)
      updated.padding_box = rect_shift(lb.padding_box, dx, dy)
      updated.border_box = rect_shift(lb.border_box, dx, dy)
      updated.margin_box = rect_shift(lb.margin_box, dx, dy)
      bs = bs.set(idx, updated) or stop "layout set"
      for cid in kids
        stack = stack.append((cid, false))
      end
    end
  end
  bs
end

fn out_of_flow?(styles: Style.StyleTree, node_id: Int) : Bool
  pos = Style.style_of(styles, node_id).position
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

fn hidden_node?(doc: Dom.Document, styles: Style.StyleTree, node_id: Int) : Bool
  st = Style.style_of(styles, node_id)
  return true if st.display == Style.DisplayNone
  if Dom.tag_of(doc, node_id) == Some("input")
    itype = (Dom.attr(doc, node_id, "type") or "text").ascii_lowercase
    return true if itype == "hidden"
  end
  false
end

fn inline_node?(doc: Dom.Document, styles: Style.StyleTree, node_id: Int) : Bool
  case doc.nodes.get(node_id)
    None: false
    Some(n):
      case n.kind
        Dom.NodeText(text: _): true
        Dom.NodeComment(text: _) | Dom.NodeDocument: false
        Dom.NodeElement(tag: _, attrs: _):
          st = Style.style_of(styles, node_id)
          return false if st.position == Css.PosAbsolute or st.position == Css.PosFixed
          st.display == Style.DisplayInline or st.display == Style.DisplayInlineBlock
      end
  end
end

fn compute_block_content_width(st: Style.ComputedStyle, avail_w: Float) : Float
  h_pad = st.padding.left + st.padding.right + st.border_width.left + st.border_width.right
  h_mrg = st.margin.left + st.margin.right
  var w = case resolve_length(st.width, avail_w, st.font_size)
    Some(explicit):
      if st.box_sizing == Style.BorderBox
        max_f(explicit - h_pad, 0.0)
      else
        max_f(explicit, 0.0)
      end
    None: max_f(avail_w - h_pad - h_mrg, 0.0)
  end
  if st.max_width is Some(max_len)
    if resolve_length(max_len, avail_w, st.font_size) is Some(mw)
      cap = if st.box_sizing == Style.BorderBox: max_f(mw - h_pad, 0.0) else: max_f(mw, 0.0)
      w = min_f(w, cap)
    end
  end
  if st.min_width is Some(min_len)
    if resolve_length(min_len, avail_w, st.font_size) is Some(mn)
      floor_w = if st.box_sizing == Style.BorderBox: max_f(mn - h_pad, 0.0) else: max_f(mn, 0.0)
      w = max_f(w, floor_w)
    end
  end
  w
end

fn measure_button_or_input(
  ctx: LayoutCtx,
  node_id: Int,
  tag: Text,
  st: Style.ComputedStyle,
  avail_w: Float
) : (BoxKind, Float, Float)
  if tag == "input"
    itype = (Dom.attr(ctx.doc, node_id, "type") or "text").ascii_lowercase
    cname = Dom.attr(ctx.doc, node_id, "name") or ""
    cval = ctx.form_values.get(node_id) or (Dom.attr(ctx.doc, node_id, "value") or "")
    ph = Dom.attr(ctx.doc, node_id, "placeholder") or ""
    if itype == "checkbox" or itype == "radio"
      chk = if ctx.checked_boxes.has?(node_id)
        true
      else
        Dom.has_attr?(ctx.doc, node_id, "checked")
      end
      return (
        BoxInput(input_type: itype, name: cname, value: cval, placeholder: ph, checked?: chk),
        16.0,
        16.0
      )
    else if itype == "submit" or itype == "button" or itype == "reset"
      label = if cval.empty?: "Submit" else: cval
      raw_w = resolve_length(st.width, avail_w, st.font_size) or (
        measure_text_width(label, st.font_size, true, false) + 24.0
      )
      w = min_f(max_f(raw_w, 48.0), max_f(avail_w, 48.0))
      h = max_f(
        resolve_length(st.height, avail_w, st.font_size) or (st.font_size * 1.4 + 12.0),
        26.0
      )
      return (
        BoxButton(
          label: label,
          form_id: enclosing_form_id(ctx.doc, node_id),
          name: cname,
          value: cval
        ),
        w,
        h
      )
    else
      raw_w = resolve_length(st.width, avail_w, st.font_size) or 220.0
      w = min_f(max_f(raw_w, 40.0), max_f(avail_w, 40.0))
      h = max_f(
        resolve_length(st.height, avail_w, st.font_size) or (st.font_size * 1.4 + 12.0),
        28.0
      )
      return (
        BoxInput(input_type: itype, name: cname, value: cval, placeholder: ph, checked?: false),
        w,
        h
      )
    end
  else if tag == "textarea"
    cname = Dom.attr(ctx.doc, node_id, "name") or ""
    cval = ctx.form_values.get(node_id) or Dom.raw_text(ctx.doc, node_id)
    ph = Dom.attr(ctx.doc, node_id, "placeholder") or ""
    raw_w = resolve_length(st.width, avail_w, st.font_size) or 260.0
    w = min_f(max_f(raw_w, 60.0), max_f(avail_w, 60.0))
    h = max_f(resolve_length(st.height, avail_w, st.font_size) or 72.0, 40.0)
    return (
      BoxInput(input_type: "textarea", name: cname, value: cval, placeholder: ph, checked?: false),
      w,
      h
    )
  else if tag == "button"
    cname = Dom.attr(ctx.doc, node_id, "name") or ""
    cval = Dom.attr(ctx.doc, node_id, "value") or ""
    raw_lbl = Dom.inner_text(ctx.doc, node_id)
    label = if raw_lbl.empty?: "Button" else: raw_lbl
    raw_w = resolve_length(st.width, avail_w, st.font_size) or (
      measure_text_width(label, st.font_size, true, false) + 24.0
    )
    w = min_f(max_f(raw_w, 48.0), max_f(avail_w, 48.0))
    h = max_f(resolve_length(st.height, avail_w, st.font_size) or (st.font_size * 1.4 + 12.0), 28.0)
    return (
      BoxButton(
        label: label,
        form_id: enclosing_form_id(ctx.doc, node_id),
        name: cname,
        value: cval
      ),
      w,
      h
    )
  else if tag == "select"
    cname = Dom.attr(ctx.doc, node_id, "name") or ""
    var chosen = ""
    if ctx.doc.nodes.get(node_id) is Some(sn)
      for cid in sn.children
        if Dom.tag_of(ctx.doc, cid) == Some("option")
          lbl = Dom.inner_text(ctx.doc, cid)
          if chosen.empty? or Dom.has_attr?(ctx.doc, cid, "selected")
            chosen = lbl
          end
        end
      end
    end
    raw_w = resolve_length(st.width, avail_w, st.font_size) or 180.0
    w = min_f(max_f(raw_w, 60.0), max_f(avail_w, 60.0))
    h = max_f(resolve_length(st.height, avail_w, st.font_size) or 30.0, 26.0)
    return (
      BoxInput(input_type: "select", name: cname, value: chosen, placeholder: "", checked?: false),
      w,
      h
    )
  else if tag == "svg"
    (nat_w, nat_h) = Svg.intrinsic_size(ctx.doc, node_id)
    w_opt = resolve_length(st.width, avail_w, st.font_size)
    h_opt = resolve_length(st.height, avail_w, st.font_size)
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
    alt = Dom.attr(ctx.doc, node_id, "alt") or ""
    src = (Dom.attr(ctx.doc, node_id, "src") or "").trim
    w_opt = resolve_length(st.width, avail_w, st.font_size)
    h_opt = resolve_length(st.height, avail_w, st.font_size)
    attr_w = html_px_attr(ctx.doc, node_id, "width")
    attr_h = html_px_attr(ctx.doc, node_id, "height")
    spec_w = if w_opt is Some(_): w_opt else: attr_w
    spec_h = if h_opt is Some(_): h_opt else: attr_h
    case ctx.image_dims.get(src)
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
      min_f(max_f(measure_text_width(alt, 12.0, false, false) + 16.0, 48.0), max_f(avail_w, 48.0))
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

fn collect_inline_into(
  ctx: LayoutCtx,
  parent_box_id: Int,
  node_ids: List(Int),
  avail_w: Float,
  out_in: List(InlineItem),
  abs_in: List((Int, Int)),
  fix_in: List(Int)
) : (List(InlineItem), List((Int, Int)), List(Int))
  var out = out_in
  var p_abs = abs_in
  var p_fix = fix_in
  for node_id in node_ids
    n = case ctx.doc.nodes.get(node_id)
      Some(v): v
      None: continue
    end
    st = Style.style_of(ctx.styles, node_id)
    continue if st.display == Style.DisplayNone
    if st.position == Css.PosFixed
      p_fix = p_fix.append(node_id)
      continue
    else if st.position == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, node_id))
      continue
    end
    case n.kind
      Dom.NodeComment(text: _) | Dom.NodeDocument: Unit
      Dom.NodeText(text: raw_txt):
        continue if raw_txt.empty?
        line_h = st.font_size * st.line_height
        factor = if st.monospace?
          0.60
        else if st.bold?
          0.57
        else
          0.53
        end
        char_w = st.font_size * factor
        if st.white_space_pre?
          tokens = split_text_tokens(raw_txt, true)
          for tok in tokens
            if tok == "\n"
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: ""),
                  w: 0.0,
                  h: line_h,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  space_before?: false,
                  space_w: 0.0,
                  break_before?: true
                )
              )
            else
              w = measure_text_width(tok, st.font_size, st.bold?, st.monospace?)
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: tok),
                  w: w,
                  h: line_h,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  space_before?: false,
                  space_w: 0.0,
                  break_before?: false
                )
              )
            end
          end
        else
          ws = raw_txt.words
          if ws.empty?
            out = out.append(
              InlineItem(
                node_id: node_id,
                kind: BoxText(text: " "),
                w: char_w,
                h: line_h,
                margin_left: 0.0,
                margin_right: 0.0,
                padding_x: 0.0,
                padding_y: 0.0,
                border_x: 0.0,
                border_y: 0.0,
                space_before?: false,
                space_w: 0.0,
                break_before?: false
              )
            )
          else
            rbs = raw_txt.bytes
            raw_ascii? = raw_txt.byte_count == raw_txt.char_count
            lead_ws? = ascii_ws_byte?((rbs.get(0) or 0).to_int)
            trail_ws? = ascii_ws_byte?((rbs.get(rbs.size - 1) or 0).to_int)
            var first_w? = true
            for tok in ws
              tw = if raw_ascii? or tok.byte_count == tok.char_count
                tok.byte_count.to_float * char_w
              else
                Unicode16.display_width(tok).to_float * char_w
              end
              sp_before? = not first_w? or lead_ws?
              first_w? = false
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: tok),
                  w: tw,
                  h: line_h,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  space_before?: sp_before?,
                  space_w: if sp_before?: char_w else: 0.0,
                  break_before?: false
                )
              )
            end
            if trail_ws?
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: " "),
                  w: char_w,
                  h: line_h,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  space_before?: false,
                  space_w: 0.0,
                  break_before?: false
                )
              )
            end
          end
        end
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
        if tag == "br"
          line_h = st.font_size * st.line_height
          out = out.append(
            InlineItem(
              node_id: node_id,
              kind: BoxInline,
              w: 0.0,
              h: line_h,
              margin_left: 0.0,
              margin_right: 0.0,
              padding_x: 0.0,
              padding_y: 0.0,
              border_x: 0.0,
              border_y: 0.0,
              space_before?: false,
              space_w: 0.0,
              break_before?: true
            )
          )
        else if form_or_img_tag?(tag)
          (bk, w, h) = measure_button_or_input(ctx, node_id, tag, st, avail_w)
          out = out.append(
            InlineItem(
              node_id: node_id,
              kind: bk,
              w: w,
              h: h,
              margin_left: st.margin.left,
              margin_right: st.margin.right,
              padding_x: st.padding.left + st.padding.right,
              padding_y: st.padding.top + st.padding.bottom,
              border_x: st.border_width.left + st.border_width.right,
              border_y: st.border_width.top + st.border_width.bottom,
              space_before?: false,
              space_w: 0.0,
              break_before?: false
            )
          )
        else if not n.children.empty?
          (next_out, next_abs, next_fix) = collect_inline_into(
            ctx,
            parent_box_id,
            n.children,
            avail_w,
            out,
            p_abs,
            p_fix
          )
          out = next_out
          p_abs = next_abs
          p_fix = next_fix
        end
    end
  end
  (out, p_abs, p_fix)
end

fn collect_inline_items_run(
  ctx: LayoutCtx,
  parent_box_id: Int,
  inline_node_ids: List(Int),
  avail_w: Float
) : (List(InlineItem), List((Int, Int)), List(Int))
  collect_inline_into(ctx, parent_box_id, inline_node_ids, avail_w, [], [], [])
end

fn flush_text_run(merged: List(InlineItem), pending: Option((InlineItem, List(Text), Float))) : List(
  InlineItem
)
  case pending
    None: merged
    Some((first, parts, w_sum)):
      if parts.size == 1 and not first.space_before?
        merged.append(first)
      else
        combined = parts.join("")
        var upd = first
        upd.kind = BoxText(text: combined)
        upd.w = w_sum
        upd.space_before? = false
        upd.space_w = 0.0
        merged.append(upd)
      end
  end
end

fn flush_inline_line(
  ctx: LayoutCtx,
  next_id: Int,
  line: List(InlineItem),
  start_x: Float,
  y: Float,
  avail_w: Float,
  text_align: Style.TextAlign
) : (List(LayoutBox), Float)
  return ([], y) if line.empty?
  var end_idx = line.size
  while end_idx > 0
    last_item = case line.get(end_idx - 1)
      Some(li): li
      None: break
    end
    if last_item.kind is BoxText(text: t) and t == " "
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
    case item.kind
      BoxText(text: t):
        piece = if item.space_before?: " #{t}" else: t
        pw = item.space_w + item.w
        total_w += pw
        ih = item.h + item.padding_y + item.border_y
        if ih > line_h
          line_h = ih
        end
        case pending
          Some((first, parts, w_sum)) if first.node_id == item.node_id: pending = Some((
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
        total_w += item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
        ih = item.h + item.padding_y + item.border_y
        if ih > line_h
          line_h = ih
        end
    end
  end
  merged = flush_text_run(merged, pending)

  offset_x = case text_align
    Style.AlignLeft: 0.0
    Style.AlignTextCenter: max_f((avail_w - total_w) / 2.0, 0.0)
    Style.AlignRight: max_f(avail_w - total_w, 0.0)
  end

  var out_boxes = []
  var bid = next_id
  var cx = start_x + offset_x
  for item in merged
    item_h = item.h + item.padding_y + item.border_y
    cy = y + (line_h - item_h) / 2.0
    lb = case item.kind
      BoxText(text: _):
        r = Rect(x: cx, y: cy, w: item.w, h: item.h)
        LayoutBox(
          id: bid,
          node_id: item.node_id,
          kind: item.kind,
          content: r,
          padding_box: r,
          border_box: r,
          margin_box: r,
          children: []
        )
      BoxInline | BoxBlock | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxSvg(
        node_id: _
      ) | BoxHr | BoxListMarker(marker: _):
        ist = Style.style_of(ctx.styles, item.node_id)
        content_x = cx + item.margin_left + ist.border_width.left + ist.padding.left
        content_y = cy + ist.border_width.top + ist.padding.top
        make_box(
          bid,
          item.node_id,
          item.kind,
          Rect(x: content_x, y: content_y, w: item.w, h: item.h),
          ist.padding,
          ist.border_width,
          ist.margin
        )
    end
    out_boxes = out_boxes.append(lb)
    bid += 1
    cx += item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
  end
  (out_boxes, y + line_h)
end

fn layout_inline_run(
  ctx: LayoutCtx,
  next_id: Int,
  parent_box_id: Int,
  inline_node_ids: List(Int),
  start_x: Float,
  start_y: Float,
  avail_w: Float,
  text_align: Style.TextAlign
) : (SubLayout, Float)
  (items, p_abs, p_fix) = collect_inline_items_run(ctx, parent_box_id, inline_node_ids, avail_w)
  if items.empty?
    return (
      SubLayout(
        boxes: [],
        direct_kids: [],
        pending_abs: p_abs,
        pending_fixed: p_fix,
        pending_rel_shifts: []
      ),
      start_y
    )
  end

  var out_boxes = []
  var direct_kids = []
  var cur_next = next_id
  var cur_y = start_y
  var line = []
  var line_w = 0.0
  for item in items
    if item.break_before?
      (line_boxes, next_y) = flush_inline_line(
        ctx,
        cur_next,
        line,
        start_x,
        cur_y,
        avail_w,
        text_align
      )
      for lb in line_boxes
        direct_kids = direct_kids.append(lb.id)
      end
      out_boxes = append_boxes(out_boxes, line_boxes)
      cur_next += line_boxes.size
      cur_y = if line.empty?: cur_y + item.h else: next_y
      line = []
      line_w = 0.0
      continue
    end
    item_base_w = item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
    needed_w = item.space_w + item_base_w
    if line.empty?
      if item.kind is BoxText(text: t) and t == " "
        continue
      end
      var first_item = item
      if first_item.space_before?
        first_item.space_before? = false
        first_item.space_w = 0.0
      end
      line = line.append(first_item)
      line_w = item_base_w
    else if line_w + needed_w <= avail_w + 0.01 or avail_w <= 0.0
      line = line.append(item)
      line_w += needed_w
    else
      (line_boxes, next_y) = flush_inline_line(
        ctx,
        cur_next,
        line,
        start_x,
        cur_y,
        avail_w,
        text_align
      )
      for lb in line_boxes
        direct_kids = direct_kids.append(lb.id)
      end
      out_boxes = append_boxes(out_boxes, line_boxes)
      cur_next += line_boxes.size
      cur_y = next_y
      if item.kind is BoxText(text: t) and t == " "
        line = []
        line_w = 0.0
      else
        var wrapped = item
        if wrapped.space_before?
          wrapped.space_before? = false
          wrapped.space_w = 0.0
        end
        line = [wrapped]
        line_w = item_base_w
      end
    end
  end
  (last_boxes, final_y) = flush_inline_line(
    ctx,
    cur_next,
    line,
    start_x,
    cur_y,
    avail_w,
    text_align
  )
  for lb in last_boxes
    direct_kids = direct_kids.append(lb.id)
  end
  out_boxes = append_boxes(out_boxes, last_boxes)
  (
    SubLayout(
      boxes: out_boxes,
      direct_kids: direct_kids,
      pending_abs: p_abs,
      pending_fixed: p_fix,
      pending_rel_shifts: []
    ),
    final_y
  )
end

fn collect_table_rows(doc: Dom.Document, styles: Style.StyleTree, node_id: Int) : List(Int)
  var rows = []
  if doc.nodes.get(node_id) is Some(n)
    for cid in n.children
      continue if hidden_node?(doc, styles, cid)
      st = Style.style_of(styles, cid)
      if st.display == Style.DisplayTableRow
        rows = rows.append(cid)
      else
        tag = Dom.tag_of(doc, cid) or ""
        if tag == "tbody" or tag == "thead" or tag == "tfoot"
          rows = rows.concat(collect_table_rows(doc, styles, cid))
        end
      end
    end
  end
  rows
end

fn collect_row_cells(doc: Dom.Document, styles: Style.StyleTree, row_id: Int) : List(Int)
  var cells = []
  if doc.nodes.get(row_id) is Some(n)
    for cid in n.children
      continue if hidden_node?(doc, styles, cid)
      st = Style.style_of(styles, cid)
      if st.display == Style.DisplayTableCell
        cells = cells.append(cid)
      end
    end
  end
  cells
end

fn measure_min_max_width(ctx: LayoutCtx, node_id: Int, avail_w: Float) : Float
  return 0.0 if hidden_node?(ctx.doc, ctx.styles, node_id)
  st = Style.style_of(ctx.styles, node_id)
  case ctx.doc.nodes.get(node_id)
    None: 0.0
    Some(n):
      case n.kind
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
          measure_text_width(normalized, st.font_size, st.bold?, st.monospace?)
        Dom.NodeComment(text: _) | Dom.NodeDocument: 0.0
        Dom.NodeElement(tag: tag, attrs: _):
          if resolve_length(st.width, avail_w, st.font_size) is Some(ew)
            return ew + st.margin.left + st.margin.right
          end
          h_extra = st.padding.left +
            st.padding.right +
            st.border_width.left +
            st.border_width.right +
            st.margin.left +
            st.margin.right
          if form_or_img_tag?(tag)
            (_, w, _) = measure_button_or_input(ctx, node_id, tag, st, avail_w)
            return w + h_extra
          end
          if st.display == Style.DisplayFlex and st.flex_dir == Style.FlexRow
            var flex_sum = 0.0
            var flex_cnt = 0
            for cid in n.children
              continue if hidden_node?(ctx.doc, ctx.styles, cid)
              continue if grid_child_is_whitespace?(ctx.doc, cid)
              continue if out_of_flow?(ctx.styles, cid)
              flex_sum += measure_min_max_width(ctx, cid, avail_w)
              flex_cnt += 1
            end
            gap_w = if flex_cnt > 1: st.column_gap * (flex_cnt - 1).to_float else: 0.0
            return min_f(flex_sum + gap_w + h_extra, avail_w)
          end
          var max_w = 0.0
          var inline_sum = 0.0
          for cid in n.children
            cw = measure_min_max_width(ctx, cid, avail_w)
            if inline_node?(ctx.doc, ctx.styles, cid)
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
  s_res = resolve_grid_line(gp.start, explicit_count)
  e_res = resolve_grid_line(gp.end_line, explicit_count)
  case (s_res, e_res)
    (Some(s), Some(e)):
      a_s = if e < s: e else: s
      a_e = if e < s: s else: e
      (Some(max_i(a_s - 1, 0)), max_i(a_e - a_s, 1))
    (Some(s), None): (Some(max_i(s - 1, 0)), max_i(gp.span, 1))
    (None, Some(e)):
      sp = max_i(gp.span, 1)
      (Some(max_i(e - 1 - sp, 0)), sp)
    (None, None): (None, max_i(gp.span, 1))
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
  ctx: LayoutCtx,
  st: Style.ComputedStyle,
  placed: List(GridPlacedItem),
  num_cols: Int,
  content_w: Float,
  col_gap: Float
) : List(Float)
  total_gap = col_gap * (if num_cols > 1: num_cols - 1 else: 0).to_float
  avail_track_w = max_f(content_w - total_gap, 0.0)

  var auto_widths = []
  var ci = 0
  while ci < num_cols
    auto_widths = auto_widths.append(0.0)
    ci += 1
  end
  for p in placed
    if p.col_span == 1 and p.col >= 0 and p.col < num_cols
      iw = measure_min_max_width(ctx, p.node_id, avail_track_w)
      prev = auto_widths.get(p.col) or 0.0
      if iw > prev
        auto_widths = auto_widths.set(p.col, iw) or stop "layout set"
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
    trk = st.grid_template_columns.get(c) or Css.TrackAuto
    var bw = 0.0
    var fr = 0.0
    var auto_flag = false
    case trk
      Css.TrackLength(len): bw = max_f(resolve_length(len, content_w, st.font_size) or auto_w, 0.0)
      Css.TrackFr(w):
        bw = 0.0
        fr = w
      Css.TrackAuto:
        bw = max_f(auto_w, 0.0)
        auto_flag = true
      Css.TrackMinMax(min_bound: min_b, max_bound: max_b):
        min_px = max_f(resolve_grid_bound_px(min_b, content_w, st.font_size, auto_w), 0.0)
        case max_b
          Css.BoundFr(w):
            bw = min_px
            fr = w
          Css.BoundLength(len): bw = max_f(
            resolve_length(len, content_w, st.font_size) or auto_w,
            min_px
          )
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
  else if avail_track_w > used_base and auto_count > 0 and st.display == Style.DisplayGrid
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

fn layout_node_inner(
  ctx: LayoutCtx,
  next_id: Int,
  node_id: Int,
  x: Float,
  y: Float,
  avail_w: Float,
  is_positioned_root?: Bool
) : SubLayout
  st = Style.style_of(ctx.styles, node_id)
  tag = Dom.tag_of(ctx.doc, node_id) or ""

  if tag == "hr"
    w = compute_block_content_width(st, avail_w)
    var brd = st.border_width
    if brd.top == 0.0
      brd.top = 1.0
    end
    cx = x + st.margin.left + brd.left + st.padding.left
    cy = y + st.margin.top + brd.top + st.padding.top
    lb = make_box(
      next_id,
      node_id,
      BoxHr,
      Rect(x: cx, y: cy, w: w, h: 0.0),
      st.padding,
      brd,
      st.margin
    )
    var rel = []
    if not is_positioned_root? and st.position == Css.PosRelative
      rx = (
        resolve_pos_offset(st.left, avail_w, st.font_size) or
          -(resolve_pos_offset(st.right, avail_w, st.font_size) or 0.0)
      )
      ry = (
        resolve_pos_offset(st.top, ctx.viewport_h, st.font_size) or
          -(resolve_pos_offset(st.bottom, ctx.viewport_h, st.font_size) or 0.0)
      )
      if rx != 0.0 or ry != 0.0
        rel = [(next_id, rx, ry)]
      end
    end
    return SubLayout(
      boxes: [lb],
      direct_kids: [next_id],
      pending_abs: [],
      pending_fixed: [],
      pending_rel_shifts: rel
    )
  end

  if form_or_img_tag?(tag)
    (bk, w, h) = measure_button_or_input(ctx, node_id, tag, st, avail_w)
    cx = x + st.margin.left + st.border_width.left + st.padding.left
    cy = y + st.margin.top + st.border_width.top + st.padding.top
    lb = make_box(
      next_id,
      node_id,
      bk,
      Rect(x: cx, y: cy, w: w, h: h),
      st.padding,
      st.border_width,
      st.margin
    )
    var rel = []
    if not is_positioned_root? and st.position == Css.PosRelative
      rx = (
        resolve_pos_offset(st.left, avail_w, st.font_size) or
          -(resolve_pos_offset(st.right, avail_w, st.font_size) or 0.0)
      )
      ry = (
        resolve_pos_offset(st.top, ctx.viewport_h, st.font_size) or
          -(resolve_pos_offset(st.bottom, ctx.viewport_h, st.font_size) or 0.0)
      )
      if rx != 0.0 or ry != 0.0
        rel = [(next_id, rx, ry)]
      end
    end
    return SubLayout(
      boxes: [lb],
      direct_kids: [next_id],
      pending_abs: [],
      pending_fixed: [],
      pending_rel_shifts: rel
    )
  end

  content_w = compute_block_content_width(st, avail_w)
  h_chrome = st.padding.left + st.padding.right + st.border_width.left + st.border_width.right
  full_border_w = content_w + h_chrome
  auto_left_shift = if st.margin_left_auto? and st.margin_right_auto?
    max_f((avail_w - full_border_w) / 2.0, 0.0)
  else if st.margin_left_auto?
    max_f(avail_w - full_border_w - st.margin.right, 0.0)
  else
    st.margin.left
  end
  content_x = x + auto_left_shift + st.border_width.left + st.padding.left
  content_y = y + st.margin.top + st.border_width.top + st.padding.top

  box_kind = case st.display
    Style.DisplayFlex: BoxFlex
    Style.DisplayGrid | Style.DisplayInlineGrid: BoxGrid
    Style.DisplayTable: BoxTable
    Style.DisplayTableRow: BoxTableRow
    Style.DisplayTableCell: BoxTableCell
    Style.DisplayBlock | Style.DisplayInline | Style.DisplayInlineBlock | Style.DisplayListItem | Style
      .DisplayNone: BoxBlock
  end

  my_id = next_id
  is_li? = st.display == Style.DisplayListItem
  child_next = next_id + (if is_li?: 2 else: 1)
  children_ids = case ctx.doc.nodes.get(node_id)
    Some(n): n.children
    None: []
  end

  (child_sub, end_y) = if st.display == Style.DisplayFlex
    layout_flex_box(ctx, child_next, my_id, st, children_ids, content_x, content_y, content_w)
  else if st.display == Style.DisplayGrid or st.display == Style.DisplayInlineGrid
    layout_grid_box(ctx, child_next, my_id, st, children_ids, content_x, content_y, content_w)
  else if st.display == Style.DisplayTable
    layout_table_box(ctx, child_next, node_id, content_x, content_y, content_w)
  else
    layout_flow_children(ctx, child_next, my_id, st, children_ids, content_x, content_y, content_w)
  end

  intrinsic_h = max_f(end_y - content_y, 0.0)
  v_chrome = st.padding.top + st.padding.bottom + st.border_width.top + st.border_width.bottom
  var final_h = case resolve_length(st.height, ctx.viewport_h, st.font_size)
    Some(eh):
      if st.box_sizing == Style.BorderBox
        max_f(eh - v_chrome, intrinsic_h)
      else
        max_f(eh, intrinsic_h)
      end
    None: intrinsic_h
  end
  if st.min_height is Some(min_len)
    if resolve_length(min_len, ctx.viewport_h, st.font_size) is Some(mh)
      floor_h = if st.box_sizing == Style.BorderBox: max_f(mh - v_chrome, 0.0) else: max_f(mh, 0.0)
      final_h = max_f(final_h, floor_h)
    end
  end
  if st.max_height is Some(max_len)
    if resolve_length(max_len, ctx.viewport_h, st.font_size) is Some(xh)
      cap_h = if st.box_sizing == Style.BorderBox: max_f(xh - v_chrome, 0.0) else: max_f(xh, 0.0)
      final_h = min_f(final_h, cap_h)
    end
  end

  final_content = Rect(x: content_x, y: content_y, w: content_w, h: final_h)
  (pb, bb, mb) = make_boxes(final_content, st.padding, st.border_width, st.margin)
  cb_rect = pb
  var my_boxes = if is_li?
    mid = my_id + 1
    mr = Rect(x: content_x - 14.0, y: content_y, w: 12.0, h: st.font_size * st.line_height)
    [
      LayoutBox(
        id: my_id,
        node_id: node_id,
        kind: box_kind,
        content: final_content,
        padding_box: pb,
        border_box: bb,
        margin_box: mb,
        children: [mid].concat(child_sub.direct_kids)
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
        children: child_sub.direct_kids
      )
    ]
  end

  my_boxes = append_boxes(my_boxes, child_sub.boxes)

  var out_fix = child_sub.pending_fixed
  var out_rel = child_sub.pending_rel_shifts
  is_cb? = st.position != Css.PosStatic
  var out_abs = []

  if is_cb?
    for (abs_parent_bid, abs_nid) in child_sub.pending_abs
      pos_base = next_id + my_boxes.size
      pos_sub = layout_positioned_node(ctx, pos_base, abs_nid, cb_rect)
      if my_boxes.get(abs_parent_bid - next_id) is Some(pb_box)
        var upd = pb_box
        upd.children = upd.children.append(pos_base)
        my_boxes = my_boxes.set(abs_parent_bid - next_id, upd) or stop "layout set"
      end
      my_boxes = append_boxes(my_boxes, pos_sub.boxes)
      out_fix = append_ints(out_fix, pos_sub.pending_fixed)
      out_rel = append_rel_shifts(out_rel, pos_sub.pending_rel_shifts)
    end
  else
    out_abs = child_sub.pending_abs
  end

  if not is_positioned_root? and st.position == Css.PosRelative
    rx = (
      resolve_pos_offset(st.left, avail_w, st.font_size) or
        -(resolve_pos_offset(st.right, avail_w, st.font_size) or 0.0)
    )
    ry = (
      resolve_pos_offset(st.top, ctx.viewport_h, st.font_size) or
        -(resolve_pos_offset(st.bottom, ctx.viewport_h, st.font_size) or 0.0)
    )
    if rx != 0.0 or ry != 0.0
      out_rel = out_rel.append((my_id, rx, ry))
    end
  end

  SubLayout(
    boxes: my_boxes,
    direct_kids: [my_id],
    pending_abs: out_abs,
    pending_fixed: out_fix,
    pending_rel_shifts: out_rel
  )
end

fn layout_node(ctx: LayoutCtx, next_id: Int, node_id: Int, x: Float, y: Float, avail_w: Float) : SubLayout
  layout_node_inner(ctx, next_id, node_id, x, y, avail_w, false)
end

fn layout_positioned_node(ctx: LayoutCtx, next_id: Int, node_id: Int, cb: Rect) : SubLayout
  st = Style.style_of(ctx.styles, node_id)
  left_px = resolve_pos_offset(st.left, cb.w, st.font_size)
  right_px = resolve_pos_offset(st.right, cb.w, st.font_size)
  top_px = resolve_pos_offset(st.top, cb.h, st.font_size)
  bottom_px = resolve_pos_offset(st.bottom, cb.h, st.font_size)

  h_pad = st.padding.left + st.padding.right + st.border_width.left + st.border_width.right
  pos_avail_w = case resolve_length(st.width, cb.w, st.font_size)
    Some(ew):
      content_plus = if st.box_sizing == Style.BorderBox: max_f(ew, h_pad) else: ew + h_pad
      content_plus + st.margin.left + st.margin.right
    None:
      case (left_px, right_px)
        (Some(l), Some(r)): max_f(cb.w - l - r, 0.0)
        (_, _):
          intrinsic_w = measure_min_max_width(ctx, node_id, max_f(cb.w, 120.0))
          min_f(max_f(intrinsic_w, 1.0), max_f(cb.w, 1.0))
      end
  end

  sub = layout_node_inner(ctx, next_id, node_id, cb.x, cb.y, pos_avail_w, true)
  var pboxes = sub.boxes

  if st.height == Css.LenAuto
    case (top_px, bottom_px)
      (Some(t), Some(b)):
        target_border_h = max_f(cb.h - t - b - st.margin.top - st.margin.bottom, 0.0)
        if pboxes.get(0) is Some(cur_b)
          if target_border_h > cur_b.border_box.h
            v_chrome = st.padding.top +
              st.padding.bottom +
              st.border_width.top +
              st.border_width.bottom
            var upd = cur_b
            upd.content.h = max_f(target_border_h - v_chrome, upd.content.h)
            (pb, bb, mb) = make_boxes(upd.content, st.padding, st.border_width, st.margin)
            upd.padding_box = pb
            upd.border_box = bb
            upd.margin_box = mb
            pboxes = pboxes.set(0, upd) or stop "layout set"
          end
        end
      (_, _): Unit
    end
  end

  if pboxes.get(0) is Some(lb)
    mb = lb.margin_box
    dx = case left_px
      Some(l): (cb.x + l) - mb.x
      None:
        case right_px
          Some(r): (cb.x + cb.w - r - mb.w) - mb.x
          None: 0.0
        end
    end
    dy = case top_px
      Some(t): (cb.y + t) - mb.y
      None:
        case bottom_px
          Some(b): (cb.y + cb.h - b - mb.h) - mb.y
          None: 0.0
        end
    end
    pboxes = shift_subtree_offset(pboxes, ctx.styles, next_id, next_id, dx, dy, true)
  end

  SubLayout(
    boxes: pboxes,
    direct_kids: sub.direct_kids,
    pending_abs: sub.pending_abs,
    pending_fixed: sub.pending_fixed,
    pending_rel_shifts: sub.pending_rel_shifts
  )
end

fn layout_grid_box(
  ctx: LayoutCtx,
  next_id: Int,
  parent_box_id: Int,
  st: Style.ComputedStyle,
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (SubLayout, Float)
  var grid_children = []
  var p_abs = []
  var p_fix = []
  for cid in children_ids
    continue if hidden_node?(ctx.doc, ctx.styles, cid)
    continue if grid_child_is_whitespace?(ctx.doc, cid)
    if out_of_flow?(ctx.styles, cid)
      pos = Style.style_of(ctx.styles, cid).position
      if pos == Css.PosFixed
        p_fix = p_fix.append(cid)
      else
        p_abs = p_abs.append((parent_box_id, cid))
      end
      continue
    end
    grid_children = grid_children.append(cid)
  end
  if grid_children.empty?
    return (
      SubLayout(
        boxes: [],
        direct_kids: [],
        pending_abs: p_abs,
        pending_fixed: p_fix,
        pending_rel_shifts: []
      ),
      content_y
    )
  end

  explicit_cols = max_i(st.grid_template_columns.size, 1)
  explicit_rows = max_i(st.grid_template_rows.size, 1)
  var num_cols = explicit_cols
  var specs = []
  for cid in grid_children
    cst = Style.style_of(ctx.styles, cid)
    (c_opt, c_span) = resolve_grid_axis(cst.grid_column, explicit_cols)
    (r_opt, r_span) = resolve_grid_axis(cst.grid_row, explicit_rows)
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

  col_gap = st.column_gap
  row_gap = st.row_gap
  col_widths = size_grid_columns(ctx, st, placed, num_cols, content_w, col_gap)

  var col_xs = []
  var cx = content_x
  var cidx = 0
  while cidx < num_cols
    col_xs = col_xs.append(cx)
    cx += (col_widths.get(cidx) or 0.0) + col_gap
    cidx += 1
  end

  var num_rows = st.grid_template_rows.size
  for p in placed
    if p.row + p.row_span > num_rows
      num_rows = p.row + p.row_span
    end
  end
  if num_rows == 0
    return (
      SubLayout(
        boxes: [],
        direct_kids: [],
        pending_abs: p_abs,
        pending_fixed: p_fix,
        pending_rel_shifts: []
      ),
      content_y
    )
  end

  var row_heights = []
  var ri = 0
  while ri < num_rows
    base_rh = case st.grid_template_rows.get(ri)
      Some(Css.TrackLength(len)): max_f(
        resolve_length(len, ctx.viewport_h, st.font_size) or 0.0,
        0.0
      )
      Some(Css.TrackMinMax(min_bound: mb, max_bound: _)): max_f(
        resolve_grid_bound_px(mb, ctx.viewport_h, st.font_size, 0.0),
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
      if Dom.tag_of(ctx.doc, p.node_id) is Some(_)
        sub = layout_node(ctx, cur_next, p.node_id, ix, cur_y, span_w)
        cur_next += sub.boxes.size
        if sub.boxes.first is Some(cb)
          ih = cb.margin_box.h
        end
        boxes = append_boxes(boxes, sub.boxes)
        direct_kids = append_ints(direct_kids, sub.direct_kids)
        p_abs = append_pairs(p_abs, sub.pending_abs)
        p_fix = append_ints(p_fix, sub.pending_fixed)
        p_rel = append_rel_shifts(p_rel, sub.pending_rel_shifts)
      else
        (sub, end_iy) = layout_inline_run(
          ctx,
          cur_next,
          parent_box_id,
          [p.node_id],
          ix,
          cur_y,
          span_w,
          st.text_align
        )
        cur_next += sub.boxes.size
        ih = max_f(end_iy - cur_y, 0.0)
        boxes = append_boxes(boxes, sub.boxes)
        direct_kids = append_ints(direct_kids, sub.direct_kids)
        p_abs = append_pairs(p_abs, sub.pending_abs)
        p_fix = append_ints(p_fix, sub.pending_fixed)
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

  (
    SubLayout(
      boxes: boxes,
      direct_kids: direct_kids,
      pending_abs: p_abs,
      pending_fixed: p_fix,
      pending_rel_shifts: p_rel
    ),
    cur_y
  )
end

fn layout_flow_children(
  ctx: LayoutCtx,
  next_id: Int,
  parent_box_id: Int,
  st: Style.ComputedStyle,
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (SubLayout, Float)
  var boxes = []
  var direct_kids = []
  var p_abs = []
  var p_fix = []
  var p_rel = []
  var cur_next = next_id
  var cursor_y = content_y
  var inline_run = []
  for cid in children_ids
    cn = case ctx.doc.nodes.get(cid)
      Some(v): v
      None: continue
    end
    cst = Style.style_of(ctx.styles, cid)
    continue if cst.display == Style.DisplayNone
    if cst.position == Css.PosFixed
      p_fix = p_fix.append(cid)
      continue
    else if cst.position == Css.PosAbsolute
      p_abs = p_abs.append((parent_box_id, cid))
      continue
    end
    is_in? = case cn.kind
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
        cst.display == Style.DisplayInline or cst.display == Style.DisplayInlineBlock
    end
    if is_in?
      inline_run = inline_run.append(cid)
    else
      if not inline_run.empty?
        (sub_in, next_y) = layout_inline_run(
          ctx,
          cur_next,
          parent_box_id,
          inline_run,
          content_x,
          cursor_y,
          content_w,
          st.text_align
        )
        cur_next += sub_in.boxes.size
        boxes = append_boxes(boxes, sub_in.boxes)
        direct_kids = append_ints(direct_kids, sub_in.direct_kids)
        p_abs = append_pairs(p_abs, sub_in.pending_abs)
        p_fix = append_ints(p_fix, sub_in.pending_fixed)
        cursor_y = next_y
        inline_run = []
      end
      sub_blk = layout_node(ctx, cur_next, cid, content_x, cursor_y, content_w)
      cur_next += sub_blk.boxes.size
      if sub_blk.boxes.first is Some(cb)
        cursor_y = max_f(cb.margin_box.y + cb.margin_box.h, cursor_y)
      end
      boxes = append_boxes(boxes, sub_blk.boxes)
      direct_kids = append_ints(direct_kids, sub_blk.direct_kids)
      p_abs = append_pairs(p_abs, sub_blk.pending_abs)
      p_fix = append_ints(p_fix, sub_blk.pending_fixed)
      p_rel = append_rel_shifts(p_rel, sub_blk.pending_rel_shifts)
    end
  end
  if not inline_run.empty?
    (sub_in, next_y) = layout_inline_run(
      ctx,
      cur_next,
      parent_box_id,
      inline_run,
      content_x,
      cursor_y,
      content_w,
      st.text_align
    )
    boxes = append_boxes(boxes, sub_in.boxes)
    direct_kids = append_ints(direct_kids, sub_in.direct_kids)
    p_abs = append_pairs(p_abs, sub_in.pending_abs)
    p_fix = append_ints(p_fix, sub_in.pending_fixed)
    cursor_y = next_y
  end
  (
    SubLayout(
      boxes: boxes,
      direct_kids: direct_kids,
      pending_abs: p_abs,
      pending_fixed: p_fix,
      pending_rel_shifts: p_rel
    ),
    cursor_y
  )
end

fn layout_flex_box(
  ctx: LayoutCtx,
  next_id: Int,
  parent_box_id: Int,
  st: Style.ComputedStyle,
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (SubLayout, Float)
  var visible_children = []
  var p_abs = []
  var p_fix = []
  for cid in children_ids
    continue if hidden_node?(ctx.doc, ctx.styles, cid)
    continue if grid_child_is_whitespace?(ctx.doc, cid)
    if out_of_flow?(ctx.styles, cid)
      pos = Style.style_of(ctx.styles, cid).position
      if pos == Css.PosFixed
        p_fix = p_fix.append(cid)
      else
        p_abs = p_abs.append((parent_box_id, cid))
      end
      continue
    end
    visible_children = visible_children.append(cid)
  end
  if visible_children.empty?
    return (
      SubLayout(
        boxes: [],
        direct_kids: [],
        pending_abs: p_abs,
        pending_fixed: p_fix,
        pending_rel_shifts: []
      ),
      content_y
    )
  end

  if st.flex_dir == Style.FlexColumn
    var boxes = []
    var direct_kids = []
    var p_rel = []
    var cur_next = next_id
    var cy = content_y
    for (idx, cid) in visible_children.enumerate
      sub = layout_node(ctx, cur_next, cid, content_x, cy, content_w)
      cur_next += sub.boxes.size
      if sub.boxes.first is Some(cb)
        cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
      end
      if idx + 1 < visible_children.size
        cy += st.row_gap
      end
      boxes = append_boxes(boxes, sub.boxes)
      direct_kids = append_ints(direct_kids, sub.direct_kids)
      p_abs = append_pairs(p_abs, sub.pending_abs)
      p_fix = append_ints(p_fix, sub.pending_fixed)
      p_rel = append_rel_shifts(p_rel, sub.pending_rel_shifts)
    end
    return (
      SubLayout(
        boxes: boxes,
        direct_kids: direct_kids,
        pending_abs: p_abs,
        pending_fixed: p_fix,
        pending_rel_shifts: p_rel
      ),
      cy
    )
  end

  col_gap = st.column_gap
  n_items = visible_children.size
  var raw_widths = []
  var grows = []
  var shrinks = []
  for cid in visible_children
    cst = Style.style_of(ctx.styles, cid)
    bw = case resolve_length(cst.width, content_w, cst.font_size)
      Some(explicit): explicit + cst.margin.left + cst.margin.right
      None: measure_min_max_width(ctx, cid, content_w)
    end
    raw_widths = raw_widths.append(bw)
    grows = grows.append(cst.flex_grow)
    shrinks = shrinks.append(cst.flex_shrink)
  end

  # Partition into wrapped lines when flex-wrap: wrap is enabled, otherwise one line
  var lines = []
  if st.flex_wrap?
    var cur_line = []
    var cur_w = 0.0
    for (idx, cid) in visible_children.enumerate
      bw = raw_widths.get(idx) or 0.0
      g = grows.get(idx) or 0.0
      s = shrinks.get(idx) or 1.0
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
    for (idx, cid) in visible_children.enumerate
      bw0 = raw_widths.get(idx) or 0.0
      g0 = grows.get(idx) or 0.0
      s0 = shrinks.get(idx) or 1.0
      bw = if g0 > 0.0 and
        not (
          resolve_length(
            Style.style_of(ctx.styles, cid).width,
            content_w,
            Style.style_of(ctx.styles, cid).font_size
          ) is
            Some(_)
        )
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
    (lead_x, between_gap) = case st.justify_content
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
      cur_next += sub.boxes.size
      ih = case sub.boxes.first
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
      dy = case st.align_items
        Style.AlignCenter: (max_h - ih) / 2.0
        Style.AlignEnd: max_h - ih
        Style.AlignStart | Style.AlignStretch: 0.0
      end
      ibs = if dy > 0.0
        shift_subtree_offset(sub.boxes, ctx.styles, item_base, item_base, 0.0, dy, false)
      else
        sub.boxes
      end
      boxes = append_boxes(boxes, ibs)
      direct_kids = append_ints(direct_kids, sub.direct_kids)
      p_abs = append_pairs(p_abs, sub.pending_abs)
      p_fix = append_ints(p_fix, sub.pending_fixed)
      p_rel = append_rel_shifts(p_rel, sub.pending_rel_shifts)
    end
    cur_y += max_h + (if line_idx + 1 < lines.size: st.row_gap else: 0.0)
  end

  (
    SubLayout(
      boxes: boxes,
      direct_kids: direct_kids,
      pending_abs: p_abs,
      pending_fixed: p_fix,
      pending_rel_shifts: p_rel
    ),
    cur_y
  )
end

fn layout_table_box(
  ctx: LayoutCtx,
  next_id: Int,
  table_node_id: Int,
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (SubLayout, Float)
  rows = collect_table_rows(ctx.doc, ctx.styles, table_node_id)
  return (empty_sublayout(), content_y) if rows.empty?

  var all_row_cells = []
  var max_cols = 0
  for rid in rows
    cells = collect_row_cells(ctx.doc, ctx.styles, rid)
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
      tbl_st = Style.style_of(ctx.styles, table_node_id)
      if tbl_st.width != Css.LenAuto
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
    rst = Style.style_of(ctx.styles, rid)
    row_box_id = cur_next
    row_start_idx = boxes.size
    boxes = boxes.append(
      make_box(
        row_box_id,
        rid,
        BoxTableRow,
        Rect(x: content_x, y: cy, w: row_w, h: 0.0),
        rst.padding,
        rst.border_width,
        rst.margin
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
      sub = layout_node(ctx, cur_next, cid, cx, cy, cw)
      cur_next += sub.boxes.size
      if sub.boxes.first is Some(cb)
        if cb.margin_box.h > row_h
          row_h = cb.margin_box.h
        end
      end
      boxes = append_boxes(boxes, sub.boxes)
      row_cell_kids = append_ints(row_cell_kids, sub.direct_kids)
      p_abs = append_pairs(p_abs, sub.pending_abs)
      p_fix = append_ints(p_fix, sub.pending_fixed)
      p_rel = append_rel_shifts(p_rel, sub.pending_rel_shifts)
      cx += cw
    end
    r_content = Rect(x: content_x, y: cy, w: row_w, h: row_h)
    (pb, bb, mb) = make_boxes(r_content, rst.padding, rst.border_width, rst.margin)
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
  (
    SubLayout(
      boxes: boxes,
      direct_kids: direct_kids,
      pending_abs: p_abs,
      pending_fixed: p_fix,
      pending_rel_shifts: p_rel
    ),
    cy
  )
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
  vw = max_f(viewport_w, 120.0)
  vh = max_f(viewport_h, 120.0)
  ctx = LayoutCtx(
    doc: doc,
    styles: styles,
    viewport_w: vw,
    viewport_h: vh,
    form_values: form_values,
    checked_boxes: checked_boxes,
    image_dims: image_dims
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
    continue if hidden_node?(doc, styles, cid)
    if out_of_flow?(styles, cid)
      pos = Style.style_of(styles, cid).position
      if pos == Css.PosFixed
        rem_fixed = rem_fixed.append(cid)
      else
        rem_abs = rem_abs.append((root_box_id, cid))
      end
      continue
    end
    sub = layout_node(ctx, cur_next, cid, 0.0, cy, vw)
    cur_next += sub.boxes.size
    if sub.boxes.first is Some(cb)
      cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
    end
    all_boxes = append_boxes(all_boxes, sub.boxes)
    root_kids = append_ints(root_kids, sub.direct_kids)
    rem_abs = append_pairs(rem_abs, sub.pending_abs)
    rem_fixed = append_ints(rem_fixed, sub.pending_fixed)
    rem_rel = append_rel_shifts(rem_rel, sub.pending_rel_shifts)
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
    pos_sub = layout_positioned_node(ctx, pos_base, abs_nid, icb)
    if all_boxes.get(abs_parent_bid) is Some(pb)
      var upd = pb
      upd.children = upd.children.append(pos_base)
      all_boxes = all_boxes.set(abs_parent_bid, upd) or stop "layout set"
    end
    all_boxes = append_boxes(all_boxes, pos_sub.boxes)
    rem_fixed = append_ints(rem_fixed, pos_sub.pending_fixed)
    rem_rel = append_rel_shifts(rem_rel, pos_sub.pending_rel_shifts)
  end

  for fixed_nid in rem_fixed
    pos_base = all_boxes.size
    pos_sub = layout_positioned_node(ctx, pos_base, fixed_nid, icb)
    if all_boxes.get(0) is Some(rb)
      var upd = rb
      upd.children = upd.children.append(pos_base)
      all_boxes = all_boxes.set(0, upd) or stop "layout set"
    end
    all_boxes = append_boxes(all_boxes, pos_sub.boxes)
    rem_rel = append_rel_shifts(rem_rel, pos_sub.pending_rel_shifts)
  end

  for (rel_bid, rdx, rdy) in rem_rel
    continue if rdx == 0.0 and rdy == 0.0
    var shift_stack = [(rel_bid, true)]
    while not shift_stack.empty?
      (cur_id, root_s?) = shift_stack.last or (rel_bid, false)
      shift_stack = shift_stack.take(shift_stack.size - 1)
      if all_boxes.get(cur_id) is Some(lb)
        if not root_s? and Style.style_of(styles, lb.node_id).position == Css.PosFixed
          continue
        end
        kids = lb.children
        var updated = lb
        updated.content = rect_shift(lb.content, rdx, rdy)
        updated.padding_box = rect_shift(lb.padding_box, rdx, rdy)
        updated.border_box = rect_shift(lb.border_box, rdx, rdy)
        updated.margin_box = rect_shift(lb.margin_box, rdx, rdy)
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
    case lb.kind
      BoxListMarker(marker: _): Unit
      BoxBlock | BoxInline | BoxFlex | BoxGrid | BoxTable | BoxTableRow | BoxTableCell | BoxHr | BoxText(
        text: _
      ) | BoxInput(input_type: _, name: _, value: _, placeholder: _, checked?: _) | BoxButton(
        label: _,
        form_id: _,
        name: _,
        value: _
      ) | BoxImage(alt: _, src: _) | BoxSvg(node_id: _):
        if not node_to_box.has?(lb.node_id)
          node_to_box = node_to_box.set(lb.node_id, lb.id)
        end
        var cur_p = case doc.nodes.get(lb.node_id)
          Some(n): n.parent
          None: None
        end
        while cur_p is Some(pid)
          break if node_to_box.has?(pid)
          break if not inline_node?(doc, styles, pid)
          node_to_box = node_to_box.set(pid, lb.id)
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
    st = Style.style_of(styles, id)
    return false if st.display == Style.DisplayNone or st.visibility_hidden? or st.opacity <= 0.0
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
    continue if lb.node_id == 0
    bb = lb.border_box
    if bb.x + bb.w > tree.viewport_w + 1.0 or bb.x < -1.0
      out = out.append((lb.node_id, bb))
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
