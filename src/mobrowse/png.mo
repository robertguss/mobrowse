## Pure-Mo PNG image decoder and RGBA PNG encoder built on `Mobrowse.Gzip`.
module Mobrowse.Png
expose PngHeader(..),
DecodedImage(..),
rgba_to_base64,
base64_to_bytes,
parse_png_header,
decode_png,
encode_rgba_png,
decode_data_uri_png
use Mobrowse.Gzip

zero_byte = 0.to_byte or stop "zero_byte"

opaque_byte = 255.to_byte or stop "opaque_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "png byte_table"
)
  .to_list

png_sig = Bytes.from_hex("89504e470d0a1a0a") or stop "png_sig"

## Parsed PNG `IHDR` header metadata.
struct PngHeader
  width: Int
  height: Int
  bit_depth: Int
  color_type: Int
  interlace: Int
end

## Decoded raster RGBA image ready to stream across DisplayList / Canvas / SVG boundaries.
struct DecodedImage
  width: Int
  height: Int
  rgba_b64: Text
end

fn to_byte_fast(v: Int) : Byte
  byte_table.get(v % 256) or zero_byte
end

## Encodes `raw` bytes as standard RFC 4648 Base64 with `=` padding.
fn rgba_to_base64(raw: Bytes) : Text
  b64 = raw.to_base64url.replace("-", "+").replace("_", "/")
  rem = b64.byte_count.floor_mod(4)
  if rem == 2
    "#{b64}=="
  else if rem == 3
    "#{b64}="
  else
    b64
  end
end

## Decodes standard or URL-safe Base64 (ignoring whitespace and `=` padding) into raw `Bytes`.
fn base64_to_bytes(raw: Text) : Option(Bytes)
  cleaned = raw.trim.replace("\r", "").replace("\n", "").replace(" ", "").replace("\t", "").replace(
    "=",
    ""
  ).replace("+", "-").replace("/", "_")
  Bytes.from_base64url(cleaned)
end

fn read_u16_be(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  Some(b0.to_int * 256 + b1.to_int)
end

fn read_u32_be(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  b2 = try bs.get(at + 2)
  b3 = try bs.get(at + 3)
  Some(((b0.to_int * 256 + b1.to_int) * 256 + b2.to_int) * 256 + b3.to_int)
end

fn write_u32_be(v: Int) : List(Byte)
  u = v.floor_mod(4294967296)
  b3 = to_byte_fast(u % 256)
  q1 = u / 256
  b2 = to_byte_fast(q1 % 256)
  q2 = q1 / 256
  b1 = to_byte_fast(q2 % 256)
  b0 = to_byte_fast((q2 / 256) % 256)
  [b0, b1, b2, b3]
end

fn channels_for_color(color_type: Int, bit_depth: Int) : Option(Int)
  if color_type == 0
    if bit_depth == 1 or bit_depth == 2 or bit_depth == 4 or bit_depth == 8 or bit_depth == 16
      Some(1)
    else
      None
    end
  else if color_type == 2
    if bit_depth == 8 or bit_depth == 16: Some(3) else: None
  else if color_type == 3
    if bit_depth == 1 or bit_depth == 2 or bit_depth == 4 or bit_depth == 8: Some(1) else: None
  else if color_type == 4
    if bit_depth == 8 or bit_depth == 16: Some(2) else: None
  else if color_type == 6
    if bit_depth == 8 or bit_depth == 16: Some(4) else: None
  else
    None
  end
end

## Validates the 8-byte PNG signature and parses the leading `IHDR` header chunk.
fn parse_png_header(raw: Bytes) : Result(PngHeader, Text)
  return Error("PNG too short") if raw.size < 33
  if raw.slice(0, 8) != png_sig
    return Error("invalid PNG signature")
  end
  ihdr_len = try read_u32_be(raw, 8).or_fail("truncated IHDR length")
  return Error("invalid IHDR length") if ihdr_len != 13
  ctype = raw.slice(12, 16).decode_utf8 or ""
  return Error("first chunk is not IHDR") if ctype != "IHDR"

  w = try read_u32_be(raw, 16).or_fail("truncated IHDR width")
  h = try read_u32_be(raw, 20).or_fail("truncated IHDR height")
  bd = (raw.get(24) or zero_byte).to_int
  ct = (raw.get(25) or zero_byte).to_int
  comp = (raw.get(26) or zero_byte).to_int
  filt = (raw.get(27) or zero_byte).to_int
  interlace = (raw.get(28) or zero_byte).to_int

  return Error("invalid PNG dimensions") if w <= 0 or h <= 0 or w >= 268435456 or h >= 268435456
  return Error("unsupported PNG compression method") if comp != 0
  return Error("unsupported PNG filter method") if filt != 0
  return Error("unsupported PNG interlace method") if interlace != 0 and interlace != 1
  if channels_for_color(ct, bd) is None
    return Error("unsupported PNG color_type=#{ct} bit_depth=#{bd}")
  end
  Ok(PngHeader(width: w, height: h, bit_depth: bd, color_type: ct, interlace: interlace))
end

fn paeth_predictor(a: Int, b: Int, c: Int) : Int
  p = a + b - c
  pa = (p - a).abs
  pb = (p - b).abs
  pc = (p - c).abs
  if pa <= pb and pa <= pc
    a
  else if pb <= pc
    b
  else
    c
  end
end

fn make_zero_bytes(n: Int) : List(Byte)
  var out = []
  var i = 0
  while i < n
    out = out.append(zero_byte)
    i += 1
  end
  out
end

fn unfilter_scanlines(raw: Bytes, offset: Int, rows: Int, stride: Int, bpp: Int) : Result(
  (List(Bytes), Int),
  Text
)
  var pos = offset
  var prev = Bytes.empty
  var out_rows = []
  var y = 0
  while y < rows
    return Error("truncated PNG scanline data") if pos + 1 + stride > raw.size
    ftype = (raw.get(pos) or zero_byte).to_int
    pos += 1
    row_b = if ftype == 0
      raw.slice(pos, pos + stride)
    else if ftype == 1
      var cur = []
      var row_bytes = []
      var x = 0
      while x < stride
        fb = (raw.get(pos + x) or zero_byte).to_int
        left = if x >= bpp: cur.get(x - bpp) or 0 else: 0
        recon = (fb + left) % 256
        cur = cur.append(recon)
        row_bytes = row_bytes.append(to_byte_fast(recon))
        x += 1
      end
      Bytes.from_list(row_bytes)
    else if ftype == 2
      if prev.empty?
        raw.slice(pos, pos + stride)
      else
        var row_bytes = []
        var x = 0
        while x < stride
          fb = (raw.get(pos + x) or zero_byte).to_int
          up = (prev.get(x) or zero_byte).to_int
          recon = (fb + up) % 256
          row_bytes = row_bytes.append(to_byte_fast(recon))
          x += 1
        end
        Bytes.from_list(row_bytes)
      end
    else if ftype == 3
      var cur = []
      var row_bytes = []
      var x = 0
      has_prev? = not prev.empty?
      while x < stride
        fb = (raw.get(pos + x) or zero_byte).to_int
        left = if x >= bpp: cur.get(x - bpp) or 0 else: 0
        up = if has_prev?: (prev.get(x) or zero_byte).to_int else: 0
        recon = (fb + (left + up) / 2) % 256
        cur = cur.append(recon)
        row_bytes = row_bytes.append(to_byte_fast(recon))
        x += 1
      end
      Bytes.from_list(row_bytes)
    else if ftype == 4
      var cur = []
      var row_bytes = []
      var x = 0
      has_prev? = not prev.empty?
      while x < stride
        fb = (raw.get(pos + x) or zero_byte).to_int
        left = if x >= bpp: cur.get(x - bpp) or 0 else: 0
        up = if has_prev?: (prev.get(x) or zero_byte).to_int else: 0
        up_left = if has_prev? and x >= bpp: (prev.get(x - bpp) or zero_byte).to_int else: 0
        recon = (fb + paeth_predictor(left, up, up_left)) % 256
        cur = cur.append(recon)
        row_bytes = row_bytes.append(to_byte_fast(recon))
        x += 1
      end
      Bytes.from_list(row_bytes)
    else
      return Error("unsupported PNG scanline filter #{ftype}")
    end
    pos += stride
    prev = row_b
    out_rows = out_rows.append(row_b)
    y += 1
  end
  Ok((out_rows, pos))
end

fn scale_sample_to_u8(val: Int, bit_depth: Int) : Int
  if bit_depth == 1
    if val == 0: 0 else: 255
  else if bit_depth == 2
    val * 85
  else if bit_depth == 4
    val * 17
  else if bit_depth == 16
    val / 256
  else
    val
  end
end

fn decode_row_to_rgba_bytes(row: Bytes, width: Int, hdr: PngHeader, plte: Bytes, trns: Bytes) : Bytes
  bd = hdr.bit_depth
  ct = hdr.color_type
  if ct == 6 and bd == 8
    return row
  end
  var rgba = []
  if ct == 6
    var x = 0
    while x < width
      base = x * 8
      r = row.get(base) or zero_byte
      g = row.get(base + 2) or zero_byte
      b = row.get(base + 4) or zero_byte
      a = row.get(base + 6) or zero_byte
      rgba = rgba.append(r).append(g).append(b).append(a)
      x += 1
    end
  else if ct == 2
    has_key? = trns.size >= 6
    if bd == 8 and not has_key?
      var x = 0
      while x < width
        base = x * 3
        rgba = rgba.append(row.get(base) or zero_byte).append(row.get(base + 1) or zero_byte).append(
          row.get(base + 2) or zero_byte
        ).append(opaque_byte)
        x += 1
      end
    else
      step = if bd == 16: 6 else: 3
      off = if bd == 16: 2 else: 1
      kr = if has_key?: read_u16_be(trns, 0) or -1 else: -1
      kg = if has_key?: read_u16_be(trns, 2) or -1 else: -1
      kb = if has_key?: read_u16_be(trns, 4) or -1 else: -1
      var x = 0
      while x < width
        base = x * step
        rb = row.get(base) or zero_byte
        gb = row.get(base + off) or zero_byte
        bb = row.get(base + off * 2) or zero_byte
        ab = if has_key?
          sr = if bd == 16: read_u16_be(row, base) or -2 else: rb.to_int
          sg = if bd == 16: read_u16_be(row, base + 2) or -2 else: gb.to_int
          sb = if bd == 16: read_u16_be(row, base + 4) or -2 else: bb.to_int
          if sr == kr and sg == kg and sb == kb: zero_byte else: opaque_byte
        else
          opaque_byte
        end
        rgba = rgba.append(rb).append(gb).append(bb).append(ab)
        x += 1
      end
    end
  else if ct == 4
    step = if bd == 16: 4 else: 2
    a_off = if bd == 16: 2 else: 1
    var x = 0
    while x < width
      base = x * step
      vb = row.get(base) or zero_byte
      ab = row.get(base + a_off) or zero_byte
      rgba = rgba.append(vb).append(vb).append(vb).append(ab)
      x += 1
    end
  else if ct == 0
    has_key? = trns.size >= 2
    kgray = if has_key?: read_u16_be(trns, 0) or -1 else: -1
    if bd == 16
      var x = 0
      while x < width
        raw_v = read_u16_be(row, x * 2) or 0
        vb = to_byte_fast(raw_v / 256)
        ab = if has_key? and raw_v == kgray: zero_byte else: opaque_byte
        rgba = rgba.append(vb).append(vb).append(vb).append(ab)
        x += 1
      end
    else
      ppb = 8 / bd
      mask = if bd == 1: 1 else if bd == 2: 3 else if bd == 4: 15 else: 255
      var x = 0
      while x < width
        b = (row.get(x / ppb) or zero_byte).to_int
        shift = (ppb - 1 - (x % ppb)) * bd
        pow = if shift == 0: 1 else if shift == 1: 2 else if shift == 2: 4 else if shift == 3: 8 else if shift ==
          4: 16 else if shift == 5: 32 else if shift == 6: 64 else: 128
        raw_v = (b / pow) % (mask + 1)
        vb = to_byte_fast(scale_sample_to_u8(raw_v, bd))
        ab = if has_key? and raw_v == kgray: zero_byte else: opaque_byte
        rgba = rgba.append(vb).append(vb).append(vb).append(ab)
        x += 1
      end
    end
  else
    # color_type == 3: indexed palette
    if bd == 8
      var x = 0
      while x < width
        idx = (row.get(x) or zero_byte).to_int
        p_base = idx * 3
        rb = plte.get(p_base) or zero_byte
        gb = plte.get(p_base + 1) or zero_byte
        bb = plte.get(p_base + 2) or zero_byte
        ab = if idx < trns.size: trns.get(idx) or zero_byte else: opaque_byte
        rgba = rgba.append(rb).append(gb).append(bb).append(ab)
        x += 1
      end
    else
      ppb = 8 / bd
      mask = if bd == 1: 1 else if bd == 2: 3 else if bd == 4: 15 else: 255
      var x = 0
      while x < width
        b = (row.get(x / ppb) or zero_byte).to_int
        shift = (ppb - 1 - (x % ppb)) * bd
        pow = if shift == 0: 1 else if shift == 1: 2 else if shift == 2: 4 else if shift == 3: 8 else if shift ==
          4: 16 else if shift == 5: 32 else if shift == 6: 64 else: 128
        idx = (b / pow) % (mask + 1)
        p_base = idx * 3
        rb = plte.get(p_base) or zero_byte
        gb = plte.get(p_base + 1) or zero_byte
        bb = plte.get(p_base + 2) or zero_byte
        ab = if idx < trns.size: trns.get(idx) or zero_byte else: opaque_byte
        rgba = rgba.append(rb).append(gb).append(bb).append(ab)
        x += 1
      end
    end
  end
  Bytes.from_list(rgba)
end

fn compute_output_dims(src_w: Int, src_h: Int, max_dim: Int) : (Int, Int)
  max_side = if src_w > src_h: src_w else: src_h
  if max_dim > 0 and max_side > max_dim
    nw = if src_w >= src_h
      max_dim
    else
      v = (src_w * max_dim) / src_h
      if v < 1: 1 else: v
    end
    nh = if src_h >= src_w
      max_dim
    else
      v = (src_h * max_dim) / src_w
      if v < 1: 1 else: v
    end
    (nw, nh)
  else
    (src_w, src_h)
  end
end

fn sample_rgba_row(srow: Bytes, src_w: Int, out_w: Int) : Bytes
  var bs = []
  var ox = 0
  while ox < out_w
    sx = (ox * src_w) / out_w
    base = sx * 4
    bs = bs.append(srow.get(base) or zero_byte).append(srow.get(base + 1) or zero_byte).append(
      srow.get(base + 2) or zero_byte
    ).append(srow.get(base + 3) or zero_byte)
    ox += 1
  end
  Bytes.from_list(bs)
end

fn downsample_rgba_bytes(src_rows: List(Bytes), src_w: Int, src_h: Int, out_w: Int, out_h: Int) : Bytes
  if out_w == src_w and out_h == src_h
    return Bytes.join(src_rows)
  end
  var out_rows = []
  var oy = 0
  while oy < out_h
    sy = (oy * src_h) / out_h
    srow = src_rows.get(sy) or Bytes.empty
    out_rows = out_rows.append(sample_rgba_row(srow, src_w, out_w))
    oy += 1
  end
  Bytes.join(out_rows)
end

adam7_x0 = [0, 4, 0, 2, 0, 1, 0]
adam7_dx = [8, 8, 4, 4, 2, 2, 1]
adam7_y0 = [0, 0, 4, 0, 2, 0, 1]
adam7_dy = [8, 8, 4, 4, 2, 2, 1]

## Decodes a PNG byte stream (color types `0/2/3/4/6`, non-interlaced and Adam7) into packed RGBA Base64.
## Enforces `max_pixels` before `IDAT` decompression and nearest-neighbor downscales to `max_out_dim`.
fn decode_png(raw: Bytes, max_pixels: Int, max_out_dim: Int) : Result(DecodedImage, Text)
  hdr = try parse_png_header(raw)
  pixels = hdr.width * hdr.height
  if max_pixels > 0 and pixels > max_pixels
    return Error("PNG exceeds max pixel cap (#{hdr.width}x#{hdr.height})")
  end
  channels = try channels_for_color(hdr.color_type, hdr.bit_depth).or_fail("invalid PNG format")
  bpp = max_i((channels * hdr.bit_depth + 7) / 8, 1)

  var pos = 8
  var plte = Bytes.empty
  var trns = Bytes.empty
  var idat_parts = []
  var total_idat = 0
  var saw_iend? = false

  while pos + 12 <= raw.size
    clen = try read_u32_be(raw, pos).or_fail("truncated PNG chunk length")
    return Error("invalid PNG chunk length") if clen < 0 or
      clen > 4194304 or
      pos + 12 + clen > raw.size
    ctype = raw.slice(pos + 4, pos + 8).decode_utf8 or ""
    body_start = pos + 8
    body_end = body_start + clen
    expected_crc = try read_u32_be(raw, body_end).or_fail("truncated PNG chunk CRC")
    actual_crc = Gzip.crc32(raw.slice(pos + 4, body_end))
    if actual_crc != expected_crc
      return Error("PNG #{ctype} CRC-32 mismatch")
    end
    payload = raw.slice(body_start, body_end)
    if ctype == "PLTE"
      if clen % 3 != 0 or clen > 768
        return Error("invalid PNG PLTE length")
      end
      plte = payload
    else if ctype == "tRNS"
      trns = payload
    else if ctype == "IDAT"
      total_idat += clen
      return Error("compressed PNG IDAT too large") if total_idat > 2097152
      idat_parts = idat_parts.append(payload)
    else if ctype == "IEND"
      saw_iend? = true
      break
    end
    pos = body_end + 4
  end

  return Error("missing PNG IDAT chunks") if idat_parts.empty?
  return Error("missing PNG PLTE chunk") if hdr.color_type == 3 and plte.empty?
  _ = saw_iend?

  full_stride = (hdr.width * channels * hdr.bit_depth + 7) / 8
  max_decomp = if hdr.interlace == 0
    hdr.height * (1 + full_stride)
  else
    var sum_b = 0
    var p = 0
    while p < 7
      x0 = adam7_x0.get(p) or 0
      dx = adam7_dx.get(p) or 1
      y0 = adam7_y0.get(p) or 0
      dy = adam7_dy.get(p) or 1
      if hdr.width > x0 and hdr.height > y0
        pw = (hdr.width - x0 + dx - 1) / dx
        ph = (hdr.height - y0 + dy - 1) / dy
        p_stride = (pw * channels * hdr.bit_depth + 7) / 8
        sum_b += ph * (1 + p_stride)
      end
      p += 1
    end
    sum_b
  end

  zlib_stream = if idat_parts.size == 1: idat_parts.first or Bytes.empty else: Bytes.join(
    idat_parts
  )
  decomp = try Gzip.decompress_zlib(zlib_stream, max_decomp + 64)

  (out_w, out_h) = compute_output_dims(hdr.width, hdr.height, max_out_dim)
  out_bytes = if hdr.interlace == 0
    (scanlines, _) = try unfilter_scanlines(decomp, 0, hdr.height, full_stride, bpp)
    if out_w == hdr.width and out_h == hdr.height
      if hdr.color_type == 6 and hdr.bit_depth == 8
        Bytes.join(scanlines)
      else
        var rgba_rows = []
        for row in scanlines
          rgba_rows = rgba_rows.append(decode_row_to_rgba_bytes(row, hdr.width, hdr, plte, trns))
        end
        Bytes.join(rgba_rows)
      end
    else
      var out_rows = []
      var prev_sy = -1
      var prev_srow = Bytes.empty
      var oy = 0
      while oy < out_h
        sy = (oy * hdr.height) / out_h
        srow = if sy == prev_sy
          prev_srow
        else
          raw_row = scanlines.get(sy) or Bytes.empty
          dec_row = decode_row_to_rgba_bytes(raw_row, hdr.width, hdr, plte, trns)
          prev_sy = sy
          prev_srow = dec_row
          dec_row
        end
        out_rows = out_rows.append(sample_rgba_row(srow, hdr.width, out_w))
        oy += 1
      end
      Bytes.join(out_rows)
    end
  else
    blank_row = make_zero_bytes(hdr.width * 4)
    var img_rows = []
    var y = 0
    while y < hdr.height
      img_rows = img_rows.append(blank_row)
      y += 1
    end
    var dec_pos = 0
    var p = 0
    while p < 7
      x0 = adam7_x0.get(p) or 0
      dx = adam7_dx.get(p) or 1
      y0 = adam7_y0.get(p) or 0
      dy = adam7_dy.get(p) or 1
      if hdr.width > x0 and hdr.height > y0
        pw = (hdr.width - x0 + dx - 1) / dx
        ph = (hdr.height - y0 + dy - 1) / dy
        p_stride = (pw * channels * hdr.bit_depth + 7) / 8
        (p_lines, next_pos) = try unfilter_scanlines(decomp, dec_pos, ph, p_stride, bpp)
        dec_pos = next_pos
        for (py, prow) in p_lines.enumerate
          dst_y = y0 + py * dy
          row_pxs = decode_row_to_rgba_bytes(prow, pw, hdr, plte, trns)
          var dst_row = img_rows.get(dst_y) or blank_row
          var px = 0
          while px < pw
            dst_x = x0 + px * dx
            src_b = px * 4
            dst_b = dst_x * 4
            dst_row = (
              (dst_row.set(dst_b, row_pxs.get(src_b) or zero_byte) or stop "a7 set 0").set(
                dst_b + 1,
                row_pxs.get(src_b + 1) or zero_byte
              ) or
                stop "a7 set 1"
            )
            dst_row = (
              (dst_row.set(dst_b + 2, row_pxs.get(src_b + 2) or zero_byte) or stop "a7 set 2").set(
                dst_b + 3,
                row_pxs.get(src_b + 3) or zero_byte
              ) or
                stop "a7 set 3"
            )
            px += 1
          end
          img_rows = img_rows.set(dst_y, dst_row) or stop "a7 row set"
        end
      end
      p += 1
    end
    var rgba_rows = []
    for r in img_rows
      rgba_rows = rgba_rows.append(Bytes.from_list(r))
    end
    downsample_rgba_bytes(rgba_rows, hdr.width, hdr.height, out_w, out_h)
  end

  Ok(DecodedImage(width: out_w, height: out_h, rgba_b64: rgba_to_base64(out_bytes)))
end

fn max_i(a: Int, b: Int) : Int
  if a > b: a else: b
end

fn make_chunk(chunk_type: Text, data: Bytes) : Bytes
  type_bytes = chunk_type.bytes
  len_bytes = Bytes.from_list(write_u32_be(data.size))
  crc_input = Bytes.join([type_bytes, data])
  crc_bytes = Bytes.from_list(write_u32_be(Gzip.crc32(crc_input)))
  Bytes.join([len_bytes, type_bytes, data, crc_bytes])
end

## Encodes packed 8-bit `rgba` bytes (`width * height * 4`) into a valid standalone PNG byte stream.
fn encode_rgba_png(width: Int, height: Int, rgba: Bytes) : Bytes
  var ihdr_list = []
  for b in write_u32_be(width)
    ihdr_list = ihdr_list.append(b)
  end
  for b in write_u32_be(height)
    ihdr_list = ihdr_list.append(b)
  end
  ihdr_list = ihdr_list.append(to_byte_fast(8)).append(to_byte_fast(6)).append(to_byte_fast(0))
    .append(to_byte_fast(0)).append(to_byte_fast(0))
  ihdr_chunk = make_chunk("IHDR", Bytes.from_list(ihdr_list))

  row_bytes = width * 4
  var scan_parts = []
  var y = 0
  while y < height
    start = y * row_bytes
    row_slice = if start + row_bytes <= rgba.size
      rgba.slice(start, start + row_bytes)
    else
      Bytes.empty
    end
    scan_parts = scan_parts.append(Bytes.from_list([zero_byte])).append(row_slice)
    y += 1
  end
  raw_scan = Bytes.join(scan_parts)

  # Wrap raw scanlines in RFC 1950 zlib header + uncompressed RFC 1951 stored blocks + Adler-32
  var zlib_parts = [Bytes.from_list([to_byte_fast(0x78), to_byte_fast(0x01)])]
  if raw_scan.empty?
    zlib_parts = zlib_parts.append(Bytes.from_hex("010000ffff") or Bytes.empty)
  else
    var off = 0
    while off < raw_scan.size
      rem = raw_scan.size - off
      blk_len = if rem > 65535: 65535 else: rem
      last_flag = if off + blk_len >= raw_scan.size: 1 else: 0
      nlen = 65535 - blk_len
      blk_hdr = Bytes.from_list([
        to_byte_fast(last_flag),
        to_byte_fast(blk_len % 256),
        to_byte_fast(blk_len / 256),
        to_byte_fast(nlen % 256),
        to_byte_fast(nlen / 256)
      ])
      zlib_parts = zlib_parts.append(blk_hdr).append(raw_scan.slice(off, off + blk_len))
      off += blk_len
    end
  end
  adler = Gzip.adler32(raw_scan)
  zlib_parts = zlib_parts.append(Bytes.from_list(write_u32_be(adler)))
  idat_chunk = make_chunk("IDAT", Bytes.join(zlib_parts))
  iend_chunk = make_chunk("IEND", Bytes.empty)
  Bytes.join([png_sig, ihdr_chunk, idat_chunk, iend_chunk])
end

## Decodes a `data:image/png;base64,...` data URI into a `DecodedImage`.
fn decode_data_uri_png(src: Text, max_pixels: Int, max_out_dim: Int) : Result(DecodedImage, Text)
  trimmed = src.trim
  low = trimmed.ascii_lowercase
  return Error("not a base64 PNG data URI") if not low.starts_with?("data:image/png")
  marker = ";base64,"
  tbs = trimmed.bytes
  lbs = low.bytes
  mbs = marker.bytes
  var found_idx = -1
  var i = 0
  while i + mbs.size <= lbs.size
    if lbs.slice(i, i + mbs.size) == mbs
      found_idx = i
      break
    end
    i += 1
  end
  return Error("expected ;base64, in PNG data URI") if found_idx < 0
  b64 = (tbs.slice(found_idx + mbs.size, tbs.size).decode_utf8 or "").trim
  raw = try base64_to_bytes(b64).or_fail("invalid PNG base64 data")
  decode_png(raw, max_pixels, max_out_dim)
end

test "PNG encoder/decoder round-trip, filters 1-4, palette PLTE+tRNS, downscale, and guards"
  # 2x2 RGBA round-trip
  px = Bytes.from_hex("ff0000ff00ff00ff0000ffff11223380") or stop "px hex"
  png_bytes = encode_rgba_png(2, 2, px)
  assert decode_png(png_bytes, 1024, 160) is Ok(img)
  assert img.width == 2 and img.height == 2
  assert base64_to_bytes(img.rgba_b64) == Some(px)

  # Downscale 4x2 -> 2x1 when max_out_dim = 2
  wide_px = Bytes.from_hex("ff0000ff00ff00ff0000ffffffffffff111111ff222222ff333333ff444444ff") or
    stop "wide"
  wide_png = encode_rgba_png(4, 2, wide_px)
  assert decode_png(wide_png, 1024, 2) is Ok(scaled)
  assert scaled.width == 2 and scaled.height == 1

  # Bomb guard rejects huge dimensions before decompressing IDAT
  bad_dim = decode_png(wide_png, 4, 160)
  assert bad_dim is Error(_)

  # Bad CRC rejected
  corrupted = Bytes.join([
    png_bytes.slice(0, png_bytes.size - 15),
    Bytes.from_hex("00") or Bytes.empty,
    png_bytes.slice(png_bytes.size - 14, png_bytes.size)
  ])
  assert decode_png(corrupted, 1024, 160) is Error(_)

  # Test filters 1 (Sub), 2 (Up), 3 (Average), and 4 (Paeth) on 1-channel grayscale images
  ihdr_g3 = Bytes.from_list(
    write_u32_be(2).concat(write_u32_be(3)).concat([
      to_byte_fast(8),
      to_byte_fast(0),
      zero_byte,
      zero_byte,
      zero_byte
    ])
  )
  # Row0(Sub): 100, +40 -> [100, 140]; Row1(Up): +10, +20 -> [110, 160]; Row2(Avg): 15+55=70, 25+115=140 -> [70, 140]
  g_scan = Bytes.from_hex("016428020a14030f19") or stop "gscan"
  g_hdr = Bytes.from_list([to_byte_fast(0x78), to_byte_fast(0x01)])
  g_blk = Bytes.from_list([
    to_byte_fast(1),
    to_byte_fast(9),
    zero_byte,
    to_byte_fast(246),
    to_byte_fast(255)
  ])
  g_zlib = Bytes.join([g_hdr, g_blk, g_scan, Bytes.from_list(write_u32_be(Gzip.adler32(g_scan)))])
  g_png = Bytes.join([
    png_sig,
    make_chunk("IHDR", ihdr_g3),
    make_chunk("IDAT", g_zlib),
    make_chunk("IEND", Bytes.empty)
  ])
  assert decode_png(g_png, 64, 64) is Ok(g_img)
  expected_g = Bytes.from_hex("646464ff8c8c8cff6e6e6effa0a0a0ff464646ff8c8c8cff") or stop "exp_g"
  assert base64_to_bytes(g_img.rgba_b64) == Some(expected_g)

  # Filter 4 (Paeth) on 2x2 grayscale: Row0=[100,140], Row1 Paeth [206, 10] -> [50, 110]
  ihdr_g2 = Bytes.from_list(
    write_u32_be(2).concat(write_u32_be(2)).concat([
      to_byte_fast(8),
      to_byte_fast(0),
      zero_byte,
      zero_byte,
      zero_byte
    ])
  )
  p4_scan = Bytes.from_hex("00648c04ce0a") or stop "p4scan"
  p4_blk = Bytes.from_list([
    to_byte_fast(1),
    to_byte_fast(6),
    zero_byte,
    to_byte_fast(249),
    to_byte_fast(255)
  ])
  p4_zlib = Bytes.join([
    g_hdr,
    p4_blk,
    p4_scan,
    Bytes.from_list(write_u32_be(Gzip.adler32(p4_scan)))
  ])
  p4_png = Bytes.join([
    png_sig,
    make_chunk("IHDR", ihdr_g2),
    make_chunk("IDAT", p4_zlib),
    make_chunk("IEND", Bytes.empty)
  ])
  assert decode_png(p4_png, 64, 64) is Ok(p4_img)
  expected_p4 = Bytes.from_hex("646464ff8c8c8cff323232ff6e6e6eff") or stop "exp_p4"
  assert base64_to_bytes(p4_img.rgba_b64) == Some(expected_p4)

  # Indexed PLTE + tRNS (2x1: palette idx 0 = transparent red, idx 1 = opaque green)
  ihdr_p = Bytes.from_list(
    write_u32_be(2).concat(write_u32_be(1)).concat([
      to_byte_fast(8),
      to_byte_fast(3),
      zero_byte,
      zero_byte,
      zero_byte
    ])
  )
  plte_c = make_chunk("PLTE", Bytes.from_hex("ff000000ff00") or Bytes.empty)
  trns_c = make_chunk("tRNS", Bytes.from_hex("00") or Bytes.empty)
  p_scan = Bytes.from_hex("000001") or stop "pscan"
  p_blk = Bytes.from_list([
    to_byte_fast(1),
    to_byte_fast(3),
    zero_byte,
    to_byte_fast(252),
    to_byte_fast(255)
  ])
  p_zlib = Bytes.join([g_hdr, p_blk, p_scan, Bytes.from_list(write_u32_be(Gzip.adler32(p_scan)))])
  p_png = Bytes.join([
    png_sig,
    make_chunk("IHDR", ihdr_p),
    plte_c,
    trns_c,
    make_chunk("IDAT", p_zlib),
    make_chunk("IEND", Bytes.empty)
  ])
  assert decode_png(p_png, 64, 64) is Ok(p_img)
  expected_p = Bytes.from_hex("ff00000000ff00ff") or stop "exp_p"
  assert base64_to_bytes(p_img.rgba_b64) == Some(expected_p)

  # Data URI decode works
  uri = "data:image/png;base64,#{rgba_to_base64(png_bytes)}"
  assert decode_data_uri_png(uri, 64, 64) is Ok(d_img)
  assert d_img.width == 2 and d_img.height == 2

  # 24-bit RGB (ct == 2, bd == 8) with row-0 Up filter (prev empty fast path) and 2x2 -> 1x1 downscale
  ihdr_rgb = Bytes.from_list(
    write_u32_be(2).concat(write_u32_be(2)).concat([
      to_byte_fast(8),
      to_byte_fast(2),
      zero_byte,
      zero_byte,
      zero_byte
    ])
  )
  rgb_scan = Bytes.from_hex("0210203040506000010203040506") or stop "rgb_scan"
  rgb_blk = Bytes.from_list([
    to_byte_fast(1),
    to_byte_fast(14),
    zero_byte,
    to_byte_fast(241),
    to_byte_fast(255)
  ])
  rgb_zlib = Bytes.join([
    g_hdr,
    rgb_blk,
    rgb_scan,
    Bytes.from_list(write_u32_be(Gzip.adler32(rgb_scan)))
  ])
  rgb_png = Bytes.join([
    png_sig,
    make_chunk("IHDR", ihdr_rgb),
    make_chunk("IDAT", rgb_zlib),
    make_chunk("IEND", Bytes.empty)
  ])
  assert decode_png(rgb_png, 64, 1) is Ok(rgb_img)
  assert rgb_img.width == 1 and rgb_img.height == 1
  assert base64_to_bytes(rgb_img.rgba_b64) == Some(Bytes.from_hex("102030ff") or Bytes.empty)
end
