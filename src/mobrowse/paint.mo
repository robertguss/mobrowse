## Display list generator, interactive hit-testing, SVG exporter, and plain-text renderer.
module Mobrowse.Paint
expose PaintCmd(..),
HitKind(..),
HitRegion(..),
ScrollRegion(..),
LoadedImage(..),
DisplayList(..),
DisplayListDiff(..),
paint,
paint_with_images,
paint_with_state,
paint_with_interactive,
paint_with_scroll,
translate_paint_cmd,
translate_hit_region,
hit_test,
diff_display_lists,
to_svg,
to_plain_text,
to_plain_text_with_details
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Gif
use Mobrowse.Jpeg
use Mobrowse.Layout
use Mobrowse.Png
use Mobrowse.Style
use Mobrowse.Svg
use Mobrowse.Webp

## Decoded raster or vector image cached per-tab to avoid re-decoding on viewport resize.
enum LoadedImage
  ImgRaster(width: Int, height: Int, rgba_b64: Text)
  ImgSvg(xml: Text)
end

## Low-level 2D drawing instruction emitted by the MoBrowse layout engine.
enum PaintCmd
  FillRect(x: Float, y: Float, w: Float, h: Float, color: Text, radius: Float)
  FillLinearGradient(
    x: Float,
    y: Float,
    w: Float,
    h: Float,
    radius: Float,
    angle_deg: Float,
    stops: List((Float, Text))
  )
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
  DrawTextFont(
    x: Float,
    y: Float,
    text: Text,
    font_family: Text,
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
  HitButton(name: Text, value: Text)
  HitSubmit(form_node_id: Int, name: Text, value: Text)
  HitToggleDetails(details_node_id: Int, open?: Bool)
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

## Scrollable `overflow: auto` / `overflow: scroll` container viewport and content bounds.
struct ScrollRegion
  node_id: Int
  x: Float
  y: Float
  w: Float
  h: Float
  content_w: Float
  content_h: Float
end

## Complete rendered page frame sent to CLI, tests, SVG export, or the Canvas Viewer.
struct DisplayList
  width: Float
  height: Float
  bg_color: Text
  commands: List(PaintCmd)
  hit_regions: List(HitRegion)
  scroll_regions: List(ScrollRegion)
  has_sticky?: Bool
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

fn paint_borders(
  bb: Layout.Rect,
  bw: Style.Edges,
  brd_c: Css.Color,
  brd_r: Float,
  cmds: List(PaintCmd)
) : List(PaintCmd)
  return cmds if bw.top <= 0.0 and bw.right <= 0.0 and bw.bottom <= 0.0 and bw.left <= 0.0
  col = Css.color_to_css(brd_c)
  if bw.top == bw.right and bw.right == bw.bottom and bw.bottom == bw.left and bw.top > 0.0
    return cmds.append(
      StrokeRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: col, line_width: bw.top, radius: brd_r)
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
  else if low.starts_with?("data:image/gif")
    if Gif.decode_data_uri_gif(src, 131072, 160) is Ok(dec)
      return Some(ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/webp")
    if Webp.decode_data_uri_webp(src, 131072, 160) is Ok(dec)
      return Some(ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if low.starts_with?("data:image/svg+xml")
    if Svg.decode_data_uri_svg(src) is Some(xml)
      return Some(ImgSvg(xml: xml))
    end
  end
  None
end

fn grad_to_cmd(bb: Layout.Rect, radius: Float, grad: Css.LinearGradient) : PaintCmd
  stops = grad.stops.map(fn(s) (s.pos, Css.color_to_css(s.color)) end)
  FillLinearGradient(
    x: bb.x,
    y: bb.y,
    w: bb.w,
    h: bb.h,
    radius: radius,
    angle_deg: grad.angle_deg,
    stops: stops
  )
end

fn unpack_paint_style(st: Style.ComputedStyle) : (
  (Style.Display, Css.Color, Option(Css.Color), Option(Css.LinearGradient), Option(Text)),
  (Css.Color, Style.Edges, Float, Option(Css.BoxShadow)),
  (Float, Bool, Bool, Bool, Bool, Bool, Text)
)
  case st
    Style.ComputedStyle(
      display: d,
      color: col,
      bg_color: bg_c,
      bg_gradient: bg_g,
      bg_image_url: bg_u,
      border_color: brd_c,
      border_width: brd_w,
      border_radius: brd_r,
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
      font_size: fs,
      line_height: _,
      bold?: bo,
      italic?: it,
      underline?: un,
      monospace?: mo,
      font_family: ff,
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
      box_shadow: sh,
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
      opacity: _,
      white_space_pre?: _,
      white_space_nowrap?: _,
      text_transform: _,
      text_overflow_ellipsis?: _,
      float_mode: _,
      clear_mode: _,
      before_content: _,
      after_content: _,
      visibility_hidden?: vh,
      custom_props: _
    ): ((d, col, bg_c, bg_g, bg_u), (brd_c, brd_w, brd_r, sh), (fs, bo, it, un, mo, vh, ff))
  end
end

fn make_text_cmd(
  x: Float,
  y: Float,
  text: Text,
  color: Text,
  font_size: Float,
  bold?: Bool,
  italic?: Bool,
  monospace?: Bool,
  underline?: Bool,
  font_family: Text
) : PaintCmd
  if font_family.empty?
    DrawText(
      x: x,
      y: y,
      text: text,
      color: color,
      font_size: font_size,
      bold?: bold?,
      italic?: italic?,
      monospace?: monospace?,
      underline?: underline?
    )
  else
    DrawTextFont(
      x: x,
      y: y,
      text: text,
      font_family: font_family,
      color: color,
      font_size: font_size,
      bold?: bold?,
      italic?: italic?,
      monospace?: monospace?,
      underline?: underline?
    )
  end
end

fn clickable_ancestor_of(doc: Dom.Document, node_id: Int, clickable_nodes: Set(Int)) : Option(Int)
  return None if clickable_nodes.empty?
  var cur = Some(node_id)
  var guard = 0
  while cur is Some(cid) and guard <= 16
    if clickable_nodes.has?(cid)
      return Some(cid)
    end
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    guard += 1
  end
  None
end

fn emit_box_self(
  doc: Dom.Document,
  _styles: Style.StyleTree,
  node_links: List(Option((Int, Text))),
  images: Map(Text, LoadedImage),
  open_details: Set(Int),
  clickable_nodes: Set(Int),
  lb: Layout.LayoutBox,
  st_vis_hid?: Bool,
  st_op: Float,
  st_raw: Style.ComputedStyle
) : (List(PaintCmd), List(HitRegion))
  if st_vis_hid? or st_op <= 0.0
    return ([], [])
  end
  (u_a, u_b, u_c) = unpack_paint_style(st_raw)
  disp = u_a.0
  col_v = u_a.1
  bg_c = u_a.2
  bg_g = u_a.3
  bg_u = u_a.4
  brd_c = u_b.0
  brd_w = u_b.1
  brd_r = u_b.2
  shadow = u_b.3
  fs = u_c.0
  bold? = u_c.1
  italic? = u_c.2
  under? = u_c.3
  mono? = u_c.4
  font_fam = u_c.6

  var out_cmds = []
  var out_hits = []
  bb = lb.border_box

  case lb.kind
    Layout.BoxText(text: txt):
      has_inline_chrome? = (disp == Style.DisplayInline or disp == Style.DisplayInlineBlock) and (
        bg_c is Some(_) or
          brd_w.top > 0.0 or
          brd_w.right > 0.0 or
          brd_w.bottom > 0.0 or
          brd_w.left > 0.0
      )
      if has_inline_chrome? and bb.w > 0.0 and bb.h > 0.0
        if bg_c is Some(bg)
          out_cmds = out_cmds.append(
            FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: Css.color_to_css(bg), radius: brd_r)
          )
        end
        if bg_g is Some(grad)
          out_cmds = out_cmds.append(grad_to_cmd(bb, brd_r, grad))
        end
        if bg_u is Some(bg_url)
          case resolve_inline_image(bg_url.trim, images)
            Some(ImgRaster(width: iw, height: ih, rgba_b64: b64)): out_cmds = out_cmds.append(
              DrawImage(
                x: bb.x,
                y: bb.y,
                w: bb.w,
                h: bb.h,
                img_w: iw,
                img_h: ih,
                rgba_b64: b64,
                alt: ""
              )
            )
            Some(ImgSvg(xml: xml)):
              scene = Svg.render_svg_text(xml, bb.x, bb.y, bb.w, bb.h, Css.color_to_css(col_v))
              out_cmds = svg_primitives_to_cmds(scene.primitives, out_cmds)
            None: Unit
          end
        end
        var summary_hit? = false
        if Dom.tag_of(doc, lb.node_id) == Some("summary")
          if doc.nodes.get(lb.node_id) is Some(sn)
            if sn.parent is Some(det_id) and Dom.tag_of(doc, det_id) == Some("details")
              out_hits = out_hits.append(
                HitRegion(
                  node_id: lb.node_id,
                  x: bb.x,
                  y: bb.y,
                  w: max_f(bb.w, 24.0),
                  h: max_f(bb.h, 18.0),
                  kind: HitToggleDetails(details_node_id: det_id, open?: open_details.has?(det_id)),
                  label: Dom.inner_text(doc, lb.node_id).trim
                )
              )
              summary_hit? = true
            end
          end
        end
        if not summary_hit? and
          (node_links.get(lb.node_id) or None) is None and (
            clickable_nodes.has?(lb.node_id) or Dom.has_attr?(doc, lb.node_id, "onclick")
          )
          out_hits = out_hits.append(
            HitRegion(
              node_id: lb.node_id,
              x: bb.x,
              y: bb.y,
              w: bb.w,
              h: bb.h,
              kind: HitButton(name: Dom.id_attr(doc, lb.node_id) or "", value: ""),
              label: Dom.inner_text(doc, lb.node_id).trim
            )
          )
        end
        out_cmds = paint_borders(bb, brd_w, brd_c, brd_r, out_cmds)
      end
      if not txt.trim.empty?
        col = Css.color_to_css(col_v)
        out_cmds = out_cmds.append(
          make_text_cmd(
            lb.content.x,
            lb.content.y,
            txt,
            col,
            fs,
            bold?,
            italic?,
            mono?,
            under?,
            font_fam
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
        else if clickable_ancestor_of(doc, lb.node_id, clickable_nodes) is Some(click_nid)
          hx = if has_inline_chrome?: bb.x else: lb.content.x
          hy = if has_inline_chrome?: bb.y else: lb.content.y
          hw = if has_inline_chrome?: bb.w else: lb.content.w
          hh = if has_inline_chrome?: bb.h else: lb.content.h
          out_hits = out_hits.append(
            HitRegion(
              node_id: click_nid,
              x: hx,
              y: hy,
              w: max_f(hw, 8.0),
              h: max_f(hh, 14.0),
              kind: HitButton(name: Dom.id_attr(doc, click_nid) or "", value: ""),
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
        color: Css.color_to_css(col_v),
        font_size: fs,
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
        color: Css.color_to_css(brd_c),
        line_width: max_f(brd_w.top, 1.0)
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
        r = max_f(brd_r, 4.0)
        bg = case bg_c
          Some(c): Css.color_to_css(c)
          None: "#ffffff"
        end
        out_cmds = out_cmds.append(
          FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: bg, radius: r)
        ).append(
          StrokeRect(
            x: bb.x,
            y: bb.y,
            w: bb.w,
            h: bb.h,
            color: "#94a3b8",
            line_width: 1.0,
            radius: r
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
        txt_col = if value.empty?: "#94a3b8" else: Css.color_to_css(col_v)
        clip_w = if itype == "select"
          max_f(bb.w - fs - 8.0, 1.0)
        else
          max_f(bb.w - 2.0, 1.0)
        end
        if not shown_text.empty?
          out_cmds = out_cmds.append(
            PushClip(x: bb.x + 1.0, y: bb.y + 1.0, w: clip_w, h: max_f(bb.h - 2.0, 1.0), radius: r)
          )
          if itype == "textarea"
            lines = shown_text.replace("\r\n", "\n").split("\n")
            line_h = fs * 1.35
            var line_idx = 0
            for ln in lines
              if not ln.empty?
                out_cmds = out_cmds.append(
                  DrawText(
                    x: lb.content.x + 6.0,
                    y: lb.content.y + 6.0 + line_idx.to_float * line_h,
                    text: ln,
                    color: txt_col,
                    font_size: fs,
                    bold?: false,
                    italic?: false,
                    monospace?: mono?,
                    underline?: false
                  )
                )
              end
              line_idx += 1
            end
          else
            out_cmds = out_cmds.append(
              DrawText(
                x: lb.content.x + 6.0,
                y: lb.content.y + 6.0,
                text: shown_text,
                color: txt_col,
                font_size: fs,
                bold?: false,
                italic?: false,
                monospace?: mono?,
                underline?: false
              )
            )
          end
          out_cmds = out_cmds.append(PopClip)
        end
        if itype == "select"
          arrow_col = if value.empty?: "#64748b" else: txt_col
          out_cmds = out_cmds.append(
            PushClip(
              x: bb.x + 1.0,
              y: bb.y + 1.0,
              w: max_f(bb.w - 2.0, 1.0),
              h: max_f(bb.h - 2.0, 1.0),
              radius: r
            )
          ).append(
            DrawText(
              x: max_f(bb.x + bb.w - fs - 2.0, lb.content.x + 6.0),
              y: lb.content.y + 6.0,
              text: "▾",
              color: arrow_col,
              font_size: fs,
              bold?: false,
              italic?: false,
              monospace?: false,
              underline?: false
            )
          ).append(PopClip)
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
      bg = case bg_c
        Some(c): Css.color_to_css(c)
        None: "#e2e8f0"
      end
      txt_col = if bg_c is Some(_): Css.color_to_css(col_v) else: "#0f172a"
      out_cmds = out_cmds.append(
        FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: bg, radius: max_f(brd_r, 5.0))
      )
      if bg_g is Some(grad) and bb.w > 0.0 and bb.h > 0.0
        out_cmds = out_cmds.append(grad_to_cmd(bb, max_f(brd_r, 5.0), grad))
      end
      out_cmds = out_cmds.append(
        StrokeRect(
          x: bb.x,
          y: bb.y,
          w: bb.w,
          h: bb.h,
          color: "#94a3b8",
          line_width: 1.0,
          radius: max_f(brd_r, 5.0)
        )
      ).append(
        DrawText(
          x: lb.content.x + 10.0,
          y: lb.content.y + 6.0,
          text: label,
          color: txt_col,
          font_size: fs,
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
          else
            out_hits = out_hits.append(
              HitRegion(
                node_id: lb.node_id,
                x: bb.x,
                y: bb.y,
                w: bb.w,
                h: bb.h,
                kind: HitButton(name: name, value: value),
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
            Css.color_to_css(col_v)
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
      if bg_c is Some(bg) and bb.w > 0.0 and bb.h > 0.0
        out_cmds = out_cmds.append(
          FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: Css.color_to_css(bg), radius: brd_r)
        )
      end
      scene = Svg.render_dom_svg(
        doc,
        svg_nid,
        lb.content.x,
        lb.content.y,
        lb.content.w,
        lb.content.h,
        Css.color_to_css(col_v)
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
        if shadow is Some(sh)
          out_cmds = out_cmds.append(
            BoxShadow(
              x: bb.x - sh.spread,
              y: bb.y - sh.spread,
              w: bb.w + sh.spread * 2.0,
              h: bb.h + sh.spread * 2.0,
              radius: brd_r,
              dx: sh.offset_x,
              dy: sh.offset_y,
              blur: sh.blur,
              color: Css.color_to_css(sh.color)
            )
          )
        end
        if bg_c is Some(bg)
          out_cmds = out_cmds.append(
            FillRect(x: bb.x, y: bb.y, w: bb.w, h: bb.h, color: Css.color_to_css(bg), radius: brd_r)
          )
        end
        if bg_g is Some(grad)
          out_cmds = out_cmds.append(grad_to_cmd(bb, brd_r, grad))
        end
        if bg_u is Some(bg_url)
          case resolve_inline_image(bg_url.trim, images)
            Some(ImgRaster(width: iw, height: ih, rgba_b64: b64)): out_cmds = out_cmds.append(
              DrawImage(
                x: bb.x,
                y: bb.y,
                w: bb.w,
                h: bb.h,
                img_w: iw,
                img_h: ih,
                rgba_b64: b64,
                alt: ""
              )
            )
            Some(ImgSvg(xml: xml)):
              scene = Svg.render_svg_text(xml, bb.x, bb.y, bb.w, bb.h, Css.color_to_css(col_v))
              out_cmds = svg_primitives_to_cmds(scene.primitives, out_cmds)
            None: Unit
          end
        end
        var summary_hit? = false
        if Dom.tag_of(doc, lb.node_id) == Some("summary")
          if doc.nodes.get(lb.node_id) is Some(sn)
            if sn.parent is Some(det_id) and Dom.tag_of(doc, det_id) == Some("details")
              out_hits = out_hits.append(
                HitRegion(
                  node_id: lb.node_id,
                  x: bb.x,
                  y: bb.y,
                  w: max_f(bb.w, 24.0),
                  h: max_f(bb.h, 18.0),
                  kind: HitToggleDetails(details_node_id: det_id, open?: open_details.has?(det_id)),
                  label: Dom.inner_text(doc, lb.node_id).trim
                )
              )
              summary_hit? = true
            end
          end
        end
        if not summary_hit? and
          (node_links.get(lb.node_id) or None) is None and (
            clickable_nodes.has?(lb.node_id) or Dom.has_attr?(doc, lb.node_id, "onclick")
          )
          out_hits = out_hits.append(
            HitRegion(
              node_id: lb.node_id,
              x: bb.x,
              y: bb.y,
              w: bb.w,
              h: bb.h,
              kind: HitButton(name: Dom.id_attr(doc, lb.node_id) or "", value: ""),
              label: Dom.inner_text(doc, lb.node_id).trim
            )
          )
        end
        out_cmds = paint_borders(bb, brd_w, brd_c, brd_r, out_cmds)
      end
  end
  (out_cmds, out_hits)
end

fn unpack_sc_flags(st: Style.ComputedStyle) : (
  (Bool, Float, Css.Position, Option(Int)),
  (Bool, Bool, Float, Float)
)
  case st
    Style.ComputedStyle(
      display: _,
      color: _,
      bg_color: _,
      bg_gradient: _,
      bg_image_url: _,
      border_color: _,
      border_width: bw,
      border_radius: br,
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
      overflow_hidden?: ovh?,
      overflow_scroll?: ovs?,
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
      position: pos,
      top: _,
      right: _,
      bottom: _,
      left: _,
      z_index: zi,
      opacity: op,
      white_space_pre?: _,
      white_space_nowrap?: _,
      text_transform: _,
      text_overflow_ellipsis?: _,
      float_mode: _,
      clear_mode: _,
      before_content: _,
      after_content: _,
      visibility_hidden?: vh?,
      custom_props: _
    ): ((vh?, op, pos, zi), (ovh?, ovs?, br, bw.left))
  end
end

fn clamp_f(v: Float, lo: Float, hi: Float) : Float
  min_f(max_f(v, lo), hi)
end

## Shifts a `PaintCmd`'s screen coordinates by `(dx, dy)`.
fn translate_paint_cmd(cmd: PaintCmd, dx: Float, dy: Float) : PaintCmd
  case cmd
    FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): FillRect(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      color: c,
      radius: r
    )
    FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: a, stops: s): FillLinearGradient(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      radius: r,
      angle_deg: a,
      stops: s
    )
    StrokeRect(x: x, y: y, w: w, h: h, color: c, line_width: lw, radius: r): StrokeRect(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      color: c,
      line_width: lw,
      radius: r
    )
    DrawText(
      x: x,
      y: y,
      text: t,
      color: c,
      font_size: fs,
      bold?: b,
      italic?: it,
      monospace?: mo,
      underline?: ul
    ): DrawText(
      x: x + dx,
      y: y + dy,
      text: t,
      color: c,
      font_size: fs,
      bold?: b,
      italic?: it,
      monospace?: mo,
      underline?: ul
    )
    DrawTextFont(
      x: x,
      y: y,
      text: t,
      font_family: ff,
      color: c,
      font_size: fs,
      bold?: b,
      italic?: it,
      monospace?: mo,
      underline?: ul
    ): DrawTextFont(
      x: x + dx,
      y: y + dy,
      text: t,
      font_family: ff,
      color: c,
      font_size: fs,
      bold?: b,
      italic?: it,
      monospace?: mo,
      underline?: ul
    )
    DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): DrawLine(
      x1: x1 + dx,
      y1: y1 + dy,
      x2: x2 + dx,
      y2: y2 + dy,
      color: c,
      line_width: lw
    )
    PushClip(x: x, y: y, w: w, h: h, radius: r): PushClip(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      radius: r
    )
    PopClip: PopClip
    PushOpacity(alpha: a): PushOpacity(alpha: a)
    PopOpacity: PopOpacity
    BoxShadow(x: x, y: y, w: w, h: h, radius: r, dx: sdx, dy: sdy, blur: bl, color: c): BoxShadow(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      radius: r,
      dx: sdx,
      dy: sdy,
      blur: bl,
      color: c
    )
    FillCircle(cx: cx, cy: cy, r: r, color: c): FillCircle(cx: cx + dx, cy: cy + dy, r: r, color: c)
    StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): StrokeCircle(
      cx: cx + dx,
      cy: cy + dy,
      r: r,
      color: c,
      line_width: lw
    )
    DrawPolyline(points: pts, fill_color: fc, stroke_color: sc, line_width: lw, closed?: cl): DrawPolyline(
      points: pts.map(fn(p) (p.0 + dx, p.1 + dy) end),
      fill_color: fc,
      stroke_color: sc,
      line_width: lw,
      closed?: cl
    )
    DrawImage(x: x, y: y, w: w, h: h, img_w: iw, img_h: ih, rgba_b64: b64, alt: alt): DrawImage(
      x: x + dx,
      y: y + dy,
      w: w,
      h: h,
      img_w: iw,
      img_h: ih,
      rgba_b64: b64,
      alt: alt
    )
  end
end

## Shifts a `HitRegion`'s bounding rectangle by `(dx, dy)`.
fn translate_hit_region(hr: HitRegion, dx: Float, dy: Float) : HitRegion
  var out = hr
  out.x = hr.x + dx
  out.y = hr.y + dy
  out
end

fn translate_cmds_hits(cmds: List(PaintCmd), hits: List(HitRegion), dx: Float, dy: Float) : (
  List(PaintCmd),
  List(HitRegion)
)
  return (cmds, hits) if dx == 0.0 and dy == 0.0
  (
    cmds.map(fn(c) translate_paint_cmd(c, dx, dy) end),
    hits.map(fn(h) translate_hit_region(h, dx, dy) end)
  )
end

fn translate_scroll_regions(regs: List(ScrollRegion), dx: Float, dy: Float) : List(ScrollRegion)
  return regs if dx == 0.0 and dy == 0.0
  regs.map(fn(sr)
    var out = sr
    out.x = sr.x + dx
    out.y = sr.y + dy
    out
  end)
end

fn measure_descendant_content_size(tree: Layout.LayoutTree, parent_lb: Layout.LayoutBox) : (
  Float,
  Float
)
  pb = parent_lb.padding_box
  var max_cw = pb.w
  var max_ch = pb.h
  var work = parent_lb.children
  while not work.empty?
    cid = work.last or 0
    work = work.take(work.size - 1)
    if tree.boxes.get(cid) is Some(cb)
      cw = cb.border_box.x + cb.border_box.w - pb.x
      ch = cb.border_box.y + cb.border_box.h - pb.y
      if cw > max_cw
        max_cw = cw
      end
      if ch > max_ch
        max_ch = ch
      end
      for gcid in cb.children
        work = work.append(gcid)
      end
    end
  end
  (max_cw, max_ch)
end

fn paint_scrollbar_cmds(pb: Layout.Rect, content_w: Float, content_h: Float, sx: Float, sy: Float) : List(
  PaintCmd
)
  var out = []
  if content_h > pb.h + 0.5 and pb.h > 8.0 and pb.w > 8.0
    max_sy = max_f(content_h - pb.h, 1.0)
    thumb_h = clamp_f((pb.h / content_h) * pb.h, 18.0, max_f(pb.h - 4.0, 18.0))
    track_h = max_f(pb.h - thumb_h - 4.0, 0.0)
    thumb_y = pb.y + 2.0 + (sy / max_sy) * track_h
    out = out.append(
      FillRect(
        x: pb.x + pb.w - 6.0,
        y: thumb_y,
        w: 4.0,
        h: thumb_h,
        color: "rgba(100, 116, 139, 0.45)",
        radius: 2.0
      )
    )
  end
  if content_w > pb.w + 0.5 and pb.w > 8.0 and pb.h > 8.0
    max_sx = max_f(content_w - pb.w, 1.0)
    thumb_w = clamp_f((pb.w / content_w) * pb.w, 18.0, max_f(pb.w - 4.0, 18.0))
    track_w = max_f(pb.w - thumb_w - 4.0, 0.0)
    thumb_x = pb.x + 2.0 + (sx / max_sx) * track_w
    out = out.append(
      FillRect(
        x: thumb_x,
        y: pb.y + pb.h - 6.0,
        w: thumb_w,
        h: 4.0,
        color: "rgba(100, 116, 139, 0.45)",
        radius: 2.0
      )
    )
  end
  out
end

fn resolve_sticky_shift(
  st: Style.ComputedStyle,
  lb: Layout.LayoutBox,
  cb_bottom: Float,
  scroll_y: Float
) : Float
  top_px = case st.top
    Some(Css.LenPx(v)): v
    Some(Css.LenEm(v)): v * st.font_size
    Some(Css.LenRem(v)): v * 16.0
    Some(Css.LenPercent(_)) | Some(Css.LenAuto) | Some(Css.LenCalc(_)) | None: return 0.0
  end
  orig_y = lb.border_box.y
  desired_y = scroll_y + top_px
  return 0.0 if desired_y <= orig_y
  max_y = max_f(cb_bottom - lb.border_box.h, orig_y)
  clamped_y = min_f(desired_y, max_y)
  clamped_y - orig_y
end

fn paint_stacking_context(
  doc: Dom.Document,
  styles: Style.StyleTree,
  node_links: List(Option((Int, Text))),
  images: Map(Text, LoadedImage),
  open_details: Set(Int),
  clickable_nodes: Set(Int),
  tree: Layout.LayoutTree,
  sc_box_id: Int,
  container_scrolls: Map(Int, (Float, Float)),
  viewport_scroll_y: Float,
  cb_bounds: (Float, Float)
) : (List(PaintCmd), List(HitRegion), List(ScrollRegion))
  lb = case tree.boxes.get(sc_box_id)
    Some(b): b
    None: return ([], [], [])
  end
  st = Style.style_of(styles, lb.node_id)
  (sc_f, sc_box) = unpack_sc_flags(st)
  (st_vh?, st_op, st_pos, _) = sc_f
  (st_ovh?, st_ovs?, st_br, st_bw_left) = sc_box
  if st_vh? or st_op <= 0.0
    return ([], [], [])
  end

  (self_cmds, self_hits) = emit_box_self(
    doc,
    styles,
    node_links,
    images,
    open_details,
    clickable_nodes,
    lb,
    st_vh?,
    st_op,
    st
  )
  opacity_layer? = lb.node_id != 0 and st_op > 0.0 and st_op < 1.0
  clip? = st_ovh? and lb.node_id != 0 and lb.padding_box.w > 0.0 and lb.padding_box.h > 0.0
  self_cb_top = if lb.node_id == 0: 0.0 else: lb.content.y
  self_cb_bot = if lb.node_id == 0
    max_f(tree.content_height, cb_bounds.1)
  else
    max_f(lb.content.y + lb.content.h, lb.border_box.y + lb.border_box.h)
  end

  var neg_scs = []
  var pos_scs = []
  var norm_cmds = []
  var norm_hits = []
  var auto_cmds = []
  var auto_hits = []
  var out_scroll_regions = []

  var work = []
  var ci = lb.children.size - 1
  while ci >= 0
    if lb.children.get(ci) is Some(cid)
      work = work.append((cid, false, self_cb_top, self_cb_bot))
    end
    ci -= 1
  end

  while not work.empty?
    (cid, in_pos_auto?, c_cb_top, c_cb_bot) = work.last or (0, false, 0.0, self_cb_bot)
    work = work.take(work.size - 1)
    cb = case tree.boxes.get(cid)
      Some(b): b
      None: continue
    end
    cst = Style.style_of(styles, cb.node_id)
    (c_f, c_box) = unpack_sc_flags(cst)
    (c_vh?, c_op, c_pos, c_zi) = c_f
    (c_ovh?, _, _, _) = c_box
    if c_vh? or c_op <= 0.0
      continue
    end
    if c_pos != Css.PosStatic and c_zi is Some(z)
      if z < 0
        neg_scs = neg_scs.append((z, cid, (c_cb_top, c_cb_bot)))
      else
        pos_scs = pos_scs.append((z, cid, (c_cb_top, c_cb_bot)))
      end
    else if c_pos == Css.PosSticky or (
      c_ovh? and cb.node_id != 0 and cb.padding_box.w > 0.0 and cb.padding_box.h > 0.0
    ) or (cb.node_id != 0 and c_op > 0.0 and c_op < 1.0)
      (sub_c, sub_h, sub_r) = paint_stacking_context(
        doc,
        styles,
        node_links,
        images,
        open_details,
        clickable_nodes,
        tree,
        cid,
        container_scrolls,
        viewport_scroll_y,
        (c_cb_top, c_cb_bot)
      )
      out_scroll_regions = out_scroll_regions.concat(sub_r)
      pos_auto? = in_pos_auto? or c_pos != Css.PosStatic
      if pos_auto?
        auto_cmds = auto_cmds.concat(sub_c)
        auto_hits = auto_hits.concat(sub_h)
      else
        norm_cmds = norm_cmds.concat(sub_c)
        norm_hits = norm_hits.concat(sub_h)
      end
    else
      (c2, h2) = emit_box_self(
        doc,
        styles,
        node_links,
        images,
        open_details,
        clickable_nodes,
        cb,
        c_vh?,
        c_op,
        cst
      )
      pos_auto? = in_pos_auto? or c_pos != Css.PosStatic
      if pos_auto?
        auto_cmds = auto_cmds.concat(c2)
        auto_hits = auto_hits.concat(h2)
      else
        norm_cmds = norm_cmds.concat(c2)
        norm_hits = norm_hits.concat(h2)
      end
      next_cb_top = cb.content.y
      next_cb_bot = max_f(cb.content.y + cb.content.h, cb.border_box.y + cb.border_box.h)
      var gj = cb.children.size - 1
      while gj >= 0
        if cb.children.get(gj) is Some(gcid)
          work = work.append((gcid, pos_auto?, next_cb_top, next_cb_bot))
        end
        gj -= 1
      end
    end
  end

  var inner_cmds = []
  var inner_hits = []
  neg_sorted = neg_scs.sort_by(fn(p) p.0 end)
  for (_, child_sc, ch_bounds) in neg_sorted
    (nc, nh, nr) = paint_stacking_context(
      doc,
      styles,
      node_links,
      images,
      open_details,
      clickable_nodes,
      tree,
      child_sc,
      container_scrolls,
      viewport_scroll_y,
      ch_bounds
    )
    inner_cmds = inner_cmds.concat(nc)
    inner_hits = inner_hits.concat(nh)
    out_scroll_regions = out_scroll_regions.concat(nr)
  end
  inner_cmds = inner_cmds.concat(norm_cmds).concat(auto_cmds)
  inner_hits = inner_hits.concat(norm_hits).concat(auto_hits)
  pos_sorted = pos_scs.sort_by(fn(p) p.0 end)
  for (_, child_sc, ch_bounds) in pos_sorted
    (nc, nh, nr) = paint_stacking_context(
      doc,
      styles,
      node_links,
      images,
      open_details,
      clickable_nodes,
      tree,
      child_sc,
      container_scrolls,
      viewport_scroll_y,
      ch_bounds
    )
    inner_cmds = inner_cmds.concat(nc)
    inner_hits = inner_hits.concat(nh)
    out_scroll_regions = out_scroll_regions.concat(nr)
  end

  if st_ovs? and clip?
    pb = lb.padding_box
    (max_cw, max_ch) = measure_descendant_content_size(tree, lb)
    if max_cw > pb.w + 0.5 or max_ch > pb.h + 0.5
      reg = ScrollRegion(
        node_id: lb.node_id,
        x: pb.x,
        y: pb.y,
        w: pb.w,
        h: pb.h,
        content_w: max_cw,
        content_h: max_ch
      )
      (raw_sx, raw_sy) = container_scrolls.get(lb.node_id) or (0.0, 0.0)
      sx = clamp_f(raw_sx, 0.0, max_f(max_cw - pb.w, 0.0))
      sy = clamp_f(raw_sy, 0.0, max_f(max_ch - pb.h, 0.0))
      (tc, th) = translate_cmds_hits(inner_cmds, inner_hits, 0.0 - sx, 0.0 - sy)
      inner_cmds = tc.concat(paint_scrollbar_cmds(pb, max_cw, max_ch, sx, sy))
      inner_hits = th
      out_scroll_regions = translate_scroll_regions(out_scroll_regions, 0.0 - sx, 0.0 - sy).append(
        reg
      )
    end
  end

  var out_cmds = if opacity_layer?
    [PushOpacity(alpha: st_op)].concat(self_cmds)
  else
    self_cmds
  end
  if clip?
    pb = lb.padding_box
    inner_r = max_f(st_br - st_bw_left, 0.0)
    out_cmds = out_cmds.append(PushClip(x: pb.x, y: pb.y, w: pb.w, h: pb.h, radius: inner_r))
  end
  out_cmds = out_cmds.concat(inner_cmds)
  if clip?
    out_cmds = out_cmds.append(PopClip)
  end
  if opacity_layer?
    out_cmds = out_cmds.append(PopOpacity)
  end
  out_hits = self_hits.concat(inner_hits)

  if st_pos == Css.PosSticky
    sticky_dy = resolve_sticky_shift(st, lb, cb_bounds.1, viewport_scroll_y)
    if sticky_dy != 0.0
      (sc_c, sc_h) = translate_cmds_hits(out_cmds, out_hits, 0.0, sticky_dy)
      return (sc_c, sc_h, translate_scroll_regions(out_scroll_regions, 0.0, sticky_dy))
    end
  end

  (out_cmds, out_hits, out_scroll_regions)
end

## Generates a `DisplayList` with container scroll offsets and `position: sticky` viewport scroll applied.
fn paint_with_scroll(
  doc: Dom.Document,
  styles: Style.StyleTree,
  layout: Layout.LayoutTree,
  images: Map(Text, LoadedImage),
  open_details: Set(Int),
  clickable_nodes: Set(Int),
  container_scrolls: Map(Int, (Float, Float)),
  viewport_scroll_y: Float
) : DisplayList
  bg = root_canvas_bg(doc, styles)
  node_links = compute_node_links(doc)
  (cmds, hits, scroll_regs) = paint_stacking_context(
    doc,
    styles,
    node_links,
    images,
    open_details,
    clickable_nodes,
    layout,
    layout.root,
    container_scrolls,
    viewport_scroll_y,
    (0.0, layout.content_height)
  )
  DisplayList(
    width: layout.viewport_w,
    height: layout.content_height,
    bg_color: bg,
    commands: cmds,
    hit_regions: hits,
    scroll_regions: scroll_regs,
    has_sticky?: Style.has_sticky?(styles)
  )
end

## Generates a `DisplayList` and hit regions with decoded images, `<details>`, and interactive JS clickable nodes.
fn paint_with_interactive(
  doc: Dom.Document,
  styles: Style.StyleTree,
  layout: Layout.LayoutTree,
  images: Map(Text, LoadedImage),
  open_details: Set(Int),
  clickable_nodes: Set(Int)
) : DisplayList
  paint_with_scroll(doc, styles, layout, images, open_details, clickable_nodes, {}, 0.0)
end

## Generates a `DisplayList` and hit regions with decoded images and interactive `<details>` open state.
fn paint_with_state(
  doc: Dom.Document,
  styles: Style.StyleTree,
  layout: Layout.LayoutTree,
  images: Map(Text, LoadedImage),
  open_details: Set(Int)
) : DisplayList
  paint_with_interactive(doc, styles, layout, images, open_details, Set.empty)
end

## Generates a `DisplayList` and hit regions using decoded cached `images` for `<img>` and background images.
fn paint_with_images(
  doc: Dom.Document,
  styles: Style.StyleTree,
  layout: Layout.LayoutTree,
  images: Map(Text, LoadedImage)
) : DisplayList
  paint_with_state(doc, styles, layout, images, Dom.initial_open_details(doc).to_set)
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
    FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: a, stops: st): "FLG:#{x.round}:#{y
      .round}:#{w.round}:#{h.round}:#{r.round}:#{a.round}:#{st.size}"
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
    DrawTextFont(
      x: x,
      y: y,
      text: t,
      font_family: ff,
      color: c,
      font_size: fs,
      bold?: bo,
      italic?: it,
      monospace?: mo,
      underline?: un
    ): "DTF:#{x.round}:#{y.round}:#{ff}:#{t}:#{c}:#{fs}:#{bo}:#{it}:#{mo}:#{un}"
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
      FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _): rects += 1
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
      ) | DrawTextFont(
        x: _,
        y: _,
        text: _,
        font_family: _,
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
      else if cmd is
        DrawTextFont(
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
      else if cmd is
        DrawTextFont(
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

fn sin_rad(x0: Float) : Float
  two_pi = 6.283185307179586
  pi = 3.141592653589793
  var x = x0
  while x > pi
    x -= two_pi
  end
  while x < -pi
    x += two_pi
  end
  x2 = x * x
  x * (1.0 - x2 / 6.0 * (1.0 - x2 / 20.0 * (1.0 - x2 / 42.0 * (1.0 - x2 / 72.0))))
end

fn gradient_svg_coords(angle_deg: Float) : (Float, Float, Float, Float)
  rad = angle_deg * 0.017453292519943295
  dx = sin_rad(rad)
  dy = -sin_rad(rad + 1.5707963267948966)
  (50.0 - 50.0 * dx, 50.0 - 50.0 * dy, 50.0 + 50.0 * dx, 50.0 + 50.0 * dy)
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
  var grad_seq = 0
  var group_depth = 0
  for cmd in dl.commands
    case cmd
      FillRect(x: x, y: y, w: w, h: h, color: c, radius: r): lines = lines.append(
        "  <rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\" fill=\"#{escape_xml(
          c
        )}\"/>"
      )
      FillLinearGradient(x: x, y: y, w: w, h: h, radius: r, angle_deg: ang, stops: stops):
        grad_seq += 1
        gid = "grad-#{grad_seq}"
        (gx1, gy1, gx2, gy2) = gradient_svg_coords(ang)
        stop_xml = stops.map(fn(s)
          "<stop offset=\"#{(s.0 * 100.0).round}%\" stop-color=\"#{escape_xml(s.1)}\"/>"
        end).join("")
        lines = lines.append(
          "  <defs><linearGradient id=\"#{gid}\" x1=\"#{gx1.round}%\" y1=\"#{gy1.round}%\" x2=\"#{gx2
            .round}%\" y2=\"#{gy2.round}%\">#{stop_xml}</linearGradient></defs>"
        ).append(
          "  <rect x=\"#{x}\" y=\"#{y}\" width=\"#{w}\" height=\"#{h}\" rx=\"#{r}\" fill=\"url(##{gid})\"/>"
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
      DrawTextFont(
        x: x,
        y: y,
        text: t,
        font_family: fam,
        color: c,
        font_size: fs,
        bold?: b,
        italic?: it,
        monospace?: mono,
        underline?: u
      ):
        fb = if mono: "ui-monospace, monospace" else: "system-ui, sans-serif"
        ff = if fam.empty?: fb else: "#{escape_xml(fam)}, #{fb}"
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

block_break_tag_set = [
  "p",
  "div",
  "h1",
  "h2",
  "h3",
  "h4",
  "h5",
  "h6",
  "li",
  "tr",
  "section",
  "article",
  "header",
  "footer",
  "main",
  "nav",
  "blockquote",
  "pre",
  "form",
  "table",
  "ul",
  "ol",
  "hr",
  "br",
  "details",
  "summary"
]
  .to_set

fn block_break_tag?(tag: Text) : Bool
  block_break_tag_set.has?(tag)
end

fn unpack_plain_style(st: Style.ComputedStyle) : (Style.Display, Bool, Bool)
  case st
    Style.ComputedStyle(
      display: d,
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
      opacity: _,
      white_space_pre?: wsp?,
      white_space_nowrap?: _,
      text_transform: _,
      text_overflow_ellipsis?: _,
      float_mode: _,
      clear_mode: _,
      before_content: _,
      after_content: _,
      visibility_hidden?: vh?,
      custom_props: _
    ): (d, vh?, wsp?)
  end
end

fn render_plain_node(
  doc: Dom.Document,
  styles: Style.StyleTree,
  open_details: Set(Int),
  node_id: Int,
  parts: List(Text)
) : List(Text)
  (st_disp, st_vh?, st_wsp?) = unpack_plain_style(Style.style_of(styles, node_id))
  return parts if st_disp == Style.DisplayNone or st_vh?
  n = case doc.nodes.get(node_id)
    Some(node): node
    None: return parts
  end
  case n.kind
    Dom.NodeComment(text: _): parts
    Dom.NodeText(text: raw):
      txt = if st_wsp?: raw else: raw.words.join(" ")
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
        out = render_plain_node(doc, styles, open_details, cid, out)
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
      is_blk = block_break_tag_set.has?(tag) or
        st_disp == Style.DisplayBlock or
        st_disp == Style.DisplayFlex or
        st_disp == Style.DisplayGrid or
        st_disp == Style.DisplayInlineGrid or
        st_disp == Style.DisplayTable or
        st_disp == Style.DisplayTableRow or
        st_disp == Style.DisplayListItem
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
      children_to_walk = if tag == "details" and not open_details.has?(node_id)
        case Dom.details_summary_id(doc, node_id)
          Some(sid): [sid]
          None: []
        end
      else
        n.children
      end
      for cid in children_to_walk
        out = render_plain_node(doc, styles, open_details, cid, out)
      end
      if is_blk and not out.empty? and not (out.last or "").ends_with?("\n")
        out = out.append("\n")
      end
      out
  end
end

## Renders a clean readable plain-text view of `doc`, omitting closed `<details>` bodies.
fn to_plain_text_with_details(doc: Dom.Document, styles: Style.StyleTree, open_details: Set(Int)) : Text
  raw = render_plain_node(doc, styles, open_details, doc.root, []).join("")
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

## Renders a clean readable plain-text view of `doc`, respecting `display: none`.
fn to_plain_text(doc: Dom.Document, styles: Style.StyleTree) : Text
  to_plain_text_with_details(doc, styles, Dom.initial_open_details(doc).to_set)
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
      FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: _, stops: _) | StrokeRect(
        x: _,
        y: _,
        w: _,
        h: _,
        color: _,
        line_width: _,
        radius: _
      ) | DrawText(
        x: _,
        y: _,
        text: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | DrawTextFont(
        x: _,
        y: _,
        text: _,
        font_family: _,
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

test "paint emits FillLinearGradient, background-image url(), HitToggleDetails, and SVG linearGradient"
  px = Bytes.from_hex("ff0000ff00ff00ff0000ffffffffffff") or stop "px"
  png_uri = "data:image/png;base64,#{Png.rgba_to_base64(Png.encode_rgba_png(2, 2, px))}"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, hero_id) = Dom.add_element(d2, body_id, "div", [("id", "hero")])
  (d4, _) = Dom.add_text(d3, hero_id, "Gradient Banner")
  (d5, bg_id) = Dom.add_element(d4, body_id, "div", [("id", "bg")])
  (d6, _) = Dom.add_text(d5, bg_id, "BG")
  (d7, det_id) = Dom.add_element(d6, body_id, "details", [])
  (d8, sum_id) = Dom.add_element(d7, det_id, "summary", [])
  (d9, _) = Dom.add_text(d8, sum_id, "Reveal")
  (d10, sec_p) = Dom.add_element(d9, det_id, "p", [])
  (d11, _) = Dom.add_text(d10, sec_p, "Inside Details")
  _ = html_id

  css = """
    #hero { background: linear-gradient(135deg, #0f172a, #0369a1); padding: 12px; }
    #bg { background-image: url("#{png_uri}"); width: 32px; height: 32px; }
    """
  st = Style.compute_styles(d11, [Css.parse_stylesheet(css)])
  tree = Layout.compute_layout(d11, st, 800.0, 600.0)
  dl = paint(d11, st, tree)
  assert dl.commands.any?(fn(c)
    c is FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: 135.0, stops: _)
  end)
  assert dl.commands.any?(fn(c)
    c is DrawImage(x: _, y: _, w: _, h: _, img_w: 2, img_h: 2, rgba_b64: _, alt: "")
  end)
  hr = dl.hit_regions.find(fn(h)
    h.kind == HitToggleDetails(details_node_id: det_id, open?: false)
  end) or
    stop "details hit region"
  assert hit_test(dl, hr.x + 2.0, hr.y + 2.0) == Some(hr)
  svg = to_svg(dl)
  assert svg.contains?("<linearGradient") and svg.contains?("url(#grad-")
  plain_closed = to_plain_text_with_details(d11, st, Set.empty)
  assert plain_closed.contains?("Reveal") and not plain_closed.contains?("Inside Details")
  plain_open = to_plain_text_with_details(d11, st, [det_id].to_set)
  assert plain_open.contains?("Inside Details")
end

test "textarea paints clipped multi-line DrawText commands and select shows dropdown indicator"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, ta_id) = Dom.add_element(
    d2,
    body_id,
    "textarea",
    [("name", "notes"), ("style", "width: 200px; height: 80px;")]
  )
  (d4, _) = Dom.add_text(d3, ta_id, "Line 1\nLine 2\nLine 3")
  (d5, sel_id) = Dom.add_element(
    d4,
    body_id,
    "select",
    [("name", "role"), ("style", "width: 140px; height: 28px;")]
  )
  (d6, opt_id) = Dom.add_element(d5, sel_id, "option", [("value", "admin"), ("selected", "")])
  (d7, _) = Dom.add_text(d6, opt_id, "Admin")

  st = Style.compute_styles(d7, [])
  tree = Layout.compute_layout(d7, st, 600.0, 400.0)
  dl = paint(d7, st, tree)

  texts = dl.commands.filter_map(fn(cmd)
    case cmd
      DrawText(
        x: _,
        y: y,
        text: t,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | DrawTextFont(
        x: _,
        y: y,
        text: t,
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): Some((t, y))
      FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | DrawLine(
        x1: _,
        y1: _,
        x2: _,
        y2: _,
        color: _,
        line_width: _
      ) | PushClip(x: _, y: _, w: _, h: _, radius: _) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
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

  y1 = (texts.find(fn(p) p.0 == "Line 1" end) or stop "Line 1").1
  y2 = (texts.find(fn(p) p.0 == "Line 2" end) or stop "Line 2").1
  y3 = (texts.find(fn(p) p.0 == "Line 3" end) or stop "Line 3").1
  assert y1 < y2 and y2 < y3
  assert texts.any?(fn(p) p.0 == "▾" end)
  assert dl.commands.any?(fn(c) c is PushClip(x: _, y: _, w: _, h: _, radius: _) end)
end

test "paint emits DrawTextFont, ScrollRegion container scroll offsets, and clamped position sticky"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [("style", "margin: 0;")])
  (d3, sec_id) = Dom.add_element(
    d2,
    body_id,
    "div",
    [("style", "height: 600px; font-family: 'Web Sans', sans-serif;")]
  )
  (d4, stk_id) = Dom.add_element(
    d3,
    sec_id,
    "div",
    [("style", "position: sticky; top: 10px; height: 40px; background: #1e293b;")]
  )
  (d5, _) = Dom.add_text(d4, stk_id, "Sticky Bar")
  (d6, box_id) = Dom.add_element(
    d5,
    sec_id,
    "div",
    [("style", "overflow: auto; width: 160px; height: 60px;")]
  )
  (d7, inn_id) = Dom.add_element(d6, box_id, "div", [("style", "height: 240px;")])
  (d8, lnk_id) = Dom.add_element(d7, inn_id, "a", [("href", "#inside")])
  (d9, _) = Dom.add_text(d8, lnk_id, "Scrolled Item")
  _ = html_id

  st = Style.compute_styles(d9, [])
  tree = Layout.compute_layout(d9, st, 800.0, 600.0)
  dl0 = paint(d9, st, tree)
  assert dl0.has_sticky?
  assert dl0.scroll_regions.size == 1
  sr = (dl0.scroll_regions.first) or stop "scroll region"
  assert sr.node_id == box_id and sr.content_h > sr.h
  assert dl0.commands.any?(fn(c)
    c is
      DrawTextFont(
        x: _,
        y: _,
        text: "Sticky Bar",
        font_family: "Web Sans",
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
  end)

  # Scrolling viewport down clamps Sticky Bar at scroll_y + 10.0
  dl_stk = paint_with_scroll(d9, st, tree, {}, Set.empty, Set.empty, {}, 150.0)
  y0 = case dl0.commands.find(fn(c)
    c is
      DrawTextFont(
        x: _,
        y: _,
        text: "Sticky Bar",
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
  end)
    Some(cmd):
      case translate_paint_cmd(cmd, 0.0, 0.0)
        DrawTextFont(
          x: _,
          y: y,
          text: _,
          font_family: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ): y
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
        ) | FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | FillLinearGradient(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _,
          angle_deg: _,
          stops: _
        ) | StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | DrawLine(
          x1: _,
          y1: _,
          x2: _,
          y2: _,
          color: _,
          line_width: _
        ) | PushClip(x: _, y: _, w: _, h: _, radius: _) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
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
        ): stop "sticky text 0"
      end
    None: stop "sticky text 0"
  end
  y1 = case dl_stk.commands.find(fn(c)
    c is
      DrawTextFont(
        x: _,
        y: _,
        text: "Sticky Bar",
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      )
  end)
    Some(cmd):
      case translate_paint_cmd(cmd, 0.0, 0.0)
        DrawTextFont(
          x: _,
          y: y,
          text: _,
          font_family: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ): y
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
        ) | FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | FillLinearGradient(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _,
          angle_deg: _,
          stops: _
        ) | StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | DrawLine(
          x1: _,
          y1: _,
          x2: _,
          y2: _,
          color: _,
          line_width: _
        ) | PushClip(x: _, y: _, w: _, h: _, radius: _) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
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
        ): stop "sticky text 1"
      end
    None: stop "sticky text 1"
  end
  assert y1 > y0

  # Scrolling container offsets child text & hit region upward
  dl_cnt = paint_with_scroll(
    d9,
    st,
    tree,
    {},
    Set.empty,
    Set.empty,
    {}.set(box_id, (0.0, 50.0)),
    0.0
  )
  hr0 = (dl0.hit_regions.find(fn(h) h.kind == HitLink(href: "#inside") end)) or stop "hit 0"
  hr1 = (dl_cnt.hit_regions.find(fn(h) h.kind == HitLink(href: "#inside") end)) or stop "hit 1"
  assert (hr0.y - hr1.y - 50.0).abs < 0.01

  # Sticky with explicit z-index >= 0 shifts cleanly at viewport_scroll_y
  e0 = Dom.empty()
  (e1, eh_id) = Dom.add_element(e0, e0.root, "html", [])
  (e2, eb_id) = Dom.add_element(e1, eh_id, "body", [("style", "margin: 0;")])
  (e3, ew_id) = Dom.add_element(e2, eb_id, "div", [("style", "height: 400px;")])
  (e4, es_id) = Dom.add_element(
    e3,
    ew_id,
    "div",
    [("style", "position: sticky; top: 8px; z-index: 10;")]
  )
  (d10, _) = Dom.add_text(e4, es_id, "StickyZ")
  _ = eh_id
  st10 = Style.compute_styles(d10, [])
  assert Style.has_sticky?(st10)
  tr10 = Layout.compute_layout(d10, st10, 800.0, 600.0)
  dlz0 = paint_with_scroll(d10, st10, tr10, {}, Set.empty, Set.empty, {}, 0.0)
  dlz1 = paint_with_scroll(d10, st10, tr10, {}, Set.empty, Set.empty, {}, 120.0)
  assert dlz0.has_sticky? and dlz1.has_sticky?
  extract_dt_y = fn(dl)
    dt = (
      dl.commands.find(fn(c)
        c is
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
          ) or
          c is
            DrawTextFont(
              x: _,
              y: _,
              text: _,
              font_family: _,
              color: _,
              font_size: _,
              bold?: _,
              italic?: _,
              monospace?: _,
              underline?: _
            )
      end)
    ) or
      stop "sticky z dt"
    case dt
      DrawText(
        x: _,
        y: y,
        text: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): y
      DrawTextFont(
        x: _,
        y: y,
        text: _,
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): y
      FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | DrawLine(
        x1: _,
        y1: _,
        x2: _,
        y2: _,
        color: _,
        line_width: _
      ) | PushClip(x: _, y: _, w: _, h: _, radius: _) | PopClip | PushOpacity(alpha: _) | PopOpacity | BoxShadow(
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
      ): 0.0
    end
  end
  assert extract_dt_y(dlz1) > extract_dt_y(dlz0)
end
