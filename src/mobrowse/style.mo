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
style_of,
collect_bg_image_urls,
has_sticky?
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
  bg_gradient: Option(Css.LinearGradient)
  bg_image_url: Option(Text)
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
  overflow_scroll?: Bool
  font_size: Float
  line_height: Float
  bold?: Bool
  italic?: Bool
  underline?: Bool
  monospace?: Bool
  font_family: Text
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

fn empty_opt_color() : Option(Css.Color)
  None
end

fn empty_cp_map() : Map(Text, Text)
  {}
end

fn mk_ua_box(
  bg: Option(Css.Color),
  brd_c: Css.Color,
  brd_w: Edges,
  brd_r: Float,
  mar: Edges,
  pad: Edges
) : (Option(Css.Color), Css.Color, Edges, Float, Edges, Edges)
  (bg, brd_c, brd_w, brd_r, mar, pad)
end

fn mk_node_inherit() : (
  (Css.Color, Float, Float, Bool),
  (Bool, Bool, Bool, TextAlign, Text),
  (TextTransform, Bool, Bool, Bool),
  Map(Text, Text)
)
  (
    (Css.rgb(17, 24, 39), 16.0, 1.4, false),
    (false, false, false, AlignLeft, ""),
    (TransformNone, false, false, false),
    {}
  )
end

zero_e = Edges(top: 0.0, right: 0.0, bottom: 0.0, left: 0.0)
def_gp = Css.default_grid_placement()
default_ink_c = Css.rgb(17, 24, 39)
default_brd_c = Css.rgb(203, 213, 225)
no_bg_col = empty_opt_color()
no_cp_map = empty_cp_map()
default_ua_box = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, zero_e, zero_e)
default_node_inherit = mk_node_inherit()

fn build_element_style(
  c_grp: (Css.Color, Float, Float, Bool),
  t_grp: (Bool, Bool, Bool, TextAlign, Text),
  m_grp: (TextTransform, Bool, Bool, Bool),
  cp: Map(Text, Text),
  disp: Display,
  box: (Option(Css.Color), Css.Color, Edges, Float, Edges, Edges)
) : ComputedStyle
  (col, fs, lh, b?) = c_grp
  (it?, un?, mo?, ta, ffam) = t_grp
  (tt, wsp?, wsn?, vh?) = m_grp
  (bg_c, brd_c, brd_w, brd_r, mar, pad) = box
  ComputedStyle(
    display: disp,
    color: col,
    bg_color: bg_c,
    bg_gradient: None,
    bg_image_url: None,
    border_color: brd_c,
    border_width: brd_w,
    border_radius: brd_r,
    margin: mar,
    margin_left_auto?: false,
    margin_right_auto?: false,
    padding: pad,
    width: Css.LenAuto,
    height: Css.LenAuto,
    min_width: None,
    max_width: None,
    min_height: None,
    max_height: None,
    overflow_hidden?: false,
    overflow_scroll?: false,
    font_size: fs,
    line_height: lh,
    bold?: b?,
    italic?: it?,
    underline?: un?,
    monospace?: mo?,
    font_family: ffam,
    text_align: ta,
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
    grid_column: def_gp,
    grid_row: def_gp,
    position: Css.PosStatic,
    top: None,
    right: None,
    bottom: None,
    left: None,
    z_index: None,
    opacity: 1.0,
    white_space_pre?: wsp?,
    white_space_nowrap?: wsn?,
    text_transform: tt,
    text_overflow_ellipsis?: false,
    float_mode: FloatNone,
    clear_mode: ClearNone,
    before_content: None,
    after_content: None,
    visibility_hidden?: vh?,
    custom_props: cp
  )
end

root_default_style = build_element_style(
  default_node_inherit.0,
  default_node_inherit.1,
  default_node_inherit.2,
  default_node_inherit.3,
  DisplayBlock,
  default_ua_box
)

fn extract_node_meta(st: ComputedStyle) : (
  Bool,
  Bool,
  (
    (Css.Color, Float, Float, Bool),
    (Bool, Bool, Bool, TextAlign, Text),
    (TextTransform, Bool, Bool, Bool),
    Map(Text, Text)
  )
)
  case st
    ComputedStyle(
      display: disp,
      color: col,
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
      font_size: fs,
      line_height: lh,
      bold?: b?,
      italic?: it?,
      underline?: un?,
      monospace?: mo?,
      font_family: ffam,
      text_align: ta,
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
      z_index: _,
      opacity: op,
      white_space_pre?: wsp?,
      white_space_nowrap?: wsn?,
      text_transform: tt,
      text_overflow_ellipsis?: _,
      float_mode: _,
      clear_mode: _,
      before_content: _,
      after_content: _,
      visibility_hidden?: vh?,
      custom_props: cp
    ):
      disp_none? = disp == DisplayNone
      reuse? = disp_none? or (pos == Css.PosStatic and op >= 1.0) or (
        op > 0.0 and (disp == DisplayInline or disp == DisplayInlineBlock)
      )
      (
        disp_none?,
        reuse?,
        ((col, fs, lh, b?), (it?, un?, mo?, ta, ffam), (tt, wsp?, wsn?, vh?), cp)
      )
  end
end

fn inherit_from_inh(
  inh: (
    (Css.Color, Float, Float, Bool),
    (Bool, Bool, Bool, TextAlign, Text),
    (TextTransform, Bool, Bool, Bool),
    Map(Text, Text)
  )
) : ComputedStyle
  (c_grp, t_grp, m_grp, cp) = inh
  build_element_style(c_grp, t_grp, m_grp, cp, DisplayInline, default_ua_box)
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
    bg_gradient: None,
    bg_image_url: None,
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
    overflow_scroll?: false,
    font_size: 16.0,
    line_height: 1.4,
    bold?: false,
    italic?: false,
    underline?: false,
    monospace?: false,
    font_family: "",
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
  st.font_family = parent.font_family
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
          "center",
          "details"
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
      ua_tags_rule(["center"], [("text-align", "center")]),
      ua_tags_rule(["summary"], [("display", "block"), ("font-weight", "bold")])
    ]
  )
end

simple_supported_pseudos = [
  "root",
  "first-child",
  "last-child",
  "only-child",
  "empty",
  "link",
  "any-link",
  "checked",
  "disabled"
]
  .to_set

fn supported_pseudo?(p: Text) : Bool
  simple_supported_pseudos.has?(p) or
    p.starts_with?("nth-child(") or
    p.starts_with?("not(") or
    p.starts_with?("is(") or
    p.starts_with?("where(")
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
  sel_parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text),
  present_attrs: Set(Text)
) : Bool
  last_idx = sel_parts.size - 1
  for (idx, (_, s)) in sel_parts.enumerate
    case s
      Css.SimpleSelector(
        tag: s_tag,
        id: s_id,
        classes: s_classes,
        attrs: s_attrs,
        pseudos: s_pseudos,
        pseudo_element?: s_pe?,
        pseudo_elem: s_pe_name
      ):
        if s_pe?
          return false if idx != last_idx
          case s_pe_name
            Some("before") | Some("after"): Unit
            Some(_) | None: return false
          end
        end
        for p in s_pseudos
          return false if not supported_pseudo?(p)
        end
        if s_id is Some(id_name)
          return false if not present_ids.has?(id_name)
        end
        case s_tag
          Some(t) if t != "*": return false if not present_tags.has?(t)
          Some(_): Unit
          None: Unit
        end
        for cls in s_classes
          return false if not present_classes.has?(cls)
        end
        for a in s_attrs
          case a
            Css.AttrSelector(name: a_name, op: _, value: _): return false if not present_attrs.has?(
              a_name
            )
          end
        end
    end
  end
  true
end

fn ancestor_requirements(parts: List((Option(Css.Combinator), Css.SimpleSelector))) : (
  List(Text),
  List(Text),
  List(Text),
  Bool
)
  return ([], [], [], false) if parts.size <= 1
  var req_cls = []
  var req_tags = []
  var req_ids = []
  var j = 0
  while j < parts.size - 1
    next_comb = case parts.get(j + 1)
      Some((co, _)): co
      None: None
    end
    is_anc_comb? = case next_comb
      Some(Css.CombDescendant) | Some(Css.CombChild): true
      Some(Css.CombAdjSibling) | Some(Css.CombGenSibling) | None: false
    end
    if is_anc_comb?
      case parts.get(j)
        Some((
          _,
          Css.SimpleSelector(
            tag: s_tag,
            id: s_id,
            classes: s_classes,
            attrs: _,
            pseudos: _,
            pseudo_element?: _,
            pseudo_elem: _
          )
        )):
          for c in s_classes
            if not req_cls.contains?(c)
              req_cls = req_cls.append(c)
            end
          end
          case s_tag
            Some(t) if t != "*":
              if not req_tags.contains?(t)
                req_tags = req_tags.append(t)
              end
            Some(_): Unit
            None: Unit
          end
          if s_id is Some(id_v)
            if not req_ids.contains?(id_v)
              req_ids = req_ids.append(id_v)
            end
          end
        None: Unit
      end
    end
    j += 1
  end
  var anc_exact? = false
  if parts.size == 2
    if parts.get(0) is Some((_, a0)) and parts.get(1) is Some((Some(Css.CombDescendant), _))
      case a0
        Css.SimpleSelector(
          tag: a0_tag,
          id: a0_id,
          classes: a0_classes,
          attrs: a0_attrs,
          pseudos: a0_pseudos,
          pseudo_element?: a0_pe?,
          pseudo_elem: _
        ):
          if a0_attrs.empty? and a0_pseudos.empty? and not a0_pe?
            no_tag? = case a0_tag
              None: true
              Some(t): t == "*"
            end
            has_tag? = case a0_tag
              Some(t): t != "*"
              None: false
            end
            if (no_tag? and a0_id is None and a0_classes.size == 1) or (
              no_tag? and a0_id is Some(_) and a0_classes.empty?
            ) or (has_tag? and a0_id is None and a0_classes.empty?)
              anc_exact? = true
            end
          end
      end
    end
  end
  (req_cls, req_tags, req_ids, anc_exact?)
end

fn cache_nested_pseudos(
  sels: List(Css.ComplexSelector),
  cache_in: Map(Text, List(Css.ComplexSelector))
) : Map(Text, List(Css.ComplexSelector))
  var cache = cache_in
  for s in sels
    case s
      Css.ComplexSelector(parts: s_parts, specificity: _):
        for (_, sp) in s_parts
          case sp
            Css.SimpleSelector(
              tag: _,
              id: _,
              classes: _,
              attrs: _,
              pseudos: sp_pseudos,
              pseudo_element?: _,
              pseudo_elem: _
            ):
              for p in sp_pseudos
                if (p.starts_with?("not(") or p.starts_with?("is(") or p.starts_with?("where(")) and
                  p.ends_with?(")") and
                  not cache.has?(p)
                  pbs = p.bytes
                  pref_len = if p.starts_with?("is(")
                    3
                  else if p.starts_with?("where(")
                    6
                  else
                    4
                  end
                  inner = (pbs.slice(pref_len, pbs.size - 1).decode_utf8 or "").trim
                  parsed = Css.parse_selector_list(inner)
                  cache = cache.set(p, parsed)
                  cache = cache_nested_pseudos(parsed, cache)
                end
              end
          end
        end
    end
  end
  cache
end

fn cache_sel_nested_pseudos(
  s_parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  cache_in: Map(Text, List(Css.ComplexSelector))
) : Map(Text, List(Css.ComplexSelector))
  var cache = cache_in
  for (_, sp) in s_parts
    case sp
      Css.SimpleSelector(
        tag: _,
        id: _,
        classes: _,
        attrs: _,
        pseudos: sp_pseudos,
        pseudo_element?: _,
        pseudo_elem: _
      ):
        for p in sp_pseudos
          if (p.starts_with?("not(") or p.starts_with?("is(") or p.starts_with?("where(")) and
            p.ends_with?(")") and
            not cache.has?(p)
            pbs = p.bytes
            pref_len = if p.starts_with?("is(")
              3
            else if p.starts_with?("where(")
              6
            else
              4
            end
            inner = (pbs.slice(pref_len, pbs.size - 1).decode_utf8 or "").trim
            parsed = Css.parse_selector_list(inner)
            cache = cache.set(p, parsed)
            cache = cache_nested_pseudos(parsed, cache)
          end
        end
    end
  end
  cache
end

fn selector_needs_sibling_info?(
  sel_parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  not_cache: Map(Text, List(Css.ComplexSelector))
) : Bool
  for (comb_opt, sp) in sel_parts
    case comb_opt
      Some(Css.CombAdjSibling) | Some(Css.CombGenSibling): return true
      Some(Css.CombChild) | Some(Css.CombDescendant) | None: Unit
    end
    case sp
      Css.SimpleSelector(
        tag: _,
        id: _,
        classes: _,
        attrs: _,
        pseudos: sp_pseudos,
        pseudo_element?: _,
        pseudo_elem: _
      ):
        for p in sp_pseudos
          if p == "first-child" or
            p == "last-child" or
            p == "only-child" or
            p.starts_with?("nth-child(")
            return true
          end
          if (p.starts_with?("not(") or p.starts_with?("is(") or p.starts_with?("where(")) and
            not_cache.get(p) is Some(inner)
            for isel in inner
              return true if selector_needs_sibling_info?(isel.parts, not_cache)
            end
          end
        end
    end
  end
  false
end

fn count_doc_classes(node_classes: List(List(Text))) : Map(Text, Int)
  var counts = {}
  for clist in node_classes
    for c in clist
      counts = counts.set(c, (counts.get(c) or 0) + 1)
    end
  end
  counts
end

fn rarest_class(classes: List(Text), class_counts: Map(Text, Int)) : Option(Text)
  return classes.first if classes.size <= 1
  var best = classes.first or ""
  var best_cnt = class_counts.get(best) or 999999
  for c in classes.drop(1)
    cnt = class_counts.get(c) or 999999
    if cnt < best_cnt
      best = c
      best_cnt = cnt
    end
  end
  Some(best)
end

fn universal_where_tags(s_pseudos: List(Text), not_cache: Map(Text, List(Css.ComplexSelector))) : Option(
  List(Text)
)
  for p in s_pseudos
    if (p.starts_with?("where(") or p.starts_with?("is(")) and p.ends_with?(")")
      if not_cache.get(p) is Some(inner) and not inner.empty?
        var tags = []
        var all_ok? = true
        for s in inner
          s_parts = s.parts
          if s_parts.size != 1
            all_ok? = false
            break
          end
          (_, sp) = case s_parts.first
            Some(part): part
            None:
              all_ok? = false
              break
          end
          case sp
            Css.SimpleSelector(
              tag: sp_tag,
              id: _,
              classes: _,
              attrs: _,
              pseudos: _,
              pseudo_element?: sp_pe?,
              pseudo_elem: _
            ):
              if sp_pe?
                all_ok? = false
                break
              end
              case sp_tag
                Some(t) if t != "*":
                  if not tags.contains?(t)
                    tags = tags.append(t)
                  end
                Some(_) | None:
                  all_ok? = false
                  break
              end
          end
        end
        if all_ok? and not tags.empty?
          return Some(tags)
        end
      end
    end
  end
  None
end

fn add_idx_entry(
  m: Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  key: Text,
  entry: (
    ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
    (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
    (List(Text), List(Text), List(Text), Bool, Bool),
    List((Option(Css.Combinator), Css.SimpleSelector))
  )
) : Map(
  Text,
  List(
    (
      ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
      (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
      (List(Text), List(Text), List(Text), Bool, Bool),
      List((Option(Css.Combinator), Css.SimpleSelector))
    )
  )
)
  prev = m.get(key) or []
  m.set(key, prev.append(entry))
end

fn scan_rule_decl_flags(decls: List(Css.Declaration)) : (Bool, Bool, Bool)
  var r_custom? = false
  var r_imp? = false
  var has_useful_content? = false
  for d in decls
    case d
      Css.Declaration(property: dp, value: dv, important?: dimp?):
        if dp.starts_with?("--")
          r_custom? = true
        end
        if dimp?
          r_imp? = true
        end
        if dp == "content"
          if dv.contains?("var(") or dv.contains?("VAR(") or parse_css_content(dv) is Some(_)
            has_useful_content? = true
          end
        end
    end
  end
  (r_custom?, r_imp?, has_useful_content?)
end

fn add_items_to_set(s_in: Set(Text), items: List(Text)) : Set(Text)
  return s_in if items.empty?
  var out = s_in
  for item in items
    if not out.has?(item)
      out = out.add(item)
    end
  end
  out
end

fn insert_pseudo_entry(
  p_buckets: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  ls_id: Option(Text),
  ls_classes: List(Text),
  ls_tag: Option(Text),
  ls_attrs: List(Css.AttrSelector),
  class_counts: Map(Text, Int),
  entry: (
    ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
    (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
    (List(Text), List(Text), List(Text), Bool, Bool),
    List((Option(Css.Combinator), Css.SimpleSelector))
  )
) : (
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  List(
    (
      ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
      (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
      (List(Text), List(Text), List(Text), Bool, Bool),
      List((Option(Css.Combinator), Css.SimpleSelector))
    )
  )
)
  (p_by_id, p_by_class, p_by_tag, p_by_attr, p_universal) = p_buckets
  case ls_id
    Some(id_name): (
      add_idx_entry(p_by_id, id_name, entry),
      p_by_class,
      p_by_tag,
      p_by_attr,
      p_universal
    )
    None:
      case rarest_class(ls_classes, class_counts)
        Some(cls_name): (
          p_by_id,
          add_idx_entry(p_by_class, cls_name, entry),
          p_by_tag,
          p_by_attr,
          p_universal
        )
        None:
          case ls_tag
            Some(tag_name) if tag_name != "*": (
              p_by_id,
              p_by_class,
              add_idx_entry(p_by_tag, tag_name, entry),
              p_by_attr,
              p_universal
            )
            Some(_) | None:
              case ls_attrs.first
                Some(Css.AttrSelector(name: a_name, op: _, value: _)): (
                  p_by_id,
                  p_by_class,
                  p_by_tag,
                  add_idx_entry(p_by_attr, a_name, entry),
                  p_universal
                )
                None: (p_by_id, p_by_class, p_by_tag, p_by_attr, p_universal.append(entry))
              end
          end
      end
  end
end

fn insert_norm_entry(
  norm_b: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  ls_id: Option(Text),
  ls_classes: List(Text),
  ls_tag: Option(Text),
  ls_attrs: List(Css.AttrSelector),
  ls_pseudos: List(Text),
  class_counts: Map(Text, Int),
  not_cache: Map(Text, List(Css.ComplexSelector)),
  entry: (
    ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
    (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
    (List(Text), List(Text), List(Text), Bool, Bool),
    List((Option(Css.Combinator), Css.SimpleSelector))
  )
) : (
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  Map(
    Text,
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  List(
    (
      ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
      (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
      (List(Text), List(Text), List(Text), Bool, Bool),
      List((Option(Css.Combinator), Css.SimpleSelector))
    )
  )
)
  (by_id, by_class, by_tag, by_attr, universal) = norm_b
  case ls_id
    Some(id_name): (add_idx_entry(by_id, id_name, entry), by_class, by_tag, by_attr, universal)
    None:
      case rarest_class(ls_classes, class_counts)
        Some(cls_name): (
          by_id,
          add_idx_entry(by_class, cls_name, entry),
          by_tag,
          by_attr,
          universal
        )
        None:
          case ls_tag
            Some(tag_name) if tag_name != "*": (
              by_id,
              by_class,
              add_idx_entry(by_tag, tag_name, entry),
              by_attr,
              universal
            )
            Some(_) | None:
              case ls_attrs.first
                Some(Css.AttrSelector(name: a_name, op: _, value: _)): (
                  by_id,
                  by_class,
                  by_tag,
                  add_idx_entry(by_attr, a_name, entry),
                  universal
                )
                None:
                  if ls_pseudos.contains?("root")
                    (by_id, by_class, add_idx_entry(by_tag, "html", entry), by_attr, universal)
                  else if universal_where_tags(ls_pseudos, not_cache) is Some(wtags)
                    var bt = by_tag
                    for wt in wtags
                      bt = add_idx_entry(bt, wt, entry)
                    end
                    (by_id, by_class, bt, by_attr, universal)
                  else
                    (by_id, by_class, by_tag, by_attr, universal.append(entry))
                  end
              end
          end
      end
  end
end

fn build_rule_index(
  sheets: List((Int, Css.Stylesheet)),
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text),
  present_attrs: Set(Text),
  class_counts: Map(Text, Int)
) : (
  (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  (Bool, Bool, Set(Text), Set(Text), Set(Text)),
  Map(Text, List(Css.ComplexSelector)),
  Int
)
  var norm_b = ({}, {}, {}, {}, [])
  var pseudo_b = ({}, {}, {}, {}, [])
  var has_pseudo? = false
  var needs_sib? = false
  var used_anc_classes = Set.empty
  var used_anc_tags = Set.empty
  var used_anc_ids = Set.empty
  var not_cache = {}
  var order = 0
  var total = 0
  for (origin, sheet) in sheets
    for rule in sheet.rules
      (rule_sels, rule_decls) = case rule
        Css.Rule(selectors: rs, declarations: rd): (rs, rd)
      end
      continue if rule_decls.empty?
      (r_custom?, r_imp?, has_useful_content?) = scan_rule_decl_flags(rule_decls)
      for sel in rule_sels
        (sel_parts, sel_spec) = case sel
          Css.ComplexSelector(parts: sp, specificity: ss): (sp, ss)
        end
        continue if sel_parts.empty?
        (_, last_simple) = case sel_parts.last
          Some(p): p
          None: break
        end
        (ls_tag, ls_id, ls_classes, ls_attrs, ls_pseudos, is_pseudo_rule?, ls_pe_name) = case last_simple
          Css.SimpleSelector(
            tag: a,
            id: b,
            classes: c,
            attrs: d,
            pseudos: e,
            pseudo_element?: f,
            pseudo_elem: g
          ): (a, b, c, d, e, f, g)
        end
        if is_pseudo_rule?
          continue if not has_useful_content?
          case ls_pe_name
            Some("before") | Some("after"): Unit
            Some(_) | None: continue
          end
        end
        total += 1
        continue if not selector_possible?(
          sel_parts,
          present_tags,
          present_classes,
          present_ids,
          present_attrs
        )
        single_part? = sel_parts.size == 1
        (req_cls, req_tags, req_ids, anc_exact?) = if single_part?
          ([], [], [], false)
        else
          ancestor_requirements(sel_parts)
        end
        used_anc_classes = add_items_to_set(used_anc_classes, req_cls)
        used_anc_tags = add_items_to_set(used_anc_tags, req_tags)
        used_anc_ids = add_items_to_set(used_anc_ids, req_ids)
        not_cache = cache_sel_nested_pseudos(sel_parts, not_cache)
        if not needs_sib? and selector_needs_sibling_info?(sel_parts, not_cache)
          needs_sib? = true
        end
        entry = (
          (
            (origin, sel_spec, order),
            (r_custom?, r_imp?),
            rule_decls,
            if is_pseudo_rule?: ls_pe_name else: None
          ),
          (ls_tag, ls_id, ls_classes, ls_attrs, ls_pseudos),
          (req_cls, req_tags, req_ids, anc_exact?, single_part?),
          sel_parts
        )
        order += 1
        if is_pseudo_rule?
          has_pseudo? = true
          pseudo_b = insert_pseudo_entry(
            pseudo_b,
            ls_id,
            ls_classes,
            ls_tag,
            ls_attrs,
            class_counts,
            entry
          )
        else
          norm_b = insert_norm_entry(
            norm_b,
            ls_id,
            ls_classes,
            ls_tag,
            ls_attrs,
            ls_pseudos,
            class_counts,
            not_cache,
            entry
          )
        end
      end
    end
  end
  (
    norm_b,
    pseudo_b,
    (has_pseudo?, needs_sib?, used_anc_classes, used_anc_tags, used_anc_ids),
    not_cache,
    total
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

fn unquote_font_token(raw: Text) : Text
  t = raw.trim
  if (t.starts_with?("\"") and t.ends_with?("\"")) or (t.starts_with?("'") and t.ends_with?("'"))
    bs = t.bytes
    return (bs.slice(1, bs.size - 1).decode_utf8 or t).trim
  end
  t
end

fn generic_font_keyword?(low: Text) : Bool
  low == "sans-serif" or
    low == "serif" or
    low == "monospace" or
    low == "cursive" or
    low == "fantasy" or
    low == "system-ui" or
    low == "ui-sans-serif" or
    low == "ui-serif" or
    low == "ui-monospace" or
    low == "inherit" or
    low == "initial" or
    low == "unset" or
    low == "none" or
    low.empty?
end

fn extract_primary_font_family(raw_val: Text) : Text
  for part in Css.split_comma_top_level(raw_val)
    tok = unquote_font_token(part)
    if not generic_font_keyword?(tok.ascii_lowercase)
      return tok
    end
  end
  ""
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
      out.font_family = if low == "inherit"
        parent.font_family
      else
        extract_primary_font_family(val)
      end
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

fn apply_resolved_decl(st: ComputedStyle, parent: ComputedStyle, prop: Text, val: Text) : ComputedStyle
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
    "background-image":
      low = val.ascii_lowercase
      if low == "none"
        out.bg_gradient = None
        out.bg_image_url = None
      else if val.contains?("(")
        var picked_url = None
        var picked_grad = None
        for layer in Css.split_comma_top_level(val)
          lt = layer.trim
          l_low = lt.ascii_lowercase
          if picked_url is None and l_low.contains?("url(") and Css.parse_css_url(lt) is Some(u)
            picked_url = Some(u)
          else if picked_grad is None and
            l_low.contains?("gradient(") and
            Css.parse_linear_gradient(lt) is Some(g)
            picked_grad = Some(g)
          end
        end
        if picked_url is Some(u)
          out.bg_image_url = Some(u)
          out.bg_gradient = case picked_grad
            Some(g) if g.stops.any?(fn(s) s.color.a > 0 end): Some(g)
            Some(_) | None: None
          end
        else if picked_grad is Some(g)
          out.bg_gradient = Some(g)
          out.bg_image_url = None
        end
      end
    "background":
      low = val.ascii_lowercase
      if low == "none" or low == "transparent"
        out.bg_color = None
        out.bg_gradient = None
        out.bg_image_url = None
      else if val.contains?("(") and
        not val.contains?(",") and
        low.contains?("gradient(") and
        Css.parse_linear_gradient(val) is Some(g)
        out.bg_gradient = Some(g)
        out.bg_image_url = None
      else if val.contains?("(") and
        not val.contains?(",") and
        low.contains?("url(") and
        Css.parse_css_url(val) is Some(u)
        out.bg_image_url = Some(u)
        out.bg_gradient = None
      else if not val.contains?(",") and Css.parse_color(val) is Some(c)
        out.bg_color = if c.a == 0: None else: Some(c)
        out.bg_gradient = None
        out.bg_image_url = None
      else
        out.bg_gradient = None
        out.bg_image_url = None
        var set_col? = false
        var picked_url = None
        var picked_grad = None
        has_grad? = val.contains?("(") and low.contains?("gradient(")
        has_url? = val.contains?("(") and low.contains?("url(")
        for layer in Css.split_comma_top_level(val)
          for tok in Css.split_ws_top_level(layer.trim)
            if picked_grad is None and has_grad? and Css.parse_linear_gradient(tok) is Some(g)
              picked_grad = Some(g)
            else if picked_url is None and has_url? and Css.parse_css_url(tok) is Some(u)
              picked_url = Some(u)
            else if not set_col? and Css.parse_color(tok) is Some(c)
              out.bg_color = if c.a == 0: None else: Some(c)
              set_col? = true
            end
          end
        end
        if picked_url is Some(u)
          out.bg_image_url = Some(u)
          out.bg_gradient = case picked_grad
            Some(g) if g.stops.any?(fn(s) s.color.a > 0 end): Some(g)
            Some(_) | None: None
          end
        else if picked_grad is Some(g)
          out.bg_gradient = Some(g)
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
      out.overflow_scroll? = low == "scroll" or low == "auto"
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

fn apply_decl_with_cache(
  st: ComputedStyle,
  parent: ComputedStyle,
  decl: Css.Declaration,
  vcache: Map(Text, Option(Text))
) : (ComputedStyle, Option(Map(Text, Option(Text))))
  raw_val = decl.value.trim
  case vcache.get(raw_val)
    Some(Some(cached_res)): (apply_resolved_decl(st, parent, decl.property, cached_res), None)
    Some(None): (st, None)
    None:
      r_opt = case resolve_vars(raw_val, st.custom_props, Set.empty, 0)
        Some(s): Some(s.trim)
        None: None
      end
      next_vc = vcache.set(raw_val, r_opt)
      next_st = case r_opt
        Some(res): apply_resolved_decl(st, parent, decl.property, res)
        None: st
      end
      (next_st, Some(next_vc))
  end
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
  case a
    Css.AttrSelector(name: a_name, op: a_op, value: a_val):
      case attr_in_list(attrs, a_name)
        None: false
        Some(val):
          case a_op
            Css.AttrExists: true
            Css.AttrExact: val == a_val
            Css.AttrWord: val.words.contains?(a_val)
            Css.AttrPrefix: not a_val.empty? and val.starts_with?(a_val)
            Css.AttrSuffix: not a_val.empty? and val.ends_with?(a_val)
            Css.AttrSubstr: not a_val.empty? and val.contains?(a_val)
          end
      end
  end
end

fn build_node_parents(doc: Dom.Document) : List(Int)
  var out = []
  for n in doc.nodes
    pid = case n
      Dom.Node(id: _, kind: _, parent: Some(v), children: _): v
      Dom.Node(id: _, kind: _, parent: None, children: _): -1
    end
    out = out.append(pid)
  end
  out
end

fn build_sibling_maps(doc: Dom.Document, node_tags: List(Option(Text))) : (
  Map(Int, Int),
  Map(Int, (Int, Int))
)
  var prev_sibs = {}
  var child_idxs = {}
  for n in doc.nodes
    n_children = case n
      Dom.Node(id: _, kind: _, parent: _, children: c): c
    end
    continue if n_children.empty?
    var elem_kids = []
    for cid in n_children
      if (node_tags.get(cid) or None) is Some(_)
        elem_kids = elem_kids.append(cid)
      end
    end
    tot = elem_kids.size
    if tot > 0
      var prev = -1
      var pos = 1
      for eid in elem_kids
        if prev >= 0
          prev_sibs = prev_sibs.set(eid, prev)
        end
        child_idxs = child_idxs.set(eid, (pos, tot))
        prev = eid
        pos += 1
      end
    end
  end
  (prev_sibs, child_idxs)
end

fn matches_pseudo_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  pseudo: Text
) : Bool
  ((doc, _, _, _), (_, _, child_idxs, not_cache)) = mctx
  if pseudo.contains?("(")
    if pseudo.starts_with?("not(") and pseudo.ends_with?(")")
      return case not_cache.get(pseudo)
        Some(not_sels):
          var ok = true
          for s in not_sels
            s_parts = s.parts
            if s_parts.size == 1
              (_, sp) = case s_parts.first
                Some(p): p
                None: continue
              end
              (sp_tag, sp_id, sp_classes, sp_attrs, sp_pseudos, sp_pe?) = case sp
                Css.SimpleSelector(
                  tag: a,
                  id: b,
                  classes: c,
                  attrs: d,
                  pseudos: e,
                  pseudo_element?: f,
                  pseudo_elem: _
                ): (a, b, c, d, e, f)
              end
              continue if sp_pe?
              if sp_tag is None and
                sp_id is None and
                sp_attrs.empty? and
                sp_pseudos.empty? and
                sp_classes.size == 1
                if el_classes.contains?(sp_classes.first or "")
                  ok = false
                  break
                end
              else if matches_simple_host_parts?(
                mctx,
                node_id,
                tag,
                el_classes,
                el_id,
                attrs,
                sp_tag,
                sp_id,
                sp_classes,
                sp_attrs,
                sp_pseudos
              )
                ok = false
                break
              end
            else if matches_complex_fast?(mctx, node_id, s_parts)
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
      return case not_cache.get(pseudo)
        Some(inner_sels):
          var hit = false
          for s in inner_sels
            s_parts = s.parts
            if s_parts.size == 1
              (_, sp) = case s_parts.first
                Some(p): p
                None: continue
              end
              (sp_tag, sp_id, sp_classes, sp_attrs, sp_pseudos, sp_pe?) = case sp
                Css.SimpleSelector(
                  tag: a,
                  id: b,
                  classes: c,
                  attrs: d,
                  pseudos: e,
                  pseudo_element?: f,
                  pseudo_elem: _
                ): (a, b, c, d, e, f)
              end
              if not sp_pe? and
                matches_simple_host_parts?(
                  mctx,
                  node_id,
                  tag,
                  el_classes,
                  el_id,
                  attrs,
                  sp_tag,
                  sp_id,
                  sp_classes,
                  sp_attrs,
                  sp_pseudos
                )
                hit = true
                break
              end
            else if matches_complex_fast?(mctx, node_id, s_parts)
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
    else if pseudo.starts_with?("nth-child(") and pseudo.ends_with?(")")
      bs = pseudo.bytes
      arg = (bs.slice(10, bs.size - 1).decode_utf8 or "").trim
      return case child_idxs.get(node_id)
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
    end
    return false
  end
  if pseudo == "first-child"
    return case child_idxs.get(node_id)
      Some((pos, _)): pos == 1
      None: false
    end
  else if pseudo == "last-child"
    return case child_idxs.get(node_id)
      Some((pos, total)): pos == total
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
  else if pseudo == "root"
    return tag == "html"
  else if pseudo == "only-child"
    return case child_idxs.get(node_id)
      Some((_, total)): total == 1
      None: false
    end
  end
  false
end

fn matches_simple_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  sel: Css.SimpleSelector
) : Bool
  (s_tag, s_id, s_classes, s_attrs, s_pseudos, s_pe?) = case sel
    Css.SimpleSelector(
      tag: a,
      id: b,
      classes: c,
      attrs: d,
      pseudos: e,
      pseudo_element?: f,
      pseudo_elem: _
    ): (a, b, c, d, e, f)
  end
  return false if s_pe?
  ((doc, node_tags, node_classes, node_ids), _) = mctx
  tag = case node_tags.get(node_id)
    Some(Some(t)): t
    Some(None) | None: return false
  end
  case s_tag
    Some(want_tag) if want_tag != "*" and want_tag != tag: return false
    Some(_): Unit
    None: Unit
  end
  var el_id_loaded? = false
  var el_id_val = None
  case s_id
    Some(want_id):
      el_id_val = case node_ids.get(node_id)
        Some(v): v
        None: None
      end
      el_id_loaded? = true
      return false if el_id_val != Some(want_id)
    None: Unit
  end
  var n_cls = []
  var cls_loaded? = false
  if not s_classes.empty?
    n_cls = node_classes.get(node_id) or []
    cls_loaded? = true
    for cls in s_classes
      return false if not n_cls.contains?(cls)
    end
  end
  if not s_attrs.empty? or not s_pseudos.empty?
    attrs = node_attrs(doc, node_id)
    for a in s_attrs
      return false if not matches_attr_fast?(attrs, a)
    end
    if not s_pseudos.empty?
      p_cls = if cls_loaded?: n_cls else: (node_classes.get(node_id) or [])
      p_id = if el_id_loaded?
        el_id_val
      else
        case node_ids.get(node_id)
          Some(v): v
          None: None
        end
      end
      for p in s_pseudos
        return false if not matches_pseudo_fast?(mctx, node_id, tag, p_cls, p_id, attrs, p)
      end
    end
  end
  true
end

fn match_combinator_parents_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  comb: Css.Combinator,
  parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  parent_pos: Int
) : Bool
  ((_, node_tags, _, _), (node_parents, prev_sibs, _, _)) = mctx
  case comb
    Css.CombChild:
      pid = node_parents.get(node_id) or -1
      if pid < 0
        false
      else
        match_from_fast?(mctx, pid, parts, parent_pos)
      end
    Css.CombDescendant:
      var cur = node_parents.get(node_id) or -1
      while cur >= 0
        if (node_tags.get(cur) or None) is Some(_)
          return true if match_from_fast?(mctx, cur, parts, parent_pos)
        end
        cur = node_parents.get(cur) or -1
      end
      false
    Css.CombAdjSibling:
      case prev_sibs.get(node_id)
        Some(sid): match_from_fast?(mctx, sid, parts, parent_pos)
        None: false
      end
    Css.CombGenSibling:
      var cur = prev_sibs.get(node_id)
      while cur is Some(sid)
        return true if match_from_fast?(mctx, sid, parts, parent_pos)
        cur = prev_sibs.get(sid)
      end
      false
  end
end

fn match_from_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  idx_pos: Int
) : Bool
  (comb_opt, simple) = case parts.get(idx_pos)
    Some(p): p
    None: return false
  end
  return false if not matches_simple_fast?(mctx, node_id, simple)
  return true if idx_pos == 0

  comb = case comb_opt
    Some(c): c
    None: return false
  end
  match_combinator_parents_fast?(mctx, node_id, comb, parts, idx_pos - 1)
end

fn matches_complex_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  parts: List((Option(Css.Combinator), Css.SimpleSelector))
) : Bool
  return false if parts.empty?
  match_from_fast?(mctx, node_id, parts, parts.size - 1)
end

fn matches_complex_parents_fast?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  parts: List((Option(Css.Combinator), Css.SimpleSelector))
) : Bool
  return false if parts.size <= 1
  last_pos = parts.size - 1
  (comb_opt, _) = case parts.get(last_pos)
    Some(p): p
    None: return false
  end
  comb = case comb_opt
    Some(c): c
    None: return false
  end
  match_combinator_parents_fast?(mctx, node_id, comb, parts, last_pos - 1)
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

ua_box_body = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_body, zero_e)
ua_box_p = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_p, zero_e)
ua_box_list = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_p, ua_p_list)
ua_box_li = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_li, zero_e)
ua_box_h1 = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_h1, zero_e)
ua_box_h2 = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_h2, zero_e)
ua_box_h3 = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_h3, zero_e)
ua_box_h4 = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, ua_m_h4, zero_e)
ua_box_code = mk_ua_box(Some(ua_col_code_bg), default_brd_c, zero_e, 3.0, zero_e, ua_p_code)
ua_box_pre = mk_ua_box(Some(ua_col_code_bg), default_brd_c, zero_e, 6.0, ua_m_pre, ua_p_pre)
ua_box_bq = mk_ua_box(no_bg_col, ua_col_bq_brd, ua_b_bq, 0.0, ua_m_bq, ua_p_bq)
ua_box_hr = mk_ua_box(no_bg_col, ua_col_hr, ua_b_hr, 0.0, ua_m_hr, zero_e)
ua_box_td = mk_ua_box(no_bg_col, default_brd_c, zero_e, 0.0, zero_e, ua_p_td)

ua_block_tags = [
  "html",
  "div",
  "section",
  "article",
  "main",
  "header",
  "footer",
  "nav",
  "aside",
  "figure",
  "figcaption",
  "form",
  "fieldset",
  "dl",
  "dt",
  "dd",
  "address",
  "details"
]
  .to_set

ua_hide_tags = ["head", "script", "style", "meta", "link", "title", "noscript", "template"].to_set

ua_styled_tags = [
  "body",
  "p",
  "a",
  "li",
  "ul",
  "ol",
  "h1",
  "h2",
  "h3",
  "h4",
  "h5",
  "h6",
  "strong",
  "b",
  "em",
  "i",
  "code",
  "pre",
  "kbd",
  "samp",
  "tt",
  "blockquote",
  "hr",
  "table",
  "tr",
  "td",
  "th",
  "button",
  "input",
  "textarea",
  "select",
  "center",
  "summary"
]
  .to_set

pres_attr_names = ["hidden", "bgcolor", "color", "align", "width"].to_set

fn make_ua_styled_parts(
  c_grp: (Css.Color, Float, Float, Bool),
  t_grp: (Bool, Bool, Bool, TextAlign, Text),
  m_grp: (TextTransform, Bool, Bool, Bool),
  tag: Text
) : (
  Display,
  (Css.Color, Float, Float, Bool),
  (Bool, Bool, Bool, TextAlign, Text),
  (TextTransform, Bool, Bool, Bool),
  (Option(Css.Color), Css.Color, Edges, Float, Edges, Edges)
)
  (col, fs, lh, b?) = c_grp
  (it?, un?, mo?, ta, ffam) = t_grp
  (tt, _wsp?, wsn?, vh?) = m_grp
  case tag
    "p": (DisplayBlock, c_grp, t_grp, m_grp, ua_box_p)
    "a": (
      DisplayInline,
      (ua_col_link, fs, lh, b?),
      (it?, true, mo?, ta, ffam),
      m_grp,
      default_ua_box
    )
    "li": (DisplayListItem, c_grp, t_grp, m_grp, ua_box_li)
    "ul" | "ol": (DisplayBlock, c_grp, t_grp, m_grp, ua_box_list)
    "strong" | "b": (DisplayInline, (col, fs, lh, true), t_grp, m_grp, default_ua_box)
    "em" | "i": (DisplayInline, c_grp, (true, un?, mo?, ta, ffam), m_grp, default_ua_box)
    "td": (DisplayTableCell, c_grp, t_grp, m_grp, ua_box_td)
    "th": (DisplayTableCell, (col, fs, lh, true), t_grp, m_grp, ua_box_td)
    "tr": (DisplayTableRow, c_grp, t_grp, m_grp, default_ua_box)
    "table": (DisplayTable, c_grp, t_grp, m_grp, default_ua_box)
    "h1": (DisplayBlock, (col, 30.0, lh, true), t_grp, m_grp, ua_box_h1)
    "h2": (DisplayBlock, (col, 24.0, lh, true), t_grp, m_grp, ua_box_h2)
    "h3": (DisplayBlock, (col, 19.0, lh, true), t_grp, m_grp, ua_box_h3)
    "h4" | "h5" | "h6": (DisplayBlock, (col, 16.0, lh, true), t_grp, m_grp, ua_box_h4)
    "code": (DisplayInline, c_grp, (it?, un?, true, ta, ffam), m_grp, ua_box_code)
    "pre": (DisplayBlock, c_grp, (it?, un?, true, ta, ffam), (tt, true, wsn?, vh?), ua_box_pre)
    "kbd" | "samp" | "tt": (DisplayInline, c_grp, (it?, un?, true, ta, ffam), m_grp, default_ua_box)
    "button" | "input" | "textarea" | "select": (
      DisplayInlineBlock,
      (col, 14.0, lh, b?),
      t_grp,
      m_grp,
      default_ua_box
    )
    "body": (DisplayBlock, (ua_col_body, 16.0, 1.45, b?), t_grp, m_grp, ua_box_body)
    "blockquote": (DisplayBlock, (ua_col_bq_fg, fs, lh, b?), t_grp, m_grp, ua_box_bq)
    "hr": (DisplayBlock, c_grp, t_grp, m_grp, ua_box_hr)
    "center": (DisplayBlock, c_grp, (it?, un?, mo?, AlignTextCenter, ffam), m_grp, default_ua_box)
    "summary": (DisplayBlock, (col, fs, lh, true), t_grp, m_grp, default_ua_box)
    _: (DisplayInline, c_grp, t_grp, m_grp, default_ua_box)
  end
end

fn make_ua_style(
  inh: (
    (Css.Color, Float, Float, Bool),
    (Bool, Bool, Bool, TextAlign, Text),
    (TextTransform, Bool, Bool, Bool),
    Map(Text, Text)
  ),
  tag: Text
) : ComputedStyle
  (c_grp, t_grp, m_grp, cp) = inh
  if ua_block_tags.has?(tag)
    return build_element_style(c_grp, t_grp, m_grp, cp, DisplayBlock, default_ua_box)
  end
  if ua_hide_tags.has?(tag)
    return build_element_style(c_grp, t_grp, m_grp, cp, DisplayNone, default_ua_box)
  end
  if not ua_styled_tags.has?(tag)
    return build_element_style(c_grp, t_grp, m_grp, cp, DisplayInline, default_ua_box)
  end
  (disp, uc, ut, um, ubox) = make_ua_styled_parts(c_grp, t_grp, m_grp, tag)
  build_element_style(uc, ut, um, cp, disp, ubox)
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
    else if pres_attr_names.has?(ak)
      if ak == "hidden"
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

fn rule_key_le?(a: (Int, Int, (Int, Int, Int), Int), b: (Int, Int, (Int, Int, Int), Int)) : Bool
  if a.0 != b.0
    return a.0 < b.0
  end
  sa = a.2
  sb = b.2
  if sa.0 != sb.0
    return sa.0 < sb.0
  end
  if sa.1 != sb.1
    return sa.1 < sb.1
  end
  if sa.2 != sb.2
    return sa.2 < sb.2
  end
  a.3 <= b.3
end

fn sort_matched(items: List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration)))) : List(
  ((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))
)
  n = items.size
  return items if n <= 1
  if n == 2
    if items.get(0) is Some(a) and items.get(1) is Some(b)
      return if rule_key_le?(a.0, b.0): items else: [b, a]
    end
    return items
  end
  if n == 3
    if items.get(0) is Some(a) and items.get(1) is Some(b) and items.get(2) is Some(c)
      (x, y) = if rule_key_le?(a.0, b.0): (a, b) else: (b, a)
      if rule_key_le?(y.0, c.0)
        return [x, y, c]
      else if rule_key_le?(x.0, c.0)
        return [x, c, y]
      else
        return [c, x, y]
      end
    end
    return items
  end
  items.sort_by(fn(item)
    k = item.0
    (k.0, k.2.0, k.2.1, k.2.2, k.3)
  end)
end

fn matches_simple_host_parts?(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  s_tag: Option(Text),
  s_id: Option(Text),
  s_classes: List(Text),
  s_attrs: List(Css.AttrSelector),
  s_pseudos: List(Text)
) : Bool
  case s_tag
    Some(wt) if wt != "*" and wt != tag: return false
    Some(_): Unit
    None: Unit
  end
  if s_id is Some(wi)
    return false if el_id != Some(wi)
  end
  if not s_classes.empty?
    for cls in s_classes
      return false if not el_classes.contains?(cls)
    end
  end
  if not s_attrs.empty?
    for a in s_attrs
      return false if not matches_attr_fast?(attrs, a)
    end
  end
  if not s_pseudos.empty?
    for p in s_pseudos
      return false if not matches_pseudo_fast?(mctx, node_id, tag, el_classes, el_id, attrs, p)
    end
  end
  true
end

fn pseudo_candidates(
  tag: Text,
  classes: List(Text),
  id_opt: Option(Text),
  attrs: List((Text, Text)),
  p_buckets: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  )
) : List(
  (
    ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
    (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
    (List(Text), List(Text), List(Text), Bool, Bool),
    List((Option(Css.Combinator), Css.SimpleSelector))
  )
)
  (p_by_id, p_by_class, p_by_tag, p_by_attr, p_universal) = p_buckets
  var out = p_universal
  if not p_by_tag.empty?
    if p_by_tag.get(tag) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not p_by_class.empty?
    for cls in classes
      if p_by_class.get(cls) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  if not p_by_id.empty? and id_opt is Some(id_name)
    if p_by_id.get(id_name) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not p_by_attr.empty?
    for (ak, _) in attrs
      if p_by_attr.get(ak) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  out
end

fn pseudo_maybe_matches?(
  tag: Text,
  classes: List(Text),
  id_opt: Option(Text),
  attrs: List((Text, Text)),
  p_buckets: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  )
) : Bool
  (p_by_id, p_by_class, p_by_tag, p_by_attr, p_universal) = p_buckets
  return true if not p_universal.empty?
  return true if not p_by_tag.empty? and p_by_tag.has?(tag)
  if not p_by_id.empty? and id_opt is Some(id_name)
    return true if p_by_id.has?(id_name)
  end
  if not p_by_class.empty? and not classes.empty?
    for cls in classes
      return true if p_by_class.has?(cls)
    end
  end
  if not p_by_attr.empty? and not attrs.empty?
    for (ak, _) in attrs
      return true if p_by_attr.has?(ak)
    end
  end
  false
end

fn resolve_pseudo_content(
  items: List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))),
  custom_props: Map(Text, Text)
) : Option(Text)
  sorted = if items.size > 1: sort_matched(items) else: items
  var res = None
  for (_, decls) in sorted
    for d in decls
      case d
        Css.Declaration(property: dp, value: dv, important?: _):
          if dp == "content"
            raw_v = dv.trim
            v = if raw_v.contains?("var(") or raw_v.contains?("VAR(")
              resolve_vars(raw_v, custom_props, Set.empty, 0) or ""
            else
              raw_v
            end
            res = parse_css_content(v)
          end
      end
    end
  end
  res
end

fn apply_pseudo_rules(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  p_buckets: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  ),
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  st_in: ComputedStyle,
  my_anc_classes: Set(Text),
  my_anc_tags: Set(Text),
  my_anc_ids: Set(Text)
) : ComputedStyle
  pcands = pseudo_candidates(tag, el_classes, el_id, attrs, p_buckets)
  return st_in if pcands.empty?
  var before_m = []
  var after_m = []
  for cand in pcands
    (c_meta, c_ls, c_anc, c_parts) = cand
    ((c_origin, c_spec, c_order), _, c_decls, c_pe) = c_meta
    (ls_tag, ls_id, ls_classes, ls_attrs, ls_pseudos) = c_ls
    (req_anc_cls, req_anc_tags, req_anc_ids, anc_exact?, single_part?) = c_anc
    continue if not matches_simple_host_parts?(
      mctx,
      node_id,
      tag,
      el_classes,
      el_id,
      attrs,
      ls_tag,
      ls_id,
      ls_classes,
      ls_attrs,
      ls_pseudos
    )
    if not single_part?
      var anc_ok = true
      for rc in req_anc_cls
        if not my_anc_classes.has?(rc)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
      for rt in req_anc_tags
        if not my_anc_tags.has?(rt)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
      for ri in req_anc_ids
        if not my_anc_ids.has?(ri)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
      if not anc_exact?
        continue if not matches_complex_parents_fast?(mctx, node_id, c_parts)
      end
    end
    key = (c_origin, 0, c_spec, c_order)
    if c_pe == Some("before")
      before_m = before_m.append((key, c_decls))
    else if c_pe == Some("after")
      after_m = after_m.append((key, c_decls))
    end
  end
  if before_m.empty? and after_m.empty?
    return st_in
  end
  var out = st_in
  cp = out.custom_props
  if not before_m.empty?
    out.before_content = resolve_pseudo_content(before_m, cp)
  end
  if not after_m.empty?
    out.after_content = resolve_pseudo_content(after_m, cp)
  end
  out
end

fn candidate_rules(
  tag: Text,
  classes: List(Text),
  id_opt: Option(Text),
  attrs: List((Text, Text)),
  norm_b: (
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    Map(
      Text,
      List(
        (
          ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
          (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
          (List(Text), List(Text), List(Text), Bool, Bool),
          List((Option(Css.Combinator), Css.SimpleSelector))
        )
      )
    ),
    List(
      (
        ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
        (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
        (List(Text), List(Text), List(Text), Bool, Bool),
        List((Option(Css.Combinator), Css.SimpleSelector))
      )
    )
  )
) : List(
  (
    ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
    (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
    (List(Text), List(Text), List(Text), Bool, Bool),
    List((Option(Css.Combinator), Css.SimpleSelector))
  )
)
  (by_id, by_class, by_tag, by_attr, universal) = norm_b
  var out = universal
  if not by_tag.empty?
    if by_tag.get(tag) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not by_class.empty?
    for cls in classes
      if by_class.get(cls) is Some(list)
        out = if out.empty?: list else: out.concat(list)
      end
    end
  end
  if not by_id.empty? and id_opt is Some(id_name)
    if by_id.get(id_name) is Some(list)
      out = if out.empty?: list else: out.concat(list)
    end
  end
  if not by_attr.empty?
    for (ak, _) in attrs
      if by_attr.get(ak) is Some(list)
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

fn match_element_candidates(
  mctx: (
    (Dom.Document, List(Option(Text)), List(List(Text)), List(Option(Text))),
    (List(Int), Map(Int, Int), Map(Int, (Int, Int)), Map(Text, List(Css.ComplexSelector)))
  ),
  node_id: Int,
  tag: Text,
  el_classes: List(Text),
  el_id: Option(Text),
  attrs: List((Text, Text)),
  my_anc_classes: Set(Text),
  my_anc_tags: Set(Text),
  my_anc_ids: Set(Text),
  cands: List(
    (
      ((Int, (Int, Int, Int), Int), (Bool, Bool), List(Css.Declaration), Option(Text)),
      (Option(Text), Option(Text), List(Text), List(Css.AttrSelector), List(Text)),
      (List(Text), List(Text), List(Text), Bool, Bool),
      List((Option(Css.Combinator), Css.SimpleSelector))
    )
  )
) : (List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))), Bool)
  var matched = []
  var any_custom_or_imp? = false
  for cand in cands
    (c_meta, c_ls, c_anc, c_parts) = cand
    (ls_tag, ls_id, ls_classes, ls_attrs, ls_pseudos) = c_ls
    case ls_tag
      Some(wt) if wt != "*" and wt != tag: continue
      Some(_): Unit
      None: Unit
    end
    if ls_id is Some(wi)
      continue if el_id != Some(wi)
    end
    (req_anc_cls, req_anc_tags, req_anc_ids, anc_exact?, single_part?) = c_anc
    if not single_part?
      var anc_ok = true
      for rc in req_anc_cls
        if not my_anc_classes.has?(rc)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
      for rt in req_anc_tags
        if not my_anc_tags.has?(rt)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
      for ri in req_anc_ids
        if not my_anc_ids.has?(ri)
          anc_ok = false
          break
        end
      end
      continue if not anc_ok
    end
    if not ls_classes.empty?
      var cls_ok = true
      for cls in ls_classes
        if not el_classes.contains?(cls)
          cls_ok = false
          break
        end
      end
      continue if not cls_ok
    end
    if not ls_attrs.empty?
      var attr_ok = true
      for a in ls_attrs
        if not matches_attr_fast?(attrs, a)
          attr_ok = false
          break
        end
      end
      continue if not attr_ok
    end
    if not ls_pseudos.empty?
      var p_ok = true
      for p in ls_pseudos
        if not matches_pseudo_fast?(mctx, node_id, tag, el_classes, el_id, attrs, p)
          p_ok = false
          break
        end
      end
      continue if not p_ok
    end
    if not single_part? and not anc_exact?
      continue if not matches_complex_parents_fast?(mctx, node_id, c_parts)
    end
    ((c_origin, c_spec, c_order), (c_custom?, c_imp?), c_decls, _) = c_meta
    if c_custom? or c_imp?
      any_custom_or_imp? = true
    end
    key = (c_origin, 0, c_spec, c_order)
    matched = matched.append((key, c_decls))
  end
  sorted = if matched.size > 1: sort_matched(matched) else: matched
  (sorted, any_custom_or_imp?)
end

fn apply_decl_seq(
  st_in: ComputedStyle,
  parent_style: ComputedStyle,
  decls: List(Css.Declaration),
  vcache_in: Map(Text, Option(Text)),
  vc_dirty_in: Bool,
  skip_custom?: Bool
) : (ComputedStyle, Map(Text, Option(Text)), Bool)
  var st = st_in
  var vcache = vcache_in
  var vc_dirty? = vc_dirty_in
  for d in decls
    (dp, rv) = case d
      Css.Declaration(property: p, value: v, important?: _): (p, v)
    end
    if skip_custom? and dp.starts_with?("--")
      continue
    end
    if rv.contains?("(") and (rv.contains?("var(") or rv.contains?("VAR("))
      (nst, upd_vc) = apply_decl_with_cache(st, parent_style, d, vcache)
      st = nst
      if upd_vc is Some(nv)
        vcache = nv
        vc_dirty? = true
      end
    else
      st = apply_resolved_decl(st, parent_style, dp, rv.trim)
    end
  end
  (st, vcache, vc_dirty?)
end

fn resolve_custom_props_list(decls: List(Css.Declaration), cp_in: Map(Text, Text)) : Map(Text, Text)
  var cp = cp_in
  for d in decls
    case d
      Css.Declaration(property: dp, value: raw_v, important?: _):
        if dp.starts_with?("--")
          dv = raw_v.trim
          v_res = if dv.contains?("var(") or dv.contains?("VAR(")
            resolve_vars(dv, cp, Set.empty, 0) or dv
          else
            dv
          end
          cp = cp.set(dp, v_res)
        end
    end
  end
  cp
end

fn apply_matched_decls(
  st_in: ComputedStyle,
  parent_style: ComputedStyle,
  sorted: List(((Int, Int, (Int, Int, Int), Int), List(Css.Declaration))),
  inline_decls: List(Css.Declaration),
  any_custom_or_imp?: Bool,
  var_caches_in: List(Map(Text, Option(Text))),
  cur_cp_ver_in: Int
) : (ComputedStyle, List(Map(Text, Option(Text))), Int)
  var st = st_in
  var var_caches = var_caches_in
  var cur_cp_ver = cur_cp_ver_in
  if not any_custom_or_imp?
    var vcache = var_caches.get(cur_cp_ver) or {}
    var vc_dirty? = false
    for (_, decls) in sorted
      (st1, vc1, vd1) = apply_decl_seq(st, parent_style, decls, vcache, vc_dirty?, false)
      st = st1
      vcache = vc1
      vc_dirty? = vd1
    end
    (st2, vc2, vd2) = apply_decl_seq(st, parent_style, inline_decls, vcache, vc_dirty?, false)
    st = st2
    vcache = vc2
    vc_dirty? = vd2
    if vc_dirty?
      var_caches = var_caches.set(cur_cp_ver, vcache) or stop "var_caches set"
    end
    return (st, var_caches, cur_cp_ver)
  end

  var normal_decls = []
  var important_decls = []
  var has_custom? = false
  for (_, decls) in sorted
    for d in decls
      (dp, dimp?) = case d
        Css.Declaration(property: p, value: _, important?: i): (p, i)
      end
      if dp.starts_with?("--")
        has_custom? = true
      end
      if dimp?
        important_decls = important_decls.append(d)
      else
        normal_decls = normal_decls.append(d)
      end
    end
  end
  for d in inline_decls
    (dp, dimp?) = case d
      Css.Declaration(property: p, value: _, important?: i): (p, i)
    end
    if dp.starts_with?("--")
      has_custom? = true
    end
    if dimp?
      important_decls = important_decls.append(d)
    else
      normal_decls = normal_decls.append(d)
    end
  end

  if has_custom?
    var cp = resolve_custom_props_list(normal_decls, st.custom_props)
    cp = resolve_custom_props_list(important_decls, cp)
    st.custom_props = cp
    cur_cp_ver = var_caches.size
    var_caches = var_caches.append({})
  end

  var vcache = var_caches.get(cur_cp_ver) or {}
  var vc_dirty? = false
  (st3, vc3, vd3) = apply_decl_seq(st, parent_style, normal_decls, vcache, vc_dirty?, true)
  st = st3
  vcache = vc3
  vc_dirty? = vd3
  (st4, vc4, vd4) = apply_decl_seq(st, parent_style, important_decls, vcache, vc_dirty?, true)
  st = st4
  vcache = vc4
  vc_dirty? = vd4
  if vc_dirty?
    var_caches = var_caches.set(cur_cp_ver, vcache) or stop "var_caches set"
  end
  (st, var_caches, cur_cp_ver)
end

## Computes cascaded and inherited `ComputedStyle` using a precomputed `DocSummary`.
fn compute_styles_with_summary(
  doc: Dom.Document,
  summary: DocSummary,
  author_sheets: List(Css.Stylesheet)
) : StyleTree
  ((present_tags, present_classes, present_ids, present_attrs), (node_tags, node_classes, node_ids)) =
  case summary
    DocSummary(
      present_tags: a,
      present_classes: b,
      present_ids: c,
      present_attrs: d,
      node_tags: e,
      node_classes: f,
      node_ids: g
    ): ((a, b, c, d), (e, f, g))
  end

  var all_sheets = []
  for s in author_sheets
    all_sheets = all_sheets.append((1, s))
  end
  class_counts = count_doc_classes(node_classes)
  idx = build_rule_index(
    all_sheets,
    present_tags,
    present_classes,
    present_ids,
    present_attrs,
    class_counts
  )
  (norm_b, pseudo_b, idx_info, not_cache, idx_total) = idx
  (has_pseudo?, needs_sib?, used_anc_classes, used_anc_tags, used_anc_ids) = idx_info
  (prev_sibs, child_idxs) = if needs_sib?
    build_sibling_maps(doc, node_tags)
  else
    ({}, {})
  end
  node_parents = build_node_parents(doc)
  mctx = (
    (doc, node_tags, node_classes, node_ids),
    (node_parents, prev_sibs, child_idxs, not_cache)
  )
  track_anc? = not used_anc_classes.empty? or not used_anc_tags.empty? or not used_anc_ids.empty?
  has_cellpadding? = present_attrs.has?("cellpadding")
  default_meta = (false, true, default_node_inherit)

  var computed = []
  var node_meta = []
  var child_anc_classes = []
  var child_anc_tags = []
  var child_anc_ids = []
  var node_cp_ver = []
  var var_caches = [{}]
  for n in doc.nodes
    (n_id, n_kind, n_parent, n_children) = case n
      Dom.Node(id: a, kind: b, parent: c, children: d): (a, b, c, d)
    end
    pid = case n_parent
      Some(p): p
      None: -1
    end
    parent_cp_ver = if pid >= 0: (node_cp_ver.get(pid) or 0) else: 0

    case n_kind
      Dom.NodeDocument:
        child_anc_classes = child_anc_classes.append(Set.empty)
        child_anc_tags = child_anc_tags.append(Set.empty)
        child_anc_ids = child_anc_ids.append(Set.empty)
        node_cp_ver = node_cp_ver.append(0)
        node_meta = node_meta.append(default_meta)
        computed = computed.append(root_default_style)
      Dom.NodeText(text: _) | Dom.NodeComment(text: _):
        (p_none?, p_reuse?, p_inh) = if pid >= 0
          node_meta.get(pid) or default_meta
        else
          default_meta
        end
        child_anc_classes = child_anc_classes.append(Set.empty)
        child_anc_tags = child_anc_tags.append(Set.empty)
        child_anc_ids = child_anc_ids.append(Set.empty)
        node_cp_ver = node_cp_ver.append(parent_cp_ver)
        text_st = if p_reuse?
          if pid >= 0: (computed.get(pid) or base_default_style) else: base_default_style
        else
          inherit_from_inh(p_inh)
        end
        node_meta = node_meta.append((p_none?, true, p_inh))
        computed = computed.append(text_st)
      Dom.NodeElement(tag: tag, attrs: attrs):
        (p_none?, _, p_inh) = if pid >= 0
          node_meta.get(pid) or default_meta
        else
          default_meta
        end
        if p_none?
          child_anc_classes = child_anc_classes.append(Set.empty)
          child_anc_tags = child_anc_tags.append(Set.empty)
          child_anc_ids = child_anc_ids.append(Set.empty)
          node_cp_ver = node_cp_ver.append(parent_cp_ver)
          node_meta = node_meta.append((true, true, default_node_inherit))
          computed = computed.append(
            if pid >= 0: (computed.get(pid) or base_default_style) else: base_default_style
          )
          continue
        end
        my_anc_classes = if track_anc? and pid >= 0
          child_anc_classes.get(pid) or Set.empty
        else
          Set.empty
        end
        my_anc_tags = if track_anc? and pid >= 0
          child_anc_tags.get(pid) or Set.empty
        else
          Set.empty
        end
        my_anc_ids = if track_anc? and pid >= 0
          child_anc_ids.get(pid) or Set.empty
        else
          Set.empty
        end
        el_classes = node_classes.get(n_id) or []
        el_id = case node_ids.get(n_id)
          Some(id_v): id_v
          None: None
        end
        if not track_anc? or n_children.empty?
          child_anc_classes = child_anc_classes.append(Set.empty)
          child_anc_tags = child_anc_tags.append(Set.empty)
          child_anc_ids = child_anc_ids.append(Set.empty)
        else
          var next_ac = my_anc_classes
          for c in el_classes
            if used_anc_classes.has?(c) and not next_ac.has?(c)
              next_ac = next_ac.add(c)
            end
          end
          var next_at = my_anc_tags
          if used_anc_tags.has?(tag) and not next_at.has?(tag)
            next_at = next_at.add(tag)
          end
          var next_ai = my_anc_ids
          if el_id is Some(id_name)
            if used_anc_ids.has?(id_name) and not next_ai.has?(id_name)
              next_ai = next_ai.add(id_name)
            end
          end
          child_anc_classes = child_anc_classes.append(next_ac)
          child_anc_tags = child_anc_tags.append(next_at)
          child_anc_ids = child_anc_ids.append(next_ai)
        end

        st0 = make_ua_style(p_inh, tag)
        (st_attrs, raw_style_opt) = apply_element_attrs_and_find_style(
          doc,
          n_id,
          tag,
          attrs,
          st0,
          has_cellpadding?
        )
        var st = st_attrs
        cands = candidate_rules(tag, el_classes, el_id, attrs, norm_b)
        if cands.empty? and raw_style_opt is None
          if has_pseudo? and pseudo_maybe_matches?(tag, el_classes, el_id, attrs, pseudo_b)
            st = apply_pseudo_rules(
              mctx,
              pseudo_b,
              n_id,
              tag,
              el_classes,
              el_id,
              attrs,
              st,
              my_anc_classes,
              my_anc_tags,
              my_anc_ids
            )
          end
          computed = computed.append(st)
          node_cp_ver = node_cp_ver.append(parent_cp_ver)
          node_meta = node_meta.append(
            if n_children.empty?: default_meta else: extract_node_meta(st)
          )
          continue
        end

        (sorted, any_c_imp?) = match_element_candidates(
          mctx,
          n_id,
          tag,
          el_classes,
          el_id,
          attrs,
          my_anc_classes,
          my_anc_tags,
          my_anc_ids,
          cands
        )
        inline_decls = case raw_style_opt
          Some(raw_style): if raw_style.trim.empty?: [] else: Css.parse_declarations(raw_style)
          None: []
        end
        var any_custom_or_imp? = any_c_imp?
        if not any_custom_or_imp?
          for d in inline_decls
            (dp, dimp?) = case d
              Css.Declaration(property: p, value: _, important?: i): (p, i)
            end
            if dp.starts_with?("--") or dimp?
              any_custom_or_imp? = true
              break
            end
          end
        end

        parent_style = if pid >= 0
          computed.get(pid) or base_default_style
        else
          base_default_style
        end
        (nst, next_vc, next_cp_ver) = apply_matched_decls(
          st,
          parent_style,
          sorted,
          inline_decls,
          any_custom_or_imp?,
          var_caches,
          parent_cp_ver
        )
        st = nst
        var_caches = next_vc

        if has_pseudo? and pseudo_maybe_matches?(tag, el_classes, el_id, attrs, pseudo_b)
          st = apply_pseudo_rules(
            mctx,
            pseudo_b,
            n_id,
            tag,
            el_classes,
            el_id,
            attrs,
            st,
            my_anc_classes,
            my_anc_tags,
            my_anc_ids
          )
        end

        node_cp_ver = node_cp_ver.append(next_cp_ver)
        node_meta = node_meta.append(if n_children.empty?: default_meta else: extract_node_meta(st))
        computed = computed.append(st)
    end
  end
  StyleTree(styles: computed, rule_count: idx_total + 65)
end

## Computes cascaded and inherited `ComputedStyle` for every node in `doc`.
fn compute_styles(doc: Dom.Document, author_sheets: List(Css.Stylesheet)) : StyleTree
  compute_styles_with_summary(doc, analyze_doc(doc), author_sheets)
end

## Looks up the `ComputedStyle` for DOM node `node_id`.
fn style_of(tree: StyleTree, node_id: Int) : ComputedStyle
  tree.styles.get(node_id) or base_default_style
end

## Collects deduplicated `background-image: url(...)` URLs from visible elements in `tree`.
fn collect_bg_image_urls(tree: StyleTree) : List(Text)
  var seen = Set.empty
  var out = []
  for st in tree.styles
    (disp, bg_u) = case st
      ComputedStyle(
        display: a,
        color: _,
        bg_color: _,
        bg_gradient: _,
        bg_image_url: b,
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
        white_space_pre?: _,
        white_space_nowrap?: _,
        text_transform: _,
        text_overflow_ellipsis?: _,
        float_mode: _,
        clear_mode: _,
        before_content: _,
        after_content: _,
        visibility_hidden?: _,
        custom_props: _
      ): (a, b)
    end
    continue if disp == DisplayNone
    if bg_u is Some(u)
      trimmed = u.trim
      if not trimmed.empty? and not seen.has?(trimmed)
        seen = seen.add(trimmed)
        out = out.append(trimmed)
      end
    end
  end
  out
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

## Returns `true` if any non-`display: none` node in `tree` uses `position: sticky`.
fn has_sticky?(tree: StyleTree) : Bool
  for st in tree.styles
    if st.display != DisplayNone and st.position == Css.PosSticky
      return true
    end
  end
  false
end

test "cascade resolves background linear-gradient, background-image url(), collect_bg_image_urls, and <details>/<summary>"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, hero_id) = Dom.add_element(d2, body_id, "div", [("id", "hero")])
  (d4, card_id) = Dom.add_element(d3, body_id, "div", [("id", "card")])
  (d5, det_id) = Dom.add_element(d4, body_id, "details", [])
  (d6, sum_id) = Dom.add_element(d5, det_id, "summary", [])
  (d7, hn_id) = Dom.add_element(d6, body_id, "div", [("id", "hn")])
  _ = html_id
  sheet = Css.parse_stylesheet(
    """
    :root { --c1: #0f172a; --c2: #0369a1; }
    #hero { background: linear-gradient(135deg, var(--c1), var(--c2)); }
    #card { background-image: url('/img/bg.png'); }
    #hn { background-image: url("triangle.svg"), linear-gradient(transparent, transparent); }
    """
  )
  st_tree = compute_styles(d7, [sheet])
  hero_st = style_of(st_tree, hero_id)
  assert hero_st.bg_gradient is Some(Css.LinearGradient(angle_deg: 135.0, stops: _))
  card_st = style_of(st_tree, card_id)
  assert card_st.bg_image_url == Some("/img/bg.png")
  hn_st = style_of(st_tree, hn_id)
  assert hn_st.bg_image_url == Some("triangle.svg")
  assert hn_st.bg_gradient is None
  assert collect_bg_image_urls(st_tree) == ["/img/bg.png", "triangle.svg"]
  assert style_of(st_tree, det_id).display == DisplayBlock
  sum_st = style_of(st_tree, sum_id)
  assert sum_st.display == DisplayBlock and sum_st.bold?
end

test "cascade resolves custom font_family inheritance, overflow_scroll?, and has_sticky?"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, hd_id) = Dom.add_element(d2, body_id, "div", [("id", "hdr")])
  (d4, txt_id) = Dom.add_text(d3, hd_id, "Sticky Header")
  (d5, box_id) = Dom.add_element(d4, body_id, "div", [("id", "box")])
  _ = html_id
  sh = Css.parse_stylesheet(
    """
    #hdr { position: sticky; top: 12px; font-family: "Web Sans", sans-serif; }
    #box { overflow: auto; }
    """
  )
  st = compute_styles(d5, [sh])
  assert has_sticky?(st)
  assert style_of(st, hd_id).position == Css.PosSticky
  assert style_of(st, txt_id).font_family == "Web Sans"
  assert style_of(st, box_id).overflow_scroll?
  assert style_of(st, box_id).overflow_hidden?
end
