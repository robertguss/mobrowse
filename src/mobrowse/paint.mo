## Display list generator, interactive hit-testing, SVG exporter, and plain-text renderer.
module Mobrowse.Paint
expose PaintCmd(..),
HitKind(..),
HitRegion(..),
LoadedImage(..),
DisplayList(..),
DisplayListDiff(..),
paint,
paint_with_images,
hit_test,
diff_display_lists,
to_svg,
to_plain_text
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Jpeg
use Mobrowse.Layout
use Mobrowse.Png
use Mobrowse.Style
use Mobrowse.Svg

## Decoded raster or vector image cached per-tab to avoid re-decoding on viewport resize.
enum LoadedImage
  ImgRaster(width: Int, height: Int, rgba_b64: Text)
  ImgSvg(xml: Text)
end

## Low-level 2D drawing instruction emitted by the MoBrowse layout engine.
enum PaintCmd
  FillRect(x: Float, y: Float, w: Float, h: Float, color: Text, radius: Float)
  StrokeRect(x: Float, y: Float, w: Float, h: Float, color: Text, line_width: Float, radius: Float)
  DrawText(
    x: Float,
    y: Float,
    text: Text,
    color: Text,
    font_size: Float,
    bold?: Bool,
    italic?: Bool,
    monospace?: Bool,
    underline?: Bool
  )
  DrawLine(x1: Float, y1: Float, x2: Float, y2: Float, color: Text, line_width: Float)
  PushClip(x: Float, y: Float, w: Float, h: Float, radius: Float)
  PopClip
  PushOpacity(alpha: Float)
  PopOpacity
  BoxShadow(
    x: Float,
    y: Float,
    w: Float,
    h: Float,
    radius: Float,
    dx: Float,
    dy: Float,
    blur: Float,
    color: Text
  )
  FillCircle(cx: Float, cy: Float, r: Float, color: Text)
  StrokeCircle(cx: Float, cy: Float, r: Float, color: Text, line_width: Float)
  DrawPolyline(
    points: List((Float, Float)),
    fill_color: Option(Text),
    stroke_color: Option(Text),
    line_width: Float,
    closed?: Bool
  )
  DrawImage(
    x: Float,
    y: Float,
    w: Float,
    h: Float,
    img_w: Int,
    img_h: Int,
    rgba_b64: Text,
    alt: Text
  )
end

## Interactive target classification for a hit region.
enum HitKind
  HitLink(href: Text)
  HitInput(name: Text, input_type: Text, value: Text, placeholder: Text)
  HitCheckbox(name: Text, value: Text, checked?: Bool)
  HitSubmit(form_node_id: Int, name: Text, value: Text)
end

## Interactive clickable rectangle mapped back to a DOM node.
struct HitRegion
  node_id: Int
  x: Float
  y: Float
  w: Float
  h: Float
  kind: HitKind
  label: Text
end

## Complete rendered page frame sent to CLI, tests, SVG export, or the Canvas Viewer.
struct DisplayList
  width: Float
  height: Float
  bg_color: Text
  commands: List(PaintCmd)
  hit_regions: List(HitRegion)
end

## Structural diff between two `DisplayList` frames for regression testing and snapshot inspection.
struct DisplayListDiff
  equal?: Bool
  before_cmd_count: Int
  after_cmd_count: Int
  added_count: Int
  removed_count: Int
  text_added: List(Text)
  text_removed: List(Text)
  rect_delta: Int
  image_delta: Int
  hit_region_delta: Int
  summary: Text
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn compute_node_links(doc: Dom.Document) : List(Option((Int, Text)))
  var out = []
  for n in doc.nodes
    inherited = case n.parent
      Some(pid): out.get(pid) or None
      None: None
    end
    link_info = case n.kind
      Dom.NodeElement(tag: tag, attrs: attrs) if tag == "a":
        var found = None
        for (ak, av) in attrs
          if ak == "href"
            tr = av.trim
            if not tr.empty?
              found = Some((n.id, tr))
            end
            break
          end
        end
        if found is Some(_): found else: inherited
      Dom.NodeDocument | Dom.NodeElement(tag: _, attrs: _) | Dom.NodeText(text: _) | Dom.NodeComment(
        text: _
      ): inherited
    end
    out = out.append(link_info)
  end
  out
end

fn root_canvas_bg(doc: Dom.Document, styles: Style.StyleTree) : Text
  for bid in Dom.find_by_tag(doc, "body")
    if Style.style_of(styles, bid).bg_color is Some(c)
      return Css.color_to_css(c)
    end
  end
  for hid in Dom.find_by_tag(doc, "html")
    if Style.style_of(styles, hid).bg_color is Some(c)
      return Css.color_to_css(c)
    end
  end
  "#ffffff"
end

fn paint_borders(bb: Layout.Rect, st: Style.ComputedStyle, cmds: List(PaintCmd)) : List(PaintCmd)
  bw = st.border_width
  return cmds if bw.top <= 0.0 and bw.right <= 0.0 and bw.bottom <= 0.0 and bw.left <= 0.0
  col = Css.color_to_css(st.border_color)
  if bw.top == bw.right and bw.right == bw.bottom and bw.bottom == bw.left and bw.top > 0.0
    return cmds.append(
      StrokeRect(
        x: bb.x,
        y: bb.y,
        w: bb.w,
        h: bb.h,
        color: col,
        line_width: bw.top,
        radius: st.border_radius
      )
    )
  end
  var out = cmds
  if bw.top > 0.0
    out = out.append(
      DrawLine(
        x1: bb.x,
        y1: bb.y + bw.top / 2.0,
        x2: bb.x + bb.w,
        y2: bb.y + bw.top / 2.0,
        color: col,
        line_width: bw.top
      )
    )
  end
  if bw.bottom > 0.0
    out = out.append(
      DrawLine(
        x1: bb.x,
        y1: bb.y + bb.h - bw.bottom / 2.0,
        x2: bb.x + bb.w,
        y2: bb.y + bb.h - bw.bottom / 2.0,
        color: col,
        line_width: bw.bottom
      )
    )
  end
  if bw.left > 0.0
    out = out.append(
      DrawLine(
        x1: bb.x + bw.left / 2.0,
        y1: bb.y,
        x2: bb.x + bw.left / 2.0,
        y2: bb.y + bb.h,
        color: col,
        line_width: bw.left
      )
    )
  end
  if bw.right > 0.0
    out = out.append(
      DrawLine(
        x1: bb.x + bb.w - bw.right / 2.0,
        y1: bb.y,
        x2: bb.x + bb.w - bw.right / 2.0,
        y2: bb.y + bb.h,
        color: col,
        line_width: bw.right
      )
    )
  end
  out
end

fn svg_primitives_to_cmds(prims: List(Svg.SvgPrimitive), cmds: List(PaintCmd)) : List(PaintCmd)
  var out = cmds
  for pr in prims
    case pr
      Svg.SvgFillRect(x: x, y: y, w: w, h: h, color: c, radius: r): out = out.append(
        FillRect(x: x, y: y, w: w, h: h, color: c, radius: r)
      )
      Svg.SvgStrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): out = out
        .append(StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r))
      Svg.SvgFillCircle(cx: cx, cy: cy, r: r, color: c): out = out.append(
        FillCircle(cx: cx, cy: cy, r: r, color: c)
      )
      Svg.SvgStrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): out = out.append(
        StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw)
      )
      Svg.SvgLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): out = out.append(
        DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw)
      )
      Svg.SvgPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl): out =
      out.append(
        DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl)
      )
      Svg.SvgText(x: x, y: y, text: txt, color: c, font_size: fs, bold?: b): out = out.append(
        DrawText(
          x: x,
          y: y,
          text: txt,
          color: c,
          font_size: fs,
          bold?: b,
          italic?: false,
          monospace?: false,
          underline?: false
        )
      )
    end
  end
  out
end

fn resolve_inline_image(src: Text, images: Map(Text, LoadedImage)) : Option(LoadedImage)
  if images.get(src) is Some(found)
    return Some(found)
  end
  low = src.trim.ascii_lowercase
  if low.starts_with?("data:image/png")
    if Png.decode_data_uri_png(src, 131072, 160) is Ok(dec)
      return Some(ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/jpeg") or low.starts_with?("data:image/jpg")
    if Jpeg.decode_data_uri_jpeg(src, 131072, 160) is Ok(dec)
      return Some(ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/svg+xml")
    if Svg.decode_data_uri_svg(src) is Some(xml)
      return Some(ImgSvg(xml: xml))
    end
  end
  None
end

fn emit_box_self(
  doc: Dom.Document,
  styles: Style.StyleTree,
  node_links: List(Option((Int, Text))),
  images: Map(Text, LoadedImage),
  lb: Layout.LayoutBox
) : (List(PaintCmd), List(HitRegion))
  st = Style.style_of(styles, lb.node_id)
  if st.visibility_hidden? or st.opacity <= 0.0
    return ([], [])
  end

  var out_cmds = []
  var out_hits = []
  bb = lb.border_box

  case lb.kind
    Layout.BoxText(text: txt):
      has_inline_chrome? = (
        st.display == Style.DisplayInline or st.display == Style.DisplayInlineBlock
      ) and (
        st.bg_color is Some(_) or
          st.border_width.top > 0.0 or
          st.border_width.right > 0.0 or
          st.border_width.bottom > 0.0 or
          st.border_width.left > 0.0
      )
      if has_inline_chrome? and bb.w > 0.0 and bb.h > 0.0
        if st.bg_color is Some(bg)
          out_cmds = out_cmds.append(
            FillRect(
              x: bb.x,
              y: bb.y,
              w: bb.w,
              h: bb.h,
              color: Css.color_to_css(bg),
              radius: st.border_radius
            )
          )
        end
        out_cmds = paint_borders(bb, st, out_cmds)
      end
      if not txt.trim.empty?
        col = Css.color_to_css(st.color)
        out_cmds = out_cmds.append(
          DrawText(
            x: lb.content.x,
            y: lb.content.y,
            text: txt,
            color: col,
            font_size: st.font_size,
            bold?: st.bold?,
            italic?: st.italic?,
            monospace?: st.monospace?,
            underline?: st.underline?
          )
        )
        if (node_links.get(lb.node_id) or None) is Some((aid, href))
          hx = if has_inline_chrome?: bb.x else: lb.content.x
          hy = if has_inline_chrome?: bb.y else: lb.content.y
          hw = if has_inline_chrome?: bb.w else: lb.content.w
          hh = if has_inline_chrome?: bb.h else: lb.content.h
          out_hits = out_hits.append(
            HitRegion(
              node_id: aid,
              x: hx,
              y: hy,
              w: max_f(hw, 8.0),
              h: max_f(hh, 14.0),
              kind: HitLink(href: href),
              label: txt.trim
            )
          )
        end
      end
    Layout.BoxListMarker(marker: m): out_cmds = out_cmds.append(
      DrawText(
        x: lb.content.x,
        y: lb.content.y,
        text: m,
        color: Css.color_to_css(st.color),
        font_size: st.font_size,
        bold?: false,
        italic?: false,
        monospace?: false,
        underline?: false
      )
    )
    Layout.BoxHr: out_cmds = out_cmds.append(
      DrawLine(
        x1: bb.x,
        y1: bb.y,
        x2: bb.x + bb.w,
        y2: bb.y,
        color: Css.color_to_css(st.border_color),
        line_width: max_f(st.border_width.top, 1.0)
      )
    )
    Layout.BoxInput(input_type: itype, name: name, value: value, placeholder: ph, checked?: chk):
      if itype == "checkbox" or itype == "radio"
        out_cmds = out_cmds.append(
          FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: "#ffffff", radius: 3.0)
        ).append(
          StrokeRect(
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            color: "#475569",
            line_width: 1.5,
            radius: 3.0
          )
        )
        if chk
          out_cmds = out_cmds.append(
            FillRect(
              x: bb.x + 3.5,
              y: bb.y + 3.5,
              w: max_f(bb.w - 7.0, 4.0),
              h: max_f(bb.h - 7.0, 4.0),
              color: "#2563eb",
              radius: 2.0
            )
          )
        end
        out_hits = out_hits.append(
          HitRegion(
            node_id: lb.node_id,
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            kind: HitCheckbox(name: name, value: value, checked?: chk),
            label: name
          )
        )
      else
        bg = case st.bg_color
          Some(c): Css.color_to_css(c)
          None: "#ffffff"
        end
        out_cmds = out_cmds.append(
          FillRect(
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            color: bg,
            radius: max_f(st.border_radius, 4.0)
          )
        ).append(
          StrokeRect(
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            color: "#94a3b8",
            line_width: 1.0,
            radius: max_f(st.border_radius, 4.0)
          )
        )
        shown_text = if itype == "password" and not value.empty?
          cnt = case min_f(value.char_count.to_float, 24.0).round.to_decimal
            Some(d): d.to_int or 8
            None: 8
          end
          "•".repeat(cnt)
        else if not value.empty?
          value
        else
          ph
        end
        txt_col = if value.empty?: "#94a3b8" else: Css.color_to_css(st.color)
        if not shown_text.empty?
          out_cmds = out_cmds.append(
            DrawText(
              x: lb.content.x + 6.0,
              y: lb.content.y + 6.0,
              text: shown_text,
              color: txt_col,
              font_size: st.font_size,
              bold?: false,
              italic?: false,
              monospace?: st.monospace?,
              underline?: false
            )
          )
        end
        out_hits = out_hits.append(
          HitRegion(
            node_id: lb.node_id,
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            kind: HitInput(name: name, input_type: itype, value: value, placeholder: ph),
            label: if name.empty?: ph else: name
          )
        )
      end
    Layout.BoxButton(label: label, form_id: form_opt, name: name, value: value):
      bg = case st.bg_color
        Some(c): Css.color_to_css(c)
        None: "#e2e8f0"
      end
      txt_col = if st.bg_color is Some(_): Css.color_to_css(st.color) else: "#0f172a"
      out_cmds = out_cmds.append(
        FillRect(
          x: bb.x,
          y: bb.y,
          w: bb.w,
          h: bb.h,
          color: bg,
          radius: max_f(st.border_radius, 5.0)
        )
      ).append(
        StrokeRect(
          x: bb.x,
          y: bb.y,
          w: bb.w,
          h: bb.h,
          color: "#94a3b8",
          line_width: 1.0,
          radius: max_f(st.border_radius, 5.0)
        )
      ).append(
        DrawText(
          x: lb.content.x + 10.0,
          y: lb.content.y + 6.0,
          text: label,
          color: txt_col,
          font_size: st.font_size,
          bold?: true,
          italic?: false,
          monospace?: false,
          underline?: false
        )
      )
      case form_opt
        Some(fid): out_hits = out_hits.append(
          HitRegion(
            node_id: lb.node_id,
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            kind: HitSubmit(form_node_id: fid, name: name, value: value),
            label: label
          )
        )
        None:
          if (node_links.get(lb.node_id) or None) is Some((aid, href))
            out_hits = out_hits.append(
              HitRegion(
                node_id: aid,
                x: bb.x,
                y: bb.y,
                w: bb.w,
                h: bb.h,
                kind: HitLink(href: href),
                label: label
              )
            )
          end
      end
    Layout.BoxImage(alt: alt, src: src):
      case resolve_inline_image(src.trim, images)
        Some(ImgRaster(width: iw, height: ih, rgba_b64: b64)): out_cmds = out_cmds.append(
          DrawImage(
            x: lb.content.x,
            y: lb.content.y,
            w: lb.content.w,
            h: lb.content.h,
            img_w: iw,
            img_h: ih,
            rgba_b64: b64,
            alt: alt
          )
        )
        Some(ImgSvg(xml: xml)):
          scene = Svg.render_svg_text(
            xml,
            lb.content.x,
            lb.content.y,
            lb.content.w,
            lb.content.h,
            Css.color_to_css(st.color)
          )
          out_cmds = svg_primitives_to_cmds(scene.primitives, out_cmds)
        None:
          if bb.w >= 12.0 and bb.h >= 12.0 and not alt.empty?
            out_cmds = out_cmds.append(
              FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: "#f1f5f9", radius: 4.0)
            ).append(
              StrokeRect(
                x: bb.x,
                y: bb.y,
                w: bb.w,
                h: bb.h,
                color: "#cbd5e1",
                line_width: 1.0,
                radius: 4.0
              )
            ).append(
              DrawText(
                x: bb.x + 6.0,
                y: bb.y + max_f((bb.h - 14.0) / 2.0, 2.0),
                text: "[#{alt}]",
                color: "#64748b",
                font_size: 12.0,
                bold?: false,
                italic?: true,
                monospace?: false,
                underline?: false
              )
            )
          end
      end
      if (node_links.get(lb.node_id) or None) is Some((aid, href))
        out_hits = out_hits.append(
          HitRegion(
            node_id: aid,
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            kind: HitLink(href: href),
            label: alt
          )
        )
      end
    Layout.BoxSvg(node_id: svg_nid):
      if st.bg_color is Some(bg) and bb.w > 0.0 and bb.h > 0.0
        out_cmds = out_cmds.append(
          FillRect(
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            color: Css.color_to_css(bg),
            radius: st.border_radius
          )
        )
      end
      scene = Svg.render_dom_svg(
        doc,
        svg_nid,
        lb.content.x,
        lb.content.y,
        lb.content.w,
        lb.content.h,
        Css.color_to_css(st.color)
      )
      out_cmds = svg_primitives_to_cmds(scene.primitives, out_cmds)
      if (node_links.get(lb.node_id) or None) is Some((aid, href))
        out_hits = out_hits.append(
          HitRegion(
            node_id: aid,
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            kind: HitLink(href: href),
            label: "svg"
          )
        )
      end
    Layout.BoxBlock | Layout.BoxInline | Layout.BoxFlex | Layout.BoxGrid | Layout.BoxTable | Layout
      .BoxTableRow | Layout.BoxTableCell:
      if lb.node_id != 0 and bb.w > 0.0 and bb.h > 0.0
        if st.box_shadow is Some(sh)
          out_cmds = out_cmds.append(
            BoxShadow(
              x: bb.x - sh.spread,
              y: bb.y - sh.spread,
              w: bb.w + sh.spread * 2.0,
              h: bb.h + sh.spread * 2.0,
              radius: st.border_radius,
              dx: sh.offset_x,
              dy: sh.offset_y,
              blur: sh.blur,
              color: Css.color_to_css(sh.color)
            )
          )
        end
        if st.bg_color is Some(bg)
          out_cmds = out_cmds.append(
            FillRect(
              x: bb.x,
              y: bb.y,
              w: bb.w,
              h: bb.h,
              color: Css.color_to_css(bg),
              radius: st.border_radius
            )
          )
        end
        out_cmds = paint_borders(bb, st, out_cmds)
      end
  end
  (out_cmds, out_hits)
end

fn paint_stacking_context(
  doc: Dom.Document,
  styles: Style.StyleTree,
  node_links: List(Option((Int, Text))),
  images: Map(Text, LoadedImage),
  tree: Layout.LayoutTree,
  sc_box_id: Int
) : (List(PaintCmd), List(HitRegion))
  lb = case tree.boxes.get(sc_box_id)
    Some(b): b
    None: return ([], [])
  end
  st = Style.style_of(styles, lb.node_id)
  if st.visibility_hidden? or st.opacity <= 0.0
    return ([], [])
  end

  (self_cmds, self_hits) = emit_box_self(doc, styles, node_links, images, lb)
  opacity_layer? = lb.node_id != 0 and st.opacity > 0.0 and st.opacity < 1.0
  clip? = st.overflow_hidden? and
    lb.node_id != 0 and
    lb.padding_box.w > 0.0 and
    lb.padding_box.h > 0.0

  var neg_scs = []
  var pos_scs = []
  var norm_cmds = []
  var norm_hits = []
  var auto_cmds = []
  var auto_hits = []

  var work = []
  var ci = lb.children.size - 1
  while ci >= 0
    if lb.children.get(ci) is Some(cid)
      work = work.append((cid, false))
    end
    ci -= 1
  end

  while not work.empty?
    (cid, in_pos_auto?) = work.last or (0, false)
    work = work.take(work.size - 1)
    cb = case tree.boxes.get(cid)
      Some(b): b
      None: continue
    end
    cst = Style.style_of(styles, cb.node_id)
    if cst.visibility_hidden? or cst.opacity <= 0.0
      continue
    end
    if cst.position != Css.PosStatic and cst.z_index is Some(z)
      if z < 0
        neg_scs = neg_scs.append((z, cid))
      else
        pos_scs = pos_scs.append((z, cid))
      end
    else if (
      cst.overflow_hidden? and cb.node_id != 0 and cb.padding_box.w > 0.0 and cb.padding_box.h > 0.0
    ) or (cb.node_id != 0 and cst.opacity > 0.0 and cst.opacity < 1.0)
      (sub_c, sub_h) = paint_stacking_context(doc, styles, node_links, images, tree, cid)
      pos_auto? = in_pos_auto? or cst.position != Css.PosStatic
      if pos_auto?
        if not sub_c.empty?
          auto_cmds = auto_cmds.concat(sub_c)
        end
        if not sub_h.empty?
          auto_hits = auto_hits.concat(sub_h)
        end
      else
        if not sub_c.empty?
          norm_cmds = norm_cmds.concat(sub_c)
        end
        if not sub_h.empty?
          norm_hits = norm_hits.concat(sub_h)
        end
      end
    else
      (c2, h2) = emit_box_self(doc, styles, node_links, images, cb)
      pos_auto? = in_pos_auto? or cst.position != Css.PosStatic
      if pos_auto?
        if not c2.empty?
          auto_cmds = auto_cmds.concat(c2)
        end
        if not h2.empty?
          auto_hits = auto_hits.concat(h2)
        end
      else
        if not c2.empty?
          norm_cmds = norm_cmds.concat(c2)
        end
        if not h2.empty?
          norm_hits = norm_hits.concat(h2)
        end
      end
      var gj = cb.children.size - 1
      while gj >= 0
        if cb.children.get(gj) is Some(gcid)
          work = work.append((gcid, pos_auto?))
        end
        gj -= 1
      end
    end
  end

  var out_cmds = if opacity_layer?
    [PushOpacity(alpha: st.opacity)].concat(self_cmds)
  else
    self_cmds
  end
  var out_hits = self_hits
  if clip?
    pb = lb.padding_box
    inner_r = max_f(st.border_radius - st.border_width.left, 0.0)
    out_cmds = out_cmds.append(PushClip(x: pb.x, y: pb.y, w: pb.w, h: pb.h, radius: inner_r))
  end

  neg_sorted = neg_scs.sort_by(fn(p) p.0 end)
  for (_, child_sc) in neg_sorted
    (nc, nh) = paint_stacking_context(doc, styles, node_links, images, tree, child_sc)
    if not nc.empty?
      out_cmds = out_cmds.concat(nc)
    end
    if not nh.empty?
      out_hits = out_hits.concat(nh)
    end
  end

  if not norm_cmds.empty?
    out_cmds = out_cmds.concat(norm_cmds)
  end
  if not norm_hits.empty?
    out_hits = out_hits.concat(norm_hits)
  end
  if not auto_cmds.empty?
    out_cmds = out_cmds.concat(auto_cmds)
  end
  if not auto_hits.empty?
    out_hits = out_hits.concat(auto_hits)
  end

  pos_sorted = pos_scs.sort_by(fn(p) p.0 end)
  for (_, child_sc) in pos_sorted
    (nc, nh) = paint_stacking_context(doc, styles, node_links, images, tree, child_sc)
    if not nc.empty?
      out_cmds = out_cmds.concat(nc)
    end
    if not nh.empty?
      out_hits = out_hits.concat(nh)
    end
  end

  if clip?
    out_cmds = out_cmds.append(PopClip)
  end
  if opacity_layer?
    out_cmds = out_cmds.append(PopOpacity)
  end

  (out_cmds, out_hits)
end

## Generates a `DisplayList` and hit regions using decoded cached `images` for `<img>` tags.
fn paint_with_images(
  doc: Dom.Document,
  styles: Style.StyleTree,
  layout: Layout.LayoutTree,
  images: Map(Text, LoadedImage)
) : DisplayList
  bg = root_canvas_bg(doc, styles)
  node_links = compute_node_links(doc)
  (cmds, hits) = paint_stacking_context(doc, styles, node_links, images, layout, layout.root)
  DisplayList(
    width: layout.viewport_w,
    height: layout.content_height,
    bg_color: bg,
    commands: cmds,
    hit_regions: hits
  )
end

## Generates a `DisplayList` and clickable `HitRegion` list from `doc`, `styles`, and `layout`.
fn paint(doc: Dom.Document, styles: Style.StyleTree, layout: Layout.LayoutTree) : DisplayList
  paint_with_images(doc, styles, layout, {})
end

## Returns the top-most interactive `HitRegion` at `(x, y)` in CSS document coordinates.
fn hit_test(dl: DisplayList, x: Float, y: Float) : Option(HitRegion)
  var idx = dl.hit_regions.size - 1
  while idx >= 0
    hr = case dl.hit_regions.get(idx)
      Some(h): h
      None: break
    end
    if x >= hr.x and x <= hr.x + hr.w and y >= hr.y and y <= hr.y + hr.h
      return Some(hr)
    end
    idx -= 1
  end
  None
end

fn escape_xml(s: Text) : Text
  s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace(
    "'",
    "&#39;"
  )
end

fn paint_cmd_sig(cmd: PaintCmd) : Text
  case cmd
    FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): "FR:#{x.round}:#{y.round}:#{w.round}:#{h
      .round}:#{c}:#{r.round}"
    StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): "SR:#{x.round}:#{y
      .round}:#{w.round}:#{h.round}:#{c}:#{lw}:#{r.round}"
    DrawText(
      x: x,
      y: y,
      text: t,
      color: c,
      font_size: fs,
      bold?: bo,
      italic?: it,
      monospace?: mo,
      underline?: un
    ): "DT:#{x.round}:#{y.round}:#{t}:#{c}:#{fs}:#{bo}:#{it}:#{mo}:#{un}"
    DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): "DL:#{x1.round}:#{y1.round}:#{x2
      .round}:#{y2.round}:#{c}:#{lw}"
    PushClip(x: x, y: y, w: w, h: h, radius: r): "PC:#{x.round}:#{y.round}:#{w.round}:#{h.round}:#{r
      .round}"
    PopClip: "PX"
    PushOpacity(alpha: a): "PO:#{a}"
    PopOpacity: "PY"
    BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: dx, dy: dy, blur: bl, color: c): "BS:#{x.round}:#{y
      .round}:#{w.round}:#{h.round}:#{r.round}:#{dx}:#{dy}:#{bl}:#{c}"
    FillCircle(cx: cx, cy: cy, r: r, color: c): "FC:#{cx.round}:#{cy.round}:#{r.round}:#{c}"
    StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): "SC:#{cx.round}:#{cy.round}:#{r
      .round}:#{c}:#{lw}"
    DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl): "DP:#{pts
      .size}:#{fc or ""}:#{sc or ""}:#{lw}:#{cl}"
    DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: _, alt: alt): "DI:#{x.round}:#{y
      .round}:#{w.round}:#{h.round}:#{iw}x#{ih}:#{alt}"
  end
end

fn count_cmd_map(cmds: List(PaintCmd)) : Map(Text, Int)
  var m = {}
  for c in cmds
    k = paint_cmd_sig(c)
    m = m.update(k, 0, fn(n) n + 1 end)
  end
  m
end

fn count_rects_and_imgs(cmds: List(PaintCmd)) : (Int, Int)
  var rects = 0
  var imgs = 0
  for c in cmds
    case c
      FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | StrokeRect(
        x: _,
        y: _,
        w: _,
        h: _,
        color: _,
        line_width: _,
        radius: _
      ): rects += 1
      DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _): imgs += 1
      DrawText(
        x: _,
        y: _,
        text: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | PushClip(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _
      ) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        dx: _,
        dy: _,
        blur: _,
        color: _
      ) | FillCircle(cx: _, cy: _, r: _, color: _) | StrokeCircle(
        cx: _,
        cy: _,
        r: _,
        color: _,
        line_width: _
      ) | DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _): Unit
    end
  end
  (rects, imgs)
end

## Computes a structural diff (`added_count`, `removed_count`, changed texts, rect/image deltas) between two `DisplayList`s.
fn diff_display_lists(before: DisplayList, after: DisplayList) : DisplayListDiff
  bm = count_cmd_map(before.commands)
  am = count_cmd_map(after.commands)
  var added = 0
  var removed = 0
  var text_added = []
  var text_removed = []

  var rem_before = bm
  for cmd in after.commands
    k = paint_cmd_sig(cmd)
    cnt = rem_before.get(k) or 0
    if cnt > 0
      rem_before = rem_before.set(k, cnt - 1)
    else
      added += 1
      if cmd is
        DrawText(
          x: _,
          y: _,
          text: t,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        )
        text_added = text_added.append(t)
      end
    end
  end

  var rem_after = am
  for cmd in before.commands
    k = paint_cmd_sig(cmd)
    cnt = rem_after.get(k) or 0
    if cnt > 0
      rem_after = rem_after.set(k, cnt - 1)
    else
      removed += 1
      if cmd is
        DrawText(
          x: _,
          y: _,
          text: t,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        )
        text_removed = text_removed.append(t)
      end
    end
  end

  (r_b, i_b) = count_rects_and_imgs(before.commands)
  (r_a, i_a) = count_rects_and_imgs(after.commands)
  hr_delta = after.hit_regions.size - before.hit_regions.size
  eq? = added == 0 and removed == 0 and before.bg_color == after.bg_color and hr_delta == 0
  summary = if eq?
    "no visual changes (#{after.commands.size} cmds)"
  else
    "+#{added}/-#{removed} cmds (rects #{r_a - r_b}, imgs #{i_a - i_b}, hits #{hr_delta})"
  end
  DisplayListDiff(
    equal?: eq?,
    before_cmd_count: before.commands.size,
    after_cmd_count: after.commands.size,
    added_count: added,
    removed_count: removed,
    text_added: text_added,
    text_removed: text_removed,
    rect_delta: r_a - r_b,
    image_delta: i_a - i_b,
    hit_region_delta: hr_delta,
    summary: summary
  )
end

## Exports `dl` as a standalone SVG document string.
fn to_svg(dl: DisplayList) : Text
  var lines = [
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"#{dl.width.round}\" height=\"#{dl.height
      .round}\" viewBox=\"0 0 #{dl.width.round} #{dl.height.round}\">",
    "  <rect x=\"0\" y=\"0\" width=\"#{dl.width.round}\" height=\"#{dl.height.round}\" fill=\"#{escape_xml(
      dl.bg_color
    )}\"/>"
  ]
  var clip_seq = 0
  var group_depth = 0
  for cmd in dl.commands
    case cmd
      FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): lines = lines.append(
        "  <rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\" fill=\"#{escape_xml(
          c
        )}\"/>"
      )
      StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): lines = lines.append(
        "  <rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\" fill=\"none\" stroke=\"#{escape_xml(
          c
        )}\" stroke-width=\"#{lw}\"/>"
      )
      DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): lines = lines.append(
        "  <line x1=\"#{x1}\" y1=\"#{y1}\" x2=\"#{x2}\" y2=\"#{y2}\" stroke=\"#{escape_xml(c)}\" stroke-width=\"#{lw}\"/>"
      )
      PushClip(x: x, y: y, w: w, h: h, radius: r):
        clip_seq += 1
        group_depth += 1
        cid = "clip-#{clip_seq}"
        lines = lines.append(
          "  <defs><clipPath id=\"#{cid}\"><rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\"/></clipPath></defs>"
        ).append("  <g clip-path=\"url(##{cid})\">")
      PopClip:
        if group_depth > 0
          group_depth -= 1
          lines = lines.append("  </g>")
        end
      PushOpacity(alpha: a):
        group_depth += 1
        lines = lines.append("  <g opacity=\"#{a}\">")
      PopOpacity:
        if group_depth > 0
          group_depth -= 1
          lines = lines.append("  </g>")
        end
      BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: dx, dy: dy, blur: _, color: c): lines = lines
        .append(
          "  <rect x=\"#{x + dx}\" y=\"#{y + dy}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\" fill=\"#{escape_xml(
            c
          )}\"/>"
        )
      FillCircle(cx: cx, cy: cy, r: r, color: c): lines = lines.append(
        "  <circle cx=\"#{cx}\" cy=\"#{cy}\" r=\"#{r}\" fill=\"#{escape_xml(c)}\"/>"
      )
      StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): lines = lines.append(
        "  <circle cx=\"#{cx}\" cy=\"#{cy}\" r=\"#{r}\" fill=\"none\" stroke=\"#{escape_xml(c)}\" stroke-width=\"#{lw}\"/>"
      )
      DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl):
        pts_str = pts.map(fn(p) "#{p.0},#{p.1}" end).join(" ")
        f_attr = case fc
          Some(fcol): escape_xml(fcol)
          None: "none"
        end
        s_attr = case sc
          Some(scol): escape_xml(scol)
          None: "none"
        end
        tag = if cl: "polygon" else: "polyline"
        lines = lines.append(
          "  <#{tag} points=\"#{pts_str}\" fill=\"#{f_attr}\" stroke=\"#{s_attr}\" stroke-width=\"#{lw}\"/>"
        )
      DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: b64, alt: _):
        png_href = case Png.base64_to_bytes(b64)
          Some(rgba): "data:image/png;base64,#{Png.rgba_to_base64(Png.encode_rgba_png(iw, ih, rgba))}"
          None: ""
        end
        if not png_href.empty?
          lines = lines.append(
            "  <image x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" href=\"#{escape_xml(
              png_href
            )}\"/>"
          )
        else
          lines = lines.append(
            "  <rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" fill=\"#f1f5f9\"/>"
          )
        end
      DrawText(
        x: x,
        y: y,
        text: t,
        color: c,
        font_size: fs,
        bold?: b,
        italic?: it,
        monospace?: mono,
        underline?: u
      ):
        ff = if mono: "ui-monospace, monospace" else: "system-ui, -apple-system, sans-serif"
        fw = if b: "bold" else: "normal"
        fst = if it: "italic" else: "normal"
        td = if u: "underline" else: "none"
        baseline_y = y + fs * 0.85
        lines = lines.append(
          "  <text x=\"#{x}\" y=\"#{baseline_y}\" fill=\"#{escape_xml(c)}\" font-family=\"#{ff}\" font-size=\"#{fs}\" font-weight=\"#{fw}\" font-style=\"#{fst}\" text-decoration=\"#{td}\">#{escape_xml(
            t
          )}</text>"
        )
    end
  end
  while group_depth > 0
    group_depth -= 1
    lines = lines.append("  </g>")
  end
  lines = lines.append("</svg>")
  lines.join("\n")
end

fn block_break_tag?(tag: Text) : Bool
  case tag
    "p" | "div" | "h1" | "h2" | "h3" | "h4" | "h5" | "h6" | "li" | "tr" | "section" | "article" | "header" | "footer" | "main" | "nav" | "blockquote" | "pre" | "form" | "table" | "ul" | "ol" | "hr" | "br": true
    _: false
  end
end

fn render_plain_node(doc: Dom.Document, styles: Style.StyleTree, node_id: Int, parts: List(Text)) : List(
  Text
)
  st = Style.style_of(styles, node_id)
  return parts if st.display == Style.DisplayNone or st.visibility_hidden?
  n = case doc.nodes.get(node_id)
    Some(node): node
    None: return parts
  end
  case n.kind
    Dom.NodeComment(text: _): parts
    Dom.NodeText(text: raw):
      txt = if st.white_space_pre?: raw else: raw.words.join(" ")
      if txt.empty?
        parts
      else
        prev = parts.last or ""
        if prev.empty? or prev.ends_with?("\n") or prev.ends_with?(" ")
          parts.append(txt)
        else
          parts.append(" #{txt}")
        end
      end
    Dom.NodeDocument:
      var out = parts
      for cid in n.children
        out = render_plain_node(doc, styles, cid, out)
      end
      out
    Dom.NodeElement(tag: tag, attrs: _):
      return parts if tag == "script" or tag == "style" or tag == "noscript" or tag == "head"
      if tag == "br"
        return parts.append("\n")
      else if tag == "hr"
        return parts.append("\n---\n")
      end
      var out = parts
      is_blk = block_break_tag?(tag) or
        st.display == Style.DisplayBlock or
        st.display == Style.DisplayFlex or
        st.display == Style.DisplayGrid or
        st.display == Style.DisplayInlineGrid or
        st.display == Style.DisplayTable or
        st.display == Style.DisplayTableRow or
        st.display == Style.DisplayListItem
      if is_blk and not out.empty? and not (out.last or "").ends_with?("\n")
        out = out.append("\n")
      end
      if tag == "li"
        out = out.append("- ")
      else if tag == "td" or tag == "th"
        if not (out.last or "").ends_with?("\n")
          out = out.append(" | ")
        end
      end
      for cid in n.children
        out = render_plain_node(doc, styles, cid, out)
      end
      if is_blk and not out.empty? and not (out.last or "").ends_with?("\n")
        out = out.append("\n")
      end
      out
  end
end

## Renders a clean readable plain-text view of `doc`, respecting `display: none`.
fn to_plain_text(doc: Dom.Document, styles: Style.StyleTree) : Text
  raw = render_plain_node(doc, styles, doc.root, []).join("")
  var clean_lines = []
  var prev_blank = false
  for ln in raw.lines
    t = ln.trim_end
    if t.trim.empty?
      if not prev_blank and not clean_lines.empty?
        clean_lines = clean_lines.append("")
      end
      prev_blank = true
    else
      clean_lines = clean_lines.append(t)
      prev_blank = false
    end
  end
  clean_lines.join("\n").trim
end

test "paint emits display list, clickable link hit regions, SVG, and plain text"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, h1_id) = Dom.add_element(d2, body_id, "h1", [])
  (d4, _) = Dom.add_text(d3, h1_id, "Welcome")
  (d5, a_id) = Dom.add_element(d4, body_id, "a", [("href", "/next")])
  (d6, _) = Dom.add_text(d5, a_id, "Continue")
  (d7, hid_id) = Dom.add_element(d6, body_id, "div", [("style", "display: none")])
  (d8, _) = Dom.add_text(d7, hid_id, "Secret")

  st = Style.compute_styles(d8, [])
  tree = Layout.compute_layout(d8, st, 800.0, 600.0)
  dl = paint(d8, st, tree)
  assert dl.commands.size >= 2
  hr = dl.hit_regions.first or stop "hit region"
  assert hr.kind == HitLink(href: "/next")
  assert hit_test(dl, hr.x + 2.0, hr.y + 2.0) == Some(hr)
  svg = to_svg(dl)
  assert svg.starts_with?("<svg ") and svg.contains?("Welcome")
  plain = to_plain_text(d8, st)
  assert plain.contains?("Welcome") and
    plain.contains?("Continue") and
    not plain.contains?("Secret")
end

test "z-index stacking order governs both PaintCmd draw order and HitRegion hit testing"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, high_id) = Dom.add_element(d2, body_id, "div", [("id", "high")])
  (d4, a_high) = Dom.add_element(d3, high_id, "a", [("href", "/high")])
  (d5, _) = Dom.add_text(d4, a_high, "TopLayer")
  (d6, low_id) = Dom.add_element(d5, body_id, "div", [("id", "low")])
  (d7, a_low) = Dom.add_element(d6, low_id, "a", [("href", "/low")])
  (d8, _) = Dom.add_text(d7, a_low, "BackLayer")
  (d9, neg_id) = Dom.add_element(d8, body_id, "div", [("id", "neg")])
  (d10, _) = Dom.add_text(d9, neg_id, "Behind")

  sheet = Css.parse_stylesheet(
    """
    body { margin: 0; }
    #high { position: fixed; top: 10px; left: 10px; width: 120px; height: 40px; background: #1f3a33; z-index: 50; }
    #low { position: fixed; top: 10px; left: 10px; width: 120px; height: 40px; background: #b85c2b; z-index: 10; }
    #neg { position: fixed; top: 10px; left: 10px; width: 120px; height: 40px; background: #e2ddd2; z-index: -1; }
    """
  )
  st = Style.compute_styles(d10, [sheet])
  tree = Layout.compute_layout(d10, st, 800.0, 600.0)
  dl = paint(d10, st, tree)

  # Hit testing at (20, 20) must hit /high (z-index 50) even though #low (z-index 10) came later in DOM!
  assert hit_test(dl, 20.0, 20.0).map(fn(h) h.kind end) == Some(HitLink(href: "/high"))

  # Paint commands must draw #e2ddd2 (z:-1) before #b85c2b (z:10) before #1f3a33 (z:50)
  rect_colors = dl.commands.filter_map(fn(cmd)
    case cmd
      FillRect(x: _, y: _, w: _, h: _, color: c, radius: _): Some(c)
      StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | DrawText(
        x: _,
        y: _,
        text: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | PushClip(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _
      ) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        dx: _,
        dy: _,
        blur: _,
        color: _
      ) | FillCircle(cx: _, cy: _, r: _, color: _) | StrokeCircle(
        cx: _,
        cy: _,
        r: _,
        color: _,
        line_width: _
      ) | DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _) | DrawImage(
        x: _,
        y: _,
        w: _,
        h: _,
        img_w: _,
        img_h: _,
        rgba_b64: _,
        alt: _
      ): None
    end
  end)
  assert rect_colors == ["#e2ddd2", "#b85c2b", "#1f3a33"]
end

test "paint emits inline chrome, real PushOpacity/PopOpacity layers, DisplayList diff, and JPEG data URI"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, code_id) = Dom.add_element(d2, body_id, "code", [])
  (d4, _) = Dom.add_text(d3, code_id, "mo test")
  (d5, fade_id) = Dom.add_element(d4, body_id, "div", [("id", "fade")])
  (d6, _) = Dom.add_text(d5, fade_id, "Translucent")
  jpg_bytes = Bytes.from_hex(
    "ffd8ffe000104a46494600010100000000000000ffdb0043000201010101010201010102020202020403020202020504040304060506060605060606070908060709070606080b08090a0a0a0a0a06080b0c0b0a0c090a0a0affdb004301020202020202050303050a0706070a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0affc00011080008000803011100021101031101ffc40014000100000000000000000000000000000007ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000809ffc40014110100000000000000000000000000000000ffda000c03010002110311003f000f1dd481ffd9"
  ) or
    stop "jpg hex"
  jpg_uri = "data:image/jpeg;base64,#{Png.rgba_to_base64(jpg_bytes)}"
  (d7, img_id) = Dom.add_element(d6, body_id, "img", [("src", jpg_uri), ("alt", "JPG")])
  _ = img_id

  s1 = Css.parse_stylesheet("#fade { opacity: 0.4; background-color: #0284c7; color: #fff; }")
  st1 = Style.compute_styles(d7, [s1])
  t1 = Layout.compute_layout(d7, st1, 600.0, 400.0)
  dl1 = paint(d7, st1, t1)

  # Inline <code> has #f3f4f6 FillRect pill before DrawText
  assert dl1.commands.any?(fn(c)
    c is FillRect(x: _, y: _, w: _, h: _, color: "#f3f4f6", radius: _)
  end)
  # Opacity emits PushOpacity(0.4) and PopOpacity + SVG <g opacity="0.4">
  assert dl1.commands.contains?(PushOpacity(alpha: 0.4))
  assert dl1.commands.contains?(PopOpacity)
  # Inline JPEG data URI decodes as DrawImage
  assert dl1.commands.any?(fn(c)
    c is DrawImage(x: _, y: _, w: _, h: _, img_w: 8, img_h: 8, rgba_b64: _, alt: "JPG")
  end)
  svg = to_svg(dl1)
  assert svg.contains?("<g opacity=\"0.4\">") and svg.contains?("data:image/png;base64,")

  # diff_display_lists reports equal for identical, and delta when modified
  d_eq = diff_display_lists(dl1, dl1)
  assert d_eq.equal? and d_eq.added_count == 0 and d_eq.removed_count == 0

  (d8, p2_id) = Dom.add_element(d7, body_id, "p", [])
  (d9, _) = Dom.add_text(d8, p2_id, "Added Line")
  st2 = Style.compute_styles(d9, [s1])
  t2 = Layout.compute_layout(d9, st2, 600.0, 400.0)
  dl2 = paint(d9, st2, t2)
  d_ch = diff_display_lists(dl1, dl2)
  assert not d_ch.equal? and d_ch.added_count > 0 and d_ch.text_added.contains?("Added Line")
end
