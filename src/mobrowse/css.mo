## CSS stylesheet parser, selector AST, specificity calculator, lengths, and color parser.
module Mobrowse.Css
expose Color(..),
Length(..),
Declaration(..),
AttrOp(..),
AttrSelector(..),
SimpleSelector(..),
Combinator(..),
ComplexSelector(..),
Rule(..),
Stylesheet(..),
rgb,
rgba,
color_to_css,
parse_color,
parse_length,
parse_float_lenient,
strip_comments,
parse_declarations,
parse_selector_list,
parse_stylesheet,
parse_stylesheet_for_width

## RGBA color with 0..255 channels.
struct Color
  r: Int
  g: Int
  b: Int
  a: Int
end

## CSS length unit.
enum Length
  LenPx(Float)
  LenEm(Float)
  LenRem(Float)
  LenPercent(Float)
  LenAuto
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

fn hex2(n: Int) : Text
  digits = "0123456789abcdef".chars
  hi = digits.get(clamp_byte(n).floor_div(16)) or '0'
  lo = digits.get(clamp_byte(n).floor_mod(16)) or '0'
  "#{hi}#{lo}"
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

## Parses a CSS length (`auto`, `0`, `px`, `em`, `rem`, `%`, `pt`).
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

## Strips `/* ... */` CSS comments while preserving quoted strings.
fn strip_comments(css: Text) : Text
  return css if not css.contains?("/*")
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
    else if b == sep and paren_depth == 0 and bracket_depth == 0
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

## Parses a CSS declaration block (`color: red; margin: 0 auto !important`).
fn parse_declarations(raw: Text) : List(Declaration)
  clean = strip_comments(raw)
  var out = []
  for item in split_top_level(clean, 59)
    trimmed = item.trim
    continue if trimmed.empty?
    bs = trimmed.bytes
    var colon_idx = -1
    var i = 0
    while i < bs.size
      if (bs.get(i) or 0).to_int == 58
        colon_idx = i
        break
      end
      i += 1
    end
    continue if colon_idx <= 0
    prop = slice_text(bs, 0, colon_idx).trim.ascii_lowercase
    val_raw = slice_text(bs, colon_idx + 1, bs.size).trim
    continue if prop.empty? or val_raw.empty?
    low_val = val_raw.ascii_lowercase
    if low_val.ends_with?("!important")
      stripped = slice_text(val_raw.bytes, 0, val_raw.bytes.size - 10).trim
      out = out.append(Declaration(property: prop, value: stripped, important?: true))
    else
      out = out.append(Declaration(property: prop, value: val_raw, important?: false))
    end
  end
  out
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

fn parse_simple_selector(bs: Bytes, start: Int, n: Int) : Option((SimpleSelector, Int))
  var tag = None
  var id = None
  var classes = []
  var attrs = []
  var pseudos = []
  var pseudo_element? = false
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
      tag = Some(slice_text(bs, t_start, i).ascii_lowercase)
      consumed = true
    end
  end

  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 35
      i += 1
      id_start = i
      while i < n and ident_char?((bs.get(i) or 0).to_int)
        i += 1
      end
      return None if i == id_start
      id = Some(slice_text(bs, id_start, i))
      consumed = true
    else if b == 46
      i += 1
      c_start = i
      while i < n and ident_char?((bs.get(i) or 0).to_int)
        i += 1
      end
      return None if i == c_start
      classes = classes.append(slice_text(bs, c_start, i))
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
      attrs = attrs.append(attr_sel)
      i += 1
      consumed = true
    else if b == 58
      i += 1
      if i < n and (bs.get(i) or 0).to_int == 58
        pseudo_element? = true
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
      if pname == "before" or pname == "after" or pname == "placeholder"
        pseudo_element? = true
      else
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
    pseudo_element?: pseudo_element?
  )
  Some((sel, i))
end

fn compute_specificity(parts: List((Option(Combinator), SimpleSelector))) : (Int, Int, Int)
  var ids = 0
  var cls = 0
  var tags = 0
  for (_, s) in parts
    if s.id is Some(_)
      ids += 1
    end
    cls += s.classes.size + s.attrs.size + s.pseudos.size
    case s.tag
      Some(t) if t != "*": tags += 1
      Some(_): Unit
      None: Unit
    end
  end
  (ids, cls, tags)
end

fn parse_complex_selector(raw: Text) : Option(ComplexSelector)
  t = raw.trim
  return None if t.empty?
  bs = t.bytes
  n = bs.size
  var parts = []
  var i = 0
  (first_simple, next_i) = try parse_simple_selector(bs, i, n)
  parts = parts.append((None, first_simple))
  i = next_i

  while i < n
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
    (next_simple, after_i) = try parse_simple_selector(bs, i, n)
    parts = parts.append((Some(comb), next_simple))
    i = after_i
  end

  Some(ComplexSelector(parts: parts, specificity: compute_specificity(parts)))
end

## Parses a comma-separated CSS selector list (skipping any invalid/unsupported selector).
fn parse_selector_list(raw: Text) : List(ComplexSelector)
  var out = []
  for seg in split_top_level(raw, 44)
    case parse_complex_selector(seg)
      Some(cs): out = out.append(cs)
      None: Unit
    end
  end
  out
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

fn media_matches?(prelude: Text, viewport_w: Float) : Bool
  low = prelude.ascii_lowercase
  return false if low.contains?("print") and
    not low.contains?("screen") and
    not low.contains?("all")
  if low.contains?("max-width")
    case extract_media_feature(low, "max-width")
      Some(LenPx(max_w)): return false if viewport_w > max_w
      Some(_): Unit
      None: Unit
    end
  end
  if low.contains?("min-width")
    case extract_media_feature(low, "min-width")
      Some(LenPx(min_w)): return false if viewport_w < min_w
      Some(_): Unit
      None: Unit
    end
  end
  true
end

fn parse_rules_inner(clean: Text, viewport_w: Float, acc: List(Rule)) : List(Rule)
  bs = clean.bytes
  n = bs.size
  var rules = acc
  var i = 0
  while i < n
    while i < n and ws_byte?((bs.get(i) or 0).to_int)
      i += 1
    end
    break if i >= n
    start = i
    var quote = 0
    var hit_brace = false
    var hit_semi = false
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
    prelude = slice_text(bs, start, i).trim
    close_idx = find_matching_brace(bs, i, n)
    body = slice_text(bs, i + 1, close_idx)
    i = if close_idx < n: close_idx + 1 else: n
    if prelude.starts_with?("@")
      low_p = prelude.ascii_lowercase
      if low_p.starts_with?("@media")
        if media_matches?(prelude, viewport_w)
          rules = parse_rules_inner(body, viewport_w, rules)
        end
      end
      continue
    end
    sels = parse_selector_list(prelude)
    decls = parse_declarations(body)
    if not sels.empty? and not decls.empty?
      rules = rules.append(Rule(selectors: sels, declarations: decls))
    end
  end
  rules
end

## Parses a CSS stylesheet for a default `1280px` desktop viewport.
fn parse_stylesheet(css: Text) : Stylesheet
  parse_stylesheet_for_width(css, 1280.0)
end

## Parses a CSS stylesheet evaluating `@media (min-width / max-width)` queries against `viewport_w`.
fn parse_stylesheet_for_width(css: Text, viewport_w: Float) : Stylesheet
  clean = strip_comments(css)
  Stylesheet(rules: parse_rules_inner(clean, viewport_w, []))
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
