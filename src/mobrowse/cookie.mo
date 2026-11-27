## RFC 6265-inspired HTTP cookie jar with domain/path scoping and Secure/HttpOnly tracking.
module Mobrowse.Cookie
expose StoredCookie(..), CookieJar(..), empty, absorb_headers, header_for, get, size
use Mobrowse.Url

## One stored HTTP cookie in a browser cookie jar.
struct StoredCookie
  name: Text
  value: Text
  domain: Text
  path: Text
  host_only?: Bool
  secure?: Bool
  http_only?: Bool
end

## Immutable collection of stored cookies.
struct CookieJar
  cookies: List(StoredCookie)
end

## Creates an empty cookie jar.
fn empty() : CookieJar
  CookieJar(cookies: [])
end

## Returns the number of cookies currently in `jar`.
fn size(jar: CookieJar) : Int
  jar.cookies.size
end

fn default_cookie_path(url_path: Text) : Text
  return "/" if url_path.empty? or not url_path.starts_with?("/")
  bs = url_path.bytes
  var i = bs.size - 1
  while i > 0
    if (bs.get(i) or 0).to_int == 47
      return bs.slice(0, i).decode_utf8 or "/"
    end
    i -= 1
  end
  "/"
end

fn domain_matches?(req_host: Text, cookie_domain: Text, host_only?: Bool) : Bool
  h = req_host.ascii_lowercase
  d = cookie_domain.ascii_lowercase
  return h == d if host_only?
  return true if h == d
  h.ends_with?(".#{d}")
end

fn path_matches?(req_path: Text, cookie_path: Text) : Bool
  p = if req_path.empty?: "/" else: req_path
  return true if p == cookie_path
  if cookie_path.ends_with?("/")
    p.starts_with?(cookie_path)
  else
    p.starts_with?("#{cookie_path}/")
  end
end

fn trustworthy_for_secure?(url: Url.Url) : Bool
  url.scheme == "https" or url.host == "localhost" or url.host == "127.0.0.1"
end

fn parse_set_cookie(url: Url.Url, header_val: Text) : Option((StoredCookie, Bool))
  segs = header_val.split(";")
  first = (segs.first or "").trim
  return None if first.empty? or not first.contains?("=")
  kv = first.split("=")
  cname = (kv.first or "").trim
  return None if cname.empty?
  cval = kv.drop(1).join("=").trim

  var domain = url.host.ascii_lowercase
  var host_only? = true
  var path = default_cookie_path(url.path)
  var secure? = false
  var http_only? = false
  var delete? = false

  for raw_attr in segs.drop(1)
    attr = raw_attr.trim
    continue if attr.empty?
    low = attr.ascii_lowercase
    if low == "secure"
      secure? = true
    else if low == "httponly"
      http_only? = true
    else if low.starts_with?("domain=")
      raw_dom = (attr.bytes.slice(7, attr.bytes.size).decode_utf8 or "").trim.ascii_lowercase
      stripped = raw_dom.drop_prefix(".") or raw_dom
      if not stripped.empty?
        if domain_matches?(url.host, stripped, false)
          domain = stripped
          host_only? = false
        else
          return None
        end
      end
    else if low.starts_with?("path=")
      raw_path = (attr.bytes.slice(5, attr.bytes.size).decode_utf8 or "").trim
      if raw_path.starts_with?("/")
        path = raw_path
      end
    else if low.starts_with?("max-age=")
      age_str = (low.drop_prefix("max-age=") or "").trim
      case age_str.to_int
        Some(n) if n <= 0: delete? = true
        Some(_): Unit
        None: Unit
      end
    else if low.starts_with?("expires=") and
      cval.empty? and (low.contains?("1970") or low.contains?("1969"))
      delete? = true
    end
  end

  cookie = StoredCookie(
    name: cname,
    value: cval,
    domain: domain,
    path: path,
    host_only?: host_only?,
    secure?: secure?,
    http_only?: http_only?
  )
  Some((cookie, delete?))
end

fn upsert_cookie(cookies: List(StoredCookie), item: StoredCookie, delete?: Bool) : List(
  StoredCookie
)
  kept = cookies.filter(fn(c)
    not (c.name == item.name and c.domain == item.domain and c.path == item.path)
  end)
  if delete?: kept else: kept.append(item)
end

## Absorbs every `Set-Cookie` header received from `url` into `jar`.
fn absorb_headers(jar: CookieJar, url: Url.Url, headers: List((Text, Text))) : CookieJar
  var list = jar.cookies
  for (hname, hval) in headers
    continue if hname.ascii_lowercase != "set-cookie"
    case parse_set_cookie(url, hval)
      Some((c, del?)): list = upsert_cookie(list, c, del?)
      None: Unit
    end
  end
  CookieJar(cookies: list)
end

## Builds the `Cookie` request header value matching `url`, or `None` when none match.
fn header_for(jar: CookieJar, url: Url.Url) : Option(Text)
  var parts = []
  for c in jar.cookies
    continue if c.secure? and not trustworthy_for_secure?(url)
    continue if not domain_matches?(url.host, c.domain, c.host_only?)
    continue if not path_matches?(url.path, c.path)
    parts = parts.append("#{c.name}=#{c.value}")
  end
  if parts.empty?: None else: Some(parts.join("; "))
end

## Looks up the first cookie in `jar` by `name`.
fn get(jar: CookieJar, name: Text) : Option(Text)
  case jar.cookies.find(fn(c) c.name == name end)
    Some(c): Some(c.value)
    None: None
  end
end

test "cookie jar absorbs, scopes, sends, and deletes cookies"
  assert Url.parse("https://app.example.com/bills/42") is Ok(u)
  j1 = absorb_headers(
    empty(),
    u,
    [
      ("Set-Cookie", "sid=abc123; Path=/; HttpOnly; Secure; SameSite=Lax"),
      ("Set-Cookie", "prefs=dark; Domain=example.com; Path=/"),
      ("Set-Cookie", "evil=1; Domain=other.com; Path=/")
    ]
  )
  assert size(j1) == 2
  assert get(j1, "sid") == Some("abc123")
  assert get(j1, "evil") == None

  assert Url.parse("https://sub.example.com/home") is Ok(sub)
  assert header_for(j1, sub) == Some("prefs=dark")

  assert Url.parse("http://app.example.com/bills") is Ok(http_u)
  assert header_for(j1, http_u) == Some("prefs=dark")

  j2 = absorb_headers(j1, u, [("Set-Cookie", "sid=; Path=/; Max-Age=0")])
  assert get(j2, "sid") == None
  assert size(j2) == 1
end
