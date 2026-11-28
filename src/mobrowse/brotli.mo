## Pure-Mo RFC 7932 Brotli (`Content-Encoding: br`) decompressor built with `Mobrowse.BrotliDict`.
module Mobrowse.Brotli
expose decompress_brotli
use Mobrowse.BrotliDict

zero_byte = 0.to_byte or stop "zero_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "byte_table"
)
  .to_list

fn build_pow2_table() : List(Int)
  var out = []
  var v = 1
  var i = 0
  while i <= 40
    out = out.append(v)
    v = v * 2
    i += 1
  end
  out
end

pow2_tbl = build_pow2_table()

fn pow2(n: Int) : Int
  pow2_tbl.get(n) or 1
end

fn to_byte_fast(v: Int) : Byte
  byte_table.get(v % 256) or zero_byte
end

fn reverse_bits(code: Int, len: Int) : Int
  var c = code
  var rev = 0
  var i = 0
  while i < len
    rev = rev * 2 + (c % 2)
    c = c / 2
    i += 1
  end
  rev
end

fn build_rev8() : List(Int)
  var out = []
  var i = 0
  while i < 256
    out = out.append(reverse_bits(i, 8))
    i += 1
  end
  out
end

rev8_tbl = build_rev8()

fn rev_bits_fast(code: Int, len: Int) : Int
  if len == 8
    rev8_tbl.get(code % 256) or 0
  else if len < 8
    (rev8_tbl.get(code % 256) or 0) / pow2(8 - len)
  else
    reverse_bits(code, len)
  end
end

fn bit_length_up_to(max_val: Int) : Int
  var v = max_val
  var b = 0
  while v > 0
    v = v / 2
    b += 1
  end
  b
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

struct BitReader
  data: Bytes
  pos: Int
  buf: Int
  cnt: Int
end

fn make_reader(data: Bytes) : BitReader
  BitReader(data: data, pos: 0, buf: 0, cnt: 0)
end

fn fill_bits(r0: BitReader, need: Int) : BitReader
  var pos = r0.pos
  var buf = r0.buf
  var cnt = r0.cnt
  n = r0.data.size
  while cnt < need and pos < n
    b = (r0.data.get(pos) or zero_byte).to_int
    buf += b * pow2(cnt)
    pos += 1
    cnt += 8
  end
  BitReader(data: r0.data, pos: pos, buf: buf, cnt: cnt)
end

fn drop_bits(r0: BitReader, nbits: Int) : Result(BitReader, Text)
  return Ok(r0) if nbits == 0
  r1 = fill_bits(r0, nbits)
  return Error("unexpected end of brotli stream") if r1.cnt < nbits
  Ok(BitReader(data: r1.data, pos: r1.pos, buf: r1.buf / pow2(nbits), cnt: r1.cnt - nbits))
end

fn read_bits(r0: BitReader, nbits: Int) : Result((Int, BitReader), Text)
  return Ok((0, r0)) if nbits == 0
  r1 = fill_bits(r0, nbits)
  return Error("unexpected end of brotli stream") if r1.cnt < nbits
  v = r1.buf % pow2(nbits)
  r2 = BitReader(data: r1.data, pos: r1.pos, buf: r1.buf / pow2(nbits), cnt: r1.cnt - nbits)
  Ok((v, r2))
end

fn read_aligned_bytes(r0: BitReader, n: Int) : Result((Bytes, BitReader), Text)
  skip = r0.cnt % 8
  r1 = try drop_bits(r0, skip)
  return Ok((Bytes.empty, r1)) if n == 0
  var buf = r1.buf
  var cnt = r1.cnt
  var pos = r1.pos
  var head = []
  var rem = n
  while rem > 0 and cnt >= 8
    head = head.append(to_byte_fast(buf % 256))
    buf = buf / 256
    cnt -= 8
    rem -= 1
  end
  if pos + rem > r1.data.size
    return Error("unexpected end of uncompressed brotli block")
  end
  tail = r1.data.slice(pos, pos + rem)
  r2 = BitReader(data: r1.data, pos: pos + rem, buf: buf, cnt: cnt)
  if head.empty?
    Ok((tail, r2))
  else
    Ok((Bytes.join([Bytes.from_list(head), tail]), r2))
  end
end

struct HuffTree
  single_sym: Option(Int)
  prim: List(Int)
  sec: List(List((Int, Int, Int)))
end

fn build_huff_tree(lens: List(Int)) : Result(HuffTree, Text)
  var max_l = 0
  var bl_count = repeat_ints(0, 16)
  for l in lens
    if l < 0 or l > 15
      return Error("invalid brotli prefix code length")
    end
    if l > 0
      if l > max_l
        max_l = l
      end
      prev_c = bl_count.get(l) or 0
      bl_count = bl_count.set(l, prev_c + 1) or bl_count
    end
  end
  return Ok(HuffTree(single_sym: Some(0), prim: [], sec: [])) if max_l == 0

  var code = 0
  var next_code = repeat_ints(0, max_l + 1)
  var b = 1
  while b <= max_l
    code = (code + (bl_count.get(b - 1) or 0)) * 2
    next_code = next_code.set(b, code) or next_code
    b += 1
  end

  var prim = repeat_ints(-2, 256)
  var has_long? = max_l > 8
  var sec = if has_long?
    var bkts = []
    var i = 0
    while i < 256
      bkts = bkts.append([])
      i += 1
    end
    bkts
  else
    []
  end

  for (sym, l) in lens.enumerate
    continue if l == 0
    cd = next_code.get(l) or 0
    next_code = next_code.set(l, cd + 1) or next_code
    rev = rev_bits_fast(cd, l)
    if l <= 8
      entry = sym * 16 + l
      step = pow2(l)
      var idx = rev
      while idx < 256
        prim = prim.set(idx, entry) or prim
        idx += step
      end
    else
      lo = rev % 256
      hi = rev / 256
      prim = prim.set(lo, -1) or prim
      bkt = (sec.get(lo) or []).append((hi, l - 8, sym))
      sec = sec.set(lo, bkt) or sec
    end
  end
  Ok(HuffTree(single_sym: None, prim: prim, sec: sec))
end

fn read_huff(r0: BitReader, h: HuffTree) : Result((Int, BitReader), Text)
  if h.single_sym is Some(s)
    return Ok((s, r0))
  end
  r1 = fill_bits(r0, 15)
  lo = r1.buf % 256
  e = h.prim.get(lo) or -2
  if e >= 0
    sym = e / 16
    bl = e % 16
    r2 = try drop_bits(r1, bl)
    return Ok((sym, r2))
  end
  if e == -1
    hi = r1.buf / 256
    for (bits, rem_l, sym) in (h.sec.get(lo) or [])
      if hi % pow2(rem_l) == bits
        r2 = try drop_bits(r1, 8 + rem_l)
        return Ok((sym, r2))
      end
    end
  end
  Error("invalid brotli prefix symbol")
end

cl_order = [1, 2, 3, 4, 0, 5, 17, 6, 16, 7, 8, 9, 10, 11, 12, 13, 14, 15]
cl_vlc_sym = [0, 4, 3, 2, 0, 4, 3, 1, 0, 4, 3, 2, 0, 4, 3, 5]
cl_vlc_len = [2, 2, 2, 3, 2, 2, 2, 4, 2, 2, 2, 3, 2, 2, 2, 4]

fn read_simple_prefix(r0: BitReader, alpha_sz: Int) : Result((HuffTree, BitReader), Text)
  (nsym_raw, r1) = try read_bits(r0, 2)
  nsym = nsym_raw + 1
  maxb = bit_length_up_to(alpha_sz - 1)
  var r = r1
  var syms = []
  var i = 0
  while i < nsym
    (s, rn) = try read_bits(r, maxb)
    return Error("simple prefix symbol out of range") if s >= alpha_sz
    for prev in syms
      return Error("duplicate simple prefix symbol") if prev == s
    end
    syms = syms.append(s)
    r = rn
    i += 1
  end
  return Ok((HuffTree(single_sym: Some(syms.get(0) or 0), prim: [], sec: []), r)) if nsym == 1
  var lens = repeat_ints(0, alpha_sz)
  s0 = syms.get(0) or 0
  s1 = syms.get(1) or 0
  if nsym == 2
    lens = lens.set(s0, 1) or lens
    lens = lens.set(s1, 1) or lens
  else if nsym == 3
    s2 = syms.get(2) or 0
    lens = lens.set(s0, 1) or lens
    lens = lens.set(s1, 2) or lens
    lens = lens.set(s2, 2) or lens
  else
    s2 = syms.get(2) or 0
    s3 = syms.get(3) or 0
    (ts, r2) = try read_bits(r, 1)
    r = r2
    if ts == 0
      lens = lens.set(s0, 2) or lens
      lens = lens.set(s1, 2) or lens
      lens = lens.set(s2, 2) or lens
      lens = lens.set(s3, 2) or lens
    else
      lens = lens.set(s0, 1) or lens
      lens = lens.set(s1, 2) or lens
      lens = lens.set(s2, 3) or lens
      lens = lens.set(s3, 3) or lens
    end
  end
  tr = try build_huff_tree(lens)
  Ok((tr, r))
end

fn read_prefix_code(r0: BitReader, alpha_sz: Int) : Result((HuffTree, BitReader), Text)
  (hskip, r1) = try read_bits(r0, 2)
  return read_simple_prefix(r1, alpha_sz) if hskip == 1

  var cl_lens = repeat_ints(0, 18)
  var space_cl = 32
  var nz_cl = 0
  var r = r1
  var idx = hskip
  while idx < 18 and space_cl > 0
    r = fill_bits(r, 4)
    p4 = r.buf % 16
    s = cl_vlc_sym.get(p4) or 0
    bl = cl_vlc_len.get(p4) or 2
    r = try drop_bits(r, bl)
    ci = cl_order.get(idx) or 0
    cl_lens = cl_lens.set(ci, s) or cl_lens
    if s > 0
      space_cl -= 32 / pow2(s)
      nz_cl += 1
    end
    idx += 1
  end
  return Error("corrupt brotli code-length prefix") if space_cl != 0 and nz_cl != 1

  cl_huff = try build_huff_tree(cl_lens)
  var lens = repeat_ints(0, alpha_sz)
  var space = 32768
  var prev_nz = 8
  var rep_sym = 0
  var rep_cnt = 0
  var sym = 0
  var nz = 0
  while sym < alpha_sz and space > 0
    (c, rc) = try read_huff(r, cl_huff)
    r = rc
    if c < 16
      rep_cnt = 0
      lens = lens.set(sym, c) or lens
      if c > 0
        prev_nz = c
        space -= 32768 / pow2(c)
        nz += 1
      end
      sym += 1
    else
      extra_bits = c - 14
      (ex, rex) = try read_bits(r, extra_bits)
      r = rex
      val = if c == 16: prev_nz else: 0
      add = if rep_sym == c and rep_cnt > 0
        new_cnt = (rep_cnt - 2) * pow2(extra_bits) + 3 + ex
        delta = new_cnt - rep_cnt
        rep_cnt = new_cnt
        delta
      else
        rep_sym = c
        a0 = 3 + ex
        rep_cnt = a0
        a0
      end
      var j = 0
      while j < add
        return Error("brotli prefix code overflow") if sym >= alpha_sz or space <= 0
        lens = lens.set(sym, val) or lens
        if val > 0
          space -= 32768 / pow2(val)
          nz += 1
        end
        sym += 1
        j += 1
      end
    end
  end
  return Error("incomplete brotli prefix tree") if space != 0 and nz != 1
  tr = try build_huff_tree(lens)
  Ok((tr, r))
end

ins_base = [
  0,
  1,
  2,
  3,
  4,
  5,
  6,
  8,
  10,
  14,
  18,
  26,
  34,
  50,
  66,
  98,
  130,
  194,
  322,
  578,
  1090,
  2114,
  6210,
  22594
]
ins_ex = [0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 12, 14, 24]
cpy_base = [
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  12,
  14,
  18,
  22,
  30,
  38,
  54,
  70,
  102,
  134,
  198,
  326,
  582,
  1094,
  2118
]
cpy_ex = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 24]
blk_base = [
  1,
  5,
  9,
  13,
  17,
  25,
  33,
  41,
  49,
  65,
  81,
  97,
  113,
  145,
  177,
  209,
  241,
  305,
  369,
  497,
  753,
  1265,
  2289,
  4337,
  8433,
  16625
]
blk_ex = [2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 7, 8, 9, 10, 11, 12, 13, 24]
cell_ins = [0, 0, 0, 0, 8, 8, 0, 16, 8, 16, 16]
cell_cpy = [0, 8, 0, 8, 0, 8, 16, 0, 16, 8, 16]
short_idx_map = [3, 2, 1, 0, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2]
short_delta_map = [0, 0, 0, 0, -1, 1, -2, 2, -3, 3, -1, 1, -2, 2, -3, 3]

utf8_lut0 = [
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  4,
  4,
  0,
  0,
  4,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  8,
  12,
  16,
  12,
  12,
  20,
  12,
  16,
  24,
  28,
  12,
  12,
  32,
  12,
  36,
  12,
  44,
  44,
  44,
  44,
  44,
  44,
  44,
  44,
  44,
  44,
  32,
  32,
  24,
  40,
  28,
  12,
  12,
  48,
  52,
  52,
  52,
  48,
  52,
  52,
  52,
  48,
  52,
  52,
  52,
  52,
  52,
  48,
  52,
  52,
  52,
  52,
  52,
  48,
  52,
  52,
  52,
  52,
  52,
  24,
  12,
  28,
  12,
  12,
  12,
  56,
  60,
  60,
  60,
  56,
  60,
  60,
  60,
  56,
  60,
  60,
  60,
  60,
  60,
  56,
  60,
  60,
  60,
  60,
  60,
  56,
  60,
  60,
  60,
  60,
  60,
  24,
  12,
  28,
  12,
  0,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  0,
  1,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3,
  2,
  3
]

utf8_lut1 = [
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  1,
  1,
  1,
  1,
  1,
  1,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  3,
  1,
  1,
  1,
  1,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2,
  2
]

fn signed1(p: Int) : Int
  if p == 0
    0
  else if p <= 15
    1
  else if p <= 63
    2
  else if p <= 127
    3
  else if p <= 191
    4
  else if p <= 239
    5
  else if p <= 254
    6
  else
    7
  end
end

fn lit_context(mode: Int, p1: Int, p2: Int) : Int
  if mode == 0
    p1 % 64
  else if mode == 1
    p1 / 4
  else if mode == 2
    a = utf8_lut0.get(p1) or 0
    b = utf8_lut1.get(p2) or 0
    if p1 < 128
      a + b
    else
      # p1 >= 128 -> a in 0..3 and b in {0, 2}
      if b == 2 and (a / 2) % 2 == 0: a + 2 else: a
    end
  else
    signed1(p1) * 8 + signed1(p2)
  end
end

fn read_wbits(r0: BitReader) : Result((Int, BitReader), Text)
  (b0, r1) = try read_bits(r0, 1)
  return Ok((16, r1)) if b0 == 0
  (n, r2) = try read_bits(r1, 3)
  return Ok((17 + n, r2)) if n > 0
  (m, r3) = try read_bits(r2, 3)
  Ok((if m > 0: 8 + m else: 17, r3))
end

fn read_var_int(r0: BitReader) : Result((Int, BitReader), Text)
  (b, r1) = try read_bits(r0, 1)
  return Ok((1, r1)) if b == 0
  (nb, r2) = try read_bits(r1, 3)
  return Ok((2, r2)) if nb == 0
  (ex, r3) = try read_bits(r2, nb)
  Ok((pow2(nb) + 1 + ex, r3))
end

struct BlockCat
  nbl: Int
  btype: Int
  bprev: Int
  bleft: Int
  htype: Option(HuffTree)
  hlen: Option(HuffTree)
end

fn read_block_len(r0: BitReader, h: HuffTree) : Result((Int, BitReader), Text)
  (code, r1) = try read_huff(r0, h)
  base_v = blk_base.get(code) or 1
  ex_b = blk_ex.get(code) or 0
  (ex, r2) = try read_bits(r1, ex_b)
  Ok((base_v + ex, r2))
end

fn read_block_cat(r0: BitReader) : Result((BlockCat, BitReader), Text)
  (nb, r1) = try read_var_int(r0)
  return Ok((BlockCat(nbl: 1, btype: 0, bprev: 1, bleft: 268435456, htype: None, hlen: None), r1)) if nb <
    2
  (ht, r2) = try read_prefix_code(r1, nb + 2)
  (hl, r3) = try read_prefix_code(r2, 26)
  (bl0, r4) = try read_block_len(r3, hl)
  Ok((BlockCat(nbl: nb, btype: 0, bprev: 1, bleft: bl0, htype: Some(ht), hlen: Some(hl)), r4))
end

fn step_block_cat(bc0: BlockCat, r0: BitReader) : Result((BlockCat, BitReader), Text)
  if bc0.bleft > 0
    return Ok((
      BlockCat(
        nbl: bc0.nbl,
        btype: bc0.btype,
        bprev: bc0.bprev,
        bleft: bc0.bleft - 1,
        htype: bc0.htype,
        hlen: bc0.hlen
      ),
      r0
    ))
  end
  ht = try bc0.htype.or_fail("missing block type tree")
  hl = try bc0.hlen.or_fail("missing block length tree")
  (code, r1) = try read_huff(r0, ht)
  nxt = if code == 0
    bc0.bprev
  else if code == 1
    (bc0.btype + 1) % bc0.nbl
  else
    code - 2
  end
  return Error("invalid block type") if nxt < 0 or nxt >= bc0.nbl
  (bln, r2) = try read_block_len(r1, hl)
  Ok((
    BlockCat(
      nbl: bc0.nbl,
      btype: nxt,
      bprev: bc0.btype,
      bleft: bln - 1,
      htype: Some(ht),
      hlen: Some(hl)
    ),
    r2
  ))
end

fn inv_mtf(v: List(Int)) : List(Int)
  var mtf = []
  var i = 0
  while i < 256
    mtf = mtf.append(i)
    i += 1
  end
  var out = []
  for val in v
    sym = mtf.get(val) or 0
    out = out.append(sym)
    if val > 0
      mtf = [sym].concat(mtf.take(val)).concat(mtf.drop(val + 1))
    end
  end
  out
end

fn read_context_map(r0: BitReader, map_sz: Int) : Result((Int, List(Int), BitReader), Text)
  (ntrees, r1) = try read_var_int(r0)
  return Ok((1, repeat_ints(0, map_sz), r1)) if ntrees == 1
  (use_rle, r2) = try read_bits(r1, 1)
  (max_rle, r3) = if use_rle == 1
    (mr, rn) = try read_bits(r2, 4)
    (mr + 1, rn)
  else
    (0, r2)
  end
  (h, r4) = try read_prefix_code(r3, ntrees + max_rle)
  var r = r4
  var cmap = []
  while cmap.size < map_sz
    (sym, rh) = try read_huff(r, h)
    r = rh
    if sym == 0
      cmap = cmap.append(0)
    else if sym <= max_rle
      (ex, rex) = try read_bits(r, sym)
      r = rex
      run = pow2(sym) + ex
      return Error("brotli context map overflow") if cmap.size + run > map_sz
      cmap = cmap.concat(repeat_ints(0, run))
    else
      cmap = cmap.append(sym - max_rle)
    end
  end
  (mtf_flag, r5) = try read_bits(r, 1)
  fin_map = if mtf_flag == 1: inv_mtf(cmap) else: cmap
  Ok((ntrees, fin_map, r5))
end

fn read_tree_list(r0: BitReader, count: Int, alpha_sz: Int) : Result(
  (List(HuffTree), BitReader),
  Text
)
  var r = r0
  var out = []
  var i = 0
  while i < count
    (h, rn) = try read_prefix_code(r, alpha_sz)
    out = out.append(h)
    r = rn
    i += 1
  end
  Ok((out, r))
end

struct MetaCtx
  lpost: Int
  ndir: Int
  post_mask: Int
  ctx_modes: List(Int)
  l_cmap: List(Int)
  d_cmap: List(Int)
  l_trees: List(HuffTree)
  c_trees: List(HuffTree)
  d_trees: List(HuffTree)
end

struct DecState
  reader: BitReader
  out: List(Byte)
  ring: List(Int)
  ring_idx: Int
  dict_opt: Option(Bytes)
  lit_bc: BlockCat
  cmd_bc: BlockCat
  dist_bc: BlockCat
end

fn decode_cmd_lengths(r0: BitReader, cmd: Int) : Result((Int, Int, BitReader), Text)
  cell = cmd / 64
  sub = cmd % 64
  ic = (cell_ins.get(cell) or 0) + (sub / 8)
  cc = (cell_cpy.get(cell) or 0) + (sub % 8)
  (ix, r1) = try read_bits(r0, ins_ex.get(ic) or 0)
  (cx, r2) = try read_bits(r1, cpy_ex.get(cc) or 0)
  ins_len = (ins_base.get(ic) or 0) + ix
  cpy_len = (cpy_base.get(cc) or 2) + cx
  Ok((ins_len, cpy_len, r2))
end

fn insert_literals(st0: DecState, mc: MetaCtx, ins_len: Int, max_output_bytes: Int) : Result(
  (DecState, Int),
  Text
)
  var st = st0
  var written = 0
  while written < ins_len
    return Error("brotli output exceeds max_output_bytes") if st.out.size >= max_output_bytes
    (next_lbc, r1) = try step_block_cat(st.lit_bc, st.reader)
    n_out = st.out.size
    p1 = if n_out >= 1: (st.out.get(n_out - 1) or zero_byte).to_int else: 0
    p2 = if n_out >= 2: (st.out.get(n_out - 2) or zero_byte).to_int else: 0
    mode = mc.ctx_modes.get(next_lbc.btype) or 0
    ctx = lit_context(mode, p1, p2)
    tid = mc.l_cmap.get(next_lbc.btype * 64 + ctx) or 0
    ltree = try mc.l_trees.get(tid).or_fail("missing literal tree")
    (sym, r2) = try read_huff(r1, ltree)
    st.lit_bc = next_lbc
    st.reader = r2
    st.out = st.out.append(to_byte_fast(sym))
    written += 1
  end
  Ok((st, written))
end

fn decode_distance(st0: DecState, mc: MetaCtx, cmd: Int, cpy_len: Int) : Result(
  (Int, Bool, DecState),
  Text
)
  var st = st0
  if cmd < 128
    d0 = st.ring.get((st.ring_idx + 3) % 4) or 4
    return Ok((d0, true, st))
  end
  (next_dbc, r1) = try step_block_cat(st.dist_bc, st.reader)
  dctx = if cpy_len == 2
    0
  else if cpy_len == 3
    1
  else if cpy_len == 4
    2
  else
    3
  end
  dtree_idx = mc.d_cmap.get(next_dbc.btype * 4 + dctx) or 0
  dtree = try mc.d_trees.get(dtree_idx).or_fail("missing distance tree")
  (dc, r2) = try read_huff(r1, dtree)
  st.dist_bc = next_dbc
  if dc < 16
    im = short_idx_map.get(dc) or 3
    dm = short_delta_map.get(dc) or 0
    dist = (st.ring.get((st.ring_idx + im) % 4) or 0) + dm
    return Error("invalid short distance in brotli stream") if dist <= 0
    st.reader = r2
    return Ok((dist, dc == 0, st))
  end
  if dc < 16 + mc.ndir
    st.reader = r2
    return Ok((dc - 15, false, st))
  end
  d_rel = dc - mc.ndir - 16
  ex_bits = 1 + (d_rel / pow2(mc.lpost + 1))
  hcode = d_rel / pow2(mc.lpost)
  lcode = d_rel % (mc.post_mask + 1)
  offset = (2 + (hcode % 2)) * pow2(ex_bits) - 4
  (ex, r3) = try read_bits(r2, ex_bits)
  dist = (offset + ex) * pow2(mc.lpost) + lcode + mc.ndir + 1
  st.reader = r3
  Ok((dist, false, st))
end

fn apply_backref_or_dict(
  st0: DecState,
  dist: Int,
  d_zero: Bool,
  cpy_len: Int,
  meta_rem: Int,
  max_back: Int,
  max_output_bytes: Int
) : Result((DecState, Int), Text)
  var st = st0
  cur_len = st.out.size
  max_dist = if cur_len < max_back: cur_len else: max_back
  if dist <= max_dist
    if not d_zero
      ridx = st.ring_idx % 4
      st.ring = st.ring.set(ridx, dist) or st.ring
      st.ring_idx += 1
    end
    copy_n = if cpy_len < meta_rem: cpy_len else: meta_rem
    return Error("brotli output exceeds max_output_bytes") if cur_len + copy_n > max_output_bytes
    var out = st.out
    var i = 0
    while i < copy_n
      src_idx = out.size - dist
      out = out.append(out.get(src_idx) or zero_byte)
      i += 1
    end
    st.out = out
    return Ok((st, copy_n))
  end

  # Static dictionary reference
  dict = case st.dict_opt
    Some(d): d
    None:
      d_loaded = try BrotliDict.load_dictionary()
      st.dict_opt = Some(d_loaded)
      d_loaded
  end
  return Error("brotli dictionary word length out of range") if cpy_len < 4 or cpy_len > 24
  sb = BrotliDict.size_bits_by_length(cpy_len)
  val = dist - max_dist - 1
  word_idx = val % pow2(sb)
  tr_id = val / pow2(sb)
  word = try BrotliDict.transform_word(dict, cpy_len, word_idx, tr_id)
  if cur_len + word.size > max_output_bytes
    return Error("brotli output exceeds max_output_bytes")
  end
  st.out = st.out.concat(word.to_list)
  Ok((st, word.size))
end

fn read_meta_ctx(r0: BitReader, l_bc: BlockCat, c_bc: BlockCat, d_bc: BlockCat) : Result(
  (MetaCtx, BitReader),
  Text
)
  (npost, r1) = try read_bits(r0, 2)
  (ndir_raw, r2) = try read_bits(r1, 4)
  ndir = ndir_raw * pow2(npost)
  post_mask = pow2(npost) - 1
  var r = r2
  var modes = []
  var i = 0
  while i < l_bc.nbl
    (m, rm) = try read_bits(r, 2)
    modes = modes.append(m)
    r = rm
    i += 1
  end
  (nl_trees, l_cmap, rl) = try read_context_map(r, l_bc.nbl * 64)
  (nd_trees, d_cmap, rd) = try read_context_map(rl, d_bc.nbl * 4)
  (l_trees, rlt) = try read_tree_list(rd, nl_trees, 256)
  (c_trees, rct) = try read_tree_list(rlt, c_bc.nbl, 704)
  d_alpha = 16 + ndir + 48 * pow2(npost)
  (d_trees, rdt) = try read_tree_list(rct, nd_trees, d_alpha)
  Ok((
    MetaCtx(
      lpost: npost,
      ndir: ndir,
      post_mask: post_mask,
      ctx_modes: modes,
      l_cmap: l_cmap,
      d_cmap: d_cmap,
      l_trees: l_trees,
      c_trees: c_trees,
      d_trees: d_trees
    ),
    rdt
  ))
end

fn decode_meta_loop(st0: DecState, mc: MetaCtx, mlen: Int, max_back: Int, max_output_bytes: Int) : Result(
  DecState,
  Text
)
  var st = st0
  var rem = mlen
  while rem > 0
    (next_cbc, r1) = try step_block_cat(st.cmd_bc, st.reader)
    ctree = try mc.c_trees.get(next_cbc.btype).or_fail("missing command tree")
    (cmd, r2) = try read_huff(r1, ctree)
    (ins_len, cpy_len, r3) = try decode_cmd_lengths(r2, cmd)
    st.cmd_bc = next_cbc
    st.reader = r3
    (st1, lit_n) = try insert_literals(st, mc, ins_len, max_output_bytes)
    st = st1
    rem -= lit_n
    break if rem <= 0
    (dist, d_zero, st2) = try decode_distance(st, mc, cmd, cpy_len)
    (st3, cpy_n) = try apply_backref_or_dict(
      st2,
      dist,
      d_zero,
      cpy_len,
      rem,
      max_back,
      max_output_bytes
    )
    st = st3
    rem -= cpy_n
  end
  Ok(st)
end

## Decompresses an RFC 7932 Brotli byte stream while enforcing `max_output_bytes`.
fn decompress_brotli(raw: Bytes, max_output_bytes: Int) : Result(Bytes, Text)
  return Error("empty brotli stream") if raw.empty?
  (wbits, r0) = try read_wbits(make_reader(raw))
  max_back = pow2(wbits) - 16
  var r = r0
  var out_list = []
  var ring = [16, 15, 11, 4]
  var ring_idx = 0
  var dict_opt = None
  while true
    (is_last, r1) = try read_bits(r, 1)
    r = r1
    if is_last == 1
      (is_empty, r2) = try read_bits(r, 1)
      return Ok(Bytes.from_list(out_list)) if is_empty == 1
      r = r2
    end
    (mn, r3) = try read_bits(r, 2)
    r = r3
    if mn == 3
      (resv, r4) = try read_bits(r, 1)
      return Error("invalid brotli metadata block") if resv != 0
      (nskip, r5) = try read_bits(r4, 2)
      if nskip > 0
        (skip_raw, r6) = try read_bits(r5, 8 * nskip)
        (_, r7) = try read_aligned_bytes(r6, skip_raw + 1)
        r = r7
      else
        r = r5
      end
      break if is_last == 1
      continue
    end
    (mlen_m1, rm) = try read_bits(r, (mn + 4) * 4)
    mlen = mlen_m1 + 1
    r = rm
    if is_last == 0
      (uncomp, ru) = try read_bits(r, 1)
      r = ru
      if uncomp == 1
        if out_list.size + mlen > max_output_bytes
          return Error("brotli output exceeds max_output_bytes")
        end
        (chunk, ra) = try read_aligned_bytes(r, mlen)
        out_list = out_list.concat(chunk.to_list)
        r = ra
        continue
      end
    end
    (l_bc, rl) = try read_block_cat(r)
    (c_bc, rc) = try read_block_cat(rl)
    (d_bc, rd) = try read_block_cat(rc)
    (mc, rctx) = try read_meta_ctx(rd, l_bc, c_bc, d_bc)
    st_fin = try decode_meta_loop(
      DecState(
        reader: rctx,
        out: out_list,
        ring: ring,
        ring_idx: ring_idx,
        dict_opt: dict_opt,
        lit_bc: l_bc,
        cmd_bc: c_bc,
        dist_bc: d_bc
      ),
      mc,
      mlen,
      max_back,
      max_output_bytes
    )
    r = st_fin.reader
    out_list = st_fin.out
    ring = st_fin.ring
    ring_idx = st_fin.ring_idx
    dict_opt = st_fin.dict_opt
    break if is_last == 1
  end
  Ok(Bytes.from_list(out_list))
end

test "RFC 7932 Brotli decompression handles empty, HTML q1/q5/q11, live example.com, and bomb guard"
  # Empty brotli stream (0x3b)
  empty_br = Bytes.from_hex("3b") or stop "empty_br"
  assert decompress_brotli(empty_br, 1024) == Ok(Bytes.empty)

  expected_html = "<!doctype html><html><body><h1>Test</h1>#{"<p class='x'>the application of documentation in quick brown fox</p>"
    .repeat(5)}</body></html>"
    .bytes
  q1 = Bytes.from_hex(
    "8bc4000080aaaaaaeaff74153bd951c1eee27239f9e1a29b810ab8aa8898a918b82938e4b6c0e91820861906e0c1c198b165a8b815cdbeac42f3d1094d9b49cb226c077deb740ced2034c83dcef9d9df9dbc5588669d737456013da1687e46158fce2ac002d7c3f907e9d6bfc0a92f06fb5c490e49cb220ccd47a701"
  ) or
    stop "q1"
  q5 = Bytes.from_hex(
    "1b89010044dd96eadae343114b3224f547cb077a50373870283bb071c0417eb5dd661fea86e3b733281fe32553a0a27ef016f44934bb3966851958e44bcd65000a32e8981c4bc4a4ef402307f4c31770fe07e95f5947eab5a9f1"
  ) or
    stop "q5"
  q11 = Bytes.from_hex(
    "1b8901001c05ee9e9766b3f86c4e8d358f8f199e7e417b83532731a0833b307f1a50463dc20834e7e1993f1263a3a36da480d56a5b9c62cdc6cfc065669aac25300859eb316bd8274f04"
  ) or
    stop "q11"
  assert decompress_brotli(q1, 65536) == Ok(expected_html)
  assert decompress_brotli(q5, 65536) == Ok(expected_html)
  assert decompress_brotli(q11, 65536) == Ok(expected_html)

  # Live example.com response (Content-Encoding: br, 334 -> 577 bytes)
  ex_br = Bytes.from_hex(
    "13400200c4f7a7da9e655272ada75460da79e6c7e882848b7cf5ff6efa81f26c8bf4c2a2b5e9771486c70105148e895060a57a3e072286ceb7569b1a9ecb26e5f3aa8e87064938d909cc1bff6746989fecfcb20faeb05e6840f1dc5455bbf5a568f1f83cc5d528f0b8a90446f9d45b3e08f0ccf83eff3236b1c07f2c8233b68250542220a1da8a5cd9a41bedb7206493f24fecfe8797b1c9101c0bb7d928c5e172aaeec523e8e5a9fb2b00cf57cbe5f2811b61e15cd58e1fdbeee7ede3754b0cf5fd978951699f24fe043a705c6e213a10a1639cac9eca815e596ebe322d21b4849c31cb34e8ee450eae0be61bb5b43b483e22ef0e348d20564ab599046ad1b82a65b449281c5120b1b674fdd66bee86b41a45d29d3b76a2f85539d180f2cbda5255625bace6bba1abad27c6ca63661234c1ab977d73942aa86b1067dec6d7cf31b8b76e5128b04eb8b76c52c20c"
  ) or
    stop "ex_br"
  assert decompress_brotli(ex_br, 65536) is Ok(ex_raw)
  ex_txt = ex_raw.decode_utf8 or ""
  assert ex_txt.contains?("<title>Example Domain</title>")
  assert ex_txt.contains?("This domain is for use in documentation examples")
  assert ex_txt.trim_end.ends_with?("</html>")

  # Bomb guard
  assert decompress_brotli(q11, 20) is Error(_)
end
