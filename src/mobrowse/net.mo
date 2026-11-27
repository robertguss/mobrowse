## HTTP/1.1 + TLS browser fetcher with redirect handling, cookie jar integration, and CSS fetching.
module Mobrowse.Net
expose FetchConfig(..),
FetchResponse(..),
default_config,
fetch,
fetch_with_crc_table,
fetch_raw,
fetch_stylesheets,
fetch_stylesheets_with_crc_table,
fetch_images,
fetch_images_with_crc_table
use Http
use Mobrowse.Cookie
use Mobrowse.Gzip
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Svg
use Mobrowse.Url

## Network fetch limits and client metadata.
struct FetchConfig
  max_redirects: Int
  timeout: Duration
  max_body_bytes: Int
  max_decompressed_bytes: Int
  max_stylesheet_bytes: Int
  max_total_stylesheet_bytes: Int
  max_stylesheets: Int
  max_images: Int
  max_image_bytes: Int
  max_total_image_bytes: Int
  max_image_pixels: Int
  max_image_out_dim: Int
  user_agent: Text
end

## Result of an HTTP(S) navigation or asset fetch after following redirects.
struct FetchResponse
  final_url: Url.Url
  status: Int
  headers: List((Text, Text))
  body: Bytes
  redirects: Int
  wire_bytes: Int
  content_encoding: Text
end

## Default browser fetch configuration (`5` redirects, `15s` timeout, `2 MiB` body limit, `512 KiB` decompressed cap, `512 KiB`/`1 MiB` stylesheet caps, `8` stylesheets, `6` images).
fn default_config() : FetchConfig
  FetchConfig(
    max_redirects: 5,
    timeout: 15.seconds,
    max_body_bytes: 2097152,
    max_decompressed_bytes: Gzip.default_max_output_bytes,
    max_stylesheet_bytes: 524288,
    max_total_stylesheet_bytes: 1048576,
    max_stylesheets: 8,
    max_images: 6,
    max_image_bytes: 131072,
    max_total_image_bytes: 262144,
    max_image_pixels: 131072,
    max_image_out_dim: 160,
    user_agent: "MoBrowse/0.3 (Pure-Mo Browser Engine)"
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
    "gzip, deflate, identity"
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

## Fetches `url` over `network` and reuses an optional gzip CRC table across responses.
fn fetch_with_crc_table(
  network: Network,
  jar: Cookie.CookieJar,
  method: Text,
  url: Url.Url,
  body_opt: Option((Bytes, Text)),
  referer: Option(Text),
  extra_headers: List((Text, Text)),
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : Result((FetchResponse, Cookie.CookieJar, Option(Gzip.CrcTables)), Text)
  fetch_with_accept_crc_table(
    network,
    jar,
    method,
    url,
    body_opt,
    referer,
    extra_headers,
    cfg,
    "text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8",
    crc_tbl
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
  (resp, next_jar, _) = try fetch_with_accept_crc_table(
    network,
    jar,
    method,
    url,
    body_opt,
    referer,
    extra_headers,
    cfg,
    accept,
    None
  )
  Ok((resp, next_jar))
end

fn fetch_with_accept_crc_table(
  network: Network,
  jar: Cookie.CookieJar,
  method: Text,
  url: Url.Url,
  body_opt: Option((Bytes, Text)),
  referer: Option(Text),
  extra_headers: List((Text, Text)),
  cfg: FetchConfig,
  accept: Text,
  crc_tbl: Option(Gzip.CrcTables)
) : Result((FetchResponse, Cookie.CookieJar, Option(Gzip.CrcTables)), Text)
  (raw_resp, next_jar) = try fetch_raw(
    network,
    jar,
    method,
    url,
    body_opt,
    referer,
    extra_headers,
    cfg,
    accept
  )
  var ce = None
  for (hk, hv) in raw_resp.headers
    if hk.ascii_lowercase == "content-encoding"
      ce = Some(hv)
      break
    end
  end
  req_url = Url.to_request_url(raw_resp.final_url)
  wire_len = raw_resp.body.size
  ce_label = case ce
    Some(v) if not v.trim.empty?: v.trim.ascii_lowercase
    Some(_) | None: "identity"
  end
  (decoded_body, next_tbl) = try Gzip.decompress_http_with_crc_table(
    ce,
    raw_resp.body,
    cfg.max_decompressed_bytes,
    crc_tbl
  ).map_error(fn(e) "decompression failed for #{req_url}: #{e}" end)
  Ok((
    FetchResponse(
      final_url: raw_resp.final_url,
      status: raw_resp.status,
      headers: raw_resp.headers,
      body: decoded_body,
      redirects: raw_resp.redirects,
      wire_bytes: wire_len,
      content_encoding: ce_label
    ),
    next_jar,
    next_tbl
  ))
end

## Performs HTTP(S) fetch following redirects and updating `jar` without decompressing `Content-Encoding`.
fn fetch_raw(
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
    req_url = Url.to_request_url(cur_url)
    if redirect_status?(res.status)
      case res.header("Location")
        None: return Ok((
          FetchResponse(
            final_url: cur_url,
            status: res.status,
            headers: res.headers,
            body: res.body,
            redirects: hop,
            wire_bytes: res.body.size,
            content_encoding: "identity"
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
          cur_referer = Some(req_url)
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
          redirects: hop,
          wire_bytes: res.body.size,
          content_encoding: "identity"
        ),
        cur_jar
      ))
    end
  end
  Error("exceeded max redirects (#{cfg.max_redirects})")
end

## Fetches linked stylesheets relative to `base_url`, reusing `crc_tbl` across gzip responses.
fn fetch_stylesheets_with_crc_table(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  hrefs: List(Text),
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (List((Text, Text)), List(Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  var loaded = []
  var broken = []
  var cur_jar = jar
  var cur_tbl = crc_tbl
  var count = 0
  var total_bytes = 0
  ref_url = Some(Url.to_request_url(base_url))
  for href in hrefs
    break if count >= cfg.max_stylesheets
    rem = cfg.max_total_stylesheet_bytes - total_bytes
    break if rem <= 0
    count += 1
    case Url.resolve(base_url, href)
      Error(_): broken = broken.append(href)
      Ok(target):
        continue if target.scheme != "http" and target.scheme != "https"
        case fetch_raw(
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
              cap = if cfg.max_stylesheet_bytes < rem: cfg.max_stylesheet_bytes else: rem
              var ce = None
              for (hk, hv) in resp.headers
                if hk.ascii_lowercase == "content-encoding"
                  ce = Some(hv)
                  break
                end
              end
              low_ce = (ce or "").trim.ascii_lowercase
              var too_big? = false
              if low_ce.empty? or low_ce == "identity"
                too_big? = resp.body.size > cap
              else if low_ce == "gzip" or low_ce == "x-gzip"
                if Gzip.gzip_isize_hint(resp.body) is Some(hint)
                  too_big? = hint > cap
                end
              end
              if too_big?
                broken = broken.append(Url.to_text(resp.final_url))
              else
                case Gzip.decompress_http_with_crc_table(ce, resp.body, cap, cur_tbl)
                  Error(_): broken = broken.append(Url.to_text(resp.final_url))
                  Ok((decoded, next_tbl)):
                    cur_tbl = next_tbl
                    total_bytes += decoded.size
                    loaded = loaded.append((Url.to_text(resp.final_url), Url.lossy_utf8(decoded)))
                end
              end
            else
              broken = broken.append(Url.to_text(resp.final_url))
            end
        end
    end
  end
  (loaded, broken, cur_jar, cur_tbl)
end

## Fetches linked stylesheets relative to `base_url`, returning `(loaded_pairs, broken_urls, jar)`.
fn fetch_stylesheets(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  hrefs: List(Text),
  cfg: FetchConfig
) : (List((Text, Text)), List(Text), Cookie.CookieJar)
  (loaded, broken, next_jar, _) = fetch_stylesheets_with_crc_table(
    network,
    jar,
    base_url,
    hrefs,
    cfg,
    None
  )
  (loaded, broken, next_jar)
end

fn unsupported_image_ext?(path: Text) : Bool
  low = path.ascii_lowercase
  low.ends_with?(".jpg") or
    low.ends_with?(".jpeg") or
    low.ends_with?(".webp") or
    low.ends_with?(".gif") or
    low.ends_with?(".avif") or
    low.ends_with?(".ico") or
    low.ends_with?(".bmp")
end

png_magic = Bytes.from_hex("89504e47") or stop "png_magic"

## Fetches and decodes PNG and SVG `<img>` sources relative to `base_url` within memory and pixel caps.
fn fetch_images_with_crc_table(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  img_srcs: List(Text),
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (List((Text, Paint.LoadedImage)), List(Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  var loaded = []
  var broken = []
  var cur_jar = jar
  var cur_tbl = crc_tbl
  var count = 0
  var total_bytes = 0
  ref_url = Some(Url.to_request_url(base_url))

  for raw_src in img_srcs
    src = raw_src.trim
    continue if src.empty?
    low_src = src.ascii_lowercase
    if low_src.starts_with?("data:image/png")
      if Png.decode_data_uri_png(src, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
        loaded = loaded.append((
          src,
          Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64)
        ))
      end
      continue
    else if low_src.starts_with?("data:image/svg+xml")
      if Svg.decode_data_uri_svg(src) is Some(xml)
        loaded = loaded.append((src, Paint.ImgSvg(xml: xml)))
      end
      continue
    end

    break if count >= cfg.max_images
    rem = cfg.max_total_image_bytes - total_bytes
    break if rem <= 0
    case Url.resolve(base_url, src)
      Error(_): broken = broken.append(src)
      Ok(target):
        continue if target.scheme != "http" and target.scheme != "https"
        continue if unsupported_image_ext?(target.path)
        count += 1
        case fetch_raw(
          network,
          cur_jar,
          "GET",
          target,
          None,
          ref_url,
          [],
          cfg,
          "image/png,image/svg+xml,*/*;q=0.5"
        )
          Error(_): broken = broken.append(src)
          Ok((resp, next_jar)):
            cur_jar = next_jar
            if resp.status >= 200 and resp.status < 300
              cap = if cfg.max_image_bytes < rem: cfg.max_image_bytes else: rem
              var ce = None
              var ct = ""
              for (hk, hv) in resp.headers
                lk = hk.ascii_lowercase
                if lk == "content-encoding"
                  ce = Some(hv)
                else if lk == "content-type"
                  ct = hv.ascii_lowercase
                end
              end
              if resp.body.size <= cap
                case Gzip.decompress_http_with_crc_table(ce, resp.body, cap, cur_tbl)
                  Error(_): Unit
                  Ok((decoded, next_tbl)):
                    cur_tbl = next_tbl
                    if decoded.size >= 8 and decoded.slice(0, 4) == png_magic
                      if Png.decode_png(decoded, cfg.max_image_pixels, cfg.max_image_out_dim) is
                        Ok(dec)
                        total_bytes += decoded.size
                        loaded = loaded.append((
                          src,
                          Paint.ImgRaster(
                            width: dec.width,
                            height: dec.height,
                            rgba_b64: dec.rgba_b64
                          )
                        ))
                      end
                    else if ct.contains?("svg") or target.path.ascii_lowercase.ends_with?(".svg")
                      if decoded.size <= 32768
                        total_bytes += decoded.size
                        loaded = loaded.append((src, Paint.ImgSvg(xml: Url.lossy_utf8(decoded))))
                      end
                    else if decoded.size <= 32768
                      txt_head = Url.lossy_utf8(
                        decoded.slice(0, if decoded.size < 256: decoded.size else: 256)
                      ).trim_start.ascii_lowercase
                      if txt_head.starts_with?("<svg") or (
                        txt_head.starts_with?("<?xml") and txt_head.contains?("<svg")
                      )
                        total_bytes += decoded.size
                        loaded = loaded.append((src, Paint.ImgSvg(xml: Url.lossy_utf8(decoded))))
                      end
                    end
                end
              end
            else
              broken = broken.append(src)
            end
        end
    end
  end
  (loaded, broken, cur_jar, cur_tbl)
end

## Fetches and decodes PNG and SVG `<img>` sources relative to `base_url`.
fn fetch_images(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  img_srcs: List(Text),
  cfg: FetchConfig
) : (List((Text, Paint.LoadedImage)), List(Text), Cookie.CookieJar)
  (loaded, broken, next_jar, _) = fetch_images_with_crc_table(
    network,
    jar,
    base_url,
    img_srcs,
    cfg,
    None
  )
  (loaded, broken, next_jar)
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

test "fetcher advertises Accept-Encoding and decompresses gzip HTML, gzip CSS, and deflate JSON"
  html_gz = Bytes.from_hex(
    "1f8b080000000000000325cd310ec3201044d1ab200e10e47ebd4d0a17297c06274c04f23a20761be7f446a67d23fda1648730256c91c9b209f8598edaa08a48610849feedae4166af760a3401e65d6af8ce3ee8e3a3ea99c288bc4b3c7b70e2e59fab5b5fdda73e0e0ef7dd05df036c7c75000000"
  ) or
    stop "html_gz"
  css_gz = Bytes.from_hex(
    "1f8b08000000000000034bca4fa954a85648cecfc92fb25250364832354f31b056a80500030d93d618000000"
  ) or
    stop "css_gz"
  json_zlib = Bytes.from_hex(
    "789cab564aafca2c28484d51b22a292a4dd551ca2d4e57b2524a494dcb492c4955c8cf56aa0500df070c2e"
  ) or
    stop "json_zlib"
  json_raw = Bytes.from_hex(
    "ab564aafca2c28484d51b22a292a4dd551ca2d4e57b2524a494dcb492c4955c8cf56aa0500"
  ) or
    stop "json_raw"

  net = Network.fake_scripted([
    (
      "GET",
      "/page",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html"), ("Content-Encoding", "gzip")],
            body: html_gz
          )
        )
      ]
    ),
    (
      "GET",
      "/s.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css"), ("Content-Encoding", "gzip")],
            body: css_gz
          )
        )
      ]
    ),
    (
      "GET",
      "/z.json",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/json"), ("Content-Encoding", "deflate")],
            body: json_zlib
          )
        )
      ]
    ),
    (
      "GET",
      "/r.json",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/json"), ("Content-Encoding", "deflate")],
            body: json_raw
          )
        )
      ]
    )
  ])

  cfg = default_config()
  assert Url.parse("http://example.org/page") is Ok(page_url)
  assert fetch(net, Cookie.empty(), "GET", page_url, None, None, [], cfg) is Ok((resp, jar))
  assert Url.lossy_utf8(resp.body).contains?("<h1>Gzip OK</h1>")

  (sheets, broken, _) = fetch_stylesheets(net, jar, resp.final_url, ["/s.css"], cfg)
  assert broken.empty?
  assert sheets == [("http://example.org/s.css", "body { color: #0b57d0; }")]

  assert Url.parse("http://example.org/z.json") is Ok(z_url)
  assert fetch(net, jar, "GET", z_url, None, None, [], cfg) is Ok((z_resp, _))
  assert Url.lossy_utf8(z_resp.body) == "{\"gzipped\":true,\"msg\":\"deflate ok\"}"

  assert Url.parse("http://example.org/r.json") is Ok(r_url)
  assert fetch(net, jar, "GET", r_url, None, None, [], cfg) is Ok((r_resp, _))
  assert Url.lossy_utf8(r_resp.body) == "{\"gzipped\":true,\"msg\":\"deflate ok\"}"

  calls = Network.recorded_calls(net)
  first_call = calls.first or stop "call"
  assert first_call.headers.any?(fn(kv)
    kv.0.ascii_lowercase == "accept-encoding" and kv.1 == "gzip, deflate, identity"
  end)
end
