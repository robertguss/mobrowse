## Forgiving byte-indexed HTML5 tokenizer, entity decoder, and DOM tree builder.
module Mobrowse.Html
expose default_max_bytes,
default_max_nodes,
trim_to_parse_window,
decode_entities,
parse,
parse_with_limits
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

void_tag_set = [
  "area",
  "base",
  "br",
  "col",
  "embed",
  "hr",
  "img",
  "input",
  "link",
  "meta",
  "param",
  "source",
  "track",
  "wbr"
]
  .to_set

block_closes_p_set = [
  "address",
  "article",
  "aside",
  "blockquote",
  "div",
  "dl",
  "fieldset",
  "figcaption",
  "figure",
  "footer",
  "form",
  "h1",
  "h2",
  "h3",
  "h4",
  "h5",
  "h6",
  "header",
  "hr",
  "main",
  "nav",
  "ol",
  "p",
  "pre",
  "section",
  "table",
  "ul"
]
  .to_set

fn void_element?(tag: Text) : Bool
  void_tag_set.has?(tag)
end

fn block_closes_p?(tag: Text) : Bool
  block_closes_p_set.has?(tag)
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

fn skip_ws(bs: Bytes, start: Int, n: Int) : Int
  var i = start
  while i < n and ws_byte?((bs.get(i) or 0).to_int)
    i += 1
  end
  i
end

fn parse_attributes_checked(bs: Bytes, start: Int, n: Int) : (List((Text, Text)), Bool, Int, Bool)
  var attrs = []
  var self_closing = false
  var closed? = false
  var i = start
  while i < n
    i = skip_ws(bs, i, n)
    break if i >= n
    cur = (bs.get(i) or 0).to_int
    if cur == 62
      closed? = true
      i += 1
      break
    end
    if cur == 47
      if i + 1 < n and (bs.get(i + 1) or 0).to_int == 62
        self_closing = true
        closed? = true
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
          var has_amp? = false
          while i < n
            vb = (bs.get(i) or 0).to_int
            break if vb == q
            if vb == 38
              has_amp? = true
            end
            i += 1
          end
          seg = slice_text(bs, val_start, i)
          aval = if has_amp?: decode_entities(seg) else: seg
          if i < n
            i += 1
          end
          attrs = attrs.append((aname, aval))
        else
          val_start = i
          var has_amp? = false
          while i < n
            vb = (bs.get(i) or 0).to_int
            break if not unquoted_val_char?(vb)
            if vb == 38
              has_amp? = true
            end
            i += 1
          end
          seg = slice_text(bs, val_start, i)
          aval = if has_amp?: decode_entities(seg) else: seg
          attrs = attrs.append((aname, aval))
        end
      else
        attrs = attrs.append((aname, ""))
      end
    else
      attrs = attrs.append((aname, ""))
    end
  end
  (attrs, self_closing, i, closed?)
end

fn all_tag_chars?(s: Text) : Bool
  bs = s.bytes
  n = bs.size
  return false if n == 0
  var k = 0
  while k < n
    return false if not tag_char?((bs.get(k) or 0).to_int)
    k += 1
  end
  true
end

fn parse_double_quoted_head(head: Text) : Option((Text, List((Text, Text)), Bool))
  qparts = head.split("\"")
  qn = qparts.size
  return None if qn < 3 or qn % 2 == 0

  first_seg = qparts.get(0) or ""
  first_ws = first_seg.words
  return None if first_ws.size < 2
  raw_tag = (first_ws.first or "").ascii_lowercase
  return None if not all_tag_chars?(raw_tag)

  var attrs = []
  var wi = 1
  while wi + 1 < first_ws.size
    bw = first_ws.get(wi) or ""
    return None if bw.contains?("=") or bw.contains?("/")
    attrs = attrs.append((bw.ascii_lowercase, ""))
    wi += 1
  end
  last0 = first_ws.get(first_ws.size - 1) or ""
  return None if not last0.ends_with?("=")
  k0 = (last0.drop_suffix("=") or "").ascii_lowercase
  return None if k0.empty? or k0.contains?("=") or k0.contains?("/")
  v0_raw = qparts.get(1) or ""
  v0 = if v0_raw.contains?("&"): decode_entities(v0_raw) else: v0_raw
  attrs = attrs.append((k0, v0))

  var qi = 2
  while qi + 1 < qn
    mid = qparts.get(qi) or ""
    mws = mid.words
    return None if mws.empty?
    var mj = 0
    while mj + 1 < mws.size
      bw = mws.get(mj) or ""
      return None if bw.contains?("=") or bw.contains?("/")
      attrs = attrs.append((bw.ascii_lowercase, ""))
      mj += 1
    end
    mlast = mws.get(mws.size - 1) or ""
    return None if not mlast.ends_with?("=")
    mk = (mlast.drop_suffix("=") or "").ascii_lowercase
    return None if mk.empty? or mk.contains?("=") or mk.contains?("/")
    mv_raw = qparts.get(qi + 1) or ""
    mv = if mv_raw.contains?("&"): decode_entities(mv_raw) else: mv_raw
    attrs = attrs.append((mk, mv))
    qi += 2
  end

  tail = (qparts.get(qn - 1) or "").trim
  return None if tail.contains?("=")
  var sc? = false
  clean_tail = if tail.ends_with?("/")
    sc? = true
    (tail.drop_suffix("/") or tail).trim_end
  else
    tail
  end
  if not clean_tail.empty?
    for bw in clean_tail.words
      return None if bw.contains?("/")
      attrs = attrs.append((bw.ascii_lowercase, ""))
    end
  end
  Some((raw_tag, attrs, sc?))
end

fn split_first_gt(s: Text) : Option((Text, Text))
  return None if not s.contains?(">")
  parts = s.split(">")
  head = parts.get(0) or ""
  after = if parts.size == 2: (parts.get(1) or "") else: parts.drop(1).join(">")
  Some((head, after))
end

fn raw_end_after(chunk: Text, cl_bs: Bytes) : Option(Text)
  bs = chunk.bytes
  cl_len = cl_bs.size
  return None if bs.size < 1 + cl_len
  return None if (bs.get(0) or 0).to_int != 47
  var k = 0
  while k < cl_len
    cur = (bs.get(1 + k) or 0).to_int
    low = if cur >= 65 and cur <= 90: cur + 32 else: cur
    return None if low != (cl_bs.get(k) or 0).to_int
    k += 1
  end
  if 1 + cl_len == bs.size
    return Some("")
  end
  after = (bs.get(1 + cl_len) or 0).to_int
  return None if not (
    after == 62 or
      after == 32 or
      after == 9 or
      after == 10 or
      after == 13 or
      after == 12 or
      after == 47
  )
  rest = slice_text(bs, 1 + cl_len, bs.size)
  if split_first_gt(rest) is Some((_, tail))
    Some(tail)
  else
    Some("")
  end
end

## Parses `html` into an arena `Dom.Document` using `default_max_bytes` and `default_max_nodes`.
fn parse(html: Text) : Dom.Document
  parse_with_limits(html, default_max_bytes, default_max_nodes)
end

ignore_ws_parent_set = [
  "#document",
  "html",
  "head",
  "table",
  "thead",
  "tbody",
  "tfoot",
  "tr",
  "ul",
  "ol",
  "dl",
  "select",
  "colgroup"
]
  .to_set

fn ignore_ws_parent?(tag: Text) : Bool
  ignore_ws_parent_set.has?(tag)
end

fn inline_js_script_attrs?(attrs: List((Text, Text))) : Bool
  var has_src? = false
  var ok_type? = true
  for (k, v) in attrs
    if k == "src"
      has_src? = true
      break
    else if k == "type"
      low = (v.trim.ascii_lowercase.split(";").first or "").trim
      ok_type? = low.empty? or
        low == "text/javascript" or
        low == "application/javascript" or
        low == "text/ecmascript" or
        low == "application/ecmascript"
    end
  end
  not has_src? and ok_type?
end

## Safely truncates `html` to at most `max_bytes` UTF-8 bytes without splitting a multi-byte scalar.
fn trim_to_parse_window(html: Text, max_bytes: Int) : Text
  return "" if max_bytes <= 0
  raw_bs = html.bytes
  return html if raw_bs.size <= max_bytes
  var lim = max_bytes
  var decoded = ""
  while lim > 0
    case raw_bs.slice(0, lim).decode_utf8
      Some(t):
        decoded = t
        break
      None: lim -= 1
    end
  end
  decoded
end

## Parses `html` into a `Dom.Document`, bounding scanned input bytes and emitted nodes.
fn parse_with_limits(html: Text, max_bytes: Int, max_nodes: Int) : Dom.Document
  bounded_html = trim_to_parse_window(html, max_bytes)
  chunks = bounded_html.split("<")
  chunks_n = chunks.size

  var nodes = [Dom.Node(id: 0, kind: Dom.NodeDocument, parent: None, children: [])]
  var child_edges = []
  var stack = [(0, "#document")]
  var title_nid = None

  lead = chunks.get(0) or ""
  if not lead.empty? and nodes.size < max_nodes
    (pid, ptag) = stack.last or (0, "")
    if lead.trim.empty?
      if not ignore_ws_parent?(ptag)
        ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code": lead else: " "
        nid = nodes.size
        nodes = nodes.append(
          Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
        )
        child_edges = child_edges.append((pid, nid))
      end
    else
      raw_txt = if lead.contains?("&"): decode_entities(lead) else: lead
      if not raw_txt.empty?
        nid = nodes.size
        nodes = nodes.append(
          Dom.Node(id: nid, kind: Dom.NodeText(text: raw_txt), parent: Some(pid), children: [])
        )
        child_edges = child_edges.append((pid, nid))
      end
    end
  end

  var ci = 1
  while ci < chunks_n and nodes.size < max_nodes
    ch = chunks.get(ci) or ""
    ci += 1
    if ch.empty?
      (pid, _) = stack.last or (0, "")
      nid = nodes.size
      nodes = nodes.append(
        Dom.Node(id: nid, kind: Dom.NodeText(text: "<"), parent: Some(pid), children: [])
      )
      child_edges = child_edges.append((pid, nid))
      continue
    end

    if ch.starts_with?("!")
      var after_txt = ""
      if ch.starts_with?("!--")
        var cur_c = ch.drop_prefix("!--") or ""
        while not cur_c.contains?("-->") and ci < chunks_n
          cur_c = chunks.get(ci) or ""
          ci += 1
        end
        if cur_c.contains?("-->")
          after_txt = cur_c.split("-->").drop(1).join("-->")
        end
      else if split_first_gt(ch) is Some((_, after))
        after_txt = after
      end
      if not after_txt.empty? and nodes.size < max_nodes
        (pid, ptag) = stack.last or (0, "")
        if after_txt.trim.empty?
          if not ignore_ws_parent?(ptag)
            ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code"
              after_txt
            else
              " "
            end
            nid = nodes.size
            nodes = nodes.append(
              Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
            )
            child_edges = child_edges.append((pid, nid))
          end
        else
          raw_txt = if after_txt.contains?("&"): decode_entities(after_txt) else: after_txt
          if not raw_txt.empty?
            nid = nodes.size
            nodes = nodes.append(
              Dom.Node(id: nid, kind: Dom.NodeText(text: raw_txt), parent: Some(pid), children: [])
            )
            child_edges = child_edges.append((pid, nid))
          end
        end
      end
    else if ch.starts_with?("?")
      if split_first_gt(ch) is Some((_, after_txt))
        if not after_txt.empty? and nodes.size < max_nodes
          (pid, ptag) = stack.last or (0, "")
          if after_txt.trim.empty?
            if not ignore_ws_parent?(ptag)
              ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code"
                after_txt
              else
                " "
              end
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
              )
              child_edges = child_edges.append((pid, nid))
            end
          else
            raw_txt = if after_txt.contains?("&"): decode_entities(after_txt) else: after_txt
            if not raw_txt.empty?
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(
                  id: nid,
                  kind: Dom.NodeText(text: raw_txt),
                  parent: Some(pid),
                  children: []
                )
              )
              child_edges = child_edges.append((pid, nid))
            end
          end
        end
      end
    else if ch.starts_with?("/")
      if split_first_gt(ch) is Some((head, after_txt))
        raw_close = (head.drop_prefix("/") or "").trim_start
        close_tag = if not raw_close.empty?
          tok = raw_close.words.first or raw_close
          cand = (tok.drop_suffix("/") or tok).ascii_lowercase
          if all_tag_chars?(cand)
            cand
          else
            hbs = raw_close.bytes
            var j = 0
            while j < hbs.size and tag_char?((hbs.get(j) or 0).to_int)
              j += 1
            end
            slice_text(hbs, 0, j).ascii_lowercase
          end
        else
          ""
        end
        if not close_tag.empty?
          stack = pop_until_tag(stack, close_tag)
        end
        if not after_txt.empty? and nodes.size < max_nodes
          (pid, ptag) = stack.last or (0, "")
          if after_txt.trim.empty?
            if not ignore_ws_parent?(ptag)
              ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code"
                after_txt
              else
                " "
              end
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
              )
              child_edges = child_edges.append((pid, nid))
            end
          else
            raw_txt = if after_txt.contains?("&"): decode_entities(after_txt) else: after_txt
            if not raw_txt.empty?
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(
                  id: nid,
                  kind: Dom.NodeText(text: raw_txt),
                  parent: Some(pid),
                  children: []
                )
              )
              child_edges = child_edges.append((pid, nid))
            end
          end
        end
      end
    else
      b0 = (ch.bytes.get(0) or 0).to_int
      if ascii_alpha?(b0)
        var tag = ""
        var attrs = []
        var self_closing = false
        var after = ""
        var fast_done? = false
        if split_first_gt(ch) is Some((head, tail))
          if not head.contains?("'")
            if not head.contains?("=") and not head.contains?("\"")
              var clean_head = head.trim
              var sc? = false
              if clean_head.ends_with?("/")
                sc? = true
                clean_head = (clean_head.drop_suffix("/") or clean_head).trim_end
              end
              ws = clean_head.words
              if ws.size == 1
                raw_t = (ws.first or "").ascii_lowercase
                if all_tag_chars?(raw_t)
                  tag = raw_t
                  self_closing = sc?
                  after = tail
                  fast_done? = true
                end
              else if ws.size > 1
                raw_t = (ws.first or "").ascii_lowercase
                if all_tag_chars?(raw_t)
                  var bool_ok? = true
                  var b_attrs = []
                  for bw in ws.drop(1)
                    if bw.contains?("/")
                      bool_ok? = false
                      break
                    end
                    b_attrs = b_attrs.append((bw.ascii_lowercase, ""))
                  end
                  if bool_ok?
                    tag = raw_t
                    attrs = b_attrs
                    self_closing = sc?
                    after = tail
                    fast_done? = true
                  end
                end
              end
            else if parse_double_quoted_head(head) is Some((dq_tag, dq_attrs, dq_sc))
              tag = dq_tag
              attrs = dq_attrs
              self_closing = dq_sc
              after = tail
              fast_done? = true
            end
          end
        end
        if not fast_done?
          var work_ch = ch
          while true
            wbs = work_ch.bytes
            var j = 0
            while j < wbs.size and tag_char?((wbs.get(j) or 0).to_int)
              j += 1
            end
            tag = slice_text(wbs, 0, j).ascii_lowercase
            (pa, sc, next_i, closed?) = parse_attributes_checked(wbs, j, wbs.size)
            attrs = pa
            self_closing = sc
            if closed? or ci >= chunks_n
              after = slice_text(wbs, next_i, wbs.size)
              break
            end
            work_ch = "#{work_ch}<#{chunks.get(ci) or ""}"
            ci += 1
          end
        end

        stack = auto_close_before_open(stack, tag)
        parent_id = (stack.last or (0, "")).0
        eid = nodes.size
        nodes = nodes.append(
          Dom.Node(
            id: eid,
            kind: Dom.NodeElement(tag: tag, attrs: attrs),
            parent: Some(parent_id),
            children: []
          )
        )
        child_edges = child_edges.append((parent_id, eid))
        if tag == "title" and title_nid is None
          title_nid = Some(eid)
        end

        var trail_text = ""
        if tag == "script" or tag == "style"
          if not self_closing
            is_style? = tag == "style"
            keep_raw? = is_style? or inline_js_script_attrs?(attrs)
            cl_bs = tag.bytes
            var style_parts = if keep_raw? and not after.empty?: [after] else: []
            var raw_len = if keep_raw?: after.byte_count else: 0
            var end_after = ""
            var found_close? = false
            while ci < chunks_n
              c_nxt = chunks.get(ci) or ""
              ci += 1
              if raw_end_after(c_nxt, cl_bs) is Some(rem)
                end_after = rem
                found_close? = true
                break
              end
              if keep_raw? and (is_style? or raw_len <= 32768)
                style_parts = style_parts.append("<#{c_nxt}")
                raw_len = raw_len + 1 + c_nxt.byte_count
              end
            end
            if keep_raw? and (is_style? or raw_len <= 32768) and
              not style_parts.empty? and
              nodes.size < max_nodes
              tid = nodes.size
              nodes = nodes.append(
                Dom.Node(
                  id: tid,
                  kind: Dom.NodeText(text: style_parts.join("")),
                  parent: Some(eid),
                  children: []
                )
              )
              child_edges = child_edges.append((eid, tid))
            end
            if found_close?
              trail_text = end_after
            end
          else
            trail_text = after
          end
        else
          if not self_closing and not void_element?(tag)
            stack = stack.append((eid, tag))
          end
          trail_text = after
        end

        if not trail_text.empty? and nodes.size < max_nodes
          (pid, ptag) = stack.last or (0, "")
          if trail_text.trim.empty?
            if not ignore_ws_parent?(ptag)
              ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code"
                trail_text
              else
                " "
              end
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
              )
              child_edges = child_edges.append((pid, nid))
            end
          else
            raw_txt = if trail_text.contains?("&"): decode_entities(trail_text) else: trail_text
            if not raw_txt.empty?
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(
                  id: nid,
                  kind: Dom.NodeText(text: raw_txt),
                  parent: Some(pid),
                  children: []
                )
              )
              child_edges = child_edges.append((pid, nid))
            end
          end
        end
      else
        lit_txt = "<#{ch}"
        if nodes.size < max_nodes
          (pid, ptag) = stack.last or (0, "")
          if lit_txt.trim.empty?
            if not ignore_ws_parent?(ptag)
              ws_txt = if ptag == "pre" or ptag == "textarea" or ptag == "code"
                lit_txt
              else
                " "
              end
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(id: nid, kind: Dom.NodeText(text: ws_txt), parent: Some(pid), children: [])
              )
              child_edges = child_edges.append((pid, nid))
            end
          else
            raw_txt = if lit_txt.contains?("&"): decode_entities(lit_txt) else: lit_txt
            if not raw_txt.empty?
              nid = nodes.size
              nodes = nodes.append(
                Dom.Node(
                  id: nid,
                  kind: Dom.NodeText(text: raw_txt),
                  parent: Some(pid),
                  children: []
                )
              )
              child_edges = child_edges.append((pid, nid))
            end
          end
        end
      end
    end
  end

  var grouped = {}
  for (pid, cid) in child_edges
    kids0 = grouped.get(pid) or []
    grouped = grouped.set(pid, kids0.append(cid))
  end
  n_cnt = nodes.size
  var final_nodes = []
  var k = 0
  while k < n_cnt
    node_k = nodes.get(k) or Dom.Node(id: k, kind: Dom.NodeDocument, parent: None, children: [])
    kids = grouped.get(k) or []
    final_nodes = final_nodes.append(
      Dom.Node(id: node_k.id, kind: node_k.kind, parent: node_k.parent, children: kids)
    )
    k += 1
  end

  var title_str = ""
  if title_nid is Some(tid)
    if final_nodes.get(tid) is Some(tn)
      var tparts = []
      for tcid in tn.children
        if final_nodes.get(tcid) is Some(cn)
          case cn.kind
            Dom.NodeText(text: txt): tparts = tparts.append(txt)
            Dom.NodeElement(tag: _, attrs: _) | Dom.NodeDocument | Dom.NodeComment(text: _): Unit
          end
        end
      end
      title_str = tparts.join("").words.join(" ")
    end
  end
  Dom.Document(root: 0, nodes: final_nodes, title: title_str)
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
  assert Dom.script_texts(doc).map(fn(p) p.1 end) == ["if (1 < 2) { alert('</p>'); }"]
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
  assert trim_to_parse_window("ab—cd", 3) == "ab"
  assert trim_to_parse_window("ab—cd", 5) == "ab—"
  assert trim_to_parse_window("hello", 0) == ""
end
