## MoBrowse Live Canvas Viewer server (`mo serve viewer/main.mo --port 8090 --data .mobrowse-data`).
## Runs the entire browser engine in pure Mo and streams only computed PaintCmd display lists to `<canvas>`.
module Main
use Api
use Http
use Json
use Mobrowse.Dom
use Mobrowse.Layout
use Mobrowse.Paint
use Mobrowse.Session
use Ui

struct NavInput
  url: Text
end

struct ClickInput
  x: Float
  y: Float
end

struct InputUpdate
  node_id: Int
  value: Text
end

struct SubmitInput
  form_node_id: Int
end

struct ResizeInput
  width: Float
  height: Float
end

struct ViewerFrame
  url: Text
  title: Text
  status: Int
  can_back?: Bool
  can_forward?: Bool
  viewport_w: Float
  viewport_h: Float
  content_height: Float
  broken_assets: List(Text)
  node_count: Int
  rule_count: Int
  box_count: Int
  overflow_count: Int
  display_list: Paint.DisplayList
end

struct InspectLinkItem
  label: Text
  href: Text
end

struct InspectPayload
  dom_outline: Text
  layout_outline: Text
  overflow_count: Int
  links: List(InspectLinkItem)
  forms: List(Dom.FormSpec)
end

enum ViewerError
  BadAction(reason: Text)
  ServerError(reason: Text)
end

api
  port 8090
  sqlite db from "mobrowse.sqlite"

  get "/" home
  get "/api/state" get_state
  post "/api/navigate" post_navigate
  post "/api/click" post_click
  post "/api/input" post_input
  post "/api/submit" post_submit
  post "/api/back" post_back
  post "/api/forward" post_forward
  post "/api/reload" post_reload
  post "/api/resize" post_resize
  get "/api/inspect" get_inspect
  get "/api/svg" get_svg

  status BadAction(_) = 400
  status ServerError(_) = 500
end

fn ensure_schema(db: Sqlite.Database) : Result(Unit, ViewerError)
  db.run(
    "CREATE TABLE IF NOT EXISTS tabs (id TEXT PRIMARY KEY, state_json TEXT NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
end

fn load_tab_state(db: Sqlite.Database) : Result(Session.TabState, ViewerError)
  try ensure_schema(db)
  rows = try db.query("SELECT state_json FROM tabs WHERE id = ?", [Sqlite.String("default")])
    .map_error(fn(e) ServerError(reason: "#{e}") end)
  case rows.rows.first
    None:
      initial = Session.default_tab(1100.0, 800.0).state
      try save_tab_state(db, initial)
      Ok(initial)
    Some(row):
      case row.first
        Some(Sqlite.String(raw_json)): Json.decode[Session.TabState](raw_json).map_error(
          fn(e) ServerError(reason: "corrupt tab state: #{e.to_text}") end
        )
        Some(Sqlite.Null) | Some(Sqlite.Integer(_)) | Some(Sqlite.Real(_)) | Some(Sqlite.Blob(_)) | None: Error(
          ServerError(reason: "unexpected sqlite value in tabs.state_json")
        )
      end
  end
end

fn save_tab_state(db: Sqlite.Database, st: Session.TabState) : Result(Unit, ViewerError)
  try ensure_schema(db)
  encoded = Json.encode(st)
  db.run(
    "INSERT INTO tabs (id, state_json) VALUES (?, ?) ON CONFLICT(id) DO UPDATE SET state_json = excluded.state_json",
    [Sqlite.String("default"), Sqlite.String(encoded)]
  ).map_error(fn(e) ServerError(reason: "#{e}") end)
end

fn to_frame(view: Session.PageView) : ViewerFrame
  ovs = Layout.overflows_viewport_x(view.layout)
  ViewerFrame(
    url: view.state.url,
    title: view.doc.title,
    status: view.state.status,
    can_back?: not view.state.back_stack.empty?,
    can_forward?: not view.state.forward_stack.empty?,
    viewport_w: view.layout.viewport_w,
    viewport_h: view.layout.viewport_h,
    content_height: view.layout.content_height,
    broken_assets: view.state.broken_assets,
    node_count: view.doc.nodes.size,
    rule_count: view.styles.rule_count,
    box_count: view.layout.boxes.size,
    overflow_count: ovs.size,
    display_list: view.display_list
  )
end

## Serves the thin zero-dependency `<canvas>` viewer HTML page.
fn home() : Api.Response
  Api.html_response(200, Ui.viewer_html())
end

## Returns the current tab's rendered `ViewerFrame`.
fn get_state(db: Sqlite.Database) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  Ok(to_frame(view))
end

## Navigates the current tab to `input.url`.
fn post_navigate(db: Sqlite.Database, network: Network, input: NavInput) : Result(
  ViewerFrame,
  ViewerError
)
  st = try load_tab_state(db)
  view = try Session.navigate(network, st, input.url).map_error(fn(e) BadAction(reason: e) end)
  try save_tab_state(db, view.state)
  Ok(to_frame(view))
end

## Hit-tests `(x, y)` on the rendered display list and navigates, toggles checkboxes, or submits forms.
fn post_click(db: Sqlite.Database, network: Network, input: ClickInput) : Result(
  ViewerFrame,
  ViewerError
)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  (next_view, _) = try Session.click_at(network, view, input.x, input.y).map_error(
    fn(e) BadAction(reason: e) end
  )
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Updates an input box value in the current tab's form state.
fn post_input(db: Sqlite.Database, input: InputUpdate) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  next_view = Session.set_input_value(view, input.node_id, input.value)
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Submits a form on the current page.
fn post_submit(db: Sqlite.Database, network: Network, input: SubmitInput) : Result(
  ViewerFrame,
  ViewerError
)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  next_view = try Session.submit_form(network, view, input.form_node_id, None, None).map_error(
    fn(e) BadAction(reason: e) end
  )
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Navigates backward in tab history.
fn post_back(db: Sqlite.Database, network: Network) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  next_view = try Session.back(network, st).map_error(fn(e) BadAction(reason: e) end)
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Navigates forward in tab history.
fn post_forward(db: Sqlite.Database, network: Network) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  next_view = try Session.forward(network, st).map_error(fn(e) BadAction(reason: e) end)
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Reloads the current tab URL.
fn post_reload(db: Sqlite.Database, network: Network) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  next_view = try Session.reload(network, st).map_error(fn(e) BadAction(reason: e) end)
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Resizes the virtual viewport and re-runs media queries + layout without network access.
fn post_resize(db: Sqlite.Database, input: ResizeInput) : Result(ViewerFrame, ViewerError)
  st = try load_tab_state(db)
  w = if input.width > 120.0: input.width else: 120.0
  h = if input.height > 120.0: input.height else: 120.0
  next_view = Session.resize(st, w, h)
  try save_tab_state(db, next_view.state)
  Ok(to_frame(next_view))
end

## Returns DOM outline, layout box outline, links, and forms for the DevTools Inspector.
fn get_inspect(db: Sqlite.Database) : Result(InspectPayload, ViewerError)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  ovs = Layout.overflows_viewport_x(view.layout)
  links = Dom.links(view.doc).map(fn(l) InspectLinkItem(label: l.1, href: l.2) end)
  Ok(
    InspectPayload(
      dom_outline: Dom.to_outline(view.doc, 250),
      layout_outline: Layout.to_outline(view.layout, 250),
      overflow_count: ovs.size,
      links: links,
      forms: Dom.forms(view.doc)
    )
  )
end

## Exports the current page's display list as an `image/svg+xml` download.
fn get_svg(db: Sqlite.Database) : Result(Api.Response, ViewerError)
  st = try load_tab_state(db)
  view = Session.render_state(st)
  svg = Paint.to_svg(view.display_list)
  Ok(Api.response(200, [("Content-Type", "image/svg+xml; charset=utf-8")], svg.bytes))
end

test "canvas viewer API serves UI, navigates, clicks, resizes, inspects, and exports SVG"
  net = Network.fake_scripted([
    (
      "GET",
      "/hello",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Fake Site</title></head><body><h1>Hello World</h1><a href=\"/two\">Go Two</a></body></html>"
              .bytes
          )
        )
      ]
    ),
    (
      "GET",
      "/two",
      [
        Network.Respond(
          response: Http.Response(
            status: 200,
            headers: [("Content-Type", "text/html")],
            body: "<html><head><title>Page Two</title></head><body><p>Arrived</p></body></html>"
              .bytes
          )
        )
      ]
    )
  ])
  sql = Sqlite.in_memory()
  app = ApiTest.start(Main, sql, net)

  ui_res = app.send(Api.get("/"))
  assert ui_res.status == 200
  assert ui_res.text.contains?("<canvas")

  s0 = app.send(Api.get("/api/state"))
  assert s0.status == 200
  assert Json.decode[ViewerFrame](s0.text) is Ok(f0)
  assert f0.url == "about:mobrowse"
  assert not f0.display_list.commands.empty?

  nav_res = app.send(Api.post("/api/navigate").with_json(NavInput(url: "http://example.org/hello")))
  assert nav_res.status == 200
  assert Json.decode[ViewerFrame](nav_res.text) is Ok(f1)
  assert f1.title == "Fake Site"
  assert f1.can_back?

  # Click the link hit region on the display list
  link_hr = f1.display_list.hit_regions.find(fn(hr) hr.label == "Go Two" end) or stop "link hr"
  clk_res = app.send(
    Api.post("/api/click").with_json(ClickInput(x: link_hr.x + 2.0, y: link_hr.y + 2.0))
  )
  assert clk_res.status == 200
  assert Json.decode[ViewerFrame](clk_res.text) is Ok(f2)
  assert f2.title == "Page Two"

  # Resize to mobile viewport and check inspect & svg
  rsz_res = app.send(Api.post("/api/resize").with_json(ResizeInput(width: 390.0, height: 844.0)))
  assert rsz_res.status == 200
  assert Json.decode[ViewerFrame](rsz_res.text) is Ok(f3)
  assert f3.viewport_w == 390.0

  insp_res = app.send(Api.get("/api/inspect"))
  assert insp_res.status == 200
  assert Json.decode[InspectPayload](insp_res.text) is Ok(ip)
  assert ip.dom_outline.contains?("Page Two")

  svg_res = app.send(Api.get("/api/svg"))
  assert svg_res.status == 200
  assert svg_res.text.starts_with?("<svg ")
end
