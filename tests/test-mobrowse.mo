## End-to-end integration tests for the pure-Mo MoBrowse browser engine.
module TestMobrowse
use Http
use Mobrowse
use Mobrowse.Cookie
use Mobrowse.Dom
use Mobrowse.Layout
use Mobrowse.Paint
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
