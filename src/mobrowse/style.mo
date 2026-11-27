## CSS cascade, inheritance, User-Agent stylesheet, shorthand expansion, and pre-indexed rule matching.
module Mobrowse.Style
expose Display(..),
FlexDir(..),
JustifyContent(..),
AlignItems(..),
TextAlign(..),
BoxSizing(..),
Edges(..),
ComputedStyle(..),
StyleTree(..),
zero_edges,
default_style,
ua_stylesheet,
compute_styles,
style_of
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Selector

## CSS `display` layout mode.
enum Display
  DisplayBlock
  DisplayInline
  DisplayInlineBlock
  DisplayFlex
  DisplayTable
  DisplayTableRow
  DisplayTableCell
  DisplayListItem
  DisplayNone
end

## CSS `flex-direction`.
enum FlexDir
  FlexRow
  FlexColumn
end

## CSS `justify-content`.
enum JustifyContent
  JustifyStart
  JustifyCenter
  JustifyEnd
  JustifySpaceBetween
  JustifySpaceAround
end

## CSS `align-items`.
enum AlignItems
  AlignStretch
  AlignStart
  AlignCenter
  AlignEnd
end

## CSS `text-align`.
enum TextAlign
  AlignLeft
  AlignTextCenter
  AlignRight
end

## CSS `box-sizing`.
enum BoxSizing
  ContentBox
  BorderBox
end

## Four-sided pixel dimensions (`top`, `right`, `bottom`, `left`).
struct Edges
  top: Float
  right: Float
  bottom: Float
  left: Float
end

## Fully resolved computed CSS values for one DOM node.
struct ComputedStyle
  display: Display
  color: Css.Color
  bg_color: Option(Css.Color)
  border_color: Css.Color
  border_width: Edges
  border_radius: Float
  margin: Edges
  margin_left_auto?: Bool
  margin_right_auto?: Bool
  padding: Edges
  width: Css.Length
  height: Css.Length
  min_width: Option(Css.Length)
  max_width: Option(Css.Length)
  font_size: Float
  line_height: Float
  bold?: Bool
  italic?: Bool
  underline?: Bool
  monospace?: Bool
  text_align: TextAlign
  box_sizing: BoxSizing
  flex_dir: FlexDir
  justify_content: JustifyContent
  align_items: AlignItems
  gap: Float
  flex_grow: Float
  flex_shrink: Float
  opacity: Float
  white_space_pre?: Bool
  visibility_hidden?: Bool
end

## Parallel list of computed styles indexed by `Dom.Node.id`.
struct StyleTree
  styles: List(ComputedStyle)
  rule_count: Int
end

struct IndexedRule
  origin: Int
  order: Int
  selector: Css.ComplexSelector
  declarations: List(Css.Declaration)
  req_anc_classes: List(Text)
  req_anc_tags: List(Text)
end

struct RuleIndex
  by_id: Map(Text, List(IndexedRule))
  by_class: Map(Text, List(IndexedRule))
  by_tag: Map(Text, List(IndexedRule))
  universal: List(IndexedRule)
  total: Int
end

## Returns `Edges(top: 0.0, right: 0.0, bottom: 0.0, left: 0.0)`.
fn zero_edges() : Edges
  Edges(top: 0.0, right: 0.0, bottom: 0.0, left: 0.0)
end

## Returns initial `ComputedStyle` defaults (`16px`, dark ink, inline display).
fn default_style() : ComputedStyle
  ComputedStyle(
    display: DisplayInline,
    color: Css.rgb(17, 24, 39),
    bg_color: None,
    border_color: Css.rgb(203, 213, 225),
    border_width: zero_edges(),
    border_radius: 0.0,
    margin: zero_edges(),
    margin_left_auto?: false,
    margin_right_auto?: false,
    padding: zero_edges(),
    width: Css.LenAuto,
    height: Css.LenAuto,
    min_width: None,
    max_width: None,
    font_size: 16.0,
    line_height: 1.4,
    bold?: false,
    italic?: false,
    underline?: false,
    monospace?: false,
    text_align: AlignLeft,
    box_sizing: ContentBox,
    flex_dir: FlexRow,
    justify_content: JustifyStart,
    align_items: AlignStretch,
    gap: 0.0,
    flex_grow: 0.0,
    flex_shrink: 1.0,
    opacity: 1.0,
    white_space_pre?: false,
    visibility_hidden?: false
  )
end

fn inherit_from(parent: ComputedStyle) : ComputedStyle
  var st = default_style()
  st.color = parent.color
  st.font_size = parent.font_size
  st.line_height = parent.line_height
  st.bold? = parent.bold?
  st.italic? = parent.italic?
  st.underline? = parent.underline?
  st.monospace? = parent.monospace?
  st.text_align = parent.text_align
  st.white_space_pre? = parent.white_space_pre?
  st.visibility_hidden? = parent.visibility_hidden?
  st
end

## Built-in User-Agent stylesheet providing standard HTML element layout and typography defaults.
fn ua_stylesheet() : Css.Stylesheet
  ua_css = """
    html, body, div, section, article, main, header, footer, nav, aside,
    p, blockquote, figure, figcaption, form, fieldset, dl, dt, dd,
    h1, h2, h3, h4, h5, h6, ul, ol, pre, hr, address, center { display: block; }
    head, script, style, meta, link, title, noscript, template, [hidden] { display: none; }
    body { margin: 8px; color: #111827; font-size: 16px; line-height: 1.45; }
    h1 { font-size: 30px; font-weight: bold; margin: 14px 0 10px 0; }
    h2 { font-size: 24px; font-weight: bold; margin: 12px 0 8px 0; }
    h3 { font-size: 19px; font-weight: bold; margin: 10px 0 6px 0; }
    h4, h5, h6 { font-size: 16px; font-weight: bold; margin: 8px 0 4px 0; }
    p { margin: 8px 0; }
    a { color: #0b57d0; text-decoration: underline; }
    strong, b { font-weight: bold; }
    em, i { font-style: italic; }
    code, pre, kbd, samp, tt { font-family: monospace; }
    pre { white-space: pre; background-color: #f3f4f6; padding: 10px; border-radius: 6px; margin: 10px 0; }
    code { background-color: #f3f4f6; padding: 1px 4px; border-radius: 3px; }
    blockquote { margin: 10px 0 10px 18px; padding: 4px 0 4px 12px; border-left: 3px solid #cbd5e1; color: #475569; }
    ul, ol { margin: 8px 0; padding-left: 24px; }
    li { display: list-item; margin: 3px 0; }
    hr { border-top: 1px solid #d1d5db; margin: 12px 0; }
    table { display: table; }
    tr { display: table-row; }
    td, th { display: table-cell; padding: 2px 4px; }
    th { font-weight: bold; }
    button, input, textarea, select { display: inline-block; font-size: 14px; }
    center { text-align: center; }
    """
  Css.parse_stylesheet(ua_css)
end

fn add_to_bucket(m: Map(Text, List(IndexedRule)), key: Text, item: IndexedRule) : Map(
  Text,
  List(IndexedRule)
)
  prev = m.get(key) or []
  m.set(key, prev.append(item))
end

fn supported_pseudo?(p: Text) : Bool
  case p
    "root" | "first-child" | "last-child" | "only-child" | "empty" | "link" | "any-link" | "checked" | "disabled": true
    _: p.starts_with?("nth-child(") or p.starts_with?("not(")
  end
end

fn selector_possible?(
  sel: Css.ComplexSelector,
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text)
) : Bool
  for (_, s) in sel.parts
    return false if s.pseudo_element?
    for p in s.pseudos
      return false if not supported_pseudo?(p)
    end
    if s.id is Some(id_name)
      return false if not present_ids.has?(id_name)
    end
    case s.tag
      Some(t) if t != "*": return false if not present_tags.has?(t)
      Some(_): Unit
      None: Unit
    end
    for cls in s.classes
      return false if not present_classes.has?(cls)
    end
  end
  true
end

fn ancestor_requirements(parts: List((Option(Css.Combinator), Css.SimpleSelector))) : (
  List(Text),
  List(Text)
)
  return ([], []) if parts.size <= 1
  var i = 1
  while i < parts.size
    (comb_opt, _) = case parts.get(i)
      Some(p): p
      None: return ([], [])
    end
    case comb_opt
      Some(Css.CombDescendant) | Some(Css.CombChild): Unit
      Some(Css.CombAdjSibling) | Some(Css.CombGenSibling) | None: return ([], [])
    end
    i += 1
  end
  var req_cls = []
  var req_tags = []
  var j = 0
  while j < parts.size - 1
    case parts.get(j)
      Some((_, s)):
        for c in s.classes
          if not req_cls.contains?(c)
            req_cls = req_cls.append(c)
          end
        end
        case s.tag
          Some(t) if t != "*":
            if not req_tags.contains?(t)
              req_tags = req_tags.append(t)
            end
          Some(_): Unit
          None: Unit
        end
      None: Unit
    end
    j += 1
  end
  (req_cls, req_tags)
end

fn build_rule_index(
  sheets: List((Int, Css.Stylesheet)),
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text)
) : RuleIndex
  var by_id = {}
  var by_class = {}
  var by_tag = {}
  var universal = []
  var order = 0
  var total = 0
  for (origin, sheet) in sheets
    for rule in sheet.rules
      for sel in rule.selectors
        continue if sel.parts.empty?
        (_, last_simple) = case sel.parts.last
          Some(p): p
          None: break
        end
        continue if last_simple.pseudo_element?
        total += 1
        continue if not selector_possible?(sel, present_tags, present_classes, present_ids)
        (req_cls, req_tags) = ancestor_requirements(sel.parts)
        entry = IndexedRule(
          origin: origin,
          order: order,
          selector: sel,
          declarations: rule.declarations,
          req_anc_classes: req_cls,
          req_anc_tags: req_tags
        )
        order += 1
        case last_simple.id
          Some(id_name): by_id = add_to_bucket(by_id, id_name, entry)
          None:
            case last_simple.classes.first
              Some(cls_name): by_class = add_to_bucket(by_class, cls_name, entry)
              None:
                case last_simple.tag
                  Some(tag_name) if tag_name != "*": by_tag = add_to_bucket(by_tag, tag_name, entry)
                  Some(_): universal = universal.append(entry)
                  None: universal = universal.append(entry)
                end
            end
        end
      end
    end
  end
  RuleIndex(by_id: by_id, by_class: by_class, by_tag: by_tag, universal: universal, total: total)
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn resolve_px(len: Css.Length, font_size: Float) : Option(Float)
  case len
    Css.LenPx(v): Some(v)
    Css.LenEm(v): Some(v * font_size)
    Css.LenRem(v): Some(v * 16.0)
    Css.LenPercent(_): None
    Css.LenAuto: None
  end
end

fn parse_px_or_zero(tok: Text, font_size: Float) : Float
  case Css.parse_length(tok)
    Some(len): resolve_px(len, font_size) or 0.0
    None: 0.0
  end
end

fn parse_edge_box(val: Text, font_size: Float) : (Edges, Bool, Bool)
  ws = val.words
  if ws.size == 1
    w0 = (ws.get(0) or "0").ascii_lowercase
    if w0 == "auto"
      return (zero_edges(), true, true)
    end
    px = parse_px_or_zero(w0, font_size)
    return (Edges(top: px, right: px, bottom: px, left: px), false, false)
  else if ws.size == 2
    w0 = (ws.get(0) or "0").ascii_lowercase
    w1 = (ws.get(1) or "0").ascii_lowercase
    tb = parse_px_or_zero(w0, font_size)
    auto_x = w1 == "auto"
    lr = if auto_x: 0.0 else: parse_px_or_zero(w1, font_size)
    return (Edges(top: tb, right: lr, bottom: tb, left: lr), auto_x, auto_x)
  else if ws.size == 3
    w0 = (ws.get(0) or "0").ascii_lowercase
    w1 = (ws.get(1) or "0").ascii_lowercase
    w2 = (ws.get(2) or "0").ascii_lowercase
    t = parse_px_or_zero(w0, font_size)
    auto_x = w1 == "auto"
    lr = if auto_x: 0.0 else: parse_px_or_zero(w1, font_size)
    b = parse_px_or_zero(w2, font_size)
    return (Edges(top: t, right: lr, bottom: b, left: lr), auto_x, auto_x)
  else if ws.size >= 4
    w0 = (ws.get(0) or "0").ascii_lowercase
    w1 = (ws.get(1) or "0").ascii_lowercase
    w2 = (ws.get(2) or "0").ascii_lowercase
    w3 = (ws.get(3) or "0").ascii_lowercase
    t = parse_px_or_zero(w0, font_size)
    ra = w1 == "auto"
    r = if ra: 0.0 else: parse_px_or_zero(w1, font_size)
    b = parse_px_or_zero(w2, font_size)
    la = w3 == "auto"
    l = if la: 0.0 else: parse_px_or_zero(w3, font_size)
    return (Edges(top: t, right: r, bottom: b, left: l), la, ra)
  end
  (zero_edges(), false, false)
end

fn parse_border_shorthand(val: Text, font_size: Float) : (Float, Option(Css.Color))
  var bw = 0.0
  var bc = None
  for tok in val.words
    low = tok.ascii_lowercase
    if low == "none" or low == "0"
      return (0.0, bc)
    else if low == "thin"
      bw = 1.0
    else if low == "medium"
      bw = 3.0
    else if low == "thick"
      bw = 5.0
    else if low == "solid" or low == "dashed" or low == "dotted" or low == "double"
      if bw == 0.0
        bw = 1.0
      end
    else
      case Css.parse_length(low)
        Some(len): bw = resolve_px(len, font_size) or bw
        None:
          if Css.parse_color(tok) is Some(c)
            bc = Some(c)
          end
      end
    end
  end
  (bw, bc)
end

fn apply_declaration(st: ComputedStyle, parent: ComputedStyle, decl: Css.Declaration) : ComputedStyle
  case decl.property
    "display":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.display = case low
        "block": DisplayBlock
        "inline": DisplayInline
        "inline-block": DisplayInlineBlock
        "flex" | "inline-flex": DisplayFlex
        "table": DisplayTable
        "table-row": DisplayTableRow
        "table-cell": DisplayTableCell
        "list-item": DisplayListItem
        "none": DisplayNone
        _: out.display
      end
      out
    "color":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "inherit"
        out.color = parent.color
      else if Css.parse_color(val) is Some(c)
        out.color = c
      end
      out
    "background-color":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "inherit"
        out.bg_color = parent.bg_color
      else if Css.parse_color(val) is Some(c)
        out.bg_color = if c.a == 0: None else: Some(c)
      end
      out
    "background":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "none" or low == "transparent"
        out.bg_color = None
      else if Css.parse_color(val) is Some(c)
        out.bg_color = if c.a == 0: None else: Some(c)
      else
        for tok in val.words
          if Css.parse_color(tok) is Some(c)
            out.bg_color = if c.a == 0: None else: Some(c)
            break
          end
        end
      end
      out
    "font-size":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "inherit"
        out.font_size = parent.font_size
      else
        case low
          "small": out.font_size = 13.0
          "medium": out.font_size = 16.0
          "large": out.font_size = 18.0
          "x-large": out.font_size = 24.0
          "xx-large": out.font_size = 32.0
          _:
            case Css.parse_length(low)
              Some(Css.LenPercent(p)): out.font_size = max_f(parent.font_size * p / 100.0, 8.0)
              Some(len): out.font_size = max_f(
                resolve_px(len, parent.font_size) or out.font_size,
                8.0
              )
              None: Unit
            end
        end
      end
      out
    "line-height":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "inherit"
        out.line_height = parent.line_height
      else if low == "normal"
        out.line_height = 1.4
      else if Css.parse_float_lenient(low) is Some(mult)
        out.line_height = max_f(mult, 0.9)
      else if Css.parse_length(low) is Some(len)
        px = resolve_px(len, out.font_size) or (out.font_size * 1.4)
        out.line_height = max_f(px / max_f(out.font_size, 1.0), 0.9)
      end
      out
    "font-weight":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "bold" or low == "bolder"
        out.bold? = true
      else if low == "normal" or low == "lighter"
        out.bold? = false
      else if Css.parse_float_lenient(low) is Some(w)
        out.bold? = w >= 600.0
      end
      out
    "font-style":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.italic? = low == "italic" or low == "oblique"
      out
    "font-family":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.monospace? = low.contains?("mono") or
        low.contains?("courier") or
        low.contains?("consolas")
      out
    "text-decoration" | "text-decoration-line":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low.contains?("underline")
        out.underline? = true
      else if low == "none"
        out.underline? = false
      end
      out
    "text-align":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "inherit"
        out.text_align = parent.text_align
      else
        out.text_align = case low
          "center": AlignTextCenter
          "right" | "end": AlignRight
          "left" | "start": AlignLeft
          _: out.text_align
        end
      end
      out
    "box-sizing":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.box_sizing = if low == "border-box": BorderBox else: ContentBox
      out
    "margin":
      val = decl.value.trim
      var out = st
      (m, la, ra) = parse_edge_box(val, out.font_size)
      out.margin = m
      out.margin_left_auto? = la
      out.margin_right_auto? = ra
      out
    "margin-top":
      var out = st
      out.margin.top = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "margin-right":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "auto"
        out.margin_right_auto? = true
      else
        out.margin_right_auto? = false
        out.margin.right = parse_px_or_zero(val, out.font_size)
      end
      out
    "margin-bottom":
      var out = st
      out.margin.bottom = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "margin-left":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "auto"
        out.margin_left_auto? = true
      else
        out.margin_left_auto? = false
        out.margin.left = parse_px_or_zero(val, out.font_size)
      end
      out
    "padding":
      var out = st
      (p, _, _) = parse_edge_box(decl.value.trim, out.font_size)
      out.padding = p
      out
    "padding-top":
      var out = st
      out.padding.top = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "padding-right":
      var out = st
      out.padding.right = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "padding-bottom":
      var out = st
      out.padding.bottom = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "padding-left":
      var out = st
      out.padding.left = parse_px_or_zero(decl.value.trim, out.font_size)
      out
    "border":
      var out = st
      (bw, bc) = parse_border_shorthand(decl.value.trim, out.font_size)
      out.border_width = Edges(top: bw, right: bw, bottom: bw, left: bw)
      if bc is Some(c)
        out.border_color = c
      end
      out
    "border-top":
      var out = st
      (bw, bc) = parse_border_shorthand(decl.value.trim, out.font_size)
      out.border_width.top = bw
      if bc is Some(c)
        out.border_color = c
      end
      out
    "border-right":
      var out = st
      (bw, bc) = parse_border_shorthand(decl.value.trim, out.font_size)
      out.border_width.right = bw
      if bc is Some(c)
        out.border_color = c
      end
      out
    "border-bottom":
      var out = st
      (bw, bc) = parse_border_shorthand(decl.value.trim, out.font_size)
      out.border_width.bottom = bw
      if bc is Some(c)
        out.border_color = c
      end
      out
    "border-left":
      var out = st
      (bw, bc) = parse_border_shorthand(decl.value.trim, out.font_size)
      out.border_width.left = bw
      if bc is Some(c)
        out.border_color = c
      end
      out
    "border-color":
      var out = st
      if Css.parse_color(decl.value.trim) is Some(c)
        out.border_color = c
      end
      out
    "border-width":
      var out = st
      (bw, _, _) = parse_edge_box(decl.value.trim, out.font_size)
      out.border_width = bw
      out
    "border-radius":
      var out = st
      out.border_radius = max_f(
        parse_px_or_zero(decl.value.trim.words.first or "0", out.font_size),
        0.0
      )
      out
    "width":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if Css.parse_length(low) is Some(len)
        out.width = len
      end
      out
    "height":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if Css.parse_length(low) is Some(len)
        out.height = len
      end
      out
    "min-width":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "0" or low == "auto" or low == "none"
        out.min_width = None
      else if Css.parse_length(low) is Some(len)
        out.min_width = Some(len)
      end
      out
    "max-width":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if low == "none"
        out.max_width = None
      else if Css.parse_length(low) is Some(len)
        out.max_width = Some(len)
      end
      out
    "flex-direction":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.flex_dir = if low == "column" or low == "column-reverse": FlexColumn else: FlexRow
      out
    "justify-content":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.justify_content = case low
        "center": JustifyCenter
        "flex-end" | "end" | "right": JustifyEnd
        "space-between": JustifySpaceBetween
        "space-around" | "space-evenly": JustifySpaceAround
        _: JustifyStart
      end
      out
    "align-items":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.align_items = case low
        "center": AlignCenter
        "flex-start" | "start": AlignStart
        "flex-end" | "end": AlignEnd
        "stretch": AlignStretch
        _: out.align_items
      end
      out
    "gap" | "grid-gap" | "column-gap":
      var out = st
      out.gap = max_f(parse_px_or_zero(decl.value.trim.words.first or "0", out.font_size), 0.0)
      out
    "flex-grow":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if Css.parse_float_lenient(low) is Some(g)
        out.flex_grow = max_f(g, 0.0)
      end
      out
    "flex-shrink":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if Css.parse_float_lenient(low) is Some(s)
        out.flex_shrink = max_f(s, 0.0)
      end
      out
    "flex":
      val = decl.value.trim
      low = val.ascii_lowercase
      var out = st
      if low == "none"
        out.flex_grow = 0.0
        out.flex_shrink = 0.0
      else if Css.parse_float_lenient(val.words.first or "") is Some(g)
        out.flex_grow = max_f(g, 0.0)
      end
      out
    "opacity":
      low = decl.value.trim.ascii_lowercase
      var out = st
      if Css.parse_float_lenient(low) is Some(op)
        out.opacity = if op < 0.0: 0.0 else if op > 1.0: 1.0 else: op
      end
      out
    "white-space":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.white_space_pre? = low == "pre" or low == "pre-wrap"
      out
    "visibility":
      low = decl.value.trim.ascii_lowercase
      var out = st
      out.visibility_hidden? = low == "hidden" or low == "collapse"
      out
    _: st
  end
end

fn apply_html_presentational_attrs(doc: Dom.Document, node_id: Int, tag: Text, st: ComputedStyle) : ComputedStyle
  var out = st
  if Dom.attr(doc, node_id, "bgcolor") is Some(bg)
    if Css.parse_color(bg) is Some(c)
      out.bg_color = Some(c)
    end
  end
  if Dom.attr(doc, node_id, "color") is Some(fg)
    if tag == "font"
      if Css.parse_color(fg) is Some(c)
        out.color = c
      end
    end
  end
  if Dom.attr(doc, node_id, "align") is Some(al)
    low = al.trim.ascii_lowercase
    if low == "center"
      out.text_align = AlignTextCenter
      if tag == "table"
        out.margin_left_auto? = true
        out.margin_right_auto? = true
      end
    else if low == "right"
      out.text_align = AlignRight
    else if low == "left"
      out.text_align = AlignLeft
    end
  end
  if tag == "table" or tag == "td" or tag == "th" or tag == "img" or tag == "hr"
    if Dom.attr(doc, node_id, "width") is Some(w_attr)
      w_trim = w_attr.trim
      if w_trim.ends_with?("%")
        if Css.parse_length(w_trim) is Some(len)
          out.width = len
        end
      else if Css.parse_float_lenient(w_trim) is Some(px)
        out.width = Css.LenPx(max_f(px, 0.0))
      else if Css.parse_length(w_trim) is Some(len)
        out.width = len
      end
    end
  end
  if tag == "td" or tag == "th"
    # Check ancestor table cellpadding
    if doc.nodes.get(node_id) is Some(n)
      if n.parent is Some(tr_id)
        if doc.nodes.get(tr_id) is Some(tr_n)
          if tr_n.parent is Some(tbl_id)
            if Dom.tag_of(doc, tbl_id) == Some("table")
              if Dom.attr(doc, tbl_id, "cellpadding") is Some(cp_str)
                if Css.parse_float_lenient(cp_str) is Some(cp)
                  p = max_f(cp, 0.0)
                  out.padding = Edges(top: p, right: p, bottom: p, left: p)
                end
              end
            end
          end
        end
      end
    end
  end
  out
end

fn sort_matched(items: List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration)))) : List(
  ((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))
)
  items.sort_by(fn(item)
    k = item.0
    (k.0, k.2.0, k.2.1, k.2.2, k.3)
  end)
end

fn candidate_rules(tag: Text, classes: List(Text), id_opt: Option(Text), idx: RuleIndex) : List(
  IndexedRule
)
  var out = idx.universal
  if idx.by_tag.get(tag) is Some(list)
    out = out.concat(list)
  end
  for cls in classes
    if idx.by_class.get(cls) is Some(list)
      out = out.concat(list)
    end
  end
  if id_opt is Some(id_name)
    if idx.by_id.get(id_name) is Some(list)
      out = out.concat(list)
    end
  end
  out
end

## Computes cascaded and inherited `ComputedStyle` for every node in `doc`.
fn compute_styles(doc: Dom.Document, author_sheets: List(Css.Stylesheet)) : StyleTree
  var present_tags = Set.empty
  var present_classes = Set.empty
  var present_ids = Set.empty
  var node_tags = []
  var node_classes = []
  var node_ids = []
  for n in doc.nodes
    case n.kind
      Dom.NodeElement(tag: tag, attrs: attrs):
        if not present_tags.has?(tag)
          present_tags = present_tags.add(tag)
        end
        var id_opt = None
        var cls_list = []
        var seen_id = false
        var seen_cls = false
        for (ak, av) in attrs
          if not seen_id and ak == "id"
            seen_id = true
            trimmed = av.trim
            if not trimmed.empty?
              id_opt = Some(trimmed)
              if not present_ids.has?(trimmed)
                present_ids = present_ids.add(trimmed)
              end
            end
          else if not seen_cls and ak == "class"
            seen_cls = true
            cls_list = av.words
            for c in cls_list
              if not present_classes.has?(c)
                present_classes = present_classes.add(c)
              end
            end
          end
          break if seen_id and seen_cls
        end
        node_tags = node_tags.append(Some(tag))
        node_classes = node_classes.append(cls_list)
        node_ids = node_ids.append(id_opt)
      Dom.NodeDocument | Dom.NodeText(text: _) | Dom.NodeComment(text: _):
        node_tags = node_tags.append(None)
        node_classes = node_classes.append([])
        node_ids = node_ids.append(None)
    end
  end

  var all_sheets = [(0, ua_stylesheet())]
  for s in author_sheets
    all_sheets = all_sheets.append((1, s))
  end
  idx = build_rule_index(all_sheets, present_tags, present_classes, present_ids)

  var computed = []
  var anc_classes = []
  var anc_tags = []
  for n in doc.nodes
    parent_style = case n.parent
      Some(pid): computed.get(pid) or default_style()
      None: default_style()
    end
    (my_anc_classes, my_anc_tags) = case n.parent
      None: (Set.empty, Set.empty)
      Some(pid):
        var ac = anc_classes.get(pid) or Set.empty
        for c in (node_classes.get(pid) or [])
          if not ac.has?(c)
            ac = ac.add(c)
          end
        end
        var at = anc_tags.get(pid) or Set.empty
        case node_tags.get(pid)
          Some(Some(pt)):
            if not at.has?(pt)
              at = at.add(pt)
            end
          Some(None) | None: Unit
        end
        (ac, at)
    end
    anc_classes = anc_classes.append(my_anc_classes)
    anc_tags = anc_tags.append(my_anc_tags)

    case n.kind
      Dom.NodeDocument:
        var root_st = default_style()
        root_st.display = DisplayBlock
        computed = computed.append(root_st)
      Dom.NodeText(text: _) | Dom.NodeComment(text: _): computed = computed.append(
        inherit_from(parent_style)
      )
      Dom.NodeElement(tag: tag, attrs: attrs):
        var st = inherit_from(parent_style)
        el_classes = node_classes.get(n.id) or []
        el_id = case node_ids.get(n.id)
          Some(id_v): id_v
          None: None
        end
        cands = candidate_rules(tag, el_classes, el_id, idx)
        var matched = []
        for cand in cands
          var anc_ok = true
          for rc in cand.req_anc_classes
            if not my_anc_classes.has?(rc)
              anc_ok = false
              break
            end
          end
          continue if not anc_ok
          for rt in cand.req_anc_tags
            if not my_anc_tags.has?(rt)
              anc_ok = false
              break
            end
          end
          continue if not anc_ok
          if Selector.matches_complex?(doc, n.id, cand.selector)
            key = (cand.origin, 0, cand.selector.specificity, cand.order)
            matched = matched.append((key, cand.declarations))
          end
        end
        sorted = if matched.size > 1: sort_matched(matched) else: matched

        # Presentational attributes before author rules
        st = apply_html_presentational_attrs(doc, n.id, tag, st)

        # Separate normal vs !important declarations
        var important_decls = []
        for (_, decls) in sorted
          for d in decls
            if d.important?
              important_decls = important_decls.append(d)
            else
              st = apply_declaration(st, parent_style, d)
            end
          end
        end

        # Inline style=""
        var raw_style_opt = None
        for (ak, av) in attrs
          if ak == "style"
            raw_style_opt = Some(av)
            break
          end
        end
        inline_decls = case raw_style_opt
          Some(raw_style): Css.parse_declarations(raw_style)
          None: []
        end
        for d in inline_decls
          if d.important?
            important_decls = important_decls.append(d)
          else
            st = apply_declaration(st, parent_style, d)
          end
        end

        for d in important_decls
          st = apply_declaration(st, parent_style, d)
        end

        computed = computed.append(st)
    end
  end
  StyleTree(styles: computed, rule_count: idx.total)
end

## Looks up the `ComputedStyle` for DOM node `node_id`.
fn style_of(tree: StyleTree, node_id: Int) : ComputedStyle
  tree.styles.get(node_id) or default_style()
end

test "cascade applies specificity, inheritance, inline style, !important, and UA defaults"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, div_id) = Dom.add_element(
    d2,
    body_id,
    "div",
    [("id", "card"), ("class", "box"), ("style", "padding: 12px; color: #333")]
  )
  (d4, p_id) = Dom.add_element(d3, div_id, "p", [("class", "lead")])
  (d5, hidden_id) = Dom.add_element(d4, body_id, "div", [("class", "secret")])

  sheet = Css.parse_stylesheet(
    """
    .box { color: blue; padding: 4px; background: #eee; }
    #card { background-color: white; }
    .lead { color: #ff6600 !important; }
    .secret { display: none; }
    """
  )
  st_tree = compute_styles(d5, [sheet])
  div_st = style_of(st_tree, div_id)
  assert div_st.display == DisplayBlock
  assert div_st.padding.top == 12.0
  assert div_st.bg_color == Some(Css.rgb(255, 255, 255))
  assert div_st.color == Css.rgb(51, 51, 51)
  p_st = style_of(st_tree, p_id)
  assert p_st.color == Css.rgb(255, 102, 0)
  assert style_of(st_tree, hidden_id).display == DisplayNone
end
