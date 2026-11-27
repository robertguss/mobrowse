## Full-stack Arvo web application tested end-to-end with zero sockets and zero Chromium
## using `Mobrowse.Arvo` inside `mo test`.
module ArvoE2eDemo
use Api
use Arvo.Auth
use Arvo.Flash
use Arvo.Form
use Arvo.Inertia
use Arvo.Session
use Json
use Mobrowse.Arvo
use Mobrowse.Layout

struct Member
  id: Text
  email: Text
  display_name: Text
  session: Session.Session
end

struct MemberRow
  id: Text
  email: Text
  password_hash: Text
  display_name: Text
end

struct TaskRow
  id: Int
  title: Text
  status: Text
end

enum AppError
  Unauthenticated
  BadInput(reason: Text)
  ServerFailed(reason: Text)
end

api
  port 8080
  sqlite db from "tasks.sqlite"
  static "/assets" from "public/assets"
  auth Member via authenticate

  get "/login" show_login
  post "/login" post_login
  post "/logout" post_logout
  get "/tasks" show_tasks
  post "/tasks" create_task
  get "/inertia/tasks" inertia_tasks
  get "/broken-mobile" broken_mobile

  status Unauthenticated = 401
  status BadInput(_) = 422
  status ServerFailed(_) = 500
end

default_key_hex = "1111111111111111111111111111111122222222222222222222222222222222"

fn secret_key(env: Env) : Result(Bytes, AppError)
  hex = env.get("ARVO_SECRET_KEY") or default_key_hex
  Bytes.from_hex(hex).or_fail(ServerFailed(reason: "invalid ARVO_SECRET_KEY"))
end

fn session_cfg(env: Env) : Session.SessionConfig
  sec? = (env.get("ARVO_INSECURE_COOKIES") or "0") != "1"
  Session.SessionConfig(cookie_name: "arvo_session", ttl_seconds: 86400, secure?: sec?)
end

fn ensure_schema(db: Sqlite.Database, rng: SecureRandom, clock: Clock, env: Env) : Result(
  Unit,
  AppError
)
  _s = try Session.init_schema(db).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  _m = try db.run(
    "CREATE TABLE IF NOT EXISTS members (id TEXT PRIMARY KEY, email TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL, display_name TEXT NOT NULL) STRICT",
    []
  ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  _t = try db.run(
    "CREATE TABLE IF NOT EXISTS tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open') STRICT",
    []
  ).map_error(fn(e) ServerFailed(reason: "#{e}") end)

  existing = try db.query("SELECT id FROM members LIMIT 1", []).map_error(
    fn(e) ServerFailed(reason: "#{e}") end
  )
  if existing.rows.empty?
    pw = env.get("ARVO_SEED_PASSWORD") or "secret-password"
    pw_hash = try Auth.hash_password(rng, pw).map_error(fn(e) ServerFailed(reason: "#{e}") end)
    _ins_m = try db.execute(
      "INSERT INTO members (id, email, password_hash, display_name) VALUES (?, ?, ?, ?)",
      [
        Sqlite.String("mem_ada"),
        Sqlite.String("ada@household.local"),
        Sqlite.String(pw_hash),
        Sqlite.String("Ada Lovelace")
      ]
    ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
    _ins_t = try db.execute(
      "INSERT INTO tasks (title, status) VALUES (?, ?)",
      [Sqlite.String("Write browser engine in Mo"), Sqlite.String("open")]
    ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
    _c = clock.now
  end
  Ok(Unit)
end

fn authenticate(req: Api.Request, db: Sqlite.Database, rng: SecureRandom, clock: Clock, env: Env) : Result(
  Member,
  AppError
)
  try ensure_schema(db, rng, clock, env)
  key = try secret_key(env)
  maybe_sess = try Session.load(req, db, clock, key, session_cfg(env)).map_error(
    fn(e) ServerFailed(reason: "#{e}") end
  )
  sess = try maybe_sess.or_fail(Unauthenticated)
  rows = try db.query(
    "SELECT id, email, password_hash, display_name FROM members WHERE id = ?",
    [Sqlite.String(sess.member_id)]
  ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  mrow = try (
    try Sqlite.decode_optional[MemberRow](rows).map_error(fn(e) ServerFailed(reason: e.to_text) end)
  ).or_fail(Unauthenticated)
  Ok(Member(id: mrow.id, email: mrow.email, display_name: mrow.display_name, session: sess))
end

fn show_login(req: Api.Request, viewer: Option(Member), env: Env) : Result(Api.Response, AppError)
  if viewer is Some(_)
    return Ok(Api.redirect_see_other("/tasks"))
  end
  key = try secret_key(env)
  (flash, had_flash?) = Flash.take(req, key)
  alert_html = case flash.alert
    Some(msg): "<div class=\"flash-error\">#{Inertia.escape_html(msg)}</div>"
    None: ""
  end
  html = """
    <!doctype html>
    <html>
      <head>
        <title>Sign in — Arvo Tasks</title>
        <link rel="stylesheet" href="/assets/app.css">
      </head>
      <body>
        <main class="shell">
          <h1>Sign in</h1>
          #{alert_html}
          <form action="/login" method="POST">
            <div class="field">
              <label for="email">Email</label>
              <input id="email" name="email" type="email" value="">
            </div>
            <div class="field">
              <label for="password">Password</label>
              <input id="password" name="password" type="password" value="">
            </div>
            <button type="submit">Sign in</button>
          </form>
        </main>
      </body>
    </html>
    """
  sec? = (env.get("ARVO_INSECURE_COOKIES") or "0") != "1"
  Ok(Flash.clear_if_present(Api.html_response(200, html), had_flash?, sec?))
end

fn post_login(req: Api.Request, db: Sqlite.Database, rng: SecureRandom, clock: Clock, env: Env) : Result(
  Api.Response,
  AppError
)
  try ensure_schema(db, rng, clock, env)
  key = try secret_key(env)
  sec? = (env.get("ARVO_INSECURE_COOKIES") or "0") != "1"
  fields = try Form.parse_urlencoded(req).map_error(fn(e) BadInput(reason: "#{e}") end)
  email = Auth.normalize_email(Form.field(fields, "email") or "")
  password = Form.field(fields, "password") or ""

  rows = try db.query(
    "SELECT id, email, password_hash, display_name FROM members WHERE email = ?",
    [Sqlite.String(email)]
  ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  maybe_m = try Sqlite.decode_optional[MemberRow](rows).map_error(
    fn(e) ServerFailed(reason: e.to_text) end
  )
  mrow = case maybe_m
    Some(m): m
    None:
      res = Api.redirect_see_other("/login")
      return Ok(Flash.attach(res, rng, key, Flash.with_alert("Invalid email or password"), sec?))
  end

  if not Auth.verify_password(password, mrow.password_hash)
    res = Api.redirect_see_other("/login")
    return Ok(Flash.attach(res, rng, key, Flash.with_alert("Invalid email or password"), sec?))
  end

  (sess, cookie_val) = try Session.create(db, rng, clock, key, mrow.id, session_cfg(env)).map_error(
    fn(e) ServerFailed(reason: "#{e}") end
  )
  Ok(Auth.login_response(Api.redirect_see_other("/tasks"), sess, cookie_val, session_cfg(env)))
end

fn post_logout(req: Api.Request, member: Member, db: Sqlite.Database, env: Env) : Result(
  Api.Response,
  AppError
)
  return Ok(Api.text_response(403, "CSRF mismatch")) if not Auth.require_csrf(req, member.session)
  _rev = try Session.revoke(db, member.session.id).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  Ok(Auth.logout_response(Api.redirect_see_other("/login"), session_cfg(env)))
end

fn show_tasks(req: Api.Request, viewer: Option(Member), db: Sqlite.Database, env: Env) : Result(
  Api.Response,
  AppError
)
  member = case viewer
    Some(m): m
    None: return Ok(Api.redirect_see_other("/login"))
  end
  key = try secret_key(env)
  (flash, had_flash?) = Flash.take(req, key)
  rows = try db.query("SELECT id, title, status FROM tasks ORDER BY id ASC", []).map_error(
    fn(e) ServerFailed(reason: "#{e}") end
  )
  tasks = try Sqlite.decode[TaskRow](rows).map_error(fn(e) ServerFailed(reason: e.to_text) end)
  notice_html = case flash.notice
    Some(msg): "<div class=\"flash-notice\">#{Inertia.escape_html(msg)}</div>"
    None: ""
  end
  rows_html = tasks.map(fn(t)
    "<tr><td>#{t.id}</td><td>#{Inertia.escape_html(t.title)}</td><td>#{Inertia.escape_html(t.status)}</td></tr>"
  end).join("")
  html = """
    <!doctype html>
    <html>
      <head>
        <title>Tasks — Arvo Tasks</title>
        <link rel="stylesheet" href="/assets/app.css">
      </head>
      <body>
        <main class="shell">
          <header class="topbar">
            <h1>Tasks</h1>
            <span>Signed in as #{Inertia.escape_html(member.display_name)}</span>
          </header>
          <div class="hidden-banner">Maintenance mode disabled</div>
          #{notice_html}
          <div class="cards">
            <div class="card"><h3>Total</h3><p>#{tasks.size} tasks</p></div>
            <div class="card"><h3>Engine</h3><p>Zero-socket MoBrowse E2E</p></div>
          </div>
          <form action="/tasks" method="POST">
            <label for="task-title">New task title</label>
            <input id="task-title" name="title" type="text" value="">
            <button type="submit">Add Task</button>
          </form>
          <table>
            <tr><th>ID</th><th>Title</th><th>Status</th></tr>
            #{rows_html}
          </table>
        </main>
      </body>
    </html>
    """
  sec? = (env.get("ARVO_INSECURE_COOKIES") or "0") != "1"
  Ok(Flash.clear_if_present(Api.html_response(200, html), had_flash?, sec?))
end

fn create_task(req: Api.Request, member: Member, db: Sqlite.Database, rng: SecureRandom, env: Env) : Result(
  Api.Response,
  AppError
)
  return Ok(Api.text_response(403, "CSRF mismatch")) if not Auth.require_csrf(req, member.session)
  fields = try Form.parse_urlencoded(req).map_error(fn(e) BadInput(reason: "#{e}") end)
  title = (Form.field(fields, "title") or "").trim
  if title.empty?
    return Error(BadInput(reason: "task title required"))
  end
  _ins = try db.execute(
    "INSERT INTO tasks (title, status) VALUES (?, ?)",
    [Sqlite.String(title), Sqlite.String("open")]
  ).map_error(fn(e) ServerFailed(reason: "#{e}") end)
  key = try secret_key(env)
  sec? = (env.get("ARVO_INSECURE_COOKIES") or "0") != "1"
  res = Api.redirect_see_other("/tasks")
  Ok(Flash.attach(res, rng, key, Flash.with_notice("Task created: #{title}"), sec?))
end

fn inertia_tasks(req: Api.Request, member: Member, db: Sqlite.Database) : Result(
  Api.Response,
  AppError
)
  rows = try db.query("SELECT id, title, status FROM tasks ORDER BY id ASC", []).map_error(
    fn(e) ServerFailed(reason: "#{e}") end
  )
  tasks = try Sqlite.decode[TaskRow](rows).map_error(fn(e) ServerFailed(reason: e.to_text) end)
  cfg = Inertia.dev_config("Arvo Tasks", "http://127.0.0.1:5173", "src/main.tsx", "")
  props = {
    "tasks": tasks.map(fn(t) Json.Object({"id": Json.int(t.id), "title": Json.String(t.title)}) end)
      .to_json
  }
  Ok(Inertia.render(req, cfg, "Tasks/Index", props, {"auth_email": Json.String(member.email)}))
end

fn broken_mobile() : Api.Response
  Api.html_response(
    200,
    "<html><body><div class=\"too-wide\" style=\"width: 900px; background: #fee2e2; padding: 12px;\">Wide table breaking 390px viewport</div></body></html>"
  )
end

fn app_css_text() : Text
  """
    body { margin: 0; padding: 16px; background: #f8fafc; color: #0f172a; }
    .shell { max-width: 820px; margin: 0 auto; }
    .topbar { display: flex; justify-content: space-between; align-items: center; }
    .hidden-banner { display: none; }
    .flash-error { background: #fee2e2; color: #991b1b; padding: 10px; border-radius: 6px; }
    .flash-notice { background: #dcfce7; color: #166534; padding: 10px; border-radius: 6px; }
    .cards { display: flex; gap: 12px; margin: 12px 0; }
    .card { flex-grow: 1; background: #ffffff; border: 1px solid #cbd5e1; padding: 12px; }
    @media (max-width: 600px) {
      .cards { flex-direction: column; }
    }
    """
end

fn test_env() : Map(Text, Text)
  {
    "ARVO_SECRET_KEY": default_key_hex,
    "ARVO_SEED_PASSWORD": "secret-password",
    "ARVO_INSECURE_COOKIES": "1"
  }
end

test "unauthenticated redirect, failed login flash, valid login, and CSS visibility checks"
  files = Files.in_memory({"public/assets/app.css": app_css_text()}).read_only
  sql = Sqlite.in_memory()
  rng = SecureRandom.seeded(2026)
  t0 = Time.parse("2026-11-27T01:00:00Z") or stop "t0"
  clock = Clock.fixed(t0)
  env = Env.of(test_env())
  app = ApiTest.start(ArvoE2eDemo, sql, rng, clock, env, files)
  b0 = Arvo.new()

  # Visiting /tasks unauthenticated redirects to /login and loads /assets/app.css cleanly
  assert Arvo.visit(b0, app, "/tasks") is Ok(b1)
  assert Arvo.path(b1) == "/login"
  assert Arvo.broken_assets(b1).empty?

  # Wrong password shows visible flash error
  assert Arvo.fill(b1, "Email", "ada@household.local") is Ok(b2)
  assert Arvo.fill(b2, "Password", "wrong") is Ok(b3)
  assert Arvo.click_button(b3, app, "Sign in") is Ok(b4)
  assert Arvo.path(b4) == "/login"
  assert Arvo.visible?(b4, ".flash-error")
  assert Arvo.visible?(b4, "Invalid email or password")

  # Valid login redirects to /tasks, sets session + CSRF cookies, hides .hidden-banner
  assert Arvo.fill(b4, "Email", "ada@household.local") is Ok(b5)
  assert Arvo.fill(b5, "Password", "secret-password") is Ok(b6)
  assert Arvo.click_button(b6, app, "Sign in") is Ok(b7)
  assert Arvo.path(b7) == "/tasks"
  assert Arvo.cookie(b7, "arvo_session") is Some(_)
  assert Arvo.cookie(b7, "XSRF-TOKEN") is Some(_)
  assert Arvo.visible?(b7, "Signed in as Ada Lovelace")
  assert Arvo.visible?(b7, "Write browser engine in Mo")
  assert not Arvo.visible?(b7, ".hidden-banner")
end

test "creating a task via form submission auto-attaches CSRF and updates SQLite DOM table"
  files = Files.in_memory({"public/assets/app.css": app_css_text()}).read_only
  sql = Sqlite.in_memory()
  rng = SecureRandom.seeded(2026)
  t0 = Time.parse("2026-11-27T01:00:00Z") or stop "t0"
  clock = Clock.fixed(t0)
  env = Env.of(test_env())
  app = ApiTest.start(ArvoE2eDemo, sql, rng, clock, env, files)
  assert Arvo.visit(Arvo.new(), app, "/login") is Ok(b1)
  assert Arvo.fill(b1, "Email", "ada@household.local") is Ok(b2)
  assert Arvo.fill(b2, "Password", "secret-password") is Ok(b3)
  assert Arvo.submit(b3, app, None) is Ok(b4)

  assert Arvo.fill(b4, "New task title", "Ship MoBrowse v0.1") is Ok(b5)
  assert Arvo.click_button(b5, app, "Add Task") is Ok(b6)
  assert Arvo.path(b6) == "/tasks"
  assert Arvo.visible?(b6, "Task created: Ship MoBrowse v0.1")
  assert Arvo.query_all(b6, "table tr").size == 3
end

test "Inertia v2 HTML shell data-page and X-Inertia JSON responses decode cleanly"
  files = Files.in_memory({"public/assets/app.css": app_css_text()}).read_only
  sql = Sqlite.in_memory()
  rng = SecureRandom.seeded(2026)
  t0 = Time.parse("2026-11-27T01:00:00Z") or stop "t0"
  clock = Clock.fixed(t0)
  env = Env.of(test_env())
  app = ApiTest.start(ArvoE2eDemo, sql, rng, clock, env, files)
  assert Arvo.visit(Arvo.new(), app, "/login") is Ok(b1)
  assert Arvo.fill(b1, "Email", "ada@household.local") is Ok(b2)
  assert Arvo.fill(b2, "Password", "secret-password") is Ok(b3)
  assert Arvo.submit(b3, app, None) is Ok(b4)

  # Full HTML shell Inertia response
  assert Arvo.visit(b4, app, "/inertia/tasks") is Ok(b5)
  assert Arvo.inertia_page(b5) is Ok(p1)
  assert p1.component == "Tasks/Index"
  assert p1.url == "/inertia/tasks"

  # X-Inertia: true XHR JSON response
  b_xhr = Arvo.with_inertia(b5, "dev")
  assert Arvo.visit(b_xhr, app, "/inertia/tasks") is Ok(b6)
  assert Arvo.inertia_page(b6) is Ok(p2)
  assert p2.component == "Tasks/Index"
end

test "responsive mobile viewport check passes /tasks and catches /broken-mobile overflow"
  files = Files.in_memory({"public/assets/app.css": app_css_text()}).read_only
  sql = Sqlite.in_memory()
  rng = SecureRandom.seeded(2026)
  t0 = Time.parse("2026-11-27T01:00:00Z") or stop "t0"
  clock = Clock.fixed(t0)
  env = Env.of(test_env())
  app = ApiTest.start(ArvoE2eDemo, sql, rng, clock, env, files)
  assert Arvo.visit(Arvo.new(), app, "/login") is Ok(b1)
  assert Arvo.fill(b1, "Email", "ada@household.local") is Ok(b2)
  assert Arvo.fill(b2, "Password", "secret-password") is Ok(b3)
  assert Arvo.submit(b3, app, None) is Ok(b4)

  mobile_tasks = Arvo.with_viewport(b4, 390.0, 844.0)
  assert not Arvo.has_horizontal_overflow?(mobile_tasks)

  # Cards stack vertically at 390px because of @media (max-width: 600px)
  cards = Arvo.query_all(mobile_tasks, ".card")
  assert cards.size == 2
  card0 = Layout.box_for_node(mobile_tasks.view.layout, cards.get(0) or 0) or stop "c0"
  card1 = Layout.box_for_node(mobile_tasks.view.layout, cards.get(1) or 0) or stop "c1"
  assert card1.border_box.y > card0.border_box.y

  # Intentional wide element is flagged on 390px mobile
  assert Arvo.visit(mobile_tasks, app, "/broken-mobile") is Ok(broken)
  assert Arvo.has_horizontal_overflow?(broken)
end
