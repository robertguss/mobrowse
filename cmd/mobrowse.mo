## MoBrowse CLI and interactive terminal / AI-agent browser (`mo run cmd/mobrowse.mo ...`).
module Mobrowse
use Http
use Json
use Mobrowse.Dom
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

struct InspectLink
  index: Int
  label: Text
  href: Text
end

struct InspectReport
  url: Text
  status: Int
  title: Text
  viewport_w: Float
  viewport_h: Float
  content_height: Float
  node_count: Int
  rule_count: Int
  box_count: Int
  overflow_count: Int
  broken_assets: List(Text)
  links: List(InspectLink)
  forms: List(Dom.FormSpec)
  plain_text: Text
  display_list: Paint.DisplayList
end

struct CliOptions
  allow_hosts: Option(List(Text))
  width: Float
  height: Float
  json?: Bool
  full_page?: Bool
  pos: List(Text)
end

fn parse_cli(raw_args: List(Text)) : Result(CliOptions, Text)
  var allow_hosts = None
  var width = 1100.0
  var height = 800.0
  var json? = false
  var full_page? = false
  var pos = []
  var i = 0
  while i < raw_args.size
    a = raw_args.get(i) or ""
    if a == "--allow-hosts"
      raw = try raw_args.get(i + 1).or_fail("--allow-hosts expects comma-separated hosts")
      hosts = raw.split(",").map(fn(h) h.trim end).filter(fn(h) not h.empty? end)
      allow_hosts = Some(hosts)
      i += 2
    else if a == "--width"
      raw = try raw_args.get(i + 1).or_fail("--width expects a number")
      w = try raw.to_float.or_fail("invalid --width: #{raw}")
      width = if w > 120.0: w else: 120.0
      i += 2
    else if a == "--height"
      raw = try raw_args.get(i + 1).or_fail("--height expects a number")
      h = try raw.to_float.or_fail("invalid --height: #{raw}")
      height = if h > 120.0: h else: 120.0
      i += 2
    else if a == "--json"
      json? = true
      i += 1
    else if a == "--full-page"
      full_page? = true
      i += 1
    else
      pos = pos.append(a)
      i += 1
    end
  end
  Ok(
    CliOptions(
      allow_hosts: allow_hosts,
      width: width,
      height: height,
      json?: json?,
      full_page?: full_page?,
      pos: pos
    )
  )
end

fn resolved_links(view: Session.PageView) : List(InspectLink)
  base_res = Url.parse(view.state.url)
  var out = []
  for (idx, item) in Dom.links(view.doc).enumerate
    (_, label, href) = item
    resolved = case base_res
      Ok(base):
        case Url.resolve(base, href)
          Ok(u): Url.to_text(u)
          Error(_): href
        end
      Error(_): href
    end
    out = out.append(InspectLink(index: idx + 1, label: label, href: resolved))
  end
  out
end

fn build_report(view: Session.PageView) : InspectReport
  overflows = Layout.overflows_viewport_x(view.layout)
  InspectReport(
    url: view.state.url,
    status: view.state.status,
    title: view.doc.title,
    viewport_w: view.layout.viewport_w,
    viewport_h: view.layout.viewport_h,
    content_height: view.layout.content_height,
    node_count: view.doc.nodes.size,
    rule_count: view.styles.rule_count,
    box_count: view.layout.boxes.size,
    overflow_count: overflows.size,
    broken_assets: view.state.broken_assets,
    links: resolved_links(view),
    forms: Dom.forms(view.doc),
    plain_text: Paint.to_plain_text_with_details(
      view.doc,
      view.styles,
      view.state.open_details.to_set
    ),
    display_list: view.display_list
  )
end

fn usage_text() : Text
  """
    MoBrowse v0.9 — Pure-Mo Web Browser Engine

    Usage:
      mo run cmd/mobrowse.mo [--allow-hosts h1,h2] [--width N] [--height N] [--full-page] <command> ...

    Commands:
      fetch <url>                   Fetch URL and print page & layout metrics
      text <url>                    Render clean plain text (respecting display: none)
      snapshot <url> [--json]       Emit numbered interactive [ref] snapshot for agents/CLI
      links <url>                   List all resolved links on the page
      query <url> <selector>        Query elements using CSS selectors
      eval <url> <code>             Fetch URL, run page scripts + eval JS <code>, print result
      layout <url>                  Print laid-out box tree & horizontal overflow report
      svg <url> <out-file>          Export computed display list as standalone SVG
      screenshot <url> <out.png>    Rasterize page to pure-Mo PNG screenshot
      inspect <url> [--json]        Emit full structured DOM/links/forms/display-list snapshot
      repl [url]                    Start interactive terminal browser
      mcp                           Start MCP JSON-RPC 2.0 server over stdin/stdout (14 tools)
    """
end

fn print_links(console: Console, view: Session.PageView)
  ls = resolved_links(view)
  if ls.empty?
    console.print("(no links)")
    return
  end
  for l in ls
    console.print("[#{l.index}] #{l.label} -> #{l.href}")
  end
end

fn repl_eval(console: Console, net: Network, view: Session.PageView, code: Text) : Session.PageView
  case Session.eval_js_with_nav(net, view, code, Net.default_config())
    Error(e):
      console.print("js navigation error: #{e}")
      view
    Ok((nv, jres)):
      case jres.error
        Some(err): console.print("error: #{err}")
        None: console.print(Js.val_to_text(jres.value))
      end
      nv
  end
end

fn round_i(v: Float) : Int
  case v.round.to_decimal
    Some(d): d.to_int or 0
    None: 0
  end
end

fn run_repl(
  console: Console,
  net: Network,
  files: Files,
  start_url: Option(Text),
  width: Float,
  height: Float
) : Result(Unit, Text)
  var view = case start_url
    Some(u): try Session.navigate(net, Session.default_tab(width, height).state, u)
    None: Session.default_tab(width, height)
  end
  console.print("MoBrowse REPL — #{view.state.url} (#{view.doc.title})")
  console.print(
    "Commands: open <url>, snapshot, text, links, click <ref|text>, type <ref> <val>, fill <field> <val>, press <key>, submit, eval <js>, console, back, forward, query <sel>, svg <file>, screenshot <file>, quit"
  )
  while true
    line_opt = console.read_line
    break if line_opt is None
    raw = (line_opt or "").trim
    continue if raw.empty?
    parts = raw.words
    cmd = (parts.first or "").ascii_lowercase
    if cmd == "quit" or cmd == "exit" or cmd == "q"
      break
    else if cmd == "help"
      console.print(
        "open <url> | snapshot | text | links | click <ref|text> | type <ref> <val> | fill <field> <val> | press <key> | submit | eval <js> | console | back | forward | query <sel> | svg <file> | screenshot <file> | quit"
      )
    else if cmd == "snapshot" or cmd == "snap"
      console.print(Session.format_agent_snapshot(Session.agent_snapshot(view)))
    else if cmd == "open" or cmd == "go"
      target = parts.drop(1).join(" ")
      case Session.navigate(net, view.state, target)
        Ok(nv):
          view = nv
          console.print("[#{view.state.status}] #{view.state.url} — #{view.doc.title}")
        Error(e): console.print("error: #{e}")
      end
    else if cmd == "text"
      console.print(
        Paint.to_plain_text_with_details(view.doc, view.styles, view.state.open_details.to_set)
      )
    else if cmd == "links"
      print_links(console, view)
    else if cmd == "back"
      case Session.back(net, view.state)
        Ok(nv):
          view = nv
          console.print("<- #{view.state.url} (#{view.doc.title})")
        Error(e): console.print("error: #{e}")
      end
    else if cmd == "forward"
      case Session.forward(net, view.state)
        Ok(nv):
          view = nv
          console.print("-> #{view.state.url} (#{view.doc.title})")
        Error(e): console.print("error: #{e}")
      end
    else if cmd == "query"
      sel = parts.drop(1).join(" ")
      hits = Selector.query_selector_all(view.doc, sel)
      console.print("matched #{hits.size} element(s):")
      for nid in hits
        console.print("  [#{nid}] #{Dom.inner_text(view.doc, nid)}")
      end
    else if cmd == "click"
      arg = parts.drop(1).join(" ")
      snap = Session.agent_snapshot(view)
      chosen_ref = case arg.to_int
        Some(idx): snap.refs.find(fn(r) r.ref_id == idx end)
        None:
          low = arg.ascii_lowercase
          snap.refs.find(fn(r) r.label.ascii_lowercase.contains?(low) end)
      end
      case chosen_ref
        Some(r):
          case Session.click_at(net, view, r.x + r.w / 2.0, r.y + r.h / 2.0)
            Ok((nv, act)):
              view = nv
              console.print("[#{act} #{view.state.status}] #{view.state.url} — #{view.doc.title}")
            Error(e): console.print("error: #{e}")
          end
        None: console.print("no ref or link matching '#{arg}'")
      end
    else if cmd == "type"
      ref_s = parts.get(1) or ""
      val = parts.drop(2).join(" ")
      snap = Session.agent_snapshot(view)
      chosen = case ref_s.to_int
        Some(idx): snap.refs.find(fn(r) r.ref_id == idx end)
        None: None
      end
      case chosen
        Some(r):
          view = Session.set_input_value(view, r.node_id, val)
          console.print("typed [#{r.ref_id}] '#{r.label}' = '#{val}'")
        None: console.print("no input matching ref '#{ref_s}'")
      end
    else if cmd == "fill"
      field = parts.get(1) or ""
      val = parts.drop(2).join(" ")
      var matched_id = None
      for f in Dom.forms(view.doc)
        for c in f.controls
          if c.name == field or c.placeholder == field
            matched_id = Some(c.node_id)
            break
          end
        end
        break if matched_id is Some(_)
      end
      case matched_id
        Some(nid):
          view = Session.set_input_value(view, nid, val)
          console.print("filled '#{field}' = '#{val}'")
        None: console.print("no input matching '#{field}'")
      end
    else if cmd == "submit"
      case Dom.forms(view.doc).first
        Some(f):
          case Session.submit_form(net, view, f.form_id, None, None)
            Ok(nv):
              view = nv
              console.print("submitted -> #{view.state.url} (#{view.doc.title})")
            Error(e): console.print("error: #{e}")
          end
        None: console.print("no <form> on page")
      end
    else if cmd == "eval"
      code = parts.drop(1).join(" ")
      view = repl_eval(console, net, view, code)
    else if cmd == "console"
      if view.state.js_state.console_logs.empty? and view.state.js_state.errors.empty?
        console.print("(no console output)")
      else
        for log_line in view.state.js_state.console_logs
          console.print("[log] #{log_line}")
        end
        for err_line in view.state.js_state.errors
          console.print("[error] #{err_line}")
        end
      end
    else if cmd == "svg"
      out_path = parts.get(1) or "page.svg"
      case files.write_text(out_path, Paint.to_svg(view.display_list))
        Ok(_): console.print("wrote #{out_path}")
        Error(e): console.print("write failed: #{e.to_text}")
      end
    else if cmd == "screenshot" or cmd == "png"
      out_path = parts.get(1) or "page.png"
      rcfg = Raster.RasterConfig(
        max_width: round_i(view.layout.viewport_w),
        max_height: round_i(view.layout.viewport_h),
        scale: 1.0,
        full_page?: false,
        background_rgba: 4294967295
      )
      png_bs = Session.to_png(view, rcfg)
      case files.write_bytes(out_path, png_bs)
        Ok(_): console.print("wrote #{out_path} (#{png_bs.size} bytes)")
        Error(e): console.print("write failed: #{e.to_text}")
      end
    else if cmd == "press"
      key = parts.get(1) or "Enter"
      case Session.press_key(net, view, key)
        Ok((nv, act)):
          view = nv
          console.print("[press #{key} -> #{act}] #{view.state.url} — #{view.doc.title}")
        Error(e): console.print("error: #{e}")
      end
    else
      console.print("unknown command '#{cmd}' (type 'help')")
    end
  end
  Ok(Unit)
end

fn main(args: Args, console: Console, network: Network, files: Files) : Result(Unit, Text)
  opts = try parse_cli(args.list)
  net = case opts.allow_hosts
    Some(hs): network.allow_hosts(hs)
    None: network
  end
  sub = (opts.pos.first or "").ascii_lowercase
  if sub.empty? or sub == "help" or sub == "--help" or sub == "-h"
    console.print(usage_text())
    return Ok(Unit)
  end

  if sub == "mcp"
    return Mcp.run_stdio(console, net, opts.width, opts.height)
  end

  if sub == "repl"
    start = opts.pos.get(1)
    return run_repl(console, net, files, start, opts.width, opts.height)
  end

  url_arg = try opts.pos.get(1).or_fail("expected <url> after '#{sub}'")
  view = try Session.navigate(net, Session.default_tab(opts.width, opts.height).state, url_arg)

  if sub == "fetch"
    console.print("URL: #{view.state.url}")
    console.print("Status: #{view.state.status}")
    console.print("Title: #{view.doc.title}")
    console.print(
      "Nodes: #{view.doc.nodes.size}  Rules: #{view.styles.rule_count}  Boxes: #{view.layout.boxes
        .size}  Commands: #{view.display_list.commands.size}"
    )
    console.print(
      "Links: #{Dom.links(view.doc).size}  Forms: #{Dom.forms(view.doc).size}  ContentHeight: #{view
        .layout.content_height.round}px"
    )
  else if sub == "text"
    console.print(
      Paint.to_plain_text_with_details(view.doc, view.styles, view.state.open_details.to_set)
    )
  else if sub == "snapshot" or sub == "snap"
    snap = Session.agent_snapshot(view)
    if opts.json?
      console.print(Json.encode(snap))
    else
      console.print(Session.format_agent_snapshot(snap))
    end
  else if sub == "links"
    print_links(console, view)
  else if sub == "query"
    sel = try opts.pos.get(2).or_fail("expected <selector> after <url>")
    hits = Selector.query_selector_all(view.doc, sel)
    for nid in hits
      console.print(Dom.inner_text(view.doc, nid))
    end
  else if sub == "eval"
    code = try opts.pos.get(2).or_fail("expected <code> after 'eval <url>'")
    (v2, jres) = try Session.eval_js_with_nav(net, view, code, Net.default_config())
    for log_line in v2.state.js_state.console_logs
      console.print("[console] #{log_line}")
    end
    case jres.error
      Some(err): return Error(err)
      None: console.print(Js.val_to_text(jres.value))
    end
  else if sub == "layout"
    console.print(Layout.to_outline(view.layout, 120))
    ovs = Layout.overflows_viewport_x(view.layout)
    console.print("Horizontal overflows (#{opts.width.round}px): #{ovs.size}")
  else if sub == "svg"
    out_path = try opts.pos.get(2).or_fail("expected <out-file> after <url>")
    try files.write_text(out_path, Paint.to_svg(view.display_list)).map_error(fn(e) e.to_text end)
    console.print("Wrote SVG (#{view.display_list.commands.size} paint commands) to #{out_path}")
  else if sub == "screenshot" or sub == "png"
    out_path = try opts.pos.get(2).or_fail("expected <out-file> after <url>")
    mw_i = round_i(opts.width)
    mh_i = round_i(opts.height)
    mw = if mw_i > 1280: 1280 else: mw_i
    mh = if mh_i > 1200: 1200 else: mh_i
    rcfg = Raster.RasterConfig(
      max_width: mw,
      max_height: mh,
      scale: 1.0,
      full_page?: opts.full_page?,
      background_rgba: 4294967295
    )
    png_bs = Session.to_png(view, rcfg)
    try files.write_bytes(out_path, png_bs).map_error(fn(e) e.to_text end)
    console.print("Wrote PNG (#{png_bs.size} bytes) to #{out_path}")
  else if sub == "inspect"
    rep = build_report(view)
    if opts.json?
      console.print(Json.encode(rep))
    else
      console.print("URL: #{rep.url} [#{rep.status}]")
      console.print("Title: #{rep.title}")
      console.print(
        "Stats: #{rep.node_count} nodes, #{rep.rule_count} rules, #{rep.box_count} boxes, #{rep
          .overflow_count} overflows"
      )
      console.print("Links: #{rep.links.size}, Forms: #{rep.forms.size}")
      console.print(rep.plain_text)
    end
  else
    return Error("unknown command '#{sub}'\n#{usage_text()}")
  end
  Ok(Unit)
end

test "CLI renders text, queries selectors, writes SVG, emits JSON inspect, and runs REPL"
  html = """
    <html>
      <head><title>CLI Test</title></head>
      <body>
        <h1>Hello CLI</h1>
        <p class="intro">Pure Mo browser.</p>
        <a href="/next">Next Page</a>
      </body>
    </html>
    """
  net = Network.fake_scripted([
    ("GET", "/start", [Network.Respond(response: Http.reply(200, html))]),
    (
      "GET",
      "/next",
      [
        Network.Respond(
          response: Http.reply(200, "<html><title>Next</title><body><p>Arrived</p></body></html>")
        )
      ]
    )
  ])

  c1 = Console.fake()
  f1 = Files.in_memory({})
  assert main(Args.of(["text", "http://example.org/start"]), c1, net, f1) == Ok(Unit)
  assert c1.printed == ["Hello CLI\nPure Mo browser.\nNext Page"]

  c2 = Console.fake()
  assert main(Args.of(["query", "http://example.org/start", "p.intro"]), c2, net, f1) == Ok(Unit)
  assert c2.printed == ["Pure Mo browser."]

  c3 = Console.fake()
  f3 = Files.in_memory({})
  assert main(Args.of(["svg", "http://example.org/start", "out.svg"]), c3, net, f3) == Ok(Unit)
  assert f3.read_text("out.svg") is Ok(svg_txt)
  assert svg_txt.starts_with?("<svg ") and svg_txt.contains?("Hello CLI")

  c4 = Console.fake()
  assert main(Args.of(["inspect", "http://example.org/start", "--json"]), c4, net, f1) == Ok(Unit)
  raw_json = c4.printed.first or stop "json"
  assert Json.decode[InspectReport](raw_json) is Ok(rep)
  assert rep.title == "CLI Test"
  assert rep.links.size == 1

  c5 = Console.fake_input(["open http://example.org/start", "click 1", "text", "quit"])
  assert main(Args.of(["repl"]), c5, net, f1) == Ok(Unit)
  assert c5.printed.any?(fn(ln) ln.contains?("Arrived") end)

  c6 = Console.fake()
  assert main(Args.of(["snapshot", "http://example.org/start", "--json"]), c6, net, f1) == Ok(Unit)
  snap_json = c6.printed.first or stop "snap json"
  assert Json.decode[Session.AgentSnapshot](snap_json) is Ok(snap)
  assert snap.title == "CLI Test" and snap.refs.size == 1

  c7 = Console.fake()
  assert main(
    Args.of([
      "eval",
      "about:showcase",
      "document.getElementById('js-count').textContent = '42'; console.log('count=42'); document.getElementById('js-count').textContent;"
    ]),
    c7,
    net,
    f1
  ) ==
    Ok(Unit)
  assert c7.printed.contains?("[console] count=42")
  assert c7.printed.last == Some("42")

  c8 = Console.fake_input([
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_navigate\",\"arguments\":{\"url\":\"http://example.org/start\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_snapshot\",\"arguments\":{}}}"
  ])
  assert main(Args.of(["mcp"]), c8, net, f1) == Ok(Unit)
  assert c8.printed.size == 4
  assert (c8.printed.get(1) or "").contains?("mobrowse_eval_js")
  assert (c8.printed.get(1) or "").contains?("mobrowse_screenshot")
  assert (c8.printed.get(1) or "").contains?("mobrowse_press_key")
  assert (c8.printed.get(2) or "").contains?("CLI Test")
  assert (c8.printed.get(3) or "").contains?("Next Page")

  c9 = Console.fake()
  f9 = Files.in_memory({})
  assert main(
    Args.of([
      "--width",
      "320",
      "--height",
      "200",
      "screenshot",
      "http://example.org/start",
      "page.png"
    ]),
    c9,
    net,
    f9
  ) ==
    Ok(Unit)
  assert f9.read_bytes("page.png") is Ok(png_bytes)
  assert Png.decode_png(png_bytes, 2000000, 1280) is Ok(dec_png)
  assert dec_png.width == 320 and dec_png.height == 200

  c10 = Console.fake_input(["open http://example.org/start", "press a", "screenshot r.png", "quit"])
  f10 = Files.in_memory({})
  assert main(Args.of(["--width", "320", "--height", "200", "repl"]), c10, net, f10) == Ok(Unit)
  assert f10.read_bytes("r.png") is Ok(repl_png)
  assert Png.decode_png(repl_png, 2000000, 1280) is Ok(_)
end
