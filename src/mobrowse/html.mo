## Forgiving byte-indexed HTML5 tokenizer, entity decoder, and DOM tree builder.
module Mobrowse.Html
expose default_max_bytes, default_max_nodes, decode_entities, parse, parse_with_limits
use Mobrowse.Dom

default_max_bytes = 262144
default_max_nodes = 4000

fn slice_text(bs: Bytes, from: Int, to: Int) : Text
  return "" if to <= from
  bs.slice(from, to).decode_utf8 or ""
end

fn ws_byte?(b: Int) : Bool
  b == 32 or b == 9 or b == 10 or b == 13 or b == 12
end

fn ascii_alpha?(b: Int) : Bool
  (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
end

fn ascii_alnum?(b: Int) : Bool
  ascii_alpha?(b) or (b >= 48 and b <= 57)
end

fn tag_char?(b: Int) : Bool
  ascii_alnum?(b) or b == 45 or b == 95 or b == 58
end

fn attr_name_char?(b: Int) : Bool
  not ws_byte?(b) and b != 61 and b != 62 and b != 47 and b != 34 and b != 39 and b != 60
end

fn unquoted_val_char?(b: Int) : Bool
  not ws_byte?(b) and b != 62 and b != 34 and b != 39 and b != 60 and b != 96
end

fn parse_dec_digits(s: Text) : Option(Int)
  bs = s.bytes
  return None if bs.size == 0 or bs.size > 8
  var acc = 0
  var i = 0
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    return None if b < 48 or b > 57
    acc = acc * 10 + (b - 48)
    i += 1
  end
  Some(acc)
end

fn parse_hex_digits(s: Text) : Option(Int)
  bs = s.bytes
  return None if bs.size == 0 or bs.size > 6
  var acc = 0
  var i = 0
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    d = if b >= 48 and b <= 57
      b - 48
    else if b >= 65 and b <= 70
      b - 55
    else if b >= 97 and b <= 102
      b - 87
    else
      -1
    end
    return None if d < 0
    acc = acc * 16 + d
    i += 1
  end
  Some(acc)
end

fn valid_unicode_scalar(cp: Int) : Option(Char)
  return None if cp <= 0 or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF)
  cp.to_char
end

fn lookup_entity(name: Text) : Option(Text)
  if name.starts_with?("#x") or name.starts_with?("#X")
    hex = slice_text(name.bytes, 2, name.bytes.size)
    cp = try parse_hex_digits(hex)
    ch = try valid_unicode_scalar(cp)
    return Some(ch.to_text)
  else if name.starts_with?("#")
    dec = slice_text(name.bytes, 1, name.bytes.size)
    cp = try parse_dec_digits(dec)
    ch = try valid_unicode_scalar(cp)
    return Some(ch.to_text)
  end
  case name
    "amp": Some("&")
    "lt": Some("<")
    "gt": Some(">")
    "quot": Some("\"")
    "apos": Some("'")
    "nbsp": Some("\u{00A0}")
    "ndash": Some("–")
    "mdash": Some("—")
    "hellip": Some("…")
    "copy": Some("©")
    "reg": Some("®")
    "trade": Some("™")
    "laquo": Some("«")
    "raquo": Some("»")
    "lsquo": Some("‘")
    "rsquo": Some("’")
    "ldquo": Some("“")
    "rdquo": Some("”")
    "bull": Some("•")
    "middot": Some("·")
    "times": Some("×")
    "divide": Some("÷")
    "plusmn": Some("±")
    "larr": Some("←")
    "rarr": Some("→")
    "uarr": Some("↑")
    "darr": Some("↓")
    "harr": Some("↔")
    "hearts": Some("♥")
    "ensp": Some(" ")
    "emsp": Some(" ")
    "thinsp": Some(" ")
    _: None
  end
end

## Decodes named and numeric (`&#NNN;` / `&#xHHH;`) HTML character references in `raw`.
fn decode_entities(raw: Text) : Text
  examples
    decode_entities("a &amp; b &lt; c &quot;d&quot; &#39;e&#39; &#x27;f&#x27;") ==
      "a & b < c \"d\" 'e' 'f'"
    decode_entities("plain text") == "plain text"
  end

  return raw if not raw.contains?("&")
  bs = raw.bytes
  n = bs.size
  var parts = []
  var last = 0
  var i = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 38
      var j = i + 1
      var found_semi = false
      while j < n and j - i <= 16
        bj = (bs.get(j) or 0).to_int
        if bj == 59
          found_semi = true
          break
        end
        break if ws_byte?(bj) or bj == 60 or bj == 38
        j += 1
      end
      if found_semi
        ent_name = slice_text(bs, i + 1, j)
        case lookup_entity(ent_name)
          Some(rep):
            if i > last
              parts = parts.append(slice_text(bs, last, i))
            end
            parts = parts.append(rep)
            i = j + 1
            last = i
          None: i += 1
        end
      else
        i += 1
      end
    else
      i += 1
    end
  end
  return raw if last == 0
  if last < n
    parts = parts.append(slice_text(bs, last, n))
  end
  parts.join("")
end

fn void_element?(tag: Text) : Bool
  case tag
    "area" | "base" | "br" | "col" | "embed" | "hr" | "img" | "input" | "link" | "meta" | "param" | "source" | "track" | "wbr": true
    _: false
  end
end

fn block_closes_p?(tag: Text) : Bool
  case tag
    "address" | "article" | "aside" | "blockquote" | "div" | "dl" | "fieldset" | "figcaption" | "figure" | "footer" | "form" | "h1" | "h2" | "h3" | "h4" | "h5" | "h6" | "header" | "hr" | "main" | "nav" | "ol" | "p" | "pre" | "section" | "table" | "ul": true
    _: false
  end
end

fn pop_until_tag(stack: List((Int, Text)), target: Text) : List((Int, Text))
  var idx = stack.size - 1
  while idx > 0
    (_, t) = stack.get(idx) or (0, "")
    if t == target
      return stack.take(idx)
    end
    idx -= 1
  end
  stack
end

fn pop_if_top(stack: List((Int, Text)), target: Text) : List((Int, Text))
  return stack if stack.size <= 1
  (_, top_tag) = stack.last or (0, "")
  if top_tag == target: stack.take(stack.size - 1) else: stack
end

fn auto_close_before_open(stack: List((Int, Text)), tag: Text) : List((Int, Text))
  var st = stack
  if block_closes_p?(tag)
    st = pop_if_top(st, "p")
  end
  if tag == "li"
    var idx = st.size - 1
    while idx > 0
      (_, t) = st.get(idx) or (0, "")
      break if t == "ul" or t == "ol"
      if t == "li"
        return st.take(idx)
      end
      idx -= 1
    end
  else if tag == "td" or tag == "th"
    var idx = st.size - 1
    while idx > 0
      (_, t) = st.get(idx) or (0, "")
      break if t == "tr" or t == "table" or t == "tbody" or t == "thead" or t == "tfoot"
      if t == "td" or t == "th"
        return st.take(idx)
      end
      idx -= 1
    end
  else if tag == "tr"
    var idx = st.size - 1
    while idx > 0
      (_, t) = st.get(idx) or (0, "")
      break if t == "table" or t == "tbody" or t == "thead" or t == "tfoot"
      if t == "tr"
        return st.take(idx)
      end
      idx -= 1
    end
  else if tag == "option"
    st = pop_if_top(st, "option")
  end
  st
end

fn find_raw_end(bs: Bytes, start: Int, n: Int, close_lower: Text) : Int
  cl_bs = close_lower.bytes
  cl_len = cl_bs.size
  var i = start
  while i + 2 + cl_len < n
    b0 = (bs.get(i) or 0).to_int
    b1 = (bs.get(i + 1) or 0).to_int
    if b0 == 60 and b1 == 47
      var matched = true
      var k = 0
      while k < cl_len
        cur = (bs.get(i + 2 + k) or 0).to_int
        low = if cur >= 65 and cur <= 90: cur + 32 else: cur
        exp = (cl_bs.get(k) or 0).to_int
        if low != exp
          matched = false
          break
        end
        k += 1
      end
      if matched
        after = (bs.get(i + 2 + cl_len) or 0).to_int
        if after == 62 or ws_byte?(after) or after == 47
          return i
        end
      end
    end
    i += 1
  end
  n
end

fn find_comment_end(bs: Bytes, start: Int, n: Int) : (Int, Int)
  var i = start
  while i + 2 < n
    b0 = (bs.get(i) or 0).to_int
    b1 = (bs.get(i + 1) or 0).to_int
    b2 = (bs.get(i + 2) or 0).to_int
    return (i, i + 3) if b0 == 45 and b1 == 45 and b2 == 62
    i += 1
  end
  (n, n)
end

fn find_byte(bs: Bytes, target: Int, start: Int, n: Int) : Int
  var i = start
  while i < n
    return i if (bs.get(i) or 0).to_int == target
    i += 1
  end
  n
end

fn skip_ws(bs: Bytes, start: Int, n: Int) : Int
  var i = start
  while i < n and ws_byte?((bs.get(i) or 0).to_int)
    i += 1
  end
  i
end

fn parse_attributes(bs: Bytes, start: Int, n: Int) : (List((Text, Text)), Bool, Int)
  var attrs = []
  var self_closing = false
  var i = start
  while i < n
    i = skip_ws(bs, i, n)
    break if i >= n
    cur = (bs.get(i) or 0).to_int
    if cur == 62
      i += 1
      break
    end
    if cur == 47
      if i + 1 < n and (bs.get(i + 1) or 0).to_int == 62
        self_closing = true
        i += 2
        break
      end
      i += 1
      continue
    end
    name_start = i
    while i < n and attr_name_char?((bs.get(i) or 0).to_int)
      i += 1
    end
    if i == name_start
      i += 1
      continue
    end
    aname = slice_text(bs, name_start, i).ascii_lowercase
    i = skip_ws(bs, i, n)
    if i < n and (bs.get(i) or 0).to_int == 61
      i += 1
      i = skip_ws(bs, i, n)
      if i < n
        q = (bs.get(i) or 0).to_int
        if q == 34 or q == 39
          i += 1
          val_start = i
          while i < n and (bs.get(i) or 0).to_int != q
            i += 1
          end
          aval = decode_entities(slice_text(bs, val_start, i))
          if i < n
            i += 1
          end
          attrs = attrs.append((aname, aval))
        else
          val_start = i
          while i < n and unquoted_val_char?((bs.get(i) or 0).to_int)
            i += 1
          end
          aval = decode_entities(slice_text(bs, val_start, i))
          attrs = attrs.append((aname, aval))
        end
      else
        attrs = attrs.append((aname, ""))
      end
    else
      attrs = attrs.append((aname, ""))
    end
  end
  (attrs, self_closing, i)
end

## Parses `html` into an arena `Dom.Document` using `default_max_bytes` and `default_max_nodes`.
fn parse(html: Text) : Dom.Document
  parse_with_limits(html, default_max_bytes, default_max_nodes)
end

## Parses `html` into a `Dom.Document`, bounding scanned input bytes and emitted nodes.
fn parse_with_limits(html: Text, max_bytes: Int, max_nodes: Int) : Dom.Document
  raw_bs = html.bytes
  n = if raw_bs.size > max_bytes: max_bytes else: raw_bs.size
  var doc = Dom.empty()
  var stack = [(doc.root, "#document")]
  var i = 0
  while i < n and doc.nodes.size < max_nodes
    b = (raw_bs.get(i) or 0).to_int
    if b == 60
      if i + 1 >= n
        (d_next, _) = Dom.add_text(doc, (stack.last or (0, "")).0, "<")
        doc = d_next
        break
      end
      b1 = (raw_bs.get(i + 1) or 0).to_int
      if b1 == 33
        # Comment or <!DOCTYPE ...>
        if i + 3 < n and
          (raw_bs.get(i + 2) or 0).to_int == 45 and
          (raw_bs.get(i + 3) or 0).to_int == 45
          (_, after_comment) = find_comment_end(raw_bs, i + 4, n)
          i = after_comment
        else
          gt = find_byte(raw_bs, 62, i + 2, n)
          i = if gt < n: gt + 1 else: n
        end
      else if b1 == 63
        # Processing instruction <?...?>
        gt = find_byte(raw_bs, 62, i + 2, n)
        i = if gt < n: gt + 1 else: n
      else if b1 == 47
        # Closing tag </tag>
        t_start = i + 2
        var j = t_start
        while j < n and tag_char?((raw_bs.get(j) or 0).to_int)
          j += 1
        end
        close_tag = slice_text(raw_bs, t_start, j).ascii_lowercase
        gt = find_byte(raw_bs, 62, j, n)
        i = if gt < n: gt + 1 else: n
        if not close_tag.empty?
          stack = pop_until_tag(stack, close_tag)
        end
      else if ascii_alpha?(b1)
        # Opening tag <tag ...>
        t_start = i + 1
        var j = t_start
        while j < n and tag_char?((raw_bs.get(j) or 0).to_int)
          j += 1
        end
        tag = slice_text(raw_bs, t_start, j).ascii_lowercase
        (attrs, self_closing, next_i) = parse_attributes(raw_bs, j, n)
        i = next_i
        stack = auto_close_before_open(stack, tag)
        parent_id = (stack.last or (0, "")).0
        (d_next, eid) = Dom.add_element(doc, parent_id, tag, attrs)
        doc = d_next
        if tag == "script" or tag == "style"
          if not self_closing
            raw_end = find_raw_end(raw_bs, i, n, tag)
            if raw_end > i
              raw_content = slice_text(raw_bs, i, raw_end)
              if doc.nodes.size < max_nodes
                (d_txt, _) = Dom.add_text(doc, eid, raw_content)
                doc = d_txt
              end
            end
            if raw_end < n
              gt = find_byte(raw_bs, 62, raw_end + 2, n)
              i = if gt < n: gt + 1 else: n
            else
              i = n
            end
          end
        else if not self_closing and not void_element?(tag)
          stack = stack.append((eid, tag))
        end
      else
        (d_next, _) = Dom.add_text(doc, (stack.last or (0, "")).0, "<")
        doc = d_next
        i += 1
      end
    else
      txt_start = i
      while i < n and (raw_bs.get(i) or 0).to_int != 60
        i += 1
      end
      raw_txt = decode_entities(slice_text(raw_bs, txt_start, i))
      if not raw_txt.empty?
        (d_next, _) = Dom.add_text(doc, (stack.last or (0, "")).0, raw_txt)
        doc = d_next
      end
    end
  end

  titles = Dom.find_by_tag(doc, "title")
  if titles.first is Some(tid)
    t_str = Dom.raw_text(doc, tid).words.join(" ")
    doc = Dom.set_title(doc, t_str)
  end
  doc
end

test "HTML parser handles real-world malformed tags, entities, tables, forms, and raw style/script"
  sample = """
    <!doctype html>
    <html>
      <head>
        <title>News &amp; Updates &#8212; Demo</title>
        <style>.box { color: red; } /* <p> ignored inside style */</style>
        <script>if (1 < 2) { alert('</p>'); }</script>
      </head>
      <body>
        <p>First para<p>Second para with <b>bold &amp; <i>nested</b> text</i>
        <ul><li>One<li>Two</ul>
        <table><tr><td>A<td>B<tr><td>C<td>D</table>
        <form action="/go" method=POST>
          <input type="text" name=q value='a &quot;b&quot;' required>
        </form>
      </body>
    </html>
    """
  doc = parse(sample)
  assert doc.title == "News & Updates — Demo"
  assert Dom.style_texts(doc) == [".box { color: red; } /* <p> ignored inside style */"]
  assert Dom.find_by_tag(doc, "p").size == 2
  assert Dom.find_by_tag(doc, "li").size == 2
  assert Dom.find_by_tag(doc, "tr").size == 2
  assert Dom.find_by_tag(doc, "td").size == 4
  fs = Dom.forms(doc)
  assert fs.size == 1
  f = fs.first or stop "form"
  c = f.controls.first or stop "control"
  assert c.name == "q"
  assert c.value == "a \"b\""
end
