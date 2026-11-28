## Pure-Mo GIF87a and GIF89a image decoder (palette LZW, transparency, interlacing, and downscaling).
module Mobrowse.Gif
expose is_gif_bytes?, decode_gif, decode_data_uri_gif
use Mobrowse.Png

zero_byte = 0.to_byte or stop "zero_byte"

opaque_byte = 255.to_byte or stop "opaque_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "gif byte_table"
)
  .to_list

pow2_tbl = [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536]

gif87a = "GIF87a".bytes

gif89a = "GIF89a".bytes

fn to_byte_fast(v: Int) : Byte
  byte_table.get(v % 256) or zero_byte
end

fn pow2(n: Int) : Int
  pow2_tbl.get(n) or 1
end

fn read_u16_le(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  Some(b0.to_int + b1.to_int * 256)
end

## Returns `true` if `raw` begins with a `GIF87a` or `GIF89a` header.
fn is_gif_bytes?(raw: Bytes) : Bool
  return false if raw.size < 14
  hdr = raw.slice(0, 6)
  hdr == gif87a or hdr == gif89a
end

fn read_palette(raw: Bytes, pos: Int, count: Int) : Result((List((Byte, Byte, Byte)), Int), Text)
  end_pos = pos + count * 3
  return Error("truncated GIF color table") if end_pos > raw.size
  var out = []
  var i = pos
  while i < end_pos
    r = raw.get(i) or zero_byte
    g = raw.get(i + 1) or zero_byte
    b = raw.get(i + 2) or zero_byte
    out = out.append((r, g, b))
    i += 3
  end
  Ok((out, end_pos))
end

fn collect_subblocks(raw: Bytes, pos0: Int) : Result((Bytes, Int), Text)
  var pos = pos0
  var parts = []
  while pos < raw.size
    sz = (raw.get(pos) or zero_byte).to_int
    pos += 1
    break if sz == 0
    return Error("truncated GIF data sub-block") if pos + sz > raw.size
    parts = parts.append(raw.slice(pos, pos + sz))
    pos += sz
  end
  Ok((Bytes.join(parts), pos))
end

struct LzwDict
  prefix: List(Int)
  suffix: List(Int)
  first: List(Int)
end

fn make_initial_lzw_dict(clear_code: Int) : LzwDict
  var p = []
  var s = []
  var f = []
  var i = 0
  while i < clear_code + 2
    p = p.append(-1)
    s = s.append(i)
    f = f.append(i)
    i += 1
  end
  LzwDict(prefix: p, suffix: s, first: f)
end

fn emit_lzw_code(d: LzwDict, code: Int, out0: List(Int), max_out: Int) : List(Int)
  var stack = []
  var cur = code
  var guard = 0
  while cur >= 0 and guard <= 4096
    stack = stack.append(d.suffix.get(cur) or 0)
    cur = d.prefix.get(cur) or -1
    guard += 1
  end
  var out = out0
  var i = stack.size - 1
  while i >= 0 and out.size < max_out
    out = out.append(stack.get(i) or 0)
    i -= 1
  end
  out
end

fn decode_lzw_indices(stream: Bytes, min_cs: Int, max_out: Int) : Result(List(Int), Text)
  return Error("invalid GIF LZW code size") if min_cs < 2 or min_cs > 8
  clear_code = pow2(min_cs)
  eoi_code = clear_code + 1
  var dict = make_initial_lzw_dict(clear_code)
  var code_sz = min_cs + 1
  var next_code = eoi_code + 1
  var limit = pow2(code_sz)
  var old_code = -1

  var pos = 0
  var buf = 0
  var cnt = 0
  var out = []
  n = stream.size
  while out.size < max_out
    while cnt < code_sz and pos < n
      b = (stream.get(pos) or zero_byte).to_int
      buf += b * pow2(cnt)
      pos += 1
      cnt += 8
    end
    break if cnt < code_sz
    code = buf % pow2(code_sz)
    buf = buf / pow2(code_sz)
    cnt -= code_sz

    if code == clear_code
      dict = make_initial_lzw_dict(clear_code)
      code_sz = min_cs + 1
      next_code = eoi_code + 1
      limit = pow2(code_sz)
      old_code = -1
      continue
    end
    break if code == eoi_code

    if old_code < 0
      break if code >= next_code
      out = out.append(code)
      old_code = code
      continue
    end

    if code < next_code
      out = emit_lzw_code(dict, code, out, max_out)
      first_k = dict.first.get(code) or 0
      if next_code < 4096
        dict.prefix = dict.prefix.append(old_code)
        dict.suffix = dict.suffix.append(first_k)
        dict.first = dict.first.append(dict.first.get(old_code) or 0)
        next_code += 1
        if next_code == limit and code_sz < 12
          code_sz += 1
          limit = limit * 2
        end
      end
      old_code = code
    else if code == next_code
      first_old = dict.first.get(old_code) or 0
      out = emit_lzw_code(dict, old_code, out, max_out)
      if out.size < max_out
        out = out.append(first_old)
      end
      if next_code < 4096
        dict.prefix = dict.prefix.append(old_code)
        dict.suffix = dict.suffix.append(first_old)
        dict.first = dict.first.append(first_old)
        next_code += 1
        if next_code == limit and code_sz < 12
          code_sz += 1
          limit = limit * 2
        end
      end
      old_code = code
    else
      break
    end
  end
  Ok(out)
end

fn interlace_row_map(img_h: Int) : List(Int)
  var out = []
  var pass = 0
  starts = [0, 4, 2, 1]
  steps = [8, 8, 4, 2]
  while pass < 4
    var y = starts.get(pass) or 0
    st = steps.get(pass) or 8
    while y < img_h
      out = out.append(y)
      y += st
    end
    pass += 1
  end
  out
end

fn repeat_bytes(val: Byte, count: Int) : List(Byte)
  return [] if count <= 0
  var chunk = [val]
  while chunk.size * 2 <= count
    chunk = chunk.concat(chunk)
  end
  rem = count - chunk.size
  if rem > 0: chunk.concat(chunk.take(rem)) else: chunk
end

fn compose_canvas_rgba(
  cw: Int,
  ch: Int,
  ix: Int,
  iy: Int,
  iw: Int,
  ih: Int,
  interlaced?: Bool,
  indices: List(Int),
  pal: List((Byte, Byte, Byte)),
  trans_idx: Option(Int)
) : Bytes
  var pixels = repeat_bytes(zero_byte, cw * ch * 4)
  row_map = if interlaced?: interlace_row_map(ih) else: []
  var sy = 0
  while sy < ih
    dst_y = iy + (if interlaced?: (row_map.get(sy) or sy) else: sy)
    if dst_y >= 0 and dst_y < ch
      var sx = 0
      while sx < iw
        dst_x = ix + sx
        if dst_x >= 0 and dst_x < cw
          cidx = indices.get(sy * iw + sx) or 0
          skip? = case trans_idx
            Some(ti): cidx == ti
            None: false
          end
          if not skip?
            (cr, cg, cb) = pal.get(cidx) or (zero_byte, zero_byte, zero_byte)
            off = (dst_y * cw + dst_x) * 4
            pixels = pixels.set(off, cr) or pixels
            pixels = pixels.set(off + 1, cg) or pixels
            pixels = pixels.set(off + 2, cb) or pixels
            pixels = pixels.set(off + 3, opaque_byte) or pixels
          end
        end
        sx += 1
      end
    end
    sy += 1
  end
  Bytes.from_list(pixels)
end

fn downsample_rgba(raw: Bytes, w: Int, h: Int, out_w: Int, out_h: Int) : Bytes
  return raw if w == out_w and h == out_h
  var out = []
  var oy = 0
  while oy < out_h
    sy = oy * h / out_h
    var ox = 0
    while ox < out_w
      sx = ox * w / out_w
      off = (sy * w + sx) * 4
      out = out.append(raw.get(off) or zero_byte).append(raw.get(off + 1) or zero_byte).append(
        raw.get(off + 2) or zero_byte
      ).append(raw.get(off + 3) or zero_byte)
      ox += 1
    end
    oy += 1
  end
  Bytes.from_list(out)
end

fn target_dims(w: Int, h: Int, max_out_dim: Int) : (Int, Int)
  return (w, h) if w <= max_out_dim and h <= max_out_dim
  if w >= h
    nh = h * max_out_dim / w
    (max_out_dim, if nh > 0: nh else: 1)
  else
    nw = w * max_out_dim / h
    (if nw > 0: nw else: 1, max_out_dim)
  end
end

## Decodes the first frame of a GIF87a/GIF89a byte stream within `max_pixels` and scales to `max_out_dim`.
fn decode_gif(raw: Bytes, max_pixels: Int, max_out_dim: Int) : Result(Png.DecodedImage, Text)
  return Error("not a GIF image") if not is_gif_bytes?(raw)
  cw = try read_u16_le(raw, 6).or_fail("truncated GIF width")
  ch = try read_u16_le(raw, 8).or_fail("truncated GIF height")
  if cw <= 0 or ch <= 0 or cw > 16384 or ch > 16384 or cw * ch > max_pixels
    return Error("GIF dimensions exceed pixel limit (#{cw}x#{ch})")
  end
  packed = (raw.get(10) or zero_byte).to_int
  has_gct? = (packed / 128) % 2 == 1
  var pos = 13
  var gct = []
  if has_gct?
    gct_sz = pow2((packed % 8) + 1)
    (pal, next_p) = try read_palette(raw, pos, gct_sz)
    gct = pal
    pos = next_p
  end

  var trans_idx = None
  while pos < raw.size
    intro = (raw.get(pos) or zero_byte).to_int
    pos += 1
    if intro == 0x3b
      return Error("GIF contains no image frame")
    else if intro == 0x21
      return Error("truncated GIF extension") if pos >= raw.size
      label = (raw.get(pos) or zero_byte).to_int
      pos += 1
      (ext_bytes, next_p) = try collect_subblocks(raw, pos)
      pos = next_p
      if label == 0xf9 and ext_bytes.size >= 4
        gce_packed = (ext_bytes.get(0) or zero_byte).to_int
        if gce_packed % 2 == 1
          trans_idx = Some((ext_bytes.get(3) or zero_byte).to_int)
        else
          trans_idx = None
        end
      end
    else if intro == 0x2c
      return Error("truncated GIF image descriptor") if pos + 9 > raw.size
      ix = read_u16_le(raw, pos) or 0
      iy = read_u16_le(raw, pos + 2) or 0
      iw = read_u16_le(raw, pos + 4) or 0
      ih = read_u16_le(raw, pos + 6) or 0
      ipacked = (raw.get(pos + 8) or zero_byte).to_int
      pos += 9
      return Error("invalid GIF frame size") if iw <= 0 or ih <= 0 or iw * ih > max_pixels
      var pal = gct
      if (ipacked / 128) % 2 == 1
        lct_sz = pow2((ipacked % 8) + 1)
        (lpal, next_p) = try read_palette(raw, pos, lct_sz)
        pal = lpal
        pos = next_p
      end
      return Error("truncated GIF LZW stream") if pos >= raw.size
      min_cs = (raw.get(pos) or zero_byte).to_int
      pos += 1
      (lzw_bytes, _) = try collect_subblocks(raw, pos)
      indices = try decode_lzw_indices(lzw_bytes, min_cs, iw * ih)
      interlaced? = (ipacked / 64) % 2 == 1
      rgba = compose_canvas_rgba(cw, ch, ix, iy, iw, ih, interlaced?, indices, pal, trans_idx)
      (out_w, out_h) = target_dims(cw, ch, max_out_dim)
      scaled = downsample_rgba(rgba, cw, ch, out_w, out_h)
      return Ok(Png.DecodedImage(width: out_w, height: out_h, rgba_b64: Png.rgba_to_base64(scaled)))
    else
      return Error("unexpected GIF block byte 0x#{intro}")
    end
  end
  Error("GIF missing image descriptor")
end

## Decodes a `data:image/gif;base64,...` data URI into a `Png.DecodedImage`.
fn decode_data_uri_gif(src: Text, max_pixels: Int, max_out_dim: Int) : Result(
  Png.DecodedImage,
  Text
)
  trimmed = src.trim
  low = trimmed.ascii_lowercase
  return Error("not a base64 GIF data URI") if not low.starts_with?("data:image/gif")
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
  return Error("expected ;base64, in GIF data URI") if found_idx < 0
  b64 = (tbs.slice(found_idx + mbs.size, tbs.size).decode_utf8 or "").trim
  raw = try Png.base64_to_bytes(b64).or_fail("invalid GIF base64 data")
  decode_gif(raw, max_pixels, max_out_dim)
end

test "GIF87a, transparent GIF89a, interlaced GIF, data URI, and pixel-cap guard"
  # 4x4 GIF87a checkerboard
  chk = Bytes.from_hex("47494638376104000400f000009999990000002c0000000004000400000204848f0905003b") or
    stop "chk"
  assert is_gif_bytes?(chk)
  assert decode_gif(chk, 4096, 160) is Ok(d_chk)
  assert d_chk.width == 4 and d_chk.height == 4

  # 4x4 transparent GIF89a (top-left transparent, top-right red, bottom-left green, bottom-right blue)
  trans = Bytes.from_hex(
    "47494638396104000400f10000ff000000ff000000ff00000021f904010000030021ff0b496d6167654d616769636b0e67616d6d613d302e343534353435002c0000000004000400000207dc00861122ec0a003b"
  ) or
    stop "trans"
  assert decode_gif(trans, 4096, 160) is Ok(d_tr)
  assert d_tr.width == 4 and d_tr.height == 4
  rgba_tr = Png.base64_to_bytes(d_tr.rgba_b64) or stop "tr bytes"
  # (0, 0) transparent: alpha == 0
  assert (rgba_tr.get(3) or opaque_byte).to_int == 0
  # (2, 0) opaque red
  assert (rgba_tr.get(8) or zero_byte).to_int == 255
  assert (rgba_tr.get(11) or zero_byte).to_int == 255
  # (0, 2) opaque green
  assert (rgba_tr.get(32 + 1) or zero_byte).to_int == 255
  # (3, 3) opaque blue
  assert (rgba_tr.get(60 + 2) or zero_byte).to_int == 255

  # 16x16 interlaced GIF gradient
  interl = Bytes.from_hex(
    "47494638396110001000f30000ff0000ee0011dd0022cc0033bb0044aa00559900668800777700886600995500aa4400bb3300cc2200dd1100ee0000ff21f904000000000021ff0b496d6167654d616769636b0e67616d6d613d302e343534353435002c000000001000100040044e10c8492b4038eb8d88ff60483064699e8ca0ae6c2b18702ccf8662df78ae387cefff8e8070482c0606c8a4723928389fd068e140ad5aaf878476cbed2616e0b078bc6898cfe874e3c16ebbdf8f08003b"
  ) or
    stop "interl"
  assert decode_gif(interl, 4096, 8) is Ok(d_int)
  assert d_int.width == 8 and d_int.height == 8
  rgba_int = Png.base64_to_bytes(d_int.rgba_b64) or stop "int bytes"
  # Top pixel reddish, bottom pixel bluish
  assert (rgba_int.get(0) or zero_byte).to_int > 200
  assert (rgba_int.get((7 * 8 + 7) * 4 + 2) or zero_byte).to_int > 180

  # Pixel cap & data URI
  assert decode_gif(interl, 100, 160) is Error(_)
  assert decode_data_uri_gif("data:image/gif;base64,#{Png.rgba_to_base64(chk)}", 4096, 160) is Ok(_)
end
