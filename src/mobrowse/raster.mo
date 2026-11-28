## Pure-Mo 2D software rasterizer converting `Paint.DisplayList` frames to RGBA pixel buffers, PNGs, and visual diffs.
module Mobrowse.Raster
expose RasterConfig(..),
RasterImage(..),
PixelDiff(..),
default_config,
mcp_config,
rasterize,
to_png,
to_png_sized,
to_png_base64,
diff_images
use Mobrowse.Css
use Mobrowse.Gzip
use Mobrowse.Layout
use Mobrowse.Paint
use Mobrowse.Png

## Rasterization viewport, scale, and fallback background configuration.
struct RasterConfig
  max_width: Int
  max_height: Int
  scale: Float
  full_page?: Bool
  background_rgba: Int
end

## Rasterized RGBA framebuffer (`width * height * 4` bytes).
struct RasterImage
  width: Int
  height: Int
  rgba: Bytes
end

## Pixel-level comparison summary returned by `diff_images`.
struct PixelDiff
  width: Int
  height: Int
  total_pixels: Int
  diff_pixels: Int
  diff_ratio: Float
  max_channel_diff: Int
end

## Standard desktop screenshot config (`1280x900`, opaque white background).
fn default_config() : RasterConfig
  RasterConfig(
    max_width: 1280,
    max_height: 900,
    scale: 1.0,
    full_page?: false,
    background_rgba: 4294967295
  )
end

## Compact MCP agent screenshot config (`800x600`, opaque white background).
fn mcp_config() : RasterConfig
  RasterConfig(
    max_width: 800,
    max_height: 600,
    scale: 1.0,
    full_page?: false,
    background_rgba: 4294967295
  )
end

zero_byte = 0.to_byte or stop "raster zero_byte"

byte_table = (
  Bytes.from_hex(
    "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"
  ) or
    stop "raster byte_table"
)
  .to_list

# 95-glyph 5x7 ASCII bitmap font (codes 32..126, 7 rows per glyph, bit 4=left .. bit 0=right).
font_5x7 = (
  Bytes.from_hex(
    "00000000000000040404040400040a0a0a000000000a0a1f0a1f0a0a040f140e051e04181902040813030c12140815120d0c04080000000002040808080402080402020204080004150e1504000004041f040400000000000c04080000001f00000000000000000c0c000102040810000e11131519110e040c040404040e0e11010204081f1f02040201110e02060a121f02021f101e0101110e0608101e11110e1f0102040808080e11110e11110e0e11110f01020c000c0c000c0c00000c0c000c04080204081008040200001f001f0000080402010204080e1101020400040e11010d15150e0e1111111f11111e11111e11111e0e11101010110e1c12111111121c1f10101e10101f1f10101e1010100e11101711110f1111111f1111110e04040404040e0702020202120c111214181412111010101010101f111b1515111111111119151311110e11111111110e1e11111e1010100e11111115120d1e11111e1412110f10100e01011e1f0404040404041111111111110e11111111110a041111111515150a11110a040a11111111110a0404041f01020408101f0e08080808080e001008040201000e02020202020e040a11000000000000000000001f0804020000000000000e010f110f1010161911111e00000e1010110e01010d1311110f00000e111f100e0609081c080808000f11110f010e1010161911111104000c0404040e0200060202120c101012141814120c04040404040e00001a151511110000161911111100000e1111110e00001e111e101000000d130f01010000161910101000000e100e011e08081c080809060000111111130d00001111110a040000111115150a0000110a040a11000011110f010e00001f0204081f0204040804040204040404040404080404020404080000000d120000"
  ) or
    stop "raster font_5x7"
).to_list.map(fn(b) b.to_int end)

pow2_5 = [1, 2, 4, 8, 16, 32]

fn to_byte_fast(v: Int) : Byte
  c = if v < 0: 0 else if v > 255: 255 else: v
  byte_table.get(c) or zero_byte
end

fn clamp_i(v: Int, lo: Int, hi: Int) : Int
  if v < lo: lo else if v > hi: hi else: v
end

fn min_i(a: Int, b: Int) : Int
  if a < b: a else: b
end

fn max_i(a: Int, b: Int) : Int
  if a > b: a else: b
end

fn abs_i(v: Int) : Int
  if v < 0: -v else: v
end

fn clamp_f(v: Float, lo: Float, hi: Float) : Float
  if v < lo: lo else if v > hi: hi else: v
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn f_round(v: Float) : Int
  case v.round.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

fn f_floor(v: Float) : Int
  case v.floor.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

fn f_ceil(v: Float) : Int
  case v.ceil.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

fn pack_rgba(r: Int, g: Int, b: Int, a: Int) : Int
  clamp_i(r, 0, 255) * 16777216 +
    clamp_i(g, 0, 255) * 65536 +
    clamp_i(b, 0, 255) * 256 +
    clamp_i(a, 0, 255)
end

fn px_r(p: Int) : Int
  (p / 16777216) % 256
end

fn px_g(p: Int) : Int
  (p / 65536) % 256
end

fn px_b(p: Int) : Int
  (p / 256) % 256
end

fn px_a(p: Int) : Int
  p % 256
end

fn blend_packed(dst: Int, src_r: Int, src_g: Int, src_b: Int, src_a: Int) : Int
  return dst if src_a <= 0
  return pack_rgba(src_r, src_g, src_b, 255) if src_a >= 255 and px_a(dst) >= 255
  da = px_a(dst)
  if src_a >= 255
    return pack_rgba(src_r, src_g, src_b, 255)
  end
  inv = 255 - src_a
  out_a = src_a + (da * inv + 127) / 255
  return 0 if out_a <= 0
  dr = px_r(dst)
  dg = px_g(dst)
  db = px_b(dst)
  if da >= 255
    rr = (src_r * src_a + dr * inv + 127) / 255
    rg = (src_g * src_a + dg * inv + 127) / 255
    rb = (src_b * src_a + db * inv + 127) / 255
    return pack_rgba(rr, rg, rb, 255)
  end
  rr = (src_r * src_a * 255 + dr * da * inv + out_a * 127) / (out_a * 255)
  rg = (src_g * src_a * 255 + dg * da * inv + out_a * 127) / (out_a * 255)
  rb = (src_b * src_a * 255 + db * da * inv + out_a * 127) / (out_a * 255)
  pack_rgba(rr, rg, rb, out_a)
end

fn parse_color_rgba(raw: Text, opacity: Float) : (Int, Int, Int, Int)
  case Css.parse_color(raw)
    Some(c):
      eff_a = clamp_i(f_round(c.a.to_float * clamp_f(opacity, 0.0, 1.0)), 0, 255)
      (c.r, c.g, c.b, eff_a)
    None: (0, 0, 0, 0)
  end
end

fn make_span(val: Int, count: Int) : List(Int)
  return [] if count <= 0
  var chunk = [val]
  while chunk.size * 2 <= count
    chunk = chunk.concat(chunk)
  end
  rem = count - chunk.size
  if rem > 0: chunk.concat(chunk.take(rem)) else: chunk
end

struct ClipBox
  x0: Int
  y0: Int
  x1: Int
  y1: Int
  fx: Float
  fy: Float
  fw: Float
  fh: Float
  radius: Float
end

# Integer fast-path alpha blend when `sa` is already 0..255.
fn blend_packed_const(dst: Int, sr: Int, sg: Int, sb: Int, sa: Int, inv: Int) : Int
  da = px_a(dst)
  if da >= 255
    rr = (sr * sa + px_r(dst) * inv + 127) / 255
    rg = (sg * sa + px_g(dst) * inv + 127) / 255
    rb = (sb * sa + px_b(dst) * inv + 127) / 255
    return pack_rgba(rr, rg, rb, 255)
  end
  out_a = sa + (da * inv + 127) / 255
  return 0 if out_a <= 0
  rr = (sr * sa * 255 + px_r(dst) * da * inv + out_a * 127) / (out_a * 255)
  rg = (sg * sa * 255 + px_g(dst) * da * inv + out_a * 127) / (out_a * 255)
  rb = (sb * sa * 255 + px_b(dst) * da * inv + out_a * 127) / (out_a * 255)
  pack_rgba(rr, rg, rb, out_a)
end

enum FrameRow
  SolidRow(rgba: Int, width: Int)
  PixelRow(pxs: List(Int))
end

fn row_pixels(fr: FrameRow) : List(Int)
  case fr
    SolidRow(rgba: rgba, width: w): make_span(rgba, w)
    PixelRow(pxs: pxs): pxs
  end
end

fn row_in_clip_corner_band?(clip: ClipBox, y: Int) : Bool
  return false if clip.radius <= 0.5
  r = min_f(clip.radius, min_f(clip.fw, clip.fh) * 0.5)
  return false if r <= 0.5
  py = y.to_float + 0.5
  py < clip.fy + r or py > clip.fy + clip.fh - r
end

fn clip_point_alpha(clip: ClipBox, px: Float, py: Float) : Float
  return 1.0 if clip.radius <= 0.5
  r = min_f(clip.radius, min_f(clip.fw, clip.fh) * 0.5)
  return 1.0 if r <= 0.5
  lx = px + 0.5 - clip.fx
  ly = py + 0.5 - clip.fy
  dx = if lx < r: r - lx else if lx > clip.fw - r: lx - (clip.fw - r) else: 0.0
  dy = if ly < r: r - ly else if ly > clip.fh - r: ly - (clip.fh - r) else: 0.0
  return 1.0 if dx == 0.0 or dy == 0.0
  d = (dx * dx + dy * dy).sqrt
  if d <= r - 0.5: 1.0 else if d >= r + 0.5: 0.0 else: r + 0.5 - d
end

fn rounded_rect_cov(rx: Float, ry: Float, rw: Float, rh: Float, rad: Float, px: Int, py: Int) : Float
  lx = px.to_float + 0.5 - rx
  ly = py.to_float + 0.5 - ry
  ax = clamp_f(min_f(lx + 0.5, rw + 0.5 - lx), 0.0, 1.0)
  ay = clamp_f(min_f(ly + 0.5, rh + 0.5 - ly), 0.0, 1.0)
  box_cov_raw = ax * ay
  return 0.0 if box_cov_raw <= 0.0
  box_cov = if box_cov_raw >= 1.0: 1.0 else: f_round(box_cov_raw * 8.0).to_float / 8.0
  return box_cov if rad <= 0.5
  r = min_f(rad, min_f(rw, rh) * 0.5)
  return box_cov if r <= 0.5
  dx = if lx < r: r - lx else if lx > rw - r: lx - (rw - r) else: 0.0
  dy = if ly < r: r - ly else if ly > rh - r: ly - (rh - r) else: 0.0
  return box_cov if dx == 0.0 or dy == 0.0
  d = (dx * dx + dy * dy).sqrt
  if d <= r - 0.5: 1.0 else if d >= r + 0.5: 0.0 else: f_round((r + 0.5 - d) * 8.0).to_float / 8.0
end

# Fast span fill: keeps full-width solid fills O(1), partial opaque fills O(log w), translucent O(x1-x0).
fn fill_row_span(
  rows0: List(FrameRow),
  y: Int,
  x0: Int,
  x1: Int,
  cr: Int,
  cg: Int,
  cb: Int,
  ca: Int,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if x0 >= x1 or ca <= 0
  fr = rows0.get(y) or SolidRow(rgba: 0, width: 0)
  corner_band? = row_in_clip_corner_band?(clip, y)
  packed_src = pack_rgba(cr, cg, cb, 255)
  case fr
    SolidRow(rgba: dst_px, width: row_w):
      if ca >= 255 and not corner_band?
        if x0 == 0 and x1 == row_w
          return rows0.set(y, SolidRow(rgba: packed_src, width: row_w)) or rows0
        end
        out_row = make_span(dst_px, x0).concat(make_span(packed_src, x1 - x0)).concat(
          make_span(dst_px, row_w - x1)
        )
        return rows0.set(y, PixelRow(pxs: out_row)) or rows0
      end
      if not corner_band?
        blended_c = blend_packed_const(dst_px, cr, cg, cb, ca, 255 - ca)
        if x0 == 0 and x1 == row_w
          return rows0.set(y, SolidRow(rgba: blended_c, width: row_w)) or rows0
        end
        out_row = make_span(dst_px, x0).concat(make_span(blended_c, x1 - x0)).concat(
          make_span(dst_px, row_w - x1)
        )
        return rows0.set(y, PixelRow(pxs: out_row)) or rows0
      end
    PixelRow(pxs: _): Unit
  end
  row = row_pixels(fr)
  if ca >= 255 and not corner_band?
    span = make_span(packed_src, x1 - x0)
    new_row = if x0 == 0 and x1 == row.size
      span
    else
      row.take(x0).concat(span).concat(row.drop(x1))
    end
    return rows0.set(y, PixelRow(pxs: new_row)) or rows0
  end
  mid = row.drop(x0).take(x1 - x0)
  var out_seg = []
  if not corner_band?
    inv = 255 - ca
    var has_last? = false
    var last_dst = 0
    var last_out = 0
    for dst in mid
      out_px = if has_last? and dst == last_dst
        last_out
      else
        o = blend_packed_const(dst, cr, cg, cb, ca, inv)
        has_last? = true
        last_dst = dst
        last_out = o
        o
      end
      out_seg = out_seg.append(out_px)
    end
  else
    var x = x0
    for dst in mid
      eff_a = f_round(ca.to_float * clip_point_alpha(clip, x.to_float, y.to_float))
      out_seg = out_seg.append(blend_packed(dst, cr, cg, cb, eff_a))
      x += 1
    end
  end
  rows0.set(y, PixelRow(pxs: row.take(x0).concat(out_seg).concat(row.drop(x1)))) or rows0
end

fn raster_fill_rect(
  rows0: List(FrameRow),
  rx: Float,
  ry: Float,
  rw: Float,
  rh: Float,
  rad: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if rw <= 0.0 or rh <= 0.0
  x0 = max_i(clip.x0, f_floor(rx))
  x1 = min_i(clip.x1, f_ceil(rx + rw))
  y0 = max_i(clip.y0, f_floor(ry))
  y1 = min_i(clip.y1, f_ceil(ry + rh))
  return rows0 if x0 >= x1 or y0 >= y1
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  r_eff = min_f(max_f(rad, 0.0), min_f(rw, rh) * 0.5)
  var rows = rows0
  if r_eff <= 0.5
    var y = y0
    while y < y1
      rows = fill_row_span(rows, y, x0, x1, cr, cg, cb, ca, clip)
      y += 1
    end
    return rows
  end
  band_y0 = clamp_i(f_ceil(ry + r_eff), y0, y1)
  band_y1 = clamp_i(f_floor(ry + rh - r_eff), band_y0, y1)
  lx1 = clamp_i(f_ceil(rx + r_eff), x0, x1)
  rx0 = clamp_i(f_floor(rx + rw - r_eff), lx1, x1)
  var y = y0
  while y < y1
    if y >= band_y0 and y < band_y1
      rows = fill_row_span(rows, y, x0, x1, cr, cg, cb, ca, clip)
    else
      if lx1 < rx0
        rows = fill_row_span(rows, y, lx1, rx0, cr, cg, cb, ca, clip)
      end
      if x0 < lx1 or rx0 < x1
        corner_c? = row_in_clip_corner_band?(clip, y)
        var row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
        var changed? = false
        var x = x0
        while x < lx1
          cov = rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y)
          cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
          pa = f_round(ca.to_float * cov_c)
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        x = rx0
        while x < x1
          cov = rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y)
          cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
          pa = f_round(ca.to_float * cov_c)
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        if changed?
          rows = rows.set(y, PixelRow(pxs: row)) or rows
        end
      end
    end
    y += 1
  end
  rows
end

fn raster_stroke_rect(
  rows0: List(FrameRow),
  rx: Float,
  ry: Float,
  rw: Float,
  rh: Float,
  lw: Float,
  rad: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if rw <= 0.0 or rh <= 0.0 or lw <= 0.0
  x0 = max_i(clip.x0, f_floor(rx))
  x1 = min_i(clip.x1, f_ceil(rx + rw))
  y0 = max_i(clip.y0, f_floor(ry))
  y1 = min_i(clip.y1, f_ceil(ry + rh))
  return rows0 if x0 >= x1 or y0 >= y1
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  r_eff = min_f(max_f(rad, 0.0), min_f(rw, rh) * 0.5)
  if r_eff <= 0.5
    var rows = raster_fill_rect(rows0, rx, ry, rw, min_f(lw, rh), 0.0, color, opacity, clip)
    bot_y = ry + rh - lw
    if bot_y > ry
      rows = raster_fill_rect(rows, rx, bot_y, rw, min_f(lw, rh), 0.0, color, opacity, clip)
    end
    mid_h = rh - 2.0 * lw
    if mid_h > 0.0
      rows = raster_fill_rect(rows, rx, ry + lw, min_f(lw, rw), mid_h, 0.0, color, opacity, clip)
      right_x = rx + rw - lw
      if right_x > rx
        rows = raster_fill_rect(
          rows,
          right_x,
          ry + lw,
          min_f(lw, rw),
          mid_h,
          0.0,
          color,
          opacity,
          clip
        )
      end
    end
    return rows
  end
  inner_r = max_f(0.0, r_eff - lw)
  hollow? = rw > 2.0 * lw and rh > 2.0 * lw
  edge_m = max_f(r_eff, lw)
  band_y0 = clamp_i(f_ceil(ry + edge_m), y0, y1)
  band_y1 = clamp_i(f_floor(ry + rh - edge_m), band_y0, y1)
  left_x1 = clamp_i(f_ceil(rx + lw), x0, x1)
  right_x0 = clamp_i(f_floor(rx + rw - lw), left_x1, x1)
  in_lx = clamp_i(f_ceil(rx + edge_m), x0, x1)
  in_rx = clamp_i(f_floor(rx + rw - edge_m), in_lx, x1)
  in_top_y = f_ceil(ry + lw)
  in_bot_y = f_floor(ry + rh - lw)
  var rows = rows0
  var y = y0
  while y < y1
    corner_c? = row_in_clip_corner_band?(clip, y)
    if hollow? and y >= band_y0 and y < band_y1 and not corner_c?
      rows = fill_row_span(rows, y, x0, left_x1, cr, cg, cb, ca, clip)
      rows = fill_row_span(rows, y, right_x0, x1, cr, cg, cb, ca, clip)
    else
      if hollow? and in_lx < in_rx and not corner_c?
        if y < in_top_y or y >= in_bot_y
          cov_m = max_f(
            0.0,
            rounded_rect_cov(rx, ry, rw, rh, r_eff, in_lx, y) -
              rounded_rect_cov(rx + lw, ry + lw, rw - 2.0 * lw, rh - 2.0 * lw, inner_r, in_lx, y)
          )
          pa_m = f_round(ca.to_float * cov_m)
          if pa_m > 0
            rows = fill_row_span(rows, y, in_lx, in_rx, cr, cg, cb, pa_m, clip)
          end
        end
        if x0 < in_lx or in_rx < x1
          var row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
          var changed? = false
          var x = x0
          while x < in_lx
            outer_cov = rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y)
            inner_cov = rounded_rect_cov(
              rx + lw,
              ry + lw,
              rw - 2.0 * lw,
              rh - 2.0 * lw,
              inner_r,
              x,
              y
            )
            pa = f_round(ca.to_float * max_f(0.0, outer_cov - inner_cov))
            if pa > 0
              dst = row.get(x) or 0
              row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
              changed? = true
            end
            x += 1
          end
          x = in_rx
          while x < x1
            outer_cov = rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y)
            inner_cov = rounded_rect_cov(
              rx + lw,
              ry + lw,
              rw - 2.0 * lw,
              rh - 2.0 * lw,
              inner_r,
              x,
              y
            )
            pa = f_round(ca.to_float * max_f(0.0, outer_cov - inner_cov))
            if pa > 0
              dst = row.get(x) or 0
              row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
              changed? = true
            end
            x += 1
          end
          if changed?
            rows = rows.set(y, PixelRow(pxs: row)) or rows
          end
        end
      else
        row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
        mid = row.drop(x0).take(x1 - x0)
        var seg = []
        var x = x0
        for dst in mid
          outer_cov = rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y)
          inner_cov = if hollow?
            rounded_rect_cov(rx + lw, ry + lw, rw - 2.0 * lw, rh - 2.0 * lw, inner_r, x, y)
          else
            0.0
          end
          cov = max_f(0.0, outer_cov - inner_cov)
          cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
          pa = f_round(ca.to_float * cov_c)
          seg = seg.append(if pa > 0: blend_packed(dst, cr, cg, cb, pa) else: dst)
          x += 1
        end
        rows = rows.set(y, PixelRow(pxs: row.take(x0).concat(seg).concat(row.drop(x1)))) or rows
      end
    end
    y += 1
  end
  rows
end

fn sin_rad(x0: Float) : Float
  two_pi = 6.283185307179586
  pi = 3.141592653589793
  var x = x0
  while x > pi
    x -= two_pi
  end
  while x < -pi
    x += two_pi
  end
  x2 = x * x
  x * (1.0 - x2 / 6.0 * (1.0 - x2 / 20.0 * (1.0 - x2 / 42.0 * (1.0 - x2 / 72.0))))
end

fn eval_gradient_stop(stops: List((Float, (Int, Int, Int, Int))), t0: Float) : (Int, Int, Int, Int)
  return (0, 0, 0, 0) if stops.empty?
  t = clamp_f(t0, 0.0, 1.0)
  first_s = stops.first or (0.0, (0, 0, 0, 0))
  return first_s.1 if t <= first_s.0 or stops.size == 1
  var prev = first_s
  for cur in stops.drop(1)
    if t <= cur.0
      span = cur.0 - prev.0
      return cur.1 if span <= 0.00001
      u = (t - prev.0) / span
      (r0, g0, b0, a0) = prev.1
      (r1, g1, b1, a1) = cur.1
      return (
        f_round(r0.to_float + (r1 - r0).to_float * u),
        f_round(g0.to_float + (g1 - g0).to_float * u),
        f_round(b0.to_float + (b1 - b0).to_float * u),
        f_round(a0.to_float + (a1 - a0).to_float * u)
      )
    end
    prev = cur
  end
  (stops.last or first_s).1
end

fn raster_fill_linear_gradient(
  rows0: List(FrameRow),
  rx: Float,
  ry: Float,
  rw: Float,
  rh: Float,
  rad: Float,
  angle_deg: Float,
  stops_raw: List((Float, Text)),
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if rw <= 0.0 or rh <= 0.0 or stops_raw.empty?
  x0 = max_i(clip.x0, f_floor(rx))
  x1 = min_i(clip.x1, f_ceil(rx + rw))
  y0 = max_i(clip.y0, f_floor(ry))
  y1 = min_i(clip.y1, f_ceil(ry + rh))
  return rows0 if x0 >= x1 or y0 >= y1
  var stops = []
  for (pos, col_s) in stops_raw
    stops = stops.append((pos, parse_color_rgba(col_s, opacity)))
  end
  var lut = []
  var lut_packed = []
  var all_opaque? = true
  var li = 0
  while li < 32
    (lr, lg, lb, la) = eval_gradient_stop(stops, li.to_float / 31.0)
    lut = lut.append((lr, lg, lb, la))
    if la < 255
      all_opaque? = false
    end
    lut_packed = lut_packed.append(pack_rgba(lr, lg, lb, 255))
    li += 1
  end
  theta = angle_deg * 0.017453292519943295
  gx = sin_rad(theta)
  gy = -sin_rad(theta + 1.5707963267948966)
  cx = rx + rw * 0.5
  cy = ry + rh * 0.5
  half_len = max_f(
    0.5,
    (if gx < 0.0: -gx else: gx) * rw * 0.5 + (if gy < 0.0: -gy else: gy) * rh * 0.5
  )
  scale_t = 31.0 / (2.0 * half_len)
  dt_fp = f_round(gx * scale_t * 65536.0)
  r_eff = min_f(max_f(rad, 0.0), min_f(rw, rh) * 0.5)
  rounded? = r_eff > 0.5
  band_y0 = if rounded?: clamp_i(f_ceil(ry + r_eff), y0, y1) else: y0
  band_y1 = if rounded?: clamp_i(f_floor(ry + rh - r_eff), band_y0, y1) else: y1
  lx1 = if rounded?: clamp_i(f_ceil(rx + r_eff), x0, x1) else: x0
  rx0 = if rounded?: clamp_i(f_floor(rx + rw - r_eff), lx1, x1) else: x1
  lut_end_fp = 31 * 65536
  var rows = rows0
  var y = y0
  while y < y1
    corner_c? = row_in_clip_corner_band?(clip, y)
    dy = y.to_float + 0.5 - cy
    t0_f = (0.5 + ((x0.to_float + 0.5 - cx) * gx + dy * gy) / (2.0 * half_len)) * 31.0
    var t_fp = f_round(t0_f * 65536.0)
    mid_row? = y >= band_y0 and y < band_y1 and not corner_c?
    if mid_row? and dt_fp == 0
      idx = clamp_i(t_fp / 65536, 0, 31)
      (sr, sg, sb, sa) = lut.get(idx) or (0, 0, 0, 0)
      rows = fill_row_span(rows, y, x0, x1, sr, sg, sb, sa, clip)
    else if mid_row? and all_opaque?
      fr = rows.get(y) or SolidRow(rgba: 0, width: 0)
      row_w = case fr
        SolidRow(rgba: _, width: w): w
        PixelRow(pxs: p): p.size
      end
      var seg = []
      var x = x0
      if dt_fp > 0
        while x < x1
          if t_fp < 0
            cnt = min_i(x1 - x, (-t_fp + dt_fp - 1) / dt_fp)
            seg = seg.concat(make_span(lut_packed.get(0) or 0, cnt))
            t_fp += cnt * dt_fp
            x += cnt
          else if t_fp >= lut_end_fp
            seg = seg.concat(make_span(lut_packed.get(31) or 0, x1 - x))
            break
          else
            idx = t_fp / 65536
            cnt = max_i(1, min_i(x1 - x, ((idx + 1) * 65536 - t_fp + dt_fp - 1) / dt_fp))
            seg = seg.concat(make_span(lut_packed.get(idx) or 0, cnt))
            t_fp += cnt * dt_fp
            x += cnt
          end
        end
      else
        neg_dt = -dt_fp
        while x < x1
          if t_fp >= lut_end_fp
            cnt = min_i(x1 - x, (t_fp - lut_end_fp) / neg_dt + 1)
            seg = seg.concat(make_span(lut_packed.get(31) or 0, cnt))
            t_fp += cnt * dt_fp
            x += cnt
          else if t_fp < 0
            seg = seg.concat(make_span(lut_packed.get(0) or 0, x1 - x))
            break
          else
            idx = t_fp / 65536
            cnt = max_i(1, min_i(x1 - x, (t_fp - idx * 65536) / neg_dt + 1))
            seg = seg.concat(make_span(lut_packed.get(idx) or 0, cnt))
            t_fp += cnt * dt_fp
            x += cnt
          end
        end
      end
      new_pxs = if x0 == 0 and x1 == row_w
        seg
      else
        row = row_pixels(fr)
        row.take(x0).concat(seg).concat(row.drop(x1))
      end
      rows = rows.set(y, PixelRow(pxs: new_pxs)) or rows
    else
      row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
      mid = row.drop(x0).take(x1 - x0)
      var seg = []
      var x = x0
      for dst in mid
        idx = clamp_i(t_fp / 65536, 0, 31)
        (sr, sg, sb, sa) = lut.get(idx) or (0, 0, 0, 0)
        t_fp += dt_fp
        edge_px? = (rounded? and (y < band_y0 or y >= band_y1) and (x < lx1 or x >= rx0))
        out_px = if not edge_px? and not corner_c?
          if sa >= 255
            lut_packed.get(idx) or pack_rgba(sr, sg, sb, 255)
          else
            blend_packed(dst, sr, sg, sb, sa)
          end
        else
          cov = if edge_px?: rounded_rect_cov(rx, ry, rw, rh, r_eff, x, y) else: 1.0
          cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
          pa = f_round(sa.to_float * cov_c)
          if pa > 0: blend_packed(dst, sr, sg, sb, pa) else: dst
        end
        seg = seg.append(out_px)
        x += 1
      end
      rows = rows.set(y, PixelRow(pxs: row.take(x0).concat(seg).concat(row.drop(x1)))) or rows
    end
    y += 1
  end
  rows
end

fn shadow_edge_pa(dist: Float, pad: Float, ca: Int) : Int
  return ca if dist <= 0.0
  return 0 if dist >= pad
  u = 1.0 - dist / pad
  q = f_round(u * u * 8.0).to_float / 8.0
  f_round(ca.to_float * q)
end

fn raster_box_shadow(
  rows0: List(FrameRow),
  rx: Float,
  ry: Float,
  rw: Float,
  rh: Float,
  rad: Float,
  dx: Float,
  dy: Float,
  blur: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if rw <= 0.0 or rh <= 0.0
  sx = rx + dx
  sy = ry + dy
  if blur <= 0.5
    return raster_fill_rect(rows0, sx, sy, rw, rh, rad, color, opacity, clip)
  end
  pad = min_f(blur, 24.0)
  bx0 = max_i(clip.x0, f_floor(sx - pad))
  bx1 = min_i(clip.x1, f_ceil(sx + rw + pad))
  by0 = max_i(clip.y0, f_floor(sy - pad))
  by1 = min_i(clip.y1, f_ceil(sy + rh + pad))
  return rows0 if bx0 >= bx1 or by0 >= by1
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  in_x0 = clamp_i(f_ceil(sx), bx0, bx1)
  in_x1 = clamp_i(f_floor(sx + rw), in_x0, bx1)
  in_y0 = clamp_i(f_ceil(sy), by0, by1)
  in_y1 = clamp_i(f_floor(sy + rh), in_y0, by1)
  var left_pa = []
  var lx = bx0
  while lx < in_x0
    ox = sx - (lx.to_float + 0.5)
    left_pa = left_pa.append(shadow_edge_pa(if ox > 0.0: ox else: 0.0, pad, ca))
    lx += 1
  end
  var right_pa = []
  var rxi = in_x1
  while rxi < bx1
    ox = (rxi.to_float + 0.5) - (sx + rw)
    right_pa = right_pa.append(shadow_edge_pa(if ox > 0.0: ox else: 0.0, pad, ca))
    rxi += 1
  end
  var rows = rows0
  var y = by0
  while y < by1
    corner_c? = row_in_clip_corner_band?(clip, y)
    if not corner_c? and y >= in_y0 and y < in_y1
      if in_x0 < in_x1
        rows = fill_row_span(rows, y, in_x0, in_x1, cr, cg, cb, ca, clip)
      end
      if bx0 < in_x0 or in_x1 < bx1
        var row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
        var changed? = false
        var x = bx0
        while x < in_x0
          pa = left_pa.get(x - bx0) or 0
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        x = in_x1
        while x < bx1
          pa = right_pa.get(x - in_x1) or 0
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        if changed?
          rows = rows.set(y, PixelRow(pxs: row)) or rows
        end
      end
    else if not corner_c?
      py = y.to_float + 0.5
      oy = if py < sy: sy - py else if py > sy + rh: py - (sy + rh) else: 0.0
      mid_pa = shadow_edge_pa(oy, pad, ca)
      if mid_pa > 0 and in_x0 < in_x1
        rows = fill_row_span(rows, y, in_x0, in_x1, cr, cg, cb, mid_pa, clip)
      end
      if bx0 < in_x0 or in_x1 < bx1
        var row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
        var changed? = false
        oy2 = oy * oy
        var x = bx0
        while x < in_x0
          px = x.to_float + 0.5
          ox = max_f(0.0, sx - px)
          pa = shadow_edge_pa((ox * ox + oy2).sqrt, pad, ca)
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        x = in_x1
        while x < bx1
          px = x.to_float + 0.5
          ox = max_f(0.0, px - (sx + rw))
          pa = shadow_edge_pa((ox * ox + oy2).sqrt, pad, ca)
          if pa > 0
            dst = row.get(x) or 0
            row = row.set(x, blend_packed(dst, cr, cg, cb, pa)) or row
            changed? = true
          end
          x += 1
        end
        if changed?
          rows = rows.set(y, PixelRow(pxs: row)) or rows
        end
      end
    else
      row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
      mid = row.drop(bx0).take(bx1 - bx0)
      var seg = []
      var x = bx0
      py = y.to_float + 0.5
      oy = if py < sy: sy - py else if py > sy + rh: py - (sy + rh) else: 0.0
      for dst in mid
        px = x.to_float + 0.5
        ox = if px < sx: sx - px else if px > sx + rw: px - (sx + rw) else: 0.0
        dist = (ox * ox + oy * oy).sqrt
        falloff = if dist <= 0.0
          1.0
        else if dist >= pad
          0.0
        else
          u = 1.0 - dist / pad
          u * u
        end
        cov_c = falloff * clip_point_alpha(clip, px, py)
        pa = f_round(ca.to_float * cov_c)
        seg = seg.append(if pa > 0: blend_packed(dst, cr, cg, cb, pa) else: dst)
        x += 1
      end
      rows = rows.set(y, PixelRow(pxs: row.take(bx0).concat(seg).concat(row.drop(bx1)))) or rows
    end
    y += 1
  end
  rows
end

fn raster_fill_circle(
  rows0: List(FrameRow),
  cx: Float,
  cy: Float,
  r: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if r <= 0.0
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  x0 = max_i(clip.x0, f_floor(cx - r - 1.0))
  x1 = min_i(clip.x1, f_ceil(cx + r + 1.0))
  y0 = max_i(clip.y0, f_floor(cy - r - 1.0))
  y1 = min_i(clip.y1, f_ceil(cy + r + 1.0))
  return rows0 if x0 >= x1 or y0 >= y1
  var rows = rows0
  var y = y0
  while y < y1
    row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
    corner_c? = row_in_clip_corner_band?(clip, y)
    mid = row.drop(x0).take(x1 - x0)
    dy = y.to_float + 0.5 - cy
    var seg = []
    var x = x0
    for dst in mid
      dx = x.to_float + 0.5 - cx
      d = (dx * dx + dy * dy).sqrt
      cov = if d <= r - 0.5: 1.0 else if d >= r + 0.5: 0.0 else: r + 0.5 - d
      cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
      seg = seg.append(blend_packed(dst, cr, cg, cb, f_round(ca.to_float * cov_c)))
      x += 1
    end
    rows = rows.set(y, PixelRow(pxs: row.take(x0).concat(seg).concat(row.drop(x1)))) or rows
    y += 1
  end
  rows
end

fn raster_stroke_circle(
  rows0: List(FrameRow),
  cx: Float,
  cy: Float,
  r: Float,
  lw: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if r <= 0.0 or lw <= 0.0
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  half_lw = lw * 0.5
  outer_r = r + half_lw
  inner_r = max_f(0.0, r - half_lw)
  x0 = max_i(clip.x0, f_floor(cx - outer_r - 1.0))
  x1 = min_i(clip.x1, f_ceil(cx + outer_r + 1.0))
  y0 = max_i(clip.y0, f_floor(cy - outer_r - 1.0))
  y1 = min_i(clip.y1, f_ceil(cy + outer_r + 1.0))
  return rows0 if x0 >= x1 or y0 >= y1
  var rows = rows0
  var y = y0
  while y < y1
    row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
    corner_c? = row_in_clip_corner_band?(clip, y)
    mid = row.drop(x0).take(x1 - x0)
    dy = y.to_float + 0.5 - cy
    var seg = []
    var x = x0
    for dst in mid
      dx = x.to_float + 0.5 - cx
      d = (dx * dx + dy * dy).sqrt
      c_out = if d <= outer_r - 0.5: 1.0 else if d >= outer_r + 0.5: 0.0 else: outer_r + 0.5 - d
      c_in = if inner_r <= 0.0
        0.0
      else if d <= inner_r - 0.5
        1.0
      else if d >= inner_r + 0.5
        0.0
      else
        inner_r + 0.5 - d
      end
      cov = max_f(0.0, c_out - c_in)
      cov_c = if corner_c?: cov * clip_point_alpha(clip, x.to_float, y.to_float) else: cov
      seg = seg.append(blend_packed(dst, cr, cg, cb, f_round(ca.to_float * cov_c)))
      x += 1
    end
    rows = rows.set(y, PixelRow(pxs: row.take(x0).concat(seg).concat(row.drop(x1)))) or rows
    y += 1
  end
  rows
end

fn raster_draw_line(
  rows0: List(FrameRow),
  x1: Float,
  y1: Float,
  x2: Float,
  y2: Float,
  lw: Float,
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if lw <= 0.0
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  half_lw = max_f(0.5, lw * 0.5)
  pad = half_lw + 1.0
  bx0 = max_i(clip.x0, f_floor(min_f(x1, x2) - pad))
  bx1 = min_i(clip.x1, f_ceil(max_f(x1, x2) + pad))
  by0 = max_i(clip.y0, f_floor(min_f(y1, y2) - pad))
  by1 = min_i(clip.y1, f_ceil(max_f(y1, y2) + pad))
  return rows0 if bx0 >= bx1 or by0 >= by1
  vx = x2 - x1
  vy = y2 - y1
  len2 = vx * vx + vy * vy
  var rows = rows0
  var y = by0
  while y < by1
    row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
    corner_c? = row_in_clip_corner_band?(clip, y)
    mid = row.drop(bx0).take(bx1 - bx0)
    py = y.to_float + 0.5
    var seg = []
    var x = bx0
    for dst in mid
      px = x.to_float + 0.5
      t = if len2 <= 0.0001: 0.0 else: clamp_f(((px - x1) * vx + (py - y1) * vy) / len2, 0.0, 1.0)
      dx = px - (x1 + t * vx)
      dy = py - (y1 + t * vy)
      d = (dx * dx + dy * dy).sqrt
      cov = if d <= half_lw - 0.5: 1.0 else if d >= half_lw + 0.5: 0.0 else: half_lw + 0.5 - d
      cov_c = if corner_c?: cov * clip_point_alpha(clip, px, py) else: cov
      seg = seg.append(blend_packed(dst, cr, cg, cb, f_round(ca.to_float * cov_c)))
      x += 1
    end
    rows = rows.set(y, PixelRow(pxs: row.take(bx0).concat(seg).concat(row.drop(bx1)))) or rows
    y += 1
  end
  rows
end

fn raster_fill_polygon(
  rows0: List(FrameRow),
  points: List((Float, Float)),
  color: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if points.size < 3
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  p0 = points.first or (0.0, 0.0)
  var min_y = p0.1
  var max_y = p0.1
  for (_, py) in points
    if py < min_y
      min_y = py
    end
    if py > max_y
      max_y = py
    end
  end
  y0 = max_i(clip.y0, f_floor(min_y))
  y1 = min_i(clip.y1, f_ceil(max_y))
  n = points.size
  var rows = rows0
  var y = y0
  while y < y1
    sy = y.to_float + 0.5
    var xs = []
    var i = 0
    while i < n
      (ax, ay) = points.get(i) or p0
      (bx, by) = points.get((i + 1) % n) or p0
      if (ay <= sy and by > sy) or (by <= sy and ay > sy)
        ix = ax + (sy - ay) * (bx - ax) / (by - ay)
        xs = xs.append(ix)
      end
      i += 1
    end
    sorted_xs = xs.sort
    var j = 0
    while j + 1 < sorted_xs.size
      sx0 = max_i(clip.x0, f_ceil((sorted_xs.get(j) or 0.0) - 0.5))
      sx1 = min_i(clip.x1, f_floor((sorted_xs.get(j + 1) or 0.0) + 0.5))
      if sx0 < sx1
        rows = fill_row_span(rows, y, sx0, sx1, cr, cg, cb, ca, clip)
      end
      j += 2
    end
    y += 1
  end
  rows
end

fn raster_draw_polyline(
  rows0: List(FrameRow),
  points: List((Float, Float)),
  fill_color: Option(Text),
  stroke_color: Option(Text),
  lw: Float,
  closed?: Bool,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  var rows = case fill_color
    Some(fc): raster_fill_polygon(rows0, points, fc, opacity, clip)
    None: rows0
  end
  if stroke_color is Some(sc) and points.size >= 2
    var i = 0
    while i + 1 < points.size
      (ax, ay) = points.get(i) or (0.0, 0.0)
      (bx, by) = points.get(i + 1) or (0.0, 0.0)
      rows = raster_draw_line(rows, ax, ay, bx, by, lw, sc, opacity, clip)
      i += 1
    end
    if closed? and points.size >= 3
      (ax, ay) = points.last or (0.0, 0.0)
      (bx, by) = points.first or (0.0, 0.0)
      rows = raster_draw_line(rows, ax, ay, bx, by, lw, sc, opacity, clip)
    end
  end
  rows
end

fn raster_draw_image(
  rows0: List(FrameRow),
  dx: Float,
  dy: Float,
  dw: Float,
  dh: Float,
  img_w: Int,
  img_h: Int,
  rgba_b64: Text,
  alt: Text,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if dw <= 0.0 or dh <= 0.0
  raw = case Png.base64_to_bytes(rgba_b64)
    Some(b) if img_w > 0 and img_h > 0 and b.size >= img_w * img_h * 4: b
    Some(_) | None:
      _ = alt
      return raster_fill_rect(rows0, dx, dy, dw, dh, 0.0, "#f1f5f9", opacity, clip)
  end
  x0 = max_i(clip.x0, f_floor(dx))
  x1 = min_i(clip.x1, f_ceil(dx + dw))
  y0 = max_i(clip.y0, f_floor(dy))
  y1 = min_i(clip.y1, f_ceil(dy + dh))
  return rows0 if x0 >= x1 or y0 >= y1
  op = clamp_f(opacity, 0.0, 1.0)
  var rows = rows0
  var y = y0
  while y < y1
    sy = clamp_i(f_floor(((y.to_float + 0.5 - dy) * img_h.to_float) / dh), 0, img_h - 1)
    row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
    corner_c? = row_in_clip_corner_band?(clip, y)
    mid = row.drop(x0).take(x1 - x0)
    var seg = []
    var x = x0
    for dst in mid
      sx = clamp_i(f_floor(((x.to_float + 0.5 - dx) * img_w.to_float) / dw), 0, img_w - 1)
      off = (sy * img_w + sx) * 4
      sr = (raw.get(off) or zero_byte).to_int
      sg = (raw.get(off + 1) or zero_byte).to_int
      sb = (raw.get(off + 2) or zero_byte).to_int
      sa0 = (raw.get(off + 3) or zero_byte).to_int
      sa = if corner_c?
        f_round(sa0.to_float * op * clip_point_alpha(clip, x.to_float, y.to_float))
      else if op >= 0.999
        sa0
      else
        f_round(sa0.to_float * op)
      end
      seg = seg.append(blend_packed(dst, sr, sg, sb, sa))
      x += 1
    end
    rows = rows.set(y, PixelRow(pxs: row.take(x0).concat(seg).concat(row.drop(x1)))) or rows
    y += 1
  end
  rows
end

fn build_ascii_glyph_rows() : List(List(Int))
  var all = []
  var c = 32
  while c <= 126
    off = (c - 32) * 7
    all = all.append([
      font_5x7.get(off) or 0,
      font_5x7.get(off + 1) or 0,
      font_5x7.get(off + 2) or 0,
      font_5x7.get(off + 3) or 0,
      font_5x7.get(off + 4) or 0,
      font_5x7.get(off + 5) or 0,
      font_5x7.get(off + 6) or 0
    ])
    c += 1
  end
  all
end

ascii_glyph_rows = build_ascii_glyph_rows()

fn build_ascii_adv_em() : List(Float)
  var all = []
  var c = 32
  while c <= 126
    all = all.append(Layout.char_advance_em(c, false, false))
    c += 1
  end
  all
end

ascii_adv_em = build_ascii_adv_em()

# Lookup 7 row masks for one Unicode codepoint (ASCII 32..126 + key UI punctuation).
fn glyph_rows_for_code(cp: Int) : List(Int)
  if cp >= 32 and cp <= 126
    return ascii_glyph_rows.get(cp - 32) or []
  end
  case cp
    8226: [0, 0, 14, 14, 14, 0, 0]
    8211 | 8212: [0, 0, 0, 31, 0, 0, 0]
    8230: [0, 0, 0, 0, 0, 21, 0]
    9654: [16, 24, 28, 30, 28, 24, 16]
    9660: [0, 31, 14, 4, 0, 0, 0]
    8216 | 8217: [0, 4, 4, 8, 0, 0, 0]
    8220 | 8221: [0, 10, 10, 0, 0, 0, 0]
    _: [31, 17, 17, 17, 17, 17, 31]
  end
end

fn utf8_codepoints(s: Text) : List(Int)
  bs = s.bytes
  n = bs.size
  var out = []
  var i = 0
  while i < n
    b0 = (bs.get(i) or zero_byte).to_int
    if b0 < 128
      out = out.append(b0)
      i += 1
    else if b0 >= 192 and b0 < 224 and i + 1 < n
      b1 = (bs.get(i + 1) or zero_byte).to_int
      out = out.append((b0 % 32) * 64 + (b1 % 64))
      i += 2
    else if b0 >= 224 and b0 < 240 and i + 2 < n
      b1 = (bs.get(i + 1) or zero_byte).to_int
      b2 = (bs.get(i + 2) or zero_byte).to_int
      out = out.append((b0 % 16) * 4096 + (b1 % 64) * 64 + (b2 % 64))
      i += 3
    else if b0 >= 240 and b0 < 248 and i + 3 < n
      b1 = (bs.get(i + 1) or zero_byte).to_int
      b2 = (bs.get(i + 2) or zero_byte).to_int
      b3 = (bs.get(i + 3) or zero_byte).to_int
      out = out.append((b0 % 8) * 262144 + (b1 % 64) * 4096 + (b2 % 64) * 64 + (b3 % 64))
      i += 4
    else
      out = out.append(63)
      i += 1
    end
  end
  out
end

fn build_mask_spans_5() : List(List((Int, Int)))
  p2 = pow2_5
  var all = []
  var m = 0
  while m < 32
    var spans = []
    var in_run? = false
    var run_start = 0
    var c = 0
    while c < 5
      lit? = ((m / (p2.get(4 - c) or 1)) % 2) == 1
      if lit?
        if not in_run?
          in_run? = true
          run_start = c
        end
      else if in_run?
        spans = spans.append((run_start, c))
        in_run? = false
      end
      c += 1
    end
    if in_run?
      spans = spans.append((run_start, 5))
    end
    all = all.append(spans)
    m += 1
  end
  all
end

mask_spans_5 = build_mask_spans_5()

fn raster_draw_text(
  rows0: List(FrameRow),
  tx: Float,
  ty: Float,
  text: Text,
  color: Text,
  font_size: Float,
  bold?: Bool,
  italic?: Bool,
  monospace?: Bool,
  underline?: Bool,
  opacity: Float,
  clip: ClipBox
) : List(FrameRow)
  return rows0 if text.empty? or font_size <= 0.0
  gy_top = ty + font_size * 0.14
  gh = max_f(5.0, font_size * 0.72)
  # Early vertical clip cull before parsing color or iterating glyphs
  return rows0 if f_floor(gy_top) >= clip.y1 or f_ceil(gy_top + max_f(gh, font_size)) <= clip.y0
  (cr, cg, cb, ca) = parse_color_rgba(color, opacity)
  return rows0 if ca <= 0
  adv_scale = font_size * (if bold?: 1.06 else: 1.0)
  mono_adv = font_size * 0.60
  ag_tbl = ascii_glyph_rows
  adv_tbl = ascii_adv_em
  var glyphs = []
  var cx = tx
  if text.byte_count == text.char_count
    bs = text.bytes
    n_b = bs.size
    var bi = 0
    while bi < n_b
      cp = (bs.get(bi) or zero_byte).to_int
      adv = if monospace?
        mono_adv
      else if cp >= 32 and cp <= 126
        (adv_tbl.get(cp - 32) or 0.53) * adv_scale
      else
        0.54 * adv_scale
      end
      if cp != 32
        gw = max_f(3.0, adv * 0.84)
        gx0 = f_floor(cx)
        gw_i = max_i(3, f_round(gw))
        if gx0 < clip.x1 and gx0 + gw_i + 2 > clip.x0
          grows = if cp >= 32 and cp <= 126: (ag_tbl.get(cp - 32) or []) else: glyph_rows_for_code(
            cp
          )
          glyphs = glyphs.append((gx0, gw_i, grows))
        end
      end
      cx += adv
      break if f_floor(cx) >= clip.x1
      bi += 1
    end
  else
    for cp in utf8_codepoints(text)
      adv = if monospace?
        mono_adv
      else if cp >= 32 and cp <= 126
        (adv_tbl.get(cp - 32) or 0.53) * adv_scale
      else
        0.54 * adv_scale
      end
      if cp != 32
        gw = max_f(3.0, adv * 0.84)
        gx0 = f_floor(cx)
        gw_i = max_i(3, f_round(gw))
        if gx0 < clip.x1 and gx0 + gw_i + 2 > clip.x0
          grows = if cp >= 32 and cp <= 126: (ag_tbl.get(cp - 32) or []) else: glyph_rows_for_code(
            cp
          )
          glyphs = glyphs.append((gx0, gw_i, grows))
        end
      end
      cx += adv
      break if f_floor(cx) >= clip.x1
    end
  end
  var rows = rows0
  if not glyphs.empty?
    y0 = max_i(clip.y0, f_floor(gy_top))
    y1 = min_i(clip.y1, f_ceil(gy_top + gh))
    gy_top_i = f_floor(gy_top)
    gh_i = max_i(1, f_round(gh))
    inv = 255 - ca
    opaque? = ca >= 255
    opaque_px = pack_rgba(cr, cg, cb, 255)
    ms5 = mask_spans_5
    bold_pad = if bold?: 1 else: 0
    var y = y0
    while y < y1
      ry = clamp_i(((y - gy_top_i) * 7) / gh_i, 0, 6)
      slant_i = if italic?: ((6 - ry) * 16 + 50) / 100 else: 0
      corner_c? = row_in_clip_corner_band?(clip, y)
      var row = []
      var dirty? = false
      for (gx0, gw_i, grows) in glyphs
        mask = grows.get(ry) or 0
        continue if mask == 0
        if not dirty?
          row = row_pixels(rows.get(y) or SolidRow(rgba: 0, width: 0))
          dirty? = true
        end
        gx_base = gx0 + slant_i
        var prev_end = clip.x0
        for (c0, c1) in (ms5.get(mask) or [])
          col_x0 = gx_base + (c0 * gw_i) / 5
          col_x1_raw = gx_base + (c1 * gw_i) / 5 + bold_pad
          px0 = max_i(clip.x0, col_x0)
          px1 = min_i(clip.x1, max_i(px0 + 1, col_x1_raw))
          start_px = max_i(px0, prev_end)
          if start_px < px1
            var px = start_px
            if opaque? and not corner_c?
              while px < px1
                row = row.set(px, opaque_px) or row
                px += 1
              end
            else if not corner_c?
              while px < px1
                row = row.set(px, blend_packed_const(row.get(px) or 0, cr, cg, cb, ca, inv)) or row
                px += 1
              end
            else
              while px < px1
                pa = f_round(ca.to_float * clip_point_alpha(clip, px.to_float, y.to_float))
                row = row.set(px, blend_packed(row.get(px) or 0, cr, cg, cb, pa)) or row
                px += 1
              end
            end
            prev_end = px1
          end
        end
      end
      if dirty?
        rows = rows.set(y, PixelRow(pxs: row)) or rows
      end
      y += 1
    end
  end
  if underline? and cx > tx
    ux0 = max_i(clip.x0, f_floor(tx))
    ux1 = min_i(clip.x1, f_ceil(cx))
    uy = f_round(ty + font_size * 0.89)
    if ux0 < ux1 and uy >= clip.y0 and uy < clip.y1
      rows = fill_row_span(rows, uy, ux0, ux1, cr, cg, cb, ca, clip)
    end
  end
  rows
end

fn push_clip_box(cur: ClipBox, x: Float, y: Float, w: Float, h: Float, rad: Float) : ClipBox
  ClipBox(
    x0: max_i(cur.x0, f_floor(x)),
    y0: max_i(cur.y0, f_floor(y)),
    x1: min_i(cur.x1, f_ceil(x + w)),
    y1: min_i(cur.y1, f_ceil(y + h)),
    fx: x,
    fy: y,
    fw: w,
    fh: h,
    radius: rad
  )
end

fn make_solid_bytes(rgba: Int, width: Int) : Bytes
  return Bytes.empty if width <= 0
  pat = Bytes.from_list([
    to_byte_fast(px_r(rgba)),
    to_byte_fast(px_g(rgba)),
    to_byte_fast(px_b(rgba)),
    to_byte_fast(px_a(rgba))
  ])
  var chunk = pat
  target = width * 4
  while chunk.size * 2 <= target
    chunk = Bytes.join([chunk, chunk])
  end
  rem = target - chunk.size
  if rem > 0: Bytes.join([chunk, chunk.slice(0, rem)]) else: chunk
end

fn rows_to_rgba_bytes(rows: List(FrameRow)) : Bytes
  var parts = []
  var solid_cache = {}
  for fr in rows
    case fr
      SolidRow(rgba: px, width: w):
        key = "#{px}:#{w}"
        cached = case solid_cache.get(key)
          Some(b): b
          None:
            b = make_solid_bytes(px, w)
            solid_cache = solid_cache.set(key, b)
            b
        end
        parts = parts.append(cached)
      PixelRow(pxs: row):
        n = row.size
        var bs = []
        var i = 0
        while i < n
          p = row.get(i) or 0
          var run_len = 1
          while i + run_len < n and (row.get(i + run_len) or 0) == p
            run_len += 1
          end
          if run_len >= 8
            if not bs.empty?
              parts = parts.append(Bytes.from_list(bs))
              bs = []
            end
            key = "#{p}:#{n}"
            cached = case solid_cache.get(key)
              Some(b): b
              None:
                b = make_solid_bytes(p, n)
                solid_cache = solid_cache.set(key, b)
                b
            end
            parts = parts.append(cached.slice(0, run_len * 4))
          else
            rb = to_byte_fast(px_r(p))
            gb = to_byte_fast(px_g(p))
            bb = to_byte_fast(px_b(p))
            ab = to_byte_fast(px_a(p))
            var k = 0
            while k < run_len
              bs = bs.append(rb).append(gb).append(bb).append(ab)
              k += 1
            end
          end
          i += run_len
        end
        if not bs.empty?
          parts = parts.append(Bytes.from_list(bs))
        end
    end
  end
  Bytes.join(parts)
end

pow2_17 = [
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
  524288
]

fn rev_bits(v: Int, nbits: Int) : Int
  var x = v
  var out = 0
  var i = 0
  while i < nbits
    out = out * 2 + (x % 2)
    x = x / 2
    i += 1
  end
  out
end

fn build_fh_lit_codes() : (List(Int), List(Int))
  var codes = []
  var bits = []
  var i = 0
  while i < 256
    if i <= 143
      codes = codes.append(rev_bits(48 + i, 8))
      bits = bits.append(8)
    else
      codes = codes.append(rev_bits(400 + (i - 144), 9))
      bits = bits.append(9)
    end
    i += 1
  end
  (codes, bits)
end

struct FhLenTables
  d4_codes: List(Int)
  d4_bits: List(Int)
  d3_codes: List(Int)
  d3_bits: List(Int)
  d1_bits: List(Int)
  only_codes: List(Int)
  only_bits: List(Int)
end

fn build_fh_len_tables() : FhLenTables
  bases = [
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    13,
    15,
    17,
    19,
    23,
    27,
    31,
    35,
    43,
    51,
    59,
    67,
    83,
    99,
    115,
    131,
    163,
    195,
    227,
    258
  ]
  ebits = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
  p2 = pow2_17
  var d4_c = []
  var d4_b = []
  var d3_c = []
  var d3_b = []
  var d1_b = []
  var o_c = []
  var o_b = []
  var l = 0
  while l <= 258
    if l < 3
      d4_c = d4_c.append(0)
      d4_b = d4_b.append(0)
      d3_c = d3_c.append(0)
      d3_b = d3_b.append(0)
      d1_b = d1_b.append(0)
      o_c = o_c.append(0)
      o_b = o_b.append(0)
    else
      var k = 28
      while k > 0 and l < (bases.get(k) or 0)
        k -= 1
      end
      base_l = bases.get(k) or 3
      eb = ebits.get(k) or 0
      ev = l - base_l
      h_bits = if k <= 22: 7 else: 8
      h_code = if k <= 22: rev_bits(k + 1, 7) else: rev_bits(192 + (k - 23), 8)
      only_c = h_code + ev * (p2.get(h_bits) or 1)
      only_b = h_bits + eb
      sh_d = p2.get(only_b) or 1
      d4_c = d4_c.append(only_c + 24 * sh_d)
      d4_b = d4_b.append(only_b + 5)
      d3_c = d3_c.append(only_c + 8 * sh_d)
      d3_b = d3_b.append(only_b + 5)
      d1_b = d1_b.append(only_b + 5)
      o_c = o_c.append(only_c)
      o_b = o_b.append(only_b)
    end
    l += 1
  end
  FhLenTables(
    d4_codes: d4_c,
    d4_bits: d4_b,
    d3_codes: d3_c,
    d3_bits: d3_b,
    d1_bits: d1_b,
    only_codes: o_c,
    only_bits: o_b
  )
end

fn encode_fh_dist(dist: Int) : (Int, Int)
  d_bases = [
    1,
    2,
    3,
    4,
    5,
    7,
    9,
    13,
    17,
    25,
    33,
    49,
    65,
    97,
    129,
    193,
    257,
    385,
    513,
    769,
    1025,
    1537,
    2049,
    3073,
    4097,
    6145,
    8193,
    12289,
    16385,
    24577
  ]
  d_ebits = [
    0,
    0,
    0,
    0,
    1,
    1,
    2,
    2,
    3,
    3,
    4,
    4,
    5,
    5,
    6,
    6,
    7,
    7,
    8,
    8,
    9,
    9,
    10,
    10,
    11,
    11,
    12,
    12,
    13,
    13
  ]
  var k = 29
  while k > 0 and dist < (d_bases.get(k) or 1)
    k -= 1
  end
  base_d = d_bases.get(k) or 1
  eb = d_ebits.get(k) or 0
  (rev_bits(k, 5) + (dist - base_d) * 32, 5 + eb)
end

fh_lit_pair = build_fh_lit_codes()

fh_lit_codes = fh_lit_pair.0

fh_lit_bits = fh_lit_pair.1

fh_len_tbls = build_fh_len_tables()

png_sig_bytes = Bytes.from_hex("89504e470d0a1a0a") or stop "raster png_sig_bytes"

zlib_hdr_bytes = Bytes.from_hex("7801") or stop "raster zlib_hdr_bytes"

fn write_u32_be_bytes(v: Int) : Bytes
  u = v.floor_mod(4294967296)
  b3 = to_byte_fast(u % 256)
  q1 = u / 256
  b2 = to_byte_fast(q1 % 256)
  q2 = q1 / 256
  b1 = to_byte_fast(q2 % 256)
  b0 = to_byte_fast((q2 / 256) % 256)
  Bytes.from_list([b0, b1, b2, b3])
end

fn make_png_chunk(chunk_type: Text, data: Bytes) : Bytes
  t_bs = chunk_type.bytes
  crc = Gzip.crc32(Bytes.join([t_bs, data]))
  Bytes.join([write_u32_be_bytes(data.size), t_bs, data, write_u32_be_bytes(crc)])
end

fn encode_plte_png(w: Int, h: Int, rows: List(FrameRow)) : Option(Bytes)
  row_stride = w + 1
  return None if row_stride > 32768
  p2 = pow2_17
  bt = byte_table
  zb = zero_byte
  lc_tbl = fh_lit_codes
  lb_tbl = fh_lit_bits
  d1_b_tbl = fh_len_tbls.d1_bits
  only_c_tbl = fh_len_tbls.only_codes
  only_b_tbl = fh_len_tbls.only_bits
  (rd_code, rd_bits) = encode_fh_dist(row_stride)

  var pal_map = {}
  var pal_bytes = []
  var pal_count = 0
  var c0_px = -1
  var c0_idx = 0
  var c0_code = 0
  var c0_bits = 8
  var c1_px = -1
  var c1_idx = 0
  var c1_code = 0
  var c1_bits = 8

  var bbuf = 3
  var bcnt = 3
  var dbytes = []
  var s1 = 1
  var s2 = 0
  var prev_fr = None
  var prev_sum = 0
  var prev_wsum = 0

  for fr in rows
    if prev_fr == Some(fr)
      s2 = (s2 + row_stride * s1 + prev_wsum) % 65521
      s1 = (s1 + prev_sum) % 65521
      var rem = row_stride
      while rem > 0
        chunk = if rem == 259 or rem == 260: 254 else if rem > 258: 258 else: rem
        bbuf += (only_c_tbl.get(chunk) or 0) * (p2.get(bcnt) or 1)
        bcnt += (only_b_tbl.get(chunk) or 0)
        while bcnt >= 8
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          bbuf = bbuf / 256
          bcnt -= 8
        end
        bbuf += rd_code * (p2.get(bcnt) or 1)
        bcnt += rd_bits
        while bcnt >= 8
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          bbuf = bbuf / 256
          bcnt -= 8
        end
        rem -= chunk
      end
      continue
    end

    var rs1 = 0
    var rs2 = 0
    bbuf += 12 * (p2.get(bcnt) or 1)
    dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
    bbuf = bbuf / 256

    (runs_src, solid_row?, solid_w) = case fr
      SolidRow(rgba: p, width: rw): ((if rw > 0: [p, -1] else: []), true, rw)
      PixelRow(pxs: xs): ((if xs.empty?: [] else: xs.append(-1)), false, 0)
    end
    if not runs_src.empty?
      var cur_px = runs_src.first or 0
      var run_len = if solid_row?: solid_w - 1 else: 0
      for p in runs_src
        if p == cur_px
          run_len += 1
          continue
        end
        var pi = 0
        var code = 0
        var bits = 8
        if cur_px == c0_px
          pi = c0_idx
          code = c0_code
          bits = c0_bits
        else if cur_px == c1_px
          pi = c1_idx
          code = c1_code
          bits = c1_bits
        else
          case pal_map.get(cur_px)
            Some((ei, ec, eb)):
              pi = ei
              code = ec
              bits = eb
            None:
              return None if pal_count >= 256
              pi = pal_count
              pal_count += 1
              q1 = cur_px / 256
              pb = q1 % 256
              q2 = q1 / 256
              pg = q2 % 256
              pr = q2 / 256
              pal_bytes = pal_bytes.append(bt.get(pr) or zb).append(bt.get(pg) or zb).append(
                bt.get(pb) or zb
              )
              code = lc_tbl.get(pi) or 0
              bits = lb_tbl.get(pi) or 8
              pal_map = pal_map.set(cur_px, (pi, code, bits))
          end
          c1_px = c0_px
          c1_idx = c0_idx
          c1_code = c0_code
          c1_bits = c0_bits
          c0_px = cur_px
          c0_idx = pi
          c0_code = code
          c0_bits = bits
        end

        if run_len == 1
          rs1 += pi
          rs2 += rs1
          bbuf += code * (p2.get(bcnt) or 1)
          bcnt += bits
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          bbuf = bbuf / 256
          bcnt -= 8
          if bcnt >= 8
            dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
            bbuf = bbuf / 256
            bcnt -= 8
          end
        else
          rs2 += run_len * rs1 + ((run_len * (run_len + 1)) / 2) * pi
          rs1 += run_len * pi
          if run_len == 2
            if bits == 8
              bbuf += (code + code * 256) * (p2.get(bcnt) or 1)
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              q_2 = bbuf / 256
              dbytes = dbytes.append(bt.get(q_2 % 256) or zb)
              bbuf = q_2 / 256
            else
              bbuf += (code + code * 512) * (p2.get(bcnt) or 1)
              bcnt += 18
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              q_2 = bbuf / 256
              dbytes = dbytes.append(bt.get(q_2 % 256) or zb)
              bbuf = q_2 / 256
              bcnt -= 16
              if bcnt >= 8
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                bbuf = bbuf / 256
                bcnt -= 8
              end
            end
          else if run_len == 3
            if bits == 8
              bbuf += (code + code * 256 + code * 65536) * (p2.get(bcnt) or 1)
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              q_1 = bbuf / 256
              dbytes = dbytes.append(bt.get(q_1 % 256) or zb)
              q_2 = q_1 / 256
              dbytes = dbytes.append(bt.get(q_2 % 256) or zb)
              bbuf = q_2 / 256
            else
              bbuf += code * (p2.get(bcnt) or 1)
              bcnt += 9
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              bbuf = bbuf / 256
              bcnt -= 8
              if bcnt >= 8
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                bbuf = bbuf / 256
                bcnt -= 8
              end
              bbuf += (code + code * 512) * (p2.get(bcnt) or 1)
              bcnt += 18
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              q_2 = bbuf / 256
              dbytes = dbytes.append(bt.get(q_2 % 256) or zb)
              bbuf = q_2 / 256
              bcnt -= 16
              if bcnt >= 8
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                bbuf = bbuf / 256
                bcnt -= 8
              end
            end
          else
            bbuf += code * (p2.get(bcnt) or 1)
            bcnt += bits
            dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
            bbuf = bbuf / 256
            bcnt -= 8
            if bcnt >= 8
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              bbuf = bbuf / 256
              bcnt -= 8
            end
            var rem = run_len - 1
            while rem > 0
              chunk = if rem == 259 or rem == 260: 254 else if rem > 258: 258 else: rem
              mc = only_c_tbl.get(chunk) or 0
              mb = d1_b_tbl.get(chunk) or 0
              bbuf += mc * (p2.get(bcnt) or 1)
              bcnt += mb
              if bcnt >= 16
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                q_m = bbuf / 256
                dbytes = dbytes.append(bt.get(q_m % 256) or zb)
                bbuf = q_m / 256
                bcnt -= 16
              end
              if bcnt >= 8
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                bbuf = bbuf / 256
                bcnt -= 8
              end
              rem -= chunk
            end
          end
        end
        cur_px = p
        run_len = 1
      end
    end

    row_sum = rs1 % 65521
    row_wsum = rs2 % 65521
    s2 = (s2 + row_stride * s1 + row_wsum) % 65521
    s1 = (s1 + row_sum) % 65521
    prev_fr = Some(fr)
    prev_sum = row_sum
    prev_wsum = row_wsum
  end

  bcnt += 7
  while bcnt >= 8
    dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
    bbuf = bbuf / 256
    bcnt -= 8
  end
  if bcnt > 0
    dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
  end

  ihdr_data = Bytes.join([
    write_u32_be_bytes(w),
    write_u32_be_bytes(h),
    Bytes.from_list([
      to_byte_fast(8),
      to_byte_fast(3),
      to_byte_fast(0),
      to_byte_fast(0),
      to_byte_fast(0)
    ])
  ])
  ihdr_chunk = make_png_chunk("IHDR", ihdr_data)
  plte_chunk = make_png_chunk("PLTE", Bytes.from_list(pal_bytes))
  adler = s2 * 65536 + s1
  zlib_bs = Bytes.join([zlib_hdr_bytes, Bytes.from_list(dbytes), write_u32_be_bytes(adler)])
  idat_chunk = make_png_chunk("IDAT", zlib_bs)
  iend_chunk = make_png_chunk("IEND", Bytes.empty)
  Some(Bytes.join([png_sig_bytes, ihdr_chunk, plte_chunk, idat_chunk, iend_chunk]))
end

fn encode_frame_rows_png(w: Int, h: Int, rows: List(FrameRow), opaque_canvas?: Bool) : Bytes
  if opaque_canvas?
    if encode_plte_png(w, h, rows) is Some(plte_png)
      return plte_png
    end
  end
  ctype = if opaque_canvas?: 2 else: 6
  ihdr_data = Bytes.join([
    write_u32_be_bytes(w),
    write_u32_be_bytes(h),
    Bytes.from_list([
      to_byte_fast(8),
      to_byte_fast(ctype),
      to_byte_fast(0),
      to_byte_fast(0),
      to_byte_fast(0)
    ])
  ])
  ihdr_chunk = make_png_chunk("IHDR", ihdr_data)

  p2 = pow2_17
  bt = byte_table
  zb = zero_byte
  lc_tbl = fh_lit_codes
  lb_tbl = fh_lit_bits
  d4_c_tbl = fh_len_tbls.d4_codes
  d4_b_tbl = fh_len_tbls.d4_bits
  d3_c_tbl = fh_len_tbls.d3_codes
  d3_b_tbl = fh_len_tbls.d3_bits
  only_c_tbl = fh_len_tbls.only_codes
  only_b_tbl = fh_len_tbls.only_bits

  var bbuf = 3
  var bcnt = 3
  var dbytes = []
  var s1 = 1
  var s2 = 0

  if opaque_canvas?
    row_stride = w * 3 + 1
    dedup_ok? = row_stride <= 32768
    (rd_code, rd_bits) = if dedup_ok?: encode_fh_dist(row_stride) else: (0, 0)
    var prev_fr = None
    var prev_sum = 0
    var prev_wsum = 0
    var rgb_map = {}
    var c0_px = -1
    var c0_code = 0
    var c0_bits = 24
    var c0_sum = 0
    var c0_w = 0
    var c1_px = -1
    var c1_code = 0
    var c1_bits = 24
    var c1_sum = 0
    var c1_w = 0

    for fr in rows
      if dedup_ok? and prev_fr == Some(fr)
        s2 = (s2 + row_stride * s1 + prev_wsum) % 65521
        s1 = (s1 + prev_sum) % 65521
        var rem = row_stride
        while rem > 0
          chunk = if rem == 259 or rem == 260: 254 else if rem > 258: 258 else: rem
          bbuf += (only_c_tbl.get(chunk) or 0) * (p2.get(bcnt) or 1)
          bcnt += (only_b_tbl.get(chunk) or 0)
          while bcnt >= 8
            dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
            bbuf = bbuf / 256
            bcnt -= 8
          end
          bbuf += rd_code * (p2.get(bcnt) or 1)
          bcnt += rd_bits
          while bcnt >= 8
            dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
            bbuf = bbuf / 256
            bcnt -= 8
          end
          rem -= chunk
        end
        continue
      end

      var rs1 = 0
      var rs2 = 0
      bbuf += 12 * (p2.get(bcnt) or 1)
      dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
      bbuf = bbuf / 256

      (runs_src, solid_row?, solid_w) = case fr
        SolidRow(rgba: p, width: rw): ((if rw > 0: [p, -1] else: []), true, rw)
        PixelRow(pxs: xs): ((if xs.empty?: [] else: xs.append(-1)), false, 0)
      end
      if not runs_src.empty?
        var cur_px = runs_src.first or 0
        var run_len = if solid_row?: solid_w - 1 else: 0
        for p in runs_src
          if p == cur_px
            run_len += 1
            continue
          end
          var rgb_code = 0
          var rgb_bits = 0
          var sum3 = 0
          var w3 = 0
          if cur_px == c0_px
            rgb_code = c0_code
            rgb_bits = c0_bits
            sum3 = c0_sum
            w3 = c0_w
          else if cur_px == c1_px
            rgb_code = c1_code
            rgb_bits = c1_bits
            sum3 = c1_sum
            w3 = c1_w
          else
            case rgb_map.get(cur_px)
              Some((ec, eb, es, ew)):
                rgb_code = ec
                rgb_bits = eb
                sum3 = es
                w3 = ew
              None:
                q1 = cur_px / 256
                b = q1 % 256
                q2 = q1 / 256
                g = q2 % 256
                r = q2 / 256
                sum3 = r + g + b
                w3 = 3 * r + 2 * g + b
                cr = lc_tbl.get(r) or 0
                br = lb_tbl.get(r) or 8
                cg = lc_tbl.get(g) or 0
                bg = lb_tbl.get(g) or 8
                cb = lc_tbl.get(b) or 0
                bb = lb_tbl.get(b) or 8
                sh_g = p2.get(br) or 1
                sh_b = p2.get(br + bg) or 1
                rgb_code = cr + cg * sh_g + cb * sh_b
                rgb_bits = br + bg + bb
                rgb_map = rgb_map.set(cur_px, (rgb_code, rgb_bits, sum3, w3))
            end
            c1_px = c0_px
            c1_code = c0_code
            c1_bits = c0_bits
            c1_sum = c0_sum
            c1_w = c0_w
            c0_px = cur_px
            c0_code = rgb_code
            c0_bits = rgb_bits
            c0_sum = sum3
            c0_w = w3
          end

          if run_len == 1
            rs2 += 3 * rs1 + w3
            rs1 += sum3
          else
            rs2 += 3 * run_len * rs1 + 3 * ((run_len * (run_len - 1)) / 2) * sum3 + run_len * w3
            rs1 += run_len * sum3
          end

          bbuf += rgb_code * (p2.get(bcnt) or 1)
          bcnt += rgb_bits
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          q_f1 = bbuf / 256
          dbytes = dbytes.append(bt.get(q_f1 % 256) or zb)
          q_f2 = q_f1 / 256
          dbytes = dbytes.append(bt.get(q_f2 % 256) or zb)
          bbuf = q_f2 / 256
          bcnt -= 24
          if bcnt >= 8
            dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
            bbuf = bbuf / 256
            bcnt -= 8
          end

          if run_len >= 2
            var rem = (run_len - 1) * 3
            while rem > 0
              chunk = if rem == 259 or rem == 260: 254 else if rem > 258: 258 else: rem
              mc = d3_c_tbl.get(chunk) or 0
              mb = d3_b_tbl.get(chunk) or 0
              bbuf += mc * (p2.get(bcnt) or 1)
              bcnt += mb
              if bcnt >= 16
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                q_m = bbuf / 256
                dbytes = dbytes.append(bt.get(q_m % 256) or zb)
                bbuf = q_m / 256
                bcnt -= 16
              end
              if bcnt >= 8
                dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
                bbuf = bbuf / 256
                bcnt -= 8
              end
              rem -= chunk
            end
          end
          cur_px = p
          run_len = 1
        end
      end
      row_sum = rs1 % 65521
      row_wsum = rs2 % 65521
      s2 = (s2 + row_stride * s1 + row_wsum) % 65521
      s1 = (s1 + row_sum) % 65521
      prev_fr = Some(fr)
      prev_sum = row_sum
      prev_wsum = row_wsum
    end
  else
    for fr in rows
      s2 += s1
      bbuf += 12 * (p2.get(bcnt) or 1)
      bcnt += 8
      dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
      bbuf = bbuf / 256
      bcnt -= 8

      (single_row?, single_px, single_w, pxs) = case fr
        SolidRow(rgba: p, width: rw): (true, p, rw, [])
        PixelRow(pxs: xs): (false, 0, xs.size, xs)
      end
      var idx = 0
      while idx < single_w
        px = if single_row?: single_px else: pxs.get(idx) or 0
        run_len = if single_row?
          single_w
        else
          var rln = 1
          while idx + rln < single_w and (pxs.get(idx + rln) or 0) == px
            rln += 1
          end
          rln
        end
        idx += run_len

        r = px_r(px)
        g = px_g(px)
        b = px_b(px)
        a = px_a(px)
        sum4 = r + g + b + a
        w4 = 4 * r + 3 * g + 2 * b + a
        if run_len == 1
          s2 += 4 * s1 + w4
          s1 += sum4
        else
          var rem_k = run_len
          while rem_k > 0
            k = if rem_k > 1024: 1024 else: rem_k
            s2 = (s2 + 4 * k * s1 + 2 * k * (k - 1) * sum4 + k * w4) % 65521
            s1 = (s1 + k * sum4) % 65521
            rem_k -= k
          end
        end

        cr = lc_tbl.get(r) or 0
        br = lb_tbl.get(r) or 8
        cg = lc_tbl.get(g) or 0
        bg = lb_tbl.get(g) or 8
        bbuf += (cr + cg * (p2.get(br) or 1)) * (p2.get(bcnt) or 1)
        bcnt += br + bg
        while bcnt >= 8
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          bbuf = bbuf / 256
          bcnt -= 8
        end

        cb = lc_tbl.get(b) or 0
        bb = lb_tbl.get(b) or 8
        ca_h = lc_tbl.get(a) or 0
        ba = lb_tbl.get(a) or 8
        bbuf += (cb + ca_h * (p2.get(bb) or 1)) * (p2.get(bcnt) or 1)
        bcnt += bb + ba
        while bcnt >= 8
          dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
          bbuf = bbuf / 256
          bcnt -= 8
        end

        if run_len >= 2
          var rem = (run_len - 1) * 4
          while rem > 0
            chunk = if rem == 259 or rem == 260: 254 else if rem > 258: 258 else: rem
            mc = d4_c_tbl.get(chunk) or 0
            mb = d4_b_tbl.get(chunk) or 0
            bbuf += mc * (p2.get(bcnt) or 1)
            bcnt += mb
            while bcnt >= 8
              dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
              bbuf = bbuf / 256
              bcnt -= 8
            end
            rem -= chunk
          end
        end
      end
      s1 = s1 % 65521
      s2 = s2 % 65521
    end
  end

  bcnt += 7
  while bcnt >= 8
    dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
    bbuf = bbuf / 256
    bcnt -= 8
  end
  if bcnt > 0
    dbytes = dbytes.append(bt.get(bbuf % 256) or zb)
  end

  adler = s2 * 65536 + s1
  zlib_bs = Bytes.join([zlib_hdr_bytes, Bytes.from_list(dbytes), write_u32_be_bytes(adler)])
  idat_chunk = make_png_chunk("IDAT", zlib_bs)
  iend_chunk = make_png_chunk("IEND", Bytes.empty)
  Bytes.join([png_sig_bytes, ihdr_chunk, idat_chunk, iend_chunk])
end

fn init_canvas_rows(w: Int, h: Int, dl_bg: Text, fallback_rgba: Int) : List(FrameRow)
  bg = case Css.parse_color(dl_bg)
    Some(c): blend_packed(fallback_rgba, c.r, c.g, c.b, c.a)
    None: fallback_rgba
  end
  row = SolidRow(rgba: bg, width: w)
  var rows = []
  var y = 0
  while y < h
    rows = rows.append(row)
    y += 1
  end
  rows
end

fn rasterize_rows(dl: Paint.DisplayList, cfg: RasterConfig) : (Int, Int, List(FrameRow))
  sc = if cfg.scale > 0.0: cfg.scale else: 1.0
  raw_w = max_i(1, f_round(dl.width * sc))
  raw_h = max_i(1, f_round(dl.height * sc))
  w = clamp_i(raw_w, 1, max_i(1, cfg.max_width))
  h_limit = if cfg.full_page?: 16384 else: max_i(1, cfg.max_height)
  h = clamp_i(raw_h, 1, h_limit)
  var rows = init_canvas_rows(w, h, dl.bg_color, cfg.background_rgba)
  root_clip = ClipBox(
    x0: 0,
    y0: 0,
    x1: w,
    y1: h,
    fx: 0.0,
    fy: 0.0,
    fw: w.to_float,
    fh: h.to_float,
    radius: 0.0
  )
  var clips = [root_clip]
  var ops = [1.0]
  for cmd in dl.commands
    clip = clips.last or root_clip
    op = ops.last or 1.0
    case cmd
      Paint.PushClip(x: x, y: y, w: cw, h: ch, radius: r):
        nxt = push_clip_box(clip, x * sc, y * sc, cw * sc, ch * sc, r * sc)
        clips = clips.append(nxt)
      Paint.PopClip:
        if clips.size > 1
          clips = clips.take(clips.size - 1)
        end
      Paint.PushOpacity(alpha: a): ops = ops.append(op * clamp_f(a, 0.0, 1.0))
      Paint.PopOpacity:
        if ops.size > 1
          ops = ops.take(ops.size - 1)
        end
      Paint.FillRect(x: x, y: y, w: rw, h: rh, color: c, radius: r): rows = raster_fill_rect(
        rows,
        x * sc,
        y * sc,
        rw * sc,
        rh * sc,
        r * sc,
        c,
        op,
        clip
      )
      Paint.FillLinearGradient(x: x, y: y, w: rw, h: rh, radius: r, angle_deg: ang, stops: stops): rows =
      raster_fill_linear_gradient(
        rows,
        x * sc,
        y * sc,
        rw * sc,
        rh * sc,
        r * sc,
        ang,
        stops,
        op,
        clip
      )
      Paint.StrokeRect(x: x, y: y, w: rw, h: rh, color: c, line_width: lw, radius: r): rows = raster_stroke_rect(
        rows,
        x * sc,
        y * sc,
        rw * sc,
        rh * sc,
        max_f(1.0, lw * sc),
        r * sc,
        c,
        op,
        clip
      )
      Paint.DrawText(
        x: x,
        y: y,
        text: txt,
        color: c,
        font_size: fs,
        bold?: bo,
        italic?: it,
        monospace?: mo,
        underline?: un
      ) | Paint.DrawTextFont(
        x: x,
        y: y,
        text: txt,
        font_family: _,
        color: c,
        font_size: fs,
        bold?: bo,
        italic?: it,
        monospace?: mo,
        underline?: un
      ): rows = raster_draw_text(rows, x * sc, y * sc, txt, c, fs * sc, bo, it, mo, un, op, clip)
      Paint.DrawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: c, line_width: lw): rows = raster_draw_line(
        rows,
        x1 * sc,
        y1 * sc,
        x2 * sc,
        y2 * sc,
        max_f(1.0, lw * sc),
        c,
        op,
        clip
      )
      Paint.BoxShadow(x: x, y: y, w: bw, h: bh, radius: r, dx: dx, dy: dy, blur: bl, color: c): rows =
      raster_box_shadow(
        rows,
        x * sc,
        y * sc,
        bw * sc,
        bh * sc,
        r * sc,
        dx * sc,
        dy * sc,
        bl * sc,
        c,
        op,
        clip
      )
      Paint.FillCircle(cx: cx, cy: cy, r: r, color: c): rows = raster_fill_circle(
        rows,
        cx * sc,
        cy * sc,
        r * sc,
        c,
        op,
        clip
      )
      Paint.StrokeCircle(cx: cx, cy: cy, r: r, color: c, line_width: lw): rows = raster_stroke_circle(
        rows,
        cx * sc,
        cy * sc,
        r * sc,
        max_f(1.0, lw * sc),
        c,
        op,
        clip
      )
      Paint.DrawPolyline(
        points: pts,
        fill_color: fc,
        stroke_color: strc,
        line_width: lw,
        closed?: cl
      ):
        scaled_pts = pts.map(fn(p) (p.0 * sc, p.1 * sc) end)
        rows = raster_draw_polyline(rows, scaled_pts, fc, strc, max_f(1.0, lw * sc), cl, op, clip)
      Paint.DrawImage(x: x, y: y, w: iw, h: ih, img_w: src_w, img_h: src_h, rgba_b64: b64, alt: alt): rows =
      raster_draw_image(rows, x * sc, y * sc, iw * sc, ih * sc, src_w, src_h, b64, alt, op, clip)
    end
  end
  (w, h, rows)
end

## Rasterizes `dl` into an RGBA `RasterImage` according to `cfg`.
fn rasterize(dl: Paint.DisplayList, cfg: RasterConfig) : RasterImage
  (w, h, rows) = rasterize_rows(dl, cfg)
  RasterImage(width: w, height: h, rgba: rows_to_rgba_bytes(rows))
end

## Rasterizes `dl` according to `cfg` and returns `(width, height, png_bytes)`.
fn to_png_sized(dl: Paint.DisplayList, cfg: RasterConfig) : (Int, Int, Bytes)
  (w, h, rows) = rasterize_rows(dl, cfg)
  opaque_bg? = px_a(cfg.background_rgba) >= 255
  (w, h, encode_frame_rows_png(w, h, rows, opaque_bg?))
end

## Rasterizes `dl` according to `cfg` and encodes the result as a standalone PNG byte stream.
fn to_png(dl: Paint.DisplayList, cfg: RasterConfig) : Bytes
  to_png_sized(dl, cfg).2
end

## Rasterizes `dl` according to `cfg` and encodes the PNG output as base64 text.
fn to_png_base64(dl: Paint.DisplayList, cfg: RasterConfig) : Text
  Png.rgba_to_base64(to_png(dl, cfg))
end

## Compares two `RasterImage` buffers pixel-by-pixel with per-channel tolerance `tolerance`.
fn diff_images(a: RasterImage, b: RasterImage, tolerance: Int) : PixelDiff
  w = max_i(a.width, b.width)
  h = max_i(a.height, b.height)
  total = w * h
  return PixelDiff(
    width: w,
    height: h,
    total_pixels: 0,
    diff_pixels: 0,
    diff_ratio: 0.0,
    max_channel_diff: 0
  ) if total <= 0
  var diff_px = 0
  var max_d = 0
  var y = 0
  while y < h
    var x = 0
    while x < w
      in_a? = x < a.width and y < a.height
      in_b? = x < b.width and y < b.height
      if not in_a? or not in_b?
        diff_px += 1
        if 255 > max_d
          max_d = 255
        end
      else
        oa = (y * a.width + x) * 4
        ob = (y * b.width + x) * 4
        dr = abs_i((a.rgba.get(oa) or zero_byte).to_int - (b.rgba.get(ob) or zero_byte).to_int)
        dg = abs_i(
          (a.rgba.get(oa + 1) or zero_byte).to_int - (b.rgba.get(ob + 1) or zero_byte).to_int
        )
        db = abs_i(
          (a.rgba.get(oa + 2) or zero_byte).to_int - (b.rgba.get(ob + 2) or zero_byte).to_int
        )
        da = abs_i(
          (a.rgba.get(oa + 3) or zero_byte).to_int - (b.rgba.get(ob + 3) or zero_byte).to_int
        )
        md = max_i(max_i(dr, dg), max_i(db, da))
        if md > max_d
          max_d = md
        end
        if md > tolerance
          diff_px += 1
        end
      end
      x += 1
    end
    y += 1
  end
  PixelDiff(
    width: w,
    height: h,
    total_pixels: total,
    diff_pixels: diff_px,
    diff_ratio: diff_px.to_float / total.to_float,
    max_channel_diff: max_d
  )
end

test "rasterizer produces valid PNGs across all PaintCmds, text, rounded clips, images, and diffs"
  # Small 2x2 RGBA icon encoded as rgba_b64 (red + green pixels)
  icon_rgba = Bytes.from_list([
    to_byte_fast(255),
    to_byte_fast(0),
    to_byte_fast(0),
    to_byte_fast(255),
    to_byte_fast(0),
    to_byte_fast(255),
    to_byte_fast(0),
    to_byte_fast(255),
    to_byte_fast(0),
    to_byte_fast(0),
    to_byte_fast(255),
    to_byte_fast(255),
    to_byte_fast(255),
    to_byte_fast(255),
    to_byte_fast(0),
    to_byte_fast(255)
  ])
  dl = Paint.DisplayList(
    width: 120.0,
    height: 80.0,
    bg_color: "#ffffff",
    commands: [
      Paint.BoxShadow(
        x: 10.0,
        y: 10.0,
        w: 40.0,
        h: 20.0,
        radius: 4.0,
        dx: 2.0,
        dy: 2.0,
        blur: 4.0,
        color: "rgba(0,0,0,0.3)"
      ),
      Paint.FillRect(x: 10.0, y: 10.0, w: 40.0, h: 20.0, color: "#0b57d0", radius: 4.0),
      Paint.FillLinearGradient(
        x: 60.0,
        y: 10.0,
        w: 40.0,
        h: 20.0,
        radius: 0.0,
        angle_deg: 90.0,
        stops: [(0.0, "#ff0000"), (1.0, "#0000ff")]
      ),
      Paint.StrokeRect(
        x: 10.0,
        y: 10.0,
        w: 40.0,
        h: 20.0,
        color: "#000000",
        line_width: 1.0,
        radius: 4.0
      ),
      Paint.DrawText(
        x: 12.0,
        y: 38.0,
        text: "Hello",
        color: "#111111",
        font_size: 16.0,
        bold?: true,
        italic?: false,
        monospace?: false,
        underline?: true
      ),
      Paint.DrawLine(x1: 10.0, y1: 62.0, x2: 110.0, y2: 62.0, color: "#16a34a", line_width: 2.0),
      Paint.FillCircle(cx: 95.0, cy: 48.0, r: 6.0, color: "#dc2626"),
      Paint.StrokeCircle(cx: 95.0, cy: 48.0, r: 8.0, color: "#000000", line_width: 1.0),
      Paint.DrawPolyline(
        points: [(65.0, 42.0), (75.0, 42.0), (70.0, 52.0)],
        fill_color: Some("#f59e0b"),
        stroke_color: None,
        line_width: 1.0,
        closed?: true
      ),
      Paint.DrawImage(
        x: 102.0,
        y: 10.0,
        w: 8.0,
        h: 8.0,
        img_w: 2,
        img_h: 2,
        rgba_b64: Png.rgba_to_base64(icon_rgba),
        alt: "icon"
      )
    ],
    hit_regions: [],
    scroll_regions: [],
    has_sticky?: false
  )
  cfg = default_config()
  img = rasterize(dl, cfg)
  assert img.width == 120 and img.height == 80
  assert img.rgba.size == 120 * 80 * 4
  # Center of blue rounded FillRect at (30, 20)
  off_blue = (20 * 120 + 30) * 4
  assert (img.rgba.get(off_blue) or zero_byte).to_int == 11
  assert (img.rgba.get(off_blue + 1) or zero_byte).to_int == 87
  assert (img.rgba.get(off_blue + 2) or zero_byte).to_int == 208
  # Center of red circle at (95, 48)
  off_cir = (48 * 120 + 95) * 4
  assert (img.rgba.get(off_cir) or zero_byte).to_int == 220
  # Drawn image top-left red at (103, 11)
  off_img = (11 * 120 + 103) * 4
  assert (img.rgba.get(off_img) or zero_byte).to_int == 255
  assert (img.rgba.get(off_img + 1) or zero_byte).to_int == 0
  # Verify non-white text pixels were drawn in glyph band (y=40..54, x=12..50)
  var dark_text_px = 0
  var ty = 40
  while ty < 55
    var tx = 12
    while tx < 50
      toff = (ty * 120 + tx) * 4
      if (img.rgba.get(toff) or zero_byte).to_int < 100
        dark_text_px += 1
      end
      tx += 1
    end
    ty += 1
  end
  assert dark_text_px > 20

  # PNG encoding round-trips through Png.decode_png cleanly with pixel-for-pixel equality
  png_bytes = to_png(dl, cfg)
  assert png_bytes.slice(0, 4) == (Bytes.from_hex("89504e47") or stop "png")
  assert Png.decode_png(png_bytes, 131072, 160) is Ok(dec)
  assert dec.width == 120 and dec.height == 80
  assert (Png.base64_to_bytes(dec.rgba_b64) or Bytes.empty) == img.rgba

  # Visual diff checks identical vs mutated frame
  same_diff = diff_images(img, img, 0)
  assert same_diff.diff_pixels == 0 and same_diff.diff_ratio == 0.0
  dl2 = Paint.DisplayList(
    width: 120.0,
    height: 80.0,
    bg_color: "#ffffff",
    commands: [Paint.FillRect(x: 10.0, y: 10.0, w: 40.0, h: 20.0, color: "#16a34a", radius: 0.0)],
    hit_regions: [],
    scroll_regions: [],
    has_sticky?: false
  )
  img2 = rasterize(dl2, cfg)
  changed = diff_images(img, img2, 2)
  assert changed.diff_pixels > 400 and changed.diff_ratio > 0.04 and changed.max_channel_diff > 100
end

test "rasterizer renders an 800x600 MCP frame smoothly under mcp_config"
  dl = Paint.DisplayList(
    width: 800.0,
    height: 1400.0,
    bg_color: "#f8fafc",
    commands: [
      Paint.FillRect(x: 24.0, y: 24.0, w: 752.0, h: 56.0, color: "#0f172a", radius: 8.0),
      Paint.DrawText(
        x: 40.0,
        y: 42.0,
        text: "MoBrowse v0.7",
        color: "#ffffff",
        font_size: 20.0,
        bold?: true,
        italic?: false,
        monospace?: false,
        underline?: false
      ),
      Paint.PushClip(x: 24.0, y: 100.0, w: 752.0, h: 200.0, radius: 6.0),
      Paint.PushOpacity(alpha: 0.5),
      Paint.FillRect(x: 24.0, y: 100.0, w: 752.0, h: 200.0, color: "#2563eb", radius: 0.0),
      Paint.PopOpacity,
      Paint.PopClip
    ],
    hit_regions: [],
    scroll_regions: [],
    has_sticky?: false
  )
  png_b = to_png(dl, mcp_config())
  assert png_b.size > 1000
  assert (png_b.get(25) or zero_byte).to_int == 3
  img = rasterize(dl, mcp_config())
  assert img.width == 800 and img.height == 600
  assert Png.decode_png(png_b, 500000, 1000) is Ok(dec800)
  assert (Png.base64_to_bytes(dec800.rgba_b64) or Bytes.empty) == img.rgba
  # Clipped 50% blue over #f8fafc(248,250,252) -> blue blended at (100, 150)
  off = (150 * 800 + 100) * 4
  assert (img.rgba.get(off) or zero_byte).to_int < 160
  assert (img.rgba.get(off + 2) or zero_byte).to_int > 240

  # >256 unique opaque RGB colors falls back cleanly to Color-Type-2 (24-bit RGB) round-trip
  var hi_px = []
  var hy = 0
  while hy < 20
    var hx = 0
    while hx < 20
      hi_px = hi_px.append(to_byte_fast((hx * 13) % 256)).append(to_byte_fast((hy * 13) % 256))
        .append(to_byte_fast((hx * 7 + hy * 11) % 256)).append(to_byte_fast(255))
      hx += 1
    end
    hy += 1
  end
  dl_rgb = Paint.DisplayList(
    width: 20.0,
    height: 20.0,
    bg_color: "#ffffff",
    commands: [
      Paint.DrawImage(
        x: 0.0,
        y: 0.0,
        w: 20.0,
        h: 20.0,
        img_w: 20,
        img_h: 20,
        rgba_b64: Png.rgba_to_base64(Bytes.from_list(hi_px)),
        alt: "rgb20"
      )
    ],
    hit_regions: [],
    scroll_regions: [],
    has_sticky?: false
  )
  cfg_rgb = RasterConfig(
    max_width: 20,
    max_height: 20,
    scale: 1.0,
    full_page?: false,
    background_rgba: 4294967295
  )
  img_rgb = rasterize(dl_rgb, cfg_rgb)
  png_rgb = to_png(dl_rgb, cfg_rgb)
  assert (png_rgb.get(25) or zero_byte).to_int == 2
  assert Png.decode_png(png_rgb, 4096, 64) is Ok(dec_rgb)
  assert (Png.base64_to_bytes(dec_rgb.rgba_b64) or Bytes.empty) == img_rgb.rgba

  # Transparent canvas exercises RGBA Color-Type-6 encoding round-trip bit-for-bit
  dl_alpha = Paint.DisplayList(
    width: 32.0,
    height: 16.0,
    bg_color: "transparent",
    commands: [
      Paint.FillRect(x: 4.0, y: 2.0, w: 12.0, h: 8.0, color: "rgba(16, 185, 129, 0.5)", radius: 0.0)
    ],
    hit_regions: [],
    scroll_regions: [],
    has_sticky?: false
  )
  cfg_alpha = RasterConfig(
    max_width: 32,
    max_height: 16,
    scale: 1.0,
    full_page?: false,
    background_rgba: 0
  )
  img_alpha = rasterize(dl_alpha, cfg_alpha)
  png_alpha = to_png(dl_alpha, cfg_alpha)
  assert (png_alpha.get(25) or zero_byte).to_int == 6
  assert Png.decode_png(png_alpha, 4096, 64) is Ok(dec_alpha)
  assert (Png.base64_to_bytes(dec_alpha.rgba_b64) or Bytes.empty) == img_alpha.rgba
end
