## HTTP/1.1 + TLS browser fetcher with redirect handling, cookie jar integration, and CSS fetching.
module Mobrowse.Net
expose FetchConfig(..), FetchResponse(..), default_config, fetch, fetch_stylesheets
use Http
use Mobrowse.Cookie
use Mobrowse.Url

## Network fetch limits and client metadata.
struct FetchConfig
  max_redirects: Int
  timeout: Duration
  max_body_bytes: Int
  max_stylesheets: Int
  user_agent: Text
end

## Result of an HTTP(S) navigation or asset fetch after following redirects.
struct FetchResponse
  final_url: Url.Url
  status: Int
  headers: List((Text, Text))
  body: Bytes
  redirects: Int
end

## Default browser fetch configuration (`5` redirects, `15s` timeout, `2 MiB` body limit, `8` stylesheets).
fn default_config() : FetchConfig
  FetchConfig(
    max_redirects: 5,
    timeout: 15.seconds,
    max_body_bytes: 2097152,
    max_stylesheets: 8,
    user_agent: "MoBrowse/0.1 (Pure-Mo Browser Engine)"
  )
end

fn redirect_status?(status: Int) : Bool
  status == 301 or status == 302 or status == 303 or status == 307 or status == 308
end

fn build_request(
  method: Text,
  url: Url.Url,
  jar: Cookie.CookieJar,
  body_opt: Option((Bytes, Text)),
  referer: Option(Text),
  extra_headers: List((Text, Text)),
  cfg: FetchConfig,
  accept: Text
) : Http.Request
  var req = Http.request(method, Url.to_request_url(url)).within(cfg.timeout).max_body(
    cfg.max_body_bytes
  ).header("User-Agent", cfg.user_agent).header("Accept", accept).header(
    "Accept-Encoding",
    "identity"
  )
  if Cookie.header_for(jar, url) is Some(cookie_hdr)
    req = req.header("Cookie", cookie_hdr)
  end
  if referer is Some(ref_url)
    req = req.header("Referer", ref_url)
  end
  for (hname, hval) in extra_headers
    low = hname.ascii_lowercase
    continue if low == "host" or
      low == "connection" or
      low == "content-length" or
      low == "transfer-encoding" or
      low == "cookie"
    req = req.header(hname, hval)
  end
  if body_opt is Some((bs, content_type))
    req = req.header("Content-Type", content_type)
    req.body = bs
  end
  req
end

## Fetches `url` over `network`, tracking cookies in `jar` and following HTTP redirects.
fn fetch(
  network: Network,
  jar: Cookie.CookieJar,
  method: Text,
  url: Url.Url,
  body_opt: Option((Bytes, Text)),
  referer: Option(Text),
  extra_headers: List((Text, Text)),
  cfg: FetchConfig
) : Result((FetchResponse, Cookie.CookieJar), Text)
  fetch_with_accept(
    network,
    jar,
    method,
    url,
    body_opt,
    referer,
    extra_headers,
    cfg,
    "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8"
  )
end

fn fetch_with_accept(
  network: Network,
  jar: Cookie.CookieJar,
  method: Text,
  url: Url.Url,
  body_opt: Option((Bytes, Text)),
  referer: Option(Text),
  extra_headers: List((Text, Text)),
  cfg: FetchConfig,
  accept: Text
) : Result((FetchResponse, Cookie.CookieJar), Text)
  var cur_url = url
  var cur_method = method.ascii_uppercase
  var cur_body = body_opt
  var cur_jar = jar
  var cur_referer = referer
  var hop = 0
  while hop <= cfg.max_redirects
    if cur_url.scheme != "http" and cur_url.scheme != "https"
      return Error("cannot fetch non-HTTP URL: #{Url.to_text(cur_url)}")
    end
    req = build_request(
      cur_method,
      cur_url,
      cur_jar,
      cur_body,
      cur_referer,
      extra_headers,
      cfg,
      accept
    )
    res = case req.send(network)
      Ok(r): r
      Error(e): return Error("network error fetching #{Url.to_request_url(cur_url)}: #{e}")
    end
    cur_jar = Cookie.absorb_headers(cur_jar, cur_url, res.headers)
    if redirect_status?(res.status)
      case res.header("Location")
        None: return Ok((
          FetchResponse(
            final_url: cur_url,
            status: res.status,
            headers: res.headers,
            body: res.body,
            redirects: hop
          ),
          cur_jar
        ))
        Some(loc):
          next_url = try Url.resolve(cur_url, loc)
          if res.status == 303 or (
            (res.status == 301 or res.status == 302) and cur_method == "POST"
          )
            cur_method = "GET"
            cur_body = None
          end
          cur_referer = Some(Url.to_request_url(cur_url))
          cur_url = next_url
          hop += 1
      end
    else
      return Ok((
        FetchResponse(
          final_url: cur_url,
          status: res.status,
          headers: res.headers,
          body: res.body,
          redirects: hop
        ),
        cur_jar
      ))
    end
  end
  Error("exceeded max redirects (#{cfg.max_redirects})")
end

## Fetches linked stylesheets relative to `base_url`, returning `(loaded_pairs, broken_urls, jar)`.
fn fetch_stylesheets(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  hrefs: List(Text),
  cfg: FetchConfig
) : (List((Text, Text)), List(Text), Cookie.CookieJar)
  var loaded = []
  var broken = []
  var cur_jar = jar
  var count = 0
  ref_url = Some(Url.to_request_url(base_url))
  for href in hrefs
    break if count >= cfg.max_stylesheets
    count += 1
    case Url.resolve(base_url, href)
      Error(_): broken = broken.append(href)
      Ok(target):
        continue if target.scheme != "http" and target.scheme != "https"
        case fetch_with_accept(
          network,
          cur_jar,
          "GET",
          target,
          None,
          ref_url,
          [],
          cfg,
          "text/css,*/*;q=0.1"
        )
          Error(_): broken = broken.append(Url.to_text(target))
          Ok((resp, next_jar)):
            cur_jar = next_jar
            if resp.status >= 200 and resp.status < 300
              loaded = loaded.append((Url.to_text(resp.final_url), Url.lossy_utf8(resp.body)))
            else
              broken = broken.append(Url.to_text(resp.final_url))
            end
        end
    end
  end
  (loaded, broken, cur_jar)
end

test "fetcher follows redirects, updates cookies, and loads external stylesheets"
  net = Network.fake_scripted([
    (
      "POST",
      "/login",
      [
        Network.Respond(
          response: Http.Response(
            status: 303,
            headers: [("Location", "/app"), ("Set-Cookie", "sid=xyz; Path=/; HttpOnly")],
            body: "".bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/app",
      [
        Network.Respond(
          response: Http.reply(
            200,
            "<html><link rel=stylesheet href=/app.css><body>hi</body></html>"
          )
        )
      ]
    ),
    ("GET", "/app.css", [Network.Respond(response: Http.reply(200, "body { color: #111; }"))])
  ])
  cfg = default_config()
  assert Url.parse("http://example.org/login") is Ok(login_url)
  res = fetch(
    net,
    Cookie.empty(),
    "POST",
    login_url,
    Some(("u=ada".bytes, "application/x-www-form-urlencoded")),
    None,
    [],
    cfg
  )
  assert res is Ok((resp, jar))
  assert resp.status == 200
  assert resp.redirects == 1
  assert Cookie.get(jar, "sid") == Some("xyz")
  (sheets, broken, _) = fetch_stylesheets(net, jar, resp.final_url, ["/app.css"], cfg)
  assert broken.empty?
  assert sheets.size == 1
end
