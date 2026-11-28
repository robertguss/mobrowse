## CSS stylesheet parser, selector AST, specificity calculator, lengths, and color parser.
module Mobrowse.Css
expose Color(..),
BoxShadow(..),
GradientStop(..),
LinearGradient(..),
Length(..),
CalcOp(..),
CalcExpr(..),
Position(..),
TrackBound(..),
GridTrack(..),
GridPlacement(..),
Declaration(..),
AttrOp(..),
AttrSelector(..),
SimpleSelector(..),
Combinator(..),
ComplexSelector(..),
Rule(..),
FontFaceRule(..),
Stylesheet(..),
rgb,
rgba,
color_to_css,
parse_color,
parse_length,
parse_box_shadow,
parse_linear_gradient,
parse_css_url,
parse_font_faces,
compact_stylesheet,
parse_calc,
eval_calc,
parse_position,
parse_z_index,
parse_grid_tracks,
default_grid_placement,
parse_grid_placement,
parse_float_lenient,
strip_comments,
split_comma_top_level,
split_ws_top_level,
parse_declarations,
parse_selector_list,
parse_stylesheet,
parse_stylesheet_for_width,
parse_stylesheet_for_doc

## RGBA color with 0..255 channels.
struct Color
  r: Int
  g: Int
  b: Int
  a: Int
end

## Parsed CSS `box-shadow` value (`inset` ignored or skipped).
struct BoxShadow
  offset_x: Float
  offset_y: Float
  blur: Float
  spread: Float
  color: Color
end

## One stop inside a CSS `linear-gradient(...)` with normalized offset in `0.0..1.0`.
struct GradientStop
  pos: Float
  color: Color
end

## Parsed CSS `linear-gradient(...)` expression.
struct LinearGradient
  angle_deg: Float
  stops: List(GradientStop)
end

## Arithmetic operator inside CSS `calc(...)`.
enum CalcOp
  CalcAdd
  CalcSub
  CalcMul
  CalcDiv
end

## Parsed CSS `calc(...)` expression AST.
enum CalcExpr
  CalcNum(Float)
  CalcPx(Float)
  CalcEm(Float)
  CalcRem(Float)
  CalcPercent(Float)
  CalcBin(op: CalcOp, left: CalcExpr, right: CalcExpr)
end

## CSS length unit.
enum Length
  LenPx(Float)
  LenEm(Float)
  LenRem(Float)
  LenPercent(Float)
  LenAuto
  LenCalc(CalcExpr)
end

## CSS `position` property value.
enum Position
  PosStatic
  PosRelative
  PosAbsolute
  PosFixed
  PosSticky
end

## Min or max bound inside CSS `minmax(min, max)`.
enum TrackBound
  BoundLength(Length)
  BoundFr(Float)
  BoundAuto
end

## Single CSS Grid track sizing definition.
enum GridTrack
  TrackLength(Length)
  TrackFr(Float)
  TrackAuto
  TrackMinMax(min_bound: TrackBound, max_bound: TrackBound)
end

## Parsed CSS `grid-column` / `grid-row` line placement and span.
struct GridPlacement
  start: Option(Int)
  end_line: Option(Int)
  span: Int
end

## Single CSS property declaration.
struct Declaration
  property: Text
  value: Text
  important?: Bool
end

## Attribute selector matching operator.
enum AttrOp
  AttrExists
  AttrExact
  AttrWord
  AttrPrefix
  AttrSuffix
  AttrSubstr
end

## One `[attr...]` condition inside a simple selector.
struct AttrSelector
  name: Text
  op: AttrOp
  value: Text
end

## Compound simple selector (`div#main.card.active[data-x="1"]:first-child`).
struct SimpleSelector
  tag: Option(Text)
  id: Option(Text)
  classes: List(Text)
  attrs: List(AttrSelector)
  pseudos: List(Text)
  pseudo_element?: Bool
  pseudo_elem: Option(Text)
end

## Combinator connecting a simple selector to the preceding one.
enum Combinator
  CombDescendant
  CombChild
  CombAdjSibling
  CombGenSibling
end

## Chain of simple selectors with precomputed `(ids, class_attr_pseudo, tags)` specificity.
struct ComplexSelector
  parts: List((Option(Combinator), SimpleSelector))
  specificity: (Int, Int, Int)
end

## CSS rule pairing parsed selectors with declarations.
struct Rule
  selectors: List(ComplexSelector)
  declarations: List(Declaration)
end

## Extracted `@font-face` rule specifying a downloadable or inline webfont.
struct FontFaceRule
  family: Text
  src_url: Text
  format: Text
  bold?: Bool
  italic?: Bool
end

## Parsed CSS stylesheet.
struct Stylesheet
  rules: List(Rule)
end

## Constructs an opaque RGB `Color`.
fn rgb(r: Int, g: Int, b: Int) : Color
  Color(r: clamp_byte(r), g: clamp_byte(g), b: clamp_byte(b), a: 255)
end

## Constructs an RGBA `Color`.
fn rgba(r: Int, g: Int, b: Int, a: Int) : Color
  Color(r: clamp_byte(r), g: clamp_byte(g), b: clamp_byte(b), a: clamp_byte(a))
end

fn clamp_byte(v: Int) : Int
  if v < 0
    0
  else if v > 255
    255
  else
    v
  end
end

hex2_table = [
  "00",
  "01",
  "02",
  "03",
  "04",
  "05",
  "06",
  "07",
  "08",
  "09",
  "0a",
  "0b",
  "0c",
  "0d",
  "0e",
  "0f",
  "10",
  "11",
  "12",
  "13",
  "14",
  "15",
  "16",
  "17",
  "18",
  "19",
  "1a",
  "1b",
  "1c",
  "1d",
  "1e",
  "1f",
  "20",
  "21",
  "22",
  "23",
  "24",
  "25",
  "26",
  "27",
  "28",
  "29",
  "2a",
  "2b",
  "2c",
  "2d",
  "2e",
  "2f",
  "30",
  "31",
  "32",
  "33",
  "34",
  "35",
  "36",
  "37",
  "38",
  "39",
  "3a",
  "3b",
  "3c",
  "3d",
  "3e",
  "3f",
  "40",
  "41",
  "42",
  "43",
  "44",
  "45",
  "46",
  "47",
  "48",
  "49",
  "4a",
  "4b",
  "4c",
  "4d",
  "4e",
  "4f",
  "50",
  "51",
  "52",
  "53",
  "54",
  "55",
  "56",
  "57",
  "58",
  "59",
  "5a",
  "5b",
  "5c",
  "5d",
  "5e",
  "5f",
  "60",
  "61",
  "62",
  "63",
  "64",
  "65",
  "66",
  "67",
  "68",
  "69",
  "6a",
  "6b",
  "6c",
  "6d",
  "6e",
  "6f",
  "70",
  "71",
  "72",
  "73",
  "74",
  "75",
  "76",
  "77",
  "78",
  "79",
  "7a",
  "7b",
  "7c",
  "7d",
  "7e",
  "7f",
  "80",
  "81",
  "82",
  "83",
  "84",
  "85",
  "86",
  "87",
  "88",
  "89",
  "8a",
  "8b",
  "8c",
  "8d",
  "8e",
  "8f",
  "90",
  "91",
  "92",
  "93",
  "94",
  "95",
  "96",
  "97",
  "98",
  "99",
  "9a",
  "9b",
  "9c",
  "9d",
  "9e",
  "9f",
  "a0",
  "a1",
  "a2",
  "a3",
  "a4",
  "a5",
  "a6",
  "a7",
  "a8",
  "a9",
  "aa",
  "ab",
  "ac",
  "ad",
  "ae",
  "af",
  "b0",
  "b1",
  "b2",
  "b3",
  "b4",
  "b5",
  "b6",
  "b7",
  "b8",
  "b9",
  "ba",
  "bb",
  "bc",
  "bd",
  "be",
  "bf",
  "c0",
  "c1",
  "c2",
  "c3",
  "c4",
  "c5",
  "c6",
  "c7",
  "c8",
  "c9",
  "ca",
  "cb",
  "cc",
  "cd",
  "ce",
  "cf",
  "d0",
  "d1",
  "d2",
  "d3",
  "d4",
  "d5",
  "d6",
  "d7",
  "d8",
  "d9",
  "da",
  "db",
  "dc",
  "dd",
  "de",
  "df",
  "e0",
  "e1",
  "e2",
  "e3",
  "e4",
  "e5",
  "e6",
  "e7",
  "e8",
  "e9",
  "ea",
  "eb",
  "ec",
  "ed",
  "ee",
  "ef",
  "f0",
  "f1",
  "f2",
  "f3",
  "f4",
  "f5",
  "f6",
  "f7",
  "f8",
  "f9",
  "fa",
  "fb",
  "fc",
  "fd",
  "fe",
  "ff"
]

fn hex2(n: Int) : Text
  hex2_table.get(clamp_byte(n)) or "00"
end

## Formats `c` as `#rrggbb` or `rgba(r, g, b, a)`.
fn color_to_css(c: Color) : Text
  examples
    color_to_css(rgb(255, 102, 0)) == "#ff6600"
    color_to_css(rgba(0, 0, 0, 0)) == "rgba(0, 0, 0, 0)"
  end

  if c.a >= 255
    "##{hex2(c.r)}#{hex2(c.g)}#{hex2(c.b)}"
  else if c.a <= 0
    "rgba(#{c.r}, #{c.g}, #{c.b}, 0)"
  else
    alpha = (c.a.to_decimal / 255).round(3)
    "rgba(#{c.r}, #{c.g}, #{c.b}, #{alpha})"
  end
end

fn slice_text(bs: Bytes, from: Int, to: Int) : Text
  return "" if to <= from
  bs.slice(from, to).decode_utf8 or ""
end

fn hex_val(b: Int) : Option(Int)
  if b >= 48 and b <= 57
    Some(b - 48)
  else if b >= 65 and b <= 70
    Some(b - 55)
  else if b >= 97 and b <= 102
    Some(b - 87)
  else
    None
  end
end

fn hex_pair(bs: Bytes, idx: Int) : Option(Int)
  hi = try hex_val((try bs.get(idx)).to_int)
  lo = try hex_val((try bs.get(idx + 1)).to_int)
  Some(hi * 16 + lo)
end

fn hex_single(bs: Bytes, idx: Int) : Option(Int)
  v = try hex_val((try bs.get(idx)).to_int)
  Some(v * 17)
end

## Parses CSS floats including leading-dot `.5` and leading `+`.
fn parse_float_lenient(raw: Text) : Option(Float)
  examples
    parse_float_lenient(".5") == Some(0.5)
    parse_float_lenient("-.25") == Some(-0.25)
    parse_float_lenient("+12px") == None
    parse_float_lenient("1.25") == Some(1.25)
  end

  t = raw.trim
  return None if t.empty?
  clean = if t.starts_with?("+")
    slice_text(t.bytes, 1, t.bytes.size)
  else
    t
  end
  normalized = if clean.starts_with?(".")
    "0#{clean}"
  else if clean.starts_with?("-.")
    "-0.#{slice_text(clean.bytes, 2, clean.bytes.size)}"
  else
    clean
  end
  normalized.to_float
end

fn float_to_int(f: Float, fallback: Int) : Int
  case f.round.to_decimal
    Some(d): d.to_int or fallback
    None: fallback
  end
end

fn parse_rgb_channel(tok: Text) : Option(Int)
  t = tok.trim
  if t.ends_with?("%")
    num_s = slice_text(t.bytes, 0, t.bytes.size - 1)
    pct = try parse_float_lenient(num_s)
    return Some(clamp_byte(float_to_int(pct * 2.55, 0)))
  end
  f = try parse_float_lenient(t)
  Some(clamp_byte(float_to_int(f, 0)))
end

fn parse_alpha(tok: Text) : Option(Int)
  t = tok.trim
  if t.ends_with?("%")
    num_s = slice_text(t.bytes, 0, t.bytes.size - 1)
    pct = try parse_float_lenient(num_s)
    return Some(clamp_byte(float_to_int(pct * 2.55, 255)))
  end
  f = try parse_float_lenient(t)
  Some(clamp_byte(float_to_int(f * 255.0, 255)))
end

fn lookup_named_color(name: Text) : Option(Color)
  case name
    "transparent": Some(rgba(0, 0, 0, 0))
    "black": Some(rgb(0, 0, 0))
    "white": Some(rgb(255, 255, 255))
    "red": Some(rgb(255, 0, 0))
    "green": Some(rgb(0, 128, 0))
    "blue": Some(rgb(0, 0, 255))
    "yellow": Some(rgb(255, 255, 0))
    "orange": Some(rgb(255, 165, 0))
    "purple": Some(rgb(128, 0, 128))
    "pink": Some(rgb(255, 192, 203))
    "brown": Some(rgb(165, 42, 42))
    "gray" | "grey": Some(rgb(128, 128, 128))
    "silver": Some(rgb(192, 192, 192))
    "maroon": Some(rgb(128, 0, 0))
    "navy": Some(rgb(0, 0, 128))
    "teal": Some(rgb(0, 128, 128))
    "aqua" | "cyan": Some(rgb(0, 255, 255))
    "fuchsia" | "magenta": Some(rgb(255, 0, 255))
    "lime": Some(rgb(0, 255, 0))
    "olive": Some(rgb(128, 128, 0))
    "indigo": Some(rgb(75, 0, 130))
    "violet": Some(rgb(238, 130, 238))
    "tomato": Some(rgb(255, 99, 71))
    "coral": Some(rgb(255, 127, 80))
    "crimson": Some(rgb(220, 20, 60))
    "gold": Some(rgb(255, 215, 0))
    "khaki": Some(rgb(240, 230, 140))
    "plum": Some(rgb(221, 160, 221))
    "salmon": Some(rgb(250, 128, 114))
    "sienna": Some(rgb(160, 82, 45))
    "tan": Some(rgb(210, 180, 140))
    "turquoise": Some(rgb(64, 224, 208))
    "wheat": Some(rgb(245, 222, 179))
    "rebeccapurple": Some(rgb(102, 51, 153))
    "slategray" | "slategrey": Some(rgb(112, 128, 144))
    "steelblue": Some(rgb(70, 130, 180))
    "dodgerblue": Some(rgb(30, 144, 255))
    "royalblue": Some(rgb(65, 105, 225))
    "forestgreen": Some(rgb(34, 139, 34))
    "seagreen": Some(rgb(46, 139, 87))
    "firebrick": Some(rgb(178, 34, 34))
    "chocolate": Some(rgb(210, 105, 30))
    "darkgray" | "darkgrey": Some(rgb(169, 169, 169))
    "lightgray" | "lightgrey": Some(rgb(211, 211, 211))
    "dimgray" | "dimgrey": Some(rgb(105, 105, 105))
    "whitesmoke": Some(rgb(245, 245, 245))
    "ivory": Some(rgb(255, 255, 240))
    "beige": Some(rgb(245, 245, 220))
    "azure": Some(rgb(240, 255, 255))
    "aliceblue": Some(rgb(240, 248, 255))
    "mintcream": Some(rgb(245, 255, 250))
    "honeydew": Some(rgb(240, 255, 240))
    "lavender": Some(rgb(230, 230, 250))
    "linen": Some(rgb(250, 240, 230))
    "seashell": Some(rgb(255, 245, 238))
    "snow": Some(rgb(255, 250, 250))
    "ghostwhite": Some(rgb(248, 248, 255))
    "midnightblue": Some(rgb(25, 25, 112))
    "darkslateblue": Some(rgb(72, 61, 139))
    "darkslategray" | "darkslategrey": Some(rgb(47, 79, 79))
    "orangered": Some(rgb(255, 69, 0))
    "darkorange": Some(rgb(255, 140, 0))
    "darkred": Some(rgb(139, 0, 0))
    "darkgreen": Some(rgb(0, 100, 0))
    "darkblue": Some(rgb(0, 0, 139))
    "lightblue": Some(rgb(173, 216, 230))
    "lightgreen": Some(rgb(144, 238, 144))
    "lightyellow": Some(rgb(255, 255, 224))
    "lightpink": Some(rgb(255, 182, 193))
    "lightcoral": Some(rgb(240, 128, 128))
    "skyblue": Some(rgb(135, 206, 235))
    _: None
  end
end

## Parses hex, `rgb(...)`, `rgba(...)`, and standard named CSS colors.
fn parse_color(raw: Text) : Option(Color)
  examples
    parse_color("#f60") == Some(rgb(255, 102, 0))
    parse_color("#1e293b") == Some(rgb(30, 41, 59))
    parse_color("rgba(10, 20, 30, 0.5)") == Some(rgba(10, 20, 30, 128))
    parse_color("rebeccapurple") == Some(rgb(102, 51, 153))
  end

  t = raw.trim.ascii_lowercase
  return None if t.empty?
  if t.starts_with?("#")
    bs = t.bytes
    len = bs.size - 1
    if len == 3
      r = try hex_single(bs, 1)
      g = try hex_single(bs, 2)
      b = try hex_single(bs, 3)
      return Some(rgb(r, g, b))
    else if len == 4
      r = try hex_single(bs, 1)
      g = try hex_single(bs, 2)
      b = try hex_single(bs, 3)
      a = try hex_single(bs, 4)
      return Some(rgba(r, g, b, a))
    else if len == 6
      r = try hex_pair(bs, 1)
      g = try hex_pair(bs, 3)
      b = try hex_pair(bs, 5)
      return Some(rgb(r, g, b))
    else if len == 8
      r = try hex_pair(bs, 1)
      g = try hex_pair(bs, 3)
      b = try hex_pair(bs, 5)
      a = try hex_pair(bs, 7)
      return Some(rgba(r, g, b, a))
    end
    return None
  end

  if (t.starts_with?("rgb(") or t.starts_with?("rgba(")) and t.ends_with?(")")
    open_p = if t.starts_with?("rgba("): 5 else: 4
    inner = slice_text(t.bytes, open_p, t.bytes.size - 1).trim
    if inner.contains?(",")
      parts = inner.split(",").map(fn(p) p.trim end)
      return None if parts.size < 3 or parts.size > 4
      r = try parse_rgb_channel(parts.get(0) or "")
      g = try parse_rgb_channel(parts.get(1) or "")
      b = try parse_rgb_channel(parts.get(2) or "")
      a = if parts.size == 4: try parse_alpha(parts.get(3) or "1") else: 255
      return Some(rgba(r, g, b, a))
    else
      slash_parts = inner.split("/")
      rgb_tokens = (slash_parts.first or "").words
      return None if rgb_tokens.size != 3
      r = try parse_rgb_channel(rgb_tokens.get(0) or "")
      g = try parse_rgb_channel(rgb_tokens.get(1) or "")
      b = try parse_rgb_channel(rgb_tokens.get(2) or "")
      a = if slash_parts.size >= 2
        try parse_alpha(slash_parts.get(1) or "1")
      else
        255
      end
      return Some(rgba(r, g, b, a))
    end
  end

  lookup_named_color(t)
end

enum CalcTok
  TokNum(Float)
  TokDim(val: Float, unit: Text)
  TokPlus
  TokMinus
  TokStar
  TokSlash
  TokLParen
  TokRParen
end

fn read_calc_unit(bs: Bytes, i0: Int, n: Int) : (Option(Text), Int)
  var i = i0
  if i < n and (bs.get(i) or 0).to_int == 37
    return (Some("%"), i + 1)
  end
  start = i
  while i < n
    b = (bs.get(i) or 0).to_int
    if (b >= 97 and b <= 122) or (b >= 65 and b <= 90)
      i += 1
    else
      break
    end
  end
  return (None, i0) if i == start
  (Some(slice_text(bs, start, i).ascii_lowercase), i)
end

fn tokenize_calc(raw: Text) : Option(List(CalcTok))
  bs = raw.bytes
  n = bs.size
  var toks = []
  var i = 0
  var prev_val? = false
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 32 or b == 9 or b == 10 or b == 13 or b == 12
      i += 1
      continue
    end
    if b == 40
      toks = toks.append(TokLParen)
      prev_val? = false
      i += 1
    else if b == 41
      toks = toks.append(TokRParen)
      prev_val? = true
      i += 1
    else if b == 42
      toks = toks.append(TokStar)
      prev_val? = false
      i += 1
    else if b == 47
      toks = toks.append(TokSlash)
      prev_val? = false
      i += 1
    else if (b == 43 or b == 45) and prev_val?
      toks = toks.append(if b == 43: TokPlus else: TokMinus)
      prev_val? = false
      i += 1
    else if (b == 43 or b == 45) and
      not (
        i + 1 < n and (
          ((bs.get(i + 1) or 0).to_int >= 48 and (bs.get(i + 1) or 0).to_int <= 57) or
            (bs.get(i + 1) or 0).to_int == 46
        )
      )
      toks = toks.append(if b == 43: TokPlus else: TokMinus)
      prev_val? = false
      i += 1
    else if (b >= 48 and b <= 57) or b == 46 or b == 43 or b == 45
      num_start = i
      if b == 43 or b == 45
        i += 1
      end
      while i < n
        cur = (bs.get(i) or 0).to_int
        if (cur >= 48 and cur <= 57) or cur == 46
          i += 1
        else
          break
        end
      end
      num_val = try parse_float_lenient(slice_text(bs, num_start, i))
      (unit_opt, next_i) = read_calc_unit(bs, i, n)
      i = next_i
      case unit_opt
        None: toks = toks.append(TokNum(num_val))
        Some(u):
          if u == "px" or u == "em" or u == "rem" or u == "%" or u == "pt"
            toks = toks.append(TokDim(val: num_val, unit: u))
          else
            return None
          end
      end
      prev_val? = true
    else if i + 5 <= n and slice_text(bs, i, i + 5).ascii_lowercase == "calc("
      toks = toks.append(TokLParen)
      prev_val? = false
      i += 5
    else
      return None
    end
  end
  Some(toks)
end

fn parse_calc_primary(toks: List(CalcTok), pos: Int) : Option((CalcExpr, Int))
  tok = try toks.get(pos)
  case tok
    TokNum(v): Some((CalcNum(v), pos + 1))
    TokDim(val: v, unit: u):
      expr = if u == "px"
        CalcPx(v)
      else if u == "em"
        CalcEm(v)
      else if u == "rem"
        CalcRem(v)
      else if u == "%"
        CalcPercent(v)
      else
        CalcPx(v * 1.333333)
      end
      Some((expr, pos + 1))
    TokLParen:
      (inner, after_inner) = try parse_calc_add(toks, pos + 1)
      close_tok = try toks.get(after_inner)
      case close_tok
        TokRParen: Some((inner, after_inner + 1))
        TokNum(_) | TokDim(val: _, unit: _) | TokPlus | TokMinus | TokStar | TokSlash | TokLParen: None
      end
    TokPlus | TokMinus | TokStar | TokSlash | TokRParen: None
  end
end

fn parse_calc_unary(toks: List(CalcTok), pos: Int) : Option((CalcExpr, Int))
  tok = try toks.get(pos)
  case tok
    TokPlus: parse_calc_unary(toks, pos + 1)
    TokMinus:
      (inner, next_pos) = try parse_calc_unary(toks, pos + 1)
      Some((CalcBin(op: CalcMul, left: CalcNum(-1.0), right: inner), next_pos))
    TokNum(_) | TokDim(val: _, unit: _) | TokStar | TokSlash | TokLParen | TokRParen: parse_calc_primary(
      toks,
      pos
    )
  end
end

fn parse_calc_mul(toks: List(CalcTok), pos: Int) : Option((CalcExpr, Int))
  (lhs, p) = try parse_calc_unary(toks, pos)
  var acc = lhs
  var cur = p
  while cur < toks.size
    tok = try toks.get(cur)
    case tok
      TokStar:
        (rhs, next_p) = try parse_calc_unary(toks, cur + 1)
        acc = CalcBin(op: CalcMul, left: acc, right: rhs)
        cur = next_p
      TokSlash:
        (rhs, next_p) = try parse_calc_unary(toks, cur + 1)
        acc = CalcBin(op: CalcDiv, left: acc, right: rhs)
        cur = next_p
      TokNum(_) | TokDim(val: _, unit: _) | TokPlus | TokMinus | TokLParen | TokRParen: break
    end
  end
  Some((acc, cur))
end

fn parse_calc_add(toks: List(CalcTok), pos: Int) : Option((CalcExpr, Int))
  (lhs, p) = try parse_calc_mul(toks, pos)
  var acc = lhs
  var cur = p
  while cur < toks.size
    tok = try toks.get(cur)
    case tok
      TokPlus:
        (rhs, next_p) = try parse_calc_mul(toks, cur + 1)
        acc = CalcBin(op: CalcAdd, left: acc, right: rhs)
        cur = next_p
      TokMinus:
        (rhs, next_p) = try parse_calc_mul(toks, cur + 1)
        acc = CalcBin(op: CalcSub, left: acc, right: rhs)
        cur = next_p
      TokNum(_) | TokDim(val: _, unit: _) | TokStar | TokSlash | TokLParen | TokRParen: break
    end
  end
  Some((acc, cur))
end

## Parses a CSS `calc(...)` expression into a `CalcExpr` AST.
fn parse_calc(raw: Text) : Option(CalcExpr)
  t = raw.trim
  low = t.ascii_lowercase
  return None if not low.starts_with?("calc(") or not t.ends_with?(")")
  inner = slice_text(t.bytes, 5, t.bytes.size - 1).trim
  return None if inner.empty?
  toks = try tokenize_calc(inner)
  return None if toks.empty?
  (expr, end_pos) = try parse_calc_add(toks, 0)
  return None if end_pos != toks.size
  Some(expr)
end

## Evaluates a `CalcExpr` in CSS pixels (or scalar value) using optional percentage reference `ref_px` and `font_size`.
fn eval_calc(expr: CalcExpr, ref_px: Option(Float), font_size: Float) : Option(Float)
  val = case expr
    CalcNum(v): Some(v)
    CalcPx(v): Some(v)
    CalcEm(v): Some(v * font_size)
    CalcRem(v): Some(v * 16.0)
    CalcPercent(p):
      case ref_px
        Some(rp): Some(rp * p / 100.0)
        None: None
      end
    CalcBin(op: op, left: l, right: r):
      lv = try eval_calc(l, ref_px, font_size)
      rv = try eval_calc(r, ref_px, font_size)
      case op
        CalcAdd: Some(lv + rv)
        CalcSub: Some(lv - rv)
        CalcMul: Some(lv * rv)
        CalcDiv: if rv == 0.0: None else: Some(lv / rv)
      end
  end
  case val
    None: None
    Some(f): if f.nan? or f.infinite?: None else: Some(f)
  end
end

## Parses a CSS length (`auto`, `0`, `px`, `em`, `rem`, `%`, `pt`, or `calc(...)`).
fn parse_length(raw: Text) : Option(Length)
  examples
    parse_length("16px") == Some(LenPx(16.0))
    parse_length("1.5em") == Some(LenEm(1.5))
    parse_length("50%") == Some(LenPercent(50.0))
    parse_length("auto") == Some(LenAuto)
    parse_length("0") == Some(LenPx(0.0))
  end

  t = raw.trim.ascii_lowercase
  return None if t.empty?
  return Some(LenAuto) if t == "auto"
  return Some(LenPx(0.0)) if t == "0"
  if t.starts_with?("calc(") and t.ends_with?(")")
    expr = try parse_calc(t)
    return Some(LenCalc(expr))
  end
  if t.ends_with?("px")
    n = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 2))
    return Some(LenPx(n))
  else if t.ends_with?("rem")
    n = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 3))
    return Some(LenRem(n))
  else if t.ends_with?("em")
    n = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 2))
    return Some(LenEm(n))
  else if t.ends_with?("%")
    n = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 1))
    return Some(LenPercent(n))
  else if t.ends_with?("pt")
    n = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 2))
    return Some(LenPx(n * 1.333333))
  end
  case parse_float_lenient(t)
    Some(n) if n == 0.0: Some(LenPx(0.0))
    Some(_): None
    None: None
  end
end

## Parses CSS `box-shadow` (`none` -> `None`, else offsets, optional blur/spread, and color).
fn parse_box_shadow(raw: Text, font_size: Float) : Option(BoxShadow)
  t = raw.trim
  low = t.ascii_lowercase
  return None if low.empty? or low == "none"
  toks = split_ws_top_level(t)
  var nums = []
  var col_opt = None
  for tok in toks
    tl = tok.trim.ascii_lowercase
    continue if tl.empty? or tl == "inset"
    case parse_color(tok.trim)
      Some(c): col_opt = Some(c)
      None:
        if parse_length(tl) is Some(len)
          px = case len
            LenPx(v): v
            LenEm(v): v * font_size
            LenRem(v): v * 16.0
            LenCalc(expr): eval_calc(expr, None, font_size) or 0.0
            LenPercent(_) | LenAuto: 0.0
          end
          nums = nums.append(px)
        end
    end
  end
  return None if nums.size < 2
  dx = nums.get(0) or 0.0
  dy = nums.get(1) or 0.0
  blur = if nums.size >= 3: nums.get(2) or 0.0 else: 0.0
  spread = if nums.size >= 4: nums.get(3) or 0.0 else: 0.0
  col = col_opt or rgba(0, 0, 0, 50)
  Some(BoxShadow(offset_x: dx, offset_y: dy, blur: blur, spread: spread, color: col))
end

## Parses CSS `position` (`static`, `relative`, `absolute`, `fixed`, `sticky`).
fn parse_position(raw: Text) : Option(Position)
  case raw.trim.ascii_lowercase
    "static": Some(PosStatic)
    "relative": Some(PosRelative)
    "sticky": Some(PosSticky)
    "absolute": Some(PosAbsolute)
    "fixed": Some(PosFixed)
    _: None
  end
end

## Parses CSS `z-index` (`auto` -> `Some(None)`, integer -> `Some(Some(n))`).
fn parse_z_index(raw: Text) : Option(Option(Int))
  low = raw.trim.ascii_lowercase
  return Some(None) if low == "auto"
  case low.to_int
    Some(n): Some(Some(n))
    None: None
  end
end

fn parse_gradient_angle(raw: Text) : Option(Float)
  t = raw.trim.ascii_lowercase.words.join(" ")
  case t
    "to top": Some(0.0)
    "to right": Some(90.0)
    "to bottom": Some(180.0)
    "to left": Some(270.0)
    "to top right" | "to right top": Some(45.0)
    "to bottom right" | "to right bottom": Some(135.0)
    "to bottom left" | "to left bottom": Some(225.0)
    "to top left" | "to left top": Some(315.0)
    _:
      if t.ends_with?("deg")
        parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 3))
      else if t.ends_with?("turn")
        v = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 4))
        Some(v * 360.0)
      else if t.ends_with?("rad")
        v = try parse_float_lenient(slice_text(t.bytes, 0, t.bytes.size - 3))
        Some(v * 57.2957795)
      else
        None
      end
  end
end

fn clamp01(v: Float) : Float
  if v < 0.0: 0.0 else if v > 1.0: 1.0 else: v
end

## Parses a CSS `linear-gradient(...)` expression into angle and normalized color stops.
fn parse_linear_gradient(raw: Text) : Option(LinearGradient)
  return None if not raw.contains?("(")
  t = raw.trim
  low = t.ascii_lowercase
  return None if not low.starts_with?("linear-gradient(") or not t.ends_with?(")")
  inner = slice_text(t.bytes, 16, t.bytes.size - 1).trim
  return None if inner.empty?
  args = split_top_level(inner, 44).map(fn(a) a.trim end).filter(fn(a) not a.empty? end)
  return None if args.size < 2

  first_arg = args.first or ""
  (angle, stop_args) = case parse_gradient_angle(first_arg)
    Some(ang): (ang, args.drop(1))
    None: (180.0, args)
  end
  return None if stop_args.size < 2

  var parsed_raw = []
  for sa in stop_args
    toks = split_ws_top_level(sa)
    return None if toks.empty?
    col = try parse_color(toks.get(0) or "")
    pos_opt = if toks.size >= 2
      p_tok = (toks.get(1) or "").trim.ascii_lowercase
      if p_tok.ends_with?("%")
        p_num = try parse_float_lenient(slice_text(p_tok.bytes, 0, p_tok.bytes.size - 1))
        Some(clamp01(p_num / 100.0))
      else if p_tok == "0"
        Some(0.0)
      else
        None
      end
    else
      None
    end
    parsed_raw = parsed_raw.append((col, pos_opt))
  end

  n = parsed_raw.size
  var positions = parsed_raw.map(fn(x) x.1 end)
  if (positions.get(0) or None) is None
    positions = positions.set(0, Some(0.0)) or stop "grad p0"
  end
  if (positions.get(n - 1) or None) is None
    positions = positions.set(n - 1, Some(1.0)) or stop "grad pn"
  end

  var filled = []
  var i = 0
  while i < n
    case positions.get(i) or None
      Some(p):
        filled = filled.append(p)
        i += 1
      None:
        prev_p = filled.last or 0.0
        var j = i + 1
        while j < n and (positions.get(j) or None) is None
          j += 1
        end
        next_p = case positions.get(j) or None
          Some(np): np
          None: 1.0
        end
        span = (j - i + 1).to_float
        var k = 0
        while i + k < j
          frac = (k + 1).to_float / span
          filled = filled.append(prev_p + (next_p - prev_p) * frac)
          k += 1
        end
        i = j
    end
  end

  var stops = []
  var si = 0
  while si < n
    (col, _) = parsed_raw.get(si) or (rgb(0, 0, 0), None)
    p = filled.get(si) or 0.0
    stops = stops.append(GradientStop(pos: p, color: col))
    si += 1
  end
  Some(LinearGradient(angle_deg: angle, stops: stops))
end

## Parses a CSS `url(...)` value into the unquoted inner URL string.
fn parse_css_url(raw: Text) : Option(Text)
  return None if not raw.contains?("(")
  t = raw.trim
  low = t.ascii_lowercase
  return None if not low.starts_with?("url(")
  bs = t.bytes
  n = bs.size
  var i = 4
  var quote = 0
  var paren_depth = 1
  var close_idx = -1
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
      i += 1
    else if b == 34 or b == 39
      quote = b
      i += 1
    else if b == 40
      paren_depth += 1
      i += 1
    else if b == 41
      paren_depth -= 1
      if paren_depth == 0
        close_idx = i
        break
      end
      i += 1
    else
      i += 1
    end
  end
  return None if close_idx < 4 or close_idx != n - 1
  var inner = slice_text(bs, 4, close_idx).trim
  return None if inner.empty?
  if (inner.starts_with?("\"") and inner.ends_with?("\"")) or (
    inner.starts_with?("'") and inner.ends_with?("'")
  )
    if inner.bytes.size >= 2
      inner = slice_text(inner.bytes, 1, inner.bytes.size - 1).trim
    end
  end
  if inner.empty? or inner.ascii_lowercase == "none": None else: Some(inner)
end

## Returns default CSS Grid placement (`auto`, span 1).
fn default_grid_placement() : GridPlacement
  GridPlacement(start: None, end_line: None, span: 1)
end

fn parse_grid_side(raw: Text) : Option((Option(Int), Option(Int)))
  t = raw.trim.ascii_lowercase
  return None if t.empty?
  return Some((None, None)) if t == "auto"
  if t.starts_with?("span")
    rest = slice_text(t.bytes, 4, t.bytes.size).trim
    sp = try rest.to_int
    return None if sp <= 0
    return Some((None, Some(sp)))
  end
  n = try t.to_int
  return None if n == 0
  Some((Some(n), None))
end

## Parses CSS `grid-column` / `grid-row` placement (`2`, `span 2`, `1 / 3`, `1 / -1`, `span 2 / span 2`).
fn parse_grid_placement(raw: Text) : Option(GridPlacement)
  t = raw.trim
  return None if t.empty?
  if not t.contains?("/")
    (line_opt, span_opt) = try parse_grid_side(t)
    return Some(GridPlacement(start: line_opt, end_line: None, span: span_opt or 1))
  end
  parts = t.split("/")
  return None if parts.size != 2
  (s_line, s_span) = try parse_grid_side(parts.get(0) or "")
  (e_line, e_span) = try parse_grid_side(parts.get(1) or "")
  span = case s_span
    Some(sp0): sp0
    None:
      case e_span
        Some(sp1): sp1
        None:
          case (s_line, e_line)
            (Some(s), Some(e)) if s > 0 and e > s: e - s
            (_, _): 1
          end
      end
  end
  Some(GridPlacement(start: s_line, end_line: e_line, span: if span < 1: 1 else: span))
end

## Strips `/* ... */` CSS comments while preserving quoted strings.
fn strip_comments(css: Text) : Text
  return css if not css.contains?("/*")
  if not css.contains?("\"") and not css.contains?("'")
    segs = css.split("/*")
    var out = [segs.first or ""]
    for seg in segs.drop(1)
      if seg.contains?("*/")
        parts = seg.split("*/")
        rest = parts.drop(1).join("*/")
        if not rest.empty?
          out = out.append(rest)
        end
      end
    end
    return out.join("")
  end
  bs = css.bytes
  n = bs.size
  var parts = []
  var last = 0
  var i = 0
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
      i += 1
    else if b == 34 or b == 39
      quote = b
      i += 1
    else if b == 47 and i + 1 < n and (bs.get(i + 1) or 0).to_int == 42
      if i > last
        parts = parts.append(slice_text(bs, last, i))
      end
      i += 2
      while i + 1 < n
        if (bs.get(i) or 0).to_int == 42 and (bs.get(i + 1) or 0).to_int == 47
          i += 2
          break
        end
        i += 1
      end
      if i + 1 == n
        i = n
      end
      last = i
    else
      i += 1
    end
  end
  return css if last == 0
  if last < n
    parts = parts.append(slice_text(bs, last, n))
  end
  parts.join("")
end

fn split_top_level(raw: Text, sep: Int) : List(Text)
  bs = raw.bytes
  n = bs.size
  var out = []
  var start = 0
  var i = 0
  var paren_depth = 0
  var bracket_depth = 0
  var brace_depth = 0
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
      i += 1
    else if b == 34 or b == 39
      quote = b
      i += 1
    else if b == 40
      paren_depth += 1
      i += 1
    else if b == 41 and paren_depth > 0
      paren_depth -= 1
      i += 1
    else if b == 91
      bracket_depth += 1
      i += 1
    else if b == 93 and bracket_depth > 0
      bracket_depth -= 1
      i += 1
    else if b == 123
      brace_depth += 1
      i += 1
    else if b == 125 and brace_depth > 0
      brace_depth -= 1
      i += 1
    else if b == sep and paren_depth == 0 and bracket_depth == 0 and brace_depth == 0
      out = out.append(slice_text(bs, start, i))
      start = i + 1
      i += 1
    else
      i += 1
    end
  end
  if start <= n
    out = out.append(slice_text(bs, start, n))
  end
  out
end

## Splits `raw` on commas `,` at parenthesis/bracket/brace/quote depth 0.
fn split_comma_top_level(raw: Text) : List(Text)
  return [raw] if not raw.contains?(",")
  split_top_level(raw, 44)
end

## Splits `raw` on ASCII whitespace at parenthesis/bracket depth 0 (preserving `calc(...)`, `repeat(...)`, etc.).
fn split_ws_top_level(raw: Text) : List(Text)
  if not raw.contains?("(") and not raw.contains?("\"") and not raw.contains?("'")
    return raw.words
  end
  bs = raw.bytes
  n = bs.size
  var out = []
  var i = 0
  var paren_depth = 0
  var bracket_depth = 0
  var quote = 0
  while i < n
    while i < n
      b = (bs.get(i) or 0).to_int
      break if not (b == 32 or b == 9 or b == 10 or b == 13 or b == 12)
      i += 1
    end
    break if i >= n
    start = i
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
        i += 1
      else if b == 34 or b == 39
        quote = b
        i += 1
      else if b == 40
        paren_depth += 1
        i += 1
      else if b == 41 and paren_depth > 0
        paren_depth -= 1
        i += 1
      else if b == 91
        bracket_depth += 1
        i += 1
      else if b == 93 and bracket_depth > 0
        bracket_depth -= 1
        i += 1
      else if (b == 32 or b == 9 or b == 10 or b == 13 or b == 12) and
        paren_depth == 0 and
        bracket_depth == 0
        break
      else
        i += 1
      end
    end
    tok = slice_text(bs, start, i).trim
    if not tok.empty?
      out = out.append(tok)
    end
  end
  out
end

fn parse_track_bound(tok: Text) : Option(TrackBound)
  low = tok.trim.ascii_lowercase
  return None if low.empty?
  if low == "auto" or low == "min-content" or low == "max-content"
    return Some(BoundAuto)
  end
  if low.ends_with?("fr")
    n = try parse_float_lenient(slice_text(low.bytes, 0, low.bytes.size - 2))
    return Some(BoundFr(if n < 0.0: 0.0 else: n))
  end
  len = try parse_length(low)
  Some(BoundLength(len))
end

fn parse_single_grid_track(tok: Text) : List(GridTrack)
  low = tok.trim.ascii_lowercase
  return [] if low.empty?
  if low.starts_with?("minmax(") and low.ends_with?(")")
    inner = slice_text(low.bytes, 7, low.bytes.size - 1)
    parts = split_top_level(inner, 44)
    if parts.size == 2
      b0 = parse_track_bound(parts.get(0) or "") or BoundAuto
      b1 = parse_track_bound(parts.get(1) or "") or BoundAuto
      return [TrackMinMax(min_bound: b0, max_bound: b1)]
    end
    return []
  end
  if low.starts_with?("repeat(") and low.ends_with?(")")
    inner = slice_text(low.bytes, 7, low.bytes.size - 1)
    parts = split_top_level(inner, 44)
    if parts.size >= 2
      rep_raw = (parts.first or "").trim
      tracks_raw = parts.drop(1).join(",")
      sub = parse_grid_tracks(tracks_raw)
      return [] if sub.empty?
      if rep_raw == "auto-fill" or rep_raw == "auto-fit"
        return sub
      end
      return case rep_raw.to_int
        Some(cnt):
          capped = if cnt < 0
            0
          else if cnt > 64
            64
          else
            cnt
          end
          var out = []
          var k = 0
          while k < capped
            out = out.concat(sub)
            k += 1
          end
          out
        None: []
      end
    end
    return []
  end
  if low == "auto" or low == "min-content" or low == "max-content"
    return [TrackAuto]
  end
  if low.ends_with?("fr")
    return case parse_float_lenient(slice_text(low.bytes, 0, low.bytes.size - 2))
      Some(f): [TrackFr(if f < 0.0: 0.0 else: f)]
      None: []
    end
  end
  case parse_length(low)
    Some(len): [TrackLength(len)]
    None: []
  end
end

## Parses CSS `grid-template-columns` / `grid-template-rows` track lists (`repeat()`, `minmax()`, `fr`, `auto`, lengths).
fn parse_grid_tracks(raw: Text) : List(GridTrack)
  t = raw.trim
  return [] if t.empty? or t.ascii_lowercase == "none"
  var out = []
  for tok in split_ws_top_level(t)
    out = out.concat(parse_single_grid_track(tok))
  end
  out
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
  if p.contains?("(")
    p.starts_with?("nth-child(") or
      p.starts_with?("not(") or
      p.starts_with?("is(") or
      p.starts_with?("where(")
  else
    simple_supported_pseudos.has?(p)
  end
end

fn supported_pseudo_elem?(p: Text) : Bool
  p == "before" or p == "after"
end

fn selector_possible_in_doc?(
  sel: ComplexSelector,
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text),
  present_attrs: Set(Text)
) : Bool
  last_idx = sel.parts.size - 1
  for (idx, (_, s)) in sel.parts.enumerate
    case s
      SimpleSelector(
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
            Some(pe) if supported_pseudo_elem?(pe): Unit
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
          return false if not present_attrs.has?(a.name)
        end
    end
  end
  true
end

supported_non_content_props = [
  "display",
  "color",
  "background-color",
  "background",
  "background-image",
  "box-sizing",
  "width",
  "height",
  "min-width",
  "max-width",
  "min-height",
  "max-height",
  "overflow",
  "overflow-x",
  "overflow-y",
  "box-shadow",
  "margin",
  "margin-top",
  "margin-right",
  "margin-bottom",
  "margin-left",
  "margin-inline",
  "margin-block",
  "margin-block-start",
  "margin-block-end",
  "margin-inline-start",
  "margin-inline-end",
  "padding",
  "padding-top",
  "padding-right",
  "padding-bottom",
  "padding-left",
  "padding-inline",
  "padding-block",
  "padding-block-start",
  "padding-block-end",
  "padding-inline-start",
  "padding-inline-end",
  "border",
  "border-top",
  "border-right",
  "border-bottom",
  "border-left",
  "border-color",
  "border-width",
  "border-top-width",
  "border-right-width",
  "border-bottom-width",
  "border-left-width",
  "border-radius",
  "font-size",
  "line-height",
  "font-weight",
  "font-style",
  "font-family",
  "text-decoration",
  "text-decoration-line",
  "text-align",
  "text-transform",
  "text-overflow",
  "flex-direction",
  "justify-content",
  "align-items",
  "flex-grow",
  "flex-shrink",
  "flex",
  "flex-wrap",
  "opacity",
  "white-space",
  "visibility",
  "float",
  "clear",
  "gap",
  "grid-gap",
  "row-gap",
  "grid-row-gap",
  "column-gap",
  "grid-column-gap",
  "grid-template-columns",
  "grid-template-rows",
  "grid-column",
  "grid-column-start",
  "grid-column-end",
  "grid-row",
  "grid-row-start",
  "grid-row-end",
  "position",
  "top",
  "right",
  "bottom",
  "left",
  "inset",
  "inset-inline",
  "inset-block",
  "z-index"
]
  .to_set

supported_all_props = supported_non_content_props.add("content")

fn supported_property?(prop: Text) : Bool
  prop.starts_with?("--") or supported_all_props.has?(prop)
end

fn find_decl_value_end(bs: Bytes, start: Int, to: Int, allow_braces?: Bool) : (Int, Int, Bool)
  var i = start
  var paren_depth = 0
  var bracket_depth = 0
  var brace_depth = 0
  var quote = 0
  while i < to
    b = (bs.get(i) or 0).to_int
    if quote != 0
      if b == 92 and i + 1 < to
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
    else if b == 91
      bracket_depth += 1
    else if b == 93 and bracket_depth > 0
      bracket_depth -= 1
    else if b == 123
      if not allow_braces? and paren_depth == 0 and bracket_depth == 0 and brace_depth == 0
        close_idx = find_matching_brace(bs, i, to)
        next_pos = if close_idx < to: close_idx + 1 else: to
        return (i, next_pos, true)
      end
      brace_depth += 1
    else if b == 125 and brace_depth > 0
      brace_depth -= 1
    else if b == 59 and paren_depth == 0 and bracket_depth == 0 and brace_depth == 0
      return (i, i + 1, false)
    end
    i += 1
  end
  (to, to, false)
end

fn parse_declarations_range(bs: Bytes, from: Int, to: Int, filter_supported?: Bool) : List(
  Declaration
)
  var out = []
  var i = from
  while i < to
    while i < to
      b = (bs.get(i) or 0).to_int
      break if not (ws_byte?(b) or b == 59)
      i += 1
    end
    break if i >= to

    prop_start = i
    var colon_idx = -1
    var hit_brace = false
    var hit_semi = false
    var quote = 0
    while i < to
      b = (bs.get(i) or 0).to_int
      if quote != 0
        if b == 92 and i + 1 < to
          i += 2
          continue
        end
        if b == quote
          quote = 0
        end
      else if b == 34 or b == 39
        quote = b
      else if b == 58
        colon_idx = i
        break
      else if b == 59
        hit_semi = true
        break
      else if b == 123
        hit_brace = true
        break
      end
      i += 1
    end

    if hit_brace
      close_idx = find_matching_brace(bs, i, to)
      i = if close_idx < to: close_idx + 1 else: to
      continue
    end
    if hit_semi or colon_idx < 0
      if i < to
        i += 1
      end
      continue
    end

    var ps = prop_start
    var pe = colon_idx
    while ps < pe and ws_byte?((bs.get(ps) or 0).to_int)
      ps += 1
    end
    while pe > ps and ws_byte?((bs.get(pe - 1) or 0).to_int)
      pe -= 1
    end

    raw_prop = slice_text(bs, ps, pe)
    is_custom? = raw_prop.starts_with?("--")
    prop = if is_custom?: raw_prop else: raw_prop.ascii_lowercase
    val_search_start = colon_idx + 1

    if prop.empty? or (filter_supported? and not supported_property?(prop))
      (_, next_i, _) = find_decl_value_end(bs, val_search_start, to, is_custom?)
      i = next_i
      continue
    end

    (val_end, next_i, nested?) = find_decl_value_end(bs, val_search_start, to, is_custom?)
    i = next_i
    continue if nested?

    var vs = val_search_start
    var ve = val_end
    while vs < ve and ws_byte?((bs.get(vs) or 0).to_int)
      vs += 1
    end
    while ve > vs and ws_byte?((bs.get(ve - 1) or 0).to_int)
      ve -= 1
    end
    continue if ve <= vs

    val_raw = slice_text(bs, vs, ve)
    if val_raw.byte_count >= 10 and val_raw.contains?("!")
      low_val = val_raw.ascii_lowercase
      if low_val.ends_with?("!important")
        stripped = slice_text(val_raw.bytes, 0, val_raw.bytes.size - 10).trim
        out = out.append(Declaration(property: prop, value: stripped, important?: true))
      else
        out = out.append(Declaration(property: prop, value: val_raw, important?: false))
      end
    else
      out = out.append(Declaration(property: prop, value: val_raw, important?: false))
    end
  end
  out
end

## Parses a CSS declaration block (`color: red; margin: 0 auto !important`), preserving `--*` custom property names.
fn parse_declarations(raw: Text) : List(Declaration)
  clean = strip_comments(raw)
  bs = clean.bytes
  parse_declarations_range(bs, 0, bs.size, false)
end

fn ws_byte?(b: Int) : Bool
  b == 32 or b == 9 or b == 10 or b == 13 or b == 12
end

fn ident_char?(b: Int) : Bool
  (b >= 97 and b <= 122) or (b >= 65 and b <= 90) or (b >= 48 and b <= 57) or b == 45 or b == 95
end

fn parse_attr_selector(raw: Text) : Option(AttrSelector)
  t = raw.trim
  return None if t.empty?
  bs = t.bytes
  n = bs.size
  var i = 0
  while i < n and ident_char?((bs.get(i) or 0).to_int)
    i += 1
  end
  return None if i == 0
  aname = slice_text(bs, 0, i).ascii_lowercase
  while i < n and ws_byte?((bs.get(i) or 0).to_int)
    i += 1
  end
  return Some(AttrSelector(name: aname, op: AttrExists, value: "")) if i >= n
  b0 = (bs.get(i) or 0).to_int
  var op = AttrExact
  if b0 == 61
    i += 1
  else if i + 1 < n and (bs.get(i + 1) or 0).to_int == 61
    if b0 == 126
      op = AttrWord
    else if b0 == 94
      op = AttrPrefix
    else if b0 == 36
      op = AttrSuffix
    else if b0 == 42
      op = AttrSubstr
    else
      return None
    end
    i += 2
  else
    return None
  end
  while i < n and ws_byte?((bs.get(i) or 0).to_int)
    i += 1
  end
  raw_val = slice_text(bs, i, n).trim
  unquoted = if raw_val.bytes.size >= 2 and (
    (raw_val.starts_with?("\"") and raw_val.ends_with?("\"")) or (
      raw_val.starts_with?("'") and raw_val.ends_with?("'")
    )
  )
    slice_text(raw_val.bytes, 1, raw_val.bytes.size - 1)
  else
    raw_val
  end
  Some(AttrSelector(name: aname, op: op, value: unquoted))
end

fn read_css_ident(bs: Bytes, start: Int, n: Int) : Option((Text, Int))
  var i = start
  var saw_escape = false
  var parts = []
  var seg_start = start
  while i < n
    b = (bs.get(i) or 0).to_int
    if ident_char?(b)
      i += 1
    else if b == 92 and i + 1 < n
      saw_escape = true
      if i > seg_start
        parts = parts.append(slice_text(bs, seg_start, i))
      end
      i += 1
      next_b = (bs.get(i) or 0).to_int
      if hex_val(next_b) is Some(_)
        var cp = 0
        var digits = 0
        while i < n and digits < 6
          case hex_val((bs.get(i) or 0).to_int)
            Some(hv):
              cp = cp * 16 + hv
              i += 1
              digits += 1
            None: break
          end
        end
        if i < n and ws_byte?((bs.get(i) or 0).to_int)
          i += 1
        end
        if cp > 0 and cp <= 0x10FFFF and (cp < 0xD800 or cp > 0xDFFF)
          if cp.to_char is Some(ch)
            parts = parts.append(ch.to_text)
          end
        end
      else
        if next_b.to_char is Some(ch)
          parts = parts.append(ch.to_text)
        end
        i += 1
      end
      seg_start = i
    else
      break
    end
  end
  return None if i == start
  if not saw_escape
    Some((slice_text(bs, start, i), i))
  else
    if i > seg_start
      parts = parts.append(slice_text(bs, seg_start, i))
    end
    Some((parts.join(""), i))
  end
end

fn parse_simple_selector(
  bs: Bytes,
  start: Int,
  n: Int,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text)))
) : Option((SimpleSelector, Int))
  var tag = None
  var id = None
  var classes = []
  var attrs = []
  var pseudos = []
  var pseudo_element? = false
  var pseudo_elem = None
  var i = start
  var consumed = false

  if i < n
    b = (bs.get(i) or 0).to_int
    if b == 42
      tag = Some("*")
      i += 1
      consumed = true
    else if ident_char?(b)
      t_start = i
      while i < n and ident_char?((bs.get(i) or 0).to_int)
        i += 1
      end
      t_low = slice_text(bs, t_start, i).ascii_lowercase
      if doc_filter is Some((ptags, _, _, _))
        return None if not ptags.has?(t_low)
      end
      tag = Some(t_low)
      consumed = true
    end
  end

  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 35
      i += 1
      (id_text, next_i) = try read_css_ident(bs, i, n)
      if doc_filter is Some((_, _, pids, _))
        return None if not pids.has?(id_text)
      end
      id = Some(id_text)
      i = next_i
      consumed = true
    else if b == 46
      i += 1
      (cls_text, next_i) = try read_css_ident(bs, i, n)
      if doc_filter is Some((_, pcls, _, _))
        return None if not pcls.has?(cls_text)
      end
      classes = classes.append(cls_text)
      i = next_i
      consumed = true
    else if b == 91
      i += 1
      a_start = i
      var quote = 0
      while i < n
        cur = (bs.get(i) or 0).to_int
        if quote != 0
          if cur == 92 and i + 1 < n
            i += 2
            continue
          end
          if cur == quote
            quote = 0
          end
        else if cur == 34 or cur == 39
          quote = cur
        else if cur == 93
          break
        end
        i += 1
      end
      return None if i >= n
      attr_sel = try parse_attr_selector(slice_text(bs, a_start, i))
      if doc_filter is Some((_, _, _, pattrs))
        return None if not pattrs.has?(attr_sel.name)
      end
      attrs = attrs.append(attr_sel)
      i += 1
      consumed = true
    else if b == 58
      i += 1
      var is_double? = false
      if i < n and (bs.get(i) or 0).to_int == 58
        is_double? = true
        i += 1
      end
      p_start = i
      while i < n and ident_char?((bs.get(i) or 0).to_int)
        i += 1
      end
      return None if i == p_start
      var pname = slice_text(bs, p_start, i).ascii_lowercase
      if i < n and (bs.get(i) or 0).to_int == 40
        var depth = 1
        i += 1
        arg_start = i
        while i < n and depth > 0
          cur = (bs.get(i) or 0).to_int
          if cur == 40
            depth += 1
          else if cur == 41
            depth -= 1
            break if depth == 0
          end
          i += 1
        end
        return None if depth != 0
        parg = slice_text(bs, arg_start, i).trim
        pname = "#{pname}(#{parg})"
        i += 1
      end
      if pname == "before" or pname == "after"
        return None if pseudo_element?
        pseudo_element? = true
        pseudo_elem = Some(pname)
      else if is_double? or pname == "placeholder"
        return None if doc_filter is Some(_)
        pseudo_element? = true
        pseudo_elem = Some(pname)
      else
        if doc_filter is Some(_)
          return None if not supported_pseudo?(pname)
        end
        pseudos = pseudos.append(pname)
      end
      consumed = true
    else
      break
    end
  end

  return None if not consumed
  sel = SimpleSelector(
    tag: tag,
    id: id,
    classes: classes,
    attrs: attrs,
    pseudos: pseudos,
    pseudo_element?: pseudo_element?,
    pseudo_elem: pseudo_elem
  )
  Some((sel, i))
end

fn compute_specificity(parts: List((Option(Combinator), SimpleSelector))) : (Int, Int, Int)
  var ids = 0
  var cls = 0
  var tags = 0
  for (_, s) in parts
    case s
      SimpleSelector(
        tag: s_tag,
        id: s_id,
        classes: s_classes,
        attrs: s_attrs,
        pseudos: s_pseudos,
        pseudo_element?: s_pe?,
        pseudo_elem: _
      ):
        if s_id is Some(_)
          ids += 1
        end
        if s_pe?
          tags += 1
        end
        cls += s_classes.size + s_attrs.size
        for p in s_pseudos
          if p.starts_with?("where(") and p.ends_with?(")")
            Unit
          else if (p.starts_with?("is(") or p.starts_with?("not(")) and p.ends_with?(")")
            pbs = p.bytes
            pref_len = if p.starts_with?("is("): 3 else: 4
            inner = (pbs.slice(pref_len, pbs.size - 1).decode_utf8 or "").trim
            var best = (0, 0, 0)
            for isel in parse_selector_list_range(inner.bytes, 0, inner.bytes.size, None)
              if isel.specificity > best
                best = isel.specificity
              end
            end
            ids += best.0
            cls += best.1
            tags += best.2
          else
            cls += 1
          end
        end
        case s_tag
          Some(t) if t != "*": tags += 1
          Some(_): Unit
          None: Unit
        end
    end
  end
  (ids, cls, tags)
end

fn parse_complex_selector_range(
  bs: Bytes,
  from0: Int,
  to0: Int,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text)))
) : Option(ComplexSelector)
  var i = from0
  var n = to0
  while i < n and ws_byte?((bs.get(i) or 0).to_int)
    i += 1
  end
  while n > i and ws_byte?((bs.get(n - 1) or 0).to_int)
    n -= 1
  end
  return None if i >= n
  var parts = []
  (first_simple, next_i) = try parse_simple_selector(bs, i, n, doc_filter)
  parts = parts.append((None, first_simple))
  i = next_i

  while i < n
    if doc_filter is Some(_) and (parts.last.map(fn(p) p.1.pseudo_element? end) or false)
      return None
    end
    had_ws = ws_byte?((bs.get(i) or 0).to_int)
    while i < n and ws_byte?((bs.get(i) or 0).to_int)
      i += 1
    end
    break if i >= n
    cur = (bs.get(i) or 0).to_int
    comb = if cur == 62
      i += 1
      CombChild
    else if cur == 43
      i += 1
      CombAdjSibling
    else if cur == 126
      i += 1
      CombGenSibling
    else if had_ws
      CombDescendant
    else
      return None
    end
    while i < n and ws_byte?((bs.get(i) or 0).to_int)
      i += 1
    end
    (next_simple, after_i) = try parse_simple_selector(bs, i, n, doc_filter)
    parts = parts.append((Some(comb), next_simple))
    i = after_i
  end

  Some(ComplexSelector(parts: parts, specificity: compute_specificity(parts)))
end

fn parse_selector_list_range(
  bs: Bytes,
  from: Int,
  to: Int,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text)))
) : List(ComplexSelector)
  var out = []
  var start = from
  var i = from
  var paren_depth = 0
  var bracket_depth = 0
  var brace_depth = 0
  var quote = 0
  while i < to
    b = (bs.get(i) or 0).to_int
    if quote != 0
      if b == 92 and i + 1 < to
        i += 2
        continue
      end
      if b == quote
        quote = 0
      end
      i += 1
    else if b == 34 or b == 39
      quote = b
      i += 1
    else if b == 92 and i + 1 < to
      i += 2
    else if b == 40
      paren_depth += 1
      i += 1
    else if b == 41 and paren_depth > 0
      paren_depth -= 1
      i += 1
    else if b == 91
      bracket_depth += 1
      i += 1
    else if b == 93 and bracket_depth > 0
      bracket_depth -= 1
      i += 1
    else if b == 123
      brace_depth += 1
      i += 1
    else if b == 125 and brace_depth > 0
      brace_depth -= 1
      i += 1
    else if b == 44 and paren_depth == 0 and bracket_depth == 0 and brace_depth == 0
      if parse_complex_selector_range(bs, start, i, doc_filter) is Some(cs)
        out = out.append(cs)
      end
      start = i + 1
      i += 1
    else
      i += 1
    end
  end
  if start < to
    if parse_complex_selector_range(bs, start, to, doc_filter) is Some(cs)
      out = out.append(cs)
    end
  end
  out
end

## Parses a comma-separated CSS selector list (skipping any invalid/unsupported selector).
fn parse_selector_list(raw: Text) : List(ComplexSelector)
  bs = raw.bytes
  parse_selector_list_range(bs, 0, bs.size, None)
end

fn find_matching_brace(bs: Bytes, open_idx: Int, n: Int) : Int
  var i = open_idx + 1
  var depth = 1
  var quote = 0
  while i < n and depth > 0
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
    else if b == 123
      depth += 1
    else if b == 125
      depth -= 1
      return i if depth == 0
    end
    i += 1
  end
  n
end

fn extract_media_feature(low: Text, feature: Text) : Option(Length)
  parts = low.split(feature)
  for (idx, seg) in parts.enumerate
    continue if idx == 0
    trimmed = seg.trim_start
    if trimmed.starts_with?(":")
      bs = trimmed.bytes
      after = (slice_text(bs, 1, bs.size).split(")").first or "").trim
      if parse_length(after) is Some(len)
        return Some(len)
      end
    end
  end
  None
end

fn media_length_px(len: Length) : Option(Float)
  case len
    LenPx(v): Some(v)
    LenRem(v): Some(v * 16.0)
    LenEm(v): Some(v * 16.0)
    LenPercent(_) | LenAuto | LenCalc(_): None
  end
end

fn media_matches?(prelude: Text, viewport_w: Float) : Bool
  low = prelude.ascii_lowercase
  return false if low.contains?("print") and
    not low.contains?("screen") and
    not low.contains?("all")
  return false if low.contains?("prefers-color-scheme") and
    low.contains?("dark") and
    not low.contains?("light")
  if low.contains?("max-width")
    case extract_media_feature(low, "max-width")
      Some(len):
        if media_length_px(len) is Some(max_w)
          return false if viewport_w > max_w
        end
      None: Unit
    end
  end
  if low.contains?("min-width")
    case extract_media_feature(low, "min-width")
      Some(len):
        if media_length_px(len) is Some(min_w)
          return false if viewport_w < min_w
        end
      None: Unit
    end
  end
  true
end

fn keep_pruned_rule?(sels: List(ComplexSelector), decls: List(Declaration)) : Bool
  return false if decls.empty? or sels.empty?
  var all_pseudo? = true
  for s in sels
    case s.parts.last
      Some((_, last_s)) if last_s.pseudo_element?: Unit
      Some(_) | None:
        all_pseudo? = false
        break
    end
  end
  return true if not all_pseudo?
  for d in decls
    if d.property == "content"
      v = d.value.trim
      low = v.ascii_lowercase
      if not v.empty? and v != "\"\"" and v != "''" and low != "normal" and low != "none"
        return true
      end
    end
  end
  false
end

fn parse_rules_range(
  bs: Bytes,
  from: Int,
  to: Int,
  viewport_w: Float,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text))),
  acc: List(Rule)
) : List(Rule)
  var rules = acc
  var i = from
  var block_depth = 0
  filter_props? = doc_filter is Some(_)
  while i < to
    while i < to
      wb = (bs.get(i) or 0).to_int
      if ws_byte?(wb)
        i += 1
      else if wb == 125
        if block_depth > 0
          block_depth -= 1
        end
        i += 1
      else
        break
      end
    end
    break if i >= to
    start = i
    var quote = 0
    var hit_brace = false
    var hit_semi = false
    while i < to
      b = (bs.get(i) or 0).to_int
      if quote != 0
        if b == 92 and i + 1 < to
          i += 2
          continue
        end
        if b == quote
          quote = 0
        end
      else if b == 34 or b == 39
        quote = b
      else if b == 123
        hit_brace = true
        break
      else if b == 59
        hit_semi = true
        break
      end
      i += 1
    end
    if hit_semi
      i += 1
      continue
    end
    break if not hit_brace
    var ps = start
    var pe = i
    while ps < pe and ws_byte?((bs.get(ps) or 0).to_int)
      ps += 1
    end
    while pe > ps and ws_byte?((bs.get(pe - 1) or 0).to_int)
      pe -= 1
    end

    if ps < pe and (bs.get(ps) or 0).to_int == 64
      prelude = slice_text(bs, ps, pe)
      low_p = prelude.ascii_lowercase
      if (low_p.starts_with?("@media") and media_matches?(prelude, viewport_w)) or
        low_p.starts_with?("@layer") or
        low_p.starts_with?("@supports")
        block_depth += 1
        i += 1
      else
        close_idx = find_matching_brace(bs, i, to)
        i = if close_idx < to: close_idx + 1 else: to
      end
      continue
    end

    close_idx = find_matching_brace(bs, i, to)
    body_start = i + 1
    body_end = close_idx
    i = if close_idx < to: close_idx + 1 else: to

    continue if ps >= pe
    sels = parse_selector_list_range(bs, ps, pe, doc_filter)
    continue if sels.empty?
    decls = parse_declarations_range(bs, body_start, body_end, filter_props?)
    if not decls.empty? and (not filter_props? or keep_pruned_rule?(sels, decls))
      rules = rules.append(Rule(selectors: sels, declarations: decls))
    end
  end
  rules
end

fn braces_plain?(css: Text) : Bool
  if not css.contains?("\"") and not css.contains?("'")
    return true
  end
  qclean = if css.contains?("\\")
    css.replace("\\\\", "").replace("\\\"", "").replace("\\'", "")
  else
    css
  end
  dq = qclean.split("\"")
  last_dq = dq.size - 1
  var in_dq = false
  var in_sq = false
  for (didx, seg) in dq.enumerate
    if in_dq
      return false if seg.contains?("{") or seg.contains?("}")
    else if seg.contains?("'")
      sq = seg.split("'")
      last_sq = sq.size - 1
      for (sidx, sseg) in sq.enumerate
        if in_sq and (sseg.contains?("{") or sseg.contains?("}"))
          return false
        end
        if sidx < last_sq
          in_sq = not in_sq
        end
      end
    else if in_sq
      return false if seg.contains?("{") or seg.contains?("}")
    end
    if didx < last_dq and not in_sq
      in_dq = not in_dq
    end
  end
  not in_dq and not in_sq
end

fn strip_prelude_semis(seg: Text) : Text
  return seg.trim if not seg.contains?(";")
  if not seg.contains?("\"") and not seg.contains?("'")
    return (seg.split(";").last or "").trim
  end
  bs = seg.bytes
  n = bs.size
  var i = 0
  var last_semi = -1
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
    else if b == 59
      last_semi = i
    end
    i += 1
  end
  if last_semi >= 0
    slice_text(bs, last_semi + 1, n).trim
  else
    seg.trim
  end
end

fn parse_selector_list_fast(
  raw: Text,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text)))
) : List(ComplexSelector)
  if raw.contains?("(") or
    raw.contains?("[") or
    raw.contains?("\"") or
    raw.contains?("'") or
    raw.contains?("\\")
    bs = raw.bytes
    return parse_selector_list_range(bs, 0, bs.size, doc_filter)
  end
  var out = []
  for part in raw.split(",")
    s = part.trim
    continue if s.empty?
    if doc_filter is Some((ptags, pcls, pids, _))
      if not s.contains?(" ") and
        not s.contains?(":") and
        not s.contains?(">") and
        not s.contains?("+") and
        not s.contains?("~")
        if s.starts_with?(".") and not s.contains?("#")
          cparts = s.split(".")
          if cparts.size == 2
            cls = cparts.get(1) or ""
            continue if not pcls.has?(cls)
            if not cls.empty?
              out = out.append(
                ComplexSelector(
                  parts: [
                    (
                      None,
                      SimpleSelector(
                        tag: None,
                        id: None,
                        classes: [cls],
                        attrs: [],
                        pseudos: [],
                        pseudo_element?: false,
                        pseudo_elem: None
                      )
                    )
                  ],
                  specificity: (0, 1, 0)
                )
              )
              continue
            end
          else if cparts.size > 2
            var miss? = false
            for c in cparts.drop(1)
              if not c.empty? and not pcls.has?(c)
                miss? = true
                break
              end
            end
            continue if miss?
          end
        else if s.starts_with?("#") and not s.contains?(".")
          id_s = slice_text(s.bytes, 1, s.bytes.size)
          continue if not pids.has?(id_s)
        else if not s.contains?("#")
          if s.contains?(".")
            cparts = s.split(".")
            t0 = (cparts.get(0) or "").ascii_lowercase
            continue if not t0.empty? and t0 != "*" and not ptags.has?(t0)
            var miss? = false
            for c in cparts.drop(1)
              if not c.empty? and not pcls.has?(c)
                miss? = true
                break
              end
            end
            continue if miss?
          else if s != "*"
            continue if not ptags.has?(s.ascii_lowercase)
          end
        end
      else if not s.contains?(":") and
        not s.contains?(">") and
        not s.contains?("+") and
        not s.contains?("~") and
        not s.contains?("#") and
        s.starts_with?(".")
        first_tok = s.words.first or ""
        if first_tok.starts_with?(".")
          var cls_miss? = false
          for c in first_tok.split(".").drop(1)
            if not c.empty? and not pcls.has?(c)
              cls_miss? = true
              break
            end
          end
          continue if cls_miss?
        end
      end
    end
    sbs = s.bytes
    if parse_complex_selector_range(sbs, 0, sbs.size, doc_filter) is Some(cs)
      out = out.append(cs)
    end
  end
  out
end

fn parse_declarations_fast(raw: Text, filter_supported?: Bool) : List(Declaration)
  if raw.contains?("{") or raw.contains?("\"") or raw.contains?("'")
    bs = raw.bytes
    return parse_declarations_range(bs, 0, bs.size, filter_supported?)
  end
  var out = []
  for item in raw.split(";")
    t = item.trim
    continue if t.empty? or not t.contains?(":")
    parts = t.split(":")
    raw_prop = (parts.first or "").trim
    continue if raw_prop.empty?
    is_custom? = raw_prop.starts_with?("--")
    prop = if is_custom?: raw_prop else: raw_prop.ascii_lowercase
    continue if filter_supported? and not supported_property?(prop)
    val_raw = if parts.size == 2
      (parts.get(1) or "").trim
    else
      parts.drop(1).join(":").trim
    end
    continue if val_raw.empty?
    if val_raw.byte_count >= 10 and val_raw.contains?("!")
      low_val = val_raw.ascii_lowercase
      if low_val.ends_with?("!important")
        stripped = slice_text(val_raw.bytes, 0, val_raw.bytes.size - 10).trim
        out = out.append(Declaration(property: prop, value: stripped, important?: true))
      else
        out = out.append(Declaration(property: prop, value: val_raw, important?: false))
      end
    else
      out = out.append(Declaration(property: prop, value: val_raw, important?: false))
    end
  end
  out
end

fn parse_rules_fast(
  clean: Text,
  viewport_w: Float,
  doc_filter: Option((Set(Text), Set(Text), Set(Text), Set(Text)))
) : List(Rule)
  filter_props? = doc_filter is Some(_)
  var rules = []
  var stack = []
  var cur_sels = []
  var cur_decls = []
  open_parts = clean.split("{")
  last_open_idx = open_parts.size - 1
  for (oidx, part) in open_parts.enumerate
    segs = part.split("}")
    last_seg_idx = segs.size - 1
    for (sidx, seg) in segs.enumerate
      if sidx < last_seg_idx
        if not stack.empty?
          top = stack.last or 0
          stack = stack.take(stack.size - 1)
          if top == 2
            if not seg.trim.empty?
              cur_decls = cur_decls.concat(parse_declarations_fast(seg, filter_props?))
            end
            if not cur_decls.empty? and (
              not filter_props? or keep_pruned_rule?(cur_sels, cur_decls)
            )
              rules = rules.append(Rule(selectors: cur_sels, declarations: cur_decls))
            end
            cur_sels = []
            cur_decls = []
          end
        end
      else if oidx < last_open_idx
        top = if stack.empty?: 1 else: (stack.last or 0)
        if top == 1
          prelude = strip_prelude_semis(seg)
          if prelude.starts_with?("@")
            low_p = prelude.ascii_lowercase
            if (low_p.starts_with?("@media") and media_matches?(prelude, viewport_w)) or
              low_p.starts_with?("@layer") or
              low_p.starts_with?("@supports")
              stack = stack.append(1)
            else
              stack = stack.append(0)
            end
          else if prelude.empty?
            stack = stack.append(3)
          else
            sels = parse_selector_list_fast(prelude, doc_filter)
            if sels.empty?
              stack = stack.append(3)
            else
              cur_sels = sels
              cur_decls = []
              stack = stack.append(2)
            end
          end
        else if top == 2
          if seg.contains?(";")
            semi_parts = seg.split(";")
            before_nested = semi_parts.take(semi_parts.size - 1).join(";")
            if not before_nested.trim.empty?
              cur_decls = cur_decls.concat(parse_declarations_fast(before_nested, filter_props?))
            end
          end
          stack = stack.append(0)
        else
          stack = stack.append(0)
        end
      end
    end
  end
  rules
end

fn sel_has_unsupported_dynamic_pseudo?(sel_raw: Text) : Bool
  low = sel_raw.ascii_lowercase
  return false if not low.contains?(":")
  low.contains?(":hover") or
    low.contains?(":focus") or
    low.contains?(":active") or
    low.contains?(":visited") or
    low.contains?("::placeholder") or
    low.contains?("::selection") or
    low.contains?("::-webkit-") or
    low.contains?("::-moz-")
end

fn compact_decls_range(bs: Bytes, from: Int, to: Int, keep_content?: Bool) : List(Text)
  var out = []
  var i = from
  while i < to
    while i < to
      b = (bs.get(i) or 0).to_int
      break if not (ws_byte?(b) or b == 59)
      i += 1
    end
    break if i >= to

    prop_start = i
    var colon_idx = -1
    var hit_brace = false
    var hit_semi = false
    var quote = 0
    while i < to
      b = (bs.get(i) or 0).to_int
      if quote != 0
        if b == 92 and i + 1 < to
          i += 2
          continue
        end
        if b == quote
          quote = 0
        end
      else if b == 34 or b == 39
        quote = b
      else if b == 123
        close_idx = find_matching_brace(bs, i, to)
        i = if close_idx < to: close_idx + 1 else: to
        hit_brace = true
        break
      else if b == 59
        hit_semi = true
        i += 1
        break
      else if b == 58 and colon_idx < 0
        colon_idx = i
      end
      i += 1
    end
    continue if hit_brace
    if colon_idx < 0
      if not hit_semi
        break
      end
      continue
    end
    raw_prop = slice_text(bs, prop_start, colon_idx).trim
    continue if raw_prop.empty?
    is_custom? = raw_prop.starts_with?("--")
    prop = if is_custom?: raw_prop else: raw_prop.ascii_lowercase
    keep? = if is_custom?
      true
    else if prop == "content"
      keep_content?
    else
      supported_non_content_props.has?(prop)
    end
    continue if not keep?

    val_end = if hit_semi: i - 1 else: to
    val = slice_text(bs, colon_idx + 1, val_end).trim
    if not val.empty?
      out = out.append("#{prop}:#{val}")
    end
  end
  out
end

fn decl_has_useful_content?(decls: List(Text)) : Bool
  for d in decls
    if d.starts_with?("content:")
      bs = d.bytes
      v = slice_text(bs, 8, bs.size).trim
      low = v.ascii_lowercase
      if not v.empty? and v != "\"\"" and v != "''" and low != "none" and low != "normal"
        return true
      end
    end
  end
  false
end

fn compact_rules_range(bs: Bytes, from: Int, to: Int, acc: List(Text)) : List(Text)
  var out = acc
  var i = from
  while i < to
    while i < to
      wb = (bs.get(i) or 0).to_int
      if ws_byte?(wb) or wb == 125
        i += 1
      else
        break
      end
    end
    break if i >= to
    start = i
    var quote = 0
    var hit_brace = false
    var hit_semi = false
    while i < to
      b = (bs.get(i) or 0).to_int
      if quote != 0
        if b == 92 and i + 1 < to
          i += 2
          continue
        end
        if b == quote
          quote = 0
        end
      else if b == 34 or b == 39
        quote = b
      else if b == 123
        hit_brace = true
        break
      else if b == 59
        hit_semi = true
        break
      end
      i += 1
    end
    if hit_semi
      i += 1
      continue
    end
    break if not hit_brace
    var ps = start
    var pe = i
    while ps < pe and ws_byte?((bs.get(ps) or 0).to_int)
      ps += 1
    end
    while pe > ps and ws_byte?((bs.get(pe - 1) or 0).to_int)
      pe -= 1
    end

    close_idx = find_matching_brace(bs, i, to)
    body_start = i + 1
    body_end = close_idx
    i = if close_idx < to: close_idx + 1 else: to

    continue if ps >= pe
    if (bs.get(ps) or 0).to_int == 64
      prelude = slice_text(bs, ps, pe).trim
      low_p = prelude.ascii_lowercase
      if low_p.starts_with?("@media")
        if not (
          low_p.contains?("print") and not low_p.contains?("screen") and not low_p.contains?("all")
        ) and
          not (
            low_p.contains?("prefers-color-scheme") and
              low_p.contains?("dark") and
              not low_p.contains?("light")
          )
          inner_parts = compact_rules_range(bs, body_start, body_end, [])
          if not inner_parts.empty?
            out = out.append("#{prelude}{#{inner_parts.join("")}}")
          end
        end
      else if low_p.starts_with?("@layer") or low_p.starts_with?("@supports")
        out = compact_rules_range(bs, body_start, body_end, out)
      end
      continue
    end

    sel_raw = slice_text(bs, ps, pe)
    var kept_sels = []
    var keep_content? = false
    var all_pseudo? = true
    for s in split_top_level(sel_raw, 44)
      ts = s.trim
      continue if ts.empty?
      continue if sel_has_unsupported_dynamic_pseudo?(ts)
      low_s = ts.ascii_lowercase
      if low_s.contains?(":before") or low_s.contains?(":after")
        keep_content? = true
      else
        all_pseudo? = false
      end
      kept_sels = kept_sels.append(ts)
    end
    continue if kept_sels.empty?
    kept_decls = compact_decls_range(bs, body_start, body_end, keep_content?)
    if not kept_decls.empty? and (not all_pseudo? or decl_has_useful_content?(kept_decls))
      out = out.append("#{kept_sels.join(",")}{#{kept_decls.join(";")}}")
    end
  end
  out
end

fn compact_decls_fast(raw: Text, keep_content?: Bool) : List(Text)
  if raw.contains?("{") or raw.contains?("\"") or raw.contains?("'")
    bs = raw.bytes
    return compact_decls_range(bs, 0, bs.size, keep_content?)
  end
  var out = []
  for item in raw.split(";")
    t = item.trim
    continue if t.empty? or not t.contains?(":")
    parts = t.split(":")
    raw_prop = (parts.first or "").trim
    continue if raw_prop.empty?
    is_custom? = raw_prop.starts_with?("--")
    prop = if is_custom?: raw_prop else: raw_prop.ascii_lowercase
    keep? = if is_custom?
      true
    else if prop == "content"
      keep_content?
    else
      supported_non_content_props.has?(prop)
    end
    continue if not keep?
    val = if parts.size == 2
      (parts.get(1) or "").trim
    else
      parts.drop(1).join(":").trim
    end
    if not val.empty?
      out = out.append("#{prop}:#{val}")
    end
  end
  out
end

fn compact_sel_list(sel_raw: Text) : (List(Text), Bool, Bool)
  var kept_sels = []
  var keep_content? = false
  var all_pseudo? = true
  raw_list = if sel_raw.contains?("(") or
    sel_raw.contains?("[") or
    sel_raw.contains?("\"") or
    sel_raw.contains?("'")
    split_top_level(sel_raw, 44)
  else
    sel_raw.split(",")
  end
  for s in raw_list
    ts = s.trim
    continue if ts.empty?
    continue if sel_has_unsupported_dynamic_pseudo?(ts)
    if ts.contains?(":")
      low_s = ts.ascii_lowercase
      if low_s.contains?(":before") or low_s.contains?(":after")
        keep_content? = true
      else
        all_pseudo? = false
      end
    else
      all_pseudo? = false
    end
    kept_sels = kept_sels.append(ts)
  end
  (kept_sels, keep_content?, all_pseudo? and not kept_sels.empty?)
end

fn compact_rules_fast(clean: Text) : Text
  var out = []
  var stack = []
  var cur_sels = ""
  var cur_keep_c? = false
  var cur_all_pseudo? = false
  var cur_decls = []
  open_parts = clean.split("{")
  last_open_idx = open_parts.size - 1
  for (oidx, part) in open_parts.enumerate
    segs = part.split("}")
    last_seg_idx = segs.size - 1
    for (sidx, seg) in segs.enumerate
      if sidx < last_seg_idx
        if not stack.empty?
          top = stack.last or 0
          stack = stack.take(stack.size - 1)
          if top == 2
            if not seg.trim.empty?
              cur_decls = cur_decls.concat(compact_decls_fast(seg, cur_keep_c?))
            end
            if not cur_decls.empty? and
              not cur_sels.empty? and (not cur_all_pseudo? or decl_has_useful_content?(cur_decls))
              out = out.append("#{cur_sels}{#{cur_decls.join(";")}}")
            end
            cur_sels = ""
            cur_keep_c? = false
            cur_all_pseudo? = false
            cur_decls = []
          else if top == 4
            out = out.append("}")
          end
        end
      else if oidx < last_open_idx
        top = if stack.empty?: 1 else: (stack.last or 0)
        if top == 1
          prelude = strip_prelude_semis(seg)
          if prelude.starts_with?("@")
            low_p = prelude.ascii_lowercase
            if low_p.starts_with?("@media")
              if not (
                low_p.contains?("print") and
                  not low_p.contains?("screen") and
                  not low_p.contains?("all")
              ) and
                not (
                  low_p.contains?("prefers-color-scheme") and
                    low_p.contains?("dark") and
                    not low_p.contains?("light")
                )
                out = out.append("#{prelude}{")
                stack = stack.append(4)
              else
                stack = stack.append(0)
              end
            else if low_p.starts_with?("@layer") or low_p.starts_with?("@supports")
              stack = stack.append(1)
            else
              stack = stack.append(0)
            end
          else if prelude.empty?
            stack = stack.append(3)
          else
            (ks, kc?, ap?) = compact_sel_list(prelude)
            if ks.empty?
              stack = stack.append(3)
            else
              cur_sels = ks.join(",")
              cur_keep_c? = kc?
              cur_all_pseudo? = ap?
              cur_decls = []
              stack = stack.append(2)
            end
          end
        else if top == 4
          prelude = strip_prelude_semis(seg)
          if prelude.starts_with?("@")
            low_p = prelude.ascii_lowercase
            if low_p.starts_with?("@layer") or low_p.starts_with?("@supports")
              stack = stack.append(1)
            else
              stack = stack.append(0)
            end
          else if prelude.empty?
            stack = stack.append(3)
          else
            (ks, kc?, ap?) = compact_sel_list(prelude)
            if ks.empty?
              stack = stack.append(3)
            else
              cur_sels = ks.join(",")
              cur_keep_c? = kc?
              cur_all_pseudo? = ap?
              cur_decls = []
              stack = stack.append(2)
            end
          end
        else if top == 2
          if seg.contains?(";")
            semi_parts = seg.split(";")
            before_nested = semi_parts.take(semi_parts.size - 1).join(";")
            if not before_nested.trim.empty?
              cur_decls = cur_decls.concat(compact_decls_fast(before_nested, cur_keep_c?))
            end
          end
          stack = stack.append(0)
        else
          stack = stack.append(0)
        end
      end
    end
  end
  out.join("")
end

## Compacts a raw external CSS stylesheet by stripping comments, print/@keyframes/@font-face blocks, dynamic pseudo selectors, and unsupported properties.
fn compact_stylesheet(raw_css: Text, viewport_w: Float) : Text
  _ = viewport_w
  clean = strip_comments(raw_css)
  if braces_plain?(clean)
    return compact_rules_fast(clean)
  end
  bs = clean.bytes
  compact_rules_range(bs, 0, bs.size, []).join("")
end

fn unquote_font_family_token(raw: Text) : Text
  t = raw.trim
  if (t.starts_with?("\"") and t.ends_with?("\"")) or (t.starts_with?("'") and t.ends_with?("'"))
    bs = t.bytes
    return (bs.slice(1, bs.size - 1).decode_utf8 or t).trim
  end
  t
end

fn parse_font_format_hint(part: Text) : Text
  low = part.ascii_lowercase
  return "woff" if low.contains?("format(\"woff\")") or
    low.contains?("format('woff')") or
    low.contains?("format(woff)")
  return "woff2" if low.contains?("format(\"woff2\")") or
    low.contains?("format('woff2')") or
    low.contains?("format(woff2)")
  return "truetype" if low.contains?("format(\"truetype\")") or
    low.contains?("format('truetype')") or
    low.contains?("format(truetype)")
  return "opentype" if low.contains?("format(\"opentype\")") or
    low.contains?("format('opentype')") or
    low.contains?("format(opentype)")
  ""
end

fn parse_font_src_best(val: Text) : (Text, Text)
  var fallback_url = ""
  var fallback_fmt = ""
  for part in split_comma_top_level(val)
    var url_opt = None
    for tok in split_ws_top_level(part)
      if tok.trim.ascii_lowercase.starts_with?("url(")
        url_opt = parse_css_url(tok)
        break if url_opt is Some(_)
      end
    end
    if url_opt is Some(u)
      trimmed = u.trim
      continue if trimmed.empty?
      fmt = parse_font_format_hint(part)
      low_u = trimmed.ascii_lowercase
      is_woff2? = fmt == "woff2" or
        low_u.ends_with?(".woff2") or
        low_u.starts_with?("data:font/woff2")
      if not is_woff2?
        return (trimmed, fmt)
      end
      if fallback_url.empty?
        fallback_url = trimmed
        fallback_fmt = fmt
      end
    end
  end
  (fallback_url, fallback_fmt)
end

fn parse_font_face_block(body: Text) : Option(FontFaceRule)
  var fam = ""
  var url = ""
  var fmt = ""
  var bold? = false
  var italic? = false
  for d in parse_declarations(body)
    case d.property.ascii_lowercase
      "font-family":
        first = split_comma_top_level(d.value).first or ""
        fam = unquote_font_family_token(first)
      "src":
        (u_src, f_src) = parse_font_src_best(d.value)
        url = u_src
        fmt = f_src
      "font-weight":
        low = d.value.trim.ascii_lowercase
        if low == "bold" or (parse_float_lenient(low) or 400.0) >= 600.0
          bold? = true
        end
      "font-style":
        low = d.value.trim.ascii_lowercase
        if low == "italic" or low == "oblique"
          italic? = true
        end
      _: Unit
    end
  end
  return None if fam.empty? or url.empty?
  Some(FontFaceRule(family: fam, src_url: url, format: fmt, bold?: bold?, italic?: italic?))
end

fn parse_font_faces_range(bs: Bytes, from: Int, to: Int, acc: List(FontFaceRule)) : List(
  FontFaceRule
)
  var out = acc
  var i = from
  while i < to
    start = i
    while i < to and (bs.get(i) or 0).to_int != 123
      if (bs.get(i) or 0).to_int == 59
        i += 1
        break
      end
      i += 1
    end
    break if i >= to
    if (bs.get(i) or 0).to_int != 123
      continue
    end
    prelude = slice_text(bs, start, i).trim
    close_idx = find_matching_brace(bs, i, to)
    body_start = i + 1
    body_end = close_idx
    i = if close_idx < to: close_idx + 1 else: to
    low_p = prelude.ascii_lowercase
    if low_p.starts_with?("@font-face")
      if parse_font_face_block(slice_text(bs, body_start, body_end)) is Some(rule)
        out = out.append(rule)
      end
    else if low_p.starts_with?("@media") or
      low_p.starts_with?("@layer") or
      low_p.starts_with?("@supports")
      out = parse_font_faces_range(bs, body_start, body_end, out)
    end
  end
  out
end

## Extracts `@font-face` rules from a raw CSS stylesheet (prefers non-WOFF2 sources when available).
fn parse_font_faces(raw_css: Text) : List(FontFaceRule)
  return [] if not raw_css.contains?("@font-face") and not raw_css.contains?("@FONT-FACE")
  clean = strip_comments(raw_css)
  bs = clean.bytes
  parse_font_faces_range(bs, 0, bs.size, [])
end

## Parses a CSS stylesheet for a default `1280px` desktop viewport.
fn parse_stylesheet(css: Text) : Stylesheet
  parse_stylesheet_for_width(css, 1280.0)
end

## Parses a CSS stylesheet evaluating `@media (min-width / max-width)` queries against `viewport_w`.
fn parse_stylesheet_for_width(css: Text, viewport_w: Float) : Stylesheet
  clean = strip_comments(css)
  if braces_plain?(clean)
    return Stylesheet(rules: parse_rules_fast(clean, viewport_w, None))
  end
  bs = clean.bytes
  Stylesheet(rules: parse_rules_range(bs, 0, bs.size, viewport_w, None, []))
end

## Parses a CSS stylesheet pruning selectors and properties unreachable in the given document summary.
fn parse_stylesheet_for_doc(
  css: Text,
  viewport_w: Float,
  present_tags: Set(Text),
  present_classes: Set(Text),
  present_ids: Set(Text),
  present_attrs: Set(Text)
) : Stylesheet
  clean = strip_comments(css)
  df = Some((present_tags, present_classes, present_ids, present_attrs))
  if braces_plain?(clean)
    return Stylesheet(rules: parse_rules_fast(clean, viewport_w, df))
  end
  bs = clean.bytes
  Stylesheet(rules: parse_rules_range(bs, 0, bs.size, viewport_w, df, []))
end

test "CSS parser parses rules, specificity, media queries, comments, and inline styles"
  css = """
    /* Global reset */
    body { margin: 0; color: #222; }
    #nav > ul.links li a.active { color: #ff6600 !important; }
    @media (max-width: 600px) {
      .sidebar { display: none; }
    }
    """
  desktop = parse_stylesheet_for_width(css, 1280.0)
  mobile = parse_stylesheet_for_width(css, 390.0)
  assert desktop.rules.size == 2
  assert mobile.rules.size == 3
  r2 = desktop.rules.get(1) or stop "rule 2"
  sel = r2.selectors.first or stop "sel"
  assert sel.specificity == (1, 2, 3)
  decl = r2.declarations.first or stop "decl"
  assert decl.property == "color"
  assert decl.important?

  ws_css = "@media only screen and (min-width : 300px) and (max-width : 750px) { .m { display: none; } }"
  assert parse_stylesheet_for_width(ws_css, 390.0).rules.size == 1
  assert parse_stylesheet_for_width(ws_css, 1280.0).rules.size == 0
end

test "CSS parser unwraps @layer/@supports, rem media queries, escaped selectors, --*, calc, grid, and position"
  tw_css = """
    @layer properties;
    @layer theme {
      :root, :host { --Spacing-Base: .25rem; --color-ink: #1c2d27; }
    }
    @layer utilities {
      @supports (display: grid) {
        .grid { display: grid; }
      }
      .gap-1\\.5 { gap: calc(var(--Spacing-Base) * 6); }
      @media (min-width: 48rem) {
        .md\\:grid-cols-3 { grid-template-columns: repeat(3, minmax(0, 1fr)); }
      }
    }
    """
  desktop = parse_stylesheet_for_width(tw_css, 1280.0)
  mobile = parse_stylesheet_for_width(tw_css, 390.0)
  assert desktop.rules.size == 4
  assert mobile.rules.size == 3

  r_theme = desktop.rules.get(0) or stop "theme rule"
  assert (r_theme.declarations.get(0) or stop "d0").property == "--Spacing-Base"

  r_gap = desktop.rules.get(2) or stop "gap rule"
  assert (r_gap.selectors.first or stop "gap sel").parts.first.map(fn(p) p.1.classes end) ==
    Some(["gap-1.5"])

  r_md = desktop.rules.get(3) or stop "md rule"
  assert (r_md.selectors.first or stop "md sel").parts.first.map(fn(p) p.1.classes end) ==
    Some(["md:grid-cols-3"])

  c1 = parse_calc("calc(100% - 20px)") or stop "c1"
  assert eval_calc(c1, Some(500.0), 16.0) == Some(480.0)
  c2 = parse_calc("calc(calc(.25rem * 4) + 2em)") or stop "c2"
  assert eval_calc(c2, None, 10.0) == Some(36.0)
  c3 = parse_calc("calc(1 / .5)") or stop "c3"
  assert eval_calc(c3, None, 16.0) == Some(2.0)
  assert parse_calc("calc(10px / 0)").map(fn(e) eval_calc(e, None, 16.0) end) == Some(None)

  tracks = parse_grid_tracks("200px repeat(2, minmax(0, 1fr)) auto")
  assert tracks.size == 4
  assert parse_grid_placement("span 2 / span 2") ==
    Some(GridPlacement(start: None, end_line: None, span: 2))
  assert parse_grid_placement("2 / 5") ==
    Some(GridPlacement(start: Some(2), end_line: Some(5), span: 3))
  assert parse_grid_placement("1 / -1") ==
    Some(GridPlacement(start: Some(1), end_line: Some(-1), span: 1))
  assert parse_position("fixed") == Some(PosFixed)
  assert parse_z_index("50") == Some(Some(50))
  assert parse_z_index("auto") == Some(None)

  pruned = parse_stylesheet_for_doc(
    """
      .missing { mask-image: url(data:image/svg+xml,ignored); color: red; }
      div.present { mask-image: url(x); padding: 8px; --brand: #123456; }
      @layer base { span[data-keep] { margin-top: 4px; } }
      """,
    1280.0,
    ["div", "span"].to_set,
    ["present"].to_set,
    Set.empty,
    ["data-keep"].to_set
  )
  assert pruned.rules.size == 2
  assert (pruned.rules.get(0) or stop "pruned0").declarations.size == 2
  assert (pruned.rules.get(1) or stop "pruned1").declarations.size == 1

  v04_css = """
    .tag::before { content: "#"; }
    .tag:after { content: "!"; }
    .clearfix::after { content: ""; display: block; clear: both; }
    .box { float: left; clear: both; text-transform: uppercase; text-overflow: ellipsis; white-space: nowrap; }
    .inp::placeholder { color: #888; }
    """
  v04_pruned = parse_stylesheet_for_doc(
    v04_css,
    1280.0,
    ["span", "div"].to_set,
    ["tag", "clearfix", "box", "inp"].to_set,
    Set.empty,
    Set.empty
  )
  # clearfix::after (empty content) and .inp::placeholder (unsupported) pruned; 3 rules kept!
  assert v04_pruned.rules.size == 3
  r_bf = v04_pruned.rules.get(0) or stop "bf"
  s_bf = (r_bf.selectors.first or stop "sbf").parts.first.map(fn(p) p.1 end) or stop "sf"
  assert s_bf.pseudo_element? and s_bf.pseudo_elem == Some("before")
end

test "CSS parses linear-gradient, url(), and compacts stylesheets safely"
  g1 = parse_linear_gradient("linear-gradient(135deg, #0f172a, #0369a1 80%)") or stop "g1"
  assert g1.angle_deg == 135.0
  assert g1.stops.size == 2
  assert (g1.stops.get(0) or stop "s0").pos == 0.0
  assert (g1.stops.get(1) or stop "s1").pos == 0.8

  g2 = parse_linear_gradient("linear-gradient(to right, rgba(255, 0, 0, 0.5), blue, white)") or
    stop "g2"
  assert g2.angle_deg == 90.0
  assert g2.stops.size == 3
  assert (g2.stops.get(1) or stop "s1").pos == 0.5
  assert (g2.stops.get(2) or stop "s2").pos == 1.0

  assert parse_css_url("url('/assets/hero.png')") == Some("/assets/hero.png")
  assert parse_css_url("URL(\"https://example.org/a.svg\")") == Some("https://example.org/a.svg")
  assert parse_css_url("url(\"triangle.svg\"), linear-gradient(transparent, transparent)") == None
  multi_layers = split_comma_top_level(
    "url(\"triangle.svg\"), linear-gradient(transparent, transparent)"
  )
  assert multi_layers.size == 2
  assert parse_css_url(multi_layers.get(0) or "") == Some("triangle.svg")

  raw = """
    /* giant comment to strip */
    @import url('/reset.css');
    @font-face { font-family: Custom; src: url('/font.woff2'); }
    @keyframes spin { from { opacity: 0; } to { opacity: 1; } }
    @media print { .noprint { display: none; } }
    .btn { color: #fff; cursor: pointer; pointer-events: none; background-image: linear-gradient(to bottom, #1e293b, #0284c7); }
    .btn:hover, .btn:focus { color: #ff0; }
    .tag::before { content: "["; color: #64748b; }
    @media (max-width: 600px) { .stack { flex-direction: column; transition: all 0.2s; } }
    """
  compacted = compact_stylesheet(raw, 1100.0)
  assert not compacted.contains?("giant comment")
  assert not compacted.contains?("@font-face")
  assert not compacted.contains?("@keyframes")
  assert not compacted.contains?("@media print")
  assert not compacted.contains?("cursor")
  assert not compacted.contains?(":hover")
  assert compacted.contains?("background-image:linear-gradient")
  assert compacted.contains?("content:\"[\"")
  assert compacted.contains?("@media (max-width: 600px)")

  # Compacted stylesheet parses cleanly across both desktop and mobile viewports
  assert parse_stylesheet_for_width(compacted, 1100.0).rules.size == 2
  assert parse_stylesheet_for_width(compacted, 390.0).rules.size == 3

  assert parse_position("sticky") == Some(PosSticky)
  ff_css = """
    @font-face {
      font-family: "Web Sans";
      src: url('/fonts/sans.woff2') format('woff2'), url('/fonts/sans.woff') format('woff');
      font-weight: 700;
      font-style: italic;
    }
    """
  faces = parse_font_faces(ff_css)
  assert faces.size == 1
  f0 = faces.get(0) or stop "font face"
  assert f0.family == "Web Sans"
  assert f0.src_url == "/fonts/sans.woff"
  assert f0.format == "woff"
  assert f0.bold? and f0.italic?
end
