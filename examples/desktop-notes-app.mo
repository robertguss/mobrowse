## Desktop Notes app built with `Mobrowse.Desktop` HTML/CSS + persistent `Sqlite` storage.
module DesktopNotesApp
expose NotesState(..),
NoteItem(..),
open_notes_schema,
load_notes,
save_note,
delete_note,
render_notes_html,
handle_notes_event
use Display
use Mobrowse.Desktop

## Single note row persisted in SQLite.
struct NoteItem
  id: Int
  title: Text
  body: Text
  category: Text
  updated_at: Text
end

## Full UI state for the Notes desktop window.
struct NotesState
  db: Sqlite.Database
  notes: List(NoteItem)
  selected_id: Option(Int)
  draft_title: Text
  draft_body: Text
  draft_category: Text
  search: Text
  status: Text
end

fn esc_html(s: Text) : Text
  s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace(
    "'",
    "&#39;"
  )
end

fn normalize_category(cat: Text) : Text
  trimmed = cat.trim
  if trimmed == "Work" or trimmed == "Ideas" or trimmed == "General"
    trimmed
  else
    "General"
  end
end

## Ensures the `notes` table exists and seeds an initial welcome note if empty.
fn open_notes_schema(db: Sqlite.Database) : Result(Unit, SqliteError)
  _r = try db.run(
    "CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, body TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'General', updated_at TEXT NOT NULL DEFAULT '') STRICT",
    []
  )
  cols = try db.query("PRAGMA table_info(notes)", [])
  var has_cat? = false
  for row in cols.rows
    if row.get(1) == Some(Sqlite.String("category"))
      has_cat? = true
      break
    end
  end
  if not has_cat?
    _alt = try db.run("ALTER TABLE notes ADD COLUMN category TEXT NOT NULL DEFAULT 'General'", [])
  end
  existing = try db.query("SELECT COUNT(*) FROM notes", [])
  cnt = case existing.rows.first
    Some(row):
      case row.first
        Some(Sqlite.Integer(n)): n
        None | Some(Sqlite.Null) | Some(Sqlite.Real(_)) | Some(Sqlite.String(_)) | Some(
          Sqlite.Blob(_)
        ): 0
      end
    None: 0
  end
  if cnt == 0
    _ins = try db.run(
      "INSERT INTO notes (title, body, category, updated_at) VALUES (?, ?, ?, ?)",
      [
        Sqlite.String("Welcome to Mo Notes"),
        Sqlite.String(
          "Pure-Mo HTML/CSS desktop UI backed by SQLite.\nPress Enter in body for multiple lines."
        ),
        Sqlite.String("General"),
        Sqlite.String("seed")
      ]
    )
  end
  Ok(Unit)
end

## Loads notes filtered by `search` (newest first).
fn load_notes(db: Sqlite.Database, search: Text) : Result(List(NoteItem), Text)
  q = search.trim
  rows = if q.empty?
    try db.query("SELECT id, title, body, category, updated_at FROM notes ORDER BY id DESC", [])
      .map_error(fn(e) "#{e}" end)
  else
    pat = "%#{q}%"
    try db.query(
      "SELECT id, title, body, category, updated_at FROM notes WHERE title LIKE ? OR body LIKE ? OR category LIKE ? ORDER BY id DESC",
      [Sqlite.String(pat), Sqlite.String(pat), Sqlite.String(pat)]
    ).map_error(fn(e) "#{e}" end)
  end
  Sqlite.decode[NoteItem](rows).map_error(fn(e) e.to_text end)
end

## Inserts or updates a note row, returning its persisted row ID.
fn save_note(db: Sqlite.Database, note_id: Option(Int), title: Text, body: Text, category: Text) : Result(
  Int,
  SqliteError
)
  clean_title = if title.trim.empty?: "Untitled Note" else: title.trim
  clean_cat = normalize_category(category)
  case note_id
    Some(nid):
      _u = try db.run(
        "UPDATE notes SET title = ?, body = ?, category = ?, updated_at = 'edited' WHERE id = ?",
        [
          Sqlite.String(clean_title),
          Sqlite.String(body),
          Sqlite.String(clean_cat),
          Sqlite.Integer(nid)
        ]
      )
      Ok(nid)
    None:
      res = try Sqlite.execute(
        db,
        "INSERT INTO notes (title, body, category, updated_at) VALUES (?, ?, ?, 'created')",
        [Sqlite.String(clean_title), Sqlite.String(body), Sqlite.String(clean_cat)]
      )
      Ok(res.last_insert_rowid)
  end
end

## Deletes the note with `note_id`.
fn delete_note(db: Sqlite.Database, note_id: Int) : Result(Unit, SqliteError)
  db.run("DELETE FROM notes WHERE id = ?", [Sqlite.Integer(note_id)])
end

fn init_state(db: Sqlite.Database) : NotesState
  items = case load_notes(db, "")
    Ok(ns): ns
    Error(_): []
  end
  case items.first
    Some(n): NotesState(
      db: db,
      notes: items,
      selected_id: Some(n.id),
      draft_title: n.title,
      draft_body: n.body,
      draft_category: normalize_category(n.category),
      search: "",
      status: "#{items.size} notes loaded"
    )
    None: NotesState(
      db: db,
      notes: [],
      selected_id: None,
      draft_title: "",
      draft_body: "",
      draft_category: "General",
      search: "",
      status: "Ready"
    )
  end
end

fn refresh_with_selection(db: Sqlite.Database, search: Text, sel_id: Option(Int), status: Text) : NotesState
  items = case load_notes(db, search)
    Ok(ns): ns
    Error(_): []
  end
  picked = case sel_id
    Some(want_id):
      case items.find(fn(n) n.id == want_id end)
        Some(hit): Some(hit)
        None: items.first
      end
    None: None
  end
  case picked
    Some(n): NotesState(
      db: db,
      notes: items,
      selected_id: Some(n.id),
      draft_title: n.title,
      draft_body: n.body,
      draft_category: normalize_category(n.category),
      search: search,
      status: status
    )
    None: NotesState(
      db: db,
      notes: items,
      selected_id: None,
      draft_title: "",
      draft_body: "",
      draft_category: "General",
      search: search,
      status: status
    )
  end
end

fn option_tag(value: Text, selected_cat: Text) : Text
  sel_attr = if value == selected_cat: " selected" else: ""
  "<option value=\"#{esc_html(value)}\"#{sel_attr}>#{esc_html(value)}</option>"
end

## Renders the responsive two-column HTML/CSS desktop interface for `st`.
fn render_notes_html(st: NotesState) : Text
  var sidebar_items = []
  for n in st.notes
    active? = st.selected_id == Some(n.id)
    cls = if active?: "note-link active" else: "note-link"
    preview = if n.body.trim.empty?: "Empty note" else: n.body.trim.replace("\n", " ")
    sidebar_items = sidebar_items.append(
      "<a class=\"#{cls}\" href=\"note://select/#{n.id}\"><div class=\"note-title\">[#{esc_html(
        n.category
      )}] #{esc_html(n.title)}</div><div class=\"note-sub\">#{esc_html(preview)}</div></a>"
    )
  end
  if sidebar_items.empty?
    sidebar_items = ["<div class=\"empty-list\">No matching notes</div>"]
  end
  mode_badge = case st.selected_id
    Some(id): "Editing ##{id} (#{st.draft_category})"
    None: "New draft"
  end
  cat_opts = [
    option_tag("General", st.draft_category),
    option_tag("Work", st.draft_category),
    option_tag("Ideas", st.draft_category)
  ].join("")

  """
    <!doctype html>
    <html>
      <head>
        <title>Mo Notes</title>
        <style>
          body { margin: 0; padding: 0; background-color: #f1f5f9; color: #0f172a; font-size: 14px; }
          .shell { display: flex; min-height: 640px; }
          .sidebar { width: 260px; background-color: #0f172a; color: #e2e8f0; padding: 16px; border-right: 1px solid #1e293b; }
          .brand { font-size: 18px; font-weight: bold; color: #f8fafc; margin-bottom: 12px; }
          .search-row { margin-bottom: 10px; }
          .new-btn { display: block; background-color: #0284c7; color: #ffffff; text-decoration: none; padding: 8px 12px; border-radius: 6px; font-weight: bold; margin-bottom: 12px; }
          .note-link { display: block; padding: 10px; border-radius: 6px; text-decoration: none; color: #cbd5e1; margin-bottom: 6px; background-color: #1e293b; }
          .note-link.active { background-color: #0369a1; color: #ffffff; }
          .note-title { font-weight: bold; font-size: 13px; margin-bottom: 3px; }
          .note-sub { font-size: 11px; color: #94a3b8; }
          .empty-list { color: #94a3b8; font-size: 12px; padding: 8px; }
          .editor { flex-grow: 1; padding: 24px; background-color: #ffffff; }
          .topbar { display: flex; justify-content: space-between; margin-bottom: 16px; border-bottom: 1px solid #e2e8f0; padding-bottom: 10px; }
          .badge { color: #0369a1; font-weight: bold; font-size: 12px; }
          .status { color: #64748b; font-size: 12px; }
          .field-label { font-size: 12px; font-weight: bold; color: #475569; margin-bottom: 6px; }
          .actions { display: flex; gap: 10px; margin-top: 14px; }
        </style>
      </head>
      <body>
        <div class="shell">
          <div class="sidebar">
            <div class="brand">Mo Notes</div>
            <form class="search-row" action="/search">
              <input type="text" name="q" value="#{esc_html(st.search)}" placeholder="Filter notes..." style="width: 160px; height: 28px;" />
              <button type="submit">Find</button>
            </form>
            <a class="new-btn" href="note://new">+ New Note</a>
            #{sidebar_items.join("")}
          </div>
          <div class="editor">
            <div class="topbar">
              <div class="badge">#{esc_html(mode_badge)}</div>
              <div class="status">#{esc_html(st.status)}</div>
            </div>
            <form action="/save">
              <div class="field-label">Title</div>
              <input type="text" name="title" value="#{esc_html(st.draft_title)}" placeholder="Note title" style="width: 520px; height: 32px; margin-bottom: 12px;" />
              <div class="field-label">Category</div>
              <select name="category" style="display: block; width: 180px; height: 30px; margin-bottom: 12px;">
                #{cat_opts}
              </select>
              <div class="field-label">Body</div>
              <textarea name="body" placeholder="Write note markdown or plain text..." style="width: 520px; height: 280px;">#{esc_html(
    st.draft_body
  )}</textarea>
              <div class="actions">
                <button type="submit" name="op" value="save">Save Note</button>
                <button type="submit" name="op" value="delete">Delete</button>
              </div>
            </form>
          </div>
        </div>
      </body>
    </html>
  """
end

## Handles link clicks and form submissions against `st.db`.
fn handle_notes_event(st: NotesState, ev: Desktop.AppEvent) : Desktop.DesktopAction(NotesState)
  case ev
    Desktop.AppLinkClicked(href: href):
      if href == "note://new"
        var upd = st
        upd.selected_id = None
        upd.draft_title = ""
        upd.draft_body = ""
        upd.draft_category = "General"
        upd.status = "Composing new note"
        return Desktop.Update(state: upd)
      else if href.starts_with?("note://select/")
        raw_id = href.replace("note://select/", "")
        return case raw_id.to_int
          Some(nid): Desktop.Update(
            state: refresh_with_selection(st.db, st.search, Some(nid), "Opened note ##{nid}")
          )
          None: Desktop.Keep(state: st)
        end
      end
      Desktop.Keep(state: st)
    Desktop.AppFormSubmitted(action: act, method: _, fields: fields):
      if act == "/search"
        q = fields.get("q") or ""
        return Desktop.Update(
          state: refresh_with_selection(
            st.db,
            q,
            st.selected_id,
            if q.trim.empty?: "Showing all notes" else: "Filtered by '#{q.trim}'"
          )
        )
      end
      op = fields.get("op") or "save"
      if op == "delete"
        case st.selected_id
          Some(nid):
            case delete_note(st.db, nid)
              Ok(_): return Desktop.Update(
                state: refresh_with_selection(st.db, st.search, None, "Deleted note ##{nid}")
              )
              Error(err):
                var bad = st
                bad.status = "Delete error: #{err}"
                return Desktop.Update(state: bad)
            end
          None: return Desktop.Keep(state: st)
        end
      else
        t = fields.get("title") or st.draft_title
        b = fields.get("body") or st.draft_body
        c = fields.get("category") or st.draft_category
        case save_note(st.db, st.selected_id, t, b, c)
          Ok(nid): return Desktop.Update(
            state: refresh_with_selection(st.db, st.search, Some(nid), "Saved note ##{nid}")
          )
          Error(err):
            var bad = st
            bad.status = "Save error: #{err}"
            return Desktop.Update(state: bad)
        end
      end
    Desktop.AppInputChanged(name: _, value: _) | Desktop.AppButtonClicked(name: _, value: _) | Desktop
      .AppCheckboxToggled(name: _, value: _, checked?: _) | Desktop.AppKeyPressed(
        key: _,
        modifiers: _
      ) | Desktop.AppFileDropped(path: _) | Desktop.AppResized(width: _, height: _) | Desktop
      .AppTick(tick: _): Desktop.Keep(state: st)
    Desktop.AppMenuTriggered(id: mid):
      if mid == "file.new"
        var upd = st
        upd.selected_id = None
        upd.draft_title = ""
        upd.draft_body = ""
        upd.draft_category = "General"
        upd.status = "Composing new note"
        return Desktop.Update(state: upd)
      else if mid == "file.quit"
        return Desktop.Quit(exit_code: 0, state: st)
      end
      Desktop.Keep(state: st)
  end
end

fn notes_app_menus() : List(Display.Menu)
  [
    Display.menu(
      "File",
      [
        Display.menu_item("file.new", "New Note", "CmdOrCtrl+N"),
        Display.menu_separator(),
        Display.menu_item("file.quit", "Quit", "CmdOrCtrl+Q")
      ]
    )
  ]
end

fn main(display: Display, sqlite: Sqlite) : Int
  db = case sqlite.open("notes.sqlite")
    Ok(d): d
    Error(_): return 1
  end
  case open_notes_schema(db)
    Ok(_): Unit
    Error(_): return 2
  end
  spec = Desktop.default_app_spec("Mo Notes", 900, 640)
  opts = Desktop.DesktopAppOptions(menus: notes_app_menus(), tick_interval_ms: 0, custom_fonts: [])
  case Desktop.run_html_app_with_options(
    display,
    spec,
    opts,
    init_state(db),
    render_notes_html,
    handle_notes_event
  )
    Ok((code, _)): code
    Error(_): 3
  end
end

test "desktop notes app CRUD and search roundtrip with Display.fake and Sqlite.in_memory"
  sql = Sqlite.in_memory()
  assert sql.open("notes-test.sqlite") is Ok(db)
  assert open_notes_schema(db) == Ok(Unit)
  s0 = init_state(db)
  assert s0.notes.size == 1

  # Simulate New Note -> type/submit -> filter -> delete through AppEvents + Display.fake window run.
  s1 = case handle_notes_event(s0, Desktop.AppLinkClicked(href: "note://new"))
    Desktop.Update(state: ns): ns
    Desktop.Keep(state: _) | Desktop.SetTitle(title: _, state: _) | Desktop.Quit(
      exit_code: _,
      state: _
    ): stop "expected Update"
  end
  assert s1.selected_id is None

  s2 = case handle_notes_event(
    s1,
    Desktop.AppFormSubmitted(
      action: "/save",
      method: "GET",
      fields: {"title": "Groceries", "body": "Apples\nand oats", "category": "Work", "op": "save"}
    )
  )
    Desktop.Update(state: ns): ns
    Desktop.Keep(state: _) | Desktop.SetTitle(title: _, state: _) | Desktop.Quit(
      exit_code: _,
      state: _
    ): stop "expected save Update"
  end
  assert s2.notes.size == 2
  assert s2.draft_title == "Groceries"
  assert s2.draft_body == "Apples\nand oats"
  assert s2.draft_category == "Work"
  assert render_notes_html(s2).contains?("value=\"Work\" selected")

  s3 = case handle_notes_event(
    s2,
    Desktop.AppFormSubmitted(action: "/search", method: "GET", fields: {"q": "Work"})
  )
    Desktop.Update(state: ns): ns
    Desktop.Keep(state: _) | Desktop.SetTitle(title: _, state: _) | Desktop.Quit(
      exit_code: _,
      state: _
    ): stop "expected search Update"
  end
  assert s3.notes.size == 1
  assert (s3.notes.first or stop "note").body == "Apples\nand oats"

  # Drive actual Display window loop with MenuTriggered + CloseRequested via run_html_app_with_options.
  disp = Display.fake([
    Display.MenuTriggered(id: "file.new"),
    Display.MenuTriggered(id: "file.quit")
  ])
  opts = Desktop.DesktopAppOptions(menus: notes_app_menus(), tick_interval_ms: 0, custom_fonts: [])
  res = Desktop.run_html_app_with_options(
    disp,
    Desktop.default_app_spec("Mo Notes Test", 860, 620),
    opts,
    s2,
    render_notes_html,
    handle_notes_event
  )
  assert res is Ok((0, s_quit))
  assert s_quit.selected_id is None
  assert s_quit.draft_title == ""

  nid_to_del = s3.selected_id or stop "selected id"
  s4 = case handle_notes_event(
    s3,
    Desktop.AppFormSubmitted(action: "/save", method: "GET", fields: {"op": "delete"})
  )
    Desktop.Update(state: ns): ns
    Desktop.Keep(state: _) | Desktop.SetTitle(title: _, state: _) | Desktop.Quit(
      exit_code: _,
      state: _
    ): stop "expected delete Update"
  end
  assert s4.notes.empty?
  assert load_notes(db, "") is Ok(rem)
  assert not rem.any?(fn(n) n.id == nid_to_del end)
end
