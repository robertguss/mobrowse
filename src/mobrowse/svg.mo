## Pure-Mo SVG parser and vector primitive flattener (viewBox, <g>, rect/circle/ellipse/line/polyline/polygon/path/text).
module Mobrowse.Svg
expose SvgPrimitive(..),
SvgScene(..),
intrinsic_size,
render_dom_svg,
render_svg_text,
decode_data_uri_svg
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Html

## Vector primitive flattened into viewport pixel coordinates.
enum SvgPrimitive
  SvgFillRect(x: Float, y: Float, w: Float, h: Float, color: Text, radius: Float)
  SvgStrokeRect(
    x: Float,
    y: Float,
    w: Float,
    h: Float,
    color: Text,
    line_width: Float,
    radius: Float
  )
  SvgFillCircle(cx: Float, cy: Float, r: Float, color: Text)
  SvgStrokeCircle(cx: Float, cy: Float, r: Float, color: Text, line_width: Float)
  SvgLine(x1: Float, y1: Float, x2: Float, y2: Float, color: Text, line_width: Float)
  SvgPolyline(
    points: List((Float, Float)),
    fill_color: Option(Text),
    stroke_color: Option(Text),
    line_width: Float,
    closed?: Bool
  )
  SvgText(x: Float, y: Float, text: Text, color: Text, font_size: Float, bold?: Bool)
end

## Complete rendered vector scene with intrinsic width/height and flattened primitives.
struct SvgScene
  width: Float
  height: Float
  primitives: List(SvgPrimitive)
end

## 2D affine matrix `[a c e; b d f]` plus inherited presentation styles.
struct SvgCtx
  a: Float
  b: Float
  c: Float
  d: Float
  e: Float
  f: Float
  scale_avg: Float
  fill: Option(Text)
  stroke: Option(Text)
  stroke_width: Float
  current_color: Text
  font_size: Float
end

fn min_f(a: Float, b: Float) : Float
  if a < b: a else: b
end

fn max_f(a: Float, b: Float) : Float
  if a > b: a else: b
end

fn parse_svg_float(raw: Text) : Option(Float)
  t = raw.trim
  return None if t.empty?
  case Css.parse_float_lenient(t)
    Some(v): Some(v)
    None:
      case Css.parse_length(t)
        Some(Css.LenPx(v)): Some(v)
        Some(Css.LenEm(v)): Some(v * 16.0)
        Some(Css.LenRem(v)): Some(v * 16.0)
        Some(_): None
        None: None
      end
  end
end

fn split_svg_numbers(raw: Text) : List(Float)
  bs = raw.bytes
  n = bs.size
  var out = []
  var i = 0
  while i < n
    while i < n
      b = (bs.get(i) or 0).to_int
      if b == 32 or b == 44 or b == 9 or b == 10 or b == 13
        i += 1
      else
        break
      end
    end
    break if i >= n
    start = i
    var seen_dot? = false
    if i < n and ((bs.get(i) or 0).to_int == 45 or (bs.get(i) or 0).to_int == 43)
      i += 1
    end
    while i < n
      b = (bs.get(i) or 0).to_int
      if b >= 48 and b <= 57
        i += 1
      else if b == 46 and not seen_dot?
        seen_dot? = true
        i += 1
      else if (b == 101 or b == 69) and i + 1 < n
        i += 1
        nb = (bs.get(i) or 0).to_int
        if nb == 45 or nb == 43
          i += 1
        end
      else
        break
      end
    end
    if i > start
      tok = bs.slice(start, i).decode_utf8 or ""
      parsed = case tok.to_float
        Some(v): Some(v)
        None: Css.parse_float_lenient(tok)
      end
      if parsed is Some(v)
        out = out.append(v)
      end
    else
      i += 1
    end
  end
  out
end

fn parse_viewbox(raw: Text) : Option((Float, Float, Float, Float))
  nums = split_svg_numbers(raw)
  return None if nums.size < 4
  w = nums.get(2) or 0.0
  h = nums.get(3) or 0.0
  return None if w <= 0.0 or h <= 0.0
  Some((nums.get(0) or 0.0, nums.get(1) or 0.0, w, h))
end

## Returns intrinsic `(width, height)` in CSS pixels for DOM `<svg>` element `node_id`.
fn intrinsic_size(doc: Dom.Document, node_id: Int) : (Float, Float)
  w_opt = case Dom.attr(doc, node_id, "width")
    Some(w): parse_svg_float(w)
    None: None
  end
  h_opt = case Dom.attr(doc, node_id, "height")
    Some(h): parse_svg_float(h)
    None: None
  end
  vb_opt = case Dom.attr(doc, node_id, "viewbox")
    Some(vb): parse_viewbox(vb)
    None:
      case Dom.attr(doc, node_id, "viewBox")
        Some(vb2): parse_viewbox(vb2)
        None: None
      end
  end
  case (w_opt, h_opt)
    (Some(w), Some(h)): (max_f(w, 1.0), max_f(h, 1.0))
    (Some(w), None):
      case vb_opt
        Some((_, _, vbw, vbh)): (max_f(w, 1.0), max_f(w * vbh / vbw, 1.0))
        None: (max_f(w, 1.0), 24.0)
      end
    (None, Some(h)):
      case vb_opt
        Some((_, _, vbw, vbh)): (max_f(h * vbw / vbh, 1.0), max_f(h, 1.0))
        None: (24.0, max_f(h, 1.0))
      end
    (None, None):
      case vb_opt
        Some((_, _, vbw, vbh)): (max_f(vbw, 1.0), max_f(vbh, 1.0))
        None: (24.0, 24.0)
      end
  end
end

fn sqrt_f(v: Float) : Float
  return 0.0 if v <= 0.0
  var g = if v > 1.0: v / 2.0 else: 1.0
  var k = 0
  while k < 8
    g = 0.5 * (g + v / g)
    k += 1
  end
  g
end

fn wrap_angle(rad: Float) : Float
  pi_f = 3.141592653589793
  two_pi_f = 6.283185307179586
  var x = rad
  while x > pi_f
    x -= two_pi_f
  end
  while x < -pi_f
    x += two_pi_f
  end
  x
end

fn sin_f(rad: Float) : Float
  pi_f = 3.141592653589793
  half_pi_f = 1.5707963267948966
  var x = wrap_angle(rad)
  if x > half_pi_f
    x = pi_f - x
  else if x < -half_pi_f
    x = -pi_f - x
  end
  x2 = x * x
  x * (1.0 - x2 / 6.0 + (x2 * x2) / 120.0 - (x2 * x2 * x2) / 5040.0)
end

fn cos_f(rad: Float) : Float
  sin_f(rad + 1.5707963267948966)
end

fn mul_matrix(ctx: SvgCtx, a2: Float, b2: Float, c2: Float, d2: Float, e2: Float, f2: Float) : SvgCtx
  na = ctx.a * a2 + ctx.c * b2
  nb = ctx.b * a2 + ctx.d * b2
  nc = ctx.a * c2 + ctx.c * d2
  nd = ctx.b * c2 + ctx.d * d2
  ne = ctx.a * e2 + ctx.c * f2 + ctx.e
  nf = ctx.b * e2 + ctx.d * f2 + ctx.f
  s = sqrt_f((na * nd - nb * nc).abs)
  var upd = ctx
  upd.a = na
  upd.b = nb
  upd.c = nc
  upd.d = nd
  upd.e = ne
  upd.f = nf
  upd.scale_avg = if s > 0.0001: s else: ctx.scale_avg
  upd
end

fn xform_pt(ctx: SvgCtx, x: Float, y: Float) : (Float, Float)
  (ctx.a * x + ctx.c * y + ctx.e, ctx.b * x + ctx.d * y + ctx.f)
end

fn deg_to_rad(deg: Float) : Float
  deg * 3.141592653589793 / 180.0
end

fn apply_svg_transform(ctx: SvgCtx, raw: Text) : SvgCtx
  t = raw.trim
  return ctx if t.empty?
  var cur = ctx
  bs = t.bytes
  n = bs.size
  var i = 0
  while i < n
    while i < n and (bs.get(i) or 0).to_int <= 44
      i += 1
    end
    break if i >= n
    fn_start = i
    while i < n and (bs.get(i) or 0).to_int != 40
      i += 1
    end
    break if i >= n
    fname = (bs.slice(fn_start, i).decode_utf8 or "").trim.ascii_lowercase
    i += 1
    arg_start = i
    while i < n and (bs.get(i) or 0).to_int != 41
      i += 1
    end
    args = split_svg_numbers(bs.slice(arg_start, i).decode_utf8 or "")
    if i < n
      i += 1
    end
    if fname == "translate"
      dx = args.get(0) or 0.0
      dy = args.get(1) or 0.0
      cur = mul_matrix(cur, 1.0, 0.0, 0.0, 1.0, dx, dy)
    else if fname == "scale"
      sx = args.get(0) or 1.0
      sy = args.get(1) or sx
      cur = mul_matrix(cur, sx, 0.0, 0.0, sy, 0.0, 0.0)
    else if fname == "rotate"
      ang = deg_to_rad(args.get(0) or 0.0)
      c = cos_f(ang)
      s = sin_f(ang)
      if args.size >= 3
        cx = args.get(1) or 0.0
        cy = args.get(2) or 0.0
        cur = mul_matrix(cur, 1.0, 0.0, 0.0, 1.0, cx, cy)
        cur = mul_matrix(cur, c, s, -s, c, 0.0, 0.0)
        cur = mul_matrix(cur, 1.0, 0.0, 0.0, 1.0, -cx, -cy)
      else
        cur = mul_matrix(cur, c, s, -s, c, 0.0, 0.0)
      end
    end
  end
  cur
end

fn parse_paint_color(raw: Text, current_color: Text) : Option(Option(Text))
  low = raw.trim.ascii_lowercase
  return None if low.empty?
  return Some(None) if low == "none" or low == "transparent"
  if low == "currentcolor"
    return Some(Some(current_color))
  end
  case Css.parse_color(raw.trim)
    Some(c): Some(Some(Css.color_to_css(c)))
    None: None
  end
end

fn resolve_elem_ctx(doc: Dom.Document, node_id: Int, parent: SvgCtx) : SvgCtx
  var ctx = parent
  attrs = Dom.attrs_of(doc, node_id)
  var style_str = ""
  var transform_str = ""
  for (ak, av) in attrs
    k = ak.ascii_lowercase
    if k == "style"
      style_str = av
    else if k == "transform"
      transform_str = av
    else if k == "color"
      if parse_paint_color(av, ctx.current_color) is Some(Some(c))
        ctx.current_color = c
      end
    else if k == "fill"
      if parse_paint_color(av, ctx.current_color) is Some(fopt)
        ctx.fill = fopt
      end
    else if k == "stroke"
      if parse_paint_color(av, ctx.current_color) is Some(sopt)
        ctx.stroke = sopt
      end
    else if k == "stroke-width"
      if parse_svg_float(av) is Some(sw)
        ctx.stroke_width = max_f(sw, 0.0)
      end
    else if k == "font-size"
      if parse_svg_float(av) is Some(fs)
        ctx.font_size = max_f(fs, 4.0)
      end
    end
  end
  if not style_str.empty?
    for d in Css.parse_declarations(style_str)
      if d.property == "color"
        if parse_paint_color(d.value, ctx.current_color) is Some(Some(c))
          ctx.current_color = c
        end
      else if d.property == "fill"
        if parse_paint_color(d.value, ctx.current_color) is Some(fopt)
          ctx.fill = fopt
        end
      else if d.property == "stroke"
        if parse_paint_color(d.value, ctx.current_color) is Some(sopt)
          ctx.stroke = sopt
        end
      else if d.property == "stroke-width"
        if parse_svg_float(d.value) is Some(sw)
          ctx.stroke_width = max_f(sw, 0.0)
        end
      else if d.property == "font-size"
        if parse_svg_float(d.value) is Some(fs)
          ctx.font_size = max_f(fs, 4.0)
        end
      end
    end
  end
  if not transform_str.empty?
    ctx = apply_svg_transform(ctx, transform_str)
  end
  ctx
end

fn num_attr(doc: Dom.Document, node_id: Int, name: Text, def_val: Float) : Float
  case Dom.attr(doc, node_id, name)
    Some(v): parse_svg_float(v) or def_val
    None: def_val
  end
end

fn skip_path_sep(bs: Bytes, n: Int, idx: Int) : Int
  var i = idx
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 32 or b == 44 or b == 9 or b == 10 or b == 13
      i += 1
    else
      break
    end
  end
  i
end

fn next_path_float(bs: Bytes, n: Int, start_idx: Int) : Option((Float, Int))
  var i = skip_path_sep(bs, n, start_idx)
  return None if i >= n
  var sign = 1.0
  b0 = (bs.get(i) or 0).to_int
  if b0 == 45
    sign = -1.0
    i += 1
  else if b0 == 43
    i += 1
  end
  var int_part = 0.0
  var has_digits? = false
  while i < n
    c = (bs.get(i) or 0).to_int
    if c >= 48 and c <= 57
      int_part = int_part * 10.0 + (c - 48).to_float
      has_digits? = true
      i += 1
    else
      break
    end
  end
  var frac_part = 0.0
  var frac_div = 1.0
  if i < n and (bs.get(i) or 0).to_int == 46
    i += 1
    while i < n
      c = (bs.get(i) or 0).to_int
      if c >= 48 and c <= 57
        frac_part = frac_part * 10.0 + (c - 48).to_float
        frac_div = frac_div * 10.0
        has_digits? = true
        i += 1
      else
        break
      end
    end
  end
  return None if not has_digits?
  var val = sign * (int_part + frac_part / frac_div)
  if i < n
    eb = (bs.get(i) or 0).to_int
    if eb == 101 or eb == 69
      exp_saved = i
      var j = i + 1
      var exp_neg? = false
      if j < n
        sb = (bs.get(j) or 0).to_int
        if sb == 45
          exp_neg? = true
          j += 1
        else if sb == 43
          j += 1
        end
      end
      var exp_val = 0
      var exp_digits? = false
      while j < n
        dc = (bs.get(j) or 0).to_int
        if dc >= 48 and dc <= 57
          exp_val = exp_val * 10 + (dc - 48)
          exp_digits? = true
          j += 1
        else
          break
        end
      end
      if exp_digits?
        i = j
        capped = if exp_val > 40: 40 else: exp_val
        var s = 1.0
        var ek = 0
        while ek < capped
          s = s * 10.0
          ek += 1
        end
        if exp_neg?
          val = val / s
        else
          val = val * s
        end
      else
        i = exp_saved
      end
    end
  end
  Some((val, i))
end

fn curve_steps_for_span(span_px: Float, max_steps: Int) : Int
  if span_px < 3.5
    1
  else if span_px < 9.0
    if max_steps < 2: max_steps else: 2
  else
    max_steps
  end
end

fn far_enough?(pts: List((Float, Float)), pt: (Float, Float)) : Bool
  if pts.last is Some(prev)
    (pt.0 - prev.0).abs + (pt.1 - prev.1).abs >= 0.35
  else
    true
  end
end

fn sample_quad_pts(
  ctx: SvgCtx,
  pts_in: List((Float, Float)),
  total_in: Int,
  cx: Float,
  cy: Float,
  ax1: Float,
  ay1: Float,
  ax2: Float,
  ay2: Float,
  max_steps: Int
) : (List((Float, Float)), Int)
  var pts = pts_in
  var total = total_in
  if pts.empty?
    pts = [xform_pt(ctx, cx, cy)]
    total += 1
  end
  span_px = ((ax1 - cx).abs + (ay1 - cy).abs + (ax2 - ax1).abs + (ay2 - ay1).abs) * ctx.scale_avg
  steps = curve_steps_for_span(span_px, max_steps)
  var k = 1
  while k <= steps
    t = k.to_float / steps.to_float
    u = 1.0 - t
    px = u * u * cx + 2.0 * u * t * ax1 + t * t * ax2
    py = u * u * cy + 2.0 * u * t * ay1 + t * t * ay2
    npt = xform_pt(ctx, px, py)
    if far_enough?(pts, npt)
      pts = pts.append(npt)
      total += 1
    end
    k += 1
  end
  (pts, total)
end

fn sample_cubic_pts(
  ctx: SvgCtx,
  pts_in: List((Float, Float)),
  total_in: Int,
  cx: Float,
  cy: Float,
  ax1: Float,
  ay1: Float,
  ax2: Float,
  ay2: Float,
  ax3: Float,
  ay3: Float,
  max_steps: Int
) : (List((Float, Float)), Int)
  var pts = pts_in
  var total = total_in
  if pts.empty?
    pts = [xform_pt(ctx, cx, cy)]
    total += 1
  end
  span_px = (
    (ax1 - cx).abs +
      (ay1 - cy).abs +
      (ax2 - ax1).abs +
      (ay2 - ay1).abs +
      (ax3 - ax2).abs +
      (ay3 - ay2).abs
  ) *
    ctx.scale_avg
  steps = curve_steps_for_span(span_px, max_steps)
  var k = 1
  while k <= steps
    t = k.to_float / steps.to_float
    u = 1.0 - t
    px = u * u * u * cx + 3.0 * u * u * t * ax1 + 3.0 * u * t * t * ax2 + t * t * t * ax3
    py = u * u * u * cy + 3.0 * u * u * t * ay1 + 3.0 * u * t * t * ay2 + t * t * t * ay3
    npt = xform_pt(ctx, px, py)
    if far_enough?(pts, npt)
      pts = pts.append(npt)
      total += 1
    end
    k += 1
  end
  (pts, total)
end

fn path_to_subpaths(d: Text, ctx: SvgCtx) : List((List((Float, Float)), Bool))
  bs = d.bytes
  n = bs.size
  cubic_steps = if n > 400: 2 else: 4
  quad_steps = if n > 400: 2 else: 4
  max_path_pts = 1500
  var subpaths = []
  var cur_pts = []
  var total_pts = 0
  var cx = 0.0
  var cy = 0.0
  var sx = 0.0
  var sy = 0.0
  var last_ctrl_x = 0.0
  var last_ctrl_y = 0.0
  var last_cmd_b = 0
  var i = 0
  var cmd_b = 0
  while i < n and total_pts < max_path_pts
    i = skip_path_sep(bs, n, i)
    break if i >= n
    b = (bs.get(i) or 0).to_int
    if (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
      cmd_b = b
      i += 1
      if cmd_b == 90 or cmd_b == 122
        if not cur_pts.empty?
          subpaths = subpaths.append((cur_pts, true))
          cur_pts = []
        end
        cx = sx
        cy = sy
        last_ctrl_x = cx
        last_ctrl_y = cy
        last_cmd_b = cmd_b
        continue
      end
    end
    break if cmd_b == 0
    if cmd_b == 77 or cmd_b == 109
      if next_path_float(bs, n, i) is Some((x0, i1))
        if next_path_float(bs, n, i1) is Some((y0, i2))
          rel? = cmd_b == 109
          nx = if rel?: cx + x0 else: x0
          ny = if rel?: cy + y0 else: y0
          if not cur_pts.empty?
            subpaths = subpaths.append((cur_pts, false))
          end
          cur_pts = [xform_pt(ctx, nx, ny)]
          total_pts += 1
          cx = nx
          cy = ny
          sx = nx
          sy = ny
          last_ctrl_x = nx
          last_ctrl_y = ny
          last_cmd_b = cmd_b
          i = i2
          cmd_b = if rel?: 108 else: 76
          continue
        end
      end
      break
    else if cmd_b == 76 or cmd_b == 108
      if next_path_float(bs, n, i) is Some((x0, i1))
        if next_path_float(bs, n, i1) is Some((y0, i2))
          rel? = cmd_b == 108
          nx = if rel?: cx + x0 else: x0
          ny = if rel?: cy + y0 else: y0
          if cur_pts.empty?
            cur_pts = [xform_pt(ctx, cx, cy)]
            total_pts += 1
          end
          npt = xform_pt(ctx, nx, ny)
          if far_enough?(cur_pts, npt)
            cur_pts = cur_pts.append(npt)
            total_pts += 1
          end
          cx = nx
          cy = ny
          last_ctrl_x = nx
          last_ctrl_y = ny
          last_cmd_b = cmd_b
          i = i2
          continue
        end
      end
      break
    else if cmd_b == 72 or cmd_b == 104
      if next_path_float(bs, n, i) is Some((x0, i1))
        nx = if cmd_b == 104: cx + x0 else: x0
        if cur_pts.empty?
          cur_pts = [xform_pt(ctx, cx, cy)]
          total_pts += 1
        end
        npt = xform_pt(ctx, nx, cy)
        if far_enough?(cur_pts, npt)
          cur_pts = cur_pts.append(npt)
          total_pts += 1
        end
        cx = nx
        last_ctrl_x = cx
        last_ctrl_y = cy
        last_cmd_b = cmd_b
        i = i1
        continue
      end
      break
    else if cmd_b == 86 or cmd_b == 118
      if next_path_float(bs, n, i) is Some((y0, i1))
        ny = if cmd_b == 118: cy + y0 else: y0
        if cur_pts.empty?
          cur_pts = [xform_pt(ctx, cx, cy)]
          total_pts += 1
        end
        npt = xform_pt(ctx, cx, ny)
        if far_enough?(cur_pts, npt)
          cur_pts = cur_pts.append(npt)
          total_pts += 1
        end
        cy = ny
        last_ctrl_x = cx
        last_ctrl_y = cy
        last_cmd_b = cmd_b
        i = i1
        continue
      end
      break
    else if cmd_b == 81 or cmd_b == 113
      if next_path_float(bs, n, i) is Some((x1, i1)) and
        next_path_float(bs, n, i1) is Some((y1, i2)) and
        next_path_float(bs, n, i2) is Some((x2, i3)) and
        next_path_float(bs, n, i3) is Some((y2, i4))
        rel? = cmd_b == 113
        ax1 = if rel?: cx + x1 else: x1
        ay1 = if rel?: cy + y1 else: y1
        ax2 = if rel?: cx + x2 else: x2
        ay2 = if rel?: cy + y2 else: y2
        qres = sample_quad_pts(ctx, cur_pts, total_pts, cx, cy, ax1, ay1, ax2, ay2, quad_steps)
        cur_pts = qres.0
        total_pts = qres.1
        last_ctrl_x = ax1
        last_ctrl_y = ay1
        last_cmd_b = cmd_b
        cx = ax2
        cy = ay2
        i = i4
        continue
      end
      break
    else if cmd_b == 84 or cmd_b == 116
      if next_path_float(bs, n, i) is Some((x2, i1)) and
        next_path_float(bs, n, i1) is Some((y2, i2))
        rel? = cmd_b == 116
        reflect_q? = last_cmd_b == 81 or last_cmd_b == 113 or last_cmd_b == 84 or last_cmd_b == 116
        ax1 = if reflect_q?: 2.0 * cx - last_ctrl_x else: cx
        ay1 = if reflect_q?: 2.0 * cy - last_ctrl_y else: cy
        ax2 = if rel?: cx + x2 else: x2
        ay2 = if rel?: cy + y2 else: y2
        tres = sample_quad_pts(ctx, cur_pts, total_pts, cx, cy, ax1, ay1, ax2, ay2, quad_steps)
        cur_pts = tres.0
        total_pts = tres.1
        last_ctrl_x = ax1
        last_ctrl_y = ay1
        last_cmd_b = cmd_b
        cx = ax2
        cy = ay2
        i = i2
        continue
      end
      break
    else if cmd_b == 67 or cmd_b == 99
      if next_path_float(bs, n, i) is Some((x1, i1)) and
        next_path_float(bs, n, i1) is Some((y1, i2)) and
        next_path_float(bs, n, i2) is Some((x2, i3)) and
        next_path_float(bs, n, i3) is Some((y2, i4)) and
        next_path_float(bs, n, i4) is Some((x3, i5)) and
        next_path_float(bs, n, i5) is Some((y3, i6))
        rel? = cmd_b == 99
        ax1 = if rel?: cx + x1 else: x1
        ay1 = if rel?: cy + y1 else: y1
        ax2 = if rel?: cx + x2 else: x2
        ay2 = if rel?: cy + y2 else: y2
        ax3 = if rel?: cx + x3 else: x3
        ay3 = if rel?: cy + y3 else: y3
        cres = sample_cubic_pts(
          ctx,
          cur_pts,
          total_pts,
          cx,
          cy,
          ax1,
          ay1,
          ax2,
          ay2,
          ax3,
          ay3,
          cubic_steps
        )
        cur_pts = cres.0
        total_pts = cres.1
        last_ctrl_x = ax2
        last_ctrl_y = ay2
        last_cmd_b = cmd_b
        cx = ax3
        cy = ay3
        i = i6
        continue
      end
      break
    else if cmd_b == 83 or cmd_b == 115
      if next_path_float(bs, n, i) is Some((x2, i1)) and
        next_path_float(bs, n, i1) is Some((y2, i2)) and
        next_path_float(bs, n, i2) is Some((x3, i3)) and
        next_path_float(bs, n, i3) is Some((y3, i4))
        rel? = cmd_b == 115
        reflect_c? = last_cmd_b == 67 or last_cmd_b == 99 or last_cmd_b == 83 or last_cmd_b == 115
        ax1 = if reflect_c?: 2.0 * cx - last_ctrl_x else: cx
        ay1 = if reflect_c?: 2.0 * cy - last_ctrl_y else: cy
        ax2 = if rel?: cx + x2 else: x2
        ay2 = if rel?: cy + y2 else: y2
        ax3 = if rel?: cx + x3 else: x3
        ay3 = if rel?: cy + y3 else: y3
        sres = sample_cubic_pts(
          ctx,
          cur_pts,
          total_pts,
          cx,
          cy,
          ax1,
          ay1,
          ax2,
          ay2,
          ax3,
          ay3,
          cubic_steps
        )
        cur_pts = sres.0
        total_pts = sres.1
        last_ctrl_x = ax2
        last_ctrl_y = ay2
        last_cmd_b = cmd_b
        cx = ax3
        cy = ay3
        i = i4
        continue
      end
      break
    else if cmd_b == 65 or cmd_b == 97
      if next_path_float(bs, n, i) is Some((_, i1)) and
        next_path_float(bs, n, i1) is Some((_, i2)) and
        next_path_float(bs, n, i2) is Some((_, i3)) and
        next_path_float(bs, n, i3) is Some((_, i4)) and
        next_path_float(bs, n, i4) is Some((_, i5)) and
        next_path_float(bs, n, i5) is Some((x0, i6)) and
        next_path_float(bs, n, i6) is Some((y0, i7))
        rel? = cmd_b == 97
        nx = if rel?: cx + x0 else: x0
        ny = if rel?: cy + y0 else: y0
        if cur_pts.empty?
          cur_pts = [xform_pt(ctx, cx, cy)]
          total_pts += 1
        end
        npt = xform_pt(ctx, nx, ny)
        if far_enough?(cur_pts, npt)
          cur_pts = cur_pts.append(npt)
          total_pts += 1
        end
        cx = nx
        cy = ny
        last_ctrl_x = cx
        last_ctrl_y = cy
        last_cmd_b = cmd_b
        i = i7
        continue
      end
      break
    else
      break
    end
  end
  if not cur_pts.empty?
    subpaths = subpaths.append((cur_pts, false))
  end
  subpaths
end

fn render_svg_node(
  doc: Dom.Document,
  node_id: Int,
  parent_ctx: SvgCtx,
  acc: List(SvgPrimitive),
  depth: Int
) : List(SvgPrimitive)
  return acc if depth > 24 or acc.size >= 512
  tag = case Dom.tag_of(doc, node_id)
    Some(t): t
    None: return acc
  end
  return acc if tag == "defs" or
    tag == "title" or
    tag == "desc" or
    tag == "metadata" or
    tag == "style" or
    tag == "clippath" or
    tag == "mask"
  ctx = resolve_elem_ctx(doc, node_id, parent_ctx)
  lw = max_f(ctx.stroke_width * ctx.scale_avg, 1.0)
  var out = acc

  if tag == "g" or tag == "svg" or tag == "a" or tag == "symbol"
    if doc.nodes.get(node_id) is Some(n)
      for cid in n.children
        out = render_svg_node(doc, cid, ctx, out, depth + 1)
        break if out.size >= 512
      end
    end
  else if tag == "rect"
    rx_val = num_attr(doc, node_id, "x", 0.0)
    ry_val = num_attr(doc, node_id, "y", 0.0)
    rw = num_attr(doc, node_id, "width", 0.0)
    rh = num_attr(doc, node_id, "height", 0.0)
    rr = num_attr(doc, node_id, "rx", 0.0) * ctx.scale_avg
    if rw > 0.0 and rh > 0.0
      (p0x, p0y) = xform_pt(ctx, rx_val, ry_val)
      (p1x, p1y) = xform_pt(ctx, rx_val + rw, ry_val + rh)
      x0 = min_f(p0x, p1x)
      y0 = min_f(p0y, p1y)
      w0 = (p1x - p0x).abs
      h0 = (p1y - p0y).abs
      if ctx.fill is Some(fc)
        out = out.append(SvgFillRect(x: x0, y: y0, w: w0, h: h0, color: fc, radius: rr))
      end
      if ctx.stroke is Some(sc) and ctx.stroke_width > 0.0
        out = out.append(
          SvgStrokeRect(x: x0, y: y0, w: w0, h: h0, color: sc, line_width: lw, radius: rr)
        )
      end
    end
  else if tag == "circle"
    rcx = num_attr(doc, node_id, "cx", 0.0)
    rcy = num_attr(doc, node_id, "cy", 0.0)
    r_val = num_attr(doc, node_id, "r", 0.0)
    if r_val > 0.0
      (px, py) = xform_pt(ctx, rcx, rcy)
      sr = r_val * ctx.scale_avg
      if ctx.fill is Some(fc)
        out = out.append(SvgFillCircle(cx: px, cy: py, r: sr, color: fc))
      end
      if ctx.stroke is Some(sc) and ctx.stroke_width > 0.0
        out = out.append(SvgStrokeCircle(cx: px, cy: py, r: sr, color: sc, line_width: lw))
      end
    end
  else if tag == "ellipse"
    rcx = num_attr(doc, node_id, "cx", 0.0)
    rcy = num_attr(doc, node_id, "cy", 0.0)
    erx = num_attr(doc, node_id, "rx", 0.0)
    ery = num_attr(doc, node_id, "ry", 0.0)
    if erx > 0.0 and ery > 0.0
      var pts = []
      var k = 0
      while k < 20
        ang = 2.0 * 3.141592653589793 * k.to_float / 20.0
        pts = pts.append(xform_pt(ctx, rcx + erx * cos_f(ang), rcy + ery * sin_f(ang)))
        k += 1
      end
      sc = if ctx.stroke_width > 0.0: ctx.stroke else: None
      if ctx.fill is Some(_) or sc is Some(_)
        out = out.append(
          SvgPolyline(
            points: pts,
            fill_color: ctx.fill,
            stroke_color: sc,
            line_width: lw,
            closed?: true
          )
        )
      end
    end
  else if tag == "line"
    x1 = num_attr(doc, node_id, "x1", 0.0)
    y1 = num_attr(doc, node_id, "y1", 0.0)
    x2 = num_attr(doc, node_id, "x2", 0.0)
    y2 = num_attr(doc, node_id, "y2", 0.0)
    (px1, py1) = xform_pt(ctx, x1, y1)
    (px2, py2) = xform_pt(ctx, x2, y2)
    sc = ctx.stroke or ctx.current_color
    if ctx.stroke_width > 0.0 and ctx.stroke is Some(_)
      out = out.append(SvgLine(x1: px1, y1: py1, x2: px2, y2: py2, color: sc, line_width: lw))
    end
  else if tag == "polyline" or tag == "polygon"
    nums = split_svg_numbers(Dom.attr(doc, node_id, "points") or "")
    var pts = []
    var i = 0
    while i + 1 < nums.size
      pts = pts.append(xform_pt(ctx, nums.get(i) or 0.0, nums.get(i + 1) or 0.0))
      i += 2
    end
    if pts.size >= 2
      sc = if ctx.stroke_width > 0.0: ctx.stroke else: None
      fc = if tag == "polygon": ctx.fill else: None
      out = out.append(
        SvgPolyline(
          points: pts,
          fill_color: fc,
          stroke_color: sc,
          line_width: lw,
          closed?: tag == "polygon"
        )
      )
    end
  else if tag == "path"
    d_attr = Dom.attr(doc, node_id, "d") or ""
    if not d_attr.trim.empty?
      sc = if ctx.stroke_width > 0.0: ctx.stroke else: None
      for (pts, closed?) in path_to_subpaths(d_attr, ctx)
        continue if pts.size < 2
        out = out.append(
          SvgPolyline(
            points: pts,
            fill_color: ctx.fill,
            stroke_color: sc,
            line_width: lw,
            closed?: closed? or ctx.fill is Some(_)
          )
        )
      end
    end
  else if tag == "text"
    txt = Dom.inner_text(doc, node_id)
    if not txt.empty?
      tx = num_attr(doc, node_id, "x", 0.0)
      ty = num_attr(doc, node_id, "y", ctx.font_size)
      (px, py) = xform_pt(ctx, tx, ty)
      sfs = max_f(ctx.font_size * ctx.scale_avg, 8.0)
      col = ctx.fill or ctx.current_color
      bold? = (Dom.attr(doc, node_id, "font-weight") or "").contains?("bold")
      out = out.append(
        SvgText(x: px, y: py - sfs * 0.85, text: txt, color: col, font_size: sfs, bold?: bold?)
      )
    end
  end
  out
end

## Renders an inline DOM `<svg>` element `svg_node_id` scaled into destination rectangle `(dst_x, dst_y, dst_w, dst_h)`.
fn render_dom_svg(
  doc: Dom.Document,
  svg_node_id: Int,
  dst_x: Float,
  dst_y: Float,
  dst_w: Float,
  dst_h: Float,
  inherited_color: Text
) : SvgScene
  (int_w, int_h) = intrinsic_size(doc, svg_node_id)
  vb_opt = case Dom.attr(doc, svg_node_id, "viewbox")
    Some(vb): parse_viewbox(vb)
    None:
      case Dom.attr(doc, svg_node_id, "viewBox")
        Some(vb2): parse_viewbox(vb2)
        None: None
      end
  end
  (vb_x, vb_y, vb_w, vb_h) = vb_opt or (0.0, 0.0, int_w, int_h)
  sx = if vb_w > 0.0: dst_w / vb_w else: 1.0
  sy = if vb_h > 0.0: dst_h / vb_h else: 1.0
  scale = min_f(sx, sy)
  off_x = dst_x + (dst_w - vb_w * scale) / 2.0 - vb_x * scale
  off_y = dst_y + (dst_h - vb_h * scale) / 2.0 - vb_y * scale
  root_ctx = SvgCtx(
    a: scale,
    b: 0.0,
    c: 0.0,
    d: scale,
    e: off_x,
    f: off_y,
    scale_avg: if scale > 0.0001: scale else: 1.0,
    fill: Some("#000000"),
    stroke: None,
    stroke_width: 1.0,
    current_color: inherited_color,
    font_size: 16.0
  )
  prims = render_svg_node(doc, svg_node_id, root_ctx, [], 0)
  SvgScene(width: dst_w, height: dst_h, primitives: prims)
end

## Parses an external or data-URI SVG XML document and renders it into `(dst_x, dst_y, dst_w, dst_h)`.
fn render_svg_text(
  xml: Text,
  dst_x: Float,
  dst_y: Float,
  dst_w: Float,
  dst_h: Float,
  inherited_color: Text
) : SvgScene
  doc = Html.parse(xml)
  case Dom.find_by_tag(doc, "svg").first
    Some(sid): render_dom_svg(doc, sid, dst_x, dst_y, dst_w, dst_h, inherited_color)
    None: SvgScene(width: dst_w, height: dst_h, primitives: [])
  end
end

fn hex_val(b: Int) : Option(Int)
  if b >= 48 and b <= 57
    Some(b - 48)
  else if b >= 65 and b <= 70
    Some(b - 55)
  else if b >= 97 and b <= 102
    Some(b - 87)
  else
    None
  end
end

fn pct_decode(raw: Text) : Text
  bs = raw.bytes
  n = bs.size
  var out = []
  var i = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    if b == 37 and i + 2 < n
      case (hex_val((bs.get(i + 1) or 0).to_int), hex_val((bs.get(i + 2) or 0).to_int))
        (Some(hi), Some(lo)):
          out = out.append(((hi * 16 + lo).to_byte or (0.to_byte or stop "0b")))
          i += 3
          continue
        (_, _): Unit
      end
    end
    out = out.append(bs.get(i) or (0.to_byte or stop "0b"))
    i += 1
  end
  Bytes.from_list(out).decode_utf8 or raw
end

## Decodes a `data:image/svg+xml,...` or `data:image/svg+xml;base64,...` data URI to XML text.
fn decode_data_uri_svg(src: Text) : Option(Text)
  trimmed = src.trim
  low = trimmed.ascii_lowercase
  return None if not low.starts_with?("data:image/svg+xml")
  tbs = trimmed.bytes
  var comma = -1
  var i = 0
  while i < tbs.size
    if (tbs.get(i) or (0.to_byte or stop "0b")).to_int == 44
      comma = i
      break
    end
    i += 1
  end
  return None if comma < 0
  payload = tbs.slice(comma + 1, tbs.size).decode_utf8 or ""
  meta = low.bytes.slice(0, comma).decode_utf8 or ""
  if meta.contains?(";base64")
    cleaned = payload.trim.replace("\r", "").replace("\n", "").replace(" ", "").replace("=", "")
      .replace("+", "-").replace("/", "_")
    bs = try Bytes.from_base64url(cleaned)
    bs.decode_utf8
  else
    Some(pct_decode(payload))
  end
end

test "SVG parser flattens viewBox, rect, circle, line, polygon, path, g transform, and currentColor"
  svg_xml = """
    <svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24">
      <g fill="currentColor" stroke="none">
        <rect x="2" y="2" width="20" height="20" rx="4" fill="#1f3a33"/>
        <circle cx="12" cy="12" r="5" fill="#ffffff"/>
      </g>
      <g transform="translate(2, 2)">
        <path d="M 4 10 L 10 16 L 18 6 Z" fill="none" stroke="#b85c2b" stroke-width="2"/>
        <line x1="0" y1="0" x2="4" y2="4" stroke="#000000" stroke-width="1"/>
      </g>
    </svg>
    """
  scene = render_svg_text(svg_xml, 10.0, 20.0, 48.0, 48.0, "#0ea5e9")
  assert scene.width == 48.0 and scene.height == 48.0
  assert scene.primitives.size == 4
  assert scene.primitives.get(0) ==
    Some(SvgFillRect(x: 14.0, y: 24.0, w: 40.0, h: 40.0, color: "#1f3a33", radius: 8.0))
  assert scene.primitives.get(1) ==
    Some(SvgFillCircle(cx: 34.0, cy: 44.0, r: 10.0, color: "#ffffff"))
  uri = "data:image/svg+xml;utf8,%3Csvg%20viewBox%3D%220%200%2010%2010%22%3E%3Ccircle%20cx%3D%225%22%20cy%3D%225%22%20r%3D%224%22%20fill%3D%22red%22/%3E%3C/svg%3E"
  dec = decode_data_uri_svg(uri) or stop "svg uri"
  assert dec.contains?("<circle")

  # Leading-dot numbers (.5, -.25) plus smooth cubic (s) and smooth quadratic (t) curves
  curve_svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 20 20\"><path d=\"m.5.5c2 0 4 2 6 0s4-.25 5 2q1 2 3 0t3 2z\" fill=\"#000000\"/></svg>"
  c_scene = render_svg_text(curve_svg, 0.0, 0.0, 20.0, 20.0, "#000000")
  assert not c_scene.primitives.empty?
  assert c_scene.primitives.first is
    Some(SvgPolyline(points: pts, fill_color: _, stroke_color: _, line_width: _, closed?: true)) and
    pts.size >= 8
end
