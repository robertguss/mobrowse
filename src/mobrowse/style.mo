## CSS cascade, inheritance, User-Agent stylesheet, shorthand expansion, and pre-indexed rule matching.
module Mobrowse.Style
expose Display(..),
FlexDir(..),
JustifyContent(..),
AlignItems(..),
TextAlign(..),
TextTransform(..),
FloatMode(..),
ClearMode(..),
BoxSizing(..),
Edges(..),
ComputedStyle(..),
StyleTree(..),
DocSummary(..),
zero_edges,
default_style,
ua_stylesheet,
analyze_doc,
compute_styles_with_summary,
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
  DisplayGrid
  DisplayInlineGrid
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

## CSS `text-transform`.
enum TextTransform
  TransformNone
  TransformUppercase
  TransformLowercase
  TransformCapitalize
end

## CSS `float`.
enum FloatMode
  FloatNone
  FloatLeft
  FloatRight
end

## CSS `clear`.
enum ClearMode
  ClearNone
  ClearLeft
  ClearRight
  ClearBoth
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
  min_height: Option(Css.Length)
  max_height: Option(Css.Length)
  overflow_hidden?: Bool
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
  flex_wrap?: Bool
  gap: Float
  row_gap: Float
  column_gap: Float
  flex_grow: Float
  flex_shrink: Float
  box_shadow: Option(Css.BoxShadow)
  grid_template_columns: List(Css.GridTrack)
  grid_template_rows: List(Css.GridTrack)
  grid_column: Css.GridPlacement
  grid_row: Css.GridPlacement
  position: Css.Position
  top: Option(Css.Length)
  right: Option(Css.Length)
  bottom: Option(Css.Length)
  left: Option(Css.Length)
  z_index: Option(Int)
  opacity: Float
  white_space_pre?: Bool
  white_space_nowrap?: Bool
  text_transform: TextTransform
  text_overflow_ellipsis?: Bool
  float_mode: FloatMode
  clear_mode: ClearMode
  before_content: Option(Text)
  after_content: Option(Text)
  visibility_hidden?: Bool
  custom_props: Map(Text, Text)
end

## Parallel list of computed styles indexed by `Dom.Node.id`.
struct StyleTree
  styles: List(ComputedStyle)
  rule_count: Int
end

## Precomputed DOM summary and node-level tag/class/id arrays used to prune CSS rules and fast-match selectors.
struct DocSummary
  present_tags: Set(Text)
  present_classes: Set(Text)
  present_ids: Set(Text)
  present_attrs: Set(Text)
  node_tags: List(Option(Text))
  node_classes: List(List(Text))
  node_ids: List(Option(Text))
end

struct IndexedRule
  origin: Int
  order: Int
  selector: Css.ComplexSelector
  declarations: List(Css.Declaration)
  req_anc_classes: List(Text)
  req_anc_tags: List(Text)
  has_custom?: Bool
  has_important?: Bool
  pseudo_elem: Option(Text)
end

struct RuleIndex
  by_id: Map(Text, List(IndexedRule))
  by_class: Map(Text, List(IndexedRule))
  by_tag: Map(Text, List(IndexedRule))
  by_attr: Map(Text, List(IndexedRule))
  universal: List(IndexedRule)
  pseudo_by_id: Map(Text, List(IndexedRule))
  pseudo_by_class: Map(Text, List(IndexedRule))
  pseudo_by_tag: Map(Text, List(IndexedRule))
  pseudo_universal: List(IndexedRule)
  has_pseudo_rules?: Bool
  used_anc_classes: Set(Text)
  used_anc_tags: Set(Text)
  not_cache: Map(Text, List(Css.ComplexSelector))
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
    min_height: None,
    max_height: None,
    overflow_hidden?: false,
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
    flex_wrap?: false,
    gap: 0.0,
    row_gap: 0.0,
    column_gap: 0.0,
    flex_grow: 0.0,
    flex_shrink: 1.0,
    box_shadow: None,
    grid_template_columns: [],
    grid_template_rows: [],
    grid_column: Css.default_grid_placement(),
    grid_row: Css.default_grid_placement(),
    position: Css.PosStatic,
    top: None,
    right: None,
    bottom: None,
    left: None,
    z_index: None,
    opacity: 1.0,
    white_space_pre?: false,
    white_space_nowrap?: false,
    text_transform: TransformNone,
    text_overflow_ellipsis?: false,
    float_mode: FloatNone,
    clear_mode: ClearNone,
    before_content: None,
    after_content: None,
    visibility_hidden?: false,
    custom_props: {}
  )
end

base_default_style = default_style()

fn inherit_from(parent: ComputedStyle) : ComputedStyle
  var st = base_default_style
  st.color = parent.color
  st.font_size = parent.font_size
  st.line_height = parent.line_height
  st.bold? = parent.bold?
  st.italic? = parent.italic?
  st.underline? = parent.underline?
  st.monospace? = parent.monospace?
  st.text_align = parent.text_align
  st.text_transform = parent.text_transform
  st.white_space_pre? = parent.white_space_pre?
  st.white_space_nowrap? = parent.white_space_nowrap?
  st.visibility_hidden? = parent.visibility_hidden?
  st.custom_props = parent.custom_props
  st
end

fn ua_tag_sel(tag: Text) : Css.ComplexSelector
  Css.ComplexSelector(
    parts: [
      (
        None,
        Css.SimpleSelector(
          tag: Some(tag),
          id: None,
          classes: [],
          attrs: [],
          pseudos: [],
          pseudo_element?: false,
          pseudo_elem: None
        )
      )
    ],
    specificity: (0, 0, 1)
  )
end

fn ua_rule(sels: List(Css.ComplexSelector), props: List((Text, Text))) : Css.Rule
  decls = props.map(fn(kv) Css.Declaration(property: kv.0, value: kv.1, important?: false) end)
  Css.Rule(selectors: sels, declarations: decls)
end

fn ua_tags_rule(tags: List(Text), props: List((Text, Text))) : Css.Rule
  ua_rule(tags.map(ua_tag_sel), props)
end

## Built-in User-Agent stylesheet providing standard HTML element layout and typography defaults.
fn ua_stylesheet() : Css.Stylesheet
  hidden_sel = Css.ComplexSelector(
    parts: [
      (
        None,
        Css.SimpleSelector(
          tag: None,
          id: None,
          classes: [],
          attrs: [Css.AttrSelector(name: "hidden", op: Css.AttrExists, value: "")],
          pseudos: [],
          pseudo_element?: false,
          pseudo_elem: None
        )
      )
    ],
    specificity: (0, 1, 0)
  )
  hide_tags = ["head", "script", "style", "meta", "link", "title", "noscript", "template"].map(
    ua_tag_sel
  ).append(hidden_sel)
  Css.Stylesheet(
    rules: [
      ua_tags_rule(
        [
          "html",
          "body",
          "div",
          "section",
          "article",
          "main",
          "header",
          "footer",
          "nav",
          "aside",
          "p",
          "blockquote",
          "figure",
          "figcaption",
          "form",
          "fieldset",
          "dl",
          "dt",
          "dd",
          "h1",
          "h2",
          "h3",
          "h4",
          "h5",
          "h6",
          "ul",
          "ol",
          "pre",
          "hr",
          "address",
          "center"
        ],
        [("display", "block")]
      ),
      ua_rule(hide_tags, [("display", "none")]),
      ua_tags_rule(
        ["body"],
        [("margin", "8px"), ("color", "#111827"), ("font-size", "16px"), ("line-height", "1.45")]
      ),
      ua_tags_rule(
        ["h1"],
        [("font-size", "30px"), ("font-weight", "bold"), ("margin", "14px 0 10px 0")]
      ),
      ua_tags_rule(
        ["h2"],
        [("font-size", "24px"), ("font-weight", "bold"), ("margin", "12px 0 8px 0")]
      ),
      ua_tags_rule(
        ["h3"],
        [("font-size", "19px"), ("font-weight", "bold"), ("margin", "10px 0 6px 0")]
      ),
      ua_tags_rule(
        ["h4", "h5", "h6"],
        [("font-size", "16px"), ("font-weight", "bold"), ("margin", "8px 0 4px 0")]
      ),
      ua_tags_rule(["p"], [("margin", "8px 0")]),
      ua_tags_rule(["a"], [("color", "#0b57d0"), ("text-decoration", "underline")]),
      ua_tags_rule(["strong", "b"], [("font-weight", "bold")]),
      ua_tags_rule(["em", "i"], [("font-style", "italic")]),
      ua_tags_rule(["code", "pre", "kbd", "samp", "tt"], [("font-family", "monospace")]),
      ua_tags_rule(
        ["pre"],
        [
          ("white-space", "pre"),
          ("background-color", "#f3f4f6"),
          ("padding", "10px"),
          ("border-radius", "6px"),
          ("margin", "10px 0")
        ]
      ),
      ua_tags_rule(
        ["code"],
        [("background-color", "#f3f4f6"), ("padding", "1px 4px"), ("border-radius", "3px")]
      ),
      ua_tags_rule(
        ["blockquote"],
        [
          ("margin", "10px 0 10px 18px"),
          ("padding", "4px 0 4px 12px"),
          ("border-left", "3px solid #cbd5e1"),
          ("color", "#475569")
        ]
      ),
      ua_tags_rule(["ul", "ol"], [("margin", "8px 0"), ("padding-left", "24px")]),
      ua_tags_rule(["li"], [("display", "list-item"), ("margin", "3px 0")]),
      ua_tags_rule(["hr"], [("border-top", "1px solid #d1d5db"), ("margin", "12px 0")]),
      ua_tags_rule(["table"], [("display", "table")]),
      ua_tags_rule(["tr"], [("display", "table-row")]),
      ua_tags_rule(["td", "th"], [("display", "table-cell"), ("padding", "2px 4px")]),
      ua_tags_rule(["th"], [("font-weight", "bold")]),
      ua_tags_rule(
        ["button", "input", "textarea", "select"],
        [("display", "inline-block"), ("font-size", "14px")]
      ),
      ua_tags_rule(["center"], [("text-align", "center")])
    ]
  )
end

fn supported_pseudo?(p: Text) : Bool
  case p
    "root" | "first-child" | "last-child" | "only-child" | "empty" | "link" | "any-link" | "checked" | "disabled": true
    _: p.starts_with?("nth-child(") or
      p.starts_with?("not(") or
      p.starts_with?("is(") or
      p.starts_with?("where(")
  end
end

fn parse_css_content(val: Text) : Option(Text)
  t = val.trim
  low = t.ascii_lowercase
  return None if t.empty? or low == "none" or low == "normal"
  bs = t.bytes
  n = bs.size
  var pieces = []
  var i = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 32 or b == 9 or b == 10 or b == 13
      i += 1
    else if b == 34 or b == 39
      q = b
      i += 1
      var seg = []
      var seg_start = i
      while i < n
        c = (bs.get(i) or 0).to_int
        if c == 92 and i + 1 < n
          if i > seg_start
            seg = seg.append(bs.slice(seg_start, i).decode_utf8 or "")
          end
          nxt = (bs.get(i + 1) or 0).to_int
          if nxt == 97 or nxt == 65 or nxt == 110
            seg = seg.append(" ")
          else
            seg = seg.append(bs.slice(i + 1, i + 2).decode_utf8 or "")
          end
          i += 2
          seg_start = i
          continue
        end
        if c == q
          if i > seg_start
            seg = seg.append(bs.slice(seg_start, i).decode_utf8 or "")
          end
          i += 1
          break
        end
        i += 1
      end
      pieces = pieces.append(seg.join(""))
    else
      return None
    end
  end
  joined = pieces.join("")
  if joined.empty?: None else: Some(joined)
end

fn selector_possible?(
  sel: Css.ComplexSelector,
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text),
  present_attrs: Set(Text)
) : Bool
  last_idx = sel.parts.size - 1
  for (idx, (_, s)) in sel.parts.enumerate
    if s.pseudo_element?
      return false if idx != last_idx
      case s.pseudo_elem
        Some("before") | Some("after"): Unit
        Some(_) | None: return false
      end
    end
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
    for a in s.attrs
      return false if not present_attrs.has?(a.name)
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
  present_ids: Set(Text),
  present_attrs: Set(Text)
) : RuleIndex
  var by_id = {}
  var by_class = {}
  var by_tag = {}
  var by_attr = {}
  var universal = []
  var p_by_id = {}
  var p_by_class = {}
  var p_by_tag = {}
  var p_universal = []
  var has_pseudo? = false
  var used_anc_classes = Set.empty
  var used_anc_tags = Set.empty
  var not_cache = {}
  var order = 0
  var total = 0
  for (origin, sheet) in sheets
    for rule in sheet.rules
      continue if rule.declarations.empty?
      var r_custom? = false
      var r_imp? = false
      var has_useful_content? = false
      for d in rule.declarations
        if d.property.starts_with?("--")
          r_custom? = true
        end
        if d.important?
          r_imp? = true
        end
        if d.property == "content"
          if d.value.contains?("var(") or
            d.value.contains?("VAR(") or
            parse_css_content(d.value) is Some(_)
            has_useful_content? = true
          end
        end
      end
      for sel in rule.selectors
        continue if sel.parts.empty?
        (_, last_simple) = case sel.parts.last
          Some(p): p
          None: break
        end
        is_pseudo_rule? = last_simple.pseudo_element?
        if is_pseudo_rule?
          continue if not has_useful_content?
          case last_simple.pseudo_elem
            Some("before") | Some("after"): Unit
            Some(_) | None: continue
          end
        end
        total += 1
        continue if not selector_possible?(
          sel,
          present_tags,
          present_classes,
          present_ids,
          present_attrs
        )
        (req_cls, req_tags) = ancestor_requirements(sel.parts)
        for rc in req_cls
          if not used_anc_classes.has?(rc)
            used_anc_classes = used_anc_classes.add(rc)
          end
        end
        for rt in req_tags
          if not used_anc_tags.has?(rt)
            used_anc_tags = used_anc_tags.add(rt)
          end
        end
        for (_, sp) in sel.parts
          for p in sp.pseudos
            if (p.starts_with?("not(") or p.starts_with?("is(") or p.starts_with?("where(")) and
              p.ends_with?(")") and
              not not_cache.has?(p)
              pbs = p.bytes
              pref_len = if p.starts_with?("is(")
                3
              else if p.starts_with?("where(")
                6
              else
                4
              end
              inner = (pbs.slice(pref_len, pbs.size - 1).decode_utf8 or "").trim
              not_cache = not_cache.set(p, Css.parse_selector_list(inner))
            end
          end
        end
        entry = IndexedRule(
          origin: origin,
          order: order,
          selector: sel,
          declarations: rule.declarations,
          req_anc_classes: req_cls,
          req_anc_tags: req_tags,
          has_custom?: r_custom?,
          has_important?: r_imp?,
          pseudo_elem: if is_pseudo_rule?: last_simple.pseudo_elem else: None
        )
        order += 1
        if is_pseudo_rule?
          has_pseudo? = true
          case last_simple.id
            Some(id_name): p_by_id = p_by_id.update(id_name, [], fn(prev) prev.append(entry) end)
            None:
              case last_simple.classes.first
                Some(cls_name): p_by_class = p_by_class.update(
                  cls_name,
                  [],
                  fn(prev) prev.append(entry) end
                )
                None:
                  case last_simple.tag
                    Some(tag_name) if tag_name != "*": p_by_tag = p_by_tag.update(
                      tag_name,
                      [],
                      fn(prev) prev.append(entry) end
                    )
                    Some(_) | None: p_universal = p_universal.append(entry)
                  end
              end
          end
        else
          case last_simple.id
            Some(id_name): by_id = by_id.update(id_name, [], fn(prev) prev.append(entry) end)
            None:
              case last_simple.classes.first
                Some(cls_name): by_class = by_class.update(
                  cls_name,
                  [],
                  fn(prev) prev.append(entry) end
                )
                None:
                  case last_simple.tag
                    Some(tag_name) if tag_name != "*": by_tag = by_tag.update(
                      tag_name,
                      [],
                      fn(prev) prev.append(entry) end
                    )
                    Some(_) | None:
                      case last_simple.attrs.first
                        Some(a): by_attr = by_attr.update(
                          a.name,
                          [],
                          fn(prev) prev.append(entry) end
                        )
                        None:
                          if last_simple.pseudos.contains?("root")
                            by_tag = by_tag.update("html", [], fn(prev) prev.append(entry) end)
                          else
                            universal = universal.append(entry)
                          end
                      end
                  end
              end
          end
        end
      end
    end
  end
  RuleIndex(
    by_id: by_id,
    by_class: by_class,
    by_tag: by_tag,
    by_attr: by_attr,
    universal: universal,
    pseudo_by_id: p_by_id,
    pseudo_by_class: p_by_class,
    pseudo_by_tag: p_by_tag,
    pseudo_universal: p_universal,
    has_pseudo_rules?: has_pseudo?,
    used_anc_classes: used_anc_classes,
    used_anc_tags: used_anc_tags,
    not_cache: not_cache,
    total: total
  )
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
    Css.LenCalc(expr): Css.eval_calc(expr, None, font_size)
  end
end

fn parse_px_or_zero(tok: Text, font_size: Float) : Float
  case Css.parse_length(tok)
    Some(len): resolve_px(len, font_size) or 0.0
    None: 0.0
  end
end

fn slice_text(bs: Bytes, from: Int, to: Int) : Text
  return "" if to <= from
  bs.slice(from, to).decode_utf8 or ""
end

fn split_first_top_comma(raw: Text) : (Text, Option(Text))
  bs = raw.bytes
  n = bs.size
  var i = 0
  var paren_depth = 0
  var quote = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    if quote != 0
      if b == 92 and i + 1 < n
        i += 2
        continue
      end
      if b == quote
        quote = 0
      end
    else if b == 34 or b == 39
      quote = b
    else if b == 40
      paren_depth += 1
    else if b == 41 and paren_depth > 0
      paren_depth -= 1
    else if b == 44 and paren_depth == 0
      left = slice_text(bs, 0, i).trim
      right = slice_text(bs, i + 1, n).trim
      return (left, Some(right))
    end
    i += 1
  end
  (raw.trim, None)
end

fn resolve_vars(raw: Text, props: Map(Text, Text), visited: Set(Text), depth: Int) : Option(Text)
  return Some(raw) if not raw.contains?("var(") and not raw.contains?("VAR(")
  return None if depth > 16
  bs = raw.bytes
  n = bs.size
  var parts = []
  var last = 0
  var i = 0
  while i + 4 <= n
    b0 = (bs.get(i) or 0).to_int
    if (b0 == 118 or b0 == 86) and slice_text(bs, i, i + 4).ascii_lowercase == "var("
      if i > last
        parts = parts.append(slice_text(bs, last, i))
      end
      var j = i + 4
      var pdepth = 1
      var quote = 0
      while j < n and pdepth > 0
        c = (bs.get(j) or 0).to_int
        if quote != 0
          if c == 92 and j + 1 < n
            j += 2
            continue
          end
          if c == quote
            quote = 0
          end
        else if c == 34 or c == 39
          quote = c
        else if c == 40
          pdepth += 1
        else if c == 41
          pdepth -= 1
          break if pdepth == 0
        end
        j += 1
      end
      return None if pdepth != 0
      inner = slice_text(bs, i + 4, j)
      (name, fb_opt) = split_first_top_comma(inner)
      return None if not name.starts_with?("--")

      var resolved_opt = None
      if not visited.has?(name)
        if props.get(name) is Some(prop_val)
          pt = prop_val.trim
          if not pt.empty? and pt.ascii_lowercase != "initial"
            resolved_opt = resolve_vars(pt, props, visited.add(name), depth + 1)
          end
        end
      end
      final_piece = case resolved_opt
        Some(v): v
        None:
          case fb_opt
            Some(fb): try resolve_vars(fb, props, visited, depth + 1)
            None: return None
          end
      end
      parts = parts.append(final_piece)
      i = j + 1
      last = i
    else
      i += 1
    end
  end
  return Some(raw) if last == 0
  if last < n
    parts = parts.append(slice_text(bs, last, n))
  end
  Some(parts.join(""))
end

fn parse_edge_box(val: Text, font_size: Float) : (Edges, Bool, Bool)
  ws = Css.split_ws_top_level(val)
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
  for tok in Css.split_ws_top_level(val)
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

fn parse_inset_len(tok: Text) : Option(Option(Css.Length))
  low = tok.trim.ascii_lowercase
  return Some(None) if low == "auto"
  case Css.parse_length(low)
    Some(l): Some(Some(l))
    None: None
  end
end

fn update_grid_line_start(cur: Css.GridPlacement, val: Text) : Css.GridPlacement
  case Css.parse_grid_placement(val)
    Some(gp):
      var out = cur
      out.start = gp.start
      if gp.start is None and gp.span > 1
        out.span = gp.span
      end
      out
    None: cur
  end
end

fn update_grid_line_end(cur: Css.GridPlacement, val: Text) : Css.GridPlacement
  case Css.parse_grid_placement(val)
    Some(gp):
      var out = cur
      out.end_line = gp.start
      if gp.span > 1
        out.span = gp.span
      else if out.start is Some(s) and gp.start is Some(e) and s > 0 and e > s
        out.span = e - s
      end
      out
    None: cur
  end
end

fn apply_typography_decl(st: ComputedStyle, parent: ComputedStyle, val: Text, prop: Text) : ComputedStyle
  var out = st
  case prop
    "font-size":
      low = val.ascii_lowercase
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
              Some(Css.LenCalc(expr)):
                if Css.eval_calc(expr, Some(parent.font_size), parent.font_size) is Some(px)
                  out.font_size = max_f(px, 8.0)
                end
              Some(len): out.font_size = max_f(
                resolve_px(len, parent.font_size) or out.font_size,
                8.0
              )
              None: Unit
            end
        end
      end
    "line-height":
      low = val.ascii_lowercase
      if low == "inherit"
        out.line_height = parent.line_height
      else if low == "normal"
        out.line_height = 1.4
      else if Css.parse_float_lenient(low) is Some(mult)
        out.line_height = max_f(mult, 0.9)
      else if Css.parse_length(low) is Some(len)
        has_len_unit? = low.contains?("px") or
          low.contains?("rem") or
          low.contains?("em") or
          low.contains?("%") or
          low.contains?("pt")
        case len
          Css.LenCalc(expr) if not has_len_unit?:
            if Css.eval_calc(expr, None, out.font_size) is Some(mult)
              out.line_height = max_f(mult, 0.9)
            end
          Css.LenCalc(_) | Css.LenPx(_) | Css.LenEm(_) | Css.LenRem(_) | Css.LenPercent(_) | Css
            .LenAuto:
            px = resolve_px(len, out.font_size) or (out.font_size * 1.4)
            out.line_height = max_f(px / max_f(out.font_size, 1.0), 0.9)
        end
      end
    "font-weight":
      low = val.ascii_lowercase
      if low == "bold" or low == "bolder"
        out.bold? = true
      else if low == "normal" or low == "lighter"
        out.bold? = false
      else if Css.parse_float_lenient(low) is Some(w)
        out.bold? = w >= 600.0
      end
    "font-style":
      low = val.ascii_lowercase
      out.italic? = low == "italic" or low == "oblique"
    "font-family":
      low = val.ascii_lowercase
      out.monospace? = low.contains?("mono") or
        low.contains?("courier") or
        low.contains?("consolas")
    "text-decoration" | "text-decoration-line":
      low = val.ascii_lowercase
      if low.contains?("underline")
        out.underline? = true
      else if low == "none"
        out.underline? = false
      end
    "text-align":
      low = val.ascii_lowercase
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
    "text-transform":
      low = val.ascii_lowercase
      if low == "inherit"
        out.text_transform = parent.text_transform
      else
        out.text_transform = case low
          "uppercase": TransformUppercase
          "lowercase": TransformLowercase
          "capitalize": TransformCapitalize
          "none": TransformNone
          _: out.text_transform
        end
      end
    "text-overflow":
      low = val.ascii_lowercase
      out.text_overflow_ellipsis? = low == "ellipsis"
    _: Unit
  end
  out
end

fn apply_spacing_border_decl(st: ComputedStyle, val: Text, prop: Text) : ComputedStyle
  var out = st
  case prop
    "margin":
      (m, la, ra) = parse_edge_box(val, out.font_size)
      out.margin = m
      out.margin_left_auto? = la
      out.margin_right_auto? = ra
    "margin-top" | "margin-block-start": out.margin.top = parse_px_or_zero(val, out.font_size)
    "margin-right" | "margin-inline-end":
      low = val.ascii_lowercase
      if low == "auto"
        out.margin_right_auto? = true
      else
        out.margin_right_auto? = false
        out.margin.right = parse_px_or_zero(val, out.font_size)
      end
    "margin-bottom" | "margin-block-end": out.margin.bottom = parse_px_or_zero(val, out.font_size)
    "margin-left" | "margin-inline-start":
      low = val.ascii_lowercase
      if low == "auto"
        out.margin_left_auto? = true
      else
        out.margin_left_auto? = false
        out.margin.left = parse_px_or_zero(val, out.font_size)
      end
    "margin-inline":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        w0 = (ws.get(0) or "0").ascii_lowercase
        if w0 == "auto"
          out.margin_left_auto? = true
          out.margin_right_auto? = true
        else
          px = parse_px_or_zero(w0, out.font_size)
          out.margin_left_auto? = false
          out.margin_right_auto? = false
          out.margin.left = px
          out.margin.right = px
        end
      else if ws.size >= 2
        w0 = (ws.get(0) or "0").ascii_lowercase
        w1 = (ws.get(1) or "0").ascii_lowercase
        out.margin_left_auto? = w0 == "auto"
        out.margin.left = if w0 == "auto": 0.0 else: parse_px_or_zero(w0, out.font_size)
        out.margin_right_auto? = w1 == "auto"
        out.margin.right = if w1 == "auto": 0.0 else: parse_px_or_zero(w1, out.font_size)
      end
    "margin-block":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        px = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.margin.top = px
        out.margin.bottom = px
      else if ws.size >= 2
        out.margin.top = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.margin.bottom = parse_px_or_zero(ws.get(1) or "0", out.font_size)
      end
    "padding":
      (p, _, _) = parse_edge_box(val, out.font_size)
      out.padding = p
    "padding-top" | "padding-block-start": out.padding.top = parse_px_or_zero(val, out.font_size)
    "padding-right" | "padding-inline-end": out.padding.right = parse_px_or_zero(val, out.font_size)
    "padding-bottom" | "padding-block-end": out.padding.bottom = parse_px_or_zero(
      val,
      out.font_size
    )
    "padding-left" | "padding-inline-start": out.padding.left = parse_px_or_zero(val, out.font_size)
    "padding-inline":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        px = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.padding.left = px
        out.padding.right = px
      else if ws.size >= 2
        out.padding.left = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.padding.right = parse_px_or_zero(ws.get(1) or "0", out.font_size)
      end
    "padding-block":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        px = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.padding.top = px
        out.padding.bottom = px
      else if ws.size >= 2
        out.padding.top = parse_px_or_zero(ws.get(0) or "0", out.font_size)
        out.padding.bottom = parse_px_or_zero(ws.get(1) or "0", out.font_size)
      end
    "border":
      (bw, bc) = parse_border_shorthand(val, out.font_size)
      out.border_width = Edges(top: bw, right: bw, bottom: bw, left: bw)
      if bc is Some(c)
        out.border_color = c
      end
    "border-top":
      (bw, bc) = parse_border_shorthand(val, out.font_size)
      out.border_width.top = bw
      if bc is Some(c)
        out.border_color = c
      end
    "border-right":
      (bw, bc) = parse_border_shorthand(val, out.font_size)
      out.border_width.right = bw
      if bc is Some(c)
        out.border_color = c
      end
    "border-bottom":
      (bw, bc) = parse_border_shorthand(val, out.font_size)
      out.border_width.bottom = bw
      if bc is Some(c)
        out.border_color = c
      end
    "border-left":
      (bw, bc) = parse_border_shorthand(val, out.font_size)
      out.border_width.left = bw
      if bc is Some(c)
        out.border_color = c
      end
    "border-color":
      if Css.parse_color(val) is Some(c)
        out.border_color = c
      end
    "border-width":
      (bw, _, _) = parse_edge_box(val, out.font_size)
      out.border_width = bw
    "border-top-width": out.border_width.top = parse_px_or_zero(val, out.font_size)
    "border-right-width": out.border_width.right = parse_px_or_zero(val, out.font_size)
    "border-bottom-width": out.border_width.bottom = parse_px_or_zero(val, out.font_size)
    "border-left-width": out.border_width.left = parse_px_or_zero(val, out.font_size)
    "border-radius": out.border_radius = max_f(
      parse_px_or_zero(Css.split_ws_top_level(val).first or "0", out.font_size),
      0.0
    )
    _: Unit
  end
  out
end

fn apply_grid_position_decl(st: ComputedStyle, val: Text, prop: Text) : ComputedStyle
  var out = st
  case prop
    "gap" | "grid-gap":
      ws = Css.split_ws_top_level(val)
      if ws.size >= 2
        rg = max_f(parse_px_or_zero(ws.get(0) or "0", out.font_size), 0.0)
        cg = max_f(parse_px_or_zero(ws.get(1) or "0", out.font_size), 0.0)
        out.row_gap = rg
        out.column_gap = cg
        out.gap = cg
      else if ws.size == 1
        g = max_f(parse_px_or_zero(ws.get(0) or "0", out.font_size), 0.0)
        out.row_gap = g
        out.column_gap = g
        out.gap = g
      end
    "row-gap" | "grid-row-gap": out.row_gap = max_f(
      parse_px_or_zero(Css.split_ws_top_level(val).first or "0", out.font_size),
      0.0
    )
    "column-gap" | "grid-column-gap":
      cg = max_f(parse_px_or_zero(Css.split_ws_top_level(val).first or "0", out.font_size), 0.0)
      out.column_gap = cg
      out.gap = cg
    "grid-template-columns": out.grid_template_columns = Css.parse_grid_tracks(val)
    "grid-template-rows": out.grid_template_rows = Css.parse_grid_tracks(val)
    "grid-column":
      if Css.parse_grid_placement(val) is Some(gp)
        out.grid_column = gp
      end
    "grid-column-start": out.grid_column = update_grid_line_start(out.grid_column, val)
    "grid-column-end": out.grid_column = update_grid_line_end(out.grid_column, val)
    "grid-row":
      if Css.parse_grid_placement(val) is Some(gp)
        out.grid_row = gp
      end
    "grid-row-start": out.grid_row = update_grid_line_start(out.grid_row, val)
    "grid-row-end": out.grid_row = update_grid_line_end(out.grid_row, val)
    "position":
      if Css.parse_position(val) is Some(pos)
        out.position = pos
      end
    "top":
      if parse_inset_len(val) is Some(lopt)
        out.top = lopt
      end
    "right":
      if parse_inset_len(val) is Some(lopt)
        out.right = lopt
      end
    "bottom":
      if parse_inset_len(val) is Some(lopt)
        out.bottom = lopt
      end
    "left":
      if parse_inset_len(val) is Some(lopt)
        out.left = lopt
      end
    "inset":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        if parse_inset_len(ws.get(0) or "") is Some(lopt)
          out.top = lopt
          out.right = lopt
          out.bottom = lopt
          out.left = lopt
        end
      else if ws.size == 2
        if parse_inset_len(ws.get(0) or "") is Some(tb)
          out.top = tb
          out.bottom = tb
        end
        if parse_inset_len(ws.get(1) or "") is Some(lr)
          out.left = lr
          out.right = lr
        end
      else if ws.size == 3
        if parse_inset_len(ws.get(0) or "") is Some(t)
          out.top = t
        end
        if parse_inset_len(ws.get(1) or "") is Some(lr)
          out.left = lr
          out.right = lr
        end
        if parse_inset_len(ws.get(2) or "") is Some(b)
          out.bottom = b
        end
      else if ws.size >= 4
        if parse_inset_len(ws.get(0) or "") is Some(t)
          out.top = t
        end
        if parse_inset_len(ws.get(1) or "") is Some(r)
          out.right = r
        end
        if parse_inset_len(ws.get(2) or "") is Some(b)
          out.bottom = b
        end
        if parse_inset_len(ws.get(3) or "") is Some(l)
          out.left = l
        end
      end
    "inset-inline":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        if parse_inset_len(ws.get(0) or "") is Some(lopt)
          out.left = lopt
          out.right = lopt
        end
      else if ws.size >= 2
        if parse_inset_len(ws.get(0) or "") is Some(l)
          out.left = l
        end
        if parse_inset_len(ws.get(1) or "") is Some(r)
          out.right = r
        end
      end
    "inset-block":
      ws = Css.split_ws_top_level(val)
      if ws.size == 1
        if parse_inset_len(ws.get(0) or "") is Some(lopt)
          out.top = lopt
          out.bottom = lopt
        end
      else if ws.size >= 2
        if parse_inset_len(ws.get(0) or "") is Some(t)
          out.top = t
        end
        if parse_inset_len(ws.get(1) or "") is Some(b)
          out.bottom = b
        end
      end
    "z-index":
      if Css.parse_z_index(val) is Some(zi)
        out.z_index = zi
      end
    _: Unit
  end
  out
end

fn apply_declaration(st: ComputedStyle, parent: ComputedStyle, decl: Css.Declaration) : ComputedStyle
  raw_val = decl.value.trim
  val = if raw_val.contains?("(") and (raw_val.contains?("var(") or raw_val.contains?("VAR("))
    case resolve_vars(raw_val, st.custom_props, Set.empty, 0)
      Some(resolved): resolved.trim
      None: return st
    end
  else
    raw_val
  end

  prop = decl.property
  var out = st
  case prop
    "display":
      out.display = case val.ascii_lowercase
        "block": DisplayBlock
        "inline": DisplayInline
        "inline-block": DisplayInlineBlock
        "flex" | "inline-flex": DisplayFlex
        "grid": DisplayGrid
        "inline-grid": DisplayInlineGrid
        "table": DisplayTable
        "table-row": DisplayTableRow
        "table-cell": DisplayTableCell
        "list-item": DisplayListItem
        "none": DisplayNone
        _: out.display
      end
      return out
    "color":
      if val.ascii_lowercase == "inherit"
        out.color = parent.color
      else if Css.parse_color(val) is Some(c)
        out.color = c
      end
      return out
    "margin" | "margin-top" | "margin-block-start" | "margin-right" | "margin-inline-end" | "margin-bottom" | "margin-block-end" | "margin-left" | "margin-inline-start" | "margin-inline" | "margin-block" | "padding" | "padding-top" | "padding-block-start" | "padding-right" | "padding-inline-end" | "padding-bottom" | "padding-block-end" | "padding-left" | "padding-inline-start" | "padding-inline" | "padding-block" | "border" | "border-top" | "border-right" | "border-bottom" | "border-left" | "border-color" | "border-width" | "border-top-width" | "border-right-width" | "border-bottom-width" | "border-left-width" | "border-radius": return apply_spacing_border_decl(
      st,
      val,
      prop
    )
    "font-size" | "line-height" | "font-weight" | "font-style" | "font-family" | "text-decoration" | "text-decoration-line" | "text-align" | "text-transform" | "text-overflow": return apply_typography_decl(
      st,
      parent,
      val,
      prop
    )
    "gap" | "grid-gap" | "row-gap" | "grid-row-gap" | "column-gap" | "grid-column-gap" | "grid-template-columns" | "grid-template-rows" | "grid-column" | "grid-column-start" | "grid-column-end" | "grid-row" | "grid-row-start" | "grid-row-end" | "position" | "top" | "right" | "bottom" | "left" | "inset" | "inset-inline" | "inset-block" | "z-index": return apply_grid_position_decl(
      st,
      val,
      prop
    )
    "background-color":
      if val.ascii_lowercase == "inherit"
        out.bg_color = parent.bg_color
      else if Css.parse_color(val) is Some(c)
        out.bg_color = if c.a == 0: None else: Some(c)
      end
    "background":
      low = val.ascii_lowercase
      if low == "none" or low == "transparent"
        out.bg_color = None
      else if Css.parse_color(val) is Some(c)
        out.bg_color = if c.a == 0: None else: Some(c)
      else
        for tok in Css.split_ws_top_level(val)
          if Css.parse_color(tok) is Some(c)
            out.bg_color = if c.a == 0: None else: Some(c)
            break
          end
        end
      end
    "box-sizing": out.box_sizing = if val.ascii_lowercase == "border-box": BorderBox else: ContentBox
    "width":
      if Css.parse_length(val.ascii_lowercase) is Some(len)
        out.width = len
      end
    "height":
      if Css.parse_length(val.ascii_lowercase) is Some(len)
        out.height = len
      end
    "min-width":
      low = val.ascii_lowercase
      if low == "0" or low == "auto" or low == "none"
        out.min_width = None
      else if Css.parse_length(low) is Some(len)
        out.min_width = Some(len)
      end
    "max-width":
      low = val.ascii_lowercase
      if low == "none"
        out.max_width = None
      else if Css.parse_length(low) is Some(len)
        out.max_width = Some(len)
      end
    "min-height":
      low = val.ascii_lowercase
      if low == "0" or low == "auto" or low == "none"
        out.min_height = None
      else if Css.parse_length(low) is Some(len)
        out.min_height = Some(len)
      end
    "max-height":
      low = val.ascii_lowercase
      if low == "none"
        out.max_height = None
      else if Css.parse_length(low) is Some(len)
        out.max_height = Some(len)
      end
    "overflow" | "overflow-x" | "overflow-y":
      low = val.ascii_lowercase
      out.overflow_hidden? = low == "hidden" or low == "clip" or low == "scroll" or low == "auto"
    "box-shadow": out.box_shadow = Css.parse_box_shadow(val, out.font_size)
    "flex-direction":
      low = val.ascii_lowercase
      out.flex_dir = if low == "column" or low == "column-reverse": FlexColumn else: FlexRow
    "flex-wrap":
      low = val.ascii_lowercase
      out.flex_wrap? = low == "wrap" or low == "wrap-reverse"
    "justify-content": out.justify_content = case val.ascii_lowercase
      "center": JustifyCenter
      "flex-end" | "end" | "right": JustifyEnd
      "space-between": JustifySpaceBetween
      "space-around" | "space-evenly": JustifySpaceAround
      _: JustifyStart
    end
    "align-items": out.align_items = case val.ascii_lowercase
      "center": AlignCenter
      "flex-start" | "start": AlignStart
      "flex-end" | "end": AlignEnd
      "stretch": AlignStretch
      _: out.align_items
    end
    "flex-grow":
      if Css.parse_float_lenient(val.ascii_lowercase) is Some(g)
        out.flex_grow = max_f(g, 0.0)
      end
    "flex-shrink":
      if Css.parse_float_lenient(val.ascii_lowercase) is Some(s)
        out.flex_shrink = max_f(s, 0.0)
      end
    "flex":
      low = val.ascii_lowercase
      if low == "none"
        out.flex_grow = 0.0
        out.flex_shrink = 0.0
      else if Css.parse_float_lenient(Css.split_ws_top_level(val).first or "") is Some(g)
        out.flex_grow = max_f(g, 0.0)
      end
    "opacity":
      if Css.parse_float_lenient(val.ascii_lowercase) is Some(op)
        out.opacity = if op < 0.0: 0.0 else if op > 1.0: 1.0 else: op
      end
    "float": out.float_mode = case val.ascii_lowercase
      "left": FloatLeft
      "right": FloatRight
      "none": FloatNone
      _: out.float_mode
    end
    "clear": out.clear_mode = case val.ascii_lowercase
      "left": ClearLeft
      "right": ClearRight
      "both": ClearBoth
      "none": ClearNone
      _: out.clear_mode
    end
    "white-space":
      low = val.ascii_lowercase
      if low == "pre" or low == "pre-wrap"
        out.white_space_pre? = true
        out.white_space_nowrap? = false
      else if low == "nowrap"
        out.white_space_pre? = false
        out.white_space_nowrap? = true
      else if low == "normal"
        out.white_space_pre? = false
        out.white_space_nowrap? = false
      end
    "visibility":
      low = val.ascii_lowercase
      out.visibility_hidden? = low == "hidden" or low == "collapse"
    _: Unit
  end
  out
end

fn attr_in_list(attrs: List((Text, Text)), name: Text) : Option(Text)
  for (ak, av) in attrs
    return Some(av) if ak == name
  end
  None
end

fn node_attrs(doc: Dom.Document, node_id: Int) : List((Text, Text))
  case doc.nodes.get(node_id)
    Some(n):
      case n.kind
        Dom.NodeElement(tag: _, attrs: attrs): attrs
        Dom.NodeDocument | Dom.NodeText(text: _) | Dom.NodeComment(text: _): []
      end
    None: []
  end
end

fn matches_attr_fast?(attrs: List((Text, Text)), a: Css.AttrSelector) : Bool
  case attr_in_list(attrs, a.name)
    None: false
    Some(val):
      case a.op
        Css.AttrExists: true
        Css.AttrExact: val == a.value
        Css.AttrWord: val.words.contains?(a.value)
        Css.AttrPrefix: not a.value.empty? and val.starts_with?(a.value)
        Css.AttrSuffix: not a.value.empty? and val.ends_with?(a.value)
        Css.AttrSubstr: not a.value.empty? and val.contains?(a.value)
      end
  end
end

fn prev_element_sibling_fast(doc: Dom.Document, node_tags: List(Option(Text)), node_id: Int) : Option(
  Int
)
  n = try doc.nodes.get(node_id)
  pid = try n.parent
  pn = try doc.nodes.get(pid)
  var prev = None
  for sid in pn.children
    if (node_tags.get(sid) or None) is Some(_)
      return prev if sid == node_id
      prev = Some(sid)
    end
  end
  None
end

fn child_index_info_fast(doc: Dom.Document, node_tags: List(Option(Text)), node_id: Int) : Option(
  (Int, Int)
)
  n = try doc.nodes.get(node_id)
  pid = try n.parent
  pn = try doc.nodes.get(pid)
  var pos = 0
  var total = 0
  for cid in pn.children
    if (node_tags.get(cid) or None) is Some(_)
      total += 1
      if cid == node_id
        pos = total
      end
    end
  end
  if pos > 0: Some((pos, total)) else: None
end

fn matches_pseudo_fast?(
  doc: Dom.Document,
  node_id: Int,
  tag: Text,
  attrs: List((Text, Text)),
  pseudo: Text,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  if pseudo == "root"
    return tag == "html"
  else if pseudo == "first-child"
    return case child_index_info_fast(doc, node_tags, node_id)
      Some((pos, _)): pos == 1
      None: false
    end
  else if pseudo == "last-child"
    return case child_index_info_fast(doc, node_tags, node_id)
      Some((pos, total)): pos == total
      None: false
    end
  else if pseudo == "only-child"
    return case child_index_info_fast(doc, node_tags, node_id)
      Some((_, total)): total == 1
      None: false
    end
  else if pseudo == "empty"
    return case doc.nodes.get(node_id)
      Some(n): n.children.empty?
      None: false
    end
  else if pseudo == "link" or pseudo == "any-link"
    return tag == "a" and attr_in_list(attrs, "href") is Some(_)
  else if pseudo == "checked"
    return attr_in_list(attrs, "checked") is Some(_)
  else if pseudo == "disabled"
    return attr_in_list(attrs, "disabled") is Some(_)
  else if pseudo.starts_with?("nth-child(") and pseudo.ends_with?(")")
    bs = pseudo.bytes
    arg = (bs.slice(10, bs.size - 1).decode_utf8 or "").trim
    return case child_index_info_fast(doc, node_tags, node_id)
      None: false
      Some((pos, _)):
        if arg == "odd"
          pos.floor_mod(2) == 1
        else if arg == "even"
          pos.floor_mod(2) == 0
        else
          case arg.to_int
            Some(k): pos == k
            None: false
          end
        end
    end
  else if pseudo.starts_with?("not(") and pseudo.ends_with?(")")
    return case idx.not_cache.get(pseudo)
      Some(not_sels):
        var ok = true
        for s in not_sels
          if matches_complex_fast?(doc, node_id, s, node_tags, node_classes, node_ids, idx)
            ok = false
            break
          end
        end
        ok
      None:
        bs = pseudo.bytes
        inner = (bs.slice(4, bs.size - 1).decode_utf8 or "").trim
        not Selector.matches_selector?(doc, node_id, inner)
    end
  else if (pseudo.starts_with?("is(") or pseudo.starts_with?("where(")) and pseudo.ends_with?(")")
    return case idx.not_cache.get(pseudo)
      Some(inner_sels):
        var hit = false
        for s in inner_sels
          if matches_complex_fast?(doc, node_id, s, node_tags, node_classes, node_ids, idx)
            hit = true
            break
          end
        end
        hit
      None:
        bs = pseudo.bytes
        pref_len = if pseudo.starts_with?("where("): 6 else: 3
        inner = (bs.slice(pref_len, bs.size - 1).decode_utf8 or "").trim
        Selector.matches_selector?(doc, node_id, inner)
    end
  end
  false
end

fn matches_simple_fast?(
  doc: Dom.Document,
  node_id: Int,
  sel: Css.SimpleSelector,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  return false if sel.pseudo_element?
  tag = case node_tags.get(node_id)
    Some(Some(t)): t
    Some(None) | None: return false
  end
  case sel.tag
    Some(want_tag) if want_tag != "*" and want_tag != tag: return false
    Some(_): Unit
    None: Unit
  end
  case sel.id
    Some(want_id):
      el_id = case node_ids.get(node_id)
        Some(v): v
        None: None
      end
      return false if el_id != Some(want_id)
    None: Unit
  end
  if not sel.classes.empty?
    n_cls = node_classes.get(node_id) or []
    for cls in sel.classes
      return false if not n_cls.contains?(cls)
    end
  end
  if not sel.attrs.empty? or not sel.pseudos.empty?
    attrs = node_attrs(doc, node_id)
    for a in sel.attrs
      return false if not matches_attr_fast?(attrs, a)
    end
    for p in sel.pseudos
      return false if not matches_pseudo_fast?(
        doc,
        node_id,
        tag,
        attrs,
        p,
        node_tags,
        node_classes,
        node_ids,
        idx
      )
    end
  end
  true
end

fn match_from_fast?(
  doc: Dom.Document,
  node_id: Int,
  parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  idx_pos: Int,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  (comb_opt, simple) = case parts.get(idx_pos)
    Some(p): p
    None: return false
  end
  return false if not matches_simple_fast?(
    doc,
    node_id,
    simple,
    node_tags,
    node_classes,
    node_ids,
    idx
  )
  return true if idx_pos == 0

  comb = case comb_opt
    Some(c): c
    None: return false
  end

  case comb
    Css.CombChild:
      pid = case doc.nodes.get(node_id)
        Some(n):
          case n.parent
            Some(p): p
            None: return false
          end
        None: return false
      end
      match_from_fast?(doc, pid, parts, idx_pos - 1, node_tags, node_classes, node_ids, idx)
    Css.CombDescendant:
      var cur = case doc.nodes.get(node_id)
        Some(n): n.parent
        None: None
      end
      while cur is Some(aid)
        if (node_tags.get(aid) or None) is Some(_)
          return true if match_from_fast?(
            doc,
            aid,
            parts,
            idx_pos - 1,
            node_tags,
            node_classes,
            node_ids,
            idx
          )
        end
        cur = case doc.nodes.get(aid)
          Some(an): an.parent
          None: None
        end
      end
      false
    Css.CombAdjSibling:
      case prev_element_sibling_fast(doc, node_tags, node_id)
        Some(sid): match_from_fast?(
          doc,
          sid,
          parts,
          idx_pos - 1,
          node_tags,
          node_classes,
          node_ids,
          idx
        )
        None: false
      end
    Css.CombGenSibling:
      var cur = prev_element_sibling_fast(doc, node_tags, node_id)
      while cur is Some(sid)
        return true if match_from_fast?(
          doc,
          sid,
          parts,
          idx_pos - 1,
          node_tags,
          node_classes,
          node_ids,
          idx
        )
        cur = prev_element_sibling_fast(doc, node_tags, sid)
      end
      false
  end
end

fn matches_complex_fast?(
  doc: Dom.Document,
  node_id: Int,
  sel: Css.ComplexSelector,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  return false if sel.parts.empty?
  match_from_fast?(
    doc,
    node_id,
    sel.parts,
    sel.parts.size - 1,
    node_tags,
    node_classes,
    node_ids,
    idx
  )
end

ua_col_body = Css.rgb(17, 24, 39)
ua_col_link = Css.rgb(11, 87, 208)
ua_col_code_bg = Css.rgb(243, 244, 246)
ua_col_bq_brd = Css.rgb(203, 213, 225)
ua_col_bq_fg = Css.rgb(71, 85, 105)
ua_col_hr = Css.rgb(209, 213, 219)
ua_m_body = Edges(top: 8.0, right: 8.0, bottom: 8.0, left: 8.0)
ua_m_h1 = Edges(top: 14.0, right: 0.0, bottom: 10.0, left: 0.0)
ua_m_h2 = Edges(top: 12.0, right: 0.0, bottom: 8.0, left: 0.0)
ua_m_h3 = Edges(top: 10.0, right: 0.0, bottom: 6.0, left: 0.0)
ua_m_h4 = Edges(top: 8.0, right: 0.0, bottom: 4.0, left: 0.0)
ua_m_p = Edges(top: 8.0, right: 0.0, bottom: 8.0, left: 0.0)
ua_m_pre = Edges(top: 10.0, right: 0.0, bottom: 10.0, left: 0.0)
ua_p_pre = Edges(top: 10.0, right: 10.0, bottom: 10.0, left: 10.0)
ua_p_code = Edges(top: 1.0, right: 4.0, bottom: 1.0, left: 4.0)
ua_m_bq = Edges(top: 10.0, right: 0.0, bottom: 10.0, left: 18.0)
ua_p_bq = Edges(top: 4.0, right: 0.0, bottom: 4.0, left: 12.0)
ua_b_bq = Edges(top: 0.0, right: 0.0, bottom: 0.0, left: 3.0)
ua_p_list = Edges(top: 0.0, right: 0.0, bottom: 0.0, left: 24.0)
ua_m_li = Edges(top: 3.0, right: 0.0, bottom: 3.0, left: 0.0)
ua_b_hr = Edges(top: 1.0, right: 0.0, bottom: 0.0, left: 0.0)
ua_m_hr = Edges(top: 12.0, right: 0.0, bottom: 12.0, left: 0.0)
ua_p_td = Edges(top: 2.0, right: 4.0, bottom: 2.0, left: 4.0)

fn apply_ua_defaults(st_in: ComputedStyle, tag: Text) : ComputedStyle
  var st = st_in
  case tag
    "html" | "div" | "section" | "article" | "main" | "header" | "footer" | "nav" | "aside" | "figure" | "figcaption" | "form" | "fieldset" | "dl" | "dt" | "dd" | "address": st
      .display =
    DisplayBlock
    "head" | "script" | "style" | "meta" | "link" | "title" | "noscript" | "template": st.display = DisplayNone
    "body":
      st.display = DisplayBlock
      st.margin = ua_m_body
      st.color = ua_col_body
      st.font_size = 16.0
      st.line_height = 1.45
    "p":
      st.display = DisplayBlock
      st.margin = ua_m_p
    "a":
      st.color = ua_col_link
      st.underline? = true
    "li":
      st.display = DisplayListItem
      st.margin = ua_m_li
    "ul" | "ol":
      st.display = DisplayBlock
      st.margin = ua_m_p
      st.padding = ua_p_list
    "h1":
      st.display = DisplayBlock
      st.font_size = 30.0
      st.bold? = true
      st.margin = ua_m_h1
    "h2":
      st.display = DisplayBlock
      st.font_size = 24.0
      st.bold? = true
      st.margin = ua_m_h2
    "h3":
      st.display = DisplayBlock
      st.font_size = 19.0
      st.bold? = true
      st.margin = ua_m_h3
    "h4" | "h5" | "h6":
      st.display = DisplayBlock
      st.font_size = 16.0
      st.bold? = true
      st.margin = ua_m_h4
    "strong" | "b": st.bold? = true
    "em" | "i": st.italic? = true
    "code":
      st.monospace? = true
      st.bg_color = Some(ua_col_code_bg)
      st.padding = ua_p_code
      st.border_radius = 3.0
    "pre":
      st.display = DisplayBlock
      st.monospace? = true
      st.white_space_pre? = true
      st.bg_color = Some(ua_col_code_bg)
      st.padding = ua_p_pre
      st.border_radius = 6.0
      st.margin = ua_m_pre
    "kbd" | "samp" | "tt": st.monospace? = true
    "blockquote":
      st.display = DisplayBlock
      st.margin = ua_m_bq
      st.padding = ua_p_bq
      st.border_width = ua_b_bq
      st.border_color = ua_col_bq_brd
      st.color = ua_col_bq_fg
    "hr":
      st.display = DisplayBlock
      st.border_width = ua_b_hr
      st.border_color = ua_col_hr
      st.margin = ua_m_hr
    "table": st.display = DisplayTable
    "tr": st.display = DisplayTableRow
    "td":
      st.display = DisplayTableCell
      st.padding = ua_p_td
    "th":
      st.display = DisplayTableCell
      st.padding = ua_p_td
      st.bold? = true
    "button" | "input" | "textarea" | "select":
      st.display = DisplayInlineBlock
      st.font_size = 14.0
    "center":
      st.display = DisplayBlock
      st.text_align = AlignTextCenter
    _: Unit
  end
  st
end

fn apply_element_attrs_and_find_style(
  doc: Dom.Document,
  node_id: Int,
  tag: Text,
  attrs: List((Text, Text)),
  st: ComputedStyle,
  has_cellpadding?: Bool
) : (ComputedStyle, Option(Text))
  if attrs.empty? and (not has_cellpadding? or (tag != "td" and tag != "th"))
    return (st, None)
  end
  var out = st
  var raw_style_opt = None
  is_sized_tag? = tag == "table" or tag == "td" or tag == "th" or tag == "img" or tag == "hr"
  for (ak, av) in attrs
    if ak == "style" and raw_style_opt is None
      raw_style_opt = Some(av)
    else if ak == "hidden"
      out.display = DisplayNone
    else if ak == "bgcolor"
      if Css.parse_color(av) is Some(c)
        out.bg_color = Some(c)
      end
    else if ak == "color" and tag == "font"
      if Css.parse_color(av) is Some(c)
        out.color = c
      end
    else if ak == "align"
      low = av.trim.ascii_lowercase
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
    else if ak == "width" and is_sized_tag?
      w_trim = av.trim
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
  if has_cellpadding? and (tag == "td" or tag == "th")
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
  (out, raw_style_opt)
end

fn sort_matched(items: List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration)))) : List(
  ((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))
)
  items.sort_by(fn(item)
    k = item.0
    (k.0, k.2.0, k.2.1, k.2.2, k.3)
  end)
end

fn matches_simple_host?(
  doc: Dom.Document,
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  simple: Css.SimpleSelector,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  case simple.tag
    Some(wt) if wt != "*" and wt != tag: return false
    Some(_): Unit
    None: Unit
  end
  if simple.id is Some(wi)
    return false if el_id != Some(wi)
  end
  if not simple.classes.empty?
    for cls in simple.classes
      return false if not el_classes.contains?(cls)
    end
  end
  if not simple.attrs.empty?
    for a in simple.attrs
      return false if not matches_attr_fast?(attrs, a)
    end
  end
  if not simple.pseudos.empty?
    for p in simple.pseudos
      return false if not matches_pseudo_fast?(
        doc,
        node_id,
        tag,
        attrs,
        p,
        node_tags,
        node_classes,
        node_ids,
        idx
      )
    end
  end
  true
end

fn pseudo_candidates(tag: Text, classes: List(Text), id_opt: Option(Text), idx: RuleIndex) : List(
  IndexedRule
)
  var out = idx.pseudo_universal
  if not idx.pseudo_by_tag.empty?
    if idx.pseudo_by_tag.get(tag) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not idx.pseudo_by_class.empty?
    for cls in classes
      if idx.pseudo_by_class.get(cls) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  if not idx.pseudo_by_id.empty? and id_opt is Some(id_name)
    if idx.pseudo_by_id.get(id_name) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  out
end

fn matches_pseudo_host_complex?(
  doc: Dom.Document,
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  sel: Css.ComplexSelector,
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : Bool
  return false if sel.parts.empty?
  last_pos = sel.parts.size - 1
  (comb_opt, last_simple) = case sel.parts.get(last_pos)
    Some(p): p
    None: return false
  end
  return false if not matches_simple_host?(
    doc,
    node_id,
    tag,
    el_classes,
    el_id,
    attrs,
    last_simple,
    node_tags,
    node_classes,
    node_ids,
    idx
  )
  return true if last_pos == 0
  comb = case comb_opt
    Some(c): c
    None: return false
  end
  case comb
    Css.CombChild:
      pid = case doc.nodes.get(node_id)
        Some(n):
          case n.parent
            Some(p): p
            None: return false
          end
        None: return false
      end
      match_from_fast?(doc, pid, sel.parts, last_pos - 1, node_tags, node_classes, node_ids, idx)
    Css.CombDescendant:
      var cur = case doc.nodes.get(node_id)
        Some(n): n.parent
        None: None
      end
      while cur is Some(aid)
        if (node_tags.get(aid) or None) is Some(_)
          return true if match_from_fast?(
            doc,
            aid,
            sel.parts,
            last_pos - 1,
            node_tags,
            node_classes,
            node_ids,
            idx
          )
        end
        cur = case doc.nodes.get(aid)
          Some(an): an.parent
          None: None
        end
      end
      false
    Css.CombAdjSibling:
      case prev_element_sibling_fast(doc, node_tags, node_id)
        Some(sid): match_from_fast?(
          doc,
          sid,
          sel.parts,
          last_pos - 1,
          node_tags,
          node_classes,
          node_ids,
          idx
        )
        None: false
      end
    Css.CombGenSibling:
      var cur = prev_element_sibling_fast(doc, node_tags, node_id)
      while cur is Some(sid)
        return true if match_from_fast?(
          doc,
          sid,
          sel.parts,
          last_pos - 1,
          node_tags,
          node_classes,
          node_ids,
          idx
        )
        cur = prev_element_sibling_fast(doc, node_tags, sid)
      end
      false
  end
end

fn pseudo_maybe_matches?(tag: Text, classes: List(Text), id_opt: Option(Text), idx: RuleIndex) : Bool
  return true if not idx.pseudo_universal.empty?
  return true if not idx.pseudo_by_tag.empty? and idx.pseudo_by_tag.has?(tag)
  if not idx.pseudo_by_id.empty? and id_opt is Some(id_name)
    return true if idx.pseudo_by_id.has?(id_name)
  end
  if not idx.pseudo_by_class.empty? and not classes.empty?
    for cls in classes
      return true if idx.pseudo_by_class.has?(cls)
    end
  end
  false
end

fn apply_pseudo_rules(
  doc: Dom.Document,
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  st_in: ComputedStyle,
  my_anc_classes: Set(Text),
  my_anc_tags: Set(Text),
  node_tags: List(Option(Text)),
  node_classes: List(List(Text)),
  node_ids: List(Option(Text)),
  idx: RuleIndex
) : ComputedStyle
  pcands = pseudo_candidates(tag, el_classes, el_id, idx)
  return st_in if pcands.empty?
  var before_m = []
  var after_m = []
  for cand in pcands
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
    if matches_pseudo_host_complex?(
      doc,
      node_id,
      tag,
      el_classes,
      el_id,
      attrs,
      cand.selector,
      node_tags,
      node_classes,
      node_ids,
      idx
    )
      key = (cand.origin, 0, cand.selector.specificity, cand.order)
      if cand.pseudo_elem == Some("before")
        before_m = before_m.append((key, cand.declarations))
      else if cand.pseudo_elem == Some("after")
        after_m = after_m.append((key, cand.declarations))
      end
    end
  end
  var out = st_in
  if not before_m.empty?
    b_sorted = if before_m.size > 1: sort_matched(before_m) else: before_m
    var res = None
    for (_, decls) in b_sorted
      for d in decls
        if d.property == "content"
          raw_v = d.value.trim
          v = if raw_v.contains?("var(") or raw_v.contains?("VAR(")
            resolve_vars(raw_v, out.custom_props, Set.empty, 0) or ""
          else
            raw_v
          end
          res = parse_css_content(v)
        end
      end
    end
    out.before_content = res
  end
  if not after_m.empty?
    a_sorted = if after_m.size > 1: sort_matched(after_m) else: after_m
    var res = None
    for (_, decls) in a_sorted
      for d in decls
        if d.property == "content"
          raw_v = d.value.trim
          v = if raw_v.contains?("var(") or raw_v.contains?("VAR(")
            resolve_vars(raw_v, out.custom_props, Set.empty, 0) or ""
          else
            raw_v
          end
          res = parse_css_content(v)
        end
      end
    end
    out.after_content = res
  end
  out
end

fn candidate_rules(
  tag: Text,
  classes: List(Text),
  id_opt: Option(Text),
  attrs: List((Text, Text)),
  idx: RuleIndex
) : List(IndexedRule)
  var out = idx.universal
  if not idx.by_tag.empty?
    if idx.by_tag.get(tag) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not idx.by_class.empty?
    for cls in classes
      if idx.by_class.get(cls) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  if not idx.by_id.empty? and id_opt is Some(id_name)
    if idx.by_id.get(id_name) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not idx.by_attr.empty?
    for (ak, _) in attrs
      if idx.by_attr.get(ak) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  out
end

## Precomputes tag/class/id/attr sets and per-node lookup lists once for CSS pruning and styling.
fn analyze_doc(doc: Dom.Document) : DocSummary
  var present_tags = Set.empty
  var present_classes = Set.empty
  var present_ids = Set.empty
  var present_attrs = Set.empty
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
          if not present_attrs.has?(ak)
            present_attrs = present_attrs.add(ak)
          end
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
            for c in av.words
              if not cls_list.contains?(c)
                cls_list = cls_list.append(c)
              end
              if not present_classes.has?(c)
                present_classes = present_classes.add(c)
              end
            end
          end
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
  DocSummary(
    present_tags: present_tags,
    present_classes: present_classes,
    present_ids: present_ids,
    present_attrs: present_attrs,
    node_tags: node_tags,
    node_classes: node_classes,
    node_ids: node_ids
  )
end

## Computes cascaded and inherited `ComputedStyle` using a precomputed `DocSummary`.
fn compute_styles_with_summary(
  doc: Dom.Document,
  summary: DocSummary,
  author_sheets: List(Css.Stylesheet)
) : StyleTree
  present_tags = summary.present_tags
  present_classes = summary.present_classes
  present_ids = summary.present_ids
  present_attrs = summary.present_attrs
  node_tags = summary.node_tags
  node_classes = summary.node_classes
  node_ids = summary.node_ids

  var all_sheets = []
  for s in author_sheets
    all_sheets = all_sheets.append((1, s))
  end
  idx = build_rule_index(all_sheets, present_tags, present_classes, present_ids, present_attrs)
  track_anc? = not idx.used_anc_classes.empty? or not idx.used_anc_tags.empty?
  has_cellpadding? = present_attrs.has?("cellpadding")

  var computed = []
  var child_anc_classes = []
  var child_anc_tags = []
  for n in doc.nodes
    parent_style = case n.parent
      Some(pid): computed.get(pid) or base_default_style
      None: base_default_style
    end

    case n.kind
      Dom.NodeDocument:
        child_anc_classes = child_anc_classes.append(Set.empty)
        child_anc_tags = child_anc_tags.append(Set.empty)
        var root_st = base_default_style
        root_st.display = DisplayBlock
        computed = computed.append(root_st)
      Dom.NodeText(text: _) | Dom.NodeComment(text: _):
        child_anc_classes = child_anc_classes.append(Set.empty)
        child_anc_tags = child_anc_tags.append(Set.empty)
        text_st = if parent_style.display == DisplayNone or (
          parent_style.position == Css.PosStatic and parent_style.opacity >= 1.0
        ) or (
          parent_style.opacity > 0.0 and (
            parent_style.display == DisplayInline or parent_style.display == DisplayInlineBlock
          )
        )
          parent_style
        else
          inherit_from(parent_style)
        end
        computed = computed.append(text_st)
      Dom.NodeElement(tag: tag, attrs: attrs):
        if parent_style.display == DisplayNone
          child_anc_classes = child_anc_classes.append(Set.empty)
          child_anc_tags = child_anc_tags.append(Set.empty)
          computed = computed.append(parent_style)
          continue
        end
        my_anc_classes = if track_anc?
          case n.parent
            Some(pid): child_anc_classes.get(pid) or Set.empty
            None: Set.empty
          end
        else
          Set.empty
        end
        my_anc_tags = if track_anc?
          case n.parent
            Some(pid): child_anc_tags.get(pid) or Set.empty
            None: Set.empty
          end
        else
          Set.empty
        end
        el_classes = node_classes.get(n.id) or []
        if not track_anc? or n.children.empty?
          child_anc_classes = child_anc_classes.append(Set.empty)
          child_anc_tags = child_anc_tags.append(Set.empty)
        else
          var next_ac = my_anc_classes
          for c in el_classes
            if idx.used_anc_classes.has?(c) and not next_ac.has?(c)
              next_ac = next_ac.add(c)
            end
          end
          var next_at = my_anc_tags
          if idx.used_anc_tags.has?(tag) and not next_at.has?(tag)
            next_at = next_at.add(tag)
          end
          child_anc_classes = child_anc_classes.append(next_ac)
          child_anc_tags = child_anc_tags.append(next_at)
        end

        var st = apply_ua_defaults(inherit_from(parent_style), tag)
        el_id = case node_ids.get(n.id)
          Some(id_v): id_v
          None: None
        end
        (st_attrs, raw_style_opt) = apply_element_attrs_and_find_style(
          doc,
          n.id,
          tag,
          attrs,
          st,
          has_cellpadding?
        )
        st = st_attrs
        cands = candidate_rules(tag, el_classes, el_id, attrs, idx)
        if cands.empty? and raw_style_opt is None
          if idx.has_pseudo_rules? and pseudo_maybe_matches?(tag, el_classes, el_id, idx)
            st = apply_pseudo_rules(
              doc,
              n.id,
              tag,
              el_classes,
              el_id,
              attrs,
              st,
              my_anc_classes,
              my_anc_tags,
              node_tags,
              node_classes,
              node_ids,
              idx
            )
          end

          computed = computed.append(st)
          continue
        end
        var matched = []
        var any_custom_or_imp? = false
        for cand in cands
          sel = cand.selector
          if sel.parts.size == 1
            (_, simple) = case sel.parts.first
              Some(p): p
              None: continue
            end
            continue if simple.pseudo_element?
            case simple.tag
              Some(wt) if wt != "*" and wt != tag: continue
              Some(_): Unit
              None: Unit
            end
            if simple.id is Some(wi)
              continue if el_id != Some(wi)
            end
            if not simple.classes.empty?
              var cls_ok = true
              for cls in simple.classes
                if not el_classes.contains?(cls)
                  cls_ok = false
                  break
                end
              end
              continue if not cls_ok
            end
            if not simple.attrs.empty?
              var attr_ok = true
              for a in simple.attrs
                if not matches_attr_fast?(attrs, a)
                  attr_ok = false
                  break
                end
              end
              continue if not attr_ok
            end
            if not simple.pseudos.empty?
              var p_ok = true
              for p in simple.pseudos
                if not matches_pseudo_fast?(
                  doc,
                  n.id,
                  tag,
                  attrs,
                  p,
                  node_tags,
                  node_classes,
                  node_ids,
                  idx
                )
                  p_ok = false
                  break
                end
              end
              continue if not p_ok
            end
            if cand.has_custom? or cand.has_important?
              any_custom_or_imp? = true
            end
            key = (cand.origin, 0, sel.specificity, cand.order)
            matched = matched.append((key, cand.declarations))
          else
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
            if matches_complex_fast?(doc, n.id, sel, node_tags, node_classes, node_ids, idx)
              if cand.has_custom? or cand.has_important?
                any_custom_or_imp? = true
              end
              key = (cand.origin, 0, sel.specificity, cand.order)
              matched = matched.append((key, cand.declarations))
            end
          end
        end
        sorted = if matched.size > 1: sort_matched(matched) else: matched

        inline_decls = case raw_style_opt
          Some(raw_style): if raw_style.trim.empty?: [] else: Css.parse_declarations(raw_style)
          None: []
        end
        if not any_custom_or_imp?
          for d in inline_decls
            if d.property.starts_with?("--") or d.important?
              any_custom_or_imp? = true
              break
            end
          end
        end

        if not any_custom_or_imp?
          for (_, decls) in sorted
            for d in decls
              st = apply_declaration(st, parent_style, d)
            end
          end
          for d in inline_decls
            st = apply_declaration(st, parent_style, d)
          end
        else
          # Collect normal vs !important declarations and check for --* custom properties
          var normal_decls = []
          var important_decls = []
          var has_custom? = false
          for (_, decls) in sorted
            for d in decls
              if d.property.starts_with?("--")
                has_custom? = true
              end
              if d.important?
                important_decls = important_decls.append(d)
              else
                normal_decls = normal_decls.append(d)
              end
            end
          end
          for d in inline_decls
            if d.property.starts_with?("--")
              has_custom? = true
            end
            if d.important?
              important_decls = important_decls.append(d)
            else
              normal_decls = normal_decls.append(d)
            end
          end

          # Pass 1: custom properties (--*), sharing parent's Map in O(1) when none are declared
          if has_custom?
            var cp = st.custom_props
            for d in normal_decls
              if d.property.starts_with?("--")
                v_res = resolve_vars(d.value.trim, cp, Set.empty, 0) or d.value.trim
                cp = cp.set(d.property, v_res)
              end
            end
            for d in important_decls
              if d.property.starts_with?("--")
                v_res = resolve_vars(d.value.trim, cp, Set.empty, 0) or d.value.trim
                cp = cp.set(d.property, v_res)
              end
            end
            st.custom_props = cp
          end

          # Pass 2: normal declarations then !important declarations
          for d in normal_decls
            if not d.property.starts_with?("--")
              st = apply_declaration(st, parent_style, d)
            end
          end
          for d in important_decls
            if not d.property.starts_with?("--")
              st = apply_declaration(st, parent_style, d)
            end
          end
        end

        if idx.has_pseudo_rules? and pseudo_maybe_matches?(tag, el_classes, el_id, idx)
          st = apply_pseudo_rules(
            doc,
            n.id,
            tag,
            el_classes,
            el_id,
            attrs,
            st,
            my_anc_classes,
            my_anc_tags,
            node_tags,
            node_classes,
            node_ids,
            idx
          )
        end

        computed = computed.append(st)
    end
  end
  StyleTree(styles: computed, rule_count: idx.total + 63)
end

## Computes cascaded and inherited `ComputedStyle` for every node in `doc`.
fn compute_styles(doc: Dom.Document, author_sheets: List(Css.Stylesheet)) : StyleTree
  compute_styles_with_summary(doc, analyze_doc(doc), author_sheets)
end

## Looks up the `ComputedStyle` for DOM node `node_id`.
fn style_of(tree: StyleTree, node_id: Int) : ComputedStyle
  tree.styles.get(node_id) or base_default_style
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

test "custom properties, var() fallback/cycle guard, calc(), grid, position, and z-index cascade"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, grid_id) = Dom.add_element(d2, body_id, "div", [("class", "board")])
  (d4, item_id) = Dom.add_element(d3, grid_id, "div", [("class", "span-box")])
  (d5, badge_id) = Dom.add_element(d4, body_id, "div", [("class", "badge")])
  (d6, plain_id) = Dom.add_element(d5, body_id, "span", [])

  sheet = Css.parse_stylesheet(
    """
    :root { --spacing: .25rem; --brand: #1f3a33; --a: var(--b); --b: var(--a); }
    .board {
      display: grid;
      grid-template-columns: repeat(3, minmax(0, 1fr));
      row-gap: calc(var(--spacing) * 4);
      column-gap: calc(var(--spacing) * 6);
      padding: calc(var(--spacing) * 4) 12px;
      color: var(--brand);
    }
    .span-box {
      grid-column: span 2 / span 2;
      color: var(--missing, #b85c2b);
      background-color: var(--a, #dce7de);
      border-color: var(--a);
    }
    .badge {
      position: fixed;
      top: calc(var(--spacing) * 2);
      right: 16px;
      z-index: 50;
    }
    """
  )
  st_tree = compute_styles(d6, [sheet])
  grid_st = style_of(st_tree, grid_id)
  assert grid_st.display == DisplayGrid
  assert grid_st.grid_template_columns.size == 3
  assert grid_st.row_gap == 16.0
  assert grid_st.column_gap == 24.0
  assert grid_st.padding.top == 16.0
  assert grid_st.padding.left == 12.0
  assert grid_st.color == Css.rgb(31, 58, 51)

  item_st = style_of(st_tree, item_id)
  assert item_st.grid_column.span == 2
  assert item_st.color == Css.rgb(184, 92, 43)
  assert item_st.bg_color == Some(Css.rgb(220, 231, 222))
  assert item_st.border_color == Css.rgb(203, 213, 225)

  badge_st = style_of(st_tree, badge_id)
  assert badge_st.position == Css.PosFixed
  assert badge_st.top ==
    Some(
      Css.LenCalc(Css.CalcBin(op: Css.CalcMul, left: Css.CalcRem(0.25), right: Css.CalcNum(2.0)))
    )
  assert badge_st.right == Some(Css.LenPx(16.0))
  assert badge_st.z_index == Some(50)

  # Element with no --* inherits parent's custom_props identically
  plain_st = style_of(st_tree, plain_id)
  assert plain_st.custom_props == grid_st.custom_props
end

test "cascade parses float, clear, text-transform, white-space nowrap, text-overflow, ::before/::after, and opacity scoping"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, fl_id) = Dom.add_element(d2, body_id, "div", [("class", "aside")])
  (d4, tag_id) = Dom.add_element(d3, body_id, "span", [("class", "tag")])
  (d5, span_txt) = Dom.add_text(d4, tag_id, "mo")
  (d6, blk_op) = Dom.add_element(d5, body_id, "div", [("class", "fade")])
  (d7, blk_txt) = Dom.add_text(d6, blk_op, "Faded")
  (d8, sp_op) = Dom.add_element(d7, body_id, "span", [("class", "fade")])
  (d9, sp_txt) = Dom.add_text(d8, sp_op, "Inline")

  sheet = Css.parse_stylesheet(
    """
    .aside { float: right; clear: both; white-space: nowrap; text-overflow: ellipsis; text-transform: uppercase; }
    .tag::before { content: "["; }
    .tag:after { content: "]"; }
    .fade { opacity: 0.5; }
    """
  )
  st_tree = compute_styles(d9, [sheet])
  fl_st = style_of(st_tree, fl_id)
  assert fl_st.float_mode == FloatRight
  assert fl_st.clear_mode == ClearBoth
  assert fl_st.white_space_nowrap?
  assert fl_st.text_overflow_ellipsis?
  assert fl_st.text_transform == TransformUppercase

  tag_st = style_of(st_tree, tag_id)
  assert tag_st.before_content == Some("[")
  assert tag_st.after_content == Some("]")
  _ = span_txt

  # Block opacity 0.5 does NOT double-multiply child text node opacity (text resets to 1.0)
  assert style_of(st_tree, blk_op).opacity == 0.5
  assert style_of(st_tree, blk_txt).opacity == 1.0
  # Inline opacity 0.5 propagates to direct child text node (since inline box has no separate LayoutBox)
  assert style_of(st_tree, sp_txt).opacity == 0.5
end
