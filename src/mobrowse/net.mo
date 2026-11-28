## HTTP/1.1 + TLS browser fetcher with redirect handling, cookie jar integration, and CSS fetching.
module Mobrowse.Net
expose FetchConfig(..),
FetchResponse(..),
CachedHttpAsset(..),
FetchedCss(..),
FetchedScript(..),
FetchedImage(..),
default_config,
decompress_http_all,
fetch,
fetch_with_crc_table,
fetch_raw,
fetch_one_stylesheet_conditional,
fetch_stylesheets,
fetch_stylesheets_with_crc_table,
fetch_one_script_conditional,
fetch_scripts_with_crc_table,
fetch_one_image_conditional,
fetch_images,
fetch_images_with_crc_table
use Http
use Mobrowse.Brotli
use Mobrowse.Cookie
use Mobrowse.Gif
use Mobrowse.Gzip
use Mobrowse.Jpeg
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Svg
use Mobrowse.Url
use Mobrowse.Webp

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

## Metadata + body of a previously cached external stylesheet or image payload for conditional revalidation.
struct CachedHttpAsset
  etag: Text
  last_modified: Text
  body: Text
end

## Result of conditional/direct external stylesheet fetching.
struct FetchedCss
  url: Text
  css: Text
  etag: Text
  last_modified: Text
  from_cache?: Bool
end

## Result of conditional/direct external JavaScript fetching.
struct FetchedScript
  url: Text
  code: Text
  bytes: Int
  etag: Text
  last_modified: Text
  from_cache?: Bool
end

## Result of conditional/direct external image fetching and pure-Mo decoding.
struct FetchedImage
  src: Text
  url: Text
  asset: Paint.LoadedImage
  etag: Text
  last_modified: Text
  from_cache?: Bool
end

## Default browser fetch configuration (`5` redirects, `15s` timeout, `2 MiB` body limit, `1 MiB` decompressed cap, `512 KiB`/`1 MiB` stylesheet caps, `8` stylesheets, `6` images).
fn default_config() : FetchConfig
  FetchConfig(
    max_redirects: 5,
    timeout: 15.seconds,
    max_body_bytes: 2097152,
    max_decompressed_bytes: 1048576,
    max_stylesheet_bytes: 524288,
    max_total_stylesheet_bytes: 1048576,
    max_stylesheets: 8,
    max_images: 6,
    max_image_bytes: 131072,
    max_total_image_bytes: 262144,
    max_image_pixels: 131072,
    max_image_out_dim: 160,
    user_agent: "MoBrowse/0.9 (Pure-Mo Browser Engine)"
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
    "br, gzip, deflate, identity"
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

## Decompresses an HTTP `Content-Encoding` chain (`br`, `gzip`, `x-gzip`, `deflate`, `identity`, or stacked layers) right-to-left.
fn decompress_http_all(
  ce: Option(Text),
  body: Bytes,
  max_output_bytes: Int,
  crc_tbl: Option(Gzip.CrcTables)
) : Result((Bytes, Option(Gzip.CrcTables)), Text)
  raw_ce = (ce or "").trim
  if raw_ce.empty?
    return Error("body size #{body.size} exceeds max_output_bytes #{max_output_bytes}") if body.size >
      max_output_bytes
    return Ok((body, crc_tbl))
  end
  var layers = []
  for part in raw_ce.split(",")
    t = part.trim.ascii_lowercase
    if not t.empty?
      layers = layers.append(t)
    end
  end
  if layers.empty?
    return Error("body size #{body.size} exceeds max_output_bytes #{max_output_bytes}") if body.size >
      max_output_bytes
    return Ok((body, crc_tbl))
  end
  var cur = body
  var cur_tbl = crc_tbl
  var idx = layers.size - 1
  while idx >= 0
    enc = layers.get(idx) or "identity"
    if enc == "identity"
      if cur.size > max_output_bytes
        return Error("body size #{cur.size} exceeds max_output_bytes #{max_output_bytes}")
      end
    else if enc == "br"
      cur = try Brotli.decompress_brotli(cur, max_output_bytes)
    else
      (nxt, tbl1) = try Gzip.decompress_http_with_crc_table(
        Some(enc),
        cur,
        max_output_bytes,
        cur_tbl
      )
      cur = nxt
      cur_tbl = tbl1
    end
    idx -= 1
  end
  Ok((cur, cur_tbl))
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
  (decoded_body, next_tbl) = try decompress_http_all(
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

fn header_ci(headers: List((Text, Text)), name: Text) : Option(Text)
  low = name.ascii_lowercase
  for (hk, hv) in headers
    return Some(hv) if hk.ascii_lowercase == low
  end
  None
end

fn conditional_headers(cached_opt: Option(CachedHttpAsset)) : List((Text, Text))
  case cached_opt
    None: []
    Some(c):
      var hs = []
      if not c.etag.trim.empty?
        hs = hs.append(("If-None-Match", c.etag))
      end
      if not c.last_modified.trim.empty?
        hs = hs.append(("If-Modified-Since", c.last_modified))
      end
      hs
  end
end

## Fetches and decompresses one stylesheet relative to `base_url`, sending conditional cache headers when `cached_opt` is provided.
fn fetch_one_stylesheet_conditional(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  href: Text,
  cached_opt: Option(CachedHttpAsset),
  cap_bytes: Int,
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (Result(FetchedCss, Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  target = case Url.resolve(base_url, href)
    Error(_): return (Error(href), jar, crc_tbl)
    Ok(u): u
  end
  if target.scheme != "http" and target.scheme != "https"
    return (Error("skip non-HTTP stylesheet"), jar, crc_tbl)
  end
  ref_url = Some(Url.to_request_url(base_url))
  extra = conditional_headers(cached_opt)
  (resp, next_jar) = case fetch_raw(
    network,
    jar,
    "GET",
    target,
    None,
    ref_url,
    extra,
    cfg,
    "text/css,*/*;q=0.1"
  )
    Error(_): return (Error(Url.to_text(target)), jar, crc_tbl)
    Ok(v): v
  end
  final_s = Url.to_text(resp.final_url)
  if resp.status == 304
    if cached_opt is Some(cached)
      etag_new = (header_ci(resp.headers, "ETag") or cached.etag).trim
      lm_new = (header_ci(resp.headers, "Last-Modified") or cached.last_modified).trim
      return (
        Ok(
          FetchedCss(
            url: final_s,
            css: cached.body,
            etag: etag_new,
            last_modified: lm_new,
            from_cache?: true
          )
        ),
        next_jar,
        crc_tbl
      )
    end
  end
  if resp.status < 200 or resp.status >= 300
    return (Error(final_s), next_jar, crc_tbl)
  end
  ce = header_ci(resp.headers, "Content-Encoding")
  low_ce = (ce or "").trim.ascii_lowercase
  var too_big? = false
  if low_ce.empty? or low_ce == "identity"
    too_big? = resp.body.size > cap_bytes
  else if low_ce == "gzip" or low_ce == "x-gzip"
    if Gzip.gzip_isize_hint(resp.body) is Some(hint)
      too_big? = hint > cap_bytes
    end
  end
  return (Error("too_large:#{final_s}"), next_jar, crc_tbl) if too_big?
  case decompress_http_all(ce, resp.body, cap_bytes, crc_tbl)
    Error(_): (Error(final_s), next_jar, crc_tbl)
    Ok((decoded, next_tbl)):
      etag_v = (header_ci(resp.headers, "ETag") or "").trim
      lm_v = (header_ci(resp.headers, "Last-Modified") or "").trim
      (
        Ok(
          FetchedCss(
            url: final_s,
            css: Url.lossy_utf8(decoded),
            etag: etag_v,
            last_modified: lm_v,
            from_cache?: false
          )
        ),
        next_jar,
        next_tbl
      )
  end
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
  for href in hrefs
    break if count >= cfg.max_stylesheets
    rem = cfg.max_total_stylesheet_bytes - total_bytes
    break if rem <= 0
    count += 1
    cap = if cfg.max_stylesheet_bytes < rem: cfg.max_stylesheet_bytes else: rem
    (res, next_jar, next_tbl) = fetch_one_stylesheet_conditional(
      network,
      cur_jar,
      base_url,
      href,
      None,
      cap,
      cfg,
      cur_tbl
    )
    cur_jar = next_jar
    cur_tbl = next_tbl
    case res
      Ok(fc):
        total_bytes += fc.css.byte_count
        loaded = loaded.append((fc.url, fc.css))
      Error(bad):
        if bad != "skip non-HTTP stylesheet"
          clean_bad = if bad.starts_with?("too_large:")
            bad.bytes.slice(10, bad.bytes.size).decode_utf8 or bad
          else
            bad
          end
          broken = broken.append(clean_bad)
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
  low.ends_with?(".avif") or low.ends_with?(".ico") or low.ends_with?(".bmp")
end

png_magic = Bytes.from_hex("89504e47") or stop "png_magic"

fn decode_fetched_image_bytes(decoded: Bytes, ct: Text, path: Text, cfg: FetchConfig) : Option(
  Paint.LoadedImage
)
  if decoded.size >= 8 and decoded.slice(0, 4) == png_magic
    if Png.decode_png(decoded, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if Jpeg.is_jpeg_bytes?(decoded)
    if Jpeg.decode_jpeg(decoded, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if Gif.is_gif_bytes?(decoded)
    if Gif.decode_gif(decoded, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if Webp.is_webp_bytes?(decoded)
    if Webp.decode_webp(decoded, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
      return Some(Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64))
    end
  else if (ct.contains?("svg") or path.ascii_lowercase.ends_with?(".svg")) and decoded.size <= 32768
    return Some(Paint.ImgSvg(xml: Url.lossy_utf8(decoded)))
  else if decoded.size <= 32768
    txt_head = Url.lossy_utf8(decoded.slice(0, if decoded.size < 256: decoded.size else: 256))
      .trim_start.ascii_lowercase
    if txt_head.starts_with?("<svg") or (
      txt_head.starts_with?("<?xml") and txt_head.contains?("<svg")
    )
      return Some(Paint.ImgSvg(xml: Url.lossy_utf8(decoded)))
    end
  end
  None
end

## Fetches and decodes one PNG, JPEG, GIF, WebP, or SVG image source relative to `base_url`, supporting conditional cache validation.
fn fetch_one_image_conditional(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  raw_src: Text,
  cached_asset_opt: Option((CachedHttpAsset, Paint.LoadedImage)),
  cap_bytes: Int,
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (Result((FetchedImage, Int), Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  src = raw_src.trim
  target = case Url.resolve(base_url, src)
    Error(_): return (Error(src), jar, crc_tbl)
    Ok(u): u
  end
  if (target.scheme != "http" and target.scheme != "https") or unsupported_image_ext?(target.path)
    return (Error("skip unsupported image"), jar, crc_tbl)
  end
  ref_url = Some(Url.to_request_url(base_url))
  extra = case cached_asset_opt
    Some((ca, _)): conditional_headers(Some(ca))
    None: []
  end
  (resp, next_jar) = case fetch_raw(
    network,
    jar,
    "GET",
    target,
    None,
    ref_url,
    extra,
    cfg,
    "image/png,image/jpeg,image/gif,image/webp,image/svg+xml,*/*;q=0.5"
  )
    Error(_): return (Error(src), jar, crc_tbl)
    Ok(v): v
  end
  final_s = Url.to_text(resp.final_url)
  if resp.status == 304
    if cached_asset_opt is Some((ca, img_asset))
      etag_new = (header_ci(resp.headers, "ETag") or ca.etag).trim
      lm_new = (header_ci(resp.headers, "Last-Modified") or ca.last_modified).trim
      return (
        Ok((
          FetchedImage(
            src: src,
            url: final_s,
            asset: img_asset,
            etag: etag_new,
            last_modified: lm_new,
            from_cache?: true
          ),
          0
        )),
        next_jar,
        crc_tbl
      )
    end
  end
  if resp.status < 200 or resp.status >= 300
    return (Error(src), next_jar, crc_tbl)
  end
  ce = header_ci(resp.headers, "Content-Encoding")
  ct = (header_ci(resp.headers, "Content-Type") or "").ascii_lowercase
  if resp.body.size > cap_bytes
    return (Error("image body too large"), next_jar, crc_tbl)
  end
  case decompress_http_all(ce, resp.body, cap_bytes, crc_tbl)
    Error(_): (Error("skip undecodable image"), next_jar, crc_tbl)
    Ok((decoded, next_tbl)):
      case decode_fetched_image_bytes(decoded, ct, target.path, cfg)
        None: (Error("skip unsupported decoded image"), next_jar, next_tbl)
        Some(asset):
          etag_v = (header_ci(resp.headers, "ETag") or "").trim
          lm_v = (header_ci(resp.headers, "Last-Modified") or "").trim
          (
            Ok((
              FetchedImage(
                src: src,
                url: final_s,
                asset: asset,
                etag: etag_v,
                last_modified: lm_v,
                from_cache?: false
              ),
              decoded.size
            )),
            next_jar,
            next_tbl
          )
      end
  end
end

## Fetches and decodes PNG, JPEG, and SVG `<img>` sources relative to `base_url` within memory and pixel caps.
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
    else if low_src.starts_with?("data:image/jpeg") or low_src.starts_with?("data:image/jpg")
      if Jpeg.decode_data_uri_jpeg(src, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
        loaded = loaded.append((
          src,
          Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64)
        ))
      end
      continue
    else if low_src.starts_with?("data:image/gif")
      if Gif.decode_data_uri_gif(src, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
        loaded = loaded.append((
          src,
          Paint.ImgRaster(width: dec.width, height: dec.height, rgba_b64: dec.rgba_b64)
        ))
      end
      continue
    else if low_src.starts_with?("data:image/webp")
      if Webp.decode_data_uri_webp(src, cfg.max_image_pixels, cfg.max_image_out_dim) is Ok(dec)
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
    cap = if cfg.max_image_bytes < rem: cfg.max_image_bytes else: rem
    (res, next_jar, next_tbl) = fetch_one_image_conditional(
      network,
      cur_jar,
      base_url,
      src,
      None,
      cap,
      cfg,
      cur_tbl
    )
    cur_jar = next_jar
    cur_tbl = next_tbl
    case res
      Ok((fi, decoded_len)):
        count += 1
        total_bytes += decoded_len
        loaded = loaded.append((fi.src, fi.asset))
      Error(bad):
        if bad == "skip unsupported image"
          Unit
        else if bad.starts_with?("skip ") or bad == "image body too large"
          count += 1
        else
          count += 1
          broken = broken.append(bad)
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

fn script_looks_like_html?(ct: Text, decoded: Bytes) : Bool
  return true if ct.contains?("text/html") or ct.contains?("application/xhtml")
  lim = if decoded.size < 64: decoded.size else: 64
  head = Url.lossy_utf8(decoded.slice(0, lim)).trim_start
  head.starts_with?("<")
end

## Fetches one external JavaScript resource with conditional ETag/Last-Modified support and a byte cap (`<= 32 KiB`).
fn fetch_one_script_conditional(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  src: Text,
  cached_opt: Option(CachedHttpAsset),
  cap_bytes: Int,
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (Result(FetchedScript, Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  target = case Url.resolve(base_url, src)
    Error(_): return (Error("skip invalid script url"), jar, crc_tbl)
    Ok(u): u
  end
  if target.scheme != "http" and target.scheme != "https"
    return (Error("skip non-HTTP script"), jar, crc_tbl)
  end
  ref_url = Some(Url.to_request_url(base_url))
  extra = conditional_headers(cached_opt)
  (resp, next_jar) = case fetch_raw(network, jar, "GET", target, None, ref_url, extra, cfg, "*/*")
    Error(_): return (Error("skip failed script"), jar, crc_tbl)
    Ok(v): v
  end
  final_s = Url.to_text(resp.final_url)
  if resp.status == 304
    if cached_opt is Some(cached)
      etag_new = (header_ci(resp.headers, "ETag") or cached.etag).trim
      lm_new = (header_ci(resp.headers, "Last-Modified") or cached.last_modified).trim
      return (
        Ok(
          FetchedScript(
            url: final_s,
            code: cached.body,
            bytes: cached.body.bytes.size,
            etag: etag_new,
            last_modified: lm_new,
            from_cache?: true
          )
        ),
        next_jar,
        crc_tbl
      )
    end
  end
  if resp.status < 200 or resp.status >= 300
    return (Error("skip status #{resp.status}"), next_jar, crc_tbl)
  end
  ce = header_ci(resp.headers, "Content-Encoding")
  low_ce = (ce or "").trim.ascii_lowercase
  ct = (header_ci(resp.headers, "Content-Type") or "").ascii_lowercase
  if (low_ce.empty? or low_ce == "identity") and resp.body.size > cap_bytes
    return (Error("skip oversized script"), next_jar, crc_tbl)
  else if (low_ce == "gzip" or low_ce == "x-gzip")
    if Gzip.gzip_isize_hint(resp.body) is Some(hint) and hint > cap_bytes
      return (Error("skip oversized script"), next_jar, crc_tbl)
    end
  end
  case decompress_http_all(ce, resp.body, cap_bytes, crc_tbl)
    Error(_): (Error("skip undecodable script"), next_jar, crc_tbl)
    Ok((decoded, next_tbl)):
      if script_looks_like_html?(ct, decoded)
        return (Error("skip html script"), next_jar, next_tbl)
      end
      etag_v = (header_ci(resp.headers, "ETag") or "").trim
      lm_v = (header_ci(resp.headers, "Last-Modified") or "").trim
      code = Url.lossy_utf8(decoded)
      (
        Ok(
          FetchedScript(
            url: final_s,
            code: code,
            bytes: decoded.size,
            etag: etag_v,
            last_modified: lm_v,
            from_cache?: false
          )
        ),
        next_jar,
        next_tbl
      )
  end
end

## Fetches up to `6` external JavaScript files (`<= 32 KiB` each, `<= 96 KiB` total), silently skipping oversized or failed bundles.
fn fetch_scripts_with_crc_table(
  network: Network,
  jar: Cookie.CookieJar,
  base_url: Url.Url,
  srcs: List(Text),
  cfg: FetchConfig,
  crc_tbl: Option(Gzip.CrcTables)
) : (Map(Text, Text), Cookie.CookieJar, Option(Gzip.CrcTables))
  var loaded = {}
  var cur_jar = jar
  var cur_tbl = crc_tbl
  var count = 0
  var total_bytes = 0
  for raw_src in srcs
    src = raw_src.trim
    continue if src.empty?
    continue if loaded.get(src) is Some(_)
    break if count >= 6
    rem = 98304 - total_bytes
    break if rem <= 0
    cap = if 32768 < rem: 32768 else: rem
    (res, next_jar, next_tbl) = fetch_one_script_conditional(
      network,
      cur_jar,
      base_url,
      src,
      None,
      cap,
      cfg,
      cur_tbl
    )
    cur_jar = next_jar
    cur_tbl = next_tbl
    count += 1
    if res is Ok(fs)
      total_bytes += fs.bytes
      loaded = loaded.set(src, fs.code)
    end
  end
  (loaded, cur_jar, cur_tbl)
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
    kv.0.ascii_lowercase == "accept-encoding" and kv.1 == "br, gzip, deflate, identity"
  end)
end

test "fetcher decodes external JPEG images and handles 304 Not Modified conditional cache revalidation"
  jpg_bytes = Bytes.from_hex(
    "ffd8ffe000104a46494600010100000000000000ffdb0043000201010101010201010102020202020403020202020504040304060506060605060606070908060709070606080b08090a0a0a0a0a06080b0c0b0a0c090a0a0affdb004301020202020202050303050a0706070a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0affc00011080008000803011100021101031101ffc40014000100000000000000000000000000000007ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000809ffc40014110100000000000000000000000000000000ffda000c03010002110311003f000f1dd481ffd9"
  ) or
    stop "jpg hex"
  net = Network.fake_scripted([
    (
      "GET",
      "/photo.jpg",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/jpeg"), ("ETag", "\"v1\"")],
            body: jpg_bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/app.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css"), ("ETag", "\"css-1\"")],
            body: "body { color: #222; }".bytes
          )
        ),
        Network.Respond(
          response: Http.Response(status: 304, headers: [("ETag", "\"css-1\"")], body: "".bytes)
        )
      ]
    )
  ])
  cfg = default_config()
  assert Url.parse("http://example.org/") is Ok(base_url)
  (imgs, broken_i, jar1) = fetch_images(net, Cookie.empty(), base_url, ["/photo.jpg"], cfg)
  assert broken_i.empty?
  assert imgs.size == 1
  assert (imgs.first or stop "img").1 is Paint.ImgRaster(width: 8, height: 8, rgba_b64: _)

  # Initial CSS fetch returns ETag; second conditional fetch hits 304 Not Modified!
  (res1, jar2, tbl1) = fetch_one_stylesheet_conditional(
    net,
    jar1,
    base_url,
    "/app.css",
    None,
    65536,
    cfg,
    None
  )
  assert res1 is Ok(css1)
  assert css1.etag == "\"css-1\"" and not css1.from_cache?
  (res2, _, _) = fetch_one_stylesheet_conditional(
    net,
    jar2,
    base_url,
    "/app.css",
    Some(CachedHttpAsset(etag: css1.etag, last_modified: css1.last_modified, body: css1.css)),
    65536,
    cfg,
    tbl1
  )
  assert res2 is Ok(css2)
  assert css2.from_cache? and css2.css == "body { color: #222; }"
end

test "fetcher supports Brotli, stacked encodings, GIF/WebP images, and capped external scripts"
  br_html = Bytes.from_hex("0b0d803c68746d6c3e3c68313e4272204f4b3c2f68313e3c2f68746d6c3e03") or
    stop "br_html"
  stacked_js = Bytes.from_hex(
    "1f8b0800000000000003ebe66a28cfcc4bc92fd78b8f4f2ab2552a2e494cce4e4d51b2660600b53336f91a000000"
  ) or
    stop "stacked_js"
  webp_4x4 = Bytes.from_hex(
    "5249464624000000574542505650384c170000002f03c0000017201048da1f7a8df98ff98f55a05211fd0f00"
  ) or
    stop "webp_4x4"
  gif_1x1 = Bytes.from_hex(
    "47494638396101000100800000ff000000000021f90401000001002c00000000010001000002024401003b"
  ) or
    stop "gif_1x1"
  var big_pad = ""
  var bi = 0
  while bi < 3300
    big_pad = "#{big_pad}0123456789"
    bi += 1
  end

  net = Network.fake_scripted([
    (
      "GET",
      "/br.html",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html"), ("Content-Encoding", "br")],
            body: br_html
          )
        )
      ]
    ),
    (
      "GET",
      "/stacked.js",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/javascript"), ("Content-Encoding", "br, gzip")],
            body: stacked_js
          )
        )
      ]
    ),
    (
      "GET",
      "/huge.js",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/javascript")],
            body: "var x = \"#{big_pad}\";".bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/pic.webp",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/webp")],
            body: webp_4x4
          )
        )
      ]
    ),
    (
      "GET",
      "/dot.gif",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/gif")],
            body: gif_1x1
          )
        )
      ]
    )
  ])

  cfg = default_config()
  assert cfg.max_decompressed_bytes == 1048576
  assert Url.parse("http://example.org/") is Ok(base_url)
  assert Url.resolve(base_url, "/br.html") is Ok(br_url)
  assert fetch(net, Cookie.empty(), "GET", br_url, None, None, [], cfg) is Ok((br_resp, jar))
  assert br_resp.content_encoding == "br"
  assert Url.lossy_utf8(br_resp.body) == "<html><h1>Br OK</h1></html>"

  (scripts, jar1, tbl1) = fetch_scripts_with_crc_table(
    net,
    jar,
    base_url,
    ["/stacked.js", "/huge.js"],
    cfg,
    None
  )
  assert scripts.get("/stacked.js") == Some("window.__br=\"stacked\";")
  assert scripts.get("/huge.js") is None

  (imgs, broken_i, _, _) = fetch_images_with_crc_table(
    net,
    jar1,
    base_url,
    ["/pic.webp", "/dot.gif"],
    cfg,
    tbl1
  )
  assert broken_i.empty?
  assert imgs.size == 2
end
