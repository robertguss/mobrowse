## SQLite persistence layer and `about:` page generators for the standalone MoBrowse desktop browser.
module Storage
expose DownloadRecord(..),
origin_key,
init_db,
open_storage,
is_bookmarked?,
toggle_bookmark,
list_bookmarks,
record_history,
list_history,
load_origin_storage,
save_origin_storage,
save_session_tabs,
load_session_tabs,
record_download,
list_downloads,
synthetic_html_for_about
use Mobrowse.Url

## Download record persisted in the `downloads` SQLite table.
struct DownloadRecord
  id: Int
  url: Text
  filename: Text
  path: Text
  size_bytes: Int
  status: Text
end

fn esc_html(s: Text) : Text
  s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace(
    "'",
    "&#39;"
  )
end

## Normalizes `raw_url` into its origin string (`scheme://host[:port]` or `about:<host>`).
fn origin_key(raw_url: Text) : Text
  t = raw_url.trim
  return "" if t.empty?
  case Url.parse(t)
    Error(_): ""
    Ok(u):
      if u.scheme == "about"
        "about:#{u.host}"
      else if u.host.empty?
        u.scheme
      else
        case u.port
          Some(p):
            if (u.scheme == "http" and p == 80) or (u.scheme == "https" and p == 443)
              "#{u.scheme}://#{u.host}"
            else
              "#{u.scheme}://#{u.host}:#{p}"
            end
          None: "#{u.scheme}://#{u.host}"
        end
      end
  end
end

## Initializes all `STRICT` tables required by the desktop browser database.
fn init_db(db: Sqlite.Database) : Unit
  _b = db.run(
    "CREATE TABLE IF NOT EXISTS bookmarks (id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL UNIQUE, title TEXT NOT NULL) STRICT",
    []
  )
  _h = db.run(
    "CREATE TABLE IF NOT EXISTS history (id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, title TEXT NOT NULL) STRICT",
    []
  )
  _ls = db.run(
    "CREATE TABLE IF NOT EXISTS local_storage (origin TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (origin, key)) STRICT",
    []
  )
  _st = db.run(
    "CREATE TABLE IF NOT EXISTS session_tabs (idx INTEGER PRIMARY KEY, url TEXT NOT NULL, active INTEGER NOT NULL) STRICT",
    []
  )
  _dl = db.run(
    "CREATE TABLE IF NOT EXISTS downloads (id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, filename TEXT NOT NULL, path TEXT NOT NULL, size_bytes INTEGER NOT NULL, status TEXT NOT NULL) STRICT",
    []
  )
  Unit
end

## Opens the browser SQLite database at `path` and ensures schema tables exist.
fn open_storage(sqlite: Sqlite, path: Text) : Option(Sqlite.Database)
  case sqlite.open(path)
    Ok(db):
      init_db(db)
      Some(db)
    Error(_): None
  end
end

fn col_text(row: List(Sqlite.Value), idx: Int) : Text
  case row.get(idx)
    Some(Sqlite.String(s)): s
    None | Some(Sqlite.Null) | Some(Sqlite.Integer(_)) | Some(Sqlite.Real(_)) | Some(Sqlite.Blob(_)): ""
  end
end

fn col_int(row: List(Sqlite.Value), idx: Int) : Int
  case row.get(idx)
    Some(Sqlite.Integer(n)): n
    None | Some(Sqlite.Null) | Some(Sqlite.String(_)) | Some(Sqlite.Real(_)) | Some(Sqlite.Blob(_)): 0
  end
end

fn decode_url_title_rows(res: Sqlite.Rows) : List((Text, Text))
  var out = []
  for row in res.rows
    u = col_text(row, 0)
    t = col_text(row, 1)
    if not u.empty?
      out = out.append((u, if t.empty?: u else: t))
    end
  end
  out
end

## Returns true when `url` is present in `bookmarks`.
fn is_bookmarked?(db_opt: Option(Sqlite.Database), url: Text) : Bool
  return false if url.empty?
  case db_opt
    None: false
    Some(db):
      case db.query("SELECT 1 FROM bookmarks WHERE url = ? LIMIT 1", [Sqlite.String(url)])
        Ok(res): not res.rows.empty?
        Error(_): false
      end
  end
end

## Toggles `url` in `bookmarks`, returning true if now saved or false if removed.
fn toggle_bookmark(db_opt: Option(Sqlite.Database), url: Text, title: Text) : Bool
  return false if url.empty?
  case db_opt
    None: false
    Some(db):
      if is_bookmarked?(db_opt, url)
        _d = db.run("DELETE FROM bookmarks WHERE url = ?", [Sqlite.String(url)])
        false
      else
        clean_title = if title.trim.empty?: url else: title.trim
        _i = db.run(
          "INSERT OR REPLACE INTO bookmarks (url, title) VALUES (?, ?)",
          [Sqlite.String(url), Sqlite.String(clean_title)]
        )
        true
      end
  end
end

## Lists up to 100 most recent bookmarks as `(url, title)` pairs.
fn list_bookmarks(db_opt: Option(Sqlite.Database)) : List((Text, Text))
  case db_opt
    None: []
    Some(db):
      case db.query("SELECT url, title FROM bookmarks ORDER BY id DESC LIMIT 100", [])
        Ok(res): decode_url_title_rows(res)
        Error(_): []
      end
  end
end

## Records a visited page in `history` (ignoring internal collection URLs).
fn record_history(db_opt: Option(Sqlite.Database), url: Text, title: Text) : Unit
  low = url.trim.ascii_lowercase
  return Unit if low.empty? or
    low == "about:bookmarks" or
    low == "about:history" or
    low == "about:downloads"
  case db_opt
    None: Unit
    Some(db):
      clean_title = if title.trim.empty?: url else: title.trim
      _i = db.run(
        "INSERT INTO history (url, title) VALUES (?, ?)",
        [Sqlite.String(url), Sqlite.String(clean_title)]
      )
      Unit
  end
end

## Lists up to 100 most recent history entries as `(url, title)` pairs.
fn list_history(db_opt: Option(Sqlite.Database)) : List((Text, Text))
  case db_opt
    None: []
    Some(db):
      case db.query("SELECT url, title FROM history ORDER BY id DESC LIMIT 100", [])
        Ok(res): decode_url_title_rows(res)
        Error(_): []
      end
  end
end

## Loads persisted `localStorage` key/value pairs for `origin`.
fn load_origin_storage(db_opt: Option(Sqlite.Database), origin: Text) : Map(Text, Text)
  return {} if origin.trim.empty?
  case db_opt
    None: {}
    Some(db):
      case db.query(
        "SELECT key, value FROM local_storage WHERE origin = ?",
        [Sqlite.String(origin)]
      )
        Error(_): {}
        Ok(res):
          var out = {}
          for row in res.rows
            k = col_text(row, 0)
            v = col_text(row, 1)
            out = out.set(k, v)
          end
          out
      end
  end
end

## Replaces persisted `localStorage` entries for `origin` with `entries`.
fn save_origin_storage(db_opt: Option(Sqlite.Database), origin: Text, entries: Map(Text, Text)) : Unit
  return Unit if origin.trim.empty?
  case db_opt
    None: Unit
    Some(db):
      _d = db.run("DELETE FROM local_storage WHERE origin = ?", [Sqlite.String(origin)])
      for (k, v) in entries
        _i = db.run(
          "INSERT INTO local_storage (origin, key, value) VALUES (?, ?, ?)",
          [Sqlite.String(origin), Sqlite.String(k), Sqlite.String(v)]
        )
      end
      Unit
  end
end

## Saves open tab URLs and active tab index to `session_tabs`.
fn save_session_tabs(db_opt: Option(Sqlite.Database), urls: List(Text), active_idx: Int) : Unit
  case db_opt
    None: Unit
    Some(db):
      _d = db.run("DELETE FROM session_tabs", [])
      var i = 0
      for u in urls
        act_v = if i == active_idx: 1 else: 0
        _ins = db.run(
          "INSERT INTO session_tabs (idx, url, active) VALUES (?, ?, ?)",
          [Sqlite.Integer(i), Sqlite.String(u), Sqlite.Integer(act_v)]
        )
        i += 1
      end
      Unit
  end
end

## Loads persisted session `(urls, active_idx)` from `session_tabs`.
fn load_session_tabs(db_opt: Option(Sqlite.Database)) : (List(Text), Int)
  case db_opt
    None: ([], 0)
    Some(db):
      case db.query("SELECT idx, url, active FROM session_tabs ORDER BY idx ASC", [])
        Error(_): ([], 0)
        Ok(res):
          var urls = []
          var active_i = 0
          var row_i = 0
          for row in res.rows
            u = col_text(row, 1)
            act = col_int(row, 2)
            if not u.empty?
              if act != 0
                active_i = urls.size
              end
              urls = urls.append(u)
            end
            row_i += 1
          end
          (urls, active_i)
      end
  end
end

## Inserts a completed or failed download record into `downloads`.
fn record_download(
  db_opt: Option(Sqlite.Database),
  url: Text,
  filename: Text,
  path: Text,
  size_bytes: Int,
  status: Text
) : Unit
  case db_opt
    None: Unit
    Some(db):
      _i = db.run(
        "INSERT INTO downloads (url, filename, path, size_bytes, status) VALUES (?, ?, ?, ?, ?)",
        [
          Sqlite.String(url),
          Sqlite.String(filename),
          Sqlite.String(path),
          Sqlite.Integer(size_bytes),
          Sqlite.String(status)
        ]
      )
      Unit
  end
end

## Lists up to 100 most recent download records.
fn list_downloads(db_opt: Option(Sqlite.Database)) : List(DownloadRecord)
  case db_opt
    None: []
    Some(db):
      case db.query(
        "SELECT id, url, filename, path, size_bytes, status FROM downloads ORDER BY id DESC LIMIT 100",
        []
      )
        Error(_): []
        Ok(res):
          var out = []
          for row in res.rows
            out = out.append(
              DownloadRecord(
                id: col_int(row, 0),
                url: col_text(row, 1),
                filename: col_text(row, 2),
                path: col_text(row, 3),
                size_bytes: col_int(row, 4),
                status: col_text(row, 5)
              )
            )
          end
          out
      end
  end
end

fn render_collection_html(heading: Text, empty_msg: Text, items: List((Text, Text))) : Text
  rows = if items.empty?
    "<p style=\"color: #64748b;\">#{esc_html(empty_msg)}</p>"
  else
    items.map(fn(pair)
      (u, t) = pair
      "<div style=\"padding: 10px 12px; border: 1px solid #e2e8f0; border-radius: 6px; margin-bottom: 8px; background: #ffffff;\"><a href=\"#{esc_html(
        u
      )}\" style=\"color: #0369a1; font-weight: bold; text-decoration: none;\">#{esc_html(t)}</a><div style=\"font-size: 12px; color: #64748b; margin-top: 2px;\">#{esc_html(
        u
      )}</div></div>"
    end).join("")
  end
  """
    <!doctype html>
    <html>
      <head><title>#{esc_html(heading)}</title></head>
      <body style="margin: 0; padding: 24px; background: #f8fafc; color: #0f172a; font-size: 14px;">
        <div style="margin-bottom: 16px;">
          <a href="about:mobrowse" style="margin-right: 14px; color: #0284c7;">Start</a>
          <a href="about:showcase" style="margin-right: 14px; color: #0284c7;">Showcase</a>
          <a href="about:bookmarks" style="margin-right: 14px; color: #0284c7;">Bookmarks</a>
          <a href="about:history" style="margin-right: 14px; color: #0284c7;">History</a>
          <a href="about:downloads" style="color: #0284c7;">Downloads</a>
        </div>
        <h1 style="font-size: 22px; margin: 0 0 14px 0;">#{esc_html(heading)}</h1>
        #{rows}
      </body>
    </html>
  """
end

fn render_downloads_html(items: List(DownloadRecord)) : Text
  rows = if items.empty?
    "<p style=\"color: #64748b;\">No downloads yet. Right-click a link or press Ctrl/Cmd+Shift+S to save a page.</p>"
  else
    items.map(fn(d)
      "<div style=\"padding: 10px 12px; border: 1px solid #e2e8f0; border-radius: 6px; margin-bottom: 8px; background: #ffffff;\"><div style=\"font-weight: bold; color: #0f172a;\">#{esc_html(
        d.filename
      )} <span style=\"color: #0369a1;\">(#{d.size_bytes} bytes — #{esc_html(d.status)})</span></div><div style=\"font-size: 12px; color: #475569; margin-top: 2px;\">Saved to: #{esc_html(
        d.path
      )}</div><div style=\"font-size: 12px; color: #64748b; margin-top: 2px;\">Source: <a href=\"#{esc_html(
        d.url
      )}\" style=\"color: #0284c7;\">#{esc_html(d.url)}</a></div></div>"
    end).join("")
  end
  """
    <!doctype html>
    <html>
      <head><title>Downloads</title></head>
      <body style="margin: 0; padding: 24px; background: #f8fafc; color: #0f172a; font-size: 14px;">
        <div style="margin-bottom: 16px;">
          <a href="about:mobrowse" style="margin-right: 14px; color: #0284c7;">Start</a>
          <a href="about:showcase" style="margin-right: 14px; color: #0284c7;">Showcase</a>
          <a href="about:bookmarks" style="margin-right: 14px; color: #0284c7;">Bookmarks</a>
          <a href="about:history" style="margin-right: 14px; color: #0284c7;">History</a>
          <a href="about:downloads" style="color: #0284c7;">Downloads</a>
        </div>
        <h1 style="font-size: 22px; margin: 0 0 14px 0;">Downloads</h1>
        #{rows}
      </body>
    </html>
  """
end

## Generates synthetic HTML for `about:bookmarks`, `about:history`, and `about:downloads`.
fn synthetic_html_for_about(db_opt: Option(Sqlite.Database), target_url: Text) : Option(
  (Text, Text)
)
  low = target_url.trim.ascii_lowercase
  if low == "about:bookmarks"
    Some((
      "about:bookmarks",
      render_collection_html(
        "Bookmarks",
        "No bookmarks saved yet. Press Ctrl+D or click ☆ to bookmark a page.",
        list_bookmarks(db_opt)
      )
    ))
  else if low == "about:history"
    Some((
      "about:history",
      render_collection_html("History", "No visited pages recorded yet.", list_history(db_opt))
    ))
  else if low == "about:downloads"
    Some(("about:downloads", render_downloads_html(list_downloads(db_opt))))
  else
    None
  end
end

test "storage persists bookmarks, history, local_storage by origin, session tabs, downloads, and about pages"
  assert origin_key("https://Example.COM:443/docs?a=1#h") == "https://example.com"
  assert origin_key("http://localhost:8080/app") == "http://localhost:8080"
  assert origin_key("about:mobrowse") == "about:mobrowse"

  sqlite = Sqlite.in_memory()
  db_opt = open_storage(sqlite, "browser-test.sqlite")
  assert db_opt is Some(_)

  # Bookmarks & History
  assert not is_bookmarked?(db_opt, "https://example.org/")
  assert toggle_bookmark(db_opt, "https://example.org/", "Example")
  assert is_bookmarked?(db_opt, "https://example.org/")
  assert list_bookmarks(db_opt) == [("https://example.org/", "Example")]
  record_history(db_opt, "https://example.org/p1", "Page One")
  assert list_history(db_opt) == [("https://example.org/p1", "Page One")]

  # Per-origin localStorage
  save_origin_storage(db_opt, "https://a.test", {"theme": "dark", "user": "mo"})
  save_origin_storage(db_opt, "https://b.test", {"theme": "light"})
  assert load_origin_storage(db_opt, "https://a.test") == {"theme": "dark", "user": "mo"}
  assert load_origin_storage(db_opt, "https://b.test") == {"theme": "light"}

  # Session tabs
  save_session_tabs(db_opt, ["about:mobrowse", "https://example.org/p1"], 1)
  (restored, active_i) = load_session_tabs(db_opt)
  assert restored == ["about:mobrowse", "https://example.org/p1"] and active_i == 1

  # Downloads + about:downloads HTML
  record_download(db_opt, "https://example.org/app.zip", "app.zip", "/tmp/app.zip", 1024, "saved")
  dls = list_downloads(db_opt)
  assert dls.size == 1
  assert (dls.first or stop "dl").filename == "app.zip"
  assert synthetic_html_for_about(db_opt, "about:downloads") is Some((_, dl_html))
  assert dl_html.contains?("app.zip") and dl_html.contains?("1024 bytes")
  assert synthetic_html_for_about(db_opt, "about:bookmarks") is Some((_, bm_html))
  assert bm_html.contains?("https://example.org/")
end
