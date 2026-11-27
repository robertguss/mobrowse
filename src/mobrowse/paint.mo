## Display list generator, interactive hit-testing, SVG exporter, and plain-text renderer.
module Mobrowse.Paint
expose PaintCmd(..),
HitKind(..),
HitRegion(..),
DisplayList(..),
paint,
hit_test,
to_svg,
to_plain_text
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Layout
use Mobrowse.Style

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

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn enclosing_link_href(doc: Dom.Document, node_id: Int) : Option((Int, Text))
  var cur = Some(node_id)
  while cur is Some(id)
    if Dom.tag_of(doc, id) == Some("a")
      if Dom.attr(doc, id, "href") is Some(href)
        trimmed = href.trim
        return Some((id, trimmed)) if not trimmed.empty?
      end
    end
    cur = case doc.nodes.get(id)
      Some(n): n.parent
      None: None
    end
  end
  None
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

fn paint_box(
  doc: Dom.Document,
  styles: Style.StyleTree,
  tree: Layout.LayoutTree,
  box_id: Int,
  cmds: List(PaintCmd),
  hits: List(HitRegion)
) : (List(PaintCmd), List(HitRegion))
  lb = case tree.boxes.get(box_id)
    Some(b): b
    None: return (cmds, hits)
  end
  st = Style.style_of(styles, lb.node_id)
  if st.visibility_hidden? or st.opacity <= 0.0
    return (cmds, hits)
  end

  var out_cmds = cmds
  var out_hits = hits
  bb = lb.border_box

  case lb.kind
    Layout.BoxText(text: txt):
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
        if enclosing_link_href(doc, lb.node_id) is Some((aid, href))
          out_hits = out_hits.append(
            HitRegion(
              node_id: aid,
              x: lb.content.x,
              y: lb.content.y,
              w: max_f(lb.content.w, 8.0),
              h: max_f(lb.content.h, 14.0),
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
          if enclosing_link_href(doc, lb.node_id) is Some((aid, href))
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
    Layout.BoxImage(alt: alt, src: _):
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
      if enclosing_link_href(doc, lb.node_id) is Some((aid, href))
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
    Layout.BoxBlock | Layout.BoxInline | Layout.BoxFlex | Layout.BoxTable | Layout.BoxTableRow | Layout
      .BoxTableCell:
      if lb.node_id != 0 and bb.w > 0.0 and bb.h > 0.0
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

  for cid in lb.children
    (next_cmds, next_hits) = paint_box(doc, styles, tree, cid, out_cmds, out_hits)
    out_cmds = next_cmds
    out_hits = next_hits
  end
  (out_cmds, out_hits)
end

## Generates a `DisplayList` and clickable `HitRegion` list from `doc`, `styles`, and `layout`.
fn paint(doc: Dom.Document, styles: Style.StyleTree, layout: Layout.LayoutTree) : DisplayList
  bg = root_canvas_bg(doc, styles)
  (cmds, hits) = paint_box(doc, styles, layout, layout.root, [], [])
  DisplayList(
    width: layout.viewport_w,
    height: layout.content_height,
    bg_color: bg,
    commands: cmds,
    hit_regions: hits
  )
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

## Exports `dl` as a standalone SVG document string.
fn to_svg(dl: DisplayList) : Text
  var lines = [
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"#{dl.width.round}\" height=\"#{dl.height
      .round}\" viewBox=\"0 0 #{dl.width.round} #{dl.height.round}\">",
    "  <rect x=\"0\" y=\"0\" width=\"#{dl.width.round}\" height=\"#{dl.height.round}\" fill=\"#{escape_xml(
      dl.bg_color
    )}\"/>"
  ]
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
