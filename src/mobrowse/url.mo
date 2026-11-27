## URL parsing, relative reference resolution, form encoding, and lossy UTF-8 decoding.
module Mobrowse.Url
expose Url(..),
parse,
resolve,
to_text,
to_request_url,
path_and_query,
origin,
effective_port,
percent_encode,
encode_form,
lossy_utf8

## Parsed HTTP, HTTPS, or internal `about:` URL.
struct Url
  scheme: Text
  host: Text
  port: Option(Int)
  path: Text
  query: Text
  fragment: Text
end

fn slice_text(bs: Bytes, from: Int, to: Int) : Text
  return "" if to <= from
  bs.slice(from, to).decode_utf8 or ""
end

fn find_byte_from(bs: Bytes, target: Int, start: Int) : Option(Int)
  var i = start
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    return Some(i) if b == target
    i += 1
  end
  None
end

fn find_first_any3(bs: Bytes, start: Int, a: Int, b: Int, c: Int) : Option(Int)
  var i = start
  while i < bs.size
    cur = (bs.get(i) or 0).to_int
    return Some(i) if cur == a or cur == b or cur == c
    i += 1
  end
  None
end

fn find_first_any2(bs: Bytes, start: Int, a: Int, b: Int) : Option(Int)
  var i = start
  while i < bs.size
    cur = (bs.get(i) or 0).to_int
    return Some(i) if cur == a or cur == b
    i += 1
  end
  None
end

fn find_last_byte(bs: Bytes, target: Int) : Option(Int)
  var i = bs.size - 1
  while i >= 0
    cur = (bs.get(i) or 0).to_int
    return Some(i) if cur == target
    i -= 1
  end
  None
end

fn split_scheme_prefix(s: Text) : Option((Text, Int))
  bs = s.bytes
  var i = 0
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    if b == 58
      return None if i == 0
      scheme = slice_text(bs, 0, i).ascii_lowercase
      return Some((scheme, i))
    end
    alpha = (b >= 97 and b <= 122) or (b >= 65 and b <= 90)
    digit = b >= 48 and b <= 57
    extra = b == 43 or b == 45 or b == 46
    return None if not (alpha or (i > 0 and (digit or extra)))
    i += 1
  end
  None
end

fn parse_port(port_str: Text) : Result(Int, Text)
  return Error("empty port") if port_str.empty?
  case port_str.to_int
    Some(p) if p >= 1 and p <= 65535: Ok(p)
    Some(_): Error("port out of range: #{port_str}")
    None: Error("invalid port: #{port_str}")
  end
end

fn parse_authority(auth: Text) : Result((Text, Option(Int)), Text)
  return Error("missing host in URL") if auth.empty?
  # Strip optional userinfo@
  host_part = case auth.bytes.size
    0: ""
    _:
      case find_last_byte(auth.bytes, 64)
        Some(at_idx): slice_text(auth.bytes, at_idx + 1, auth.bytes.size)
        None: auth
      end
  end
  return Error("missing host in URL") if host_part.empty?
  bs = host_part.bytes
  first = (bs.get(0) or 0).to_int
  if first == 91
    close_idx = try find_byte_from(bs, 93, 1).or_fail("unclosed IPv6 host in URL")
    host = slice_text(bs, 0, close_idx + 1).ascii_lowercase
    if close_idx + 1 == bs.size
      return Ok((host, None))
    end
    next_b = (bs.get(close_idx + 1) or 0).to_int
    return Error("invalid authority after IPv6 host") if next_b != 58
    p = try parse_port(slice_text(bs, close_idx + 2, bs.size))
    return Ok((host, Some(p)))
  end
  case find_last_byte(bs, 58)
    Some(colon_idx):
      h = slice_text(bs, 0, colon_idx).ascii_lowercase
      return Error("missing host in URL") if h.empty?
      p = try parse_port(slice_text(bs, colon_idx + 1, bs.size))
      Ok((h, Some(p)))
    None: Ok((host_part.ascii_lowercase, None))
  end
end

fn split_query_and_fragment(raw: Text) : (Text, Text, Text)
  bs = raw.bytes
  hash_idx = find_byte_from(bs, 35, 0)
  (before_frag, frag) = case hash_idx
    Some(hi): (slice_text(bs, 0, hi), slice_text(bs, hi + 1, bs.size))
    None: (raw, "")
  end
  bfs = before_frag.bytes
  q_idx = find_byte_from(bfs, 63, 0)
  case q_idx
    Some(qi): (slice_text(bfs, 0, qi), slice_text(bfs, qi + 1, bfs.size), frag)
    None: (before_frag, "", frag)
  end
end

## Normalizes `.` and `..` path segments, preserving leading `/` and directory trailing `/`.
fn normalize_path(raw: Text) : Text
  examples
    normalize_path("/a/b/../c/./d") == "/a/c/d"
    normalize_path("/../../x/") == "/x/"
    normalize_path("") == "/"
  end

  return "/" if raw.empty?
  trailing_slash? = raw.ends_with?("/") or
    raw == "." or
    raw == ".." or
    raw.ends_with?("/.") or
    raw.ends_with?("/..")
  segs = raw.split("/")
  var stack = []
  for seg in segs
    if seg.empty? or seg == "."
      Unit
    else if seg == ".."
      if not stack.empty?
        stack = stack.take(stack.size - 1)
      end
    else
      stack = stack.append(seg)
    end
  end
  return "/" if stack.empty?
  joined = "/#{stack.join("/")}"
  if trailing_slash?: "#{joined}/" else: joined
end

## Parses an absolute `http://`, `https://`, or `about:` URL.
fn parse(raw: Text) : Result(Url, Text)
  examples
    parse("https://Example.COM:8443/a/b?x=1#top").is_ok?
    parse("about:mobrowse") ==
      Ok(Url(scheme: "about", host: "mobrowse", port: None, path: "", query: "", fragment: ""))
  end

  trimmed = raw.trim
  return Error("empty URL") if trimmed.empty?

  case split_scheme_prefix(trimmed)
    Some((scheme, colon_idx)):
      bs = trimmed.bytes
      if scheme == "about"
        rest = slice_text(bs, colon_idx + 1, bs.size)
        (page, query, frag) = split_query_and_fragment(rest)
        return Error("empty about target") if page.empty?
        return Ok(
          Url(
            scheme: "about",
            host: page.ascii_lowercase,
            port: None,
            path: "",
            query: query,
            fragment: frag
          )
        )
      end
      return Error("unsupported URL scheme: #{scheme}") if scheme != "http" and scheme != "https"
      after_colon = slice_text(bs, colon_idx + 1, bs.size)
      return Error("expected :// in URL") if not after_colon.starts_with?("//")
      rest = slice_text(after_colon.bytes, 2, after_colon.bytes.size)
      (before_qf, query, frag) = split_query_and_fragment(rest)
      bqs = before_qf.bytes
      slash_idx = find_byte_from(bqs, 47, 0)
      (auth, raw_path) = case slash_idx
        Some(si): (slice_text(bqs, 0, si), slice_text(bqs, si, bqs.size))
        None: (before_qf, "/")
      end
      (host, port) = try parse_authority(auth)
      norm_path = normalize_path(raw_path)
      Ok(Url(scheme: scheme, host: host, port: port, path: norm_path, query: query, fragment: frag))
    None: Error("URL must start with http://, https://, or about:")
  end
end

fn is_ok?(res: Result(Url, Text)) : Bool
  case res
    Ok(_): true
    Error(_): false
  end
end

fn base_directory(path: Text) : Text
  return "/" if path.empty?
  case find_last_byte(path.bytes, 47)
    Some(idx): slice_text(path.bytes, 0, idx + 1)
    None: "/"
  end
end

## Resolves a possibly relative `href` against `base`.
fn resolve(base: Url, href: Text) : Result(Url, Text)
  examples
    resolve(
      Url(
        scheme: "https",
        host: "example.com",
        port: None,
        path: "/a/b/c.html",
        query: "k=1",
        fragment: ""
      ),
      "../d?x=2#h"
    ) ==
      Ok(
        Url(
          scheme: "https",
          host: "example.com",
          port: None,
          path: "/a/d",
          query: "x=2",
          fragment: "h"
        )
      )
    resolve(
      Url(scheme: "https", host: "example.com", port: None, path: "/a/b", query: "", fragment: ""),
      "//cdn.example.com/app.css"
    ) ==
      Ok(
        Url(
          scheme: "https",
          host: "cdn.example.com",
          port: None,
          path: "/app.css",
          query: "",
          fragment: ""
        )
      )
  end

  trimmed = href.trim
  if trimmed.empty?
    return Ok(
      Url(
        scheme: base.scheme,
        host: base.host,
        port: base.port,
        path: base.path,
        query: base.query,
        fragment: ""
      )
    )
  end

  if trimmed.starts_with?("#")
    frag = slice_text(trimmed.bytes, 1, trimmed.bytes.size)
    return Ok(
      Url(
        scheme: base.scheme,
        host: base.host,
        port: base.port,
        path: base.path,
        query: base.query,
        fragment: frag
      )
    )
  end

  if split_scheme_prefix(trimmed) is Some(_)
    return parse(trimmed)
  end

  if trimmed.starts_with?("//")
    proto = if base.scheme == "about": "https" else: base.scheme
    return parse("#{proto}:#{trimmed}")
  end

  return Error("cannot resolve relative reference against about:#{base.host}") if base.scheme ==
    "about"

  (raw_path, query, frag) = split_query_and_fragment(trimmed)
  if raw_path.empty?
    return Ok(
      Url(
        scheme: base.scheme,
        host: base.host,
        port: base.port,
        path: base.path,
        query: query,
        fragment: frag
      )
    )
  end

  resolved_path = if raw_path.starts_with?("/")
    normalize_path(raw_path)
  else
    normalize_path("#{base_directory(base.path)}#{raw_path}")
  end
  Ok(
    Url(
      scheme: base.scheme,
      host: base.host,
      port: base.port,
      path: resolved_path,
      query: query,
      fragment: frag
    )
  )
end

## Returns the TCP port implied by `url`.
fn effective_port(url: Url) : Int
  case url.port
    Some(p): p
    None: if url.scheme == "https": 443 else: 80
  end
end

## Returns `scheme://host[:port]` (or `about:<target>`).
fn origin(url: Url) : Text
  return "about:#{url.host}" if url.scheme == "about"
  default_port = if url.scheme == "https": 443 else: 80
  case url.port
    Some(p) if p != default_port: "#{url.scheme}://#{url.host}:#{p}"
    Some(_): "#{url.scheme}://#{url.host}"
    None: "#{url.scheme}://#{url.host}"
  end
end

## Returns `/path` or `/path?query`.
fn path_and_query(url: Url) : Text
  p = if url.path.empty?: "/" else: url.path
  if url.query.empty?: p else: "#{p}?#{url.query}"
end

## Serializes `url` without its `#fragment` for HTTP requests.
fn to_request_url(url: Url) : Text
  return "about:#{url.host}" if url.scheme == "about"
  "#{origin(url)}#{path_and_query(url)}"
end

## Formats `url` as a full URL string.
fn to_text(url: Url) : Text
  base = to_request_url(url)
  hash = "#"
  if url.fragment.empty?
    base
  else
    "#{base}#{hash}#{url.fragment}"
  end
end

fn hex_upper_digit(n: Int) : Text
  if n == 0
    "0"
  else if n == 1
    "1"
  else if n == 2
    "2"
  else if n == 3
    "3"
  else if n == 4
    "4"
  else if n == 5
    "5"
  else if n == 6
    "6"
  else if n == 7
    "7"
  else if n == 8
    "8"
  else if n == 9
    "9"
  else if n == 10
    "A"
  else if n == 11
    "B"
  else if n == 12
    "C"
  else if n == 13
    "D"
  else if n == 14
    "E"
  else
    "F"
  end
end

fn unreserved_byte?(b: Int) : Bool
  (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or (b >= 48 and b <= 57) or
    b == 45 or
    b == 46 or
    b == 95 or
    b == 126
end

## Percent-encodes `s` per RFC 3986 unreserved characters.
fn percent_encode(s: Text) : Text
  examples
    percent_encode("hello world!") == "hello%20world%21"
    percent_encode("abc-._~123") == "abc-._~123"
  end

  promise "percent-encoded text has byte length at least input byte length"
    result.byte_count >= s.byte_count
  end

  bs = s.bytes
  var parts = []
  var i = 0
  while i < bs.size
    b = (bs.get(i) or 0).to_int
    if unreserved_byte?(b)
      ch = b.to_char or '_'
      parts = parts.append(ch.to_text)
    else
      hi = hex_upper_digit(b.floor_div(16))
      lo = hex_upper_digit(b.floor_mod(16))
      parts = parts.append("%#{hi}#{lo}")
    end
    i += 1
  end
  parts.join("")
end

## Encodes `(name, value)` form fields as `application/x-www-form-urlencoded`.
fn encode_form(pairs: List((Text, Text))) : Text
  examples
    encode_form([("q", "hello world"), ("p", "1")]) == "q=hello%20world&p=1"
  end

  pairs.map(fn(p) "#{percent_encode(p.0)}=#{percent_encode(p.1)}" end).join("&")
end

## Decodes UTF-8 bytes when valid, or replaces invalid byte runs with ISO-8859-1 / U+FFFD safely.
fn lossy_utf8(data: Bytes) : Text
  examples
    lossy_utf8("hello".bytes) == "hello"
  end

  case data.decode_utf8
    Some(t): return t
    None: Unit
  end
  n = data.size
  var chars = []
  var i = 0
  while i < n
    b0 = (data.get(i) or 0).to_int
    if b0 < 128
      chars = chars.append(b0.to_char or '\u{FFFD}')
      i += 1
    else if b0 >= 194 and b0 <= 223 and i + 1 < n
      b1 = (data.get(i + 1) or 0).to_int
      if b1 >= 128 and b1 <= 191
        cp = (b0 - 192) * 64 + (b1 - 128)
        chars = chars.append(cp.to_char or '\u{FFFD}')
        i += 2
      else
        chars = chars.append(b0.to_char or '\u{FFFD}')
        i += 1
      end
    else if b0 >= 224 and b0 <= 239 and i + 2 < n
      b1 = (data.get(i + 1) or 0).to_int
      b2 = (data.get(i + 2) or 0).to_int
      if b1 >= 128 and b1 <= 191 and b2 >= 128 and b2 <= 191
        cp = (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128)
        if cp >= 2048 and (cp < 0xD800 or cp > 0xDFFF)
          chars = chars.append(cp.to_char or '\u{FFFD}')
          i += 3
        else
          chars = chars.append('\u{FFFD}')
          i += 1
        end
      else
        chars = chars.append('\u{FFFD}')
        i += 1
      end
    else if b0 >= 240 and b0 <= 244 and i + 3 < n
      b1 = (data.get(i + 1) or 0).to_int
      b2 = (data.get(i + 2) or 0).to_int
      b3 = (data.get(i + 3) or 0).to_int
      if b1 >= 128 and b1 <= 191 and b2 >= 128 and b2 <= 191 and b3 >= 128 and b3 <= 191
        cp = (b0 - 240) * 262144 + (b1 - 128) * 4096 + (b2 - 128) * 64 + (b3 - 128)
        if cp >= 65536 and cp <= 0x10FFFF
          chars = chars.append(cp.to_char or '\u{FFFD}')
          i += 4
        else
          chars = chars.append('\u{FFFD}')
          i += 1
        end
      else
        chars = chars.append('\u{FFFD}')
        i += 1
      end
    else
      chars = chars.append(b0.to_char or '\u{FFFD}')
      i += 1
    end
  end
  Text.from_chars(chars)
end

test "URL parsing and relative resolution"
  base = parse("https://news.ycombinator.com/news?p=1")
  assert base is Ok(u)
  assert origin(u) == "https://news.ycombinator.com"
  assert path_and_query(u) == "/news?p=1"
  assert effective_port(u) == 443

  assert resolve(u, "item?id=42") ==
    Ok(
      Url(
        scheme: "https",
        host: "news.ycombinator.com",
        port: None,
        path: "/item",
        query: "id=42",
        fragment: ""
      )
    )
  assert resolve(u, "/newest") ==
    Ok(
      Url(
        scheme: "https",
        host: "news.ycombinator.com",
        port: None,
        path: "/newest",
        query: "",
        fragment: ""
      )
    )
  assert resolve(u, "#comments") ==
    Ok(
      Url(
        scheme: "https",
        host: "news.ycombinator.com",
        port: None,
        path: "/news",
        query: "p=1",
        fragment: "comments"
      )
    )
  assert resolve(u, "https://example.com:8080/a/../b") ==
    Ok(
      Url(
        scheme: "https",
        host: "example.com",
        port: Some(8080),
        path: "/b",
        query: "",
        fragment: ""
      )
    )
  assert to_text(
    Url(
      scheme: "http",
      host: "localhost",
      port: Some(8080),
      path: "/login",
      query: "next=/",
      fragment: "f"
    )
  ) ==
    "http://localhost:8080/login?next=/#f"
end

test "lossy UTF-8 preserves valid text and recovers stray ISO-8859-1 bytes"
  raw = Bytes.from_list([72.to_byte or stop "b", 233.to_byte or stop "b", 108.to_byte or stop "b"])
  assert lossy_utf8(raw) == "Hél"
end
