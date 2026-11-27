## Pure-Mo capability-sandboxed JavaScript & DOM runtime for MoBrowse.
module Mobrowse.Js
expose JsVal(..),
JsFuncDef(..),
JsListener(..),
JsState(..),
JsConfig(..),
JsResult(..),
empty_state,
default_config,
viewer_config,
has_page_scripts?,
val_to_text,
val_to_json,
has_click_handler?,
has_event_handler?,
clickable_node_ids,
run_page_scripts,
eval,
dispatch_event
use Json
use Mobrowse.Dom
use Mobrowse.Html
use Mobrowse.Selector
use Mobrowse.Url

## Serializable JavaScript runtime value (with DOM node handles and function IDs).
enum JsVal
  JsUndefined
  JsNull
  JsBool(val: Bool)
  JsNum(val: Float)
  JsStr(val: Text)
  JsArray(items: List(JsVal))
  JsObject(fields: Map(Text, JsVal))
  JsDomNode(node_id: Int)
  JsFuncRef(name: Text)
end

## Stored JS function / arrow closure surviving serialization between viewer requests.
struct JsFuncDef
  params: List(Text)
  body_src: Text
  expr?: Bool
  env_chain: List(Text)
end

## DOM/document/window event listener registration.
struct JsListener
  node_id: Int
  event: Text
  handler_fn: Text
end

## Complete serializable JS heap & DOM listener state for a tab.
struct JsState
  globals: Map(Text, JsVal)
  functions: Map(Text, JsFuncDef)
  envs: Map(Text, Map(Text, JsVal))
  next_fn_id: Int
  next_env_id: Int
  listeners: List(JsListener)
  console_logs: List(Text)
  errors: List(Text)
  storage: Map(Text, Text)
end

## Execution safety caps bounding VM instruction work and script sizes.
struct JsConfig
  max_steps: Int
  max_depth: Int
  max_script_bytes: Int
  max_total_script_bytes: Int
end

## Result returned by running inline scripts, `eval`, or `dispatch_event`.
struct JsResult
  value: JsVal
  doc: Dom.Document
  doc_mutated?: Bool
  state: JsState
  form_values: Map(Text, Text)
  checked_boxes: List(Int)
  default_prevented?: Bool
  navigate_to: Option(Text)
  error: Option(Text)
end

fn num_zero() : Float
  0.0
end

fn num_nan() : Float
  z = num_zero()
  z / z
end

fn num_inf() : Float
  1.0 / num_zero()
end

fn empty_val_map() : Map(Text, JsVal)
  {}
end

fn empty_fn_map() : Map(Text, JsFuncDef)
  {}
end

fn empty_env_map() : Map(Text, Map(Text, JsVal))
  {}
end

fn empty_text_map() : Map(Text, Text)
  {}
end

fn empty_ast_map() : Map(Text, List(Stmt))
  {}
end

## Creates an initialized empty `JsState`.
fn empty_state() : JsState
  JsState(
    globals: empty_val_map(),
    functions: empty_fn_map(),
    envs: empty_env_map(),
    next_fn_id: 1,
    next_env_id: 1,
    listeners: [],
    console_logs: [],
    errors: [],
    storage: empty_text_map()
  )
end

## Standard execution limits for CLI, session navigation, and Arvo tests.
fn default_config() : JsConfig
  JsConfig(max_steps: 12000, max_depth: 32, max_script_bytes: 16384, max_total_script_bytes: 32768)
end

## Tighter execution limits for interactive viewer routes inside `mo serve`.
fn viewer_config() : JsConfig
  JsConfig(max_steps: 6000, max_depth: 28, max_script_bytes: 12288, max_total_script_bytes: 24576)
end

## Fast check for inline script tags or inline `on*` attributes before invoking the runtime.
fn has_page_scripts?(html: Text) : Bool
  html.contains?("<script") or
    html.contains?("<SCRIPT") or
    html.contains?("onclick") or
    html.contains?("oninput") or
    html.contains?("onchange") or
    html.contains?("onsubmit")
end

## Converts a `JsVal` into a JavaScript-style string representation.
fn val_to_text(v: JsVal) : Text
  case v
    JsUndefined: "undefined"
    JsNull: "null"
    JsBool(val: b): if b: "true" else: "false"
    JsNum(val: x):
      if x.nan?
        "NaN"
      else if x.infinite?
        if x < 0.0: "-Infinity" else: "Infinity"
      else if x == 0.0
        "0"
      else if x.floor == x
        case x.to_decimal
          Some(dec):
            case dec.to_int
              Some(i): "#{i}"
              None: "#{x}"
            end
          None: "#{x}"
        end
      else
        "#{x}"
      end
    JsStr(val: s): s
    JsArray(items: items): items.map(val_to_text).join(",")
    JsObject(fields: fields):
      case fields.get("__mb")
        Some(JsStr(val: kind)): "[object #{kind}]"
        Some(_) | None: "[object Object]"
      end
    JsDomNode(node_id: nid): "[DOMNode ##{nid}]"
    JsFuncRef(name: name): "function #{name}()"
  end
end

## Converts a `JsVal` into a `Json` value for `JSON.stringify` and external APIs.
fn val_to_json(v: JsVal) : Json
  case v
    JsUndefined | JsNull | JsFuncRef(name: _): Json.Null
    JsBool(val: b): Json.Boolean(b)
    JsNum(val: x): Json.float(x) or Json.Null
    JsStr(val: s): Json.String(s)
    JsArray(items: items): Json.Array(items.map(val_to_json))
    JsDomNode(node_id: nid): Json.Object({"node_id": Json.int(nid)})
    JsObject(fields: fields):
      var m = {}
      for (k, fv) in fields
        continue if k == "__mb" or k == "__nid"
        continue if fv is JsUndefined or fv is JsFuncRef(name: _)
        m = m.set(k, val_to_json(fv))
      end
      Json.Object(m)
  end
end

fn json_to_val(j: Json) : JsVal
  case j
    Json.Null: JsNull
    Json.Boolean(b): JsBool(val: b)
    Json.Number(num): JsNum(val: num.to_float or 0.0)
    Json.String(s): JsStr(val: s)
    Json.Array(items): JsArray(items: items.map(json_to_val))
    Json.Object(m):
      var out = empty_val_map()
      for (k, v) in m
        out = out.set(k, json_to_val(v))
      end
      JsObject(fields: out)
  end
end

fn truthy?(v: JsVal) : Bool
  case v
    JsUndefined | JsNull: false
    JsBool(val: b): b
    JsNum(val: x): not x.nan? and x != 0.0
    JsStr(val: s): not s.empty?
    JsArray(items: _) | JsObject(fields: _) | JsDomNode(node_id: _) | JsFuncRef(name: _): true
  end
end

fn to_num(v: JsVal) : Float
  case v
    JsUndefined: num_nan()
    JsNull: 0.0
    JsBool(val: b): if b: 1.0 else: 0.0
    JsNum(val: x): x
    JsStr(val: s):
      t = s.trim
      if t.empty?
        0.0
      else
        t.to_float or num_nan()
      end
    JsArray(items: items):
      if items.empty?
        0.0
      else if items.size == 1
        to_num(items.first or JsUndefined)
      else
        num_nan()
      end
    JsObject(fields: _) | JsDomNode(node_id: _) | JsFuncRef(name: _): num_nan()
  end
end

fn to_int_js(v: JsVal) : Int
  x = to_num(v)
  return 0 if x.nan? or x.infinite?
  tr = if x >= 0.0: x.floor else: x.ceil
  case tr.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

fn strict_eq?(a: JsVal, b: JsVal) : Bool
  case (a, b)
    (JsUndefined, JsUndefined): true
    (JsNull, JsNull): true
    (JsBool(val: x), JsBool(val: y)): x == y
    (JsNum(val: x), JsNum(val: y)): not x.nan? and not y.nan? and x == y
    (JsStr(val: x), JsStr(val: y)): x == y
    (JsDomNode(node_id: x), JsDomNode(node_id: y)): x == y
    (JsFuncRef(name: x), JsFuncRef(name: y)): x == y
    (_, _): false
  end
end

fn loose_eq?(a: JsVal, b: JsVal) : Bool
  case (a, b)
    (JsUndefined, JsNull) | (JsNull, JsUndefined): true
    (JsNum(val: _), JsStr(val: _)) | (JsStr(val: _), JsNum(val: _)): strict_eq?(
      JsNum(val: to_num(a)),
      JsNum(val: to_num(b))
    )
    (JsBool(val: _), _) | (_, JsBool(val: _)): strict_eq?(
      JsNum(val: to_num(a)),
      JsNum(val: to_num(b))
    )
    (_, _): strict_eq?(a, b)
  end
end

fn clamp_index(idx: Int, len: Int) : Int
  i = if idx < 0: len + idx else: idx
  if i < 0: 0 else if i > len: len else: i
end

fn camel_to_kebab(s: Text) : Text
  var parts = []
  var start = 0
  bs = s.bytes
  var i = 0
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    if b >= 65 and b <= 90
      if i > start
        parts = parts.append(bs.slice(start, i).decode_utf8 or "")
      end
      ch_lo = case (b + 32).to_byte
        Some(by): Bytes.from_list([by]).decode_utf8 or ""
        None: ""
      end
      parts = parts.append("-#{ch_lo}")
      start = i + 1
    end
    i += 1
  end
  if start < bs.size
    parts = parts.append(bs.slice(start, bs.size).decode_utf8 or "")
  end
  parts.join("")
end

fn kebab_to_camel(s: Text) : Text
  segs = s.split("-")
  return s if segs.size <= 1
  var out = [segs.first or ""]
  for seg in segs.drop(1)
    bs = seg.bytes
    if not bs.empty?
      b0 = (bs.get(0) or 0).to_int
      up = if b0 >= 97 and b0 <= 122: b0 - 32 else: b0
      head = case up.to_byte
        Some(by): Bytes.from_list([by]).decode_utf8 or ""
        None: ""
      end
      tail = bs.slice(1, bs.size).decode_utf8 or ""
      out = out.append(head).append(tail)
    end
  end
  out.join("")
end

fn parse_int_js(raw: Text, radix_opt: Option(Int)) : Float
  t = raw.trim
  return num_nan() if t.empty?
  bs = t.bytes
  var i = 0
  var sign = 1.0
  b0 = (bs.get(0) or 0).to_int
  if b0 == 45
    sign = -1.0
    i = 1
  else if b0 == 43
    i = 1
  end
  var radix = radix_opt or 0
  if radix == 0
    if i + 1 < bs.size and (bs.get(i) or 0).to_int == 48
      b1 = (bs.get(i + 1) or 0).to_int
      if b1 == 120 or b1 == 88
        radix = 16
        i += 2
      else
        radix = 10
      end
    else
      radix = 10
    end
  else if radix == 16 and i + 1 < bs.size and (bs.get(i) or 0).to_int == 48
    b1 = (bs.get(i + 1) or 0).to_int
    if b1 == 120 or b1 == 88
      i += 2
    end
  end
  return num_nan() if radix < 2 or radix > 36
  var acc = 0.0
  var any? = false
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    d = if b >= 48 and b <= 57
      b - 48
    else if b >= 65 and b <= 90
      b - 55
    else if b >= 97 and b <= 122
      b - 87
    else
      -1
    end
    break if d < 0 or d >= radix
    any? = true
    acc = acc * radix.to_float + d.to_float
    i += 1
  end
  if any?: sign * acc else: num_nan()
end

fn parse_float_js(raw: Text) : Float
  t = raw.trim
  return num_nan() if t.empty?
  if t.to_float is Some(f)
    return f
  end
  bs = t.bytes
  var i = 0
  if (bs.get(0) or 0).to_int == 45 or (bs.get(0) or 0).to_int == 43
    i = 1
  end
  var seen_dot? = false
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    if b >= 48 and b <= 57
      i += 1
    else if b == 46 and not seen_dot?
      seen_dot? = true
      i += 1
    else
      break
    end
  end
  sub = bs.slice(0, i).decode_utf8 or ""
  sub.to_float or num_nan()
end

# ---------------------------------------------------------------------------
# Lexer
# ---------------------------------------------------------------------------
enum TokKind
  TkEof
  TkNum(Float)
  TkStr(Text)
  TkTpl(List((Bool, Text)))
  TkIdent(Text)
  TkKw(Text)
  TkOp(Text)
  TkPunct(Text)
end

struct Tok
  kind: TokKind
  start: Int
  end_pos: Int
  line: Int
end

fn lex_ws?(b: Int) : Bool
  b == 32 or b == 9 or b == 13 or b == 12
end

fn lex_ident_start?(b: Int) : Bool
  (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95 or b == 36
end

fn lex_digit?(b: Int) : Bool
  b >= 48 and b <= 57
end

fn lex_ident_cont?(b: Int) : Bool
  lex_ident_start?(b) or lex_digit?(b)
end

fn lex_hex_val(b: Int) : Int
  if b >= 48 and b <= 57
    b - 48
  else if b >= 65 and b <= 70
    b - 55
  else if b >= 97 and b <= 102
    b - 87
  else
    -1
  end
end

fn js_kw_set() : Set(Text)
  [
    "let",
    "const",
    "var",
    "function",
    "return",
    "if",
    "else",
    "while",
    "for",
    "of",
    "break",
    "continue",
    "true",
    "false",
    "null",
    "undefined",
    "typeof",
    "try",
    "catch",
    "finally",
    "throw",
    "new",
    "this"
  ]
    .to_set
end

fn slice_u8(bs: Bytes, from: Int, to: Int) : Text
  return "" if to <= from
  bs.slice(from, to).decode_utf8 or ""
end

fn scan_string_lit(bs: Bytes, n: Int, start_i: Int, quote: Int, line0: Int) : (Text, Int, Int)
  var i = start_i + 1
  var line = line0
  var parts = []
  var chunk_start = i
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == quote
      parts = parts.append(slice_u8(bs, chunk_start, i))
      return (parts.join(""), i + 1, line)
    else if b == 92 and i + 1 < n
      parts = parts.append(slice_u8(bs, chunk_start, i))
      esc = (bs.get(i + 1) or 0).to_int
      repl = case esc
        110: "\n"
        116: "\t"
        114: "\r"
        92: "\\"
        34: "\""
        39: "'"
        96: "`"
        47: "/"
        _: slice_u8(bs, i + 1, i + 2)
      end
      if esc == 120 and i + 3 < n
        d1 = lex_hex_val((bs.get(i + 2) or 0).to_int)
        d2 = lex_hex_val((bs.get(i + 3) or 0).to_int)
        if d1 >= 0 and d2 >= 0
          cp = d1 * 16 + d2
          ch = cp.to_char.map(fn(c) c.to_text end) or ""
          parts = parts.append(ch)
          i += 4
          chunk_start = i
          continue
        end
      end
      parts = parts.append(repl)
      i += 2
      chunk_start = i
    else
      if b == 10
        line += 1
      end
      i += 1
    end
  end
  parts = parts.append(slice_u8(bs, chunk_start, n))
  (parts.join(""), n, line)
end

fn scan_template_lit(bs: Bytes, n: Int, start_i: Int, line0: Int) : (List((Bool, Text)), Int, Int)
  var i = start_i + 1
  var line = line0
  var parts = []
  var seg_chars = []
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 96
      parts = parts.append((false, seg_chars.join("")))
      return (parts, i + 1, line)
    else if b == 92 and i + 1 < n
      esc = (bs.get(i + 1) or 0).to_int
      repl = case esc
        110: "\n"
        116: "\t"
        114: "\r"
        92: "\\"
        96: "`"
        36: "$"
        _: slice_u8(bs, i + 1, i + 2)
      end
      seg_chars = seg_chars.append(repl)
      i += 2
    else if b == 36 and i + 1 < n and (bs.get(i + 1) or 0).to_int == 123
      if not seg_chars.empty?
        parts = parts.append((false, seg_chars.join("")))
        seg_chars = []
      end
      i += 2
      expr_start = i
      var depth = 1
      var q = 0
      while i < n and depth > 0
        c = (bs.get(i) or 0).to_int
        if q != 0
          if c == 92 and i + 1 < n
            i += 2
            continue
          end
          if c == q
            q = 0
          end
          i += 1
        else if c == 34 or c == 39 or c == 96
          q = c
          i += 1
        else if c == 123
          depth += 1
          i += 1
        else if c == 125
          depth -= 1
          if depth == 0
            break
          end
          i += 1
        else
          if c == 10
            line += 1
          end
          i += 1
        end
      end
      expr_src = slice_u8(bs, expr_start, i)
      parts = parts.append((true, expr_src))
      if i < n and (bs.get(i) or 0).to_int == 125
        i += 1
      end
    else
      if b == 10
        line += 1
      end
      seg_chars = seg_chars.append(slice_u8(bs, i, i + 1))
      i += 1
    end
  end
  if not seg_chars.empty?
    parts = parts.append((false, seg_chars.join("")))
  end
  (parts, n, line)
end

fn scan_number_lit(bs: Bytes, n: Int, start_i: Int) : (Float, Int)
  var i = start_i
  if i + 1 < n and (bs.get(i) or 0).to_int == 48
    b1 = (bs.get(i + 1) or 0).to_int
    if b1 == 120 or b1 == 88
      i += 2
      var acc = 0.0
      while i < n
        d = lex_hex_val((bs.get(i) or 0).to_int)
        break if d < 0
        acc = acc * 16.0 + d.to_float
        i += 1
      end
      return (acc, i)
    end
  end
  var seen_dot? = false
  while i < n
    b = (bs.get(i) or 0).to_int
    if lex_digit?(b)
      i += 1
    else if b == 46 and not seen_dot? and i + 1 < n and lex_digit?((bs.get(i + 1) or 0).to_int)
      seen_dot? = true
      i += 1
    else
      break
    end
  end
  if i < n and ((bs.get(i) or 0).to_int == 101 or (bs.get(i) or 0).to_int == 69)
    var j = i + 1
    if j < n and ((bs.get(j) or 0).to_int == 43 or (bs.get(j) or 0).to_int == 45)
      j += 1
    end
    if j < n and lex_digit?((bs.get(j) or 0).to_int)
      i = j
      while i < n and lex_digit?((bs.get(i) or 0).to_int)
        i += 1
      end
    end
  end
  raw = slice_u8(bs, start_i, i)
  norm = if raw.starts_with?("."): "0#{raw}" else: raw
  (norm.to_float or 0.0, i)
end

fn match_op3(bs: Bytes, n: Int, i: Int) : Option(Text)
  return None if i + 3 > n
  s = slice_u8(bs, i, i + 3)
  if s == "===" or s == "!==": Some(s) else: None
end

fn match_op2(bs: Bytes, n: Int, i: Int) : Option(Text)
  return None if i + 2 > n
  s = slice_u8(bs, i, i + 2)
  if s == "==" or
    s == "!=" or
    s == "<=" or
    s == ">=" or
    s == "&&" or
    s == "||" or
    s == "??" or
    s == "=>" or
    s == "++" or
    s == "--" or
    s == "+=" or
    s == "-=" or
    s == "*=" or
    s == "/=" or
    s == "?."
    Some(s)
  else
    None
  end
end

fn lex_js(src: Text) : List(Tok)
  bs = src.bytes
  n = bs.size
  kws = js_kw_set()
  var out = []
  var i = 0
  var line = 1
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 10
      line += 1
      i += 1
    else if lex_ws?(b)
      i += 1
    else if b == 47 and i + 1 < n and (bs.get(i + 1) or 0).to_int == 47
      i += 2
      while i < n and (bs.get(i) or 0).to_int != 10
        i += 1
      end
    else if b == 47 and i + 1 < n and (bs.get(i + 1) or 0).to_int == 42
      i += 2
      while i + 1 < n
        if (bs.get(i) or 0).to_int == 42 and (bs.get(i + 1) or 0).to_int == 47
          i += 2
          break
        end
        if (bs.get(i) or 0).to_int == 10
          line += 1
        end
        i += 1
      end
      if i + 1 == n
        i = n
      end
    else if b == 34 or b == 39
      (sval, ni, nline) = scan_string_lit(bs, n, i, b, line)
      out = out.append(Tok(kind: TkStr(sval), start: i, end_pos: ni, line: line))
      i = ni
      line = nline
    else if b == 96
      (parts, ni, nline) = scan_template_lit(bs, n, i, line)
      out = out.append(Tok(kind: TkTpl(parts), start: i, end_pos: ni, line: line))
      i = ni
      line = nline
    else if lex_digit?(b) or (b == 46 and i + 1 < n and lex_digit?((bs.get(i + 1) or 0).to_int))
      (num, ni) = scan_number_lit(bs, n, i)
      out = out.append(Tok(kind: TkNum(num), start: i, end_pos: ni, line: line))
      i = ni
    else if lex_ident_start?(b)
      start = i
      i += 1
      while i < n and lex_ident_cont?((bs.get(i) or 0).to_int)
        i += 1
      end
      word = slice_u8(bs, start, i)
      kind = if kws.has?(word): TkKw(word) else: TkIdent(word)
      out = out.append(Tok(kind: kind, start: start, end_pos: i, line: line))
    else if match_op3(bs, n, i) is Some(op3)
      out = out.append(Tok(kind: TkOp(op3), start: i, end_pos: i + 3, line: line))
      i += 3
    else if match_op2(bs, n, i) is Some(op2)
      out = out.append(Tok(kind: TkOp(op2), start: i, end_pos: i + 2, line: line))
      i += 2
    else
      ch = slice_u8(bs, i, i + 1)
      kind = if b == 40 or
        b == 41 or
        b == 123 or
        b == 125 or
        b == 91 or
        b == 93 or
        b == 44 or
        b == 59 or
        b == 58 or
        b == 46
        TkPunct(ch)
      else
        TkOp(ch)
      end
      out = out.append(Tok(kind: kind, start: i, end_pos: i + 1, line: line))
      i += 1
    end
  end
  out.append(Tok(kind: TkEof, start: n, end_pos: n, line: line))
end

# ---------------------------------------------------------------------------
# AST & Parser
# ---------------------------------------------------------------------------
enum Expr
  ExpLit(JsVal)
  ExpTpl(List((Bool, Expr, Text)))
  ExpIdent(Text)
  ExpThis
  ExpArray(List(Expr))
  ExpObject(List((Text, Expr)))
  ExpFunc(params: List(Text), body_src: Text, expr?: Bool)
  ExpMember(obj: Expr, prop: Text, optional?: Bool)
  ExpIndex(obj: Expr, index: Expr)
  ExpCall(callee: Expr, args: List(Expr))
  ExpUnary(op: Text, operand: Expr)
  ExpUpdate(op: Text, prefix?: Bool, target: Expr)
  ExpBinary(op: Text, left: Expr, right: Expr)
  ExpTernary(cond: Expr, then_e: Expr, else_e: Expr)
  ExpAssign(op: Text, target: Expr, rhs: Expr)
end

enum Stmt
  StBlock(List(Stmt))
  StVar(kind: Text, decls: List((Text, Option(Expr))))
  StFuncDecl(name: Text, params: List(Text), body_src: Text)
  StIf(cond: Expr, then_s: Stmt, else_s: Option(Stmt))
  StWhile(cond: Expr, body: Stmt)
  StFor(init: Option(Stmt), cond: Option(Expr), step: Option(Expr), body: Stmt)
  StForOf(kind: Text, name: Text, iter: Expr, body: Stmt)
  StReturn(Option(Expr))
  StBreak
  StContinue
  StTry(try_body: List(Stmt), err_name: Option(Text), catch_body: List(Stmt), fin_body: List(Stmt))
  StThrow(Expr)
  StExpr(Expr)
end

struct Parser
  toks: List(Tok)
  pos: Int
  src_bs: Bytes
  depth: Int
end

fn make_parser(src: Text) : Parser
  Parser(toks: lex_js(src), pos: 0, src_bs: src.bytes, depth: 0)
end

fn peek_tok(p: Parser, offset: Int) : Tok
  idx = p.pos + offset
  p.toks.get(idx) or (p.toks.last or Tok(kind: TkEof, start: 0, end_pos: 0, line: 1))
end

fn prev_end(p: Parser) : Int
  if p.pos > 0
    (p.toks.get(p.pos - 1) or Tok(kind: TkEof, start: 0, end_pos: 0, line: 1)).end_pos
  else
    0
  end
end

fn adv_p(p: Parser) : Parser
  var q = p
  if q.pos < q.toks.size - 1
    q.pos += 1
  end
  q
end

fn bump_depth(p: Parser) : Result(Parser, Text)
  return Error("parser nesting limit exceeded") if p.depth >= 48
  var q = p
  q.depth += 1
  Ok(q)
end

fn drop_depth(p: Parser) : Parser
  var q = p
  if q.depth > 0
    q.depth = q.depth - 1
  end
  q
end

fn is_punct?(t: Tok, ch: Text) : Bool
  case t.kind
    TkPunct(c): c == ch
    TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkOp(_): false
  end
end

fn is_op?(t: Tok, op: Text) : Bool
  case t.kind
    TkOp(s): s == op
    TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): false
  end
end

fn is_kw?(t: Tok, kw: Text) : Bool
  case t.kind
    TkKw(s): s == kw
    TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkOp(_) | TkPunct(_): false
  end
end

fn expect_punct(p: Parser, ch: Text) : Result(Parser, Text)
  t = peek_tok(p, 0)
  if is_punct?(t, ch)
    Ok(adv_p(p))
  else
    Error("expected '#{ch}' at line #{t.line}")
  end
end

fn consume_semi(p: Parser) : Parser
  if is_punct?(peek_tok(p, 0), ";")
    adv_p(p)
  else
    p
  end
end

fn find_matching_brace(p: Parser) : Result((Int, Int, Parser), Text)
  p1 = try expect_punct(p, "{")
  body_start = prev_end(p1)
  var q = p1
  var bdepth = 1
  while true
    t = peek_tok(q, 0)
    case t.kind
      TkEof: return Error("unterminated '{' block")
      TkPunct("{"):
        bdepth += 1
        q = adv_p(q)
      TkPunct("}"):
        bdepth -= 1
        if bdepth == 0
          body_end = t.start
          return Ok((body_start, body_end, adv_p(q)))
        end
        q = adv_p(q)
      TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkOp(_) | TkPunct(_): q = adv_p(q)
    end
  end
  Error("unterminated '{' block")
end

fn parse_param_list(p: Parser) : Result((List(Text), Parser), Text)
  var q = try expect_punct(p, "(")
  var params = []
  while not is_punct?(peek_tok(q, 0), ")")
    t = peek_tok(q, 0)
    case t.kind
      TkIdent(name):
        params = params.append(name)
        q = adv_p(q)
        if is_punct?(peek_tok(q, 0), ",")
          q = adv_p(q)
        else
          break
        end
      TkEof: return Error("unterminated parameter list")
      TkNum(_) | TkStr(_) | TkTpl(_) | TkKw(_) | TkOp(_) | TkPunct(_): return Error(
        "expected parameter name at line #{t.line}"
      )
    end
  end
  q2 = try expect_punct(q, ")")
  Ok((params, q2))
end

fn try_arrow_params_end(p: Parser) : Option((List(Text), Parser))
  return None if not is_punct?(peek_tok(p, 0), "(")
  var q = adv_p(p)
  var params = []
  while not is_punct?(peek_tok(q, 0), ")")
    case peek_tok(q, 0).kind
      TkIdent(name):
        params = params.append(name)
        q = adv_p(q)
        if is_punct?(peek_tok(q, 0), ",")
          q = adv_p(q)
        else
          break if not is_punct?(peek_tok(q, 0), ")")
        end
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkKw(_) | TkOp(_) | TkPunct(_): return None
    end
  end
  return None if not is_punct?(peek_tok(q, 0), ")")
  q2 = adv_p(q)
  if is_op?(peek_tok(q2, 0), "=>")
    Some((params, adv_p(q2)))
  else
    None
  end
end

fn parse_arrow_body(p: Parser) : Result((Text, Bool, Parser), Text)
  if is_punct?(peek_tok(p, 0), "{")
    (bs, be, p2) = try find_matching_brace(p)
    Ok((slice_u8(p.src_bs, bs, be), false, p2))
  else
    start_b = peek_tok(p, 0).start
    (_, p2) = try parse_assign(p)
    end_b = prev_end(p2)
    Ok((slice_u8(p.src_bs, start_b, end_b), true, p2))
  end
end

fn parse_primary(p0: Parser) : Result((Expr, Parser), Text)
  p = try bump_depth(p0)
  t = peek_tok(p, 0)
  res = case t.kind
    TkNum(n): Ok((ExpLit(JsNum(val: n)), adv_p(p)))
    TkStr(s): Ok((ExpLit(JsStr(val: s)), adv_p(p)))
    TkTpl(parts):
      var segs = []
      for (is_expr?, chunk) in parts
        if not is_expr?
          segs = segs.append((false, ExpLit(JsStr(val: chunk)), ""))
        else
          sub_p = make_parser(chunk)
          (sub_e, _) = try parse_assign(sub_p)
          segs = segs.append((true, sub_e, chunk))
        end
      end
      Ok((ExpTpl(segs), adv_p(p)))
    TkKw("true"): Ok((ExpLit(JsBool(val: true)), adv_p(p)))
    TkKw("false"): Ok((ExpLit(JsBool(val: false)), adv_p(p)))
    TkKw("null"): Ok((ExpLit(JsNull), adv_p(p)))
    TkKw("undefined"): Ok((ExpLit(JsUndefined), adv_p(p)))
    TkKw("this"): Ok((ExpThis, adv_p(p)))
    TkKw("function"):
      var q = adv_p(p)
      case peek_tok(q, 0).kind
        TkIdent(_): q = adv_p(q)
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkKw(_) | TkOp(_) | TkPunct(_): Unit
      end
      (params, q2) = try parse_param_list(q)
      (bs, be, q3) = try find_matching_brace(q2)
      Ok((ExpFunc(params: params, body_src: slice_u8(p.src_bs, bs, be), expr?: false), q3))
    TkIdent(name):
      p1 = adv_p(p)
      if is_op?(peek_tok(p1, 0), "=>")
        (bsrc, is_ex, p2) = try parse_arrow_body(adv_p(p1))
        Ok((ExpFunc(params: [name], body_src: bsrc, expr?: is_ex), p2))
      else
        Ok((ExpIdent(name), p1))
      end
    TkPunct("["):
      var q = adv_p(p)
      var items = []
      while not is_punct?(peek_tok(q, 0), "]")
        return Error("unterminated '['") if peek_tok(q, 0).kind is TkEof
        (it, q1) = try parse_assign(q)
        items = items.append(it)
        q = q1
        if is_punct?(peek_tok(q, 0), ",")
          q = adv_p(q)
        else
          break
        end
      end
      q2 = try expect_punct(q, "]")
      Ok((ExpArray(items), q2))
    TkPunct("{"):
      var q = adv_p(p)
      var entries = []
      while not is_punct?(peek_tok(q, 0), "}")
        tk = peek_tok(q, 0)
        return Error("unterminated '{'") if tk.kind is TkEof
        key = case tk.kind
          TkIdent(k): k
          TkStr(k): k
          TkNum(n): val_to_text(JsNum(val: n))
          TkKw(k): k
          TkEof | TkTpl(_) | TkOp(_) | TkPunct(_): return Error(
            "expected object key at line #{tk.line}"
          )
        end
        q = adv_p(q)
        if is_punct?(peek_tok(q, 0), "(")
          (params, q2) = try parse_param_list(q)
          (bs, be, q3) = try find_matching_brace(q2)
          entries = entries.append((
            key,
            ExpFunc(params: params, body_src: slice_u8(p.src_bs, bs, be), expr?: false)
          ))
          q = q3
        else if is_punct?(peek_tok(q, 0), ":")
          (val_e, q2) = try parse_assign(adv_p(q))
          entries = entries.append((key, val_e))
          q = q2
        else
          entries = entries.append((key, ExpIdent(key)))
        end
        if is_punct?(peek_tok(q, 0), ",")
          q = adv_p(q)
        else
          break
        end
      end
      q2 = try expect_punct(q, "}")
      Ok((ExpObject(entries), q2))
    TkPunct("("):
      case try_arrow_params_end(p)
        Some((params, q2)):
          (bsrc, is_ex, q3) = try parse_arrow_body(q2)
          Ok((ExpFunc(params: params, body_src: bsrc, expr?: is_ex), q3))
        None:
          (inner, q1) = try parse_assign(adv_p(p))
          q2 = try expect_punct(q1, ")")
          Ok((inner, q2))
      end
    TkEof | TkKw(_) | TkOp(_) | TkPunct(_): Error("unexpected token at line #{t.line}")
  end
  case res
    Ok((e, q)): Ok((e, drop_depth(q)))
    Error(m): Error(m)
  end
end

fn parse_call_args(p: Parser) : Result((List(Expr), Parser), Text)
  var q = try expect_punct(p, "(")
  var args = []
  while not is_punct?(peek_tok(q, 0), ")")
    return Error("unterminated argument list") if peek_tok(q, 0).kind is TkEof
    (arg, q1) = try parse_assign(q)
    args = args.append(arg)
    q = q1
    if is_punct?(peek_tok(q, 0), ",")
      q = adv_p(q)
    else
      break
    end
  end
  q2 = try expect_punct(q, ")")
  Ok((args, q2))
end

fn parse_postfix(p: Parser) : Result((Expr, Parser), Text)
  (cur_e0, q0) = try parse_primary(p)
  var cur_e = cur_e0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_punct?(t, ".") or is_op?(t, "?.")
      opt? = is_op?(t, "?.")
      q1 = adv_p(q)
      pt = peek_tok(q1, 0)
      pname = case pt.kind
        TkIdent(s): s
        TkKw(s): s
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkOp(_) | TkPunct(_): return Error(
          "expected property name at line #{pt.line}"
        )
      end
      cur_e = ExpMember(obj: cur_e, prop: pname, optional?: opt?)
      q = adv_p(q1)
    else if is_punct?(t, "[")
      (idx_e, q1) = try parse_assign(adv_p(q))
      q2 = try expect_punct(q1, "]")
      cur_e = ExpIndex(obj: cur_e, index: idx_e)
      q = q2
    else if is_punct?(t, "(")
      (args, q1) = try parse_call_args(q)
      cur_e = ExpCall(callee: cur_e, args: args)
      q = q1
    else if is_op?(t, "++") or is_op?(t, "--")
      op_s = if is_op?(t, "++"): "++" else: "--"
      cur_e = ExpUpdate(op: op_s, prefix?: false, target: cur_e)
      q = adv_p(q)
      break
    else
      break
    end
  end
  Ok((cur_e, q))
end

fn parse_unary(p: Parser) : Result((Expr, Parser), Text)
  t = peek_tok(p, 0)
  if is_op?(t, "!") or is_op?(t, "-") or is_op?(t, "+")
    op_s = case t.kind
      TkOp(s): s
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): "!"
    end
    (sub, q) = try parse_unary(adv_p(p))
    return Ok((ExpUnary(op: op_s, operand: sub), q))
  else if is_kw?(t, "typeof")
    (sub, q) = try parse_unary(adv_p(p))
    return Ok((ExpUnary(op: "typeof", operand: sub), q))
  else if is_kw?(t, "new")
    return parse_postfix(adv_p(p))
  else if is_op?(t, "++") or is_op?(t, "--")
    op_s = if is_op?(t, "++"): "++" else: "--"
    (sub, q) = try parse_unary(adv_p(p))
    return Ok((ExpUpdate(op: op_s, prefix?: true, target: sub), q))
  end
  parse_postfix(p)
end

fn parse_mul(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_unary(p)
  var lhs = lhs0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_op?(t, "*") or is_op?(t, "/") or is_op?(t, "%")
      op = case t.kind
        TkOp(s): s
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): "*"
      end
      (rhs, q1) = try parse_unary(adv_p(q))
      lhs = ExpBinary(op: op, left: lhs, right: rhs)
      q = q1
    else
      break
    end
  end
  Ok((lhs, q))
end

fn parse_add(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_mul(p)
  var lhs = lhs0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_op?(t, "+") or is_op?(t, "-")
      op = if is_op?(t, "+"): "+" else: "-"
      (rhs, q1) = try parse_mul(adv_p(q))
      lhs = ExpBinary(op: op, left: lhs, right: rhs)
      q = q1
    else
      break
    end
  end
  Ok((lhs, q))
end

fn parse_rel(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_add(p)
  var lhs = lhs0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_op?(t, "<") or is_op?(t, "<=") or is_op?(t, ">") or is_op?(t, ">=")
      op = case t.kind
        TkOp(s): s
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): "<"
      end
      (rhs, q1) = try parse_add(adv_p(q))
      lhs = ExpBinary(op: op, left: lhs, right: rhs)
      q = q1
    else
      break
    end
  end
  Ok((lhs, q))
end

fn parse_eq(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_rel(p)
  var lhs = lhs0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_op?(t, "===") or is_op?(t, "!==") or is_op?(t, "==") or is_op?(t, "!=")
      op = case t.kind
        TkOp(s): s
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): "==="
      end
      (rhs, q1) = try parse_rel(adv_p(q))
      lhs = ExpBinary(op: op, left: lhs, right: rhs)
      q = q1
    else
      break
    end
  end
  Ok((lhs, q))
end

fn parse_and(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_eq(p)
  var lhs = lhs0
  var q = q0
  while is_op?(peek_tok(q, 0), "&&")
    (rhs, q1) = try parse_eq(adv_p(q))
    lhs = ExpBinary(op: "&&", left: lhs, right: rhs)
    q = q1
  end
  Ok((lhs, q))
end

fn parse_or(p: Parser) : Result((Expr, Parser), Text)
  (lhs0, q0) = try parse_and(p)
  var lhs = lhs0
  var q = q0
  while true
    t = peek_tok(q, 0)
    if is_op?(t, "||") or is_op?(t, "??")
      op = if is_op?(t, "||"): "||" else: "??"
      (rhs, q1) = try parse_and(adv_p(q))
      lhs = ExpBinary(op: op, left: lhs, right: rhs)
      q = q1
    else
      break
    end
  end
  Ok((lhs, q))
end

fn parse_ternary(p: Parser) : Result((Expr, Parser), Text)
  (cond, q0) = try parse_or(p)
  if not is_op?(peek_tok(q0, 0), "?")
    return Ok((cond, q0))
  end
  (then_e, q1) = try parse_assign(adv_p(q0))
  q2 = try expect_punct(q1, ":")
  (else_e, q3) = try parse_assign(q2)
  Ok((ExpTernary(cond: cond, then_e: then_e, else_e: else_e), q3))
end

fn parse_assign(p: Parser) : Result((Expr, Parser), Text)
  (lhs, q0) = try parse_ternary(p)
  t = peek_tok(q0, 0)
  if is_op?(t, "=") or is_op?(t, "+=") or is_op?(t, "-=") or is_op?(t, "*=") or is_op?(t, "/=")
    op = case t.kind
      TkOp(s): s
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkPunct(_): "="
    end
    (rhs, q1) = try parse_assign(adv_p(q0))
    Ok((ExpAssign(op: op, target: lhs, rhs: rhs), q1))
  else
    Ok((lhs, q0))
  end
end

fn parse_var_stmt(p: Parser, kind: Text, consume_sc?: Bool) : Result((Stmt, Parser), Text)
  var q = adv_p(p)
  var decls = []
  while true
    tk = peek_tok(q, 0)
    name = case tk.kind
      TkIdent(s): s
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkKw(_) | TkOp(_) | TkPunct(_): return Error(
        "expected identifier after '#{kind}' at line #{tk.line}"
      )
    end
    q = adv_p(q)
    init_e = if is_op?(peek_tok(q, 0), "=")
      (e1, q1) = try parse_assign(adv_p(q))
      q = q1
      Some(e1)
    else
      None
    end
    decls = decls.append((name, init_e))
    if is_punct?(peek_tok(q, 0), ",")
      q = adv_p(q)
    else
      break
    end
  end
  if consume_sc?
    q = consume_semi(q)
  end
  Ok((StVar(kind: kind, decls: decls), q))
end

fn parse_block_stmts(p: Parser) : Result((List(Stmt), Parser), Text)
  var q = try expect_punct(p, "{")
  var stmts = []
  while not is_punct?(peek_tok(q, 0), "}")
    return Error("unterminated '{'") if peek_tok(q, 0).kind is TkEof
    if is_punct?(peek_tok(q, 0), ";")
      q = adv_p(q)
      continue
    end
    (st, q1) = try parse_stmt(q)
    stmts = stmts.append(st)
    q = q1
  end
  q2 = try expect_punct(q, "}")
  Ok((stmts, q2))
end

fn parse_for_stmt(p: Parser) : Result((Stmt, Parser), Text)
  var q = try expect_punct(adv_p(p), "(")
  t0 = peek_tok(q, 0)
  if is_kw?(t0, "let") or is_kw?(t0, "const") or is_kw?(t0, "var")
    vkind = case t0.kind
      TkKw(k): k
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkOp(_) | TkPunct(_): "let"
    end
    t1 = peek_tok(q, 1)
    t2 = peek_tok(q, 2)
    if t1.kind is TkIdent(vname) and is_kw?(t2, "of")
      q_iter = adv_p(adv_p(adv_p(q)))
      (iter_e, q1) = try parse_assign(q_iter)
      q2 = try expect_punct(q1, ")")
      (body, q3) = try parse_stmt(q2)
      return Ok((StForOf(kind: vkind, name: vname, iter: iter_e, body: body), q3))
    end
  end
  init_opt = if is_punct?(peek_tok(q, 0), ";")
    q = adv_p(q)
    None
  else if is_kw?(peek_tok(q, 0), "let") or
    is_kw?(peek_tok(q, 0), "const") or
    is_kw?(peek_tok(q, 0), "var")
    vk = case peek_tok(q, 0).kind
      TkKw(k): k
      TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkOp(_) | TkPunct(_): "let"
    end
    (vs, q1) = try parse_var_stmt(q, vk, false)
    q = try expect_punct(q1, ";")
    Some(vs)
  else
    (ie, q1) = try parse_assign(q)
    q = try expect_punct(q1, ";")
    Some(StExpr(ie))
  end
  cond_opt = if is_punct?(peek_tok(q, 0), ";")
    q = adv_p(q)
    None
  else
    (ce, q1) = try parse_assign(q)
    q = try expect_punct(q1, ";")
    Some(ce)
  end
  step_opt = if is_punct?(peek_tok(q, 0), ")")
    None
  else
    (se, q1) = try parse_assign(q)
    q = q1
    Some(se)
  end
  q2 = try expect_punct(q, ")")
  (body, q3) = try parse_stmt(q2)
  Ok((StFor(init: init_opt, cond: cond_opt, step: step_opt, body: body), q3))
end

fn parse_try_stmt(p: Parser) : Result((Stmt, Parser), Text)
  (try_b, q0) = try parse_block_stmts(adv_p(p))
  var q = q0
  var err_name = None
  var catch_b = []
  var fin_b = []
  if is_kw?(peek_tok(q, 0), "catch")
    q = adv_p(q)
    if is_punct?(peek_tok(q, 0), "(")
      q = adv_p(q)
      if peek_tok(q, 0).kind is TkIdent(en)
        err_name = Some(en)
        q = adv_p(q)
      end
      q = try expect_punct(q, ")")
    end
    (cb, q1) = try parse_block_stmts(q)
    catch_b = cb
    q = q1
  end
  if is_kw?(peek_tok(q, 0), "finally")
    (fb, q1) = try parse_block_stmts(adv_p(q))
    fin_b = fb
    q = q1
  end
  Ok((StTry(try_body: try_b, err_name: err_name, catch_body: catch_b, fin_body: fin_b), q))
end

fn parse_stmt(p0: Parser) : Result((Stmt, Parser), Text)
  p = try bump_depth(p0)
  t = peek_tok(p, 0)
  res = case t.kind
    TkPunct("{"):
      (sts, q) = try parse_block_stmts(p)
      Ok((StBlock(sts), q))
    TkKw("let") | TkKw("const") | TkKw("var"):
      k = case t.kind
        TkKw(s): s
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkOp(_) | TkPunct(_): "let"
      end
      parse_var_stmt(p, k, true)
    TkKw("function"):
      q0 = adv_p(p)
      case peek_tok(q0, 0).kind
        TkIdent(fname):
          (params, q1) = try parse_param_list(adv_p(q0))
          (bs, be, q2) = try find_matching_brace(q1)
          Ok((StFuncDecl(name: fname, params: params, body_src: slice_u8(p.src_bs, bs, be)), q2))
        TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkKw(_) | TkOp(_) | TkPunct(_):
          (e, q1) = try parse_assign(p)
          Ok((StExpr(e), consume_semi(q1)))
      end
    TkKw("if"):
      q1 = try expect_punct(adv_p(p), "(")
      (cond, q2) = try parse_assign(q1)
      q3 = try expect_punct(q2, ")")
      (then_s, q4) = try parse_stmt(q3)
      if is_kw?(peek_tok(q4, 0), "else")
        (else_s, q5) = try parse_stmt(adv_p(q4))
        Ok((StIf(cond: cond, then_s: then_s, else_s: Some(else_s)), q5))
      else
        Ok((StIf(cond: cond, then_s: then_s, else_s: None), q4))
      end
    TkKw("while"):
      q1 = try expect_punct(adv_p(p), "(")
      (cond, q2) = try parse_assign(q1)
      q3 = try expect_punct(q2, ")")
      (body, q4) = try parse_stmt(q3)
      Ok((StWhile(cond: cond, body: body), q4))
    TkKw("for"): parse_for_stmt(p)
    TkKw("return"):
      q0 = adv_p(p)
      nxt = peek_tok(q0, 0)
      if is_punct?(nxt, ";") or is_punct?(nxt, "}") or nxt.kind is TkEof or nxt.line > t.line
        Ok((StReturn(None), consume_semi(q0)))
      else
        (e, q1) = try parse_assign(q0)
        Ok((StReturn(Some(e)), consume_semi(q1)))
      end
    TkKw("break"): Ok((StBreak, consume_semi(adv_p(p))))
    TkKw("continue"): Ok((StContinue, consume_semi(adv_p(p))))
    TkKw("try"): parse_try_stmt(p)
    TkKw("throw"):
      (e, q1) = try parse_assign(adv_p(p))
      Ok((StThrow(e), consume_semi(q1)))
    TkEof | TkNum(_) | TkStr(_) | TkTpl(_) | TkIdent(_) | TkKw(_) | TkOp(_) | TkPunct(_):
      (e, q1) = try parse_assign(p)
      Ok((StExpr(e), consume_semi(q1)))
  end
  case res
    Ok((s, q)): Ok((s, drop_depth(q)))
    Error(m): Error(m)
  end
end

fn parse_program(src: Text) : Result(List(Stmt), Text)
  var p = make_parser(src)
  var out = []
  while true
    t = peek_tok(p, 0)
    break if t.kind is TkEof
    if is_punct?(t, ";")
      p = adv_p(p)
      continue
    end
    (st, p2) = try parse_stmt(p)
    out = out.append(st)
    p = p2
  end
  Ok(out)
end

# ---------------------------------------------------------------------------
# Evaluator Context & Environment Management
# ---------------------------------------------------------------------------
enum ScopeSlot
  SlotGlobal
  SlotFnEnv(Text)
  SlotBlockEnv(Text)
end

struct ExecCtx
  doc: Dom.Document
  url: Text
  state: JsState
  scopes: List(ScopeSlot)
  this_val: JsVal
  form_values: Map(Text, Text)
  checked_boxes: List(Int)
  steps: Int
  max_steps: Int
  depth: Int
  max_depth: Int
  doc_mutated?: Bool
  default_prevented?: Bool
  stop_prop?: Bool
  navigate_to: Option(Text)
  fn_asts: Map(Text, List(Stmt))
end

enum Flow
  FlowNormal(JsVal)
  FlowReturn(JsVal)
  FlowBreak
  FlowContinue
  FlowThrow(JsVal)
  FlowError(Text)
end

fn make_ctx(
  doc: Dom.Document,
  url: Text,
  state: JsState,
  form_values: Map(Text, Text),
  checked_boxes: List(Int),
  cfg: JsConfig
) : ExecCtx
  ExecCtx(
    doc: doc,
    url: url,
    state: state,
    scopes: [SlotGlobal],
    this_val: JsObject(fields: {"__mb": JsStr(val: "window")}),
    form_values: form_values,
    checked_boxes: checked_boxes,
    steps: 0,
    max_steps: cfg.max_steps,
    depth: 0,
    max_depth: cfg.max_depth,
    doc_mutated?: false,
    default_prevented?: false,
    stop_prop?: false,
    navigate_to: None,
    fn_asts: empty_ast_map()
  )
end

fn mk_mb(kind: Text, nid: Int) : JsVal
  JsObject(fields: {"__mb": JsStr(val: kind), "__nid": JsNum(val: nid.to_float)})
end

fn bump_step(ctx: ExecCtx) : Result(ExecCtx, Text)
  return Error("JS step limit (#{ctx.max_steps}) exceeded") if ctx.steps >= ctx.max_steps
  var c = ctx
  c.steps += 1
  Ok(c)
end

fn alloc_env(ctx: ExecCtx, fn_scope?: Bool) : (ExecCtx, Text)
  eid = "e#{ctx.state.next_env_id}"
  var st = ctx.state
  st.next_env_id += 1
  st.envs = st.envs.set(eid, empty_val_map())
  slot = if fn_scope?: SlotFnEnv(eid) else: SlotBlockEnv(eid)
  var c = ctx
  c.state = st
  c.scopes = c.scopes.append(slot)
  (c, eid)
end

fn active_env_chain(scopes: List(ScopeSlot)) : List(Text)
  var out = []
  for sl in scopes
    case sl
      SlotFnEnv(eid) | SlotBlockEnv(eid): out = out.append(eid)
      SlotGlobal: Unit
    end
  end
  out
end

fn register_func(ctx: ExecCtx, params: List(Text), body_src: Text, expr?: Bool) : (ExecCtx, Text)
  fn_id = "f#{ctx.state.next_fn_id}"
  var st = ctx.state
  st.next_fn_id += 1
  def = JsFuncDef(
    params: params,
    body_src: body_src,
    expr?: expr?,
    env_chain: active_env_chain(ctx.scopes)
  )
  st.functions = st.functions.set(fn_id, def)
  var c = ctx
  c.state = st
  (c, fn_id)
end

fn builtin_global_val(name: Text) : Option(JsVal)
  case name
    "document": Some(JsObject(fields: {"__mb": JsStr(val: "document")}))
    "window" | "globalThis": Some(JsObject(fields: {"__mb": JsStr(val: "window")}))
    "console": Some(JsObject(fields: {"__mb": JsStr(val: "console")}))
    "Math": Some(JsObject(fields: {"__mb": JsStr(val: "math")}))
    "JSON": Some(JsObject(fields: {"__mb": JsStr(val: "json")}))
    "localStorage": Some(JsObject(fields: {"__mb": JsStr(val: "storage")}))
    "Array": Some(JsObject(fields: {"__mb": JsStr(val: "array_cls")}))
    "Object": Some(JsObject(fields: {"__mb": JsStr(val: "object_cls")}))
    "String": Some(JsFuncRef(name: "__builtin_String"))
    "Number": Some(JsFuncRef(name: "__builtin_Number"))
    "Boolean": Some(JsFuncRef(name: "__builtin_Boolean"))
    "parseInt": Some(JsFuncRef(name: "__builtin_parseInt"))
    "parseFloat": Some(JsFuncRef(name: "__builtin_parseFloat"))
    "isNaN": Some(JsFuncRef(name: "__builtin_isNaN"))
    "NaN": Some(JsNum(val: num_nan()))
    "Infinity": Some(JsNum(val: num_inf()))
    _: None
  end
end

fn set_in_slot(st0: JsState, slot: ScopeSlot, name: Text, val: JsVal) : JsState
  var st = st0
  case slot
    SlotGlobal: st.globals = st.globals.set(name, val)
    SlotFnEnv(eid) | SlotBlockEnv(eid):
      env_m = (st.envs.get(eid) or empty_val_map()).set(name, val)
      st.envs = st.envs.set(eid, env_m)
  end
  st
end

fn declare_var(ctx: ExecCtx, name: Text, val: JsVal, is_var?: Bool) : ExecCtx
  var c = ctx
  if not is_var?
    last_slot = c.scopes.last or SlotGlobal
    c.state = set_in_slot(c.state, last_slot, name, val)
    return c
  end
  var i = c.scopes.size - 1
  var target = SlotGlobal
  while i >= 0
    sl = c.scopes.get(i) or SlotGlobal
    case sl
      SlotFnEnv(_) | SlotGlobal:
        target = sl
        break
      SlotBlockEnv(_): Unit
    end
    i -= 1
  end
  c.state = set_in_slot(c.state, target, name, val)
  c
end

fn read_var(ctx: ExecCtx, name: Text) : JsVal
  var i = ctx.scopes.size - 1
  while i >= 0
    sl = ctx.scopes.get(i) or SlotGlobal
    found = case sl
      SlotGlobal: ctx.state.globals.get(name)
      SlotFnEnv(eid) | SlotBlockEnv(eid): (ctx.state.envs.get(eid) or empty_val_map()).get(name)
    end
    if found is Some(v)
      return v
    end
    i -= 1
  end
  builtin_global_val(name) or JsUndefined
end

fn write_var(ctx: ExecCtx, name: Text, val: JsVal) : ExecCtx
  var i = ctx.scopes.size - 1
  while i >= 0
    sl = ctx.scopes.get(i) or SlotGlobal
    has? = case sl
      SlotGlobal: ctx.state.globals.has?(name)
      SlotFnEnv(eid) | SlotBlockEnv(eid): (ctx.state.envs.get(eid) or empty_val_map()).has?(name)
    end
    if has?
      var c = ctx
      c.state = set_in_slot(c.state, sl, name, val)
      return c
    end
    i -= 1
  end
  var c = ctx
  c.state = set_in_slot(c.state, SlotGlobal, name, val)
  c
end

fn gc_unused_envs(st0: JsState) : JsState
  var keep = Set.empty
  for (_, fdef) in st0.functions
    for eid in fdef.env_chain
      keep = keep.add(eid)
    end
  end
  var next_envs = empty_env_map()
  for (eid, m) in st0.envs
    if keep.has?(eid)
      next_envs = next_envs.set(eid, m)
    end
  end
  var st = st0
  st.envs = next_envs
  st
end

fn dom_attached?(doc: Dom.Document, nid: Int) : Bool
  return false if nid <= 0 or nid >= doc.nodes.size
  var cur = Some(nid)
  var steps = 0
  while cur is Some(k) and steps <= doc.nodes.size
    return true if k == doc.root
    cur = case doc.nodes.get(k)
      Some(n): n.parent
      None: None
    end
    steps += 1
  end
  false
end

fn dom_is_descendant?(doc: Dom.Document, anc_id: Int, target_id: Int) : Bool
  var cur = Some(target_id)
  var steps = 0
  while cur is Some(k) and steps <= doc.nodes.size
    return true if k == anc_id
    cur = case doc.nodes.get(k)
      Some(n): n.parent
      None: None
    end
    steps += 1
  end
  false
end

fn node_element_children(doc: Dom.Document, nid: Int) : List(Int)
  case doc.nodes.get(nid)
    None: []
    Some(n): n.children.filter(fn(cid) Dom.tag_of(doc, cid) is Some(_) end)
  end
end

fn dom_next_elem_sibling(doc: Dom.Document, nid: Int) : Option(Int)
  n = try doc.nodes.get(nid)
  pid = try n.parent
  pn = try doc.nodes.get(pid)
  var seen? = false
  for cid in pn.children
    if seen?
      if Dom.tag_of(doc, cid) is Some(_)
        return Some(cid)
      end
    else if cid == nid
      seen? = true
    end
  end
  None
end

fn dom_get_value(ctx: ExecCtx, nid: Int) : Text
  if ctx.form_values.get("#{nid}") is Some(fv)
    return fv
  end
  tag = Dom.tag_of(ctx.doc, nid) or ""
  if tag == "textarea"
    Dom.raw_text(ctx.doc, nid)
  else if tag == "select"
    opts = Dom.select_options(ctx.doc, nid)
    var sel = ""
    var first_v = ""
    for (ov, _, s?) in opts
      if first_v.empty?
        first_v = ov
      end
      if s?
        sel = ov
      end
    end
    if sel.empty?: first_v else: sel
  else
    Dom.attr(ctx.doc, nid, "value") or ""
  end
end

fn dom_set_value(ctx0: ExecCtx, nid: Int, val: Text) : ExecCtx
  var c = ctx0
  c.form_values = c.form_values.set("#{nid}", val)
  tag = Dom.tag_of(c.doc, nid) or ""
  if tag == "input"
    c.doc = Dom.set_attr(c.doc, nid, "value", val)
    c.doc_mutated? = true
  else if tag == "textarea"
    c.doc = Dom.set_text(c.doc, nid, val)
    c.doc_mutated? = true
  end
  c
end

fn dom_set_checked(ctx0: ExecCtx, nid: Int, ch?: Bool) : ExecCtx
  var c = ctx0
  c.checked_boxes = c.checked_boxes.filter(fn(x) x != nid end)
  if ch?
    c.checked_boxes = c.checked_boxes.append(nid)
    c.doc = Dom.set_attr(c.doc, nid, "checked", "")
  else
    c.doc = Dom.remove_attr(c.doc, nid, "checked")
  end
  c.doc_mutated? = true
  c
end

fn dom_get_prop(ctx: ExecCtx, nid: Int, prop: Text) : JsVal
  case prop
    "id": JsStr(val: Dom.attr(ctx.doc, nid, "id") or "")
    "tagName" | "nodeName":
      case Dom.tag_of(ctx.doc, nid)
        Some(t): JsStr(val: t.ascii_uppercase)
        None: JsStr(val: "#text")
      end
    "textContent": JsStr(val: Dom.raw_text(ctx.doc, nid))
    "innerText": JsStr(val: Dom.inner_text(ctx.doc, nid))
    "innerHTML": JsStr(val: Dom.inner_html(ctx.doc, nid))
    "className": JsStr(val: Dom.attr(ctx.doc, nid, "class") or "")
    "value": JsStr(val: dom_get_value(ctx, nid))
    "checked": JsBool(val: ctx.checked_boxes.contains?(nid))
    "hidden": JsBool(val: Dom.has_attr?(ctx.doc, nid, "hidden"))
    "disabled": JsBool(val: Dom.has_attr?(ctx.doc, nid, "disabled"))
    "href": JsStr(val: Dom.attr(ctx.doc, nid, "href") or "")
    "src": JsStr(val: Dom.attr(ctx.doc, nid, "src") or "")
    "type": JsStr(val: Dom.attr(ctx.doc, nid, "type") or "")
    "name": JsStr(val: Dom.attr(ctx.doc, nid, "name") or "")
    "placeholder": JsStr(val: Dom.attr(ctx.doc, nid, "placeholder") or "")
    "classList": mk_mb("classlist", nid)
    "style": mk_mb("style", nid)
    "dataset": mk_mb("dataset", nid)
    "children": JsArray(
      items: node_element_children(ctx.doc, nid).map(fn(id) JsDomNode(node_id: id) end)
    )
    "firstElementChild":
      case node_element_children(ctx.doc, nid).first
        Some(cid): JsDomNode(node_id: cid)
        None: JsNull
      end
    "lastElementChild":
      case node_element_children(ctx.doc, nid).last
        Some(cid): JsDomNode(node_id: cid)
        None: JsNull
      end
    "nextElementSibling":
      case dom_next_elem_sibling(ctx.doc, nid)
        Some(sid): JsDomNode(node_id: sid)
        None: JsNull
      end
    "parentElement":
      case ctx.doc.nodes.get(nid)
        Some(dn):
          case dn.parent
            Some(pid) if Dom.tag_of(ctx.doc, pid) is Some(_): JsDomNode(node_id: pid)
            Some(_) | None: JsNull
          end
        None: JsNull
      end
    "parentNode":
      case ctx.doc.nodes.get(nid)
        Some(dn):
          case dn.parent
            Some(pid):
              if pid == ctx.doc.root
                JsObject(fields: {"__mb": JsStr(val: "document")})
              else
                JsDomNode(node_id: pid)
              end
            None: JsNull
          end
        None: JsNull
      end
    _: JsUndefined
  end
end

fn clear_element_children(doc0: Dom.Document, nid: Int) : Dom.Document
  Dom.set_text(doc0, nid, "")
end

fn dom_set_prop(ctx0: ExecCtx, nid: Int, prop: Text, val: JsVal) : ExecCtx
  var c = ctx0
  s = val_to_text(val)
  case prop
    "id":
      c.doc = Dom.set_attr(c.doc, nid, "id", s)
      c.doc_mutated? = true
    "className":
      c.doc = if s.trim.empty?: Dom.remove_attr(c.doc, nid, "class") else: Dom.set_attr(
        c.doc,
        nid,
        "class",
        s
      )
      c.doc_mutated? = true
    "textContent" | "innerText":
      c.doc = Dom.set_text(c.doc, nid, s)
      c.doc_mutated? = true
    "innerHTML":
      d1 = clear_element_children(c.doc, nid)
      c.doc = if s.empty?
        d1
      else
        frag = Html.parse(s)
        Dom.graft_children(d1, nid, frag, frag.root)
      end
      c.doc_mutated? = true
    "value": c = dom_set_value(c, nid, s)
    "checked": c = dom_set_checked(c, nid, truthy?(val))
    "hidden":
      c.doc = if truthy?(val): Dom.set_attr(c.doc, nid, "hidden", "") else: Dom.remove_attr(
        c.doc,
        nid,
        "hidden"
      )
      c.doc_mutated? = true
    "disabled":
      c.doc = if truthy?(val): Dom.set_attr(c.doc, nid, "disabled", "") else: Dom.remove_attr(
        c.doc,
        nid,
        "disabled"
      )
      c.doc_mutated? = true
    "href" | "src" | "type" | "name" | "placeholder":
      c.doc = Dom.set_attr(c.doc, nid, prop, s)
      c.doc_mutated? = true
    _: Unit
  end
  c
end

fn location_pathname(url_str: Text) : Text
  case Url.parse(url_str)
    Ok(u): u.path
    Error(_): "/"
  end
end

fn location_hash(url_str: Text) : Text
  case Url.parse(url_str)
    Ok(u): if u.fragment.empty?: "" else: "##{u.fragment}"
    Error(_): ""
  end
end

fn dom_title_id(doc: Dom.Document) : Option(Int)
  Dom.find_by_tag(doc, "title").first
end

fn get_document_prop(ctx: ExecCtx, prop: Text) : JsVal
  case prop
    "title": JsStr(val: ctx.doc.title)
    "URL": JsStr(val: ctx.url)
    "location": JsObject(fields: {"__mb": JsStr(val: "location")})
    "body":
      case Dom.find_by_tag(ctx.doc, "body").first
        Some(bid): JsDomNode(node_id: bid)
        None: JsNull
      end
    "documentElement":
      case Dom.find_by_tag(ctx.doc, "html").first
        Some(hid): JsDomNode(node_id: hid)
        None: JsNull
      end
    _: JsUndefined
  end
end

fn set_document_prop(ctx0: ExecCtx, prop: Text, val: JsVal) : ExecCtx
  var c = ctx0
  s = val_to_text(val)
  if prop == "title"
    c.doc = case dom_title_id(c.doc)
      Some(tid): Dom.set_text(c.doc, tid, s)
      None: Dom.set_title(c.doc, s)
    end
    c.doc_mutated? = true
  else if prop == "location"
    c.navigate_to = Some(s)
  end
  c
end

fn get_dataset_object(doc: Dom.Document, nid: Int) : JsVal
  var m = empty_val_map()
  for (k, v) in Dom.attrs_of(doc, nid)
    if k.drop_prefix("data-") is Some(rest) and not rest.empty?
      m = m.set(kebab_to_camel(rest), JsStr(val: v))
    end
  end
  JsObject(fields: m)
end

fn get_prop(ctx: ExecCtx, obj: JsVal, prop: Text) : JsVal
  case obj
    JsStr(val: s): if prop == "length": JsNum(val: s.char_count.to_float) else: JsUndefined
    JsArray(items: items):
      if prop == "length"
        JsNum(val: items.size.to_float)
      else
        case prop.to_int
          Some(i) if i >= 0 and i < items.size: items.get(i) or JsUndefined
          Some(_) | None: JsUndefined
        end
      end
    JsDomNode(node_id: nid): dom_get_prop(ctx, nid, prop)
    JsObject(fields: fields):
      case fields.get("__mb")
        Some(JsStr(val: "document")): get_document_prop(ctx, prop)
        Some(JsStr(val: "window")):
          if prop == "location"
            JsObject(fields: {"__mb": JsStr(val: "location")})
          else if prop == "document"
            JsObject(fields: {"__mb": JsStr(val: "document")})
          else
            read_var(ctx, prop)
          end
        Some(JsStr(val: "location")):
          case prop
            "href": JsStr(val: ctx.url)
            "pathname": JsStr(val: location_pathname(ctx.url))
            "hash": JsStr(val: location_hash(ctx.url))
            _: JsUndefined
          end
        Some(JsStr(val: "style")):
          nid = (fields.get("__nid").map(to_int_js)) or 0
          JsStr(val: Dom.get_inline_style(ctx.doc, nid, camel_to_kebab(prop)))
        Some(JsStr(val: "dataset")):
          nid = (fields.get("__nid").map(to_int_js)) or 0
          JsStr(val: Dom.attr(ctx.doc, nid, "data-#{camel_to_kebab(prop)}") or "")
        Some(JsStr(val: "event")):
          case prop
            "defaultPrevented": JsBool(val: ctx.default_prevented?)
            _: fields.get(prop) or JsUndefined
          end
        Some(_) | None: fields.get(prop) or JsUndefined
      end
    JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsFuncRef(name: _): JsUndefined
  end
end

fn set_prop(ctx0: ExecCtx, obj: JsVal, prop: Text, val: JsVal) : (ExecCtx, JsVal)
  var c = ctx0
  case obj
    JsDomNode(node_id: nid):
      c = dom_set_prop(c, nid, prop, val)
      (c, obj)
    JsObject(fields: fields):
      case fields.get("__mb")
        Some(JsStr(val: "document")): (set_document_prop(c, prop, val), obj)
        Some(JsStr(val: "window")):
          if prop == "location"
            c.navigate_to = Some(val_to_text(val))
          else
            c = write_var(c, prop, val)
          end
          (c, obj)
        Some(JsStr(val: "location")):
          if prop == "href"
            c.navigate_to = Some(val_to_text(val))
          end
          (c, obj)
        Some(JsStr(val: "style")):
          nid = (fields.get("__nid").map(to_int_js)) or 0
          css_prop = if prop == "cssText": "" else: camel_to_kebab(prop)
          if prop == "cssText"
            c.doc = Dom.set_attr(c.doc, nid, "style", val_to_text(val))
          else
            c.doc = Dom.set_inline_style(c.doc, nid, css_prop, val_to_text(val))
          end
          c.doc_mutated? = true
          (c, obj)
        Some(JsStr(val: "dataset")):
          nid = (fields.get("__nid").map(to_int_js)) or 0
          c.doc = Dom.set_attr(c.doc, nid, "data-#{camel_to_kebab(prop)}", val_to_text(val))
          c.doc_mutated? = true
          (c, obj)
        Some(_) | None: (c, JsObject(fields: fields.set(prop, val)))
      end
    JsArray(items: items):
      case prop.to_int
        Some(idx) if idx >= 0:
          var next = items
          while next.size <= idx
            next = next.append(JsUndefined)
          end
          next = next.set(idx, val) or next
          (c, JsArray(items: next))
        Some(_) | None: (c, obj)
      end
    JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsStr(val: _) | JsFuncRef(name: _): (
      c,
      obj
    )
  end
end

# ---------------------------------------------------------------------------
# Built-in Method Dispatch & Invocations
# ---------------------------------------------------------------------------
fn bind_fn_scopes(ctx0: ExecCtx, fdef: JsFuncDef, args: List(JsVal)) : (ExecCtx, List(ScopeSlot))
  saved_scopes = ctx0.scopes
  var next_scopes = [SlotGlobal]
  for eid in fdef.env_chain
    next_scopes = next_scopes.append(SlotBlockEnv(eid))
  end
  var c = ctx0
  c.scopes = next_scopes
  (c1, _) = alloc_env(c, true)
  c = c1
  for (idx, pname) in fdef.params.enumerate
    arg_v = args.get(idx) or JsUndefined
    c = declare_var(c, pname, arg_v, false)
  end
  (c, saved_scopes)
end

fn invoke_func(ctx0: ExecCtx, fn_name: Text, args: List(JsVal), this_val: JsVal) : (ExecCtx, Flow)
  case fn_name
    "__builtin_String": return (
      ctx0,
      FlowNormal(JsStr(val: val_to_text(args.first or JsUndefined)))
    )
    "__builtin_Number": return (
      ctx0,
      FlowNormal(
        case args.first
          Some(v): JsNum(val: to_num(v))
          None: JsNum(val: 0.0)
        end
      )
    )
    "__builtin_Boolean": return (ctx0, FlowNormal(JsBool(val: truthy?(args.first or JsUndefined))))
    "__builtin_parseInt":
      s = val_to_text(args.first or JsUndefined)
      rad = case args.get(1)
        Some(rv):
          n = to_int_js(rv)
          if n == 0: None else: Some(n)
        None: None
      end
      return (ctx0, FlowNormal(JsNum(val: parse_int_js(s, rad))))
    "__builtin_parseFloat": return (
      ctx0,
      FlowNormal(JsNum(val: parse_float_js(val_to_text(args.first or JsUndefined))))
    )
    "__builtin_isNaN": return (
      ctx0,
      FlowNormal(JsBool(val: to_num(args.first or JsUndefined).nan?))
    )
    _: Unit
  end

  fdef = case ctx0.state.functions.get(fn_name)
    Some(fd): fd
    None: return (ctx0, FlowError("undefined function '#{fn_name}'"))
  end
  return (ctx0, FlowError("JS call stack depth exceeded")) if ctx0.depth >= ctx0.max_depth
  c_step = case bump_step(ctx0)
    Ok(ok): ok
    Error(m): return (ctx0, FlowError(m))
  end

  saved_this = c_step.this_val
  saved_depth = c_step.depth
  (c1, saved_scopes) = bind_fn_scopes(c_step, fdef, args)
  var c = c1
  c.this_val = this_val
  c.depth = saved_depth + 1

  raw_res = if fdef.expr?
    case parse_assign(make_parser(fdef.body_src))
      Error(m): (c, FlowError("arrow parse error: #{m}"))
      Ok((e, _)): eval_expr(c, e)
    end
  else
    stmts_res = case c.fn_asts.get(fn_name)
      Some(cached): Ok((cached, c))
      None:
        case parse_program(fdef.body_src)
          Ok(sts):
            var c_ast = c
            c_ast.fn_asts = c_ast.fn_asts.set(fn_name, sts)
            Ok((sts, c_ast))
          Error(m): Error(m)
        end
    end
    case stmts_res
      Error(m): (c, FlowError("fn parse error: #{m}"))
      Ok((sts, c2)):
        (c_end, fl) = eval_stmts(c2, sts)
        out_fl = case fl
          FlowReturn(v): FlowNormal(v)
          FlowNormal(_): FlowNormal(JsUndefined)
          FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): fl
        end
        (c_end, out_fl)
    end
  end
  var c_fin = raw_res.0
  c_fin.scopes = saved_scopes
  c_fin.this_val = saved_this
  c_fin.depth = saved_depth
  (c_fin, raw_res.1)
end

fn invoke_val(ctx0: ExecCtx, callee: JsVal, args: List(JsVal), this_val: JsVal) : (ExecCtx, Flow)
  case callee
    JsFuncRef(name: name): invoke_func(ctx0, name, args, this_val)
    JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsStr(val: _) | JsArray(items: _) | JsObject(
      fields: _
    ) | JsDomNode(node_id: _): (ctx0, FlowError("#{val_to_text(callee)} is not a function"))
  end
end

fn call_array_method(
  ctx0: ExecCtx,
  target_opt: Option(Expr),
  items: List(JsVal),
  meth: Text,
  args: List(JsVal)
) : (ExecCtx, Flow)
  var c = ctx0
  case meth
    "push":
      next = items.concat(args)
      arr_v = JsArray(items: next)
      if target_opt is Some(te)
        (c1, _) = assign_expr_target(c, te, arr_v)
        c = c1
      end
      (c, FlowNormal(JsNum(val: next.size.to_float)))
    "pop":
      if items.empty?
        return (c, FlowNormal(JsUndefined))
      end
      last_v = items.last or JsUndefined
      next = items.take(items.size - 1)
      if target_opt is Some(te)
        (c1, _) = assign_expr_target(c, te, JsArray(items: next))
        c = c1
      end
      (c, FlowNormal(last_v))
    "reverse":
      next = items.reverse
      arr_v = JsArray(items: next)
      if target_opt is Some(te)
        (c1, _) = assign_expr_target(c, te, arr_v)
        c = c1
      end
      (c, FlowNormal(arr_v))
    "join":
      sep = case args.first
        Some(JsUndefined) | None: ","
        Some(v): val_to_text(v)
      end
      (c, FlowNormal(JsStr(val: items.map(val_to_text).join(sep))))
    "includes":
      want = args.first or JsUndefined
      (c, FlowNormal(JsBool(val: items.any?(fn(it) strict_eq?(it, want) end))))
    "indexOf":
      want = args.first or JsUndefined
      var idx = -1
      for (i, it) in items.enumerate
        if strict_eq?(it, want)
          idx = i
          break
        end
      end
      (c, FlowNormal(JsNum(val: idx.to_float)))
    "slice":
      s0 = clamp_index(args.get(0).map(to_int_js) or 0, items.size)
      e0 = clamp_index(args.get(1).map(to_int_js) or items.size, items.size)
      sub = if e0 <= s0: [] else: items.drop(s0).take(e0 - s0)
      (c, FlowNormal(JsArray(items: sub)))
    "map" | "filter" | "forEach" | "find" | "some" | "every":
      cb = args.first or JsUndefined
      var out = []
      var i = 0
      while i < items.size
        it = items.get(i) or JsUndefined
        (c1, fl) = invoke_val(
          c,
          cb,
          [it, JsNum(val: i.to_float), JsArray(items: items)],
          JsUndefined
        )
        c = c1
        rv = case fl
          FlowNormal(v): v
          FlowThrow(_) | FlowError(_): return (c, fl)
          FlowReturn(_) | FlowBreak | FlowContinue: JsUndefined
        end
        if meth == "map"
          out = out.append(rv)
        else if meth == "filter"
          if truthy?(rv)
            out = out.append(it)
          end
        else if meth == "find"
          if truthy?(rv)
            return (c, FlowNormal(it))
          end
        else if meth == "some"
          if truthy?(rv)
            return (c, FlowNormal(JsBool(val: true)))
          end
        else if meth == "every"
          if not truthy?(rv)
            return (c, FlowNormal(JsBool(val: false)))
          end
        end
        i += 1
      end
      res_v = case meth
        "map" | "filter": JsArray(items: out)
        "forEach" | "find": JsUndefined
        "some": JsBool(val: false)
        "every": JsBool(val: true)
        _: JsUndefined
      end
      (c, FlowNormal(res_v))
    _: (c, FlowError("Array.#{meth} is not supported"))
  end
end

fn call_str_method(s: Text, meth: Text, args: List(JsVal)) : Result(JsVal, Text)
  case meth
    "trim": Ok(JsStr(val: s.trim))
    "toLowerCase": Ok(JsStr(val: s.ascii_lowercase))
    "toUpperCase": Ok(JsStr(val: s.ascii_uppercase))
    "includes":
      sub = val_to_text(args.first or JsUndefined)
      Ok(JsBool(val: s.contains?(sub)))
    "startsWith":
      sub = val_to_text(args.first or JsUndefined)
      Ok(JsBool(val: s.starts_with?(sub)))
    "endsWith":
      sub = val_to_text(args.first or JsUndefined)
      Ok(JsBool(val: s.ends_with?(sub)))
    "split":
      sep = val_to_text(args.first or JsStr(val: ""))
      if sep.empty?
        Ok(JsArray(items: s.chars.map(fn(ch) JsStr(val: ch.to_text) end)))
      else
        Ok(JsArray(items: s.split(sep).map(fn(part) JsStr(val: part) end)))
      end
    "replace" | "replaceAll":
      old_s = val_to_text(args.first or JsUndefined)
      new_s = val_to_text(args.get(1) or JsUndefined)
      if old_s.empty?
        Ok(JsStr(val: s))
      else if meth == "replaceAll"
        Ok(JsStr(val: s.replace(old_s, new_s)))
      else
        parts = s.split(old_s)
        if parts.size <= 1
          Ok(JsStr(val: s))
        else
          first_p = parts.first or ""
          tail_p = parts.drop(1).join(old_s)
          Ok(JsStr(val: "#{first_p}#{new_s}#{tail_p}"))
        end
      end
    "slice":
      chars = s.chars
      s0 = clamp_index(args.get(0).map(to_int_js) or 0, chars.size)
      e0 = clamp_index(args.get(1).map(to_int_js) or chars.size, chars.size)
      if e0 <= s0
        Ok(JsStr(val: ""))
      else
        Ok(JsStr(val: Text.from_chars(chars.drop(s0).take(e0 - s0))))
      end
    "indexOf":
      needle = val_to_text(args.first or JsUndefined)
      if needle.empty?
        Ok(JsNum(val: 0.0))
      else if not s.contains?(needle)
        Ok(JsNum(val: -1.0))
      else
        before = s.split(needle).first or ""
        Ok(JsNum(val: before.char_count.to_float))
      end
    "repeat":
      cnt = args.get(0).map(to_int_js) or 0
      capped = if cnt < 0: 0 else if cnt > 1000: 1000 else: cnt
      Ok(JsStr(val: s.repeat(capped)))
    _: Error("String.#{meth} is not supported")
  end
end

fn call_dom_node_method(ctx0: ExecCtx, nid: Int, meth: Text, args: List(JsVal)) : (ExecCtx, Flow)
  var c = ctx0
  case meth
    "getAttribute":
      aname = val_to_text(args.first or JsUndefined)
      res = case Dom.attr(c.doc, nid, aname)
        Some(v): JsStr(val: v)
        None: JsNull
      end
      (c, FlowNormal(res))
    "hasAttribute":
      aname = val_to_text(args.first or JsUndefined)
      (c, FlowNormal(JsBool(val: Dom.has_attr?(c.doc, nid, aname))))
    "setAttribute":
      aname = val_to_text(args.first or JsUndefined)
      aval = val_to_text(args.get(1) or JsStr(val: ""))
      c.doc = Dom.set_attr(c.doc, nid, aname, aval)
      low = aname.ascii_lowercase
      if low == "value"
        c.form_values = c.form_values.set("#{nid}", aval)
      else if low == "checked"
        if not c.checked_boxes.contains?(nid)
          c.checked_boxes = c.checked_boxes.append(nid)
        end
      end
      c.doc_mutated? = true
      (c, FlowNormal(JsUndefined))
    "removeAttribute":
      aname = val_to_text(args.first or JsUndefined)
      c.doc = Dom.remove_attr(c.doc, nid, aname)
      if aname.ascii_lowercase == "checked"
        c.checked_boxes = c.checked_boxes.filter(fn(x) x != nid end)
      end
      c.doc_mutated? = true
      (c, FlowNormal(JsUndefined))
    "querySelector":
      sel = val_to_text(args.first or JsUndefined)
      hits = Selector.query_selector_all(c.doc, sel)
      found = hits.find(fn(hid)
        hid != nid and dom_is_descendant?(c.doc, nid, hid) and dom_attached?(c.doc, hid)
      end)
      res = case found
        Some(h): JsDomNode(node_id: h)
        None: JsNull
      end
      (c, FlowNormal(res))
    "querySelectorAll":
      sel = val_to_text(args.first or JsUndefined)
      hits = Selector.query_selector_all(c.doc, sel).filter(fn(hid)
        hid != nid and dom_is_descendant?(c.doc, nid, hid) and dom_attached?(c.doc, hid)
      end)
      (c, FlowNormal(JsArray(items: hits.map(fn(id) JsDomNode(node_id: id) end))))
    "closest":
      sel = val_to_text(args.first or JsUndefined)
      match_set = Selector.query_selector_all(c.doc, sel).to_set
      var cur = Some(nid)
      var res = JsNull
      var guard = 0
      while cur is Some(cid) and guard <= c.doc.nodes.size
        if match_set.has?(cid)
          res = JsDomNode(node_id: cid)
          break
        end
        cur = case c.doc.nodes.get(cid)
          Some(n): n.parent
          None: None
        end
        guard += 1
      end
      (c, FlowNormal(res))
    "appendChild":
      case args.first
        Some(JsDomNode(node_id: child_id)):
          c.doc = Dom.append_existing_child(c.doc, nid, child_id)
          c.doc_mutated? = true
          (c, FlowNormal(JsDomNode(node_id: child_id)))
        Some(_) | None: (c, FlowError("appendChild requires a DOM node"))
      end
    "insertBefore":
      case args.first
        Some(JsDomNode(node_id: child_id)):
          ref_id = case args.get(1)
            Some(JsDomNode(node_id: rid)): rid
            Some(_) | None: -1
          end
          c.doc = Dom.insert_before_child(c.doc, nid, child_id, ref_id)
          c.doc_mutated? = true
          (c, FlowNormal(JsDomNode(node_id: child_id)))
        Some(_) | None: (c, FlowError("insertBefore requires a DOM node"))
      end
    "removeChild":
      case args.first
        Some(JsDomNode(node_id: child_id)):
          c.doc = Dom.remove_child(c.doc, nid, child_id)
          c.doc_mutated? = true
          (c, FlowNormal(JsDomNode(node_id: child_id)))
        Some(_) | None: (c, FlowError("removeChild requires a DOM node"))
      end
    "remove":
      c.doc = Dom.remove_node(c.doc, nid)
      c.doc_mutated? = true
      (c, FlowNormal(JsUndefined))
    "addEventListener":
      evt = val_to_text(args.first or JsUndefined).trim.ascii_lowercase
      case args.get(1)
        Some(JsFuncRef(name: fname)):
          var st = c.state
          st.listeners = st.listeners.append(
            JsListener(node_id: nid, event: evt, handler_fn: fname)
          )
          c.state = st
          (c, FlowNormal(JsUndefined))
        Some(_) | None: (c, FlowNormal(JsUndefined))
      end
    _: (c, FlowError("DOM element has no method '#{meth}'"))
  end
end

fn call_document_method(ctx0: ExecCtx, meth: Text, args: List(JsVal)) : (ExecCtx, Flow)
  var c = ctx0
  case meth
    "getElementById":
      want = val_to_text(args.first or JsUndefined)
      var res = JsNull
      for n in c.doc.nodes
        if Dom.id_attr(c.doc, n.id) == Some(want) and dom_attached?(c.doc, n.id)
          res = JsDomNode(node_id: n.id)
          break
        end
      end
      (c, FlowNormal(res))
    "querySelector":
      sel = val_to_text(args.first or JsUndefined)
      hits = Selector.query_selector_all(c.doc, sel)
      res = case hits.find(fn(hid) dom_attached?(c.doc, hid) end)
        Some(hid): JsDomNode(node_id: hid)
        None: JsNull
      end
      (c, FlowNormal(res))
    "querySelectorAll":
      sel = val_to_text(args.first or JsUndefined)
      hits = Selector.query_selector_all(c.doc, sel).filter(fn(hid) dom_attached?(c.doc, hid) end)
      (c, FlowNormal(JsArray(items: hits.map(fn(id) JsDomNode(node_id: id) end))))
    "getElementsByTagName":
      tag = val_to_text(args.first or JsUndefined).ascii_lowercase
      hits = Dom.find_by_tag(c.doc, tag).filter(fn(hid) dom_attached?(c.doc, hid) end)
      (c, FlowNormal(JsArray(items: hits.map(fn(id) JsDomNode(node_id: id) end))))
    "getElementsByClassName":
      cls = val_to_text(args.first or JsUndefined).trim
      var out = []
      if not cls.empty?
        for n in c.doc.nodes
          if Dom.has_class?(c.doc, n.id, cls) and dom_attached?(c.doc, n.id)
            out = out.append(JsDomNode(node_id: n.id))
          end
        end
      end
      (c, FlowNormal(JsArray(items: out)))
    "createElement":
      tag = val_to_text(args.first or JsStr(val: "div")).trim
      (d1, new_id) = Dom.add_detached_element(c.doc, tag, [])
      c.doc = d1
      c.doc_mutated? = true
      (c, FlowNormal(JsDomNode(node_id: new_id)))
    "createTextNode":
      txt = val_to_text(args.first or JsStr(val: ""))
      (d1, new_id) = Dom.add_detached_text(c.doc, txt)
      c.doc = d1
      c.doc_mutated? = true
      (c, FlowNormal(JsDomNode(node_id: new_id)))
    "addEventListener":
      evt = val_to_text(args.first or JsUndefined).trim.ascii_lowercase
      case args.get(1)
        Some(JsFuncRef(name: fname)):
          var st = c.state
          st.listeners = st.listeners.append(JsListener(node_id: -1, event: evt, handler_fn: fname))
          c.state = st
          (c, FlowNormal(JsUndefined))
        Some(_) | None: (c, FlowNormal(JsUndefined))
      end
    _: (c, FlowError("document.#{meth} is not supported"))
  end
end

fn call_builtin_mb_method(ctx0: ExecCtx, kind: Text, nid: Int, meth: Text, args: List(JsVal)) : (
  ExecCtx,
  Flow
)
  var c = ctx0
  case kind
    "document": call_document_method(c, meth, args)
    "window":
      if meth == "addEventListener"
        evt = val_to_text(args.first or JsUndefined).trim.ascii_lowercase
        case args.get(1)
          Some(JsFuncRef(name: fname)):
            var st = c.state
            st.listeners = st.listeners.append(
              JsListener(node_id: -2, event: evt, handler_fn: fname)
            )
            c.state = st
          Some(_) | None: Unit
        end
        (c, FlowNormal(JsUndefined))
      else
        fn_v = read_var(c, meth)
        invoke_val(c, fn_v, args, JsObject(fields: {"__mb": JsStr(val: "window")}))
      end
    "console":
      if meth == "log" or meth == "warn" or meth == "error" or meth == "info"
        line = args.map(val_to_text).join(" ")
        pref = if meth == "error"
          "[error] "
        else if meth == "warn"
          "[warn] "
        else
          ""
        end
        var st = c.state
        if st.console_logs.size < 100
          st.console_logs = st.console_logs.append("#{pref}#{line}")
        end
        c.state = st
        (c, FlowNormal(JsUndefined))
      else
        (c, flow_undefined_or_err(meth))
      end
    "math":
      res = case meth
        "floor": JsNum(val: to_num(args.first or JsUndefined).floor)
        "ceil": JsNum(val: to_num(args.first or JsUndefined).ceil)
        "round": JsNum(val: to_num(args.first or JsUndefined).round)
        "abs": JsNum(val: to_num(args.first or JsUndefined).abs)
        "sqrt": JsNum(val: to_num(args.first or JsUndefined).sqrt)
        "trunc":
          x = to_num(args.first or JsUndefined)
          JsNum(val: if x >= 0.0: x.floor else: x.ceil)
        "min":
          if args.empty?
            JsNum(val: num_inf())
          else
            var best = to_num(args.first or JsUndefined)
            for a in args.drop(1)
              x = to_num(a)
              if x < best or x.nan?
                best = x
              end
            end
            JsNum(val: best)
          end
        "max":
          if args.empty?
            JsNum(val: 0.0 - num_inf())
          else
            var best = to_num(args.first or JsUndefined)
            for a in args.drop(1)
              x = to_num(a)
              if x > best or x.nan?
                best = x
              end
            end
            JsNum(val: best)
          end
        _: return (c, FlowError("Math.#{meth} is not supported"))
      end
      (c, FlowNormal(res))
    "json":
      if meth == "stringify"
        (c, FlowNormal(JsStr(val: Json.to_text(val_to_json(args.first or JsUndefined)))))
      else if meth == "parse"
        raw = val_to_text(args.first or JsUndefined)
        case Json.parse(raw)
          Ok(j): (c, FlowNormal(json_to_val(j)))
          Error(je): (c, FlowThrow(JsStr(val: "JSON.parse error: #{je.problem}")))
        end
      else
        (c, FlowError("JSON.#{meth} is not supported"))
      end
    "storage":
      k = val_to_text(args.first or JsUndefined)
      var st = c.state
      case meth
        "getItem":
          v = case st.storage.get(k)
            Some(s): JsStr(val: s)
            None: JsNull
          end
          (c, FlowNormal(v))
        "setItem":
          v = val_to_text(args.get(1) or JsUndefined)
          st.storage = st.storage.set(k, v)
          c.state = st
          (c, FlowNormal(JsUndefined))
        "removeItem":
          st.storage = st.storage.remove(k)
          c.state = st
          (c, FlowNormal(JsUndefined))
        "clear":
          st.storage = empty_text_map()
          c.state = st
          (c, FlowNormal(JsUndefined))
        _: (c, FlowError("localStorage.#{meth} is not supported"))
      end
    "classlist":
      case meth
        "add":
          for a in args
            c.doc = Dom.add_class(c.doc, nid, val_to_text(a))
          end
          c.doc_mutated? = true
          (c, FlowNormal(JsUndefined))
        "remove":
          for a in args
            c.doc = Dom.remove_class(c.doc, nid, val_to_text(a))
          end
          c.doc_mutated? = true
          (c, FlowNormal(JsUndefined))
        "toggle":
          cls = val_to_text(args.first or JsUndefined)
          (d1, present?) = case args.get(1)
            Some(force):
              if truthy?(force)
                (Dom.add_class(c.doc, nid, cls), true)
              else
                (Dom.remove_class(c.doc, nid, cls), false)
              end
            None: Dom.toggle_class(c.doc, nid, cls)
          end
          c.doc = d1
          c.doc_mutated? = true
          (c, FlowNormal(JsBool(val: present?)))
        "contains":
          cls = val_to_text(args.first or JsUndefined)
          (c, FlowNormal(JsBool(val: Dom.has_class?(c.doc, nid, cls))))
        _: (c, FlowError("classList.#{meth} is not supported"))
      end
    "array_cls":
      if meth == "isArray"
        is_a? = case args.first
          Some(JsArray(items: _)): true
          Some(_) | None: false
        end
        (c, FlowNormal(JsBool(val: is_a?)))
      else
        (c, FlowError("Array.#{meth} is not supported"))
      end
    "object_cls":
      case args.first
        Some(JsObject(fields: fields)):
          var pairs = []
          for (k, v) in fields
            continue if k == "__mb" or k == "__nid"
            pairs = pairs.append((k, v))
          end
          case meth
            "keys": (c, FlowNormal(JsArray(items: pairs.map(fn(kv) JsStr(val: kv.0) end))))
            "values": (c, FlowNormal(JsArray(items: pairs.map(fn(kv) kv.1 end))))
            "entries": (
              c,
              FlowNormal(
                JsArray(items: pairs.map(fn(kv) JsArray(items: [JsStr(val: kv.0), kv.1]) end))
              )
            )
            _: (c, FlowError("Object.#{meth} is not supported"))
          end
        Some(_) | None: (c, FlowNormal(JsArray(items: [])))
      end
    "event":
      if meth == "preventDefault"
        c.default_prevented? = true
        (c, FlowNormal(JsUndefined))
      else if meth == "stopPropagation"
        c.stop_prop? = true
        (c, FlowNormal(JsUndefined))
      else
        (c, flow_undefined_or_err(meth))
      end
    "location":
      if meth == "assign" or meth == "replace"
        c.navigate_to = Some(val_to_text(args.first or JsUndefined))
        (c, FlowNormal(JsUndefined))
      else
        (c, FlowError("location.#{meth} is not supported"))
      end
    _: (c, FlowError("unknown host method '#{kind}.#{meth}'"))
  end
end

fn flow_undefined_or_err(meth: Text) : Flow
  _ = meth
  FlowNormal(JsUndefined)
end

# ---------------------------------------------------------------------------
# Expression & Statement Evaluator
# ---------------------------------------------------------------------------
fn assign_expr_target(ctx0: ExecCtx, target: Expr, val: JsVal) : (ExecCtx, JsVal)
  var c = ctx0
  case target
    ExpIdent(name):
      c = write_var(c, name, val)
      (c, val)
    ExpMember(obj: obj_e, prop: prop, optional?: _):
      (c1, fl) = eval_expr(c, obj_e)
      c = c1
      case fl
        FlowNormal(obj_v):
          (c2, next_obj) = set_prop(c, obj_v, prop, val)
          c = c2
          case obj_v
            JsObject(fields: _) | JsArray(items: _):
              if not (obj_v is JsObject(fields: f) and f.has?("__mb"))
                (c3, _) = assign_expr_target(c, obj_e, next_obj)
                c = c3
              end
            JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsStr(val: _) | JsDomNode(
              node_id: _
            ) | JsFuncRef(name: _): Unit
          end
          (c, val)
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): (c, val)
      end
    ExpIndex(obj: obj_e, index: idx_e):
      (c1, fl1) = eval_expr(c, obj_e)
      c = c1
      obj_v = case fl1
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, val)
      end
      (c2, fl2) = eval_expr(c, idx_e)
      c = c2
      idx_v = case fl2
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, val)
      end
      (c3, next_obj) = set_prop(c, obj_v, val_to_text(idx_v), val)
      c = c3
      case obj_v
        JsObject(fields: _) | JsArray(items: _):
          (c4, _) = assign_expr_target(c, obj_e, next_obj)
          c = c4
        JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsStr(val: _) | JsDomNode(
          node_id: _
        ) | JsFuncRef(name: _): Unit
      end
      (c, val)
    ExpLit(_) | ExpTpl(_) | ExpIdent(_) | ExpThis | ExpArray(_) | ExpObject(_) | ExpFunc(
      params: _,
      body_src: _,
      expr?: _
    ) | ExpCall(callee: _, args: _) | ExpUnary(op: _, operand: _) | ExpUpdate(
      op: _,
      prefix?: _,
      target: _
    ) | ExpBinary(op: _, left: _, right: _) | ExpTernary(cond: _, then_e: _, else_e: _) | ExpAssign(
      op: _,
      target: _,
      rhs: _
    ): (c, val)
  end
end

fn eval_binary_op(op: Text, lval: JsVal, rval: JsVal) : JsVal
  case op
    "===": JsBool(val: strict_eq?(lval, rval))
    "!==": JsBool(val: not strict_eq?(lval, rval))
    "==": JsBool(val: loose_eq?(lval, rval))
    "!=": JsBool(val: not loose_eq?(lval, rval))
    "+":
      if lval is JsStr(val: _) or rval is JsStr(val: _)
        JsStr(val: "#{val_to_text(lval)}#{val_to_text(rval)}")
      else
        JsNum(val: to_num(lval) + to_num(rval))
      end
    "-": JsNum(val: to_num(lval) - to_num(rval))
    "*": JsNum(val: to_num(lval) * to_num(rval))
    "/":
      a = to_num(lval)
      b = to_num(rval)
      JsNum(val: if b == 0.0: num_nan() else: a / b)
    "%":
      a = to_int_js(lval)
      b = to_int_js(rval)
      JsNum(val: if b == 0: num_nan() else: (a % b).to_float)
    "<":
      if lval is JsStr(val: a) and rval is JsStr(val: b)
        JsBool(val: a < b)
      else
        JsBool(val: to_num(lval) < to_num(rval))
      end
    "<=":
      if lval is JsStr(val: a) and rval is JsStr(val: b)
        JsBool(val: a <= b)
      else
        JsBool(val: to_num(lval) <= to_num(rval))
      end
    ">":
      if lval is JsStr(val: a) and rval is JsStr(val: b)
        JsBool(val: a > b)
      else
        JsBool(val: to_num(lval) > to_num(rval))
      end
    ">=":
      if lval is JsStr(val: a) and rval is JsStr(val: b)
        JsBool(val: a >= b)
      else
        JsBool(val: to_num(lval) >= to_num(rval))
      end
    _: JsUndefined
  end
end

fn eval_args_list(ctx0: ExecCtx, args: List(Expr)) : (ExecCtx, Result(List(JsVal), Flow))
  var c = ctx0
  var out = []
  for ae in args
    (c1, fl) = eval_expr(c, ae)
    c = c1
    case fl
      FlowNormal(v): out = out.append(v)
      FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, Error(fl))
    end
  end
  (c, Ok(out))
end

fn eval_member_call(ctx0: ExecCtx, recv_e: Expr, prop: Text, opt?: Bool, arg_es: List(Expr)) : (
  ExecCtx,
  Flow
)
  (c1, fl_r) = eval_expr(ctx0, recv_e)
  var c = c1
  recv = case fl_r
    FlowNormal(v): v
    FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl_r)
  end
  if opt? and (recv is JsUndefined or recv is JsNull)
    return (c, FlowNormal(JsUndefined))
  end
  (c2, a_res) = eval_args_list(c, arg_es)
  c = c2
  args = case a_res
    Ok(vs): vs
    Error(fl): return (c, fl)
  end
  case recv
    JsArray(items: items): call_array_method(c, Some(recv_e), items, prop, args)
    JsStr(val: s):
      case call_str_method(s, prop, args)
        Ok(v): (c, FlowNormal(v))
        Error(m): (c, FlowError(m))
      end
    JsDomNode(node_id: nid): call_dom_node_method(c, nid, prop, args)
    JsObject(fields: fields):
      case fields.get("__mb")
        Some(JsStr(val: kind)):
          nid = (fields.get("__nid").map(to_int_js)) or 0
          call_builtin_mb_method(c, kind, nid, prop, args)
        Some(_) | None:
          case fields.get(prop)
            Some(fn_v): invoke_val(c, fn_v, args, recv)
            None: (c, FlowError("method '#{prop}' is not defined on object"))
          end
      end
    JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsFuncRef(name: _): (
      c,
      FlowError("cannot call method '#{prop}' on #{val_to_text(recv)}")
    )
  end
end

fn eval_expr(ctx0: ExecCtx, e: Expr) : (ExecCtx, Flow)
  c_step = case bump_step(ctx0)
    Ok(ok): ok
    Error(m): return (ctx0, FlowError(m))
  end
  var c = c_step
  case e
    ExpLit(v): (c, FlowNormal(v))
    ExpThis: (c, FlowNormal(c.this_val))
    ExpIdent(name): (c, FlowNormal(read_var(c, name)))
    ExpTpl(segs):
      var parts = []
      for (is_ex?, sub_e, _) in segs
        if not is_ex?
          case sub_e
            ExpLit(JsStr(val: s)): parts = parts.append(s)
            ExpLit(_) | ExpTpl(_) | ExpIdent(_) | ExpThis | ExpArray(_) | ExpObject(_) | ExpFunc(
              params: _,
              body_src: _,
              expr?: _
            ) | ExpMember(obj: _, prop: _, optional?: _) | ExpIndex(obj: _, index: _) | ExpCall(
              callee: _,
              args: _
            ) | ExpUnary(op: _, operand: _) | ExpUpdate(op: _, prefix?: _, target: _) | ExpBinary(
              op: _,
              left: _,
              right: _
            ) | ExpTernary(cond: _, then_e: _, else_e: _) | ExpAssign(op: _, target: _, rhs: _): Unit
          end
        else
          (c1, fl) = eval_expr(c, sub_e)
          c = c1
          case fl
            FlowNormal(v): parts = parts.append(val_to_text(v))
            FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
          end
        end
      end
      (c, FlowNormal(JsStr(val: parts.join(""))))
    ExpArray(items):
      (c1, a_res) = eval_args_list(c, items)
      case a_res
        Ok(vs): (c1, FlowNormal(JsArray(items: vs)))
        Error(fl): (c1, fl)
      end
    ExpObject(entries):
      var m = empty_val_map()
      for (k, ve) in entries
        (c1, fl) = eval_expr(c, ve)
        c = c1
        case fl
          FlowNormal(v): m = m.set(k, v)
          FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
        end
      end
      (c, FlowNormal(JsObject(fields: m)))
    ExpFunc(params: ps, body_src: bsrc, expr?: is_ex?):
      (c1, fn_id) = register_func(c, ps, bsrc, is_ex?)
      (c1, FlowNormal(JsFuncRef(name: fn_id)))
    ExpMember(obj: obj_e, prop: prop, optional?: opt?):
      (c1, fl) = eval_expr(c, obj_e)
      case fl
        FlowNormal(v):
          if opt? and (v is JsUndefined or v is JsNull)
            (c1, FlowNormal(JsUndefined))
          else
            (c1, FlowNormal(get_prop(c1, v, prop)))
          end
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): (c1, fl)
      end
    ExpIndex(obj: obj_e, index: idx_e):
      (c1, fl1) = eval_expr(c, obj_e)
      c = c1
      ov = case fl1
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl1)
      end
      (c2, fl2) = eval_expr(c, idx_e)
      c = c2
      iv = case fl2
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl2)
      end
      (c, FlowNormal(get_prop(c, ov, val_to_text(iv))))
    ExpCall(callee: ce, args: arg_es):
      case ce
        ExpMember(obj: recv_e, prop: prop, optional?: opt?): eval_member_call(
          c,
          recv_e,
          prop,
          opt?,
          arg_es
        )
        ExpLit(_) | ExpTpl(_) | ExpIdent(_) | ExpThis | ExpArray(_) | ExpObject(_) | ExpFunc(
          params: _,
          body_src: _,
          expr?: _
        ) | ExpIndex(obj: _, index: _) | ExpCall(callee: _, args: _) | ExpUnary(op: _, operand: _) | ExpUpdate(
          op: _,
          prefix?: _,
          target: _
        ) | ExpBinary(op: _, left: _, right: _) | ExpTernary(cond: _, then_e: _, else_e: _) | ExpAssign(
          op: _,
          target: _,
          rhs: _
        ):
          (c1, fl_fn) = eval_expr(c, ce)
          c = c1
          fn_v = case fl_fn
            FlowNormal(v): v
            FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (
              c,
              fl_fn
            )
          end
          (c2, a_res) = eval_args_list(c, arg_es)
          c = c2
          args = case a_res
            Ok(vs): vs
            Error(fl): return (c, fl)
          end
          invoke_val(c, fn_v, args, JsUndefined)
      end
    ExpUnary(op: op, operand: oe):
      (c1, fl) = eval_expr(c, oe)
      c = c1
      v = case fl
        FlowNormal(vv): vv
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
      end
      rv = case op
        "!": JsBool(val: not truthy?(v))
        "-": JsNum(val: 0.0 - to_num(v))
        "+": JsNum(val: to_num(v))
        "typeof":
          ty_s = case v
            JsUndefined: "undefined"
            JsNull | JsObject(fields: _) | JsArray(items: _) | JsDomNode(node_id: _): "object"
            JsBool(val: _): "boolean"
            JsNum(val: _): "number"
            JsStr(val: _): "string"
            JsFuncRef(name: _): "function"
          end
          JsStr(val: ty_s)
        _: JsUndefined
      end
      (c, FlowNormal(rv))
    ExpUpdate(op: op, prefix?: pre?, target: te):
      (c1, fl) = eval_expr(c, te)
      c = c1
      cur_v = case fl
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
      end
      old_n = to_num(cur_v)
      delta = if op == "++": 1.0 else: -1.0
      new_v = JsNum(val: old_n + delta)
      (c2, _) = assign_expr_target(c, te, new_v)
      (c2, FlowNormal(if pre?: new_v else: JsNum(val: old_n)))
    ExpTernary(cond: ce, then_e: te, else_e: ee):
      (c1, fl) = eval_expr(c, ce)
      c = c1
      cv = case fl
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
      end
      if truthy?(cv)
        eval_expr(c, te)
      else
        eval_expr(c, ee)
      end
    ExpBinary(op: op, left: le, right: re):
      (c1, fl1) = eval_expr(c, le)
      c = c1
      lv = case fl1
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl1)
      end
      if op == "&&"
        return if truthy?(lv): eval_expr(c, re) else: (c, FlowNormal(lv))
      else if op == "||"
        return if truthy?(lv): (c, FlowNormal(lv)) else: eval_expr(c, re)
      else if op == "??"
        is_nullish? = lv is JsUndefined or lv is JsNull
        return if is_nullish?: eval_expr(c, re) else: (c, FlowNormal(lv))
      end
      (c2, fl2) = eval_expr(c, re)
      c = c2
      rv = case fl2
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl2)
      end
      (c, FlowNormal(eval_binary_op(op, lv, rv)))
    ExpAssign(op: op, target: te, rhs: re):
      (c1, fl) = eval_expr(c, re)
      c = c1
      rv = case fl
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
      end
      final_v = if op == "="
        rv
      else
        (c2, fl_cur) = eval_expr(c, te)
        c = c2
        cur_v = case fl_cur
          FlowNormal(v): v
          FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl_cur)
        end
        bin = case op
          "+=": "+"
          "-=": "-"
          "*=": "*"
          "/=": "/"
          _: "+"
        end
        eval_binary_op(bin, cur_v, rv)
      end
      (c3, written) = assign_expr_target(c, te, final_v)
      (c3, FlowNormal(written))
  end
end

fn hoist_func_decls(ctx0: ExecCtx, stmts: List(Stmt)) : ExecCtx
  var c = ctx0
  for st in stmts
    case st
      StFuncDecl(name: fname, params: ps, body_src: bsrc):
        (c1, fid) = register_func(c, ps, bsrc, false)
        c = declare_var(c1, fname, JsFuncRef(name: fid), true)
      StBlock(_) | StVar(kind: _, decls: _) | StIf(cond: _, then_s: _, else_s: _) | StWhile(
        cond: _,
        body: _
      ) | StFor(init: _, cond: _, step: _, body: _) | StForOf(kind: _, name: _, iter: _, body: _) | StReturn(
        _
      ) | StBreak | StContinue | StTry(try_body: _, err_name: _, catch_body: _, fin_body: _) | StThrow(
        _
      ) | StExpr(_): Unit
    end
  end
  c
end

fn eval_stmts(ctx0: ExecCtx, stmts: List(Stmt)) : (ExecCtx, Flow)
  var c = hoist_func_decls(ctx0, stmts)
  var last_val = JsUndefined
  for st in stmts
    (c1, fl) = eval_stmt(c, st)
    c = c1
    case fl
      FlowNormal(v): last_val = v
      FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
    end
  end
  (c, FlowNormal(last_val))
end

fn eval_stmt(ctx0: ExecCtx, st: Stmt) : (ExecCtx, Flow)
  c_step = case bump_step(ctx0)
    Ok(ok): ok
    Error(m): return (ctx0, FlowError(m))
  end
  var c = c_step
  case st
    StExpr(e): eval_expr(c, e)
    StBreak: (c, FlowBreak)
    StContinue: (c, FlowContinue)
    StFuncDecl(name: _, params: _, body_src: _): (c, FlowNormal(JsUndefined))
    StReturn(opt_e):
      case opt_e
        None: (c, FlowReturn(JsUndefined))
        Some(e):
          (c1, fl) = eval_expr(c, e)
          case fl
            FlowNormal(v): (c1, FlowReturn(v))
            FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): (c1, fl)
          end
      end
    StThrow(e):
      (c1, fl) = eval_expr(c, e)
      case fl
        FlowNormal(v): (c1, FlowThrow(v))
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): (c1, fl)
      end
    StVar(kind: k, decls: ds):
      is_v? = k == "var"
      for (vname, init_opt) in ds
        val = case init_opt
          None: JsUndefined
          Some(ie):
            (c1, fl) = eval_expr(c, ie)
            c = c1
            case fl
              FlowNormal(v): v
              FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
            end
        end
        c = declare_var(c, vname, val, is_v?)
      end
      (c, FlowNormal(JsUndefined))
    StBlock(sts):
      saved_sc = c.scopes
      (c1, _) = alloc_env(c, false)
      (c2, fl) = eval_stmts(c1, sts)
      var c_out = c2
      c_out.scopes = saved_sc
      (c_out, fl)
    StIf(cond: ce, then_s: ts, else_s: es_opt):
      (c1, fl) = eval_expr(c, ce)
      c = c1
      cv = case fl
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fl)
      end
      if truthy?(cv)
        eval_stmt(c, ts)
      else
        case es_opt
          Some(es): eval_stmt(c, es)
          None: (c, FlowNormal(JsUndefined))
        end
      end
    StWhile(cond: ce, body: body):
      while true
        (c1, flc) = eval_expr(c, ce)
        c = c1
        cv = case flc
          FlowNormal(v): v
          FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, flc)
        end
        break if not truthy?(cv)
        (c2, flb) = eval_stmt(c, body)
        c = c2
        case flb
          FlowNormal(_) | FlowContinue: Unit
          FlowBreak: break
          FlowReturn(_) | FlowThrow(_) | FlowError(_): return (c, flb)
        end
      end
      (c, FlowNormal(JsUndefined))
    StFor(init: iopt, cond: copt, step: sopt, body: body):
      saved_sc = c.scopes
      (c_env, _) = alloc_env(c, false)
      c = c_env
      if iopt is Some(ist)
        (c1, fli) = eval_stmt(c, ist)
        c = c1
        case fli
          FlowNormal(_): Unit
          FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_):
            c.scopes = saved_sc
            return (c, fli)
        end
      end
      var res_fl = FlowNormal(JsUndefined)
      while true
        if copt is Some(ce)
          (c1, flc) = eval_expr(c, ce)
          c = c1
          cv = case flc
            FlowNormal(v): v
            FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_):
              res_fl = flc
              break
          end
          break if not truthy?(cv)
        end
        (c2, flb) = eval_stmt(c, body)
        c = c2
        var brk? = false
        case flb
          FlowNormal(_) | FlowContinue: Unit
          FlowBreak: brk? = true
          FlowReturn(_) | FlowThrow(_) | FlowError(_):
            res_fl = flb
            brk? = true
        end
        break if brk?
        if sopt is Some(se)
          (c3, fls) = eval_expr(c, se)
          c = c3
          case fls
            FlowNormal(_): Unit
            FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_):
              res_fl = fls
              break
          end
        end
      end
      c.scopes = saved_sc
      (c, res_fl)
    StForOf(kind: k, name: vname, iter: ie, body: body):
      (c1, fli) = eval_expr(c, ie)
      c = c1
      iv = case fli
        FlowNormal(v): v
        FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): return (c, fli)
      end
      items = case iv
        JsArray(items: xs): xs
        JsStr(val: s): s.chars.map(fn(ch) JsStr(val: ch.to_text) end)
        JsUndefined | JsNull | JsBool(val: _) | JsNum(val: _) | JsObject(fields: _) | JsDomNode(
          node_id: _
        ) | JsFuncRef(name: _): []
      end
      saved_sc = c.scopes
      (c_env, _) = alloc_env(c, false)
      c = c_env
      is_v? = k == "var"
      var res_fl = FlowNormal(JsUndefined)
      for item in items
        c = declare_var(c, vname, item, is_v?)
        (c2, flb) = eval_stmt(c, body)
        c = c2
        case flb
          FlowNormal(_) | FlowContinue: Unit
          FlowBreak: break
          FlowReturn(_) | FlowThrow(_) | FlowError(_):
            res_fl = flb
            break
        end
      end
      c.scopes = saved_sc
      (c, res_fl)
    StTry(try_body: tb, err_name: en, catch_body: cb, fin_body: fb):
      saved_sc = c.scopes
      (c1, _) = alloc_env(c, false)
      (c2, flt) = eval_stmts(c1, tb)
      c = c2
      c.scopes = saved_sc
      var out_fl = flt
      case flt
        FlowThrow(thrown):
          if not cb.empty?
            (c3, _) = alloc_env(c, false)
            c3b = case en
              Some(ename): declare_var(c3, ename, thrown, false)
              None: c3
            end
            (c4, flc) = eval_stmts(c3b, cb)
            c = c4
            c.scopes = saved_sc
            out_fl = flc
          end
        FlowNormal(_) | FlowReturn(_) | FlowBreak | FlowContinue | FlowError(_): Unit
      end
      if not fb.empty?
        (c5, _) = alloc_env(c, false)
        (c6, flf) = eval_stmts(c5, fb)
        c = c6
        c.scopes = saved_sc
        case flf
          FlowReturn(_) | FlowBreak | FlowContinue | FlowThrow(_) | FlowError(_): out_fl = flf
          FlowNormal(_): Unit
        end
      end
      (c, out_fl)
  end
end

fn run_code_on_ctx(ctx0: ExecCtx, code: Text) : (ExecCtx, JsVal, Option(Text))
  case parse_program(code)
    Error(m): (ctx0, JsUndefined, Some("SyntaxError: #{m}"))
    Ok(stmts):
      (c1, fl) = eval_stmts(ctx0, stmts)
      case fl
        FlowNormal(v) | FlowReturn(v): (c1, v, None)
        FlowThrow(v): (c1, JsUndefined, Some("Uncaught #{val_to_text(v)}"))
        FlowError(m): (c1, JsUndefined, Some(m))
        FlowBreak | FlowContinue: (c1, JsUndefined, Some("Illegal break or continue"))
      end
  end
end

fn ctx_to_result(ctx0: ExecCtx, val: JsVal, err_opt: Option(Text)) : JsResult
  st1 = gc_unused_envs(ctx0.state)
  st2 = case err_opt
    Some(msg):
      var s = st1
      if s.errors.size < 50
        s.errors = s.errors.append(msg)
      end
      s
    None: st1
  end
  JsResult(
    value: val,
    doc: ctx0.doc,
    doc_mutated?: ctx0.doc_mutated?,
    state: st2,
    form_values: ctx0.form_values,
    checked_boxes: ctx0.checked_boxes,
    default_prevented?: ctx0.default_prevented?,
    navigate_to: ctx0.navigate_to,
    error: err_opt
  )
end

# ---------------------------------------------------------------------------
# Public Entrypoints
# ---------------------------------------------------------------------------
## Evaluates `code` against the existing DOM and `JsState`.
fn eval(
  doc: Dom.Document,
  url: Text,
  state: JsState,
  form_values: Map(Text, Text),
  checked_boxes: List(Int),
  code: Text,
  cfg: JsConfig
) : JsResult
  ctx = make_ctx(doc, url, state, form_values, checked_boxes, cfg)
  (c1, v, err) = run_code_on_ctx(ctx, code)
  ctx_to_result(c1, v, err)
end

## Returns `true` when `node_id` (or an ancestor) carries an `on<event>` attribute or JS listener.
fn has_event_handler?(doc: Dom.Document, state: JsState, node_id: Int, event_name: Text) : Bool
  evt_low = event_name.trim.ascii_lowercase
  attr_name = "on#{evt_low}"
  var cur = Some(node_id)
  var guard = 0
  while cur is Some(cid) and guard <= doc.nodes.size
    if Dom.has_attr?(doc, cid, attr_name)
      return true
    end
    if state.listeners.any?(fn(l) l.node_id == cid and l.event == evt_low end)
      return true
    end
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    guard += 1
  end
  state.listeners.any?(fn(l) (l.node_id == -1 or l.node_id == -2) and l.event == evt_low end)
end

## Returns `true` when clicking `node_id` should invoke a JavaScript click handler.
fn has_click_handler?(doc: Dom.Document, state: JsState, node_id: Int) : Bool
  evt_low = "click"
  var cur = Some(node_id)
  var guard = 0
  while cur is Some(cid) and guard <= doc.nodes.size
    if Dom.has_attr?(doc, cid, "onclick")
      return true
    end
    if state.listeners.any?(fn(l) l.node_id == cid and l.event == evt_low end)
      return true
    end
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    guard += 1
  end
  false
end

## Collects DOM node IDs having inline `onclick` attributes or registered `"click"` listeners.
fn clickable_node_ids(doc: Dom.Document, state: JsState) : Set(Int)
  var out = Set.empty
  for l in state.listeners
    if l.event == "click" and l.node_id >= 0
      out = out.add(l.node_id)
    end
  end
  for n in doc.nodes
    if Dom.has_attr?(doc, n.id, "onclick")
      out = out.add(n.id)
    end
  end
  out
end

fn invoke_dcl_listeners(ctx0: ExecCtx) : ExecCtx
  var c = ctx0
  dcl = c.state.listeners.filter(fn(l)
    (l.node_id == -1 or l.node_id == -2) and l.event == "domcontentloaded"
  end)
  for l in dcl
    ev = JsObject(fields: {"__mb": JsStr(val: "event"), "type": JsStr(val: "DOMContentLoaded")})
    (c1, _) = invoke_func(c, l.handler_fn, [ev], JsObject(fields: {"__mb": JsStr(val: "document")}))
    c = c1
  end
  c
end

## Runs all inline JavaScript `<script>` elements in `doc` (isolating errors per tag) + `DOMContentLoaded`.
fn run_page_scripts(
  doc: Dom.Document,
  url: Text,
  form_values: Map(Text, Text),
  checked_boxes: List(Int),
  cfg: JsConfig
) : JsResult
  scripts = Dom.script_texts(doc)
  if scripts.empty?
    return JsResult(
      value: JsUndefined,
      doc: doc,
      doc_mutated?: false,
      state: empty_state(),
      form_values: form_values,
      checked_boxes: checked_boxes,
      default_prevented?: false,
      navigate_to: None,
      error: None
    )
  end
  var c = make_ctx(doc, url, empty_state(), form_values, checked_boxes, cfg)
  var total_bytes = 0
  var last_v = JsUndefined
  var first_err = None
  for (_, code) in scripts
    bsize = code.byte_count
    continue if bsize > cfg.max_script_bytes
    break if total_bytes + bsize > cfg.max_total_script_bytes
    total_bytes += bsize
    (c1, v, err_opt) = run_code_on_ctx(c, code)
    c = c1
    last_v = v
    if err_opt is Some(msg)
      var st = c.state
      if st.errors.size < 50
        st.errors = st.errors.append(msg)
      end
      c.state = st
      if first_err is None
        first_err = Some(msg)
      end
    end
    break if c.navigate_to is Some(_)
  end
  if c.navigate_to is None
    c = invoke_dcl_listeners(c)
  end
  st_fin = gc_unused_envs(c.state)
  JsResult(
    value: last_v,
    doc: c.doc,
    doc_mutated?: c.doc_mutated?,
    state: st_fin,
    form_values: c.form_values,
    checked_boxes: c.checked_boxes,
    default_prevented?: c.default_prevented?,
    navigate_to: c.navigate_to,
    error: first_err
  )
end

## Dispatches DOM event `event_name` with parent bubbling on `node_id` (and inline `on*` attributes).
fn dispatch_event(
  doc: Dom.Document,
  url: Text,
  state: JsState,
  form_values: Map(Text, Text),
  checked_boxes: List(Int),
  node_id: Int,
  event_name: Text,
  cfg: JsConfig
) : JsResult
  evt_low = event_name.trim.ascii_lowercase
  attr_name = "on#{evt_low}"
  var chain = []
  var cur = Some(node_id)
  var guard = 0
  while cur is Some(cid) and guard <= doc.nodes.size
    chain = chain.append(cid)
    cur = case doc.nodes.get(cid)
      Some(n): n.parent
      None: None
    end
    guard += 1
  end
  chain = chain.append(-1).append(-2)

  var c = make_ctx(doc, url, state, form_values, checked_boxes, cfg)
  snapshot_listeners = state.listeners
  var last_err = None
  for cur_id in chain
    break if c.stop_prop?
    cur_target = if cur_id >= 0
      JsDomNode(node_id: cur_id)
    else if cur_id == -1
      JsObject(fields: {"__mb": JsStr(val: "document")})
    else
      JsObject(fields: {"__mb": JsStr(val: "window")})
    end
    ev_obj = JsObject(
      fields: {
        "__mb": JsStr(val: "event"),
        "type": JsStr(val: evt_low),
        "target": JsDomNode(node_id: node_id),
        "currentTarget": cur_target
      }
    )
    if cur_id >= 0
      if Dom.attr(c.doc, cur_id, attr_name) is Some(attr_code)
        saved_sc = c.scopes
        c.this_val = JsDomNode(node_id: cur_id)
        (c_att, _) = alloc_env(c, true)
        c = declare_var(c_att, "event", ev_obj, false)
        (c1, v_att, err_opt) = run_code_on_ctx(c, attr_code)
        c = c1
        c.scopes = saved_sc
        if v_att is JsBool(val: false)
          c.default_prevented? = true
        end
        if err_opt is Some(msg)
          var st = c.state
          if st.errors.size < 50
            st.errors = st.errors.append(msg)
          end
          c.state = st
          last_err = Some(msg)
        end
      end
    end
    for l in snapshot_listeners
      break if c.stop_prop?
      continue if l.node_id != cur_id or l.event != evt_low
      (c1, fl) = invoke_func(c, l.handler_fn, [ev_obj], cur_target)
      c = c1
      case fl
        FlowThrow(v):
          msg = "Uncaught #{val_to_text(v)}"
          var st = c.state
          if st.errors.size < 50
            st.errors = st.errors.append(msg)
          end
          c.state = st
          last_err = Some(msg)
        FlowError(msg):
          var st = c.state
          if st.errors.size < 50
            st.errors = st.errors.append(msg)
          end
          c.state = st
          last_err = Some(msg)
        FlowNormal(_) | FlowReturn(_) | FlowBreak | FlowContinue: Unit
      end
    end
  end
  ctx_to_result(c, JsUndefined, last_err)
end

# ---------------------------------------------------------------------------
# Unit Tests
# ---------------------------------------------------------------------------
test "JS engine evaluates expressions, closures, loops, templates, try/catch, and step limits"
  d0 = Dom.empty()
  res1 = eval(
    d0,
    "https://example.org/",
    empty_state(),
    empty_text_map(),
    [],
    """
      let nums = [1, 2, 3, 4];
      const doubled = nums.map(x => x * 2).filter(x => x > 4);
      let msg = `sum=${doubled[0] + doubled[1]}`;
      console.log(msg);
      let caught = "";
      try { throw "boom"; } catch (e) { caught = e; }
      msg + ":" + caught;
      """,
    default_config()
  )
  assert res1.error is None
  assert res1.value == JsStr(val: "sum=14:boom")
  assert res1.state.console_logs == ["sum=14"]

  res_loop = eval(
    d0,
    "https://example.org/",
    empty_state(),
    empty_text_map(),
    [],
    "while (true) {}",
    JsConfig(max_steps: 200, max_depth: 16, max_script_bytes: 1024, max_total_script_bytes: 1024)
  )
  assert res_loop.error is Some(err_s) and err_s.contains?("step limit")
end

test "JS DOM engine persists closures across JSON round-trips, mutates DOM, and handles events"
  html = """
    <html>
      <head><title>App</title></head>
      <body>
        <div id="panel" class="card" data-user-id="42">
          <span id="count">0</span>
          <button id="inc" type="button">+1</button>
          <a id="go" href="/dest">Go</a>
          <input id="inp" type="text" value="init">
          <input id="chk" type="checkbox">
        </div>
        <script>
          (function() {
            let count = 0;
            const incBtn = document.getElementById("inc");
            const out = document.getElementById("count");
            incBtn.addEventListener("click", () => {
              count += 1;
              out.textContent = String(count);
              out.classList.toggle("active");
              out.style.color = "#0284c7";
              localStorage.setItem("c", String(count));
              console.log("clicked:" + count);
            });
            document.getElementById("go").addEventListener("click", (e) => {
              e.preventDefault();
              window.location.href = "/override";
            });
          })();
        </script>
      </body>
    </html>
    """
  doc = Html.parse(html)
  r0 = run_page_scripts(doc, "https://example.org/", empty_text_map(), [], default_config())
  assert r0.error is None
  inc_id = (Selector.query_selector(r0.doc, "#inc")) or stop "inc"
  go_id = (Selector.query_selector(r0.doc, "#go")) or stop "go"
  assert has_click_handler?(r0.doc, r0.state, inc_id)

  # Serialize & restore JsState through JSON just like viewer SQLite tabs do!
  enc = Json.encode(r0.state)
  restored_state = case Json.decode[JsState](enc)
    Ok(s): s
    Error(_): stop "json roundtrip failed"
  end

  r1 = dispatch_event(
    r0.doc,
    "https://example.org/",
    restored_state,
    r0.form_values,
    r0.checked_boxes,
    inc_id,
    "click",
    default_config()
  )
  assert r1.error is None and r1.doc_mutated?
  cnt_id = (Selector.query_selector(r1.doc, "#count")) or stop "cnt"
  assert Dom.inner_text(r1.doc, cnt_id) == "1"
  assert Dom.has_class?(r1.doc, cnt_id, "active")
  assert Dom.get_inline_style(r1.doc, cnt_id, "color") == "#0284c7"

  r2 = dispatch_event(
    r1.doc,
    "https://example.org/",
    r1.state,
    r1.form_values,
    r1.checked_boxes,
    inc_id,
    "click",
    default_config()
  )
  assert Dom.inner_text(r2.doc, cnt_id) == "2"
  assert r2.state.storage.get("c") == Some("2")
  assert r2.state.console_logs == ["clicked:1", "clicked:2"]

  r_go = dispatch_event(
    r2.doc,
    "https://example.org/",
    r2.state,
    r2.form_values,
    r2.checked_boxes,
    go_id,
    "click",
    default_config()
  )
  assert r_go.default_prevented? and r_go.navigate_to == Some("/override")

  r_dom = eval(
    r2.doc,
    "https://example.org/",
    r2.state,
    r2.form_values,
    r2.checked_boxes,
    """
      const el = document.createElement("p");
      el.innerHTML = "<em>Dynamic</em>";
      document.getElementById("panel").appendChild(el);
      document.getElementById("inp").value = "typed";
      document.getElementById("chk").checked = true;
      document.getElementById("panel").dataset.userId + ":" + document.querySelector("#panel em").textContent;
      """,
    default_config()
  )
  assert r_dom.error is None and r_dom.value == JsStr(val: "42:Dynamic")
  inp_id = (Selector.query_selector(r_dom.doc, "#inp")) or stop "inp"
  chk_id = (Selector.query_selector(r_dom.doc, "#chk")) or stop "chk"
  assert r_dom.form_values.get("#{inp_id}") == Some("typed")
  assert r_dom.checked_boxes.contains?(chk_id)
end
