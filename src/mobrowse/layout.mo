## Block, inline, flexbox, and table layout engine computing exact geometry boxes.
module Mobrowse.Layout
expose Rect(..),
BoxKind(..),
LayoutBox(..),
LayoutTree(..),
measure_text_width,
compute_layout,
compute_layout_with_forms,
box_for_node,
visible?,
overflows_viewport_x,
boxes_overlap?,
to_outline
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Style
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
  BoxTable
  BoxTableRow
  BoxTableCell
  BoxText(text: Text)
  BoxInput(input_type: Text, name: Text, value: Text, placeholder: Text, checked?: Bool)
  BoxButton(label: Text, form_id: Option(Int), name: Text, value: Text)
  BoxImage(alt: Text, src: Text)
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

struct Engine
  doc: Dom.Document
  styles: Style.StyleTree
  viewport_w: Float
  viewport_h: Float
  boxes: List(LayoutBox)
  node_to_box: Map(Int, Int)
  form_values: Map(Int, Text)
  checked_boxes: Set(Int)
end

struct InlineItem
  node_id: Int
  kind: BoxKind
  text: Text
  w: Float
  h: Float
  font_size: Float
  bold?: Bool
  monospace?: Bool
  margin_left: Float
  margin_right: Float
  padding_x: Float
  padding_y: Float
  border_x: Float
  border_y: Float
  break_before?: Bool
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

## Estimates horizontal text advance width using Unicode display width and font metrics.
fn measure_text_width(text: Text, font_size: Float, bold?: Bool, monospace?: Bool) : Float
  cols = Unicode16.display_width(text).to_float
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

fn add_box(
  eng: Engine,
  node_id: Int,
  kind: BoxKind,
  content: Rect,
  pad: Style.Edges,
  brd: Style.Edges,
  mrg: Style.Edges,
  register_node?: Bool
) : (Engine, Int)
  var e = eng
  id = e.boxes.size
  (pb, bb, mb) = make_boxes(content, pad, brd, mrg)
  lb = LayoutBox(
    id: id,
    node_id: node_id,
    kind: kind,
    content: content,
    padding_box: pb,
    border_box: bb,
    margin_box: mb,
    children: []
  )
  e.boxes = e.boxes.append(lb)
  if register_node? and not e.node_to_box.has?(node_id)
    e.node_to_box = e.node_to_box.set(node_id, id)
  end
  (e, id)
end

fn attach_box_child(eng: Engine, parent_id: Int, child_id: Int) : Engine
  var e = eng
  if e.boxes.get(parent_id) is Some(pb)
    var updated = pb
    updated.children = updated.children.append(child_id)
    e.boxes = e.boxes.set(parent_id, updated) or e.boxes
  end
  e
end

fn shift_subtree(boxes: List(LayoutBox), box_id: Int, dx: Float, dy: Float) : List(LayoutBox)
  return boxes if dx == 0.0 and dy == 0.0
  var bs = boxes
  if bs.get(box_id) is Some(lb)
    var updated = lb
    updated.content = rect_shift(lb.content, dx, dy)
    updated.padding_box = rect_shift(lb.padding_box, dx, dy)
    updated.border_box = rect_shift(lb.border_box, dx, dy)
    updated.margin_box = rect_shift(lb.margin_box, dx, dy)
    children = lb.children
    bs = bs.set(box_id, updated) or bs
    for cid in children
      bs = shift_subtree(bs, cid, dx, dy)
    end
  end
  bs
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
  eng: Engine,
  node_id: Int,
  tag: Text,
  st: Style.ComputedStyle,
  avail_w: Float
) : (BoxKind, Float, Float)
  if tag == "input"
    itype = (Dom.attr(eng.doc, node_id, "type") or "text").ascii_lowercase
    cname = Dom.attr(eng.doc, node_id, "name") or ""
    cval = eng.form_values.get(node_id) or (Dom.attr(eng.doc, node_id, "value") or "")
    ph = Dom.attr(eng.doc, node_id, "placeholder") or ""
    if itype == "checkbox" or itype == "radio"
      chk = if eng.checked_boxes.has?(node_id)
        true
      else
        Dom.has_attr?(eng.doc, node_id, "checked")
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
          form_id: enclosing_form_id(eng.doc, node_id),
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
    cname = Dom.attr(eng.doc, node_id, "name") or ""
    cval = eng.form_values.get(node_id) or Dom.raw_text(eng.doc, node_id)
    ph = Dom.attr(eng.doc, node_id, "placeholder") or ""
    raw_w = resolve_length(st.width, avail_w, st.font_size) or 260.0
    w = min_f(max_f(raw_w, 60.0), max_f(avail_w, 60.0))
    h = max_f(resolve_length(st.height, avail_w, st.font_size) or 72.0, 40.0)
    return (
      BoxInput(input_type: "textarea", name: cname, value: cval, placeholder: ph, checked?: false),
      w,
      h
    )
  else if tag == "button"
    cname = Dom.attr(eng.doc, node_id, "name") or ""
    cval = Dom.attr(eng.doc, node_id, "value") or ""
    raw_lbl = Dom.inner_text(eng.doc, node_id)
    label = if raw_lbl.empty?: "Button" else: raw_lbl
    raw_w = resolve_length(st.width, avail_w, st.font_size) or (
      measure_text_width(label, st.font_size, true, false) + 24.0
    )
    w = min_f(max_f(raw_w, 48.0), max_f(avail_w, 48.0))
    h = max_f(resolve_length(st.height, avail_w, st.font_size) or (st.font_size * 1.4 + 12.0), 28.0)
    return (
      BoxButton(
        label: label,
        form_id: enclosing_form_id(eng.doc, node_id),
        name: cname,
        value: cval
      ),
      w,
      h
    )
  else if tag == "select"
    cname = Dom.attr(eng.doc, node_id, "name") or ""
    var chosen = ""
    if eng.doc.nodes.get(node_id) is Some(sn)
      for cid in sn.children
        if Dom.tag_of(eng.doc, cid) == Some("option")
          lbl = Dom.inner_text(eng.doc, cid)
          if chosen.empty? or Dom.has_attr?(eng.doc, cid, "selected")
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
  else
    # img
    alt = Dom.attr(eng.doc, node_id, "alt") or ""
    src = Dom.attr(eng.doc, node_id, "src") or ""
    w_opt = resolve_length(st.width, avail_w, st.font_size)
    h_opt = resolve_length(st.height, avail_w, st.font_size)
    attr_w = html_px_attr(eng.doc, node_id, "width")
    attr_h = html_px_attr(eng.doc, node_id, "height")
    fallback_w = if alt.empty?
      24.0
    else
      min_f(max_f(measure_text_width(alt, 12.0, false, false) + 16.0, 48.0), max_f(avail_w, 48.0))
    end
    w = w_opt or (attr_w or fallback_w)
    h = h_opt or (attr_h or (if alt.empty?: 24.0 else: 32.0))
    return (BoxImage(alt: alt, src: src), w, h)
  end
end

fn form_or_img_tag?(tag: Text) : Bool
  tag == "input" or tag == "textarea" or tag == "button" or tag == "select" or tag == "img"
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

fn collect_inline_items(eng: Engine, node_id: Int, avail_w: Float, acc: List(InlineItem)) : List(
  InlineItem
)
  return acc if hidden_node?(eng.doc, eng.styles, node_id)
  case eng.doc.nodes.get(node_id)
    None: acc
    Some(n):
      st = Style.style_of(eng.styles, node_id)
      case n.kind
        Dom.NodeComment(text: _) | Dom.NodeDocument: acc
        Dom.NodeText(text: raw_txt):
          tokens = split_text_tokens(raw_txt, st.white_space_pre?)
          var out = acc
          line_h = st.font_size * st.line_height
          for tok in tokens
            if tok == "\n"
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: ""),
                  text: "",
                  w: 0.0,
                  h: line_h,
                  font_size: st.font_size,
                  bold?: st.bold?,
                  monospace?: st.monospace?,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  break_before?: true
                )
              )
            else
              w = measure_text_width(tok, st.font_size, st.bold?, st.monospace?)
              out = out.append(
                InlineItem(
                  node_id: node_id,
                  kind: BoxText(text: tok),
                  text: tok,
                  w: w,
                  h: line_h,
                  font_size: st.font_size,
                  bold?: st.bold?,
                  monospace?: st.monospace?,
                  margin_left: 0.0,
                  margin_right: 0.0,
                  padding_x: 0.0,
                  padding_y: 0.0,
                  border_x: 0.0,
                  border_y: 0.0,
                  break_before?: false
                )
              )
            end
          end
          out
        Dom.NodeElement(tag: tag, attrs: _):
          if tag == "br"
            line_h = st.font_size * st.line_height
            return acc.append(
              InlineItem(
                node_id: node_id,
                kind: BoxInline,
                text: "",
                w: 0.0,
                h: line_h,
                font_size: st.font_size,
                bold?: st.bold?,
                monospace?: st.monospace?,
                margin_left: 0.0,
                margin_right: 0.0,
                padding_x: 0.0,
                padding_y: 0.0,
                border_x: 0.0,
                border_y: 0.0,
                break_before?: true
              )
            )
          end
          if form_or_img_tag?(tag)
            (bk, w, h) = measure_button_or_input(eng, node_id, tag, st, avail_w)
            return acc.append(
              InlineItem(
                node_id: node_id,
                kind: bk,
                text: "",
                w: w,
                h: h,
                font_size: st.font_size,
                bold?: st.bold?,
                monospace?: st.monospace?,
                margin_left: st.margin.left,
                margin_right: st.margin.right,
                padding_x: st.padding.left + st.padding.right,
                padding_y: st.padding.top + st.padding.bottom,
                border_x: st.border_width.left + st.border_width.right,
                border_y: st.border_width.top + st.border_width.bottom,
                break_before?: false
              )
            )
          end
          var out = acc
          for cid in n.children
            out = collect_inline_items(eng, cid, avail_w, out)
          end
          out
      end
  end
end

fn register_inline_ancestors(eng: Engine, container_node_id: Int, node_id: Int, box_id: Int) : Engine
  var e = eng
  var cur = case e.doc.nodes.get(node_id)
    Some(n): n.parent
    None: None
  end
  while cur is Some(pid)
    break if pid == container_node_id
    if not e.node_to_box.has?(pid)
      e.node_to_box = e.node_to_box.set(pid, box_id)
    end
    cur = case e.doc.nodes.get(pid)
      Some(pn): pn.parent
      None: None
    end
  end
  e
end

fn flush_text_run(merged: List(InlineItem), pending: Option((InlineItem, List(Text), Float))) : List(
  InlineItem
)
  case pending
    None: merged
    Some((first, parts, w_sum)):
      if parts.size == 1
        merged.append(first)
      else
        combined = parts.join("")
        var upd = first
        upd.kind = BoxText(text: combined)
        upd.text = combined
        upd.w = w_sum
        merged.append(upd)
      end
  end
end

fn flush_inline_line(
  eng: Engine,
  parent_box_id: Int,
  container_node_id: Int,
  line: List(InlineItem),
  start_x: Float,
  y: Float,
  avail_w: Float,
  text_align: Style.TextAlign
) : (Engine, Float)
  return (eng, y) if line.empty?
  var trimmed = line
  while not trimmed.empty?
    last_item = case trimmed.last
      Some(li): li
      None: break
    end
    if last_item.kind is BoxText(text: t) and t == " "
      trimmed = trimmed.take(trimmed.size - 1)
    else
      break
    end
  end
  return (eng, y) if trimmed.empty?

  var merged = []
  var pending = None
  for item in trimmed
    case item.kind
      BoxText(text: t):
        case pending
          Some((first, parts, w_sum)) if first.node_id == item.node_id: pending = Some((
            first,
            parts.append(t),
            w_sum + item.w
          ))
          Some(_) | None:
            merged = flush_text_run(merged, pending)
            pending = Some((item, [t], item.w))
        end
      BoxInline | BoxBlock | BoxFlex | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxHr | BoxListMarker(
        marker: _
      ):
        merged = flush_text_run(merged, pending)
        pending = None
        merged = merged.append(item)
    end
  end
  merged = flush_text_run(merged, pending)

  var total_w = 0.0
  var line_h = 0.0
  for item in merged
    total_w += item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
    ih = item.h + item.padding_y + item.border_y
    if ih > line_h
      line_h = ih
    end
  end

  offset_x = case text_align
    Style.AlignLeft: 0.0
    Style.AlignTextCenter: max_f((avail_w - total_w) / 2.0, 0.0)
    Style.AlignRight: max_f(avail_w - total_w, 0.0)
  end

  var e = eng
  var cx = start_x + offset_x
  for item in merged
    ist = Style.style_of(e.styles, item.node_id)
    item_h = item.h + item.padding_y + item.border_y
    cy = y + (line_h - item_h) / 2.0
    content_x = cx + item.margin_left + ist.border_width.left + ist.padding.left
    content_y = cy + ist.border_width.top + ist.padding.top
    (e1, bid) = case item.kind
      BoxText(text: _): add_box(
        e,
        item.node_id,
        item.kind,
        Rect(x: content_x, y: cy, w: item.w, h: item.h),
        Style.zero_edges(),
        Style.zero_edges(),
        Style.zero_edges(),
        true
      )
      BoxInline | BoxBlock | BoxFlex | BoxTable | BoxTableRow | BoxTableCell | BoxInput(
        input_type: _,
        name: _,
        value: _,
        placeholder: _,
        checked?: _
      ) | BoxButton(label: _, form_id: _, name: _, value: _) | BoxImage(alt: _, src: _) | BoxHr | BoxListMarker(
        marker: _
      ): add_box(
        e,
        item.node_id,
        item.kind,
        Rect(x: content_x, y: content_y, w: item.w, h: item.h),
        ist.padding,
        ist.border_width,
        ist.margin,
        true
      )
    end
    e1_reg = register_inline_ancestors(e1, container_node_id, item.node_id, bid)
    e = attach_box_child(e1_reg, parent_box_id, bid)
    cx += item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
  end
  (e, y + line_h)
end

fn layout_inline_run(
  eng: Engine,
  parent_box_id: Int,
  container_node_id: Int,
  inline_node_ids: List(Int),
  start_x: Float,
  start_y: Float,
  avail_w: Float,
  text_align: Style.TextAlign
) : (Engine, Float)
  var items = []
  for nid in inline_node_ids
    items = collect_inline_items(eng, nid, avail_w, items)
  end
  return (eng, start_y) if items.empty?

  var e = eng
  var cur_y = start_y
  var line = []
  var line_w = 0.0
  for item in items
    if item.break_before?
      (e1, next_y) = flush_inline_line(
        e,
        parent_box_id,
        container_node_id,
        line,
        start_x,
        cur_y,
        avail_w,
        text_align
      )
      e = e1
      cur_y = if line.empty?: cur_y + item.h else: next_y
      line = []
      line_w = 0.0
      continue
    end
    item_full_w = item.margin_left + item.border_x + item.padding_x + item.w + item.margin_right
    if line.empty?
      if item.kind is BoxText(text: t) and t == " "
        continue
      end
      line = line.append(item)
      line_w = item_full_w
    else if line_w + item_full_w <= avail_w or avail_w <= 0.0
      line = line.append(item)
      line_w += item_full_w
    else
      (e1, next_y) = flush_inline_line(
        e,
        parent_box_id,
        container_node_id,
        line,
        start_x,
        cur_y,
        avail_w,
        text_align
      )
      e = e1
      cur_y = next_y
      if item.kind is BoxText(text: t) and t == " "
        line = []
        line_w = 0.0
      else
        line = [item]
        line_w = item_full_w
      end
    end
  end
  flush_inline_line(e, parent_box_id, container_node_id, line, start_x, cur_y, avail_w, text_align)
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

fn measure_min_max_width(eng: Engine, node_id: Int, avail_w: Float) : Float
  return 0.0 if hidden_node?(eng.doc, eng.styles, node_id)
  st = Style.style_of(eng.styles, node_id)
  if resolve_length(st.width, avail_w, st.font_size) is Some(ew)
    return ew + st.margin.left + st.margin.right
  end
  case eng.doc.nodes.get(node_id)
    None: 0.0
    Some(n):
      case n.kind
        Dom.NodeText(text: t): measure_text_width(
          t.words.join(" "),
          st.font_size,
          st.bold?,
          st.monospace?
        )
        Dom.NodeComment(text: _) | Dom.NodeDocument: 0.0
        Dom.NodeElement(tag: tag, attrs: _):
          h_extra = st.padding.left +
            st.padding.right +
            st.border_width.left +
            st.border_width.right +
            st.margin.left +
            st.margin.right
          if form_or_img_tag?(tag)
            (_, w, _) = measure_button_or_input(eng, node_id, tag, st, avail_w)
            return w + h_extra
          end
          var max_w = 0.0
          var inline_sum = 0.0
          for cid in n.children
            cw = measure_min_max_width(eng, cid, avail_w)
            if inline_node?(eng.doc, eng.styles, cid)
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

fn layout_node(eng: Engine, parent_box_id: Int, node_id: Int, x: Float, y: Float, avail_w: Float) : (
  Engine,
  Int
)
  st = Style.style_of(eng.styles, node_id)
  tag = Dom.tag_of(eng.doc, node_id) or ""

  if tag == "hr"
    w = compute_block_content_width(st, avail_w)
    var brd = st.border_width
    if brd.top == 0.0
      brd.top = 1.0
    end
    cx = x + st.margin.left + brd.left + st.padding.left
    cy = y + st.margin.top + brd.top + st.padding.top
    (e1, bid) = add_box(
      eng,
      node_id,
      BoxHr,
      Rect(x: cx, y: cy, w: w, h: 0.0),
      st.padding,
      brd,
      st.margin,
      true
    )
    e2 = attach_box_child(e1, parent_box_id, bid)
    return (e2, bid)
  end

  if form_or_img_tag?(tag)
    (bk, w, h) = measure_button_or_input(eng, node_id, tag, st, avail_w)
    cx = x + st.margin.left + st.border_width.left + st.padding.left
    cy = y + st.margin.top + st.border_width.top + st.padding.top
    (e1, bid) = add_box(
      eng,
      node_id,
      bk,
      Rect(x: cx, y: cy, w: w, h: h),
      st.padding,
      st.border_width,
      st.margin,
      true
    )
    e2 = attach_box_child(e1, parent_box_id, bid)
    return (e2, bid)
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
    Style.DisplayTable: BoxTable
    Style.DisplayTableRow: BoxTableRow
    Style.DisplayTableCell: BoxTableCell
    Style.DisplayBlock | Style.DisplayInline | Style.DisplayInlineBlock | Style.DisplayListItem | Style
      .DisplayNone: BoxBlock
  end

  (e0, my_id) = add_box(
    eng,
    node_id,
    box_kind,
    Rect(x: content_x, y: content_y, w: content_w, h: 0.0),
    st.padding,
    st.border_width,
    st.margin,
    true
  )
  var e = attach_box_child(e0, parent_box_id, my_id)

  if st.display == Style.DisplayListItem
    (em, mid) = add_box(
      e,
      node_id,
      BoxListMarker(marker: "•"),
      Rect(x: content_x - 14.0, y: content_y, w: 12.0, h: st.font_size * st.line_height),
      Style.zero_edges(),
      Style.zero_edges(),
      Style.zero_edges(),
      false
    )
    e = attach_box_child(em, my_id, mid)
  end

  children_ids = case e.doc.nodes.get(node_id)
    Some(n): n.children
    None: []
  end

  (e_after, end_y) = if st.display == Style.DisplayFlex
    layout_flex_box(e, my_id, st, children_ids, content_x, content_y, content_w)
  else if st.display == Style.DisplayTable
    layout_table_box(e, my_id, node_id, content_x, content_y, content_w)
  else
    layout_flow_children(e, my_id, node_id, st, children_ids, content_x, content_y, content_w)
  end
  e = e_after

  intrinsic_h = max_f(end_y - content_y, 0.0)
  final_h = case resolve_length(st.height, e.viewport_h, st.font_size)
    Some(eh):
      if st.box_sizing == Style.BorderBox
        max_f(
          eh - st.padding.top - st.padding.bottom - st.border_width.top - st.border_width.bottom,
          intrinsic_h
        )
      else
        max_f(eh, intrinsic_h)
      end
    None: intrinsic_h
  end

  if e.boxes.get(my_id) is Some(mb_cur)
    var upd = mb_cur
    upd.content = Rect(x: content_x, y: content_y, w: content_w, h: final_h)
    (pb, bb, mb) = make_boxes(upd.content, st.padding, st.border_width, st.margin)
    upd.padding_box = pb
    upd.border_box = bb
    upd.margin_box = mb
    e.boxes = e.boxes.set(my_id, upd) or e.boxes
  end
  (e, my_id)
end

fn layout_flow_children(
  eng: Engine,
  parent_box_id: Int,
  container_node_id: Int,
  st: Style.ComputedStyle,
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (Engine, Float)
  var e = eng
  var cursor_y = content_y
  var inline_run = []
  for cid in children_ids
    continue if hidden_node?(e.doc, e.styles, cid)
    if inline_node?(e.doc, e.styles, cid)
      inline_run = inline_run.append(cid)
    else
      if not inline_run.empty?
        (e_in, next_y) = layout_inline_run(
          e,
          parent_box_id,
          container_node_id,
          inline_run,
          content_x,
          cursor_y,
          content_w,
          st.text_align
        )
        e = e_in
        cursor_y = next_y
        inline_run = []
      end
      (e_blk, c_box_id) = layout_node(e, parent_box_id, cid, content_x, cursor_y, content_w)
      e = e_blk
      if e.boxes.get(c_box_id) is Some(cb)
        cursor_y = max_f(cb.margin_box.y + cb.margin_box.h, cursor_y)
      end
    end
  end
  if not inline_run.empty?
    (e_in, next_y) = layout_inline_run(
      e,
      parent_box_id,
      container_node_id,
      inline_run,
      content_x,
      cursor_y,
      content_w,
      st.text_align
    )
    e = e_in
    cursor_y = next_y
  end
  (e, cursor_y)
end

fn layout_flex_box(
  eng: Engine,
  parent_box_id: Int,
  st: Style.ComputedStyle,
  children_ids: List(Int),
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (Engine, Float)
  visible_children = children_ids.filter(fn(cid) not hidden_node?(eng.doc, eng.styles, cid) end)
  return (eng, content_y) if visible_children.empty?

  var e = eng
  if st.flex_dir == Style.FlexColumn
    var cy = content_y
    for (idx, cid) in visible_children.enumerate
      (e1, bid) = layout_node(e, parent_box_id, cid, content_x, cy, content_w)
      e = e1
      if e.boxes.get(bid) is Some(cb)
        cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
      end
      if idx + 1 < visible_children.size
        cy += st.gap
      end
    end
    return (e, cy)
  end

  n_items = visible_children.size
  gap_count = if n_items > 1: n_items - 1 else: 0
  total_gap = st.gap * gap_count.to_float
  avail_for_items = max_f(content_w - total_gap, 0.0)
  var basis_widths = []
  var grows = []
  var total_basis = 0.0
  var total_grow = 0.0
  for cid in visible_children
    cst = Style.style_of(e.styles, cid)
    bw = case resolve_length(cst.width, avail_for_items, cst.font_size)
      Some(explicit): explicit + cst.margin.left + cst.margin.right
      None:
        if cst.flex_grow > 0.0
          min_f(measure_min_max_width(e, cid, avail_for_items), avail_for_items / n_items.to_float)
        else
          measure_min_max_width(e, cid, avail_for_items)
        end
    end
    basis_widths = basis_widths.append(bw)
    grows = grows.append(cst.flex_grow)
    total_basis += bw
    total_grow += cst.flex_grow
  end

  extra = max_f(avail_for_items - total_basis, 0.0)
  var item_widths = []
  for idx in 0..n_items
    bw = basis_widths.get(idx) or 0.0
    g = grows.get(idx) or 0.0
    final_w = if total_grow > 0.0 and extra > 0.0
      bw + extra * (g / total_grow)
    else if total_basis > avail_for_items and total_basis > 0.0
      bw * (avail_for_items / total_basis)
    else
      bw
    end
    item_widths = item_widths.append(max_f(final_w, 24.0))
  end

  used_sum = item_widths.sum + total_gap
  free_space = max_f(content_w - used_sum, 0.0)
  (lead_x, between_gap) = case st.justify_content
    Style.JustifyStart: (0.0, st.gap)
    Style.JustifyCenter: (free_space / 2.0, st.gap)
    Style.JustifyEnd: (free_space, st.gap)
    Style.JustifySpaceBetween: if n_items > 1: (0.0, st.gap + free_space / (n_items - 1).to_float) else: (
      0.0,
      st.gap
    )
    Style.JustifySpaceAround:
      pad_gap = free_space / n_items.to_float
      (pad_gap / 2.0, st.gap + pad_gap)
  end

  var cx = content_x + lead_x
  var max_h = 0.0
  var item_box_ids = []
  for (idx, cid) in visible_children.enumerate
    iw = item_widths.get(idx) or 80.0
    (e1, bid) = layout_node(e, parent_box_id, cid, cx, content_y, iw)
    e = e1
    item_box_ids = item_box_ids.append(bid)
    if e.boxes.get(bid) is Some(cb)
      if cb.margin_box.h > max_h
        max_h = cb.margin_box.h
      end
    end
    cx += iw + between_gap
  end

  for bid in item_box_ids
    if e.boxes.get(bid) is Some(cb)
      ih = cb.margin_box.h
      dy = case st.align_items
        Style.AlignCenter: (max_h - ih) / 2.0
        Style.AlignEnd: max_h - ih
        Style.AlignStart | Style.AlignStretch: 0.0
      end
      if dy > 0.0
        e.boxes = shift_subtree(e.boxes, bid, 0.0, dy)
      end
    end
  end

  (e, content_y + max_h)
end

fn layout_table_box(
  eng: Engine,
  parent_box_id: Int,
  table_node_id: Int,
  content_x: Float,
  content_y: Float,
  content_w: Float
) : (Engine, Float)
  rows = collect_table_rows(eng.doc, eng.styles, table_node_id)
  return (eng, content_y) if rows.empty?

  var all_row_cells = []
  var max_cols = 0
  for rid in rows
    cells = collect_row_cells(eng.doc, eng.styles, rid)
    all_row_cells = all_row_cells.append(cells)
    if cells.size > max_cols
      max_cols = cells.size
    end
  end
  return (eng, content_y) if max_cols == 0

  final_cols = if max_cols == 1
    [content_w]
  else
    var col_widths = []
    for cells in all_row_cells
      for (ci, cid) in cells.enumerate
        cw = max_f(measure_min_max_width(eng, cid, content_w), 20.0)
        if ci >= col_widths.size
          col_widths = col_widths.append(cw)
        else
          prev = col_widths.get(ci) or 0.0
          if cw > prev
            col_widths = col_widths.set(ci, cw) or col_widths
          end
        end
      end
    end
    total_w = col_widths.sum
    if total_w > content_w and total_w > 0.0
      scale = content_w / total_w
      col_widths.map(fn(w) max_f(w * scale, 12.0) end)
    else if total_w < content_w and total_w > 0.0
      tbl_st = Style.style_of(eng.styles, table_node_id)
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

  var e = eng
  var cy = content_y
  for (ri, rid) in rows.enumerate
    rst = Style.style_of(e.styles, rid)
    row_w = final_cols.sum
    (er, row_box_id) = add_box(
      e,
      rid,
      BoxTableRow,
      Rect(x: content_x, y: cy, w: row_w, h: 0.0),
      rst.padding,
      rst.border_width,
      rst.margin,
      true
    )
    e = attach_box_child(er, parent_box_id, row_box_id)

    cells = all_row_cells.get(ri) or []
    var cx = content_x
    var row_h = 0.0
    for (ci, cid) in cells.enumerate
      cw = final_cols.get(ci) or 40.0
      (ec, cell_box_id) = layout_node(e, row_box_id, cid, cx, cy, cw)
      e = ec
      if e.boxes.get(cell_box_id) is Some(cb)
        if cb.margin_box.h > row_h
          row_h = cb.margin_box.h
        end
      end
      cx += cw
    end
    if e.boxes.get(row_box_id) is Some(rb)
      var r_upd = rb
      r_upd.content = Rect(x: content_x, y: cy, w: row_w, h: row_h)
      (pb, bb, mb) = make_boxes(r_upd.content, rst.padding, rst.border_width, rst.margin)
      r_upd.padding_box = pb
      r_upd.border_box = bb
      r_upd.margin_box = mb
      e.boxes = e.boxes.set(row_box_id, r_upd) or e.boxes
    end
    cy += row_h
  end
  (e, cy)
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
  vw = max_f(viewport_w, 120.0)
  vh = max_f(viewport_h, 120.0)
  eng0 = Engine(
    doc: doc,
    styles: styles,
    viewport_w: vw,
    viewport_h: vh,
    boxes: [],
    node_to_box: {},
    form_values: form_values,
    checked_boxes: checked_boxes
  )
  (eng1, root_box_id) = add_box(
    eng0,
    doc.root,
    BoxBlock,
    Rect(x: 0.0, y: 0.0, w: vw, h: 0.0),
    Style.zero_edges(),
    Style.zero_edges(),
    Style.zero_edges(),
    true
  )
  var e = eng1
  var cy = 0.0
  root_children = case doc.nodes.get(doc.root)
    Some(rn): rn.children
    None: []
  end
  for cid in root_children
    continue if hidden_node?(e.doc, e.styles, cid)
    (en, bid) = layout_node(e, root_box_id, cid, 0.0, cy, vw)
    e = en
    if e.boxes.get(bid) is Some(cb)
      cy = max_f(cb.margin_box.y + cb.margin_box.h, cy)
    end
  end
  content_h = max_f(cy, vh)
  if e.boxes.get(root_box_id) is Some(rb)
    var r_upd = rb
    r_upd.content = Rect(x: 0.0, y: 0.0, w: vw, h: content_h)
    r_upd.padding_box = r_upd.content
    r_upd.border_box = r_upd.content
    r_upd.margin_box = r_upd.content
    e.boxes = e.boxes.set(root_box_id, r_upd) or e.boxes
  end
  LayoutTree(
    root: root_box_id,
    viewport_w: vw,
    viewport_h: vh,
    content_height: content_h,
    boxes: e.boxes,
    node_to_box: e.node_to_box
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
        BoxTable: "Table"
        BoxTableRow: "TableRow"
        BoxTableCell: "TableCell"
        BoxText(text: t): "Text(\"#{t}\")"
        BoxInput(input_type: it, name: n, value: _, placeholder: _, checked?: _): "Input(#{it}, #{n})"
        BoxButton(label: l, form_id: _, name: _, value: _): "Button(\"#{l}\")"
        BoxImage(alt: a, src: _): "Img(\"#{a}\")"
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
