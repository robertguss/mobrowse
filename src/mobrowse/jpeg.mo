## Pure-Mo baseline (`SOF0`/`SOF1`) and progressive (`SOF2`) DCT JPEG decoder with subsampling, DRI restart markers, and downscaling.
module Mobrowse.Jpeg
expose JpegHeader(..), is_jpeg_bytes?, parse_jpeg_header, decode_jpeg, decode_data_uri_jpeg
use Mobrowse.Png

## Parsed JPEG `SOF` frame header metadata.
struct JpegHeader
  width: Int
  height: Int
  components: Int
  precision: Int
  progressive?: Bool
end

struct CompSpec
  id: Int
  h_samp: Int
  v_samp: Int
  q_idx: Int
end

struct HuffTable
  lut_sym: List(Int)
  lut_bits: List(Int)
  maxcode: List(Int)
  valoffset: List(Int)
  values: List(Int)
end

struct ScanComp
  comp_idx: Int
  dc_tbl: Int
  ac_tbl: Int
end

struct BlockResult
  is_dc_only?: Bool
  dc_val: Int
  samples_cols: List(List(Int))
end

zero_row_8 = [0, 0, 0, 0, 0, 0, 0, 0]

zero_byte = 0.to_byte or stop "jpeg zero_byte"

opaque_byte = 255.to_byte or stop "jpeg opaque_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "jpeg byte_table"
)
  .to_list

pow2_table = [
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
  4294967296,
  8589934592,
  17179869184,
  34359738368,
  68719476736,
  137438953472,
  274877906944,
  549755813888,
  1099511627776,
  2199023255552,
  4398046511104,
  8796093022208,
  17592186044416,
  35184372088832,
  70368744177664,
  140737488355328,
  281474976710656,
  562949953421312,
  1125899906842624,
  2251799813685248,
  4503599627370496,
  9007199254740992,
  18014398509481984,
  36028797018963968,
  72057594037927936
]

dc_fallback_blk = BlockResult(is_dc_only?: true, dc_val: 128, samples_cols: [])

zigzag_map = [
  0,
  1,
  8,
  16,
  9,
  2,
  3,
  10,
  17,
  24,
  32,
  25,
  18,
  11,
  4,
  5,
  12,
  19,
  26,
  33,
  40,
  48,
  41,
  34,
  27,
  20,
  13,
  6,
  7,
  14,
  21,
  28,
  35,
  42,
  49,
  56,
  57,
  50,
  43,
  36,
  29,
  22,
  15,
  23,
  30,
  37,
  44,
  51,
  58,
  59,
  52,
  45,
  38,
  31,
  39,
  46,
  53,
  60,
  61,
  54,
  47,
  55,
  62,
  63
]

zeros_64 = [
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
  0
]

fn make_zero_ints(n: Int) : List(Int)
  var out = []
  var i = 0
  while i < n
    out = out.append(0)
    i += 1
  end
  out
end

fn make_filled_ints(n: Int, v: Int) : List(Int)
  var out = []
  var i = 0
  while i < n
    out = out.append(v)
    i += 1
  end
  out
end

lut_neg1 = make_filled_ints(256, -1)

lut_zeros = make_zero_ints(256)

empty_huff = HuffTable(
  lut_sym: lut_neg1,
  lut_bits: lut_zeros,
  maxcode: make_filled_ints(17, -1),
  valoffset: make_zero_ints(17),
  values: []
)

fn to_byte_fast(v: Int) : Byte
  byte_table.get(v.floor_mod(256)) or zero_byte
end

fn clamp_u8(v: Int) : Int
  if v < 0: 0 else if v > 255: 255 else: v
end

fn u8_at(bs: Bytes, at: Int) : Result(Int, Text)
  b = try bs.get(at).or_fail("unexpected end of JPEG stream")
  Ok(b.to_int)
end

fn u16_be(bs: Bytes, at: Int) : Result(Int, Text)
  b0 = try bs.get(at).or_fail("unexpected end of JPEG stream")
  b1 = try bs.get(at + 1).or_fail("unexpected end of JPEG stream")
  Ok(b0.to_int * 256 + b1.to_int)
end

## Returns `true` when `raw` begins with a valid JPEG SOI + marker prefix (`FF D8 FF`).
fn is_jpeg_bytes?(raw: Bytes) : Bool
  return false if raw.size < 4
  (raw.get(0) or zero_byte).to_int == 0xFF and
    (raw.get(1) or zero_byte).to_int == 0xD8 and
    (raw.get(2) or zero_byte).to_int == 0xFF
end

fn sof_marker_kind(m: Int) : Int
  # 1 = baseline/ext sequential, 2 = progressive, 3 = other unsupported SOF, 0 = not SOF
  if m == 0xC0 or m == 0xC1
    1
  else if m == 0xC2
    2
  else if (m >= 0xC3 and m <= 0xC7) or (m >= 0xC9 and m <= 0xCB) or (m >= 0xCD and m <= 0xCF)
    3
  else
    0
  end
end

## Parses the first `SOF` header frame from a JPEG byte stream without decompressing entropy data.
fn parse_jpeg_header(raw: Bytes) : Result(JpegHeader, Text)
  return Error("not a JPEG stream (missing SOI)") if raw.size < 4 or
    (raw.get(0) or zero_byte).to_int != 0xFF or
    (raw.get(1) or zero_byte).to_int != 0xD8
  n = raw.size
  var pos = 2
  while pos < n
    while pos < n and (raw.get(pos) or zero_byte).to_int != 0xFF
      pos += 1
    end
    while pos < n and (raw.get(pos) or zero_byte).to_int == 0xFF
      pos += 1
    end
    break if pos >= n
    marker = (raw.get(pos) or zero_byte).to_int
    pos += 1
    continue if marker == 0x00 or
      marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7) or
      marker == 0xD8
    break if marker == 0xD9 or marker == 0xDA
    seg_len = try u16_be(raw, pos)
    return Error("invalid JPEG segment length") if seg_len < 2 or pos + seg_len > n
    kind = sof_marker_kind(marker)
    if kind != 0
      return Error("truncated JPEG SOF segment") if seg_len < 8
      prec = (raw.get(pos + 2) or zero_byte).to_int
      h = try u16_be(raw, pos + 3)
      w = try u16_be(raw, pos + 5)
      comps = (raw.get(pos + 7) or zero_byte).to_int
      return Error("invalid JPEG dimensions") if w <= 0 or h <= 0 or comps <= 0
      return Ok(
        JpegHeader(width: w, height: h, components: comps, precision: prec, progressive?: kind == 2)
      )
    end
    pos += seg_len
  end
  Error("JPEG SOF marker not found")
end

fn build_huff_table(counts: List(Int), values: List(Int)) : Result(HuffTable, Text)
  var lut_sym = lut_neg1
  var lut_bits = lut_zeros
  var maxcode = make_filled_ints(17, -1)
  var valoffset = make_zero_ints(17)
  var code = 0
  var k = 0
  var bits = 1
  while bits <= 16
    cnt = counts.get(bits - 1) or 0
    return Error("corrupt JPEG DHT counts") if k + cnt > values.size
    if cnt > 0
      valoffset = valoffset.set(bits, k - code) or stop "huff valoffset"
      if bits <= 8
        shift_p = pow2_table.get(8 - bits) or 1
        var j = 0
        while j < cnt
          sym = values.get(k + j) or 0
          c_j = code + j
          base_idx = c_j * shift_p
          var s = 0
          while s < shift_p
            idx = base_idx + s
            if idx >= 0 and idx < 256
              lut_sym = lut_sym.set(idx, sym) or stop "huff lut_sym"
              lut_bits = lut_bits.set(idx, bits) or stop "huff lut_bits"
            end
            s += 1
          end
          j += 1
        end
      end
      maxcode = maxcode.set(bits, code + cnt - 1) or stop "huff maxcode"
      k += cnt
      code += cnt
    end
    code = code * 2
    bits += 1
  end
  Ok(
    HuffTable(
      lut_sym: lut_sym,
      lut_bits: lut_bits,
      maxcode: maxcode,
      valoffset: valoffset,
      values: values
    )
  )
end

fn parse_dqt_segment(raw: Bytes, start: Int, seg_end: Int, qt: List(List(Int))) : Result(
  List(List(Int)),
  Text
)
  var cur_qt = qt
  var p = start
  while p < seg_end
    info = try u8_at(raw, p)
    p += 1
    pq = info.floor_div(16)
    tq = info.floor_mod(16)
    return Error("invalid JPEG DQT index #{tq}") if tq < 0 or tq > 3
    if pq == 0
      return Error("truncated JPEG 8-bit DQT") if p + 64 > seg_end
      var qvals = []
      var i = 0
      while i < 64
        qvals = qvals.append((raw.get(p + i) or zero_byte).to_int)
        i += 1
      end
      cur_qt = cur_qt.set(tq, qvals) or stop "dqt set"
      p += 64
    else if pq == 1
      return Error("truncated JPEG 16-bit DQT") if p + 128 > seg_end
      var qvals = []
      var i = 0
      while i < 64
        qv = try u16_be(raw, p + i * 2)
        qvals = qvals.append(qv)
        i += 1
      end
      cur_qt = cur_qt.set(tq, qvals) or stop "dqt16 set"
      p += 128
    else
      return Error("unsupported JPEG DQT precision #{pq}")
    end
  end
  Ok(cur_qt)
end

fn parse_dht_segment(
  raw: Bytes,
  start: Int,
  seg_end: Int,
  dc_tbls: List(HuffTable),
  ac_tbls: List(HuffTable)
) : Result((List(HuffTable), List(HuffTable)), Text)
  var dc = dc_tbls
  var ac = ac_tbls
  var p = start
  while p < seg_end
    info = try u8_at(raw, p)
    p += 1
    tc = info.floor_div(16)
    th = info.floor_mod(16)
    return Error("invalid JPEG DHT class/id") if (tc != 0 and tc != 1) or th < 0 or th > 3
    return Error("truncated JPEG DHT counts") if p + 16 > seg_end
    var counts = []
    var total = 0
    var i = 0
    while i < 16
      c = (raw.get(p + i) or zero_byte).to_int
      counts = counts.append(c)
      total += c
      i += 1
    end
    p += 16
    return Error("truncated JPEG DHT values") if total > 256 or p + total > seg_end
    var vals = []
    i = 0
    while i < total
      vals = vals.append((raw.get(p + i) or zero_byte).to_int)
      i += 1
    end
    p += total
    ht = try build_huff_table(counts, vals)
    if tc == 0
      dc = dc.set(th, ht) or stop "dc set"
    else
      ac = ac.set(th, ht) or stop "ac set"
    end
  end
  Ok((dc, ac))
end

# Refills `bit_buf` to contain at least 48 bits (max 55 bits, well within signed 64-bit Int). Stops before
# consuming any marker (other than `FF 00`) and pads trailing bits with `1`s (`0xFF`) once a marker or EOF
# is hit so MCU restart markers remain aligned cleanly in `raw` right at `cur_pos`.
fn fill_bits(raw: Bytes, n: Int, pos: Int, bit_buf: Int, bit_cnt: Int) : (Int, Int, Int)
  var p = pos
  var bbuf = bit_buf
  var bcnt = bit_cnt
  while bcnt < 48
    if p >= n
      bbuf = bbuf * 256 + 255
      bcnt += 8
    else
      b = (raw.get(p) or zero_byte).to_int
      if b == 255
        if p + 1 < n
          nb = (raw.get(p + 1) or zero_byte).to_int
          if nb == 0
            p += 2
            bbuf = bbuf * 256 + 255
            bcnt += 8
          else
            bbuf = bbuf * 256 + 255
            bcnt += 8
          end
        else
          p += 1
          bbuf = bbuf * 256 + 255
          bcnt += 8
        end
      else
        p += 1
        bbuf = bbuf * 256 + b
        bcnt += 8
      end
    end
  end
  (p, bbuf, bcnt)
end

fn decode_huff_slow(raw: Bytes, n: Int, p0: Int, b0: Int, c0: Int, ht: HuffTable) : Result(
  (Int, Int, Int, Int),
  Text
)
  var cur_p = p0
  var cur_b = b0
  var cur_c = c0
  var code = 0
  var len = 1
  while len <= 16
    if cur_c < 1
      (np, nb, nc) = fill_bits(raw, n, cur_p, cur_b, cur_c)
      cur_p = np
      cur_b = nb
      cur_c = nc
    end
    sp = pow2_table.get(cur_c - 1) or 1
    bit = cur_b.floor_div(sp).floor_mod(2)
    cur_c -= 1
    cur_b = cur_b.floor_mod(sp)
    code = code * 2 + bit
    mc = ht.maxcode.get(len) or -1
    if mc >= 0 and code <= mc
      vidx = (ht.valoffset.get(len) or 0) + code
      sym = try ht.values.get(vidx).or_fail("corrupt JPEG Huffman value index")
      return Ok((sym, cur_p, cur_b, cur_c))
    end
    len += 1
  end
  Error("corrupt JPEG Huffman code (>16 bits)")
end

fn decode_huff_sym(raw: Bytes, n: Int, pos: Int, bit_buf: Int, bit_cnt: Int, ht: HuffTable) : Result(
  (Int, Int, Int, Int),
  Text
)
  (p0, b0, c0) = if bit_cnt < 16: fill_bits(raw, n, pos, bit_buf, bit_cnt) else: (
    pos,
    bit_buf,
    bit_cnt
  )
  shift8 = pow2_table.get(c0 - 8) or 1
  idx8 = b0.floor_div(shift8).floor_mod(256)
  fast_bits = ht.lut_bits.get(idx8) or 0
  if fast_bits > 0
    sym = ht.lut_sym.get(idx8) or 0
    rem_c = c0 - fast_bits
    mask_rem = pow2_table.get(rem_c) or 1
    return Ok((sym, p0, b0.floor_mod(mask_rem), rem_c))
  end
  decode_huff_slow(raw, n, p0, b0, c0, ht)
end

fn read_unsigned_bits(raw: Bytes, n: Int, pos: Int, bit_buf: Int, bit_cnt: Int, nbits: Int) : (
  Int,
  Int,
  Int,
  Int
)
  return (0, pos, bit_buf, bit_cnt) if nbits <= 0
  (p0, b0, c0) = if bit_cnt < nbits: fill_bits(raw, n, pos, bit_buf, bit_cnt) else: (
    pos,
    bit_buf,
    bit_cnt
  )
  rem_c = c0 - nbits
  sp = pow2_table.get(rem_c) or 1
  v = b0.floor_div(sp)
  next_b = b0.floor_mod(sp)
  (v, p0, next_b, rem_c)
end

fn advance_to_next_marker(raw: Bytes, n: Int, pos: Int) : Int
  var p = pos
  while p < n
    b = (raw.get(p) or zero_byte).to_int
    if b == 0xFF
      if p + 1 < n
        nb = (raw.get(p + 1) or zero_byte).to_int
        if nb == 0x00
          p += 2
          continue
        else if nb == 0xFF
          p += 1
          continue
        else if nb >= 0xD0 and nb <= 0xD7
          p += 2
          continue
        end
      end
      return p
    end
    p += 1
  end
  p
end

fn read_signed_bits(raw: Bytes, n: Int, pos: Int, bit_buf: Int, bit_cnt: Int, nbits: Int) : (
  Int,
  Int,
  Int,
  Int
)
  return (0, pos, bit_buf, bit_cnt) if nbits <= 0
  (p0, b0, c0) = if bit_cnt < nbits: fill_bits(raw, n, pos, bit_buf, bit_cnt) else: (
    pos,
    bit_buf,
    bit_cnt
  )
  rem_c = c0 - nbits
  sp = pow2_table.get(rem_c) or 1
  v = b0.floor_div(sp)
  next_b = b0.floor_mod(sp)
  half = pow2_table.get(nbits - 1) or 1
  signed_v = if v < half: v + 1 - (half * 2) else: v
  (signed_v, p0, next_b, rem_c)
end

fn idct_8x8(coeffs: List(Int)) : List(List(Int))
  var rows = []
  var r = 0
  while r < 8
    i = r * 8
    in0 = coeffs.get(i) or 0
    in1 = coeffs.get(i + 1) or 0
    in2 = coeffs.get(i + 2) or 0
    in3 = coeffs.get(i + 3) or 0
    in4 = coeffs.get(i + 4) or 0
    in5 = coeffs.get(i + 5) or 0
    in6 = coeffs.get(i + 6) or 0
    in7 = coeffs.get(i + 7) or 0
    if in1 == 0 and in2 == 0 and in3 == 0 and in4 == 0 and in5 == 0 and in6 == 0 and in7 == 0
      if in0 == 0
        rows = rows.append(zero_row_8)
      else
        dc_s = in0 * 4
        rows = rows.append([dc_s, dc_s, dc_s, dc_s, dc_s, dc_s, dc_s, dc_s])
      end
      r += 1
      continue
    end
    z1 = (in2 + in6) * 4433
    tmp2 = z1 + in6 * -15137
    tmp3 = z1 + in2 * 6270
    tmp0 = (in0 + in4) * 8192
    tmp1 = (in0 - in4) * 8192
    tmp10 = tmp0 + tmp3
    tmp13 = tmp0 - tmp3
    tmp11 = tmp1 + tmp2
    tmp12 = tmp1 - tmp2
    t0 = in7
    t1 = in5
    t2 = in3
    t3 = in1
    oz1 = t0 + t3
    oz2 = t1 + t2
    oz3 = t0 + t2
    oz4 = t1 + t3
    oz5 = (oz3 + oz4) * 9633
    o0 = t0 * 2446 + oz1 * -7373 + oz3 * -16069 + oz5
    o1 = t1 * 16819 + oz2 * -20995 + oz4 * -3196 + oz5
    o2 = t2 * 25172 + oz2 * -20995 + oz3 * -16069 + oz5
    o3 = t3 * 12299 + oz1 * -7373 + oz4 * -3196 + oz5
    rows = rows.append([
      (tmp10 + o3 + 1024).floor_div(2048),
      (tmp11 + o2 + 1024).floor_div(2048),
      (tmp12 + o1 + 1024).floor_div(2048),
      (tmp13 + o0 + 1024).floor_div(2048),
      (tmp13 - o0 + 1024).floor_div(2048),
      (tmp12 - o1 + 1024).floor_div(2048),
      (tmp11 - o2 + 1024).floor_div(2048),
      (tmp10 - o3 + 1024).floor_div(2048)
    ])
    r += 1
  end

  r0 = rows.get(0) or zero_row_8
  r1 = rows.get(1) or zero_row_8
  r2 = rows.get(2) or zero_row_8
  r3 = rows.get(3) or zero_row_8
  r4 = rows.get(4) or zero_row_8
  r5 = rows.get(5) or zero_row_8
  r6 = rows.get(6) or zero_row_8
  r7 = rows.get(7) or zero_row_8

  var cols = []
  var c = 0
  while c < 8
    w0 = r0.get(c) or 0
    w1 = r1.get(c) or 0
    w2 = r2.get(c) or 0
    w3 = r3.get(c) or 0
    w4 = r4.get(c) or 0
    w5 = r5.get(c) or 0
    w6 = r6.get(c) or 0
    w7 = r7.get(c) or 0
    if w1 == 0 and w2 == 0 and w3 == 0 and w4 == 0 and w5 == 0 and w6 == 0 and w7 == 0
      dcval = clamp_u8((w0 + 16).floor_div(32) + 128)
      cols = cols.append([dcval, dcval, dcval, dcval, dcval, dcval, dcval, dcval])
      c += 1
      continue
    end
    z1 = (w2 + w6) * 4433
    tmp2 = z1 + w6 * -15137
    tmp3 = z1 + w2 * 6270
    tmp0 = (w0 + w4) * 8192
    tmp1 = (w0 - w4) * 8192
    tmp10 = tmp0 + tmp3
    tmp13 = tmp0 - tmp3
    tmp11 = tmp1 + tmp2
    tmp12 = tmp1 - tmp2
    t0 = w7
    t1 = w5
    t2 = w3
    t3 = w1
    oz1 = t0 + t3
    oz2 = t1 + t2
    oz3 = t0 + t2
    oz4 = t1 + t3
    oz5 = (oz3 + oz4) * 9633
    o0 = t0 * 2446 + oz1 * -7373 + oz3 * -16069 + oz5
    o1 = t1 * 16819 + oz2 * -20995 + oz4 * -3196 + oz5
    o2 = t2 * 25172 + oz2 * -20995 + oz3 * -16069 + oz5
    o3 = t3 * 12299 + oz1 * -7373 + oz4 * -3196 + oz5
    cols = cols.append([
      clamp_u8((tmp10 + o3 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp11 + o2 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp12 + o1 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp13 + o0 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp13 - o0 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp12 - o1 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp11 - o2 + 131072).floor_div(262144) + 128),
      clamp_u8((tmp10 - o3 + 131072).floor_div(262144) + 128)
    ])
    c += 1
  end
  cols
end

fn decode_block(
  raw: Bytes,
  n: Int,
  pos: Int,
  bit_buf: Int,
  bit_cnt: Int,
  prev_dc: Int,
  q: List(Int),
  dc_ht: HuffTable,
  ac_ht: HuffTable,
  skip_idct?: Bool,
  scale_2x2?: Bool
) : Result((BlockResult, Int, Int, Int, Int), Text)
  (dc_sz, p1, b1, c1) = try decode_huff_sym(raw, n, pos, bit_buf, bit_cnt, dc_ht)
  return Error("invalid JPEG DC symbol size #{dc_sz}") if dc_sz > 15
  (dc_diff, p2, b2, c2) = read_signed_bits(raw, n, p1, b1, c1, dc_sz)
  dc = prev_dc + dc_diff
  dc_scaled = dc * (q.get(0) or 1)

  var cur_p = p2
  var cur_b = b2
  var cur_c = c2
  var coeffs = zeros_64
  var any_ac? = false
  var c01 = 0
  var c10 = 0
  var c11 = 0
  ac_lut_bits = ac_ht.lut_bits
  ac_lut_sym = ac_ht.lut_sym
  var k = 1
  while k < 64
    if cur_c < 16
      (np0, nb0, nc0) = fill_bits(raw, n, cur_p, cur_b, cur_c)
      cur_p = np0
      cur_b = nb0
      cur_c = nc0
    end
    shift8 = pow2_table.get(cur_c - 8) or 1
    idx8 = cur_b.floor_div(shift8).floor_mod(256)
    fb = ac_lut_bits.get(idx8) or 0
    var rs = 0
    if fb > 0
      rs = ac_lut_sym.get(idx8) or 0
      cur_c -= fb
      mask_r = pow2_table.get(cur_c) or 1
      cur_b = cur_b.floor_mod(mask_r)
    else
      (rs_s, np_s, nb_s, nc_s) = try decode_huff_slow(raw, n, cur_p, cur_b, cur_c, ac_ht)
      rs = rs_s
      cur_p = np_s
      cur_b = nb_s
      cur_c = nc_s
    end
    break if rs == 0
    if rs == 0xF0
      k += 16
      continue
    end
    run = rs.floor_div(16)
    sz = rs.floor_mod(16)
    k += run
    break if k >= 64
    if sz > 0
      if cur_c < sz
        (np2, nb2, nc2) = fill_bits(raw, n, cur_p, cur_b, cur_c)
        cur_p = np2
        cur_b = nb2
        cur_c = nc2
      end
      cur_c -= sz
      sp = pow2_table.get(cur_c) or 1
      if skip_idct? or (scale_2x2? and k > 4)
        cur_b = cur_b.floor_mod(sp)
      else
        raw_v = cur_b.floor_div(sp)
        cur_b = cur_b.floor_mod(sp)
        half = pow2_table.get(sz - 1) or 1
        ac_v = if raw_v < half: raw_v + 1 - half * 2 else: raw_v
        if ac_v != 0
          if scale_2x2?
            qv = q.get(k) or 1
            if k == 1
              c01 = ac_v * qv
              any_ac? = true
            else if k == 2
              c10 = ac_v * qv
              any_ac? = true
            else if k == 4
              c11 = ac_v * qv
              any_ac? = true
            end
          else
            if not any_ac?
              coeffs = coeffs.set(0, dc_scaled) or stop "blk dc"
              any_ac? = true
            end
            zz = zigzag_map.get(k) or k
            qv = q.get(k) or 1
            coeffs = coeffs.set(zz, ac_v * qv) or stop "blk ac"
          end
        end
      end
    end
    k += 1
  end

  if skip_idct?
    return Ok((
      BlockResult(is_dc_only?: true, dc_val: 128, samples_cols: []),
      dc,
      cur_p,
      cur_b,
      cur_c
    ))
  end

  if not any_ac?
    flat = clamp_u8((dc_scaled + 4).floor_div(8) + 128)
    return Ok((
      BlockResult(is_dc_only?: true, dc_val: flat, samples_cols: []),
      dc,
      cur_p,
      cur_b,
      cur_c
    ))
  end

  if scale_2x2?
    dc_term = dc_scaled * 128
    h_term = c01 * 116
    v_term = c10 * 116
    d_term = c11 * 105
    tl = clamp_u8((dc_term + h_term + v_term + d_term + 512).floor_div(1024) + 128)
    tr = clamp_u8((dc_term - h_term + v_term - d_term + 512).floor_div(1024) + 128)
    bl = clamp_u8((dc_term + h_term - v_term - d_term + 512).floor_div(1024) + 128)
    br = clamp_u8((dc_term - h_term - v_term + d_term + 512).floor_div(1024) + 128)
    col_l = [tl, tl, tl, tl, bl, bl, bl, bl]
    col_r = [tr, tr, tr, tr, br, br, br, br]
    return Ok((
      BlockResult(
        is_dc_only?: false,
        dc_val: 0,
        samples_cols: [col_l, col_l, col_l, col_l, col_r, col_r, col_r, col_r]
      ),
      dc,
      cur_p,
      cur_b,
      cur_c
    ))
  end

  samples_cols = idct_8x8(coeffs)
  Ok((
    BlockResult(is_dc_only?: false, dc_val: 0, samples_cols: samples_cols),
    dc,
    cur_p,
    cur_b,
    cur_c
  ))
end

fn consume_restart_marker(raw: Bytes, n: Int, pos: Int) : Int
  var p = pos
  while p < n and (raw.get(p) or zero_byte).to_int != 0xFF
    p += 1
  end
  while p < n and (raw.get(p) or zero_byte).to_int == 0xFF
    p += 1
  end
  if p < n
    m = (raw.get(p) or zero_byte).to_int
    if m >= 0xD0 and m <= 0xD7
      return p + 1
    end
  end
  pos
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

fn coeffs_to_block_result(blk_zz: List(Int), q: List(Int), scale_2x2?: Bool) : BlockResult
  dc_scaled = (blk_zz.get(0) or 0) * (q.get(0) or 1)
  if scale_2x2?
    c01 = (blk_zz.get(1) or 0) * (q.get(1) or 1)
    c10 = (blk_zz.get(2) or 0) * (q.get(2) or 1)
    c11 = (blk_zz.get(4) or 0) * (q.get(4) or 1)
    if c01 == 0 and c10 == 0 and c11 == 0
      flat = clamp_u8((dc_scaled + 4).floor_div(8) + 128)
      return BlockResult(is_dc_only?: true, dc_val: flat, samples_cols: [])
    end
    dc_term = dc_scaled * 128
    h_term = c01 * 116
    v_term = c10 * 116
    d_term = c11 * 105
    tl = clamp_u8((dc_term + h_term + v_term + d_term + 512).floor_div(1024) + 128)
    tr = clamp_u8((dc_term - h_term + v_term - d_term + 512).floor_div(1024) + 128)
    bl = clamp_u8((dc_term + h_term - v_term - d_term + 512).floor_div(1024) + 128)
    br = clamp_u8((dc_term - h_term - v_term + d_term + 512).floor_div(1024) + 128)
    col_l = [tl, tl, tl, tl, bl, bl, bl, bl]
    col_r = [tr, tr, tr, tr, br, br, br, br]
    return BlockResult(
      is_dc_only?: false,
      dc_val: 0,
      samples_cols: [col_l, col_l, col_l, col_l, col_r, col_r, col_r, col_r]
    )
  end

  var coeffs = zeros_64
  var any_ac? = false
  var k = 1
  while k < 64
    v = blk_zz.get(k) or 0
    if v != 0
      if not any_ac?
        coeffs = coeffs.set(0, dc_scaled) or stop "prog blk dc"
        any_ac? = true
      end
      zz = zigzag_map.get(k) or k
      qv = q.get(k) or 1
      coeffs = coeffs.set(zz, v * qv) or stop "prog blk ac"
    end
    k += 1
  end
  if not any_ac?
    flat = clamp_u8((dc_scaled + 4).floor_div(8) + 128)
    return BlockResult(is_dc_only?: true, dc_val: flat, samples_cols: [])
  end
  BlockResult(is_dc_only?: false, dc_val: 0, samples_cols: idct_8x8(coeffs))
end

fn refine_nz(val: Int, bit: Int, p1: Int, m1: Int) : Int
  if bit == 0
    val
  else if val > 0
    val + p1
  else
    val + m1
  end
end

fn prog_decode_dc_scan(
  raw: Bytes,
  n: Int,
  start_pos: Int,
  comps: List(CompSpec),
  scan_comps: List(ScanComp),
  dc_tbls: List(HuffTable),
  restart_interval: Int,
  width: Int,
  height: Int,
  max_h: Int,
  max_v: Int,
  mcus_x: Int,
  mcus_y: Int,
  ah: Int,
  al: Int,
  grids_in: List(List(List(Int)))
) : Result((List(List(List(Int))), Int), Text)
  var grids = grids_in
  var cur_pos = start_pos
  var bit_buf = 0
  var bit_cnt = 0
  var prev_dc = [0, 0, 0]
  var mcu_cnt = 0
  scale_al = pow2_table.get(al) or 1

  if scan_comps.size == 1
    sc = scan_comps.get(0) or ScanComp(comp_idx: 0, dc_tbl: 0, ac_tbl: 0)
    ci = sc.comp_idx
    spec = comps.get(ci) or CompSpec(id: 0, h_samp: 1, v_samp: 1, q_idx: 0)
    dc_ht = dc_tbls.get(sc.dc_tbl) or empty_huff
    comp_w = (width * spec.h_samp + max_h - 1).floor_div(max_h)
    comp_h = (height * spec.v_samp + max_v - 1).floor_div(max_v)
    scan_bx = (comp_w + 7).floor_div(8)
    scan_by = (comp_h + 7).floor_div(8)
    grid_bx = mcus_x * spec.h_samp
    var grid = grids.get(ci) or []
    var c_dc = 0
    var by = 0
    while by < scan_by
      var bx = 0
      while bx < scan_bx
        if restart_interval > 0 and mcu_cnt > 0 and mcu_cnt.floor_mod(restart_interval) == 0
          cur_pos = consume_restart_marker(raw, n, cur_pos)
          bit_buf = 0
          bit_cnt = 0
          c_dc = 0
        end
        bidx = by * grid_bx + bx
        var blk = grid.get(bidx) or zeros_64
        if ah == 0
          (dc_sz, p1, b1, c1) = try decode_huff_sym(raw, n, cur_pos, bit_buf, bit_cnt, dc_ht)
          return Error("invalid JPEG DC symbol size #{dc_sz}") if dc_sz > 15
          (dc_diff, p2, b2, c2) = read_signed_bits(raw, n, p1, b1, c1, dc_sz)
          c_dc += dc_diff
          cur_pos = p2
          bit_buf = b2
          bit_cnt = c2
          nv = c_dc * scale_al
          if nv != 0
            blk = blk.set(0, nv) or stop "dc set"
            grid = grid.set(bidx, blk) or stop "grid set"
          end
        else
          (rbit, p1, b1, c1) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
          cur_pos = p1
          bit_buf = b1
          bit_cnt = c1
          if rbit != 0
            nv = (blk.get(0) or 0) + scale_al
            blk = blk.set(0, nv) or stop "dc ref set"
            grid = grid.set(bidx, blk) or stop "grid ref set"
          end
        end
        mcu_cnt += 1
        bx += 1
      end
      by += 1
    end
    grids = grids.set(ci, grid) or stop "grids dc set"
    return Ok((grids, advance_to_next_marker(raw, n, cur_pos)))
  end

  var my = 0
  while my < mcus_y
    var mx = 0
    while mx < mcus_x
      if restart_interval > 0 and mcu_cnt > 0 and mcu_cnt.floor_mod(restart_interval) == 0
        cur_pos = consume_restart_marker(raw, n, cur_pos)
        bit_buf = 0
        bit_cnt = 0
        prev_dc = [0, 0, 0]
      end
      for sc in scan_comps
        ci = sc.comp_idx
        spec = comps.get(ci) or CompSpec(id: 0, h_samp: 1, v_samp: 1, q_idx: 0)
        dc_ht = dc_tbls.get(sc.dc_tbl) or empty_huff
        grid_bx = mcus_x * spec.h_samp
        var grid = grids.get(ci) or []
        var c_dc = prev_dc.get(ci) or 0
        var vy = 0
        while vy < spec.v_samp
          by = my * spec.v_samp + vy
          var hx = 0
          while hx < spec.h_samp
            bx = mx * spec.h_samp + hx
            bidx = by * grid_bx + bx
            var blk = grid.get(bidx) or zeros_64
            if ah == 0
              (dc_sz, p1, b1, c1) = try decode_huff_sym(raw, n, cur_pos, bit_buf, bit_cnt, dc_ht)
              return Error("invalid JPEG DC symbol size #{dc_sz}") if dc_sz > 15
              (dc_diff, p2, b2, c2) = read_signed_bits(raw, n, p1, b1, c1, dc_sz)
              c_dc += dc_diff
              cur_pos = p2
              bit_buf = b2
              bit_cnt = c2
              nv = c_dc * scale_al
              if nv != 0
                blk = blk.set(0, nv) or stop "dc mcu set"
                grid = grid.set(bidx, blk) or stop "grid mcu set"
              end
            else
              (rbit, p1, b1, c1) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
              cur_pos = p1
              bit_buf = b1
              bit_cnt = c1
              if rbit != 0
                nv = (blk.get(0) or 0) + scale_al
                blk = blk.set(0, nv) or stop "dc mcu ref set"
                grid = grid.set(bidx, blk) or stop "grid mcu ref set"
              end
            end
            hx += 1
          end
          vy += 1
        end
        prev_dc = prev_dc.set(ci, c_dc) or stop "prev_dc"
        grids = grids.set(ci, grid) or stop "grids mcu set"
      end
      mcu_cnt += 1
      mx += 1
    end
    my += 1
  end
  Ok((grids, advance_to_next_marker(raw, n, cur_pos)))
end

fn prog_decode_ac_first_scan(
  raw: Bytes,
  n: Int,
  start_pos: Int,
  comps: List(CompSpec),
  sc: ScanComp,
  ac_ht: HuffTable,
  restart_interval: Int,
  width: Int,
  height: Int,
  max_h: Int,
  max_v: Int,
  mcus_x: Int,
  ss: Int,
  se: Int,
  al: Int,
  grids_in: List(List(List(Int)))
) : Result((List(List(List(Int))), Int), Text)
  ci = sc.comp_idx
  spec = comps.get(ci) or CompSpec(id: 0, h_samp: 1, v_samp: 1, q_idx: 0)
  comp_w = (width * spec.h_samp + max_h - 1).floor_div(max_h)
  comp_h = (height * spec.v_samp + max_v - 1).floor_div(max_v)
  scan_bx = (comp_w + 7).floor_div(8)
  scan_by = (comp_h + 7).floor_div(8)
  grid_bx = mcus_x * spec.h_samp
  scale_al = pow2_table.get(al) or 1

  var grid = grids_in.get(ci) or []
  var cur_pos = start_pos
  var bit_buf = 0
  var bit_cnt = 0
  var eobrun = 0
  var mcu_cnt = 0

  var by = 0
  while by < scan_by
    var bx = 0
    while bx < scan_bx
      if restart_interval > 0 and mcu_cnt > 0 and mcu_cnt.floor_mod(restart_interval) == 0
        cur_pos = consume_restart_marker(raw, n, cur_pos)
        bit_buf = 0
        bit_cnt = 0
        eobrun = 0
      end
      mcu_cnt += 1
      if eobrun > 0
        eobrun -= 1
        bx += 1
        continue
      end
      bidx = by * grid_bx + bx
      var blk = grid.get(bidx) or zeros_64
      var changed? = false
      var k = ss
      while k <= se
        (rs, p1, b1, c1) = try decode_huff_sym(raw, n, cur_pos, bit_buf, bit_cnt, ac_ht)
        cur_pos = p1
        bit_buf = b1
        bit_cnt = c1
        r = rs.floor_div(16)
        s = rs.floor_mod(16)
        if s == 0
          if r == 15
            k += 16
          else
            (ex, p2, b2, c2) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, r)
            cur_pos = p2
            bit_buf = b2
            bit_cnt = c2
            eobrun = (pow2_table.get(r) or 1) + ex - 1
            break
          end
        else
          k += r
          break if k > se
          (ac_v, p2, b2, c2) = read_signed_bits(raw, n, cur_pos, bit_buf, bit_cnt, s)
          cur_pos = p2
          bit_buf = b2
          bit_cnt = c2
          if ac_v != 0
            blk = blk.set(k, ac_v * scale_al) or stop "ac first set"
            changed? = true
          end
          k += 1
        end
      end
      if changed?
        grid = grid.set(bidx, blk) or stop "grid ac1 set"
      end
      bx += 1
    end
    by += 1
  end
  Ok((grids_in.set(ci, grid) or stop "grids ac1 set", advance_to_next_marker(raw, n, cur_pos)))
end

fn prog_decode_ac_refine_scan(
  raw: Bytes,
  n: Int,
  start_pos: Int,
  comps: List(CompSpec),
  sc: ScanComp,
  ac_ht: HuffTable,
  restart_interval: Int,
  width: Int,
  height: Int,
  max_h: Int,
  max_v: Int,
  mcus_x: Int,
  ss: Int,
  se: Int,
  al: Int,
  grids_in: List(List(List(Int)))
) : Result((List(List(List(Int))), Int), Text)
  ci = sc.comp_idx
  spec = comps.get(ci) or CompSpec(id: 0, h_samp: 1, v_samp: 1, q_idx: 0)
  comp_w = (width * spec.h_samp + max_h - 1).floor_div(max_h)
  comp_h = (height * spec.v_samp + max_v - 1).floor_div(max_v)
  scan_bx = (comp_w + 7).floor_div(8)
  scan_by = (comp_h + 7).floor_div(8)
  grid_bx = mcus_x * spec.h_samp
  p1_val = pow2_table.get(al) or 1
  m1_val = -p1_val

  var grid = grids_in.get(ci) or []
  var cur_pos = start_pos
  var bit_buf = 0
  var bit_cnt = 0
  var eobrun = 0
  var mcu_cnt = 0

  var by = 0
  while by < scan_by
    var bx = 0
    while bx < scan_bx
      if restart_interval > 0 and mcu_cnt > 0 and mcu_cnt.floor_mod(restart_interval) == 0
        cur_pos = consume_restart_marker(raw, n, cur_pos)
        bit_buf = 0
        bit_cnt = 0
        eobrun = 0
      end
      mcu_cnt += 1
      bidx = by * grid_bx + bx
      var blk = grid.get(bidx) or zeros_64
      var changed? = false

      if eobrun > 0
        var kr = ss
        while kr <= se
          cur_v = blk.get(kr) or 0
          if cur_v != 0
            (rb, np, nb, nc) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
            cur_pos = np
            bit_buf = nb
            bit_cnt = nc
            if rb != 0
              blk = blk.set(kr, refine_nz(cur_v, rb, p1_val, m1_val)) or stop "ac ref eob"
              changed? = true
            end
          end
          kr += 1
        end
        eobrun -= 1
        if changed?
          grid = grid.set(bidx, blk) or stop "grid ac ref eob"
        end
        bx += 1
        continue
      end

      var k = ss
      while k <= se
        (rs, np, nb, nc) = try decode_huff_sym(raw, n, cur_pos, bit_buf, bit_cnt, ac_ht)
        cur_pos = np
        bit_buf = nb
        bit_cnt = nc
        r = rs.floor_div(16)
        s = rs.floor_mod(16)
        if s != 0
          (sbit, sp, sb, scnt) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
          cur_pos = sp
          bit_buf = sb
          bit_cnt = scnt
          new_val = if sbit != 0: p1_val else: m1_val
          var z = r
          while k <= se
            cur_v = blk.get(k) or 0
            if cur_v != 0
              (rb, np2, nb2, nc2) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
              cur_pos = np2
              bit_buf = nb2
              bit_cnt = nc2
              if rb != 0
                blk = blk.set(k, refine_nz(cur_v, rb, p1_val, m1_val)) or stop "ac ref nz1"
                changed? = true
              end
              k += 1
            else
              if z == 0
                blk = blk.set(k, new_val) or stop "ac ref ins"
                changed? = true
                k += 1
                break
              end
              z -= 1
              k += 1
            end
          end
        else if r == 15
          var z = 15
          while k <= se
            cur_v = blk.get(k) or 0
            if cur_v != 0
              (rb, np2, nb2, nc2) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
              cur_pos = np2
              bit_buf = nb2
              bit_cnt = nc2
              if rb != 0
                blk = blk.set(k, refine_nz(cur_v, rb, p1_val, m1_val)) or stop "ac ref zrl"
                changed? = true
              end
              k += 1
            else
              if z == 0
                k += 1
                break
              end
              z -= 1
              k += 1
            end
          end
        else
          (ex, np2, nb2, nc2) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, r)
          cur_pos = np2
          bit_buf = nb2
          bit_cnt = nc2
          eobrun = (pow2_table.get(r) or 1) + ex
          while k <= se
            cur_v = blk.get(k) or 0
            if cur_v != 0
              (rb, np3, nb3, nc3) = read_unsigned_bits(raw, n, cur_pos, bit_buf, bit_cnt, 1)
              cur_pos = np3
              bit_buf = nb3
              bit_cnt = nc3
              if rb != 0
                blk = blk.set(k, refine_nz(cur_v, rb, p1_val, m1_val)) or stop "ac ref tail"
                changed? = true
              end
            end
            k += 1
          end
          eobrun -= 1
          break
        end
      end

      if changed?
        grid = grid.set(bidx, blk) or stop "grid ac ref set"
      end
      bx += 1
    end
    by += 1
  end
  Ok((grids_in.set(ci, grid) or stop "grids ac ref set", advance_to_next_marker(raw, n, cur_pos)))
end

fn build_prog_mcu_row(
  my: Int,
  mcus_x: Int,
  is_gray?: Bool,
  comps: List(CompSpec),
  qt: List(List(Int)),
  prog_grids: List(List(List(Int))),
  scale_2x2?: Bool
) : List(List(List(BlockResult)))
  c0 = comps.get(0) or CompSpec(id: 1, h_samp: 1, v_samp: 1, q_idx: 0)
  c1 = comps.get(1) or CompSpec(id: 2, h_samp: 1, v_samp: 1, q_idx: 1)
  c2 = comps.get(2) or CompSpec(id: 3, h_samp: 1, v_samp: 1, q_idx: 1)
  g0 = prog_grids.get(0) or []
  g1 = prog_grids.get(1) or []
  g2 = prog_grids.get(2) or []
  q0 = qt.get(c0.q_idx) or zeros_64
  q1 = qt.get(c1.q_idx) or zeros_64
  q2 = qt.get(c2.q_idx) or zeros_64
  s0 = mcus_x * c0.h_samp
  s1 = mcus_x * c1.h_samp
  s2 = mcus_x * c2.h_samp
  var row_mcus = []
  var mx = 0
  while mx < mcus_x
    var blks0 = []
    var vy0 = 0
    while vy0 < c0.v_samp
      by0 = my * c0.v_samp + vy0
      var hx0 = 0
      while hx0 < c0.h_samp
        bx0 = mx * c0.h_samp + hx0
        blk0 = g0.get(by0 * s0 + bx0) or zeros_64
        blks0 = blks0.append(coeffs_to_block_result(blk0, q0, scale_2x2?))
        hx0 += 1
      end
      vy0 += 1
    end
    var mplanes = [blks0, [], []]
    if not is_gray?
      var blks1 = []
      var vy1 = 0
      while vy1 < c1.v_samp
        by1 = my * c1.v_samp + vy1
        var hx1 = 0
        while hx1 < c1.h_samp
          bx1 = mx * c1.h_samp + hx1
          blk1 = g1.get(by1 * s1 + bx1) or zeros_64
          blks1 = blks1.append(coeffs_to_block_result(blk1, q1, scale_2x2?))
          hx1 += 1
        end
        vy1 += 1
      end
      var blks2 = []
      var vy2 = 0
      while vy2 < c2.v_samp
        by2 = my * c2.v_samp + vy2
        var hx2 = 0
        while hx2 < c2.h_samp
          bx2 = mx * c2.h_samp + hx2
          blk2 = g2.get(by2 * s2 + bx2) or zeros_64
          blks2 = blks2.append(coeffs_to_block_result(blk2, q2, scale_2x2?))
          hx2 += 1
        end
        vy2 += 1
      end
      mplanes = [blks0, blks1, blks2]
    end
    row_mcus = row_mcus.append(mplanes)
    mx += 1
  end
  row_mcus
end

fn decode_baseline_mcu_row(
  raw: Bytes,
  n: Int,
  cur_pos0: Int,
  bit_buf0: Int,
  bit_cnt0: Int,
  prev_dc0: List(Int),
  mcu_cnt0: Int,
  mcus_x: Int,
  restart_interval: Int,
  comps: List(CompSpec),
  scan_comps: List(ScanComp),
  qt: List(List(Int)),
  dc_tbls: List(HuffTable),
  ac_tbls: List(HuffTable),
  skip_idct?: Bool,
  scale_2x2?: Bool
) : Result((List(List(List(BlockResult))), Int, Int, Int, List(Int), Int), Text)
  var cur_pos = cur_pos0
  var bit_buf = bit_buf0
  var bit_cnt = bit_cnt0
  var prev_dc = prev_dc0
  var mcu_cnt = mcu_cnt0
  var row_mcus = []
  var mx = 0
  while mx < mcus_x
    if restart_interval > 0 and mcu_cnt > 0 and mcu_cnt.floor_mod(restart_interval) == 0
      cur_pos = consume_restart_marker(raw, n, cur_pos)
      bit_buf = 0
      bit_cnt = 0
      prev_dc = [0, 0, 0]
    end

    var mcu_planes = [[], [], []]
    for sc in scan_comps
      ci = sc.comp_idx
      spec = comps.get(ci) or CompSpec(id: 0, h_samp: 1, v_samp: 1, q_idx: 0)
      q = qt.get(spec.q_idx) or zeros_64
      dc_ht = dc_tbls.get(sc.dc_tbl) or empty_huff
      ac_ht = ac_tbls.get(sc.ac_tbl) or empty_huff
      n_blk = spec.h_samp * spec.v_samp
      var c_dc = prev_dc.get(ci) or 0
      var blks = []
      var bi = 0
      while bi < n_blk
        (blk, ndc, np, nb, nc) = try decode_block(
          raw,
          n,
          cur_pos,
          bit_buf,
          bit_cnt,
          c_dc,
          q,
          dc_ht,
          ac_ht,
          skip_idct?,
          scale_2x2?
        )
        c_dc = ndc
        cur_pos = np
        bit_buf = nb
        bit_cnt = nc
        blks = blks.append(blk)
        bi += 1
      end
      prev_dc = prev_dc.set(ci, c_dc) or stop "prev_dc set"
      mcu_planes = mcu_planes.set(ci, blks) or stop "mcu_planes set"
    end
    row_mcus = row_mcus.append(mcu_planes)
    mcu_cnt += 1
    mx += 1
  end
  Ok((row_mcus, cur_pos, bit_buf, bit_cnt, prev_dc, mcu_cnt))
end

fn emit_mcu_row_scanlines(
  row_mcus: List(List(List(BlockResult))),
  is_gray?: Bool,
  c0: CompSpec,
  c1: CompSpec,
  c2: CompSpec,
  max_v: Int,
  height: Int,
  out_h: Int,
  mcu_y0: Int,
  mcu_y1: Int,
  sx_info1: List((Int, Int, Int)),
  sx_info3: List((Int, Int, Int, Int, Int, Int, Int)),
  next_oy0: Int,
  next_sy0: Int,
  out_bytes0: List(Byte)
) : (Int, Int, List(Byte))
  var next_oy = next_oy0
  var next_sy = next_sy0
  var out_bytes = out_bytes0
  if is_gray?
    while next_oy < out_h and next_sy >= mcu_y0 and next_sy < mcu_y1
      ly = next_sy - mcu_y0
      cy0 = if c0.v_samp == max_v: ly else: (ly * c0.v_samp).floor_div(max_v)
      by0_off = cy0.floor_div(8) * c0.h_samp
      iy0 = cy0.floor_mod(8)
      for (mcu_idx, bx0, ix0) in sx_info1
        mplanes = row_mcus.get(mcu_idx) or []
        y_blks = mplanes.get(0) or []
        b0 = y_blks.get(by0_off + bx0) or dc_fallback_blk
        yv = if b0.is_dc_only?: b0.dc_val else: (b0.samples_cols.get(ix0) or zero_row_8).get(iy0) or
          128
        yb = to_byte_fast(yv)
        out_bytes = out_bytes.append(yb).append(yb).append(yb).append(opaque_byte)
      end
      next_oy += 1
      if next_oy < out_h
        next_sy = (next_oy * height).floor_div(out_h)
      end
    end
  else
    while next_oy < out_h and next_sy >= mcu_y0 and next_sy < mcu_y1
      ly = next_sy - mcu_y0
      cy0 = if c0.v_samp == max_v: ly else: (ly * c0.v_samp).floor_div(max_v)
      cy1 = if c1.v_samp == max_v: ly else: (ly * c1.v_samp).floor_div(max_v)
      cy2 = if c2.v_samp == max_v: ly else: (ly * c2.v_samp).floor_div(max_v)
      by0_off = cy0.floor_div(8) * c0.h_samp
      iy0 = cy0.floor_mod(8)
      by1_off = cy1.floor_div(8) * c1.h_samp
      iy1 = cy1.floor_mod(8)
      by2_off = cy2.floor_div(8) * c2.h_samp
      iy2 = cy2.floor_mod(8)
      for (mcu_idx, bx0, ix0, bx1, ix1, bx2, ix2) in sx_info3
        mplanes = row_mcus.get(mcu_idx) or []
        y_blks = mplanes.get(0) or []
        cb_blks = mplanes.get(1) or []
        cr_blks = mplanes.get(2) or []
        b0 = y_blks.get(by0_off + bx0) or dc_fallback_blk
        b1 = cb_blks.get(by1_off + bx1) or dc_fallback_blk
        b2 = cr_blks.get(by2_off + bx2) or dc_fallback_blk
        yv = if b0.is_dc_only?: b0.dc_val else: (b0.samples_cols.get(ix0) or zero_row_8).get(iy0) or
          128
        cb = (
          if b1.is_dc_only?: b1.dc_val else: (b1.samples_cols.get(ix1) or zero_row_8).get(iy1) or
            128
        ) -
          128
        cr = (
          if b2.is_dc_only?: b2.dc_val else: (b2.samples_cols.get(ix2) or zero_row_8).get(iy2) or
            128
        ) -
          128
        r = clamp_u8(yv + (91881 * cr + 32768).floor_div(65536))
        g = clamp_u8(yv - (22554 * cb + 46802 * cr + 32768).floor_div(65536))
        b = clamp_u8(yv + (116130 * cb + 32768).floor_div(65536))
        out_bytes = out_bytes.append(to_byte_fast(r)).append(to_byte_fast(g)).append(
          to_byte_fast(b)
        ).append(opaque_byte)
      end
      next_oy += 1
      if next_oy < out_h
        next_sy = (next_oy * height).floor_div(out_h)
      end
    end
  end
  (next_oy, next_sy, out_bytes)
end

fn render_decoded_image(
  raw: Bytes,
  width: Int,
  height: Int,
  max_h: Int,
  max_v: Int,
  mcus_x: Int,
  mcus_y: Int,
  comps: List(CompSpec),
  qt: List(List(Int)),
  dc_tbls: List(HuffTable),
  ac_tbls: List(HuffTable),
  restart_interval: Int,
  is_progressive?: Bool,
  scan_comps: List(ScanComp),
  prog_grids: List(List(List(Int))),
  pos: Int,
  max_out_dim: Int
) : Result(Png.DecodedImage, Text)
  n = raw.size
  mcu_w = max_h * 8
  mcu_h = max_v * 8

  (out_w, out_h) = compute_output_dims(width, height, max_out_dim)
  scale_2x2? = width >= 64 and height >= 64 and width >= out_w * 2 and height >= out_h * 2
  is_gray? = comps.size == 1
  c0 = comps.get(0) or CompSpec(id: 1, h_samp: 1, v_samp: 1, q_idx: 0)
  c1 = comps.get(1) or CompSpec(id: 2, h_samp: 1, v_samp: 1, q_idx: 1)
  c2 = comps.get(2) or CompSpec(id: 3, h_samp: 1, v_samp: 1, q_idx: 1)

  var sx_info1 = []
  var sx_info3 = []
  var ox = 0
  if is_gray?
    while ox < out_w
      sx = (ox * width).floor_div(out_w)
      mcu_idx = sx.floor_div(mcu_w)
      lx = sx - mcu_idx * mcu_w
      cx0 = if c0.h_samp == max_h: lx else: (lx * c0.h_samp).floor_div(max_h)
      sx_info1 = sx_info1.append((mcu_idx, cx0.floor_div(8), cx0.floor_mod(8)))
      ox += 1
    end
  else
    while ox < out_w
      sx = (ox * width).floor_div(out_w)
      mcu_idx = sx.floor_div(mcu_w)
      lx = sx - mcu_idx * mcu_w
      cx0 = if c0.h_samp == max_h: lx else: (lx * c0.h_samp).floor_div(max_h)
      cx1 = if c1.h_samp == max_h: lx else: (lx * c1.h_samp).floor_div(max_h)
      cx2 = if c2.h_samp == max_h: lx else: (lx * c2.h_samp).floor_div(max_h)
      sx_info3 = sx_info3.append((
        mcu_idx,
        cx0.floor_div(8),
        cx0.floor_mod(8),
        cx1.floor_div(8),
        cx1.floor_mod(8),
        cx2.floor_div(8),
        cx2.floor_mod(8)
      ))
      ox += 1
    end
  end

  var cur_pos = pos
  var bit_buf = 0
  var bit_cnt = 0
  var prev_dc = [0, 0, 0]
  var mcu_cnt = 0
  var next_oy = 0
  var next_sy = if out_h > 0: (next_oy * height).floor_div(out_h) else: height
  var out_bytes = []

  var my = 0
  while my < mcus_y
    mcu_y0 = my * mcu_h
    mcu_y1 = mcu_y0 + mcu_h
    skip_idct? = not (next_oy < out_h and next_sy >= mcu_y0 and next_sy < mcu_y1)
    row_mcus = if is_progressive?
      if skip_idct?
        []
      else
        build_prog_mcu_row(my, mcus_x, is_gray?, comps, qt, prog_grids, scale_2x2?)
      end
    else
      (rm, np, nb, nc, npd, nmc) = try decode_baseline_mcu_row(
        raw,
        n,
        cur_pos,
        bit_buf,
        bit_cnt,
        prev_dc,
        mcu_cnt,
        mcus_x,
        restart_interval,
        comps,
        scan_comps,
        qt,
        dc_tbls,
        ac_tbls,
        skip_idct?,
        scale_2x2?
      )
      cur_pos = np
      bit_buf = nb
      bit_cnt = nc
      prev_dc = npd
      mcu_cnt = nmc
      rm
    end
    (no, ns, ob) = emit_mcu_row_scanlines(
      row_mcus,
      is_gray?,
      c0,
      c1,
      c2,
      max_v,
      height,
      out_h,
      mcu_y0,
      mcu_y1,
      sx_info1,
      sx_info3,
      next_oy,
      next_sy,
      out_bytes
    )
    next_oy = no
    next_sy = ns
    out_bytes = ob
    my += 1
  end

  Ok(
    Png.DecodedImage(
      width: out_w,
      height: out_h,
      rgba_b64: Png.rgba_to_base64(Bytes.from_list(out_bytes))
    )
  )
end

## Decodes a baseline (`SOF0`/`SOF1`) or progressive (`SOF2`) JPEG byte stream into packed RGBA Base64.
## Enforces `max_pixels` before entropy decoding and nearest-neighbor downscales to `max_out_dim`.
fn decode_jpeg(raw: Bytes, max_pixels: Int, max_out_dim: Int) : Result(Png.DecodedImage, Text)
  return Error("not a JPEG stream (missing SOI)") if raw.size < 4 or
    (raw.get(0) or zero_byte).to_int != 0xFF or
    (raw.get(1) or zero_byte).to_int != 0xD8

  n = raw.size
  var pos = 2
  var qt = [make_zero_ints(64), make_zero_ints(64), make_zero_ints(64), make_zero_ints(64)]
  var dc_tbls = [empty_huff, empty_huff, empty_huff, empty_huff]
  var ac_tbls = [empty_huff, empty_huff, empty_huff, empty_huff]
  var restart_interval = 0
  var width = 0
  var height = 0
  var comps = []
  var saw_sof? = false
  var is_progressive? = false
  var scan_comps = []
  var saw_sos? = false

  var max_h = 1
  var max_v = 1
  var mcus_x = 0
  var mcus_y = 0
  var prog_grids = [[], [], []]

  while pos < n
    while pos < n and (raw.get(pos) or zero_byte).to_int != 0xFF
      pos += 1
    end
    while pos < n and (raw.get(pos) or zero_byte).to_int == 0xFF
      pos += 1
    end
    break if pos >= n
    marker = (raw.get(pos) or zero_byte).to_int
    pos += 1
    continue if marker == 0x00 or
      marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7) or
      marker == 0xD8
    break if marker == 0xD9

    seg_len = try u16_be(raw, pos)
    return Error("invalid JPEG marker segment length") if seg_len < 2 or pos + seg_len > n
    seg_start = pos + 2
    seg_end = pos + seg_len

    if marker == 0xDB
      qt = try parse_dqt_segment(raw, seg_start, seg_end, qt)
    else if marker == 0xC4
      (ndc, nac) = try parse_dht_segment(raw, seg_start, seg_end, dc_tbls, ac_tbls)
      dc_tbls = ndc
      ac_tbls = nac
    else if marker == 0xDD
      return Error("invalid JPEG DRI length") if seg_len < 4
      restart_interval = try u16_be(raw, seg_start)
    else if marker == 0xC0 or marker == 0xC1 or marker == 0xC2
      return Error("truncated JPEG SOF segment") if seg_len < 8
      prec = (raw.get(seg_start) or zero_byte).to_int
      return Error("unsupported JPEG bit precision #{prec}") if prec != 8
      height = try u16_be(raw, seg_start + 1)
      width = try u16_be(raw, seg_start + 3)
      num_comp = (raw.get(seg_start + 5) or zero_byte).to_int
      return Error("invalid JPEG dimensions") if width <= 0 or height <= 0
      if max_pixels > 0 and width * height > max_pixels
        return Error("JPEG exceeds max pixel cap (#{width}x#{height})")
      end
      return Error("unsupported JPEG component count #{num_comp}") if num_comp != 1 and
        num_comp != 3
      return Error("truncated JPEG component table") if seg_start + 6 + num_comp * 3 > seg_end
      var clist = []
      var ci = 0
      while ci < num_comp
        off = seg_start + 6 + ci * 3
        cid = (raw.get(off) or zero_byte).to_int
        hv = (raw.get(off + 1) or zero_byte).to_int
        hs = hv.floor_div(16)
        vs = hv.floor_mod(16)
        qi = (raw.get(off + 2) or zero_byte).to_int
        return Error("invalid JPEG sampling factor") if hs < 1 or hs > 4 or vs < 1 or vs > 4
        return Error("invalid JPEG quantization index") if qi < 0 or qi > 3
        if hs > max_h
          max_h = hs
        end
        if vs > max_v
          max_v = vs
        end
        clist = clist.append(CompSpec(id: cid, h_samp: hs, v_samp: vs, q_idx: qi))
        ci += 1
      end
      comps = clist
      is_progressive? = marker == 0xC2
      mcus_x = (width + max_h * 8 - 1).floor_div(max_h * 8)
      mcus_y = (height + max_v * 8 - 1).floor_div(max_v * 8)
      if is_progressive?
        var init_grids = [[], [], []]
        for (idx, c) in comps.enumerate
          tot_b = mcus_x * c.h_samp * mcus_y * c.v_samp
          var g = []
          var bi = 0
          while bi < tot_b
            g = g.append(zeros_64)
            bi += 1
          end
          init_grids = init_grids.set(idx, g) or stop "init prog grid"
        end
        prog_grids = init_grids
      end
      saw_sof? = true
    else if sof_marker_kind(marker) != 0 or marker == 0xCC
      return Error("unsupported JPEG encoding mode")
    else if marker == 0xDA
      return Error("JPEG SOS appeared before SOF") if not saw_sof?
      return Error("truncated JPEG SOS segment") if seg_start + 1 >= seg_end
      ns = (raw.get(seg_start) or zero_byte).to_int
      return Error("invalid JPEG scan component count #{ns}") if ns < 1 or
        ns > comps.size or (not is_progressive? and ns != comps.size)
      return Error("truncated JPEG SOS components") if seg_start + 1 + ns * 2 + 3 > seg_end
      var scl = []
      var si = 0
      while si < ns
        soff = seg_start + 1 + si * 2
        scid = (raw.get(soff) or zero_byte).to_int
        tbl = (raw.get(soff + 1) or zero_byte).to_int
        dc_i = tbl.floor_div(16)
        ac_i = tbl.floor_mod(16)
        return Error("invalid JPEG SOS Huffman table index") if dc_i < 0 or
          dc_i > 3 or
          ac_i < 0 or
          ac_i > 3
        var match_c = -1
        for (idx, c) in comps.enumerate
          if c.id == scid
            match_c = idx
            break
          end
        end
        return Error("JPEG SOS references unknown component #{scid}") if match_c < 0
        scl = scl.append(ScanComp(comp_idx: match_c, dc_tbl: dc_i, ac_tbl: ac_i))
        si += 1
      end
      if not is_progressive?
        scan_comps = scl
        pos = seg_end
        saw_sos? = true
        break
      end
      ss_off = seg_start + 1 + ns * 2
      ss = (raw.get(ss_off) or zero_byte).to_int
      se = (raw.get(ss_off + 1) or zero_byte).to_int
      ahal = (raw.get(ss_off + 2) or zero_byte).to_int
      ah = ahal.floor_div(16)
      al = ahal.floor_mod(16)
      return Error("invalid progressive SOS spectral range") if ss < 0 or
        se > 63 or
        ss > se or (ss == 0 and se != 0) or (ss > 0 and ns != 1)
      saw_sos? = true
      (next_grids, after_scan_pos) = if ss == 0
        try prog_decode_dc_scan(
          raw,
          n,
          seg_end,
          comps,
          scl,
          dc_tbls,
          restart_interval,
          width,
          height,
          max_h,
          max_v,
          mcus_x,
          mcus_y,
          ah,
          al,
          prog_grids
        )
      else if ah == 0
        sc0 = scl.get(0) or ScanComp(comp_idx: 0, dc_tbl: 0, ac_tbl: 0)
        ac_ht = ac_tbls.get(sc0.ac_tbl) or empty_huff
        try prog_decode_ac_first_scan(
          raw,
          n,
          seg_end,
          comps,
          sc0,
          ac_ht,
          restart_interval,
          width,
          height,
          max_h,
          max_v,
          mcus_x,
          ss,
          se,
          al,
          prog_grids
        )
      else
        sc0 = scl.get(0) or ScanComp(comp_idx: 0, dc_tbl: 0, ac_tbl: 0)
        ac_ht = ac_tbls.get(sc0.ac_tbl) or empty_huff
        try prog_decode_ac_refine_scan(
          raw,
          n,
          seg_end,
          comps,
          sc0,
          ac_ht,
          restart_interval,
          width,
          height,
          max_h,
          max_v,
          mcus_x,
          ss,
          se,
          al,
          prog_grids
        )
      end
      prog_grids = next_grids
      pos = after_scan_pos
      continue
    end
    pos = seg_end
  end

  return Error("missing JPEG SOF or SOS marker") if not saw_sof? or not saw_sos?
  render_decoded_image(
    raw,
    width,
    height,
    max_h,
    max_v,
    mcus_x,
    mcus_y,
    comps,
    qt,
    dc_tbls,
    ac_tbls,
    restart_interval,
    is_progressive?,
    scan_comps,
    prog_grids,
    pos,
    max_out_dim
  )
end

## Decodes a `data:image/jpeg;base64,...` or `data:image/jpg;base64,...` URI into a `Png.DecodedImage`.
fn decode_data_uri_jpeg(src: Text, max_pixels: Int, max_out_dim: Int) : Result(
  Png.DecodedImage,
  Text
)
  trimmed = src.trim
  low = trimmed.ascii_lowercase
  return Error("not a JPEG data URI") if not low.starts_with?("data:image/jpeg") and
    not low.starts_with?("data:image/jpg")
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
  return Error("expected ;base64, in JPEG data URI") if found_idx < 0
  b64 = (tbs.slice(found_idx + mbs.size, tbs.size).decode_utf8 or "").trim
  raw = try Png.base64_to_bytes(b64).or_fail("invalid JPEG base64 data")
  decode_jpeg(raw, max_pixels, max_out_dim)
end

fn pixel_rgb_at(img: Png.DecodedImage, x: Int, y: Int) : (Int, Int, Int)
  raw = Png.base64_to_bytes(img.rgba_b64) or stop "rgba_b64"
  off = (y * img.width + x) * 4
  r = (raw.get(off) or zero_byte).to_int
  g = (raw.get(off + 1) or zero_byte).to_int
  b = (raw.get(off + 2) or zero_byte).to_int
  (r, g, b)
end

fn abs_i(x: Int) : Int
  if x < 0: -x else: x
end

fn close_rgb?(got: (Int, Int, Int), want: (Int, Int, Int), tol: Int) : Bool
  abs_i(got.0 - want.0) <= tol and abs_i(got.1 - want.1) <= tol and abs_i(got.2 - want.2) <= tol
end

test "JPEG decoder handles 4:4:4, 4:2:0, 4:2:2, grayscale, DRI restart, downscale, data URI, and guards"
  # 1. 8x8 solid (200, 60, 40) 4:4:4
  solid_hex = "ffd8ffe000104a46494600010100000000000000ffdb0043000201010101010201010102020202020403020202020504040304060506060605060606070908060709070606080b08090a0a0a0a0a06080b0c0b0a0c090a0a0affdb004301020202020202050303050a0706070a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0affc00011080008000803011100021101031101ffc40014000100000000000000000000000000000007ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000809ffc40014110100000000000000000000000000000000ffda000c03010002110311003f000f1dd481ffd9"
  solid_raw = Bytes.from_hex(solid_hex) or stop "solid hex"
  assert is_jpeg_bytes?(solid_raw)
  assert parse_jpeg_header(solid_raw) ==
    Ok(JpegHeader(width: 8, height: 8, components: 3, precision: 8, progressive?: false))
  assert decode_jpeg(solid_raw, 1024, 160) is Ok(solid_img)
  assert solid_img.width == 8 and solid_img.height == 8
  assert close_rgb?(pixel_rgb_at(solid_img, 3, 4), (200, 60, 40), 8)

  # 2. 16x16 4-quadrant 4:2:0 (TL red, TR green, BL blue, BR white) + downscale to 8x8
  quads_hex = "ffd8ffe000104a46494600010100000000000000ffdb004300030202020202030202020303030304060404040404080606050609080a0a090809090a0c0f0c0a0b0e0b09090d110d0e0f101011100a0c12131210130f101010ffdb00430103030304030408040408100b090b1010101010101010101010101010101010101010101010101010101010101010101010101010101010101010101010101010ffc00011080010001003012200021101031101ffc400160001010100000000000000000000000000080709ffc40014100100000000000000000000000000000000ffc40014010100000000000000000000000000000000ffc400271100010301040b000000000000000000001211131407000241610305161721232531436263ffda000c03010002110311003f00879101537d4aa140f65a275071c73c42821f5bcaa5976b2b36bfdfc42e5c386e62e9bade5a3116fd94b04e3fffd9"
  quads_raw = Bytes.from_hex(quads_hex) or stop "quads hex"
  assert decode_jpeg(quads_raw, 1024, 160) is Ok(q_img)
  assert q_img.width == 16 and q_img.height == 16
  assert close_rgb?(pixel_rgb_at(q_img, 2, 2), (240, 20, 20), 25)
  assert close_rgb?(pixel_rgb_at(q_img, 12, 2), (20, 220, 20), 25)
  assert close_rgb?(pixel_rgb_at(q_img, 2, 12), (20, 40, 240), 25)
  assert close_rgb?(pixel_rgb_at(q_img, 12, 12), (245, 245, 245), 25)

  assert decode_jpeg(quads_raw, 1024, 8) is Ok(q_scaled)
  assert q_scaled.width == 8 and q_scaled.height == 8
  assert close_rgb?(pixel_rgb_at(q_scaled, 1, 1), (240, 20, 20), 25)
  assert close_rgb?(pixel_rgb_at(q_scaled, 6, 6), (245, 245, 245), 25)

  # 3. 16x8 two-tone 4:2:2 (left orange, right teal)
  two_hex = "ffd8ffe000104a46494600010100000000000000ffdb004300030202020202030202020303030304060404040404080606050609080a0a090809090a0c0f0c0a0b0e0b09090d110d0e0f101011100a0c12131210130f101010ffdb00430103030304030408040408100b090b1010101010101010101010101010101010101010101010101010101010101010101010101010101010101010101010101010ffc00011080008001003012100021101031101ffc4001500010100000000000000000000000000000506ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000306ffc40019110002030100000000000000000000000000450783c308ffda000c03010002110311003f00552a9681d855a01d50a6fc4fffd9"
  assert decode_jpeg(Bytes.from_hex(two_hex) or stop "two hex", 1024, 160) is Ok(two_img)
  assert two_img.width == 16 and two_img.height == 8
  assert close_rgb?(pixel_rgb_at(two_img, 2, 4), (230, 110, 20), 25)
  assert close_rgb?(pixel_rgb_at(two_img, 12, 4), (20, 160, 180), 25)

  # 4. 8x8 grayscale
  gray_hex = "ffd8ffe000104a46494600010100000000000000ffdb004300030202020202030202020303030304060404040404080606050609080a0a090809090a0c0f0c0a0b0e0b09090d110d0e0f101011100a0c12131210130f101010ffc0000b080008000801011100ffc40014000100000000000000000000000000000004ffc40018100002030000000000000000000000000000094785c4ffda0008010100003f003acb9229f61fffd9"
  assert decode_jpeg(Bytes.from_hex(gray_hex) or stop "gray hex", 1024, 160) is Ok(g_img)
  assert close_rgb?(pixel_rgb_at(g_img, 1, 2), (40, 40, 40), 20)
  assert close_rgb?(pixel_rgb_at(g_img, 6, 2), (210, 210, 210), 20)

  # 5. 16x8 DRI restart interval (ffdd 0004 0001 + ffd0 reset)
  dri_hex = "ffd8ffdb00430008080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808080808ffc00011080008001003011100021100031100ffc4001c0000010501010100000000000000000000000102030405060708ffc40014100100000000000000000000000000000000ffdd00040001ffda000c03010002000300003f00950ad3ffd08d650bffd9"
  assert decode_jpeg(Bytes.from_hex(dri_hex) or stop "dri hex", 1024, 160) is Ok(dri_img)
  assert close_rgb?(pixel_rgb_at(dri_img, 0, 0), (147, 128, 122), 2)
  assert close_rgb?(pixel_rgb_at(dri_img, 8, 0), (116, 125, 140), 2)

  # 6. data:image/jpeg and data:image/jpg data URIs
  b64 = Png.rgba_to_base64(solid_raw)
  assert decode_data_uri_jpeg("data:image/jpeg;base64,#{b64}", 1024, 160) is Ok(d1)
  assert decode_data_uri_jpeg("data:image/jpg;base64,#{b64}", 1024, 160) is Ok(d2)
  assert d1.width == 8 and d2.height == 8

  # 7. Guards: progressive SOF2, pixel cap, invalid magic
  prog_hex = "ffd8ffe000104a46494600010100000000000000ffc20011080010001003012200021101031101ffd9"
  prog_raw = Bytes.from_hex(prog_hex) or stop "prog hex"
  assert parse_jpeg_header(prog_raw).map(fn(h) h.progressive? end) == Ok(true)
  assert decode_jpeg(prog_raw, 1024, 160) is Error(_)
  assert decode_jpeg(quads_raw, 100, 160) is Error(_)
  assert not is_jpeg_bytes?("not-a-jpeg".bytes)
  assert decode_jpeg("not-a-jpeg".bytes, 1024, 160) is Error(_)
end

test "JPEG decoder handles progressive SOF2 multi-scan (4:2:0, 4:2:2, odd dims, grayscale, AC refine)"
  # 1. 16x16 4-quadrant 4:2:0 progressive (DC+AC first & refine scans)
  p_quad_hex = "ffd8ffe000104a46494600010100000000000000ffdb0043000503040404030504040405050506070c08070707070f0b0b090c110f1212110f111113161c1713141a1511111821181a1d1d1f1f1f13172224221e241c1e1f1effdb0043010505050706070e08080e1e1411141e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1effc20011080010001003012200021101031101ffc400160001010100000000000000000000000000060708ffc40014010100000000000000000000000000000000ffda000c030100021003100000013aa67fa58fffc40014100100000000000000000000000000000020ffda00080101000105021fffc4001f1100000309000000000000000000000000001112040513152131516171ffda0008010301013f017f34cfa1d1083ddcb981ffc4001d110001020700000000000000000000000011000506121423416171ffda0008010201013f017886a964b849c736bfffc40014100100000000000000000000000000000020ffda0008010100063f021fffc40014100100000000000000000000000000000020ffda0008010100013f211fffda000c0301000200030000001093ffc4001911010002030000000000000000000000001121417181b1ffda0008010301013f10ee04f50325a27fffc40018110002030000000000000000000000000000315171c1ffda0008010201013f10c48ab24fffc40014100100000000000000000000000000000020ffda0008010100013f101fffd9"
  assert decode_jpeg(Bytes.from_hex(p_quad_hex) or stop "pq", 1024, 160) is Ok(pq_img)
  assert pq_img.width == 16 and pq_img.height == 16
  assert close_rgb?(pixel_rgb_at(pq_img, 2, 2), (240, 20, 20), 25)
  assert close_rgb?(pixel_rgb_at(pq_img, 12, 2), (20, 220, 20), 25)
  assert close_rgb?(pixel_rgb_at(pq_img, 2, 12), (20, 40, 240), 25)
  assert close_rgb?(pixel_rgb_at(pq_img, 12, 12), (245, 245, 245), 25)

  # 2. 16x8 two-tone 4:2:2 progressive
  p_two_hex = "ffd8ffe000104a46494600010100000000000000ffdb0043000503040404030504040405050506070c08070707070f0b0b090c110f1212110f111113161c1713141a1511111821181a1d1d1f1f1f13172224221e241c1e1f1effdb0043010505050706070e08080e1e1411141e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1effc20011080008001003012100021101031101ffc4001500010100000000000000000000000000000304ffc4001501010100000000000000000000000000000204ffda000c0301000210031000000168a23fffc40014100100000000000000000000000000000010ffda00080101000105023fffc40018110002030000000000000000000000000000064382c1ffda0008010301013f017286d87fffc40018110002030000000000000000000000000000064381c1ffda0008010201013f015b92b4ffc40014100100000000000000000000000000000010ffda0008010100063f023fffc40014100100000000000000000000000000000010ffda0008010100013f213fffda000c03010002000300000010efffc40014110100000000000000000000000000000000ffda0008010301013f106fffc40014110100000000000000000000000000000000ffda0008010201013f1037ffc40014100100000000000000000000000000000010ffda0008010100013f103fffd9"
  assert decode_jpeg(Bytes.from_hex(p_two_hex) or stop "pt", 1024, 160) is Ok(pt_img)
  assert pt_img.width == 16 and pt_img.height == 8
  assert close_rgb?(pixel_rgb_at(pt_img, 2, 4), (230, 110, 20), 25)
  assert close_rgb?(pixel_rgb_at(pt_img, 12, 4), (20, 160, 180), 25)

  # 3. 20x14 non-MCU-multiple textured progressive with EOBRUN + AC refine
  p_odd_hex = "ffd8ffe000104a46494600010100000000000000ffdb0043000302020302020303030304030304050805050404050a070706080c0a0c0c0b0a0b0b0d0e12100d0e110e0b0b1016101113141515150c0f171816141812141514ffdb00430103040405040509050509140d0b0d1414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414ffc2001108000e001403012200021101031101ffc400160001010100000000000000000000000000070006ffc400160101010100000000000000000000000000050307ffda000c030100021003100000011940dda0d8b189fa0359ffc4001b10000104030000000000000000000000000100040515101434ffda0008010100010502ad76a2e35de8d6bbc45f0004afffc4001e110000050501000000000000000000000000010203061416223252b1ffda0008010301013f0189485dae5e05a9fa9170bbc10fffc400241100000208070000000000000000000000030500010213153141f021425152d1e1f1ffda0008010201013f01303a11d62c579ef5acf3c684d977eae69fffc40020100001030402030000000000000000000001000321021131712434415161ffda0008010100063f02eabc76d994df15e39cb6665755cdd6d995ee6db29bf3246cdd1b0a4fda97ffc4001e1000010402030100000000000000000000010011213141615191a1b1ffda0008010100013f217f9d3e918a47df9db2498a59de7991daa91cf6bd34bec4e45e9158896209257fffda000c03010002000300000010633fffc40019110002030100000000000000000000000001f00071a1f1ffda0008010301013f10d85166ba467fffc4001d110002010403000000000000000000000001112100314151617181ffda0008010201013f100011129380fbd3f0c86b2108d9726f9f5de4cf63ffc4001e1000010305010100000000000000000000010031411121516181a1e1ffda0008010100013f10f08d59cc30256af1d59af0c09557e04503300b2b80fd9a2005755713dde880157c039d101c8a30c05fffd9"
  assert decode_jpeg(Bytes.from_hex(p_odd_hex) or stop "po", 1024, 160) is Ok(po_img)
  assert po_img.width == 20 and po_img.height == 14
  assert close_rgb?(pixel_rgb_at(po_img, 0, 0), (32, 33, 175), 10)
  assert close_rgb?(pixel_rgb_at(po_img, 18, 12), (230, 204, 120), 30)

  # 4. 16x8 grayscale progressive
  p_gray_hex = "ffd8ffe000104a46494600010100000000000000ffdb0043000503040404030504040405050506070c08070707070f0b0b090c110f1212110f111113161c1713141a1511111821181a1d1d1f1f1f13172224221e241c1e1f1effc2000b080008001001011100ffc4001500010100000000000000000000000000000708ffda000801010000000138a23fffc40014100100000000000000000000000000000010ffda00080101000105023fffc40014100100000000000000000000000000000010ffda0008010100063f023fffc40014100100000000000000000000000000000010ffda0008010100013f213fffda0008010100000010ff00ffc40014100100000000000000000000000000000010ffda0008010100013f103fffd9"
  assert decode_jpeg(Bytes.from_hex(p_gray_hex) or stop "pg", 1024, 160) is Ok(pg_img)
  assert pg_img.width == 16 and pg_img.height == 8
  assert close_rgb?(pixel_rgb_at(pg_img, 2, 4), (40, 40, 40), 20)
  assert close_rgb?(pixel_rgb_at(pg_img, 12, 4), (210, 210, 210), 20)
end
