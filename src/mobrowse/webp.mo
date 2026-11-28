## Pure-Mo WebP image decoder supporting VP8L lossless, VP8 lossy keyframes, VP8X/ALPH alpha, ANMF first-frame animation, and downscaling.
module Mobrowse.Webp
expose is_webp_bytes?, decode_webp, decode_data_uri_webp
use Mobrowse.Png

zero_byte = 0.to_byte or stop "webp zero_byte"

opaque_byte = 255.to_byte or stop "webp opaque_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "webp byte_table"
)
  .to_list

pow2_tbl = [
  1,
  2,
  4,
  8,
  16,
  32,
  64,
  128,
  256,
  512,
  1024,
  2048,
  4096,
  8192,
  16384,
  32768,
  65536,
  131072,
  262144,
  524288,
  1048576,
  2097152,
  4194304,
  8388608,
  16777216,
  33554432,
  67108864,
  134217728,
  268435456,
  536870912,
  1073741824,
  2147483648,
  4294967296
]

riff_magic = "RIFF".bytes

webp_magic = "WEBP".bytes

fn to_byte_fast(v: Int) : Byte
  c = if v < 0: 0 else if v > 255: 255 else: v
  byte_table.get(c) or zero_byte
end

fn clamp255(v: Int) : Int
  if v < 0: 0 else if v > 255: 255 else: v
end

fn clip_s(v: Int, lo: Int, hi: Int) : Int
  if v < lo: lo else if v > hi: hi else: v
end

fn abs_i(v: Int) : Int
  if v < 0: -v else: v
end

fn max_i(a: Int, b: Int) : Int
  if a > b: a else: b
end

fn pow2(n: Int) : Int
  pow2_tbl.get(n) or 1
end

fn floor_div2(v: Int) : Int
  if v >= 0: v / 2 else: -((-v + 1) / 2)
end

fn floor_div16(v: Int) : Int
  if v >= 0: v / 16 else: -((-v + 15) / 16)
end

fn floor_div32(v: Int) : Int
  if v >= 0: v / 32 else: -((-v + 31) / 32)
end

fn floor_div65536(v: Int) : Int
  if v >= 0: v / 65536 else: -((-v + 65535) / 65536)
end

fn floor_div_pow2(v: Int, bits: Int) : Int
  d = pow2(bits)
  if v >= 0: v / d else: -((-v + d - 1) / d)
end

fn bit_and_mask(v: Int, mask: Int) : Int
  v % (mask + 1)
end

fn repeat_ints(val: Int, count: Int) : List(Int)
  return [] if count <= 0
  var chunk = [val]
  while chunk.size * 2 <= count
    chunk = chunk.concat(chunk)
  end
  rem = count - chunk.size
  if rem > 0: chunk.concat(chunk.take(rem)) else: chunk
end

fn read_u16_le(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  Some(b0.to_int + b1.to_int * 256)
end

fn read_u24_le(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  b2 = try bs.get(at + 2)
  Some(b0.to_int + b1.to_int * 256 + b2.to_int * 65536)
end

fn read_u32_le(bs: Bytes, at: Int) : Option(Int)
  b0 = try bs.get(at)
  b1 = try bs.get(at + 1)
  b2 = try bs.get(at + 2)
  b3 = try bs.get(at + 3)
  Some(b0.to_int + b1.to_int * 256 + b2.to_int * 65536 + b3.to_int * 16777216)
end

fn fourcc?(bs: Bytes, at: Int, tag: Text) : Bool
  return false if at + 4 > bs.size
  bs.slice(at, at + 4) == tag.bytes
end

## Returns `true` if `raw` begins with a RIFF/WEBP container header.
fn is_webp_bytes?(raw: Bytes) : Bool
  return false if raw.size < 20
  raw.slice(0, 4) == riff_magic and raw.slice(8, 12) == webp_magic
end

# ---------- Shared RGBA helpers ----------
fn argb_pack(a: Int, r: Int, g: Int, b: Int) : Int
  (a % 256) * 16777216 + (r % 256) * 65536 + (g % 256) * 256 + (b % 256)
end

fn argb_a(px: Int) : Int
  (px / 16777216) % 256
end

fn argb_r(px: Int) : Int
  (px / 65536) % 256
end

fn argb_g(px: Int) : Int
  (px / 256) % 256
end

fn argb_b(px: Int) : Int
  px % 256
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

# ---------- VP8L Lossless Decoder ----------
struct BitReaderLE
  data: Bytes
  byte_pos: Int
  bit_pos: Int
end

fn make_br(data: Bytes, start_pos: Int) : BitReaderLE
  BitReaderLE(data: data, byte_pos: start_pos, bit_pos: 0)
end

fn br_read_bits(br0: BitReaderLE, n: Int) : Result((Int, BitReaderLE), Text)
  return Ok((0, br0)) if n == 0
  var bp = br0.byte_pos
  var bitp = br0.bit_pos
  var acc = 0
  var i = 0
  while i < n
    if bp >= br0.data.size
      return Error("unexpected EOF in VP8L bitstream")
    end
    cur = (br0.data.get(bp) or zero_byte).to_int
    bit = (cur / pow2(bitp)) % 2
    acc += bit * pow2(i)
    bitp += 1
    if bitp == 8
      bitp = 0
      bp += 1
    end
    i += 1
  end
  Ok((acc, BitReaderLE(data: br0.data, byte_pos: bp, bit_pos: bitp)))
end

struct HuffTrie
  single: Option(Int)
  nodes: List((Int, Int))
end

fn vp8l_insert_code(nodes0: List((Int, Int)), code: Int, len: Int, sym: Int) : List((Int, Int))
  var nodes = nodes0
  var cur_idx = 0
  var b = len - 1
  while b >= 0
    bit = (code / pow2(b)) % 2
    (c0, c1) = nodes.get(cur_idx) or (0, 0)
    if b == 0
      leaf = -1 - sym
      updated = if bit == 0: (leaf, c1) else: (c0, leaf)
      nodes = nodes.set(cur_idx, updated) or nodes
    else
      existing = if bit == 0: c0 else: c1
      if existing > 0
        cur_idx = existing
      else
        new_idx = nodes.size
        nodes = nodes.append((0, 0))
        updated = if bit == 0: (new_idx, c1) else: (c0, new_idx)
        nodes = nodes.set(cur_idx, updated) or nodes
        cur_idx = new_idx
      end
    end
    b -= 1
  end
  nodes
end

fn vp8l_build_huff(code_lens: List(Int)) : Result(HuffTrie, Text)
  var max_bits = 0
  var nz_count = 0
  var nz_sym = 0
  var i = 0
  while i < code_lens.size
    l = code_lens.get(i) or 0
    if l > max_bits
      max_bits = l
    end
    if l > 0
      nz_count += 1
      nz_sym = i
    end
    i += 1
  end
  if max_bits == 0
    return Ok(HuffTrie(single: Some(0), nodes: []))
  end
  if nz_count == 1
    return Ok(HuffTrie(single: Some(nz_sym), nodes: []))
  end
  var bl_count = repeat_ints(0, max_bits + 1)
  var j = 0
  while j < code_lens.size
    l = code_lens.get(j) or 0
    if l > 0
      prev = bl_count.get(l) or 0
      bl_count = bl_count.set(l, prev + 1) or bl_count
    end
    j += 1
  end
  var next_code = repeat_ints(0, max_bits + 1)
  var code = 0
  var bits = 1
  while bits <= max_bits
    code = (code + (bl_count.get(bits - 1) or 0)) * 2
    next_code = next_code.set(bits, code) or next_code
    bits += 1
  end
  var nodes = [(0, 0)]
  var sym = 0
  while sym < code_lens.size
    l = code_lens.get(sym) or 0
    if l > 0
      c = next_code.get(l) or 0
      next_code = next_code.set(l, c + 1) or next_code
      nodes = vp8l_insert_code(nodes, c, l, sym)
    end
    sym += 1
  end
  Ok(HuffTrie(single: None, nodes: nodes))
end

fn vp8l_read_sym(br0: BitReaderLE, tree: HuffTrie) : Result((Int, BitReaderLE), Text)
  if tree.single is Some(s)
    return Ok((s, br0))
  end
  var br = br0
  var idx = 0
  var guard = 0
  while guard < 64
    (bit, br1) = try br_read_bits(br, 1)
    br = br1
    (c0, c1) = tree.nodes.get(idx) or (0, 0)
    nxt = if bit == 0: c0 else: c1
    if nxt < 0
      return Ok((-1 - nxt, br))
    end
    if nxt == 0
      return Error("invalid VP8L Huffman code")
    end
    idx = nxt
    guard += 1
  end
  Error("VP8L Huffman depth exceeded")
end

vp8l_cl_order = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]

fn vp8l_read_code_lengths(br0: BitReaderLE, num_syms: Int) : Result((HuffTrie, BitReaderLE), Text)
  (is_simple, br1) = try br_read_bits(br0, 1)
  if is_simple == 1
    (ns_bit, br2) = try br_read_bits(br1, 1)
    (b8_bit, br3) = try br_read_bits(br2, 1)
    (s0, br4) = try br_read_bits(br3, if b8_bit == 1: 8 else: 1)
    if ns_bit == 0
      return Ok((HuffTrie(single: Some(s0), nodes: []), br4))
    end
    (s1, br5) = try br_read_bits(br4, 8)
    return Ok((HuffTrie(single: None, nodes: [(-1 - s0, -1 - s1)]), br5))
  end
  (ncl_raw, br2) = try br_read_bits(br1, 4)
  ncl = ncl_raw + 4
  var cl_lens = repeat_ints(0, 19)
  var i = 0
  var br = br2
  while i < ncl
    (v, br_n) = try br_read_bits(br, 3)
    br = br_n
    pos_ord = vp8l_cl_order.get(i) or 0
    cl_lens = cl_lens.set(pos_ord, v) or cl_lens
    i += 1
  end
  cl_tree = try vp8l_build_huff(cl_lens)
  (use_max, br_m) = try br_read_bits(br, 1)
  br = br_m
  var rem_syms = num_syms
  if use_max == 1
    (nb_raw, br_nb) = try br_read_bits(br, 3)
    (ms_raw, br_ms) = try br_read_bits(br_nb, 2 + 2 * nb_raw)
    br = br_ms
    rem_syms = ms_raw + 2
  end
  var lens = repeat_ints(0, num_syms)
  var prev_len = 8
  var idx = 0
  while idx < num_syms and rem_syms > 0
    (code, br_c) = try vp8l_read_sym(br, cl_tree)
    br = br_c
    rem_syms -= 1
    if code < 16
      lens = lens.set(idx, code) or lens
      idx += 1
      if code != 0
        prev_len = code
      end
    else
      slot = code - 16
      eb = if slot == 0: 2 else if slot == 1: 3 else: 7
      off = if slot == 0: 3 else if slot == 1: 3 else: 11
      (rep_raw, br_r) = try br_read_bits(br, eb)
      br = br_r
      rep = rep_raw + off
      fill_val = if slot == 0: prev_len else: 0
      var r_i = 0
      while r_i < rep and idx < num_syms
        lens = lens.set(idx, fill_val) or lens
        idx += 1
        r_i += 1
      end
    end
  end
  trie = try vp8l_build_huff(lens)
  Ok((trie, br))
end

vp8l_dist_map = [
  (0, 1),
  (1, 0),
  (1, 1),
  (-1, 1),
  (0, 2),
  (2, 0),
  (1, 2),
  (-1, 2),
  (2, 1),
  (-2, 1),
  (2, 2),
  (-2, 2),
  (0, 3),
  (3, 0),
  (1, 3),
  (-1, 3),
  (3, 1),
  (-3, 1),
  (2, 3),
  (-2, 3),
  (3, 2),
  (-3, 2),
  (0, 4),
  (4, 0),
  (1, 4),
  (-1, 4),
  (4, 1),
  (-4, 1),
  (3, 3),
  (-3, 3),
  (2, 4),
  (-2, 4),
  (4, 2),
  (-4, 2),
  (0, 5),
  (3, 4),
  (-3, 4),
  (4, 3),
  (-4, 3),
  (5, 0),
  (1, 5),
  (-1, 5),
  (5, 1),
  (-5, 1),
  (2, 5),
  (-2, 5),
  (5, 2),
  (-5, 2),
  (4, 4),
  (-4, 4),
  (3, 5),
  (-3, 5),
  (5, 3),
  (-5, 3),
  (0, 6),
  (6, 0),
  (1, 6),
  (-1, 6),
  (6, 1),
  (-6, 1),
  (2, 6),
  (-2, 6),
  (6, 2),
  (-6, 2),
  (4, 5),
  (-4, 5),
  (5, 4),
  (-5, 4),
  (3, 6),
  (-3, 6),
  (6, 3),
  (-6, 3),
  (0, 7),
  (7, 0),
  (1, 7),
  (-1, 7),
  (5, 5),
  (-5, 5),
  (7, 1),
  (-7, 1),
  (4, 6),
  (-4, 6),
  (6, 4),
  (-6, 4),
  (2, 7),
  (-2, 7),
  (7, 2),
  (-7, 2),
  (3, 7),
  (-3, 7),
  (7, 3),
  (-7, 3),
  (5, 6),
  (-5, 6),
  (6, 5),
  (-6, 5),
  (8, 0),
  (4, 7),
  (-4, 7),
  (7, 4),
  (-7, 4),
  (8, 1),
  (8, 2),
  (6, 6),
  (-6, 6),
  (8, 3),
  (5, 7),
  (-5, 7),
  (7, 5),
  (-7, 5),
  (8, 4),
  (6, 7),
  (-6, 7),
  (7, 6),
  (-7, 6),
  (8, 5),
  (7, 7),
  (-7, 7),
  (8, 6),
  (8, 7)
]

fn vp8l_read_lz_val(br0: BitReaderLE, pcode: Int) : Result((Int, BitReaderLE), Text)
  return Ok((pcode + 1, br0)) if pcode < 4
  extra = (pcode - 2) / 2
  offset = (2 + (pcode % 2)) * pow2(extra)
  (ebits, br1) = try br_read_bits(br0, extra)
  Ok((offset + ebits + 1, br1))
end

fn vp8l_color_cache_key(argb: Int, cache_bits: Int) : Int
  h = (506832829 * argb) % 4294967296
  h / pow2(32 - cache_bits)
end

struct Vp8lGroup
  t0: HuffTrie
  t1: HuffTrie
  t2: HuffTrie
  t3: HuffTrie
  t4: HuffTrie
end

fn vp8l_read_groups(br0: BitReaderLE, num_groups: Int, cache_size: Int) : Result(
  (List(Vp8lGroup), BitReaderLE),
  Text
)
  var br = br0
  var groups = []
  var g = 0
  while g < num_groups
    (t0, b0) = try vp8l_read_code_lengths(br, 256 + 24 + cache_size)
    (t1, b1) = try vp8l_read_code_lengths(b0, 256)
    (t2, b2) = try vp8l_read_code_lengths(b1, 256)
    (t3, b3) = try vp8l_read_code_lengths(b2, 256)
    (t4, b4) = try vp8l_read_code_lengths(b3, 40)
    groups = groups.append(Vp8lGroup(t0: t0, t1: t1, t2: t2, t3: t3, t4: t4))
    br = b4
    g += 1
  end
  Ok((groups, br))
end

fn vp8l_read_image_data(br0: BitReaderLE, width: Int, height: Int, top_level?: Bool) : Result(
  (List(Int), BitReaderLE),
  Text
)
  (uc, br1) = try br_read_bits(br0, 1)
  var br = br1
  var cache_bits = 0
  var cache_size = 0
  var color_cache = {}
  if uc == 1
    (cb, br_cb) = try br_read_bits(br, 4)
    br = br_cb
    cache_bits = cb
    cache_size = pow2(cb)
  end
  var use_meta? = false
  var huff_bits = 0
  var huff_width = 0
  var huff_image = []
  var num_groups = 1
  if top_level?
    (um, br_um) = try br_read_bits(br, 1)
    br = br_um
    if um == 1
      use_meta? = true
      (hb, br_hb) = try br_read_bits(br, 3)
      huff_bits = hb + 2
      step = pow2(huff_bits)
      huff_width = (width + step - 1) / step
      huff_height = (height + step - 1) / step
      (hi, br_hi) = try vp8l_read_image_data(br_hb, huff_width, huff_height, false)
      br = br_hi
      huff_image = hi
      var max_g = 0
      for px in hi
        g = (px / 256) % 65536
        if g > max_g
          max_g = g
        end
      end
      num_groups = max_g + 1
    end
  end
  (groups, br_g) = try vp8l_read_groups(br, num_groups, cache_size)
  br = br_g
  def_grp = groups.get(0) or stop "vp8l empty groups"
  total = width * height
  var pixels = []
  while pixels.size < total
    pos = pixels.size
    grp = if use_meta?
      x = pos % width
      y = pos / width
      d_s = pow2(huff_bits)
      m_px = huff_image.get((y / d_s) * huff_width + x / d_s) or 0
      gidx = (m_px / 256) % 65536
      groups.get(gidx) or def_grp
    else
      def_grp
    end
    (s, br_s) = try vp8l_read_sym(br, grp.t0)
    br = br_s
    if s < 256
      (r, br_r) = try vp8l_read_sym(br, grp.t1)
      (b, br_b) = try vp8l_read_sym(br_r, grp.t2)
      (a, br_a) = try vp8l_read_sym(br_b, grp.t3)
      br = br_a
      argb = argb_pack(a, r, s, b)
      pixels = pixels.append(argb)
      if uc == 1
        k = vp8l_color_cache_key(argb, cache_bits)
        color_cache = color_cache.set(k, argb)
      end
    else if s < 280
      (ln, br_l) = try vp8l_read_lz_val(br, s - 256)
      (dsym, br_d0) = try vp8l_read_sym(br_l, grp.t4)
      (dcode, br_d1) = try vp8l_read_lz_val(br_d0, dsym)
      br = br_d1
      dist = if dcode <= 120
        (dx, dy) = vp8l_dist_map.get(dcode - 1) or (0, 1)
        d = dx + dy * width
        if d < 1: 1 else: d
      else
        dcode - 120
      end
      if dist > pixels.size
        return Error("VP8L invalid backreference distance")
      end
      var k_i = 0
      while k_i < ln and pixels.size < total
        ref_px = pixels.get(pixels.size - dist) or 0
        pixels = pixels.append(ref_px)
        if uc == 1
          ck = vp8l_color_cache_key(ref_px, cache_bits)
          color_cache = color_cache.set(ck, ref_px)
        end
        k_i += 1
      end
    else
      cidx = s - 280
      cpx = color_cache.get(cidx) or 0
      pixels = pixels.append(cpx)
    end
  end
  Ok((pixels, br))
end

enum Vp8lTransform
  TrPred(bits: Int, bw: Int, img: List(Int))
  TrColor(bits: Int, bw: Int, img: List(Int))
  TrSubGreen
  TrPalette(wbits: Int, orig_w: Int, pal: List(Int))
end

fn argb_add(p1: Int, p2: Int) : Int
  argb_pack(
    argb_a(p1) + argb_a(p2),
    argb_r(p1) + argb_r(p2),
    argb_g(p1) + argb_g(p2),
    argb_b(p1) + argb_b(p2)
  )
end

fn argb_avg2(p1: Int, p2: Int) : Int
  argb_pack(
    (argb_a(p1) + argb_a(p2)) / 2,
    (argb_r(p1) + argb_r(p2)) / 2,
    (argb_g(p1) + argb_g(p2)) / 2,
    (argb_b(p1) + argb_b(p2)) / 2
  )
end

fn argb_clamp_add_sub_full(a: Int, b: Int, c: Int) : Int
  argb_pack(
    clamp255(argb_a(a) + argb_a(b) - argb_a(c)),
    clamp255(argb_r(a) + argb_r(b) - argb_r(c)),
    clamp255(argb_g(a) + argb_g(b) - argb_g(c)),
    clamp255(argb_b(a) + argb_b(b) - argb_b(c))
  )
end

fn argb_clamp_add_sub_half(a: Int, b: Int) : Int
  argb_pack(
    clamp255(argb_a(a) + floor_div2(argb_a(a) - argb_a(b))),
    clamp255(argb_r(a) + floor_div2(argb_r(a) - argb_r(b))),
    clamp255(argb_g(a) + floor_div2(argb_g(a) - argb_g(b))),
    clamp255(argb_b(a) + floor_div2(argb_b(a) - argb_b(b)))
  )
end

fn vp8l_select_pred(left: Int, top: Int, tl: Int) : Int
  pa = abs_i(top - tl)
  # Per WebP spec Select(L, T, TL): compare sum_c |p - L_c| vs sum_c |p - T_c|
  da = abs_i(argb_a(top) - argb_a(tl)) +
    abs_i(argb_r(top) - argb_r(tl)) +
    abs_i(argb_g(top) - argb_g(tl)) +
    abs_i(argb_b(top) - argb_b(tl))
  db = abs_i(argb_a(left) - argb_a(tl)) +
    abs_i(argb_r(left) - argb_r(tl)) +
    abs_i(argb_g(left) - argb_g(tl)) +
    abs_i(argb_b(left) - argb_b(tl))
  _ = pa
  if da <= db: left else: top
end

fn vp8l_inv_sub_green(pixels: List(Int)) : List(Int)
  var out = []
  for px in pixels
    g = argb_g(px)
    r = (argb_r(px) + g) % 256
    b = (argb_b(px) + g) % 256
    out = out.append(argb_pack(argb_a(px), r, g, b))
  end
  out
end

fn vp8l_inv_palette(pixels: List(Int), cur_w: Int, h: Int, wbits: Int, orig_w: Int, pal: List(Int)) : List(
  Int
)
  step = 8 / pow2(wbits)
  mask = pow2(step) - 1
  x_mask = pow2(wbits) - 1
  var out = []
  var y = 0
  while y < h
    var x = 0
    while x < orig_w
      packed = argb_g(pixels.get(y * cur_w + x / pow2(wbits)) or 0)
      idx = bit_and_mask(packed / pow2(bit_and_mask(x, x_mask) * step), mask)
      out = out.append(pal.get(idx) or 0)
      x += 1
    end
    y += 1
  end
  out
end

fn vp8l_ct_delta(t: Int, c: Int) : Int
  st = if t >= 128: t - 256 else: t
  sc = if c >= 128: c - 256 else: c
  floor_div32(st * sc)
end

fn vp8l_inv_cross_color(pixels: List(Int), w: Int, h: Int, bits: Int, bw: Int, timg: List(Int)) : List(
  Int
)
  d = pow2(bits)
  var out = []
  var y = 0
  while y < h
    var x = 0
    while x < w
      c = timg.get((y / d) * bw + x / d) or 0
      gtr = argb_b(c)
      gtb = argb_g(c)
      rtb = argb_r(c)
      px = pixels.get(y * w + x) or 0
      g = argb_g(px)
      r = (argb_r(px) + vp8l_ct_delta(gtr, g)) % 256
      b = (argb_b(px) + vp8l_ct_delta(gtb, g) + vp8l_ct_delta(rtb, r)) % 256
      out = out.append(argb_pack(argb_a(px), r, g, b))
      x += 1
    end
    y += 1
  end
  out
end

fn vp8l_pred_mode_val(mode: Int, left: Int, top: Int, tl: Int, tr: Int) : Int
  if mode == 0
    4278190080
  else if mode == 1
    left
  else if mode == 2
    top
  else if mode == 3
    tr
  else if mode == 4
    tl
  else if mode == 5
    argb_avg2(argb_avg2(left, tr), top)
  else if mode == 6
    argb_avg2(left, tl)
  else if mode == 7
    argb_avg2(left, top)
  else if mode == 8
    argb_avg2(tl, top)
  else if mode == 9
    argb_avg2(top, tr)
  else if mode == 10
    argb_avg2(argb_avg2(left, tl), argb_avg2(top, tr))
  else if mode == 11
    vp8l_select_pred(left, top, tl)
  else if mode == 12
    argb_clamp_add_sub_full(left, top, tl)
  else if mode == 13
    argb_clamp_add_sub_half(argb_avg2(left, top), tl)
  else
    0
  end
end

fn vp8l_inv_predictor(pixels0: List(Int), w: Int, h: Int, bits: Int, bw: Int, timg: List(Int)) : List(
  Int
)
  d = pow2(bits)
  var out = []
  var y = 0
  while y < h
    var x = 0
    while x < w
      pos = y * w + x
      pred = if x == 0 and y == 0
        4278190080
      else if y == 0
        out.get(pos - 1) or 0
      else if x == 0
        out.get(pos - w) or 0
      else
        mode = argb_g(timg.get((y / d) * bw + x / d) or 0) % 16
        left = out.get(pos - 1) or 0
        top = out.get(pos - w) or 0
        tl = out.get(pos - w - 1) or 0
        tr = if x + 1 < w: out.get(pos - w + 1) or 0 else: out.get(y * w) or 0
        vp8l_pred_mode_val(mode, left, top, tl, tr)
      end
      res = pixels0.get(pos) or 0
      out = out.append(argb_add(res, pred))
      x += 1
    end
    y += 1
  end
  out
end

fn decode_vp8l_stream(data: Bytes, start_pos: Int, width: Int, height: Int) : Result(
  List(Int),
  Text
)
  var br = make_br(data, start_pos)
  var transforms = []
  var cur_w = width
  var has_tr = 1
  while has_tr == 1
    (flag, br_f) = try br_read_bits(br, 1)
    br = br_f
    has_tr = flag
    if flag == 1
      (ttype, br_t) = try br_read_bits(br, 2)
      br = br_t
      if ttype == 0 or ttype == 1
        (bits_raw, br_b) = try br_read_bits(br, 3)
        bits = bits_raw + 2
        step = pow2(bits)
        bw = (cur_w + step - 1) / step
        bh = (height + step - 1) / step
        (timg, br_i) = try vp8l_read_image_data(br_b, bw, bh, false)
        br = br_i
        tr = if ttype == 0: TrPred(bits: bits, bw: bw, img: timg) else: TrColor(
          bits: bits,
          bw: bw,
          img: timg
        )
        transforms = transforms.append(tr)
      else if ttype == 2
        transforms = transforms.append(TrSubGreen)
      else
        (nc_raw, br_nc) = try br_read_bits(br, 8)
        nc = nc_raw + 1
        (pal0, br_p) = try vp8l_read_image_data(br_nc, nc, 1, false)
        br = br_p
        var pal = []
        var acc = 0
        for p_i in pal0
          acc = if pal.empty?: p_i else: argb_add(acc, p_i)
          pal = pal.append(acc)
        end
        wbits = if nc <= 2: 3 else if nc <= 4: 2 else if nc <= 16: 1 else: 0
        orig_w = cur_w
        pstep = pow2(wbits)
        cur_w = (cur_w + pstep - 1) / pstep
        transforms = transforms.append(TrPalette(wbits: wbits, orig_w: orig_w, pal: pal))
      end
    end
  end
  (raw_px, _) = try vp8l_read_image_data(br, cur_w, height, true)
  var pixels = raw_px
  var ti = transforms.size - 1
  while ti >= 0
    if transforms.get(ti) is Some(tr)
      case tr
        TrSubGreen: pixels = vp8l_inv_sub_green(pixels)
        TrPalette(wbits: wbits, orig_w: orig_w, pal: pal):
          pixels = vp8l_inv_palette(pixels, cur_w, height, wbits, orig_w, pal)
          cur_w = orig_w
        TrColor(bits: bits, bw: bw, img: img): pixels = vp8l_inv_cross_color(
          pixels,
          cur_w,
          height,
          bits,
          bw,
          img
        )
        TrPred(bits: bits, bw: bw, img: img): pixels = vp8l_inv_predictor(
          pixels,
          cur_w,
          height,
          bits,
          bw,
          img
        )
      end
    end
    ti -= 1
  end
  Ok(pixels)
end

fn decode_vp8l_chunk(chunk: Bytes, max_pixels: Int) : Result((Int, Int, Bytes), Text)
  return Error("truncated VP8L chunk") if chunk.size < 5
  return Error("invalid VP8L signature") if (chunk.get(0) or zero_byte).to_int != 47
  br0 = make_br(chunk, 1)
  (w0, br1) = try br_read_bits(br0, 14)
  (h0, br2) = try br_read_bits(br1, 14)
  (_, br3) = try br_read_bits(br2, 1)
  (ver, _) = try br_read_bits(br3, 3)
  return Error("unsupported VP8L version #{ver}") if ver != 0
  w = w0 + 1
  h = h0 + 1
  if w * h > max_pixels
    return Error("WebP dimensions exceed pixel limit (#{w}x#{h})")
  end
  pixels = try decode_vp8l_stream(chunk, 5, w, h)
  var out = []
  for px in pixels
    out = out.append(to_byte_fast(argb_r(px))).append(to_byte_fast(argb_g(px))).append(
      to_byte_fast(argb_b(px))
    ).append(to_byte_fast(argb_a(px)))
  end
  Ok((w, h, Bytes.from_list(out)))
end

# ---------- VP8 Lossy Keyframe Decoder ----------
vp8_dc_table = (
  Bytes.from_hex(
    "0405060708090a0a0b0c0d0e0f101111121314141515161617171819191a1b1c1d1e1f20212223242525262728292a2b2c2d2e2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4c4d4e4f505152535455565758595b5d5f6062646566686a6c6e707274767a7c7e80828486888a8c8f9194979a9d"
  ) or
    stop "vp8_dc_table"
).to_list.map(fn(b) b.to_int end)

fn decode_u16_table(hex: Text) : List(Int)
  raw = Bytes.from_hex(hex) or stop "vp8 u16 table"
  var out = []
  var i = 0
  while i + 1 < raw.size
    lo = (raw.get(i) or zero_byte).to_int
    hi = (raw.get(i + 1) or zero_byte).to_int
    out = out.append(lo + hi * 256)
    i += 2
  end
  out
end

vp8_ac_table = decode_u16_table(
  "0400050006000700080009000a000b000c000d000e000f0010001100120013001400150016001700180019001a001b001c001d001e001f0020002100220023002400250026002700280029002a002b002c002d002e002f0030003100320033003400350036003700380039003a003c003e00400042004400460048004a004c004e00500052005400560058005a005c005e00600062006400660068006a006c006e0070007200740077007a007d0080008300860089008c008f009200950098009b009e00a100a400a700aa00ad00b100b500b900bd00c100c500c900cd00d100d500d900dd00e100e500ea00ef00f500f900fe00030108010d01120117011c01"
)

vp8_bmodes_proba = (
  Bytes.from_hex(
    "e7783059737178987098b3407eaa762e465faf458f505552489b67383a0aabdabd110d98721a11a32cc3150aad791850c31a3e2c405590470a26abd590221aaa2e371388a021ce473f14087272d00c09e251280b60b6541d102486b7598962656aa59448bb64829d6f204b504266a7634a3e28ea80293509b2f18d1a086b4a2b1a9249a631179d412669a033341f7380684f0c1bd9ff5711075744472c72330fba172f290e6eb6b71511c2422d1966c5bd171216585893962a2e2dc4cd2b61b775552623b33d2735c8571a152be8ab3822336872661d5d4d271c55ab3aa55a6240221674ce17222ba6496b36201a3301512b1f44196a1640ab24e1722213156684bc104c7c3e124e5f5539323033c165239fd76f592e6f3c941facdbe415126f70714d55b3ff267872282a01c4f5d10a196d582b1d8ca6d5252b9a3d3f1e9b432d4401d16450082b9a01331a478e4e4e10ff8022c5ab29280566d3b70401dd333211a8d1c01719528a1f24ab1ba6262ce543573aa952731a3bb33f3b5ab43ba65d499a282815748fd12227af2f0f10b722df312db72e1121b706620f20b7392e16188001361125412049731c801780cd2803097333c01206df572509733b4d40152f68372cda09363582e2405a46cd2829171a39363970b8052926a6d51e221a8598740a2086271335dd1a722049ff1f0941ea020f0176494b200c33c0ffa02b33581f2343665537ba553815176f3bcd2d25c03726467c49660122627d622a58685575af525f543559806471652d4b4f7b2f338051ab0139110547663935293126210d7939491a0155290a438a4d6e5a2f727315020a66ffa61706651d100a558065c41a39120a6666d522142b75140f24a38044011a663d472522351ff3c0453c472649771cde25442d8022012f0bf5ab3e1113469255373e46252b259a64a355a0013f095c881c4020c9554b0f090940ffb8771056061c0540ff19f8013808118489ff3774803a0f145287391a7928a4321f899a851923da33672c83837b1f069e5628408794e02db780161a1183f09a0e01d12d10155b40de0701c53815279b3c8a1766d5530c0d36c0ff442f1c551a555580802092ab120b073f90ab0404f6231b0a92aeab0c1a80be502363b4507e362d557e2f57b033291420654b808b769274805538290fb0ec5525093e471e117776ff11128a65263c8a37462b1a8e9224131eabff611b148a2d3d3edb0151bc4020291475978e1415a370130c3dc380300418"
  ) or
    stop "vp8_bmodes_proba"
).to_list.map(fn(b) b.to_int end)

vp8_coeffs_update_proba = (
  Bytes.from_hex(
    "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffb0f6ffffffffffffffffffdff1fcfffffffffffffffff9fdfdfffffffffffffffffff4fcffffffffffffffffeafefefffffffffffffffffdfffffffffffffffffffffff6feffffffffffffffffeffdfefffffffffffffffffefffefffffffffffffffffff8fefffffffffffffffffbfffefffffffffffffffffffffffffffffffffffffffffdfefffffffffffffffffbfefefffffffffffffffffefffefffffffffffffffffffefdfffefffffffffffffafffefffefffffffffffffeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffd9ffffffffffffffffffffe1fcf1fdfffffeffffffffeafaf1fafdfffdfefffffffffeffffffffffffffffffdffefeffffffffffffffffeefdfefefffffffffffffffff8fefffffffffffffffff9fefffffffffffffffffffffffffffffffffffffffffffdfffffffffffffffffff7fefffffffffffffffffffffffffffffffffffffffffffdfefffffffffffffffffcfffffffffffffffffffffffffffffffffffffffffffffefefffffffffffffffffdfffffffffffffffffffffffffffffffffffffffffffffefdfffffffffffffffffafffffffffffffffffffffeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffbafbfaffffffffffffffffeafbf4fefffffffffffffffbfbf3fdfefffefffffffffffdfeffffffffffffffffecfdfefffffffffffffffffbfdfdfefefffffffffffffffefefffffffffffffffffefefefffffffffffffffffffffffffffffffffffffffffefffffffffffffffffffefefffffffffffffffffffefffffffffffffffffffffffffffffffffffffffffffefffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff8fffffffffffffffffffffafefcfefffffffffffffff8fef9fdfffffffffffffffffdfdfffffffffffffffff6fdfdfffffffffffffffffcfefbfefefffffffffffffffefcfffffffffffffffff8fefdfffffffffffffffffdfffefefffffffffffffffffbfefffffffffffffffff5fbfefffffffffffffffffdfdfefffffffffffffffffffbfdfffffffffffffffffcfdfefffffffffffffffffffefffffffffffffffffffffcfffffffffffffffffff9fffefffffffffffffffffffffefffffffffffffffffffffdfffffffffffffffffafffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeffffffffffffffffffffffffffffffffffffffffff"
  ) or
    stop "vp8_coeffs_update_proba"
).to_list.map(fn(b) b.to_int end)

vp8_coeffs_proba0 = (
  Bytes.from_hex(
    "808080808080808080808080808080808080808080808080808080808080808080fd88feffe4db8080808080bd81f2ffe3d5ffdb8080806a7ee3fcd6d1ffff8080800162f8ffece2ffff808080b585eefeddeaff9a8080804e86caf7c6b4ffdb80808001b9f9fff3ff8080808080b896f7ffece080808080804d6ed8ffece680808080800165fbfff1ff8080808080aa8bf1fcecd1ffff8080802574c4f3e4ffffff80808001ccfefff5ff8080808080cfa0faffee8080808080806667e7ffd3ab80808080800198fcfff0ff8080808080b187f3ffeae180808080805081d3ffc2e080808080800101ff8080808080808080f601ff8080808080808080ff80808080808080808080c623eddfc1bba2a0919b3e832dc6ddacb0dc9dfcdd01442f92d095a7dda2ffdf800195f1ffdde0ffff808080b88deafddedcffc78080805163b5f2b0bef9caffff800181e8fdd6c5f2c4ffff806379d2fac9c6ffca808080175ba3f2aabbf7d2ffff8001c8f6ffeaff80808080806db2f1ffe7f5ffff8080802c82c9fdcdc0ffff8080800184effbdbd1ffa58080805e88e1fbdabeffff8080801664aef5baa1ffc780808001b6f9ffe8eb80808080807c8ff1ffe3ea8080808080234db5fbc1d3ffcd808080019df7ffece7ffff808080798debffe1e3ffff8080802d63bcfbc3d9ffe08080800101fbffd5ff8080808080cb01f8ffff8080808080808901b1ffe0ff8080808080fd09f8fbcfd0ffc0808080af0de0f3c1b9f9c6ffff804911abdda1b3eca7ffea80015ff7fdd4b7ffff808080ef5af4fad3d1ffff8080809b4dc3f8bcc3ffff8080800118effbdadbffcd808080c933dbffc4ba8080808080452ebeefc9daffe480808001bffbffff808080808080dfa5f9ffd5ff80808080808d7cf8ffff8080808080800110f8ffff808080808080be24e6ffecff80808080809501ff808080808080808001e2ff8080808080808080f7c0ff8080808080808080f080ff80808080808080800186fcffff808080808080d53efaffff808080808080375dff8080808080808080808080808080808080808080808080808080808080808080808080808080808080ca18d5ebbabfdca0f0afff7e26b6e8a9b8e4aeffbb803d2e8adb97b2f0aaffd8800170e6fac7bff79fffff80a66de4fcd3d7ffae808080274da2e8acb4f5b2ffff800134dcf6c6c7f9dcffff807c4abff3b7c1faddffff80184782db9aaaf3b6ffff8001b6e1f9dbf0ffe08080809596e2fcd8cdffab8080801c6caaf2b7c2fedfffff800151e6fccccbffc08080807b66d1f7bcc4ffe9808080145f99f3a4adffcb80808001def8ffd8d58080808080a8aff6fcebcdffff8080802f74d7ffd3d4ffff8080800179ecfdd4d6ffff8080808d54d5fcc9caffdb8080802a50a0f0a2b9ffcd8080800101ff8080808080808080f401ff8080808080808080ee01ff8080808080808080"
  ) or
    stop "vp8_coeffs_proba0"
).to_list.map(fn(b) b.to_int end)

vp8_y_modes_intra4 = [0, 1, -1, 2, -2, 3, 4, 6, -3, 5, -4, -5, -6, 7, -7, 8, -8, -9]

vp8_kf_ymode_tree = [-4, 2, 4, 6, 0, -1, -2, -3]

vp8_kf_ymode_probs = [145, 156, 163, 128]

vp8_kf_uvmode_tree = [0, 2, -1, 4, -2, -3]

vp8_kf_uvmode_probs = [142, 114, 183]

vp8_coef_tree = [
  -11,
  2,
  0,
  4,
  -1,
  6,
  8,
  12,
  -2,
  10,
  -3,
  -4,
  14,
  16,
  -5,
  -6,
  18,
  20,
  -7,
  -8,
  -9,
  -10
]

vp8_bands = [0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7]

vp8_zigzag = [0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15]

vp8_mode_map = [0, 1, 2, 3, 5, 6, 4, 7, 8, 9]

vp8_y16_bmap = [0, 2, 3, 1]

fn vp8_cat_base(cat: Int) : Int
  if cat == 0
    5
  else if cat == 1
    7
  else if cat == 2
    11
  else if cat == 3
    19
  else if cat == 4
    35
  else
    67
  end
end

fn vp8_cat_probs(cat: Int) : List(Int)
  if cat == 0
    [159]
  else if cat == 1
    [165, 145]
  else if cat == 2
    [173, 148, 140]
  else if cat == 3
    [176, 155, 140, 135]
  else if cat == 4
    [180, 157, 141, 134, 130]
  else
    [254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129]
  end
end

struct BoolDec
  data: Bytes
  pos: Int
  end_pos: Int
  value: Int
  range: Int
  bit_count: Int
end

fn make_bd(data: Bytes, start_pos: Int, end_pos: Int) : BoolDec
  b0 = if start_pos < end_pos: (data.get(start_pos) or zero_byte).to_int else: 0
  b1 = if start_pos + 1 < end_pos: (data.get(start_pos + 1) or zero_byte).to_int else: 0
  BoolDec(
    data: data,
    pos: start_pos + 2,
    end_pos: end_pos,
    value: b0 * 256 + b1,
    range: 255,
    bit_count: 0
  )
end

fn bd_get_bit(bd0: BoolDec, prob: Int) : (Int, BoolDec)
  split = 1 + ((bd0.range - 1) * prob) / 256
  bigsplit = split * 256
  var v = bd0.value
  var r = bd0.range
  bit = if v >= bigsplit
    v -= bigsplit
    r -= split
    1
  else
    r = split
    0
  end
  var p = bd0.pos
  var bc = bd0.bit_count
  while r < 128
    v = v * 2
    r = r * 2
    bc += 1
    if bc == 8
      bc = 0
      nb = if p < bd0.end_pos: (bd0.data.get(p) or zero_byte).to_int else: 0
      p += 1
      v += nb
    end
  end
  (bit, BoolDec(data: bd0.data, pos: p, end_pos: bd0.end_pos, value: v, range: r, bit_count: bc))
end

fn bd_get_uint(bd0: BoolDec, n: Int) : (Int, BoolDec)
  var bd = bd0
  var acc = 0
  var i = 0
  while i < n
    (b, bd1) = bd_get_bit(bd, 128)
    bd = bd1
    acc = acc * 2 + b
    i += 1
  end
  (acc, bd)
end

fn bd_get_sint(bd0: BoolDec, n: Int) : (Int, BoolDec)
  (u, bd1) = bd_get_uint(bd0, n)
  (sgn, bd2) = bd_get_bit(bd1, 128)
  (if sgn == 1: -u else: u, bd2)
end

fn bd_get_tree(bd0: BoolDec, tree: List(Int), probs: List(Int), off: Int) : (Int, BoolDec)
  var bd = bd0
  var idx = 0
  var done? = false
  var ans = 0
  while not done?
    p = probs.get(off + idx / 2) or 128
    (b, bd1) = bd_get_bit(bd, p)
    bd = bd1
    nxt = tree.get(idx + b) or 0
    if nxt <= 0
      ans = -nxt
      done? = true
    else
      idx = nxt
    end
  end
  (ans, bd)
end

fn bd_get_bmode(bd0: BoolDec, off: Int) : (Int, BoolDec)
  var bd = bd0
  var idx = 0
  var done? = false
  var ans = 0
  while not done?
    p = vp8_bmodes_proba.get(off + idx) or 128
    (b, bd1) = bd_get_bit(bd, p)
    bd = bd1
    nxt = vp8_y_modes_intra4.get(2 * idx + b) or 0
    if nxt <= 0
      ans = -nxt
      done? = true
    else
      idx = nxt
    end
  end
  (ans, bd)
end

struct Vp8Header
  w: Int
  h: Int
  seg_en?: Bool
  update_map?: Bool
  seg_abs?: Bool
  seg_q: List(Int)
  seg_probs: List(Int)
  num_parts: Int
  y_ac_qi: Int
  y_dc_d: Int
  y2_dc_d: Int
  y2_ac_d: Int
  uv_dc_d: Int
  uv_ac_d: Int
  probs: List(Int)
  skip_en?: Bool
  prob_skip_false: Int
  bd0: BoolDec
  p_decs: List(BoolDec)
end

fn bd_opt_sint(bd0: BoolDec, n: Int) : (Int, BoolDec)
  (flag, bd1) = bd_get_bit(bd0, 128)
  if flag == 1: bd_get_sint(bd1, n) else: (0, bd1)
end

fn parse_vp8_header(chunk: Bytes, max_pixels: Int) : Result(Vp8Header, Text)
  return Error("truncated VP8 frame") if chunk.size < 10
  b0 = (chunk.get(0) or zero_byte).to_int
  b1 = (chunk.get(1) or zero_byte).to_int
  b2 = (chunk.get(2) or zero_byte).to_int
  tag = b0 + b1 * 256 + b2 * 65536
  return Error("VP8 interframes are not supported") if tag % 2 != 0
  part0_sz = tag / 32
  sc0 = (chunk.get(3) or zero_byte).to_int
  sc1 = (chunk.get(4) or zero_byte).to_int
  sc2 = (chunk.get(5) or zero_byte).to_int
  return Error("invalid VP8 start code") if sc0 != 157 or sc1 != 1 or sc2 != 42
  w = (try read_u16_le(chunk, 6).or_fail("VP8 width")) % 16384
  h = (try read_u16_le(chunk, 8).or_fail("VP8 height")) % 16384
  if w <= 0 or h <= 0 or w * h > max_pixels
    return Error("WebP dimensions exceed pixel limit (#{w}x#{h})")
  end
  return Error("truncated VP8 partition 0") if 10 + part0_sz > chunk.size
  var bd = make_bd(chunk, 10, 10 + part0_sz)
  (_, bd_cs) = bd_get_bit(bd, 128)
  (_, bd_cl) = bd_get_bit(bd_cs, 128)
  (seg_bit, bd_se) = bd_get_bit(bd_cl, 128)
  bd = bd_se
  seg_en? = seg_bit == 1
  var update_map? = false
  var seg_abs? = false
  var seg_q = [0, 0, 0, 0]
  var seg_probs = [255, 255, 255]
  if seg_en?
    (um_b, b_um) = bd_get_bit(bd, 128)
    (ud_b, b_ud) = bd_get_bit(b_um, 128)
    bd = b_ud
    update_map? = um_b == 1
    if ud_b == 1
      (ab_b, b_ab) = bd_get_bit(bd, 128)
      bd = b_ab
      seg_abs? = ab_b == 1
      var si = 0
      while si < 4
        (qv, bq) = bd_opt_sint(bd, 7)
        seg_q = seg_q.set(si, qv) or seg_q
        bd = bq
        si += 1
      end
      var li = 0
      while li < 4
        (_, bl) = bd_opt_sint(bd, 6)
        bd = bl
        li += 1
      end
    end
    if update_map?
      var pi = 0
      while pi < 3
        (pf, bp1) = bd_get_bit(bd, 128)
        if pf == 1
          (pv, bp2) = bd_get_uint(bp1, 8)
          seg_probs = seg_probs.set(pi, pv) or seg_probs
          bd = bp2
        else
          bd = bp1
        end
        pi += 1
      end
    end
  end
  (_, bf1) = bd_get_bit(bd, 128)
  (_, bf2) = bd_get_uint(bf1, 6)
  (_, bf3) = bd_get_uint(bf2, 3)
  (lfd, blf) = bd_get_bit(bf3, 128)
  bd = blf
  if lfd == 1
    (lfu, blu) = bd_get_bit(bd, 128)
    bd = blu
    if lfu == 1
      var di = 0
      while di < 8
        (_, bdx) = bd_opt_sint(bd, 6)
        bd = bdx
        di += 1
      end
    end
  end
  (log2p, blp) = bd_get_uint(bd, 2)
  num_parts = pow2(log2p)
  (y_ac_qi, bqi) = bd_get_uint(blp, 7)
  (y_dc_d, b_d0) = bd_opt_sint(bqi, 4)
  (y2_dc_d, b_d1) = bd_opt_sint(b_d0, 4)
  (y2_ac_d, b_d2) = bd_opt_sint(b_d1, 4)
  (uv_dc_d, b_d3) = bd_opt_sint(b_d2, 4)
  (uv_ac_d, b_d4) = bd_opt_sint(b_d3, 4)
  (_, b_ref) = bd_get_bit(b_d4, 128)
  bd = b_ref
  var probs = vp8_coeffs_proba0
  var idx = 0
  while idx < 1056
    up = vp8_coeffs_update_proba.get(idx) or 255
    (ub, bu) = bd_get_bit(bd, up)
    if ub == 1
      (np, bnp) = bd_get_uint(bu, 8)
      probs = probs.set(idx, np) or probs
      bd = bnp
    else
      bd = bu
    end
    idx += 1
  end
  (sk_b, b_sk) = bd_get_bit(bd, 128)
  skip_en? = sk_b == 1
  (prob_skip_false, bd_hdr) = if skip_en?: bd_get_uint(b_sk, 8) else: (0, b_sk)
  var pos = 10 + part0_sz
  var sizes = []
  var ps_i = 0
  while ps_i + 1 < num_parts
    sz = try read_u24_le(chunk, pos).or_fail("truncated VP8 partition table")
    sizes = sizes.append(sz)
    pos += 3
    ps_i += 1
  end
  var p_decs = []
  for sz in sizes
    endp = if pos + sz <= chunk.size: pos + sz else: chunk.size
    p_decs = p_decs.append(make_bd(chunk, pos, endp))
    pos = endp
  end
  p_decs = p_decs.append(make_bd(chunk, pos, chunk.size))
  Ok(
    Vp8Header(
      w: w,
      h: h,
      seg_en?: seg_en?,
      update_map?: update_map?,
      seg_abs?: seg_abs?,
      seg_q: seg_q,
      seg_probs: seg_probs,
      num_parts: num_parts,
      y_ac_qi: y_ac_qi,
      y_dc_d: y_dc_d,
      y2_dc_d: y2_dc_d,
      y2_ac_d: y2_ac_d,
      uv_dc_d: uv_dc_d,
      uv_ac_d: uv_ac_d,
      probs: probs,
      skip_en?: skip_en?,
      prob_skip_false: prob_skip_false,
      bd0: bd_hdr,
      p_decs: p_decs
    )
  )
end

fn vp8_read_coeffs(tbd0: BoolDec, probs: List(Int), ptype: Int, q_dc: Int, q_ac: Int, ctx0: Int) : (
  List(Int),
  Int,
  BoolDec
)
  var coeffs = repeat_ints(0, 16)
  var tbd = tbd0
  var n = if ptype == 0: 1 else: 0
  var ctx = ctx0
  var has_nz = 0
  var stop? = false
  while n < 16 and not stop?
    band0 = vp8_bands.get(n) or 7
    p_off0 = ((ptype * 8 + band0) * 3 + ctx) * 11
    (eob_b, t1) = bd_get_bit(tbd, probs.get(p_off0) or 128)
    tbd = t1
    if eob_b == 0
      stop? = true
    else
      var cur_off = p_off0
      var zero_loop? = true
      while zero_loop? and n < 16
        band1 = vp8_bands.get(n) or 7
        cur_off = ((ptype * 8 + band1) * 3 + ctx) * 11
        (nz_b, t2) = bd_get_bit(tbd, probs.get(cur_off + 1) or 128)
        tbd = t2
        if nz_b == 1
          zero_loop? = false
        else
          ctx = 0
          n += 1
        end
      end
      if n >= 16
        stop? = true
      else
        var tidx = 4
        var tok = 0
        var tdone? = false
        while not tdone?
          (tb, t3) = bd_get_bit(tbd, probs.get(cur_off + tidx / 2) or 128)
          tbd = t3
          nxt = vp8_coef_tree.get(tidx + tb) or 0
          if nxt <= 0
            tok = -nxt
            tdone? = true
          else
            tidx = nxt
          end
        end
        var mag = tok
        if tok > 4
          cat = tok - 5
          mag = vp8_cat_base(cat)
          var bits = 0
          for cp in vp8_cat_probs(cat)
            (cb, t4) = bd_get_bit(tbd, cp)
            tbd = t4
            bits = bits * 2 + cb
          end
          mag += bits
        end
        (sb, t5) = bd_get_bit(tbd, 128)
        tbd = t5
        smag = if sb == 1: -mag else: mag
        q = if n == 0: q_dc else: q_ac
        zz = vp8_zigzag.get(n) or 0
        coeffs = coeffs.set(zz, smag * q) or coeffs
        has_nz = 1
        ctx = if abs_i(mag) == 1: 1 else: 2
        n += 1
      end
    end
  end
  (coeffs, has_nz, tbd)
end

fn vp8_wht4x4(inp: List(Int)) : List(Int)
  var tmp = repeat_ints(0, 16)
  var i = 0
  while i < 4
    i0 = inp.get(i) or 0
    i1 = inp.get(i + 4) or 0
    i2 = inp.get(i + 8) or 0
    i3 = inp.get(i + 12) or 0
    a0 = i0 + i3
    a1 = i1 + i2
    a2 = i1 - i2
    a3 = i0 - i3
    tmp = tmp.set(i, a0 + a1) or tmp
    tmp = tmp.set(i + 8, a0 - a1) or tmp
    tmp = tmp.set(i + 4, a3 + a2) or tmp
    tmp = tmp.set(i + 12, a3 - a2) or tmp
    i += 1
  end
  var out = repeat_ints(0, 16)
  var r_i = 0
  while r_i < 4
    r = r_i * 4
    t0 = tmp.get(r) or 0
    t1 = tmp.get(r + 1) or 0
    t2 = tmp.get(r + 2) or 0
    t3 = tmp.get(r + 3) or 0
    a0 = t0 + t3
    a1 = t1 + t2
    a2 = t1 - t2
    a3 = t0 - t3
    out = out.set(r, floor_div_pow2(a0 + a1 + 3, 3)) or out
    out = out.set(r + 1, floor_div_pow2(a3 + a2 + 3, 3)) or out
    out = out.set(r + 2, floor_div_pow2(a0 - a1 + 3, 3)) or out
    out = out.set(r + 3, floor_div_pow2(a3 - a2 + 3, 3)) or out
    r_i += 1
  end
  out
end

fn vp8_idct_res(inp: List(Int)) : List(Int)
  c1 = 20091
  c2 = 35468
  var tmp = repeat_ints(0, 16)
  var i = 0
  while i < 4
    i0 = inp.get(i) or 0
    i1 = inp.get(i + 4) or 0
    i2 = inp.get(i + 8) or 0
    i3 = inp.get(i + 12) or 0
    a1 = i0 + i2
    b1 = i0 - i2
    tc = floor_div65536(i1 * c2) - (i3 + floor_div65536(i3 * c1))
    td = (i1 + floor_div65536(i1 * c1)) + floor_div65536(i3 * c2)
    tmp = tmp.set(i, a1 + td) or tmp
    tmp = tmp.set(i + 12, a1 - td) or tmp
    tmp = tmp.set(i + 4, b1 + tc) or tmp
    tmp = tmp.set(i + 8, b1 - tc) or tmp
    i += 1
  end
  var out = repeat_ints(0, 16)
  var r_i = 0
  while r_i < 4
    r = r_i * 4
    t0 = tmp.get(r) or 0
    t1 = tmp.get(r + 1) or 0
    t2 = tmp.get(r + 2) or 0
    t3 = tmp.get(r + 3) or 0
    a1 = t0 + t2
    b1 = t0 - t2
    uc = floor_div65536(t1 * c2) - (t3 + floor_div65536(t3 * c1))
    ud = (t1 + floor_div65536(t1 * c1)) + floor_div65536(t3 * c2)
    out = out.set(r, floor_div_pow2(a1 + ud + 4, 3)) or out
    out = out.set(r + 3, floor_div_pow2(a1 - ud + 4, 3)) or out
    out = out.set(r + 1, floor_div_pow2(b1 + uc + 4, 3)) or out
    out = out.set(r + 2, floor_div_pow2(b1 - uc + 4, 3)) or out
    r_i += 1
  end
  out
end

# Store planes as List(List(Int)) rows for fast O(w) updates
fn make_plane(w: Int, h: Int, init_val: Int) : List(List(Int))
  row = repeat_ints(init_val, w)
  var rows = []
  var y = 0
  while y < h
    rows = rows.append(row)
    y += 1
  end
  rows
end

fn plane_get(rows: List(List(Int)), x: Int, y: Int, dflt: Int) : Int
  row = rows.get(y) or []
  row.get(x) or dflt
end

fn write_4x4_block(
  rows0: List(List(Int)),
  bx: Int,
  by: Int,
  vals16: List(Int),
  add_res?: Bool,
  res16: List(Int)
) : List(List(Int))
  var rows = rows0
  var r = 0
  while r < 4
    y = by + r
    row = rows.get(y) or []
    prefix = row.take(bx)
    suffix = row.drop(bx + 4)
    var seg = []
    var c = 0
    while c < 4
      v0 = vals16.get(r * 4 + c) or 0
      v = if add_res?: clamp255(v0 + (res16.get(r * 4 + c) or 0)) else: v0
      seg = seg.append(v)
      c += 1
    end
    rows = rows.set(y, prefix.concat(seg).concat(suffix)) or rows
    r += 1
  end
  rows
end

fn add_4x4_res(rows0: List(List(Int)), bx: Int, by: Int, res16: List(Int)) : List(List(Int))
  var rows = rows0
  var r = 0
  while r < 4
    y = by + r
    row = rows.get(y) or []
    prefix = row.take(bx)
    mid = row.drop(bx).take(4)
    suffix = row.drop(bx + 4)
    var seg = []
    var c = 0
    while c < 4
      pv = mid.get(c) or 128
      rv = res16.get(r * 4 + c) or 0
      seg = seg.append(clamp255(pv + rv))
      c += 1
    end
    rows = rows.set(y, prefix.concat(seg).concat(suffix)) or rows
    r += 1
  end
  rows
end

fn vp8_predict_block(rows0: List(List(Int)), mode: Int, x0: Int, y0: Int, sz: Int) : List(List(Int))
  var rows = rows0
  above_row = if y0 > 0: rows.get(y0 - 1) or [] else: []
  tl = if x0 > 0 and y0 > 0
    above_row.get(x0 - 1) or 127
  else if y0 == 0
    127
  else
    129
  end
  if mode == 0
    var sum_a = 0
    var sum_l = 0
    if y0 > 0
      var dx = 0
      while dx < sz
        sum_a += above_row.get(x0 + dx) or 127
        dx += 1
      end
    end
    if x0 > 0
      var dy = 0
      while dy < sz
        sum_l += plane_get(rows, x0 - 1, y0 + dy, 129)
        dy += 1
      end
    end
    dc = if x0 == 0 and y0 == 0
      128
    else if y0 == 0
      (sum_l + sz / 2) / sz
    else if x0 == 0
      (sum_a + sz / 2) / sz
    else
      (sum_a + sum_l + sz) / (sz * 2)
    end
    fill = repeat_ints(dc, sz)
    var dy2 = 0
    while dy2 < sz
      row = rows.get(y0 + dy2) or []
      rows = rows.set(y0 + dy2, row.take(x0).concat(fill).concat(row.drop(x0 + sz))) or rows
      dy2 += 1
    end
    return rows
  end
  var dy = 0
  while dy < sz
    row = rows.get(y0 + dy) or []
    left = if x0 > 0: row.get(x0 - 1) or 129 else: 129
    var fill = []
    var dx = 0
    while dx < sz
      above = if y0 > 0: above_row.get(x0 + dx) or 127 else: 127
      v = if mode == 1: above else if mode == 2: left else: clamp255(above + left - tl)
      fill = fill.append(v)
      dx += 1
    end
    rows = rows.set(y0 + dy, row.take(x0).concat(fill).concat(row.drop(x0 + sz))) or rows
    dy += 1
  end
  rows
end

fn b_avg2(a: Int, b: Int) : Int
  (a + b + 1) / 2
end

fn b_avg3(a: Int, b: Int, c: Int) : Int
  (a + 2 * b + c + 2) / 4
end

fn bpred_top_samples(rows: List(List(Int)), bx: Int, by: Int, stride: Int) : List(Int)
  above_row = if by > 0: rows.get(by - 1) or [] else: []
  a0 = if by > 0: above_row.get(bx) or 127 else: 127
  a1 = if by > 0: above_row.get(bx + 1) or 127 else: 127
  a2 = if by > 0: above_row.get(bx + 2) or 127 else: 127
  a3 = if by > 0: above_row.get(bx + 3) or 127 else: 127
  if bx + 4 >= stride
    return [a0, a1, a2, a3, a3, a3, a3, a3]
  end
  if (bx % 16) == 12 and (by % 16) != 0
    mb_y0 = by - (by % 16)
    if mb_y0 > 0
      mb_ar = rows.get(mb_y0 - 1) or []
      return [
        a0,
        a1,
        a2,
        a3,
        mb_ar.get(bx + 4) or 127,
        mb_ar.get(bx + 5) or 127,
        mb_ar.get(bx + 6) or 127,
        mb_ar.get(bx + 7) or 127
      ]
    end
    return [a0, a1, a2, a3, 127, 127, 127, 127]
  end
  e = if by > 0: above_row.get(bx + 4) or 127 else: 127
  f = if by > 0: above_row.get(bx + 5) or 127 else: 127
  g = if by > 0: above_row.get(bx + 6) or 127 else: 127
  h = if by > 0: above_row.get(bx + 7) or 127 else: 127
  [a0, a1, a2, a3, e, f, g, h]
end

fn bpred_diagonal_vals(mode: Int, p: List(Int), l: List(Int), tl: Int, pp: List(Int)) : List(Int)
  a0 = p.get(0) or 127
  a1 = p.get(1) or 127
  a2 = p.get(2) or 127
  a3 = p.get(3) or 127
  e = p.get(4) or 127
  f = p.get(5) or 127
  g = p.get(6) or 127
  h = p.get(7) or 127
  l0 = l.get(0) or 129
  l1 = l.get(1) or 129
  l2 = l.get(2) or 129
  l3 = l.get(3) or 129
  if mode == 4
    var out = []
    var r = 0
    while r < 4
      var c = 0
      while c < 4
        i = r + c
        v = if i == 6
          b_avg3(g, h, h)
        else
          b_avg3(p.get(i) or 127, p.get(i + 1) or 127, p.get(i + 2) or 127)
        end
        out = out.append(v)
        c += 1
      end
      r += 1
    end
    return out
  end
  if mode == 5
    var out = []
    var r = 0
    while r < 4
      var c = 0
      while c < 4
        k = c - r + 4
        out = out.append(b_avg3(pp.get(k - 1) or 128, pp.get(k) or 128, pp.get(k + 1) or 128))
        c += 1
      end
      r += 1
    end
    return out
  end
  if mode == 6
    var out = []
    var r = 0
    while r < 4
      var c = 0
      while c < 4
        z = 2 * c - r
        v = if z == 0 or z == 2 or z == 4 or z == 6
          i = c - (r / 2) + 4
          b_avg2(pp.get(i) or 128, pp.get(i + 1) or 128)
        else if z == 1 or z == 3 or z == 5
          i = c - (r / 2) + 4
          b_avg3(pp.get(i - 1) or 128, pp.get(i) or 128, pp.get(i + 1) or 128)
        else if z == -1
          b_avg3(l0, tl, a0)
        else if z == -2
          b_avg3(l1, l0, tl)
        else
          b_avg3(l2, l1, l0)
        end
        out = out.append(v)
        c += 1
      end
      r += 1
    end
    return out
  end
  if mode == 7
    return [
      b_avg2(a0, a1),
      b_avg2(a1, a2),
      b_avg2(a2, a3),
      b_avg2(a3, e),
      b_avg3(a0, a1, a2),
      b_avg3(a1, a2, a3),
      b_avg3(a2, a3, e),
      b_avg3(a3, e, f),
      b_avg2(a1, a2),
      b_avg2(a2, a3),
      b_avg2(a3, e),
      b_avg3(e, f, g),
      b_avg3(a1, a2, a3),
      b_avg3(a2, a3, e),
      b_avg3(a3, e, f),
      b_avg3(f, g, h)
    ]
  end
  if mode == 8
    var out = []
    var r = 0
    while r < 4
      var c = 0
      while c < 4
        z = 2 * r - c
        v = if z == 0 or z == 2 or z == 4 or z == 6
          i = 4 - (r - (c / 2))
          b_avg2(pp.get(i) or 128, pp.get(i - 1) or 128)
        else if z == 1 or z == 3 or z == 5
          i = 4 - (r - (c / 2))
          b_avg3(pp.get(i + 1) or 128, pp.get(i) or 128, pp.get(i - 1) or 128)
        else if z == -1
          b_avg3(l0, tl, a0)
        else if z == -2
          b_avg3(tl, a0, a1)
        else
          b_avg3(a0, a1, a2)
        end
        out = out.append(v)
        c += 1
      end
      r += 1
    end
    return out
  end
  [
    b_avg2(l0, l1),
    b_avg3(l0, l1, l2),
    b_avg2(l1, l2),
    b_avg3(l1, l2, l3),
    b_avg2(l1, l2),
    b_avg3(l1, l2, l3),
    b_avg2(l2, l3),
    b_avg3(l2, l3, l3),
    b_avg2(l2, l3),
    b_avg3(l2, l3, l3),
    l3,
    l3,
    l3,
    l3,
    l3,
    l3
  ]
end

fn vp8_predict_4x4_vals(rows: List(List(Int)), lib_m: Int, bx: Int, by: Int, stride: Int) : List(
  Int
)
  mode = vp8_mode_map.get(lib_m) or 0
  p = bpred_top_samples(rows, bx, by, stride)
  a0 = p.get(0) or 127
  a1 = p.get(1) or 127
  a2 = p.get(2) or 127
  a3 = p.get(3) or 127
  e = p.get(4) or 127
  l0 = if bx > 0: plane_get(rows, bx - 1, by, 129) else: 129
  l1 = if bx > 0: plane_get(rows, bx - 1, by + 1, 129) else: 129
  l2 = if bx > 0: plane_get(rows, bx - 1, by + 2, 129) else: 129
  l3 = if bx > 0: plane_get(rows, bx - 1, by + 3, 129) else: 129
  tl = if bx > 0 and by > 0
    plane_get(rows, bx - 1, by - 1, 127)
  else if by == 0
    127
  else
    129
  end
  if mode == 0
    dc = (a0 + a1 + a2 + a3 + l0 + l1 + l2 + l3 + 4) / 8
    return repeat_ints(dc, 16)
  end
  if mode == 1
    var out = []
    ls = [l0, l1, l2, l3]
    aa = [a0, a1, a2, a3]
    for lv in ls
      for av in aa
        out = out.append(clamp255(av + lv - tl))
      end
    end
    return out
  end
  if mode == 2
    t = [b_avg3(tl, a0, a1), b_avg3(a0, a1, a2), b_avg3(a1, a2, a3), b_avg3(a2, a3, e)]
    return t.concat(t).concat(t).concat(t)
  end
  if mode == 3
    v0 = b_avg3(tl, l0, l1)
    v1 = b_avg3(l0, l1, l2)
    v2 = b_avg3(l1, l2, l3)
    v3 = b_avg3(l2, l3, l3)
    return [v0, v0, v0, v0, v1, v1, v1, v1, v2, v2, v2, v2, v3, v3, v3, v3]
  end
  pp = [l3, l2, l1, l0, tl, a0, a1, a2, a3]
  bpred_diagonal_vals(mode, p, [l0, l1, l2, l3], tl, pp)
end

struct Vp8DecodeState
  y_rows: List(List(Int))
  u_rows: List(List(Int))
  v_rows: List(List(Int))
  bd0: BoolDec
  p_decs: List(BoolDec)
  above_y2_nz: List(Int)
  above_y_nz: List(Int)
  above_u_nz: List(Int)
  above_v_nz: List(Int)
  above_b_mode: List(Int)
end

fn read_mb_modes(hdr: Vp8Header, bd0: BoolDec, above_b0: List(Int), left_b0: List(Int), mb_x: Int) : (
  Int,
  Bool,
  Int,
  List(Int),
  Int,
  BoolDec,
  List(Int),
  List(Int)
)
  var bd = bd0
  var seg_id = 0
  if hdr.seg_en? and hdr.update_map?
    (s0, b0) = bd_get_bit(bd, hdr.seg_probs.get(0) or 255)
    if s0 == 1
      (s2, b2) = bd_get_bit(b0, hdr.seg_probs.get(2) or 255)
      seg_id = s2 + 2
      bd = b2
    else
      (s1, b1) = bd_get_bit(b0, hdr.seg_probs.get(1) or 255)
      seg_id = s1
      bd = b1
    end
  end
  qi_raw = if hdr.seg_en?
    sq = hdr.seg_q.get(seg_id) or 0
    if hdr.seg_abs?: sq else: hdr.y_ac_qi + sq
  else
    hdr.y_ac_qi
  end
  qi = clip_s(qi_raw, 0, 127)
  skip? = if hdr.skip_en?
    (sb, bs) = bd_get_bit(bd, hdr.prob_skip_false)
    bd = bs
    sb == 1
  else
    false
  end
  (ymode, by1) = bd_get_tree(bd, vp8_kf_ymode_tree, vp8_kf_ymode_probs, 0)
  bd = by1
  var bmodes = repeat_ints(0, 16)
  var ab = above_b0
  var lb = left_b0
  if ymode == 4
    var r = 0
    while r < 4
      var c = 0
      while c < 4
        am = ab.get(mb_x * 4 + c) or 0
        lm = lb.get(r) or 0
        (bm, bbm) = bd_get_bmode(bd, (am * 10 + lm) * 9)
        bd = bbm
        bmodes = bmodes.set(r * 4 + c, bm) or bmodes
        ab = ab.set(mb_x * 4 + c, bm) or ab
        lb = lb.set(r, bm) or lb
        c += 1
      end
      r += 1
    end
  else
    m = vp8_y16_bmap.get(ymode) or 0
    var i = 0
    while i < 4
      ab = ab.set(mb_x * 4 + i, m) or ab
      lb = lb.set(i, m) or lb
      i += 1
    end
  end
  (uv_mode, buv) = bd_get_tree(bd, vp8_kf_uvmode_tree, vp8_kf_uvmode_probs, 0)
  (qi, skip?, ymode, bmodes, uv_mode, buv, ab, lb)
end

struct MbCtx
  left_y2_nz: Int
  left_y_nz: List(Int)
  left_u_nz: List(Int)
  left_v_nz: List(Int)
  left_b_mode: List(Int)
end

fn zero_mb_ctx(st0: Vp8DecodeState, mb_x: Int) : (Vp8DecodeState, MbCtx)
  var ayn = st0.above_y_nz
  var i = 0
  while i < 4
    ayn = ayn.set(mb_x * 4 + i, 0) or ayn
    i += 1
  end
  var aun = st0.above_u_nz
  var avn = st0.above_v_nz
  var j = 0
  while j < 2
    aun = aun.set(mb_x * 2 + j, 0) or aun
    avn = avn.set(mb_x * 2 + j, 0) or avn
    j += 1
  end
  st1 = Vp8DecodeState(
    y_rows: st0.y_rows,
    u_rows: st0.u_rows,
    v_rows: st0.v_rows,
    bd0: st0.bd0,
    p_decs: st0.p_decs,
    above_y2_nz: st0.above_y2_nz,
    above_y_nz: ayn,
    above_u_nz: aun,
    above_v_nz: avn,
    above_b_mode: st0.above_b_mode
  )
  (
    st1,
    MbCtx(
      left_y2_nz: 0,
      left_y_nz: [0, 0, 0, 0],
      left_u_nz: [0, 0],
      left_v_nz: [0, 0],
      left_b_mode: [0, 0, 0, 0]
    )
  )
end

fn decode_uv_plane(
  rows0: List(List(Int)),
  tbd0: BoolDec,
  probs: List(Int),
  uv_mode: Int,
  q_dc: Int,
  q_ac: Int,
  mb_x: Int,
  mb_y: Int,
  above_nz0: List(Int),
  left_nz0: List(Int)
) : (List(List(Int)), BoolDec, List(Int), List(Int))
  var rows = vp8_predict_block(rows0, uv_mode, mb_x * 8, mb_y * 8, 8)
  var tbd = tbd0
  var above_nz = above_nz0
  var left_nz = left_nz0
  var r = 0
  while r < 2
    var c = 0
    while c < 2
      ctx = (above_nz.get(mb_x * 2 + c) or 0) + (left_nz.get(r) or 0)
      (coeffs, nz, tbd1) = vp8_read_coeffs(tbd, probs, 2, q_dc, q_ac, ctx)
      tbd = tbd1
      above_nz = above_nz.set(mb_x * 2 + c, nz) or above_nz
      left_nz = left_nz.set(r, nz) or left_nz
      res = vp8_idct_res(coeffs)
      rows = add_4x4_res(rows, mb_x * 8 + c * 4, mb_y * 8 + r * 4, res)
      c += 1
    end
    r += 1
  end
  (rows, tbd, above_nz, left_nz)
end

fn decode_y_mb(
  hdr: Vp8Header,
  y_rows0: List(List(Int)),
  tbd0: BoolDec,
  above_y2_0: List(Int),
  above_y_0: List(Int),
  ctx0: MbCtx,
  qi: Int,
  ymode: Int,
  bmodes: List(Int),
  mb_x: Int,
  mb_y: Int
) : (List(List(Int)), BoolDec, List(Int), List(Int), Int, List(Int))
  dq_y1_dc = vp8_dc_table.get(clip_s(qi + hdr.y_dc_d, 0, 127)) or 4
  dq_y1_ac = vp8_ac_table.get(qi) or 4
  dq_y2_dc = (vp8_dc_table.get(clip_s(qi + hdr.y2_dc_d, 0, 127)) or 4) * 2
  dq_y2_ac = max_i(8, ((vp8_ac_table.get(clip_s(qi + hdr.y2_ac_d, 0, 127)) or 4) * 155) / 100)
  var tbd = tbd0
  var ay2 = above_y2_0
  var ly2 = ctx0.left_y2_nz
  var ay = above_y_0
  var ly = ctx0.left_y_nz
  var y_rows = y_rows0
  var y2_dc = repeat_ints(0, 16)
  x0 = mb_x * 16
  y0 = mb_y * 16
  stride = y_rows0.get(0).map(fn(r) r.size end) or 16
  if ymode != 4
    ctx2 = (ay2.get(mb_x) or 0) + ly2
    (c_y2, nz2, tbd2) = vp8_read_coeffs(tbd, hdr.probs, 1, dq_y2_dc, dq_y2_ac, ctx2)
    tbd = tbd2
    ay2 = ay2.set(mb_x, nz2) or ay2
    ly2 = nz2
    y2_dc = vp8_wht4x4(c_y2)
    y_rows = vp8_predict_block(y_rows, ymode, x0, y0, 16)
  end
  var r = 0
  while r < 4
    var c = 0
    while c < 4
      bi = r * 4 + c
      ptype = if ymode == 4: 3 else: 0
      bctx = (ay.get(mb_x * 4 + c) or 0) + (ly.get(r) or 0)
      (c_y0, nzy, tbd3) = vp8_read_coeffs(tbd, hdr.probs, ptype, dq_y1_dc, dq_y1_ac, bctx)
      tbd = tbd3
      ay = ay.set(mb_x * 4 + c, nzy) or ay
      ly = ly.set(r, nzy) or ly
      c_y = if ymode != 4: c_y0.set(0, y2_dc.get(bi) or 0) or c_y0 else: c_y0
      res = vp8_idct_res(c_y)
      if ymode == 4
        pred_v = vp8_predict_4x4_vals(y_rows, bmodes.get(bi) or 0, x0 + c * 4, y0 + r * 4, stride)
        y_rows = write_4x4_block(y_rows, x0 + c * 4, y0 + r * 4, pred_v, true, res)
      else
        y_rows = add_4x4_res(y_rows, x0 + c * 4, y0 + r * 4, res)
      end
      c += 1
    end
    r += 1
  end
  (y_rows, tbd, ay2, ay, ly2, ly)
end

fn decode_vp8_step_mb(
  hdr: Vp8Header,
  st0: Vp8DecodeState,
  ctx0: MbCtx,
  mb_x: Int,
  mb_y: Int,
  pidx: Int
) : (Vp8DecodeState, MbCtx)
  (qi, skip?, ymode, bmodes, uv_mode, bd1, ab1, lb1) = read_mb_modes(
    hdr,
    st0.bd0,
    st0.above_b_mode,
    ctx0.left_b_mode,
    mb_x
  )
  stride = st0.y_rows.get(0).map(fn(r) r.size end) or 16
  if skip?
    var yr = st0.y_rows
    var ay2 = st0.above_y2_nz
    var ly2 = ctx0.left_y2_nz
    if ymode != 4
      yr = vp8_predict_block(yr, ymode, mb_x * 16, mb_y * 16, 16)
      ay2 = ay2.set(mb_x, 0) or ay2
      ly2 = 0
    else
      var bi = 0
      while bi < 16
        bx = mb_x * 16 + (bi % 4) * 4
        by = mb_y * 16 + (bi / 4) * 4
        pv = vp8_predict_4x4_vals(yr, bmodes.get(bi) or 0, bx, by, stride)
        yr = write_4x4_block(yr, bx, by, pv, false, [])
        bi += 1
      end
    end
    ur = vp8_predict_block(st0.u_rows, uv_mode, mb_x * 8, mb_y * 8, 8)
    vr = vp8_predict_block(st0.v_rows, uv_mode, mb_x * 8, mb_y * 8, 8)
    (st_z, ctx_z) = zero_mb_ctx(st0, mb_x)
    return (
      Vp8DecodeState(
        y_rows: yr,
        u_rows: ur,
        v_rows: vr,
        bd0: bd1,
        p_decs: st0.p_decs,
        above_y2_nz: ay2,
        above_y_nz: st_z.above_y_nz,
        above_u_nz: st_z.above_u_nz,
        above_v_nz: st_z.above_v_nz,
        above_b_mode: ab1
      ),
      MbCtx(
        left_y2_nz: ly2,
        left_y_nz: ctx_z.left_y_nz,
        left_u_nz: ctx_z.left_u_nz,
        left_v_nz: ctx_z.left_v_nz,
        left_b_mode: lb1
      )
    )
  end
  tbd0 = st0.p_decs.get(pidx) or bd1
  (yr, tbd1, ay2, ay, ly2, ly) = decode_y_mb(
    hdr,
    st0.y_rows,
    tbd0,
    st0.above_y2_nz,
    st0.above_y_nz,
    ctx0,
    qi,
    ymode,
    bmodes,
    mb_x,
    mb_y
  )
  dq_uv_dc_raw = vp8_dc_table.get(clip_s(qi + hdr.uv_dc_d, 0, 127)) or 4
  dq_uv_dc = if dq_uv_dc_raw > 132: 132 else: dq_uv_dc_raw
  dq_uv_ac = vp8_ac_table.get(clip_s(qi + hdr.uv_ac_d, 0, 127)) or 4
  (ur, tbd2, aun, lun) = decode_uv_plane(
    st0.u_rows,
    tbd1,
    hdr.probs,
    uv_mode,
    dq_uv_dc,
    dq_uv_ac,
    mb_x,
    mb_y,
    st0.above_u_nz,
    ctx0.left_u_nz
  )
  (vr, tbd3, avn, lvn) = decode_uv_plane(
    st0.v_rows,
    tbd2,
    hdr.probs,
    uv_mode,
    dq_uv_dc,
    dq_uv_ac,
    mb_x,
    mb_y,
    st0.above_v_nz,
    ctx0.left_v_nz
  )
  p_decs1 = st0.p_decs.set(pidx, tbd3) or st0.p_decs
  st_out = Vp8DecodeState(
    y_rows: yr,
    u_rows: ur,
    v_rows: vr,
    bd0: bd1,
    p_decs: p_decs1,
    above_y2_nz: ay2,
    above_y_nz: ay,
    above_u_nz: aun,
    above_v_nz: avn,
    above_b_mode: ab1
  )
  (st_out, MbCtx(left_y2_nz: ly2, left_y_nz: ly, left_u_nz: lun, left_v_nz: lvn, left_b_mode: lb1))
end

fn yuv_to_rgba_bytes(
  w: Int,
  h: Int,
  y_rows: List(List(Int)),
  u_rows: List(List(Int)),
  v_rows: List(List(Int)),
  alpha_opt: Option(Bytes)
) : Bytes
  var out = []
  var py = 0
  while py < h
    yr = y_rows.get(py) or []
    ur = u_rows.get(py / 2) or []
    vr = v_rows.get(py / 2) or []
    var px = 0
    while px < w
      yv = yr.get(px) or 128
      uv = ur.get(px / 2) or 128
      vv = vr.get(px / 2) or 128
      yc = 298 * (yv - 16) + 128
      ud = uv - 128
      vd = vv - 128
      r = clamp255(floor_div_pow2(yc + 409 * vd, 8))
      g = clamp255(floor_div_pow2(yc - 100 * ud - 208 * vd, 8))
      b = clamp255(floor_div_pow2(yc + 516 * ud, 8))
      a = case alpha_opt
        Some(ab): ab.get(py * w + px) or opaque_byte
        None: opaque_byte
      end
      out = out.append(to_byte_fast(r)).append(to_byte_fast(g)).append(to_byte_fast(b)).append(a)
      px += 1
    end
    py += 1
  end
  Bytes.from_list(out)
end

fn decode_vp8_chunk(chunk: Bytes, max_pixels: Int, alpha_opt: Option(Bytes)) : Result(
  (Int, Int, Bytes),
  Text
)
  hdr = try parse_vp8_header(chunk, max_pixels)
  mb_w = (hdr.w + 15) / 16
  mb_h = (hdr.h + 15) / 16
  var st = Vp8DecodeState(
    y_rows: make_plane(mb_w * 16, mb_h * 16, 128),
    u_rows: make_plane(mb_w * 8, mb_h * 8, 128),
    v_rows: make_plane(mb_w * 8, mb_h * 8, 128),
    bd0: hdr.bd0,
    p_decs: hdr.p_decs,
    above_y2_nz: repeat_ints(0, mb_w),
    above_y_nz: repeat_ints(0, mb_w * 4),
    above_u_nz: repeat_ints(0, mb_w * 2),
    above_v_nz: repeat_ints(0, mb_w * 2),
    above_b_mode: repeat_ints(0, mb_w * 4)
  )
  var mb_y = 0
  while mb_y < mb_h
    var ctx = MbCtx(
      left_y2_nz: 0,
      left_y_nz: [0, 0, 0, 0],
      left_u_nz: [0, 0],
      left_v_nz: [0, 0],
      left_b_mode: [0, 0, 0, 0]
    )
    pidx = mb_y % hdr.num_parts
    var mb_x = 0
    while mb_x < mb_w
      (st_n, ctx_n) = decode_vp8_step_mb(hdr, st, ctx, mb_x, mb_y, pidx)
      st = st_n
      ctx = ctx_n
      mb_x += 1
    end
    mb_y += 1
  end
  rgba = yuv_to_rgba_bytes(hdr.w, hdr.h, st.y_rows, st.u_rows, st.v_rows, alpha_opt)
  Ok((hdr.w, hdr.h, rgba))
end

# ---------- ALPH & Container Parsing ----------
fn unfilter_alpha(raw_a: List(Int), w: Int, h: Int, filt: Int) : Bytes
  var out = []
  var y = 0
  while y < h
    var x = 0
    while x < w
      pos = y * w + x
      cur = raw_a.get(pos) or 0
      pred = if filt == 1
        if x > 0: out.get(pos - 1) or 0 else if y > 0: out.get((y - 1) * w) or 0 else: 0
      else if filt == 2
        if y > 0: out.get((y - 1) * w + x) or 0 else if x > 0: out.get(pos - 1) or 0 else: 0
      else if filt == 3
        if x > 0 and y > 0
          a = out.get(pos - 1) or 0
          b = out.get(pos - w) or 0
          c = out.get(pos - w - 1) or 0
          clip_s(a + b - c, 0, 255)
        else if x > 0
          out.get(pos - 1) or 0
        else if y > 0
          out.get(pos - w) or 0
        else
          0
        end
      else
        0
      end
      out = out.append((cur + pred) % 256)
      x += 1
    end
    y += 1
  end
  Bytes.from_list(out.map(fn(v) to_byte_fast(v) end))
end

fn decode_alph_chunk(chunk: Bytes, w: Int, h: Int) : Result(Bytes, Text)
  return Error("empty ALPH chunk") if chunk.size < 1
  hdr = (chunk.get(0) or zero_byte).to_int
  comp = hdr % 4
  filt = (hdr / 4) % 4
  raw_a = if comp == 0
    return Error("truncated uncompressed ALPH") if chunk.size < 1 + w * h
    var a = []
    var i = 0
    while i < w * h
      a = a.append((chunk.get(1 + i) or zero_byte).to_int)
      i += 1
    end
    a
  else if comp == 1
    pixels = try decode_vp8l_stream(chunk, 1, w, h)
    pixels.map(fn(px) argb_g(px) end)
  else
    return Error("unsupported ALPH compression #{comp}")
  end
  Ok(unfilter_alpha(raw_a, w, h, filt))
end

fn peek_frame_dims(tag: Text, chunk: Bytes) : Option((Int, Int))
  if tag == "VP8L"
    return None if chunk.size < 5
    br0 = make_br(chunk, 1)
    case br_read_bits(br0, 14)
      Ok((w0, br1)):
        case br_read_bits(br1, 14)
          Ok((h0, _)): Some((w0 + 1, h0 + 1))
          Error(_): None
        end
      Error(_): None
    end
  else if tag == "VP8 "
    return None if chunk.size < 10
    w = (try read_u16_le(chunk, 6)) % 16384
    h = (try read_u16_le(chunk, 8)) % 16384
    Some((w, h))
  else
    None
  end
end

struct ChunkScan
  alph: Option(Bytes)
  vp8: Option(Bytes)
  vp8l: Option(Bytes)
  canvas_dims: Option((Int, Int))
end

fn scan_webp_chunks(buf: Bytes, start_pos: Int, end_pos: Int, allow_anmf?: Bool) : Result(
  ChunkScan,
  Text
)
  var pos = start_pos
  var alph = None
  var vp8 = None
  var vp8l = None
  var canvas_dims = None
  while pos + 8 <= end_pos and vp8 is None and vp8l is None
    sz = try read_u32_le(buf, pos + 4).or_fail("truncated WebP chunk header")
    data_start = pos + 8
    data_end = data_start + sz
    if data_end > end_pos
      return Error("truncated WebP chunk payload")
    end
    payload = buf.slice(data_start, data_end)
    if fourcc?(buf, pos, "VP8X")
      return Error("truncated VP8X chunk") if sz < 10
      cw = (try read_u24_le(payload, 4).or_fail("VP8X width")) + 1
      ch = (try read_u24_le(payload, 7).or_fail("VP8X height")) + 1
      canvas_dims = Some((cw, ch))
    else if fourcc?(buf, pos, "ALPH")
      alph = Some(payload)
    else if fourcc?(buf, pos, "VP8 ")
      vp8 = Some(payload)
    else if fourcc?(buf, pos, "VP8L")
      vp8l = Some(payload)
    else if allow_anmf? and fourcc?(buf, pos, "ANMF")
      return Error("truncated ANMF chunk") if sz < 16
      fw = (try read_u24_le(payload, 6).or_fail("ANMF width")) + 1
      fh = (try read_u24_le(payload, 9).or_fail("ANMF height")) + 1
      sub = try scan_webp_chunks(payload, 16, payload.size, false)
      return Ok(
        ChunkScan(alph: sub.alph, vp8: sub.vp8, vp8l: sub.vp8l, canvas_dims: Some((fw, fh)))
      )
    end
    pos = data_end + (sz % 2)
  end
  Ok(ChunkScan(alph: alph, vp8: vp8, vp8l: vp8l, canvas_dims: canvas_dims))
end

## Decodes a WebP image (`VP8L`, `VP8 `, `VP8X`+`ALPH`, or first frame of `ANMF`) within `max_pixels` and scales to `max_out_dim`.
fn decode_webp(raw: Bytes, max_pixels: Int, max_out_dim: Int) : Result(Png.DecodedImage, Text)
  return Error("not a WebP image") if not is_webp_bytes?(raw)
  scan = try scan_webp_chunks(raw, 12, raw.size, true)
  (w, h, rgba) = if scan.vp8l is Some(chunk)
    try decode_vp8l_chunk(chunk, max_pixels)
  else if scan.vp8 is Some(chunk)
    (fw, fh) = try peek_frame_dims("VP8 ", chunk).or_fail("invalid VP8 frame header")
    if fw * fh > max_pixels
      return Error("WebP dimensions exceed pixel limit (#{fw}x#{fh})")
    end
    alpha_opt = case scan.alph
      Some(ac): Some(try decode_alph_chunk(ac, fw, fh))
      None: None
    end
    try decode_vp8_chunk(chunk, max_pixels, alpha_opt)
  else
    return Error("WebP file missing VP8/VP8L image chunk")
  end
  (out_w, out_h) = target_dims(w, h, max_out_dim)
  scaled = downsample_rgba(rgba, w, h, out_w, out_h)
  Ok(Png.DecodedImage(width: out_w, height: out_h, rgba_b64: Png.rgba_to_base64(scaled)))
end

## Decodes a `data:image/webp;base64,...` URI within `max_pixels` and `max_out_dim`.
fn decode_data_uri_webp(src: Text, max_pixels: Int, max_out_dim: Int) : Result(
  Png.DecodedImage,
  Text
)
  low = src.trim.ascii_lowercase
  return Error("not a WebP data URI") if not low.starts_with?("data:image/webp")
  parts = src.trim.split(",")
  return Error("malformed WebP data URI") if parts.size < 2
  meta = (parts.get(0) or "").ascii_lowercase
  return Error("only base64 WebP data URIs are supported") if not meta.contains?(";base64")
  b64 = parts.drop(1).join(",")
  raw = try Png.base64_to_bytes(b64).or_fail("invalid base64 WebP data URI")
  decode_webp(raw, max_pixels, max_out_dim)
end

test "WebP decodes VP8L lossless, VP8 lossy with B_PRED, VP8X+ALPH, ANMF, data URI, and guards pixel caps"
  # 4x4 VP8L ColorIndexing palette image (red, green, yellow columns) generated by ffmpeg
  ll_hex = "5249464624000000574542505650384c170000002f03c0000017201048da1f7a8df98ff98f55a05211fd0f00"
  ll_bs = Bytes.from_hex(ll_hex) or stop "bad ll_hex"
  assert is_webp_bytes?(ll_bs)
  assert decode_webp(ll_bs, 131072, 160) is Ok(dec_ll)
  assert dec_ll.width == 4 and dec_ll.height == 4
  px_ll = Png.base64_to_bytes(dec_ll.rgba_b64) or stop "bad ll b64"
  assert px_ll.size == 64
  # (0,0) red, (1,0) green, (2,0) yellow
  assert (px_ll.get(0) or zero_byte).to_int == 255
  assert (px_ll.get(1) or zero_byte).to_int == 0
  assert (px_ll.get(3) or zero_byte).to_int == 255
  assert (px_ll.get(4) or zero_byte).to_int == 0
  assert (px_ll.get(5) or zero_byte).to_int == 255
  assert (px_ll.get(8) or zero_byte).to_int == 255
  assert (px_ll.get(9) or zero_byte).to_int == 255

  # 24x24 VP8L gradient (Predictor + CrossColor)
  gll_hex = "524946468c000000574542505650384c7f0000002f17c00500701c499213a567e01978069e15eab4782368db3666b631fb99fdcc82a06ddb98d9c6ec67f6334bff05248913a215004424224a2944a4944a295555754b11512925e201a5ee08b9273d20b7d24372959e8053f514bca27a12febfe73bcb98396b4a4f4723b2b9f969d1a4416473f3537a3a9aeff1d457af7d580100"
  gll_bs = Bytes.from_hex(gll_hex) or stop "bad gll_hex"
  assert decode_webp(gll_bs, 131072, 160) is Ok(dec_gll)
  assert dec_gll.width == 24 and dec_gll.height == 24
  assert (Png.base64_to_bytes(dec_gll.rgba_b64).map(fn(b) b.size end) or 0) == 24 * 24 * 4

  # 24x24 VP8 lossy with B_PRED + multi-segment Q
  gloss_hex = "52494646f80100005745425056503820ec010000300d009d012a180018003e9140984825a422a130180800b012096c009d2f81f807085f33d145e0ffed3b747fc036903fc07ab97f33e933f500fe01ec67e82dfa67e901faddf055fb1dfb01ec96f14ff7071b5a9899d4f993fe16a807e801532945cbf5213e336edb466104b70cc97fbbc74000fefc030cc9dc7e2c9a479f82f4fe28c9b7a3e5cd696bdbdb5acaffb31978d06d1da541eac9fb977203abd01d9a68f04a7c11be550fefff9b8feac97437d60db3510c8ed3df7ff1bd38fa550fc748cbd2f628aeaffe6f9ad872729d02716f0e32afb3226e9f2cb0c3f9a697bc299aed4dba8f9c702190e829fff85df49f3b2b47fe6a0b2adf7d3e512e67735f2ff71b7bfc8f9d3d9d534ca148caf4ccab48c78b87dedd1a61b3ff3fcbf152a3b18a1df31bcd0270d6908aec5dbc5ea17ed0faf595f4d367bb6ec3d11089c7ecd452764d3c2dbec3e797dbd629b6aae9a76d4d932cb58cc7c1d7f49ad4ed4a8034b40a0e8593f5e19c73820100c5bdfddbc06e0aec4d7dda6b8b43a1fdfc96be2be6543e8540ff4367cbbe3f44e2d19bc0191efdbb08ace74067243bf02fb0f483d3afce68893cdb1406cf8f91a903a132eab7d2246c4c4803d7e49311f8b345f7ab7c1a418bba5aba9665576aabfc4ca3e093ee1bb5bfe4cafa62e68a1b77fd4377ff93e3f5df4fb8ea800000"
  gloss_bs = Bytes.from_hex(gloss_hex) or stop "bad gloss_hex"
  assert decode_webp(gloss_bs, 131072, 160) is Ok(dec_gl)
  assert dec_gl.width == 24 and dec_gl.height == 24
  px_gl = Png.base64_to_bytes(dec_gl.rgba_b64) or stop "bad gl b64"
  assert px_gl.size == 24 * 24 * 4
  # Top-left pixels near black/dark (Y~17), bottom/bar colors non-uniform
  assert (px_gl.get(0) or zero_byte).to_int < 30
  assert (px_gl.get(3) or zero_byte).to_int == 255
  assert (px_gl.get(16) or zero_byte).to_int > 180

  # 48x48 VP8 lossy with Y16 + dense B_PRED 4x4 modes
  bp_hex = "524946467602000057454250565038206a0200003010009d012a300030003eb558a34ca725a3222abaa800e016896c009d3284792fa0798253ff94fe1ffc37e35e567fdafd806700fd30fd4df777feefea039c03d803f557d803f557d293f6f3e0e70003f9cf525ae8bbeffee553bbb5c640fd500f2bbff2fca6fd11e877d64080689e7b52964d9f3218824a2c705bb4db3edf910f14d6ea8fa4df05390000fb51f9a8d708572c584689aa9b320debd8aa98b3d2877dc19c2ab96c0583ae4a82602b8577efbc9026e4aab6b72cd398d216e787f25e8d02bc44d58440867af03aae1ab7e429e209977ff1f4cd6ae9b5e57abeff9ab22f272a3adedd6e0c4965eb6c88c71030eb5c4dd9a8748aa7730dcbe963e8ecf63f98a07a08f00484cf44b0e3b25de43cfefb62bf5214d798943478ef681e7d2d34e9b93f06e3c3f10122d52fdca5ed9ce2e584fde4596bb27e3fe31479eae91807aac76f49f64339bcf86404c88a5b7ba82e2e1670e3a75e070e7486ca8961852e69bd517f1637d804a538e4c74b45e9a4591ae1987d024ebc7f7ad223458cf98e5455c4720caf3992722a44a13f1012325badfbadf2374b1d842cbbee5569ce5b113d58794ee7a87188a3481cce5d0f502c72a03b479d3c61258764f87baccc9911b5b92d7a3da36d2c23f90baf65933a3ae96dc0cff995f8600425b7695ca5826692ddaf065c3bd179ceb1bc3bd1bfe5efffbac4eb634d2961b15cfffa66170d209a45cc253d6ea2e7ef89c582e4be45dbe774031d165bc0042fc1e74e9dbc7fdad863fe7fe6e573c78892ff85359125b84dbb3897980120bea27e3135ba55f826e6895e1f9b44ad10b3f19dc51b93b8017f0d7f134638424507e805cac4167ae3135f6c5c800000"
  bp_bs = Bytes.from_hex(bp_hex) or stop "bad bp_hex"
  assert decode_webp(bp_bs, 131072, 32) is Ok(dec_bp)
  assert dec_bp.width == 32 and dec_bp.height == 32

  # 16x16 VP8X + ALPH (VP8L-compressed alpha: 128 on left half, 255 on right half) + VP8
  al_hex = "524946461601000057454250565038580a000000100000000f00000f0000414c504813000000010ff0c0ff888820164ce62fdd9d4144ff23170056503820dc0000005004009d012a1000100002003425b00274722b936ee000f247fec7fd9be08bf583d19ae4003bfb9956f10000fef967f4e1a9d77fed8a301a3be7e4e9b7be762e51fb253bcbde88b2c7eb74474bf7e16d7a3c5997b7fd1c1be64ffe93ba658b9e3befc5a1ed12fff1dda6c4a3e5afa3efcfbe1351010cf86efab9f8d63b2bc570a63babff898f973c3fef27fc145e14ffed7f9728bfd64c9201af37707bff1180ebe2f83c84effff2164ea24f7288f4f623477ae966b5bcfc03f1cbf504bef345cb2466010f6e7a004ffd73227bf83bbf848d75ffd6f9c469ff800000"
  al_bs = Bytes.from_hex(al_hex) or stop "bad al_hex"
  assert decode_webp(al_bs, 131072, 160) is Ok(dec_al)
  assert dec_al.width == 16 and dec_al.height == 16
  px_al = Png.base64_to_bytes(dec_al.rgba_b64) or stop "bad al b64"
  assert (px_al.get(3) or zero_byte).to_int == 128
  assert (px_al.get(35) or zero_byte).to_int == 255

  # Animated WebP (VP8X + ANIM + ANMF first frame)
  anim_hex = "524946466a02000057454250565038580a000000120000000f00000f0000414e494d06000000ffffffff0100414e4d461a0100000000000000000f00000f0000f40100005650382002010000f005009d012a1000100002003425b002747200fb66b949fd66df55e000e918fd55ff55eac77202b80546dcd137c03f500b679932debbc00000fef967e278b7287f965e6f52e6c1367282de1f93442f1ddce953f4730730f7b98cc1381cd79c6c6bdf24ce5822f1f4be2df0eb9ffeffcceaa138f9bb9f415d49f3febfec66cc4c37f41d535ad1178e28eeac53dcf600dc6b4eacf9c4cf8067a9c8710929e6fcc40a8b103c64bbffc767ef4e5d5aeb75989ffcc86dfa196cd78f68919bf8c4e647f5af2275f2cff797074bf8c470763f2f7a768ca7d745fcffba9d715fe69b6f41ef33d9c277f5e507f5caa0dbffd1ad712efa526da316e299ffa3d3456eaae2ba0000414e4d461c0100000000000000000f00000f0000f401000056503820040100001005009d012a1000100002003425b002746f805c95eeb37000748dfeaafa225c803631667fbe01fa805b3cc997e2d6ae0000fef967f4e1a9aeffd8d0844cf9a1c47603731beb9f70954cefb44f1e06efdf3a17778155e6bce3605c791e726866eed07ac930619ffbe534a0528cf4aa107575fd75829fe179e6eb345e3868f1afe7cf4ca3dba7bce12200f350e5c45eadc7df65ffbf3df3dac298d9b3db6c6582b6007ffc76f85f4fbbe1edaa4be2fff32f348b6af68d006aadeddf5bee94fe3fd301fe6d631667be9c0554ca240a1f9a13c67deb96197fdd44fc03f1caca55de54b4d21f6e21fb75efc311bff2d973931fb680593a6e2bfe6a71ffeb9798997fff22c000"
  anim_bs = Bytes.from_hex(anim_hex) or stop "bad anim_hex"
  assert decode_webp(anim_bs, 131072, 160) is Ok(dec_an)
  assert dec_an.width == 16 and dec_an.height == 16

  # Data URI + pixel cap guard
  uri = "data:image/webp;base64,#{Png.rgba_to_base64(ll_bs)}"
  assert decode_data_uri_webp(uri, 131072, 160) is Ok(dec_uri)
  assert dec_uri.width == 4 and dec_uri.height == 4
  assert decode_webp(gloss_bs, 100, 160) is Error(_)
  assert not is_webp_bytes?("GIF89a".bytes)
end
