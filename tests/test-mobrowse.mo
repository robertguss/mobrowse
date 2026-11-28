## End-to-end integration tests for the pure-Mo MoBrowse browser engine.
module TestMobrowse
use Http
use Json
use Mobrowse
use Mobrowse.Cookie
use Mobrowse.Css
use Mobrowse.Dom
use Mobrowse.Gzip
use Mobrowse.Js
use Mobrowse.Layout
use Mobrowse.Mcp
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
use Mobrowse.Selector
use Mobrowse.Session
use Mobrowse.Url

test "redirect chains, cookies, external CSS, and display-none filtering work end-to-end"
  html = """
    <!doctype html>
    <html>
      <head>
        <title>Dashboard</title>
        <link rel="stylesheet" href="/static/theme.css">
      </head>
      <body>
        <h1>Hello Reader</h1>
        <p class="banner">Important update</p>
        <div class="secret">Hidden text</div>
        <a href="/next">Next</a>
      </body>
    </html>
    """
  css = """
    .banner { color: #0b57d0; padding: 12px; }
    .secret { display: none; }
    """
  net = Network.fake_scripted([
    (
      "GET",
      "/start",
      [
        Network.Respond(
          response: Http.Response(
            status: 302,
            headers: [("Location", "/dash"), ("Set-Cookie", "session_id=tok42; Path=/; HttpOnly")],
            body: "".bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/dash",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: html.bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/static/theme.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css")],
            body: css.bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/next",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Next</title></head><body><p>Reached next</p></body></html>"
              .bytes
          )
        )
      ]
    )
  ])

  v0 = Session.default_tab(1100.0, 800.0)
  assert Session.navigate(net, v0.state, "http://example.org/start") is Ok(v1)
  assert v1.state.url == "http://example.org/dash"
  assert v1.doc.title == "Dashboard"
  assert Cookie.get(v1.state.cookies, "session_id") == Some("tok42")
  assert v1.state.broken_assets.empty?

  plain = Paint.to_plain_text(v1.doc, v1.styles)
  assert plain.contains?("Important update")
  assert not plain.contains?("Hidden text")

  secret_id = Selector.query_selector(v1.doc, ".secret") or stop "secret"
  assert not Layout.visible?(v1.doc, v1.styles, v1.layout, secret_id)
  banner_id = Selector.query_selector(v1.doc, ".banner") or stop "banner"
  assert Layout.visible?(v1.doc, v1.styles, v1.layout, banner_id)

  # Click link via hit-testing coordinates
  hr = v1.display_list.hit_regions.find(fn(h) h.label == "Next" end) or stop "next hr"
  assert Session.click_at(net, v1, hr.x + 1.0, hr.y + 1.0) is Ok((v2, "navigated"))
  assert v2.doc.title == "Next"
end

test "Hacker News style nested table layout and presentational attributes"
  hn_html = """
    <html>
      <head><title>Hacker News</title></head>
      <body>
        <center>
          <table id="hnmain" width="85%" bgcolor="#f6f6ef" cellpadding="0">
            <tr bgcolor="#ff6600">
              <td><a href="news"><b>Hacker News</b></a> | <a href="newest">new</a></td>
            </tr>
            <tr>
              <td>
                <table cellpadding="2">
                  <tr>
                    <td align="right">1.</td>
                    <td><a href="https://example.org/mo">Show HN: MoBrowse in pure Mo</a></td>
                  </tr>
                  <tr>
                    <td></td>
                    <td>42 points | <a href="item?id=1">12 comments</a></td>
                  </tr>
                </table>
              </td>
            </tr>
          </table>
        </center>
      </body>
    </html>
    """
  view = Mobrowse.render_html(hn_html, "", 1100.0, 800.0)
  assert view.doc.title == "Hacker News"
  assert Layout.overflows_viewport_x(view.layout).empty?
  story_id = Selector.query_selector(view.doc, "a[href^=\"https://\"]") or stop "story"
  assert Dom.inner_text(view.doc, story_id) == "Show HN: MoBrowse in pure Mo"
  svg = Paint.to_svg(view.display_list)
  assert svg.contains?("#ff6600")
  assert svg.contains?("Show HN: MoBrowse in pure Mo")
end

test "responsive flexbox cards adapt between desktop and mobile viewports"
  html = """
    <html>
      <body>
        <div class="cards">
          <div id="c1" class="card">One</div>
          <div id="c2" class="card">Two</div>
          <div id="c3" class="card">Three</div>
        </div>
      </body>
    </html>
    """
  css = """
    .cards { display: flex; gap: 16px; }
    .card { flex-grow: 1; padding: 12px; border: 1px solid #ccc; }
    @media (max-width: 600px) {
      .cards { flex-direction: column; }
    }
    """
  desktop = Mobrowse.render_html(html, css, 1100.0, 800.0)
  c1_d = Layout.box_for_node(desktop.layout, Selector.query_selector(desktop.doc, "#c1") or 0) or
    stop "c1d"
  c2_d = Layout.box_for_node(desktop.layout, Selector.query_selector(desktop.doc, "#c2") or 0) or
    stop "c2d"
  assert c1_d.border_box.y == c2_d.border_box.y
  assert c2_d.border_box.x > c1_d.border_box.x
  assert not Layout.boxes_overlap?(c1_d.border_box, c2_d.border_box)

  mobile = Mobrowse.render_html(html, css, 390.0, 844.0)
  c1_m = Layout.box_for_node(mobile.layout, Selector.query_selector(mobile.doc, "#c1") or 0) or
    stop "c1m"
  c2_m = Layout.box_for_node(mobile.layout, Selector.query_selector(mobile.doc, "#c2") or 0) or
    stop "c2m"
  assert c2_m.border_box.y > c1_m.border_box.y
  assert Layout.overflows_viewport_x(mobile.layout).empty?
end

test "POST form submission encodes fields and updates cookie jar"
  net = Network.fake_scripted([
    (
      "GET",
      "/form",
      [
        Network.Respond(
          response: Http.reply(
            200,
            "<html><body><form action=\"/submit\" method=\"POST\"><input type=\"text\" name=\"title\" value=\"\"><input type=\"checkbox\" name=\"agree\" value=\"yes\"><button type=\"submit\">Save</button></form></body></html>"
          )
        )
      ]
    ),
    (
      "POST",
      "/submit",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html"), ("Set-Cookie", "saved=1; Path=/")],
            body: "<html><body><p>Saved OK</p></body></html>".bytes
          )
        )
      ]
    )
  ])
  v0 = Session.default_tab(1000.0, 800.0)
  assert Session.navigate(net, v0.state, "http://example.org/form") is Ok(v1)
  form = Dom.forms(v1.doc).first or stop "form"
  inp = form.controls.find(fn(c) c.name == "title" end) or stop "title"
  chk = form.controls.find(fn(c) c.name == "agree" end) or stop "agree"
  v2 = Session.set_input_value(v1, inp.node_id, "Build Browser")
  v3 = Session.toggle_checkbox(v2, chk.node_id)
  assert Session.submit_form(net, v3, form.form_id, None, None) is Ok(v4)
  assert Paint.to_plain_text(v4.doc, v4.styles) == "Saved OK"
  assert Cookie.get(v4.state.cookies, "saved") == Some("1")
  calls = Network.recorded_calls(net)
  post_call = calls.find(fn(c) c.method == "POST" end) or stop "post call"
  assert Url.lossy_utf8(post_call.body) == "title=Build%20Browser&agree=yes"
end

test "v0.2 Pillar 1: transparent HTTP gzip HTML, deflate external CSS, Accept-Encoding, and bomb guard"
  html_gz = Bytes.from_hex(
    "1f8b08000000000002ff358eb10e83300c447fc5f507346277b280d4a1430786ce901805619a284e07faf545d02e37bc3b3d1d5d42f275cb0cb1aee2e8973c044775aec2ae4d6b2eacca01bae4c99c94647e2d50582c6add84353257845878b2680e74f5aae8c89cb231856d1737e06550b518b92474b7cf9ce199caa2fbae7194ffb5be47741d4f325486b6efe171279377dbe931c7cf2ff6953baebd000000"
  ) or
    stop "html_gz"
  css_deflate = Bytes.from_hex(
    "789cd3cb482dca57a85648cecfc92fb2525036483337334bb55648cbcf2bd12dceac4ab55230b228a8b056a855d02b2e4d4252696c6c62686a0a940000cd7b144c"
  ) or
    stop "css_deflate"
  gz_bomb = Bytes.from_hex(
    "1f8b0800000000000203edc13101000000c2a0f54f6d0d0fa000000000000000000000000000000000000000783002532f97204e0000"
  ) or
    stop "gz_bomb"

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
      "/style.css",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/css"), ("Content-Encoding", "deflate")],
            body: css_deflate
          )
        )
      ]
    ),
    (
      "GET",
      "/bomb",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html"), ("Content-Encoding", "gzip")],
            body: gz_bomb
          )
        )
      ]
    )
  ])

  v0 = Session.default_tab(1100.0, 800.0)
  assert Session.navigate(net, v0.state, "http://example.org/page") is Ok(v1)
  assert v1.doc.title == "Compressed Doc"
  assert v1.state.broken_assets.empty?
  assert Paint.to_plain_text(v1.doc, v1.styles) == "Gzip Works\nDeflate CSS OK"
  assert Paint.to_svg(v1.display_list).contains?("#0f766e")

  # Verify Accept-Encoding header sent on wire
  calls = Network.recorded_calls(net)
  page_call = calls.first or stop "page_call"
  ae_hdr = page_call.headers.find(fn(kv) kv.0.ascii_lowercase == "accept-encoding" end) or
    stop "Accept-Encoding header missing"
  assert ae_hdr.1.contains?("gzip") and ae_hdr.1.contains?("deflate")

  # Bomb guard blocks oversized decompressed payload via FetchConfig
  var strict_cfg = Net.default_config()
  strict_cfg.max_decompressed_bytes = 4096
  assert Session.navigate_with_config(net, v0.state, "http://example.org/bomb", strict_cfg) is
    Error(bomb_msg)
  assert bomb_msg.contains?("max_output_bytes")
  assert Gzip.default_max_output_bytes == 524288
end

test "v0.2 Pillar 2 & 3: @layer, @supports, var(), calc(), CSS Grid, position, z-index, and version"
  assert Mobrowse.version == "0.8.0"

  html = """
    <html>
      <body>
        <div id="grid" class="grid">
          <div id="banner" class="banner">Banner</div>
          <div id="aside" class="aside">Aside</div>
          <div id="stage" class="stage">
            <div id="back-box" class="z-back">BACK</div>
            <div id="front-box" class="z-front">FRONT</div>
          </div>
          <div id="toast" class="toast">Fixed Toast</div>
        </div>
      </body>
    </html>
    """
  css = """
    @layer base, components;
    @layer base {
      :root { --unit: .5rem; --accent: #0b57d0; --fallback-used: var(--missing, #15803d); }
      body { margin: 0; }
      .grid { color: #333333; }
    }
    @layer components {
      @supports (display: grid) {
        .grid {
          display: grid;
          grid-template-columns: 120px repeat(2, minmax(0, 1fr));
          gap: calc(var(--unit) * 2);
          width: 600px;
          color: var(--accent);
        }
        .banner { grid-column: span 2 / span 2; background-color: var(--fallback-used); height: 40px; }
        .aside { height: 40px; }
      }
      .stage { position: relative; grid-column: 1 / -1; width: 240px; height: 80px; }
      .z-back { position: absolute; top: 8px; left: 8px; width: 100px; height: 40px; background: #ef4444; z-index: 1; }
      .z-front { position: absolute; top: 8px; left: 8px; width: 100px; height: 40px; background: #22c55e; z-index: 20; }
      .toast { position: fixed; right: 16px; bottom: 12px; width: 100px; height: 30px; z-index: 50; }
    }
    """
  view = Mobrowse.render_html(html, css, 1000.0, 600.0)
  banner_b = Layout.box_for_node(view.layout, Selector.query_selector(view.doc, "#banner") or 0) or
    stop "banner"
  aside_b = Layout.box_for_node(view.layout, Selector.query_selector(view.doc, "#aside") or 0) or
    stop "aside"
  toast_b = Layout.box_for_node(view.layout, Selector.query_selector(view.doc, "#toast") or 0) or
    stop "toast"

  # 600px total with two 16px gaps -> 120px + 224px + 224px; banner spans col0 + gap + col1 = 360px
  assert banner_b.border_box.w == 360.0
  assert aside_b.border_box.y == banner_b.border_box.y
  assert aside_b.border_box.x == 376.0
  assert aside_b.border_box.w == 224.0
  assert toast_b.border_box.x == 1000.0 - 16.0 - 100.0
  assert toast_b.border_box.y == 600.0 - 12.0 - 30.0

  # z-index stacking paints #front-box (#22c55e) AFTER #back-box (#ef4444)
  svg = Paint.to_svg(view.display_list)
  red_idx = (svg.split("#ef4444").first or "").byte_count
  green_idx = (svg.split("#22c55e").first or "").byte_count
  assert green_idx > red_idx
end

test "v0.3: pure-Mo PNG & SVG rendering, overflow clipping, flex-wrap/shrink, min/max-height, box-shadow, :is/:where"
  px = Bytes.from_hex("ff0000ff00ff00ff0000ffffffffffff") or stop "px"
  png_bytes = Png.encode_rgba_png(2, 2, px)
  svg_ext = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"20\" viewBox=\"0 0 20 20\"><circle cx=\"10\" cy=\"10\" r=\"8\" fill=\"#0ea5e9\"/></svg>"

  net = Network.fake_scripted([
    (
      "GET",
      "/v03",
      [
        Network.Respond(
          response: Http.reply(
            200,
            """
            <html>
              <head>
                <title>v0.3 Page</title>
                <style>
                  body { margin: 0; }
                  :where(#card1) { color: #ef4444; }
                  p { color: #0f172a; }
                  div:is(.card, .panel) { box-shadow: 0 4px 10px rgba(0, 0, 0, 0.25); background-color: #ffffff; }
                  .clip-box { overflow: hidden; width: 120px; height: 40px; min-height: 50px; max-height: 50px; border-radius: 6px; }
                  .wrap-row { display: flex; flex-wrap: wrap; gap: 10px; width: 200px; }
                  .witem { width: 90px; height: 24px; flex-shrink: 0; }
                </style>
              </head>
              <body>
                <div id="card1" class="card clip-box">
                  <p id="p1">Clipped Card</p>
                </div>
                <svg id="logo" width="24" height="24" viewBox="0 0 24 24">
                  <rect x="2" y="2" width="20" height="20" fill="#16a34a"/>
                </svg>
                <img src="/badge.png" alt="PNG"/>
                <img src="/icon.svg" alt="SVG"/>
                <div class="wrap-row">
                  <div id="w1" class="witem">A</div>
                  <div id="w2" class="witem">B</div>
                  <div id="w3" class="witem">C</div>
                </div>
              </body>
            </html>
            """
          )
        )
      ]
    ),
    (
      "GET",
      "/badge.png",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/png")],
            body: png_bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/icon.svg",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/svg+xml")],
            body: svg_ext.bytes
          )
        )
      ]
    )
  ])

  v0 = Session.default_tab(800.0, 600.0)
  assert Session.navigate(net, v0.state, "http://example.org/v03") is Ok(v1)
  assert v1.state.broken_assets.empty?
  assert v1.state.network_stats.image_count == 2

  # :where(#card1) has 0 specificity, so `p` (#0f172a) wins over inherited #ef4444
  p1_id = Selector.query_selector(v1.doc, "#p1") or stop "p1"
  assert v1.display_list.commands.any?(fn(c)
    case c
      Paint.DrawText(
        x: _,
        y: _,
        text: t,
        color: col,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | Paint.DrawTextFont(
        x: _,
        y: _,
        text: t,
        font_family: _,
        color: col,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): t.contains?("Clipped Card") and col == "#0f172a"
      Paint.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | Paint.FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | Paint.StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | Paint
        .DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | Paint.PushClip(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _
        ) | Paint.PopClip | Paint.PushOpacity(alpha: _) | Paint.PopOpacity | Paint.BoxShadow(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _,
          dx: _,
          dy: _,
          blur: _,
          color: _
        ) | Paint.FillCircle(cx: _, cy: _, r: _, color: _) | Paint.StrokeCircle(
          cx: _,
          cy: _,
          r: _,
          color: _,
          line_width: _
        ) | Paint.DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _) | Paint
        .DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _): false
    end
  end)

  # min-height/max-height clamp #card1 to 50px
  card_b = Layout.box_for_node(v1.layout, Selector.query_selector(v1.doc, "#card1") or 0) or
    stop "card1"
  assert card_b.border_box.h == 50.0
  _ = p1_id

  # flex-wrap wraps 3rd 90px item inside 200px container (90+10+90=190 fits, +10+90=290 wraps)
  w1 = Layout.box_for_node(v1.layout, Selector.query_selector(v1.doc, "#w1") or 0) or stop "w1"
  w2 = Layout.box_for_node(v1.layout, Selector.query_selector(v1.doc, "#w2") or 0) or stop "w2"
  w3 = Layout.box_for_node(v1.layout, Selector.query_selector(v1.doc, "#w3") or 0) or stop "w3"
  assert w1.border_box.w == 90.0 and w2.border_box.w == 90.0 and w3.border_box.w == 90.0
  assert w2.border_box.y == w1.border_box.y and w3.border_box.y > w1.border_box.y

  # DisplayList has BoxShadow, DrawImage (PNG), FillCircle (external SVG), FillRect (#16a34a inline SVG), balanced PushClip/PopClip
  var pushes = 0
  var pops = 0
  var saw_shadow? = false
  var saw_png? = false
  var saw_circle? = false
  for cmd in v1.display_list.commands
    case cmd
      Paint.PushClip(x: _, y: _, w: _, h: _, radius: _): pushes += 1
      Paint.PopClip: pops += 1
      Paint.PushOpacity(alpha: _) | Paint.PopOpacity: Unit
      Paint.BoxShadow(x: _, y: _, w: _, h: _, radius: _, dx: _, dy: _, blur: _, color: _): saw_shadow? =
      true
      Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: iw, img_h: ih, rgba_b64: _, alt: _):
        if iw == 2 and ih == 2
          saw_png? = true
        end
      Paint.FillCircle(cx: _, cy: _, r: _, color: c):
        if c == "#0ea5e9"
          saw_circle? = true
        end
      Paint.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | Paint.FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | Paint.StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | Paint
        .DrawText(
          x: _,
          y: _,
          text: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) | Paint.DrawTextFont(
          x: _,
          y: _,
          text: _,
          font_family: _,
          color: _,
          font_size: _,
          bold?: _,
          italic?: _,
          monospace?: _,
          underline?: _
        ) | Paint.DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | Paint.StrokeCircle(
          cx: _,
          cy: _,
          r: _,
          color: _,
          line_width: _
        ) | Paint.DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _): Unit
    end
  end
  assert pushes == 1 and pops == 1
  assert saw_shadow? and saw_png? and saw_circle?

  out_svg = Paint.to_svg(v1.display_list)
  assert out_svg.contains?("data:image/png;base64,") and
    out_svg.contains?("<clipPath") and
    out_svg.contains?("#0ea5e9") and
    out_svg.contains?("#16a34a")
end

test "v0.4: baseline JPEG, inline chrome, float/clear, opacity, ::before/::after, text-transform, ellipsis, diff, snapshot, and #fragment"
  jpg_bytes = Bytes.from_hex(
    "ffd8ffe000104a46494600010100000000000000ffdb0043000201010101010201010102020202020403020202020504040304060506060605060606070908060709070606080b08090a0a0a0a0a06080b0c0b0a0c090a0a0affdb004301020202020202050303050a0706070a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0affc00011080008000803011100021101031101ffc40014000100000000000000000000000000000007ffc40014100100000000000000000000000000000000ffc4001501010100000000000000000000000000000809ffc40014110100000000000000000000000000000000ffda000c03010002110311003f000f1dd481ffd9"
  ) or
    stop "jpg"
  net = Network.fake_scripted([
    (
      "GET",
      "/v04",
      [
        Network.Respond(
          response: Http.reply(
            200,
            """
            <html>
              <head>
                <title>v0.4 Showcase</title>
                <style>
                  body { margin: 0; }
                  .thumb { float: right; width: 40px; height: 40px; }
                  .note { clear: both; opacity: 0.6; }
                  .badge::before { content: "["; }
                  .badge::after { content: "]"; }
                  .ell { width: 110px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; text-transform: uppercase; }
                </style>
              </head>
              <body>
                <img class="thumb" src="/pic.jpg" alt="Pic"/>
                <p>Use <code>mo test</code> and <span class="badge">v04</span>.</p>
                <div id="sec" class="note">Cleared translucent section</div>
                <div id="clipme" class="ell">truncate this long title</div>
                <a href="/next">Continue</a>
              </body>
            </html>
            """
          )
        )
      ]
    ),
    (
      "GET",
      "/pic.jpg",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/jpeg")],
            body: jpg_bytes
          )
        )
      ]
    )
  ])

  v0 = Session.default_tab(600.0, 400.0)
  assert Session.navigate(net, v0.state, "http://example.org/v04#sec") is Ok(v1)
  assert v1.state.broken_assets.empty?
  assert v1.state.scroll_y >= 40.0
  assert v1.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 8, img_h: 8, rgba_b64: _, alt: "Pic")
  end)
  assert v1.display_list.commands.contains?(Paint.PushOpacity(alpha: 0.6))
  assert v1.display_list.commands.contains?(Paint.PopOpacity)
  assert v1.display_list.commands.any?(fn(c)
    case c
      Paint.DrawText(
        x: _,
        y: _,
        text: t,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ) | Paint.DrawTextFont(
        x: _,
        y: _,
        text: t,
        font_family: _,
        color: _,
        font_size: _,
        bold?: _,
        italic?: _,
        monospace?: _,
        underline?: _
      ): t.contains?("TRUNCATE") and t.ends_with?("…")
      Paint.FillRect(x: _, y: _, w: _, h: _, color: _, radius: _) | Paint.FillLinearGradient(
        x: _,
        y: _,
        w: _,
        h: _,
        radius: _,
        angle_deg: _,
        stops: _
      ) | Paint.StrokeRect(x: _, y: _, w: _, h: _, color: _, line_width: _, radius: _) | Paint
        .DrawLine(x1: _, y1: _, x2: _, y2: _, color: _, line_width: _) | Paint.PushClip(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _
        ) | Paint.PopClip | Paint.PushOpacity(alpha: _) | Paint.PopOpacity | Paint.BoxShadow(
          x: _,
          y: _,
          w: _,
          h: _,
          radius: _,
          dx: _,
          dy: _,
          blur: _,
          color: _
        ) | Paint.FillCircle(cx: _, cy: _, r: _, color: _) | Paint.StrokeCircle(
          cx: _,
          cy: _,
          r: _,
          color: _,
          line_width: _
        ) | Paint.DrawPolyline(points: _, fill_color: _, stroke_color: _, line_width: _, closed?: _) | Paint
        .DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _): false
    end
  end)
  svg = Paint.to_svg(v1.display_list)
  assert svg.contains?("<g opacity=\"0.6\">")
  snap = Session.agent_snapshot(v1)
  assert snap.refs.any?(fn(r) r.label == "Continue" end)
  assert Paint.diff_display_lists(v0.display_list, v1.display_list).added_count > 0
end

test "v0.5: progressive SOF2 JPEG, picture/srcset, linear-gradient, background-image url(), CSS compaction, select & details"
  prog_jpg = Bytes.from_hex(
    "ffd8ffe000104a46494600010100000000000000ffdb0043000503040404030504040405050506070c08070707070f0b0b090c110f1212110f111113161c1713141a1511111821181a1d1d1f1f1f13172224221e241c1e1f1effdb0043010505050706070e08080e1e1411141e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1effc20011080010001003012200021101031101ffc400160001010100000000000000000000000000060708ffc40014010100000000000000000000000000000000ffda000c030100021003100000013aa67fa58fffc40014100100000000000000000000000000000020ffda00080101000105021fffc4001f1100000309000000000000000000000000001112040513152131516171ffda0008010301013f017f34cfa1d1083ddcb981ffc4001d110001020700000000000000000000000011000506121423416171ffda0008010201013f017886a964b849c736bfffc40014100100000000000000000000000000000020ffda0008010100063f021fffc40014100100000000000000000000000000000020ffda0008010100013f211fffda000c0301000200030000001093ffc4001911010002030000000000000000000000001121417181b1ffda0008010301013f10ee04f50325a27fffc40018110002030000000000000000000000000000315171c1ffda0008010201013f10c48ab24fffc40014100100000000000000000000000000000020ffda0008010100013f101fffd9"
  ) or
    stop "prog jpg"
  bg_png = Png.encode_rgba_png(
    2,
    2,
    Bytes.from_hex("00aa00ff00aa00ff00aa00ff00aa00ff") or stop "bg"
  )
  net = Network.fake_scripted([
    (
      "GET",
      "/v05",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>v0.5 Test</title><style>.grad { background-image: linear-gradient(135deg, #0f172a, #0284c7); width: 200px; height: 40px; } .tile { background-image: url('/bg.png'); width: 40px; height: 40px; }</style></head><body><div class=\"grad\">Grad</div><div class=\"tile\">Tile</div><picture><source type=\"image/avif\" srcset=\"/hero.avif 1x\"/><source srcset=\"/prog.jpg 1x, /hi.jpg 2x\"/><img src=\"/fallback.png\" alt=\"Prog\" width=\"16\" height=\"16\"/></picture><select name=\"plan\"><option value=\"free\" selected>Free Tier</option><option value=\"pro\">Pro Plan</option></select><details><summary>Release Notes</summary><p>Hidden notes body</p></details></body></html>"
              .bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/prog.jpg",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/jpeg")],
            body: prog_jpg
          )
        )
      ]
    ),
    (
      "GET",
      "/bg.png",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/png")],
            body: bg_png
          )
        )
      ]
    )
  ])

  v0 = Session.default_tab(800.0, 600.0)
  assert Session.navigate(net, v0.state, "http://example.org/v05") is Ok(v1)
  assert v1.state.broken_assets.empty?
  assert v1.display_list.commands.any?(fn(c)
    c is Paint.FillLinearGradient(x: _, y: _, w: _, h: _, radius: _, angle_deg: 135.0, stops: _)
  end)
  assert v1.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 16, img_h: 16, rgba_b64: _, alt: "Prog")
  end)
  assert v1.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 2, img_h: 2, rgba_b64: _, alt: "")
  end)

  snap = Session.agent_snapshot(v1)
  sel_r = snap.refs.find(fn(r) r.role == "select" end) or stop "sel"
  assert sel_r.value == Some("Free Tier")
  sum_r = snap.refs.find(fn(r) r.role == "summary" end) or stop "sum"
  assert not snap.text.contains?("Hidden notes body")
  assert Session.click_at(net, v1, sum_r.x + 4.0, sum_r.y + 4.0) is Ok((v2, "toggled_details"))
  assert Session.agent_snapshot(v2).text.contains?("Hidden notes body")

  comp = Css.compact_stylesheet(
    "/* c */ @media print { .a { color: red; } } @keyframes spin { 0% { opacity: 0; } } a:hover { color: red; } .b { animation: spin 1s; color: #0284c7; }",
    1280.0
  )
  assert comp == ".b{color:#0284c7}"
end

test "v0.6: persistent JS + DOM events, preventDefault, localStorage, multi-layer backgrounds, and stdio MCP"
  dot_png = Png.encode_rgba_png(
    2,
    2,
    Bytes.from_hex("0ea5e9ff0ea5e9ff0284c7ff0284c7ff") or Bytes.empty
  )
  html = """
    <html>
      <head>
        <title>v0.6 Demo</title>
        <style>
          .hero { background-image: url(/layer.png), linear-gradient(#0ea5e9, #0369a1); padding: 12px; color: #ffffff; }
          .hidden { display: none; }
        </style>
      </head>
      <body>
        <div class="hero">Banner</div>
        <p id="cnt">0</p>
        <button id="inc" type="button">+1</button>
        <a id="stay" href="/away">Stay Here</a>
        <p id="saved"></p>
        <script>
          var c = 0;
          localStorage.setItem("theme", "ocean");
          document.getElementById("saved").textContent = localStorage.getItem("theme");
          document.getElementById("inc").addEventListener("click", function() {
            c = c + 1;
            document.getElementById("cnt").textContent = "" + c;
            console.log("clicked=" + c);
          });
          document.getElementById("stay").addEventListener("click", function(ev) {
            ev.preventDefault();
            document.getElementById("saved").textContent = "prevented";
          });
        </script>
      </body>
    </html>
    """
  net = Network.fake_scripted([
    ("GET", "/app", [Network.Respond(response: Http.reply(200, html))]),
    (
      "GET",
      "/layer.png",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/png")],
            body: dot_png
          )
        )
      ]
    ),
    ("GET", "/away", [Network.Respond(response: Http.reply(200, "<html><body>Away</body></html>"))])
  ])

  v0 = Session.default_tab(900.0, 600.0)
  assert Session.navigate(net, v0.state, "http://example.org/app") is Ok(v1)
  assert v1.state.broken_assets.empty?
  assert Paint.to_plain_text(v1.doc, v1.styles).contains?("ocean")
  assert v1.display_list.commands.any?(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: 2, img_h: 2, rgba_b64: _, alt: "")
  end)

  snap1 = Session.agent_snapshot(v1)
  inc_r = snap1.refs.find(fn(r) r.role == "button" and r.label == "+1" end) or stop "inc_r"
  stay_r = snap1.refs.find(fn(r) r.role == "link" and r.label == "Stay Here" end) or stop "stay_r"
  assert Session.click_at(net, v1, inc_r.x + 2.0, inc_r.y + 2.0) is Ok((v2, "clicked"))
  assert Paint.to_plain_text(v2.doc, v2.styles).contains?("1")
  assert v2.state.js_state.console_logs == ["clicked=1"]

  assert Session.click_at(net, v2, stay_r.x + 2.0, stay_r.y + 2.0) is Ok((v3, _))
  assert v3.state.url == "http://example.org/app"
  assert Paint.to_plain_text(v3.doc, v3.styles).contains?("prevented")

  (v4, jres) = Session.eval_js(v3, "document.getElementById('cnt').textContent;")
  assert jres.error is None and jres.value == Js.JsStr(val: "1")
  assert v4.state.url == "http://example.org/app"

  # Headless stdio MCP driving navigate -> click -> eval_js -> snapshot
  mcp_net = Network.fake_scripted([
    ("GET", "/app", [Network.Respond(response: Http.reply(200, html))]),
    (
      "GET",
      "/layer.png",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/png")],
            body: dot_png
          )
        )
      ]
    )
  ])
  mcp_con = Console.fake_input([
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}",
    "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_navigate\",\"arguments\":{\"url\":\"http://example.org/app\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_click\",\"arguments\":{\"ref\":1}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_eval_js\",\"arguments\":{\"code\":\"document.getElementById('cnt').textContent\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_snapshot\",\"arguments\":{}}}"
  ])
  assert Mcp.run_stdio(mcp_con, mcp_net, 900.0, 600.0) == Ok(Unit)
  assert mcp_con.printed.size == 5
  assert (mcp_con.printed.get(1) or "").contains?("v0.6 Demo")
  assert (mcp_con.printed.get(2) or "").contains?("clicked=1")
  assert (mcp_con.printed.get(3) or "").contains?("JS result: 1")
  assert (mcp_con.printed.get(4) or "").contains?("Stay Here")
end

test "v0.7: Brotli, GIF/WebP, software rasterizer PNG + diff, async JS + fetch(), and 14-tool MCP"
  ex_br = Bytes.from_hex(
    "13400200c4f7a7da9e655272ada75460da79e6c7e882848b7cf5ff6efa81f26c8bf4c2a2b5e9771486c70105148e895060a57a3e072286ceb7569b1a9ecb26e5f3aa8e87064938d909cc1bff6746989fecfcb20faeb05e6840f1dc5455bbf5a568f1f83cc5d528f0b8a90446f9d45b3e08f0ccf83eff3236b1c07f2c8233b68250542220a1da8a5cd9a41bedb7206493f24fecfe8797b1c9101c0bb7d928c5e172aaeec523e8e5a9fb2b00cf57cbe5f2811b61e15cd58e1fdbeee7ede3754b0cf5fd978951699f24fe043a705c6e213a10a1639cac9eca815e596ebe322d21b4849c31cb34e8ee450eae0be61bb5b43b483e22ef0e348d20564ab599046ad1b82a65b449281c5120b1b674fdd66bee86b41a45d29d3b76a2f85539d180f2cbda5255625bace6bba1abad27c6ca63661234c1ab977d73942aa86b1067dec6d7cf31b8b76e5128b04eb8b76c52c20c"
  ) or
    stop "ex_br"
  gif_bs = Bytes.from_hex(
    "47494638376104000400f000009999990000002c0000000004000400000204848f0905003b"
  ) or
    stop "gif_bs"
  webp_bs = Bytes.from_hex(
    "5249464624000000574542505650384c170000002f03c0000017201048da1f7a8df98ff98f55a05211fd0f00"
  ) or
    stop "webp_bs"
  gif_b64 = Png.rgba_to_base64(gif_bs)
  webp_b64 = Png.rgba_to_base64(webp_bs)
  v07_html = """
    <!doctype html>
    <html>
      <head>
        <title>v0.7 Engine</title>
        <script src="/init.js"></script>
      </head>
      <body>
        <h1>MoBrowse 0.7</h1>
        <p id="status">booting</p>
        <p id="async-out"></p>
        <form id="f" action="/skip">
          <input id="q" name="q" value="alpha"/>
        </form>
        <img src="/logo.gif" width="8" height="8" alt="GIF"/>
        <img src="/hero.webp" width="8" height="8" alt="WebP"/>
        <img src="data:image/gif;base64,#{gif_b64}" width="4" height="4" alt="DGIF"/>
        <img src="data:image/webp;base64,#{webp_b64}" width="4" height="4" alt="DWEBP"/>
        <script>
          const fd = new FormData(document.getElementById('f'));
          const sp = new URLSearchParams('x=1&y=2');
          Promise.resolve(fd.get('q') + ':' + sp.toString()).then(function(s) {
            setTimeout(function() {
              document.getElementById('async-out').textContent = s;
            }, 5);
          });
          document.getElementById('q').addEventListener('keydown', function(e) {
            if (e.key === 'Enter') {
              e.preventDefault();
              fetch('/api/info').then(function(r) { return r.json(); }).then(function(d) {
                document.getElementById('status').textContent = 'key+' + d.engine;
              });
            }
          });
        </script>
      </body>
    </html>
    """
  net = Network.fake_scripted([
    (
      "GET",
      "/br",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html"), ("Content-Encoding", "br")],
            body: ex_br
          )
        )
      ]
    ),
    ("GET", "/v07", [Network.Respond(response: Http.reply(200, v07_html))]),
    (
      "GET",
      "/logo.gif",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/gif")],
            body: gif_bs
          )
        )
      ]
    ),
    (
      "GET",
      "/hero.webp",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "image/webp")],
            body: webp_bs
          )
        )
      ]
    ),
    (
      "GET",
      "/init.js",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/javascript")],
            body: "document.getElementById('status').textContent = 'ext-ready';".bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/api/info",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "application/json")],
            body: "{\"engine\":\"mobrowse-0.7\"}".bytes
          )
        )
      ]
    )
  ])

  # 1. HTTP Content-Encoding: br verification
  v0 = Session.default_tab(640.0, 480.0)
  assert Session.navigate(net, v0.state, "http://example.org/br") is Ok(v_br)
  assert v_br.state.network_stats.content_encoding == "br"
  assert v_br.doc.title == "Example Domain"

  # 2. GIF/WebP (HTTP + data URI), external <script src>, Promise/setTimeout/FormData/URLSearchParams
  assert Session.navigate(net, v0.state, "http://example.org/v07") is Ok(v1)
  assert v1.state.broken_assets.empty?
  assert v1.state.images.size == 4
  draw_img_cmds = v1.display_list.commands.filter(fn(c)
    c is Paint.DrawImage(x: _, y: _, w: _, h: _, img_w: _, img_h: _, rgba_b64: _, alt: _)
  end)
  assert draw_img_cmds.size == 4
  txt1 = Paint.to_plain_text(v1.doc, v1.styles)
  assert txt1.contains?("ext-ready") and txt1.contains?("alpha:x=1&y=2")

  # 3. keydown + fetch() trampoline + PNG software rasterizer + visual diff
  q_id = Selector.query_selector(v1.doc, "#q") or stop "q_id"
  var v1_focused = v1
  var st_f = v1_focused.state
  var js_f = st_f.js_state
  js_f.focused_node_id = Some(q_id)
  st_f.js_state = js_f
  v1_focused.state = st_f
  assert Session.press_key(net, v1_focused, "Enter") is Ok((v2, "script_handled"))
  assert Paint.to_plain_text(v2.doc, v2.styles).contains?("key+mobrowse-0.7")

  png_before = Session.to_png(
    v1,
    Raster.RasterConfig(
      max_width: 320,
      max_height: 240,
      scale: 1.0,
      full_page?: false,
      background_rgba: 4294967295
    )
  )
  assert Png.decode_png(png_before, 2000000, 1280) is Ok(dec_png)
  assert dec_png.width == 320 and dec_png.height == 240
  direct_png = Mobrowse.to_png("<html><body><p>Direct</p></body></html>", "", 200.0, 100.0)
  assert Png.decode_png(direct_png, 2000000, 1280) is Ok(d_dir)
  assert d_dir.width == 200 and d_dir.height == 100

  # 4. 14-tool MCP stdio screenshot ImageContent check
  mcon = Console.fake_input([
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_navigate\",\"arguments\":{\"url\":\"about:mobrowse\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_screenshot\",\"arguments\":{\"max_width\":320,\"max_height\":200}}}"
  ])
  assert Mcp.run_stdio(mcon, Network.fake({}), 320.0, 200.0) == Ok(Unit)
  assert mcon.printed.size == 4
  assert (mcon.printed.get(1) or "").contains?("mobrowse_screenshot")
  assert (mcon.printed.get(1) or "").contains?("mobrowse_press_key")
  shot_json_line = mcon.printed.get(3) or ""
  assert Json.parse(shot_json_line) is Ok(Json.Object(s_top))
  assert s_top.get("result") is Some(Json.Object(s_res))
  assert s_res.get("content") is Some(Json.Array(s_content))
  assert s_content.get(0) is Some(Json.Object(img_item))
  assert img_item.get("type") == Some(Json.String("image"))
  assert img_item.get("mimeType") == Some(Json.String("image/png"))
  assert img_item.get("data") is Some(Json.String(img_b64))
  shot_png_bs = Png.base64_to_bytes(img_b64) or stop "shot_png_bs"
  assert Png.decode_png(shot_png_bs, 2000000, 1280) is Ok(shot_dec)
  assert shot_dec.width == 320 and shot_dec.height == 200
end
