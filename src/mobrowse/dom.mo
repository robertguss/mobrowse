## Arena-based immutable DOM tree representation and query/form/link extraction helpers.
module Mobrowse.Dom
expose NodeKind(..),
Node(..),
Document(..),
ScriptEntry(..),
FormControl(..),
FormSpec(..),
empty,
add_element,
add_element_lower,
add_text,
add_comment,
add_detached_element,
add_detached_text,
set_title,
set_attr,
remove_attr,
set_text,
remove_child,
remove_node,
append_existing_child,
insert_before_child,
add_class,
remove_class,
toggle_class,
get_inline_style,
set_inline_style,
graft_children,
node,
tag_of,
attrs_of,
attr,
has_attr?,
id_attr,
classes,
has_class?,
raw_text,
inner_text,
find_by_tag,
style_texts,
script_texts,
script_entries,
stylesheet_hrefs,
supported_image_url?,
image_srcs,
resolve_img_src,
select_options,
details_summary_id,
initial_open_details,
links,
forms,
find_label_for,
extract_inertia_data_page,
to_html,
inner_html,
to_outline

## Kind of one node in the DOM arena.
enum NodeKind
  NodeDocument
  NodeElement(tag: Text, attrs: List((Text, Text)))
  NodeText(text: Text)
  NodeComment(text: Text)
end

## One node stored in `Document.nodes` by integer index.
struct Node
  id: Int
  kind: NodeKind
  parent: Option(Int)
  children: List(Int)
end

## Whole parsed HTML document stored as a flat node arena.
struct Document
  root: Int
  nodes: List(Node)
  title: Text
end

## One control discovered inside a `<form>` element.
struct FormControl
  node_id: Int
  tag: Text
  input_type: Text
  name: Text
  value: Text
  placeholder: Text
  checked?: Bool
  disabled?: Bool
end

## Extracted `<form>` action, method, and descendant controls.
struct FormSpec
  form_id: Int
  action: Text
  method: Text
  controls: List(FormControl)
end

## Creates an empty `Document` with root node `0`.
fn empty() : Document
  root_node = Node(id: 0, kind: NodeDocument, parent: None, children: [])
  Document(root: 0, nodes: [root_node], title: "")
end

fn attach_child(doc: Document, parent_id: Int, new_node: Node) : (Document, Int)
  var d = doc
  new_id = d.nodes.size
  var n = new_node
  n.id = new_id
  d.nodes = d.nodes.append(n)
  case d.nodes.get(parent_id)
    Some(p):
      var updated = p
      updated.children = updated.children.append(new_id)
      d.nodes = d.nodes.set(parent_id, updated) or stop "dom parent"
    None: Unit
  end
  (d, new_id)
end

## Appends an element node with pre-lowercased tag and attribute names under `parent_id`.
fn add_element_lower(doc: Document, parent_id: Int, tag: Text, attrs: List((Text, Text))) : (
  Document,
  Int
)
  attach_child(
    doc,
    parent_id,
    Node(id: 0, kind: NodeElement(tag: tag, attrs: attrs), parent: Some(parent_id), children: [])
  )
end

## Appends an element node under `parent_id` and returns `(updated_doc, new_node_id)`.
fn add_element(doc: Document, parent_id: Int, tag: Text, attrs: List((Text, Text))) : (
  Document,
  Int
)
  lower_attrs = attrs.map(fn(kv) (kv.0.ascii_lowercase, kv.1) end)
  attach_child(
    doc,
    parent_id,
    Node(
      id: 0,
      kind: NodeElement(tag: tag.ascii_lowercase, attrs: lower_attrs),
      parent: Some(parent_id),
      children: []
    )
  )
end

## Appends a text node under `parent_id` and returns `(updated_doc, new_node_id)`.
fn add_text(doc: Document, parent_id: Int, text: Text) : (Document, Int)
  attach_child(
    doc,
    parent_id,
    Node(id: 0, kind: NodeText(text: text), parent: Some(parent_id), children: [])
  )
end

## Appends a comment node under `parent_id` and returns `(updated_doc, new_node_id)`.
fn add_comment(doc: Document, parent_id: Int, text: Text) : (Document, Int)
  attach_child(
    doc,
    parent_id,
    Node(id: 0, kind: NodeComment(text: text), parent: Some(parent_id), children: [])
  )
end

## Updates the document title.
fn set_title(doc: Document, title: Text) : Document
  var d = doc
  d.title = title
  d
end

## Appends a detached element node (`parent: None`) and returns `(updated_doc, new_node_id)`.
fn add_detached_element(doc: Document, tag: Text, attrs: List((Text, Text))) : (Document, Int)
  lower_attrs = attrs.map(fn(kv) (kv.0.ascii_lowercase, kv.1) end)
  var d = doc
  new_id = d.nodes.size
  d.nodes = d.nodes.append(
    Node(
      id: new_id,
      kind: NodeElement(tag: tag.ascii_lowercase, attrs: lower_attrs),
      parent: None,
      children: []
    )
  )
  (d, new_id)
end

## Appends a detached text node (`parent: None`) and returns `(updated_doc, new_node_id)`.
fn add_detached_text(doc: Document, text: Text) : (Document, Int)
  var d = doc
  new_id = d.nodes.size
  d.nodes = d.nodes.append(Node(id: new_id, kind: NodeText(text: text), parent: None, children: []))
  (d, new_id)
end

## Sets or replaces attribute `name` (case-insensitive) on element node `id`.
fn set_attr(doc: Document, id: Int, name: Text, value: Text) : Document
  low = name.ascii_lowercase
  case doc.nodes.get(id)
    None: doc
    Some(n):
      case n.kind
        NodeElement(tag: t, attrs: attrs):
          var found? = false
          var next_attrs = []
          for (k, v) in attrs
            if k == low
              if not found?
                next_attrs = next_attrs.append((low, value))
                found? = true
              end
            else
              next_attrs = next_attrs.append((k, v))
            end
          end
          if not found?
            next_attrs = next_attrs.append((low, value))
          end
          var upd = n
          upd.kind = NodeElement(tag: t, attrs: next_attrs)
          var d = doc
          d.nodes = d.nodes.set(id, upd) or stop "dom set_attr"
          d
        NodeDocument | NodeText(text: _) | NodeComment(text: _): doc
      end
  end
end

## Removes attribute `name` (case-insensitive) from element node `id`.
fn remove_attr(doc: Document, id: Int, name: Text) : Document
  low = name.ascii_lowercase
  case doc.nodes.get(id)
    None: doc
    Some(n):
      case n.kind
        NodeElement(tag: t, attrs: attrs):
          next_attrs = attrs.filter(fn(kv) kv.0 != low end)
          var upd = n
          upd.kind = NodeElement(tag: t, attrs: next_attrs)
          var d = doc
          d.nodes = d.nodes.set(id, upd) or stop "dom remove_attr"
          d
        NodeDocument | NodeText(text: _) | NodeComment(text: _): doc
      end
  end
end

## Replaces text content of a text or element node (updating `doc.title` for `<title>`).
fn set_text(doc: Document, id: Int, text: Text) : Document
  case doc.nodes.get(id)
    None: doc
    Some(n):
      case n.kind
        NodeText(text: _):
          var upd = n
          upd.kind = NodeText(text: text)
          var d = doc
          d.nodes = d.nodes.set(id, upd) or stop "dom set_text"
          d
        NodeElement(tag: tag, attrs: _):
          var d = doc
          for cid in n.children
            if d.nodes.get(cid) is Some(cn)
              var cupd = cn
              cupd.parent = None
              d.nodes = d.nodes.set(cid, cupd) or stop "dom clear child"
            end
          end
          if d.nodes.get(id) is Some(en)
            var eupd = en
            eupd.children = []
            d.nodes = d.nodes.set(id, eupd) or stop "dom clear kids"
          end
          if not text.empty?
            (d1, _) = add_text(d, id, text)
            d = d1
          end
          if tag == "title"
            d = set_title(d, text)
          end
          d
        NodeDocument | NodeComment(text: _): doc
      end
  end
end

## Detaches `child_id` from `parent_id`.
fn remove_child(doc: Document, parent_id: Int, child_id: Int) : Document
  var d = doc
  if d.nodes.get(parent_id) is Some(pn)
    var pupd = pn
    pupd.children = pn.children.filter(fn(c) c != child_id end)
    d.nodes = d.nodes.set(parent_id, pupd) or stop "dom remove_child"
  end
  if d.nodes.get(child_id) is Some(cn)
    if cn.parent == Some(parent_id)
      var cupd = cn
      cupd.parent = None
      d.nodes = d.nodes.set(child_id, cupd) or stop "dom detach"
    end
  end
  d
end

## Detaches node `id` from its current parent, if any.
fn remove_node(doc: Document, id: Int) : Document
  case doc.nodes.get(id)
    Some(n):
      case n.parent
        Some(pid): remove_child(doc, pid, id)
        None: doc
      end
    None: doc
  end
end

fn is_ancestor_of?(doc: Document, cand_anc: Int, node_id: Int) : Bool
  var cur = Some(node_id)
  var steps = 0
  while cur is Some(nid) and steps <= doc.nodes.size
    return true if nid == cand_anc
    cur = case doc.nodes.get(nid)
      Some(n): n.parent
      None: None
    end
    steps += 1
  end
  false
end

## Moves existing node `child_id` to the end of `parent_id.children`, guarding against cycles.
fn append_existing_child(doc: Document, parent_id: Int, child_id: Int) : Document
  return doc if parent_id < 0 or parent_id >= doc.nodes.size
  return doc if child_id <= 0 or child_id >= doc.nodes.size or child_id == doc.root
  return doc if child_id == parent_id or is_ancestor_of?(doc, child_id, parent_id)
  pn = case doc.nodes.get(parent_id)
    Some(p): p
    None: return doc
  end
  case pn.kind
    NodeText(text: _) | NodeComment(text: _): return doc
    NodeDocument | NodeElement(tag: _, attrs: _): Unit
  end
  var d = remove_node(doc, child_id)
  if d.nodes.get(parent_id) is Some(p2)
    var pupd = p2
    pupd.children = p2.children.append(child_id)
    d.nodes = d.nodes.set(parent_id, pupd) or stop "dom append_existing"
  end
  if d.nodes.get(child_id) is Some(c2)
    var cupd = c2
    cupd.parent = Some(parent_id)
    d.nodes = d.nodes.set(child_id, cupd) or stop "dom append parent"
  end
  d
end

## Inserts `child_id` before `ref_id` under `parent_id` (or appends if `ref_id` is absent).
fn insert_before_child(doc: Document, parent_id: Int, child_id: Int, ref_id: Int) : Document
  return append_existing_child(doc, parent_id, child_id) if ref_id < 0
  return doc if parent_id < 0 or parent_id >= doc.nodes.size
  return doc if child_id <= 0 or child_id >= doc.nodes.size or child_id == doc.root
  return doc if child_id == parent_id or is_ancestor_of?(doc, child_id, parent_id)
  pn = case doc.nodes.get(parent_id)
    Some(p): p
    None: return doc
  end
  case pn.kind
    NodeText(text: _) | NodeComment(text: _): return doc
    NodeDocument | NodeElement(tag: _, attrs: _): Unit
  end
  var d = remove_node(doc, child_id)
  if d.nodes.get(parent_id) is Some(p2)
    var next_kids = []
    var inserted? = false
    for k in p2.children
      if not inserted? and k == ref_id
        next_kids = next_kids.append(child_id)
        inserted? = true
      end
      next_kids = next_kids.append(k)
    end
    if not inserted?
      next_kids = next_kids.append(child_id)
    end
    var pupd = p2
    pupd.children = next_kids
    d.nodes = d.nodes.set(parent_id, pupd) or stop "dom insert_before"
  end
  if d.nodes.get(child_id) is Some(c2)
    var cupd = c2
    cupd.parent = Some(parent_id)
    d.nodes = d.nodes.set(child_id, cupd) or stop "dom insert parent"
  end
  d
end

fn graft_subtree(target_doc: Document, target_parent: Int, src_doc: Document, src_id: Int) : Document
  case src_doc.nodes.get(src_id)
    None: target_doc
    Some(sn):
      case sn.kind
        NodeText(text: t): add_text(target_doc, target_parent, t).0
        NodeComment(text: t): add_comment(target_doc, target_parent, t).0
        NodeElement(tag: tag, attrs: attrs):
          (d1, new_eid) = add_element_lower(target_doc, target_parent, tag, attrs)
          var d = d1
          for cid in sn.children
            d = graft_subtree(d, new_eid, src_doc, cid)
          end
          d
        NodeDocument:
          var d = target_doc
          for cid in sn.children
            d = graft_subtree(d, target_parent, src_doc, cid)
          end
          d
      end
  end
end

## Recursively copies `src_parent`'s descendant nodes from `src_doc` into `target_doc` under `target_parent`.
fn graft_children(target_doc: Document, target_parent: Int, src_doc: Document, src_parent: Int) : Document
  case src_doc.nodes.get(src_parent)
    None: target_doc
    Some(pn):
      var d = target_doc
      for cid in pn.children
        d = graft_subtree(d, target_parent, src_doc, cid)
      end
      d
  end
end

## Looks up a node by `id`.
fn node(doc: Document, id: Int) : Option(Node)
  doc.nodes.get(id)
end

## Returns the lowercase HTML tag name when `id` is an element.
fn tag_of(doc: Document, id: Int) : Option(Text)
  case doc.nodes.get(id)
    Some(n):
      case n.kind
        NodeElement(tag: t, attrs: _): Some(t)
        NodeDocument: None
        NodeText(text: _): None
        NodeComment(text: _): None
      end
    None: None
  end
end

## Returns all attributes of `id` (empty if not an element).
fn attrs_of(doc: Document, id: Int) : List((Text, Text))
  case doc.nodes.get(id)
    Some(n):
      case n.kind
        NodeElement(tag: _, attrs: attrs): attrs
        NodeDocument: []
        NodeText(text: _): []
        NodeComment(text: _): []
      end
    None: []
  end
end

## Looks up attribute `name` case-insensitively on node `id`.
fn attr(doc: Document, id: Int, name: Text) : Option(Text)
  low = name.ascii_lowercase
  n = try doc.nodes.get(id)
  case n.kind
    NodeElement(tag: _, attrs: attrs):
      for (k, v) in attrs
        return Some(v) if k == low
      end
      None
    NodeDocument | NodeText(text: _) | NodeComment(text: _): None
  end
end

## Returns `true` when attribute `name` is present on node `id`.
fn has_attr?(doc: Document, id: Int, name: Text) : Bool
  attr(doc, id, name) is Some(_)
end

## Returns the trimmed `id` attribute of node `id`, if present and non-empty.
fn id_attr(doc: Document, id: Int) : Option(Text)
  v = (try attr(doc, id, "id")).trim
  if v.empty?: None else: Some(v)
end

## Returns the whitespace-separated CSS class tokens of node `id`.
fn classes(doc: Document, id: Int) : List(Text)
  case attr(doc, id, "class")
    Some(raw): raw.words
    None: []
  end
end

## Returns `true` when node `id` carries CSS class `cls`.
fn has_class?(doc: Document, id: Int, cls: Text) : Bool
  classes(doc, id).contains?(cls)
end

## Adds CSS class `cls` to element node `id` if absent.
fn add_class(doc: Document, id: Int, cls: Text) : Document
  c = cls.trim
  return doc if c.empty?
  cur = classes(doc, id)
  return doc if cur.contains?(c)
  set_attr(doc, id, "class", cur.append(c).join(" "))
end

## Removes CSS class `cls` from element node `id`.
fn remove_class(doc: Document, id: Int, cls: Text) : Document
  c = cls.trim
  return doc if c.empty?
  cur = classes(doc, id)
  return doc if not cur.contains?(c)
  next = cur.filter(fn(x) x != c end)
  if next.empty?
    remove_attr(doc, id, "class")
  else
    set_attr(doc, id, "class", next.join(" "))
  end
end

## Toggles CSS class `cls` on element node `id`, returning `(updated_doc, now_present?)`.
fn toggle_class(doc: Document, id: Int, cls: Text) : (Document, Bool)
  c = cls.trim
  return (doc, false) if c.empty?
  if has_class?(doc, id, c)
    (remove_class(doc, id, c), false)
  else
    (add_class(doc, id, c), true)
  end
end

fn split_style_decls(raw: Text) : List(Text)
  return raw.split(";") if not raw.contains?("(") and
    not raw.contains?("\"") and
    not raw.contains?("'")
  bs = raw.bytes
  n = bs.size
  var out = []
  var start = 0
  var i = 0
  var pdepth = 0
  var quote = 0
  while i < n
    b = (bs.get(i) or 0).to_int
    if quote != 0
      if b == 92 and i + 1 < n
        i += 2
        continue
      end
      if b == quote
        quote = 0
      end
      i += 1
    else if b == 34 or b == 39
      quote = b
      i += 1
    else if b == 40
      pdepth += 1
      i += 1
    else if b == 41 and pdepth > 0
      pdepth -= 1
      i += 1
    else if b == 59 and pdepth == 0
      out = out.append(bs.slice(start, i).decode_utf8 or "")
      start = i + 1
      i += 1
    else
      i += 1
    end
  end
  if start <= n
    out = out.append(bs.slice(start, n).decode_utf8 or "")
  end
  out
end

fn parse_inline_style_pairs(raw: Text) : List((Text, Text))
  var out = []
  for seg in split_style_decls(raw)
    t = seg.trim
    continue if t.empty? or not t.contains?(":")
    parts = t.split(":")
    prop = (parts.first or "").trim.ascii_lowercase
    val = parts.drop(1).join(":").trim
    if not prop.empty?
      out = out.append((prop, val))
    end
  end
  out
end

## Reads inline CSS property `prop` (case-insensitive) from node `id`'s `style` attribute.
fn get_inline_style(doc: Document, id: Int, prop: Text) : Text
  low = prop.trim.ascii_lowercase
  raw = attr(doc, id, "style") or ""
  return "" if raw.empty? or low.empty?
  var found = ""
  for (k, v) in parse_inline_style_pairs(raw)
    if k == low
      found = v
    end
  end
  found
end

## Updates or removes inline CSS property `prop` on node `id`'s `style` attribute.
fn set_inline_style(doc: Document, id: Int, prop: Text, value: Text) : Document
  low = prop.trim.ascii_lowercase
  return doc if low.empty?
  v = value.trim
  pairs = parse_inline_style_pairs(attr(doc, id, "style") or "")
  var next = []
  var replaced? = false
  for (k, old_v) in pairs
    if k == low
      if not v.empty? and not replaced?
        next = next.append((low, v))
        replaced? = true
      end
    else
      next = next.append((k, old_v))
    end
  end
  if not v.empty? and not replaced?
    next = next.append((low, v))
  end
  if next.empty?
    remove_attr(doc, id, "style")
  else
    serialized = next.map(fn(kv) "#{kv.0}: #{kv.1}" end).join("; ")
    set_attr(doc, id, "style", serialized)
  end
end

fn collect_raw_text(doc: Document, id: Int, acc: List(Text)) : List(Text)
  case doc.nodes.get(id)
    None: acc
    Some(n):
      case n.kind
        NodeText(text: t): acc.append(t)
        NodeComment(text: _): acc
        NodeDocument | NodeElement(tag: _, attrs: _):
          var out = acc
          for cid in n.children
            out = collect_raw_text(doc, cid, out)
          end
          out
      end
  end
end

## Returns exact concatenated descendant text (suitable for `<style>` and `<title>`).
fn raw_text(doc: Document, id: Int) : Text
  collect_raw_text(doc, id, []).join("")
end

fn skip_inner_text_tag?(tag: Text) : Bool
  tag == "script" or tag == "style" or tag == "noscript" or tag == "template"
end

fn collapse_ws(s: Text) : Text
  s.words.join(" ")
end

fn collect_inner_text(doc: Document, id: Int, acc: List(Text)) : List(Text)
  case doc.nodes.get(id)
    None: acc
    Some(n):
      case n.kind
        NodeText(text: t):
          collapsed = collapse_ws(t)
          if collapsed.empty?: acc else: acc.append(collapsed)
        NodeComment(text: _): acc
        NodeDocument:
          var out = acc
          for cid in n.children
            out = collect_inner_text(doc, cid, out)
          end
          out
        NodeElement(tag: tag, attrs: _):
          return acc if skip_inner_text_tag?(tag)
          var out = acc
          for cid in n.children
            out = collect_inner_text(doc, cid, out)
          end
          out
      end
  end
end

## Returns whitespace-normalized readable text inside node `id`, skipping script/style tags.
fn inner_text(doc: Document, id: Int) : Text
  collect_inner_text(doc, id, []).join(" ")
end

## Returns all element IDs in document order matching lowercase `tag`.
fn find_by_tag(doc: Document, tag: Text) : List(Int)
  target = tag.ascii_lowercase
  var out = []
  for n in doc.nodes
    case n.kind
      NodeElement(tag: t, attrs: _) if t == target: out = out.append(n.id)
      NodeElement(tag: _, attrs: _): Unit
      NodeDocument: Unit
      NodeText(text: _): Unit
      NodeComment(text: _): Unit
    end
  end
  out
end

## Extracts the CSS text of all `<style>` elements in document order.
fn style_texts(doc: Document) : List(Text)
  var out = []
  for sid in find_by_tag(doc, "style")
    txt = raw_text(doc, sid)
    if not txt.trim.empty?
      out = out.append(txt)
    end
  end
  out
end

## One `<script>` entry extracted in document order (either inline JS or external `src`).
struct ScriptEntry
  inline_code: Option(Text)
  src: Option(Text)
end

fn js_script_element?(doc: Document, sid: Int) : Bool
  return false if has_attr?(doc, sid, "nomodule")
  raw_t = (attr(doc, sid, "type") or "").trim.ascii_lowercase
  base_t = (raw_t.split(";").first or raw_t).trim
  base_t.empty? or
    base_t == "text/javascript" or
    base_t == "application/javascript" or
    base_t == "text/ecmascript" or
    base_t == "application/ecmascript"
end

## Extracts `(node_id, code)` pairs for inline JavaScript `<script>` elements (skipping external `src`, `nomodule`, and non-JS types).
fn script_texts(doc: Document) : List((Int, Text))
  var out = []
  for sid in find_by_tag(doc, "script")
    continue if has_attr?(doc, sid, "src")
    continue if not js_script_element?(doc, sid)
    txt = raw_text(doc, sid)
    if not txt.trim.empty?
      out = out.append((sid, txt))
    end
  end
  out
end

## Extracts executable JavaScript `<script>` entries (`inline_code` or `src`) in document order.
fn script_entries(doc: Document) : List(ScriptEntry)
  var out = []
  for sid in find_by_tag(doc, "script")
    continue if not js_script_element?(doc, sid)
    case attr(doc, sid, "src")
      Some(raw_src):
        trimmed_src = raw_src.trim
        if not trimmed_src.empty?
          out = out.append(ScriptEntry(inline_code: None, src: Some(trimmed_src)))
        end
      None:
        txt = raw_text(doc, sid)
        if not txt.trim.empty?
          out = out.append(ScriptEntry(inline_code: Some(txt), src: None))
        end
    end
  end
  out
end

## Extracts `href` URLs of all `<link rel="stylesheet" href="...">` elements.
fn stylesheet_media_applies?(doc: Document, lid: Int) : Bool
  case attr(doc, lid, "media")
    None: true
    Some(raw):
      low = raw.trim.ascii_lowercase
      return true if low.empty?
      return false if low == "print"
      return false if low.contains?("prefers-color-scheme: dark") and not low.contains?("light")
      true
  end
end

fn stylesheet_hrefs(doc: Document) : List(Text)
  var out = []
  for lid in find_by_tag(doc, "link")
    rel = (attr(doc, lid, "rel") or "").ascii_lowercase
    if rel.words.contains?("stylesheet") and stylesheet_media_applies?(doc, lid)
      if attr(doc, lid, "href") is Some(href)
        trimmed = href.trim
        if not trimmed.empty?
          out = out.append(trimmed)
        end
      end
    end
  end
  out
end

fn supported_image_url?(raw: Text) : Bool
  t = raw.trim.ascii_lowercase
  return false if t.empty?
  if t.starts_with?("data:")
    return t.starts_with?("data:image/png") or
      t.starts_with?("data:image/jpeg") or
      t.starts_with?("data:image/jpg") or
      t.starts_with?("data:image/gif") or
      t.starts_with?("data:image/webp") or
      t.starts_with?("data:image/svg+xml")
  end
  no_hash = (t.split("#").first or t)
  path_only = (no_hash.split("?").first or no_hash)
  not (
    path_only.ends_with?(".avif") or path_only.ends_with?(".ico") or path_only.ends_with?(".bmp")
  )
end

fn supported_mime?(mime: Text) : Bool
  low = (mime.split(";").first or mime).trim.ascii_lowercase
  low.empty? or
    low == "image/png" or
    low == "image/jpeg" or
    low == "image/jpg" or
    low == "image/gif" or
    low == "image/webp" or
    low == "image/svg+xml"
end

fn srcset_ws_byte?(b: Int) : Bool
  b == 32 or b == 9 or b == 10 or b == 13 or b == 12
end

fn parse_srcset_items(srcset: Text) : List((Text, Text))
  bs = srcset.bytes
  n = bs.size
  var out = []
  var i = 0
  while i < n
    while i < n
      b = (bs.get(i) or 0).to_int
      break if not (srcset_ws_byte?(b) or b == 44)
      i += 1
    end
    break if i >= n
    u_start = i
    var is_data = false
    if i + 5 <= n
      head = (bs.slice(i, i + 5).decode_utf8 or "").ascii_lowercase
      if head == "data:"
        is_data = true
      end
    end
    while i < n
      b = (bs.get(i) or 0).to_int
      break if srcset_ws_byte?(b)
      break if not is_data and b == 44
      i += 1
    end
    url = (bs.slice(u_start, i).decode_utf8 or "").trim
    while i < n and srcset_ws_byte?((bs.get(i) or 0).to_int)
      i += 1
    end
    d_start = i
    while i < n and (bs.get(i) or 0).to_int != 44
      i += 1
    end
    desc = (bs.slice(d_start, i).decode_utf8 or "").trim
    if i < n and (bs.get(i) or 0).to_int == 44
      i += 1
    end
    if not url.empty?
      out = out.append((url, desc))
    end
  end
  out
end

## Selects the best supported image URL candidate from an HTML `srcset` attribute for `target_w`.
fn pick_srcset_candidate(srcset: Text, target_w: Int) : Option(Text)
  items = parse_srcset_items(srcset)
  return None if items.empty?
  var best_url = None
  var best_score = 1000000000
  for (url, desc) in items
    continue if not supported_image_url?(url)
    dl = desc.ascii_lowercase
    score = if dl.empty?
      10
    else if dl.ends_with?("w")
      num_s = (dl.bytes.slice(0, dl.bytes.size - 1).decode_utf8 or "").trim
      case num_s.to_int
        Some(w) if w > 0: if w >= target_w: w - target_w else: 1000000 + (target_w - w)
        Some(_) | None: 5000000
      end
    else if dl.ends_with?("x")
      num_s = (dl.bytes.slice(0, dl.bytes.size - 1).decode_utf8 or "").trim
      case num_s.to_float
        Some(d):
          dist = if d >= 1.0: ((d - 1.0) * 100.0).round else: ((1.0 - d) * 100.0).round
          di = case dist.to_decimal
            Some(dec): dec.to_int or 100
            None: 100
          end
          if d <= 1.5: di else: 100000 + di
        None: 5000000
      end
    else
      5000000
    end
    if score < best_score
      best_score = score
      best_url = Some(url)
    end
  end
  best_url
end

fn picture_source_src(doc: Document, pic_id: Int) : Option(Text)
  pn = try doc.nodes.get(pic_id)
  for cid in pn.children
    continue if tag_of(doc, cid) != Some("source")
    mime = attr(doc, cid, "type") or ""
    continue if not supported_mime?(mime)
    media = (attr(doc, cid, "media") or "").trim.ascii_lowercase
    continue if not media.empty? and (
      media == "print" or (
        media.contains?("prefers-color-scheme: dark") and not media.contains?("light")
      )
    )
    ss = attr(doc, cid, "srcset") or (attr(doc, cid, "src") or "")
    if pick_srcset_candidate(ss, 320) is Some(chosen)
      return Some(chosen)
    end
  end
  None
end

## Resolves the effective image source URL for an `<img>` element, handling `<picture><source>` and `srcset`.
fn resolve_img_src(doc: Document, img_id: Int) : Text
  if doc.nodes.get(img_id) is Some(img_node)
    if img_node.parent is Some(pid) and tag_of(doc, pid) == Some("picture")
      if picture_source_src(doc, pid) is Some(p_src)
        return p_src
      end
    end
  end
  raw_src = (attr(doc, img_id, "src") or "").trim
  if not raw_src.empty? and supported_image_url?(raw_src)
    return raw_src
  end
  if attr(doc, img_id, "srcset") is Some(ss)
    if pick_srcset_candidate(ss, 320) is Some(chosen)
      return chosen
    end
  end
  raw_src
end

## Extracts unique non-empty resolved image URLs (`src`, `srcset`, `<picture>`) of all `<img>` elements.
fn image_srcs(doc: Document) : List(Text)
  var seen = Set.empty
  var out = []
  for iid in find_by_tag(doc, "img")
    trimmed = resolve_img_src(doc, iid).trim
    if not trimmed.empty? and not seen.has?(trimmed)
      seen = seen.add(trimmed)
      out = out.append(trimmed)
    end
  end
  out
end

fn collect_select_options_rec(doc: Document, parent_id: Int, acc: List((Text, Text, Bool))) : List(
  (Text, Text, Bool)
)
  pn = case doc.nodes.get(parent_id)
    Some(n): n
    None: return acc
  end
  var out = acc
  for cid in pn.children
    t = tag_of(doc, cid) or ""
    if t == "option"
      lbl = inner_text(doc, cid)
      v = attr(doc, cid, "value") or lbl
      sel? = has_attr?(doc, cid, "selected")
      out = out.append((v, lbl, sel?))
    else if t == "optgroup"
      out = collect_select_options_rec(doc, cid, out)
    end
  end
  out
end

## Extracts `(value, label, selected?)` tuples for every `<option>` inside `<select>` node `select_id`.
fn select_options(doc: Document, select_id: Int) : List((Text, Text, Bool))
  collect_select_options_rec(doc, select_id, [])
end

## Returns the node id of the first direct `<summary>` child of a `<details>` element, if any.
fn details_summary_id(doc: Document, details_id: Int) : Option(Int)
  dn = try doc.nodes.get(details_id)
  for cid in dn.children
    if tag_of(doc, cid) == Some("summary")
      return Some(cid)
    end
  end
  None
end

## Returns node ids of all `<details>` elements initially open via the `open` attribute.
fn initial_open_details(doc: Document) : List(Int)
  var out = []
  for did in find_by_tag(doc, "details")
    if has_attr?(doc, did, "open")
      out = out.append(did)
    end
  end
  out
end

## Extracts all `<a href="...">` links as `(node_id, visible_label, href)` tuples.
fn links(doc: Document) : List((Int, Text, Text))
  var out = []
  for aid in find_by_tag(doc, "a")
    if attr(doc, aid, "href") is Some(href)
      trimmed = href.trim
      continue if trimmed.empty?
      raw_label = inner_text(doc, aid)
      label = if raw_label.empty?: trimmed else: raw_label
      out = out.append((aid, label, trimmed))
    end
  end
  out
end

fn collect_form_controls(doc: Document, id: Int, acc: List(FormControl)) : List(FormControl)
  case doc.nodes.get(id)
    None: acc
    Some(n):
      case n.kind
        NodeDocument | NodeText(text: _) | NodeComment(text: _): acc
        NodeElement(tag: tag, attrs: _):
          var out = acc
          if tag == "input"
            itype = (attr(doc, id, "type") or "text").ascii_lowercase
            cname = attr(doc, id, "name") or ""
            cval = attr(doc, id, "value") or (
              if itype == "checkbox" or itype == "radio": "on" else: ""
            )
            ph = attr(doc, id, "placeholder") or ""
            out = out.append(
              FormControl(
                node_id: id,
                tag: tag,
                input_type: itype,
                name: cname,
                value: cval,
                placeholder: ph,
                checked?: has_attr?(doc, id, "checked"),
                disabled?: has_attr?(doc, id, "disabled")
              )
            )
          else if tag == "textarea"
            cname = attr(doc, id, "name") or ""
            cval = raw_text(doc, id)
            ph = attr(doc, id, "placeholder") or ""
            out = out.append(
              FormControl(
                node_id: id,
                tag: tag,
                input_type: "textarea",
                name: cname,
                value: cval,
                placeholder: ph,
                checked?: false,
                disabled?: has_attr?(doc, id, "disabled")
              )
            )
          else if tag == "button"
            btype = (attr(doc, id, "type") or "submit").ascii_lowercase
            cname = attr(doc, id, "name") or ""
            cval = attr(doc, id, "value") or ""
            label = inner_text(doc, id)
            out = out.append(
              FormControl(
                node_id: id,
                tag: tag,
                input_type: btype,
                name: cname,
                value: cval,
                placeholder: label,
                checked?: false,
                disabled?: has_attr?(doc, id, "disabled")
              )
            )
          else if tag == "select"
            cname = attr(doc, id, "name") or ""
            opts = select_options(doc, id)
            var chosen = ""
            var first_opt = ""
            for (ov, _, sel?) in opts
              if first_opt.empty?
                first_opt = ov
              end
              if sel?
                chosen = ov
              end
            end
            final_val = if chosen.empty?: first_opt else: chosen
            out = out.append(
              FormControl(
                node_id: id,
                tag: tag,
                input_type: "select",
                name: cname,
                value: final_val,
                placeholder: "",
                checked?: false,
                disabled?: has_attr?(doc, id, "disabled")
              )
            )
          end
          for cid in n.children
            out = collect_form_controls(doc, cid, out)
          end
          out
      end
  end
end

## Extracts every `<form>` with its action, uppercase HTTP method, and descendant controls.
fn forms(doc: Document) : List(FormSpec)
  var out = []
  for fid in find_by_tag(doc, "form")
    action = (attr(doc, fid, "action") or "").trim
    method = (attr(doc, fid, "method") or "GET").trim.ascii_uppercase
    var controls = []
    if doc.nodes.get(fid) is Some(fnode)
      for cid in fnode.children
        controls = collect_form_controls(doc, cid, controls)
      end
    end
    out = out.append(FormSpec(form_id: fid, action: action, method: method, controls: controls))
  end
  out
end

## Finds the `<label>` text associated with element `target_id` via `for="..."` or enclosing `<label>`.
fn find_label_for(doc: Document, target_id: Int) : Option(Text)
  if id_attr(doc, target_id) is Some(eid)
    for lid in find_by_tag(doc, "label")
      if attr(doc, lid, "for") == Some(eid)
        txt = inner_text(doc, lid)
        return Some(txt) if not txt.empty?
      end
    end
  end
  var cur = case doc.nodes.get(target_id)
    Some(n): n.parent
    None: None
  end
  while cur is Some(pid)
    if tag_of(doc, pid) == Some("label")
      txt = inner_text(doc, pid)
      return Some(txt) if not txt.empty?
    end
    cur = case doc.nodes.get(pid)
      Some(pnode): pnode.parent
      None: None
    end
  end
  None
end

## Extracts the decoded JSON payload from `#app[data-page]` or any element carrying `data-page`.
fn extract_inertia_data_page(doc: Document) : Option(Text)
  for n in doc.nodes
    if id_attr(doc, n.id) == Some("app")
      if attr(doc, n.id, "data-page") is Some(dp)
        return Some(dp)
      end
    end
  end
  for n in doc.nodes
    if attr(doc, n.id, "data-page") is Some(dp)
      return Some(dp)
    end
  end
  None
end

fn render_outline_node(doc: Document, id: Int, depth: Int, remaining: Int, lines: List(Text)) : (
  Int,
  List(Text)
)
  return (0, lines) if remaining <= 0
  case doc.nodes.get(id)
    None: (remaining, lines)
    Some(n):
      indent = "  ".repeat(depth)
      var rem = remaining - 1
      var out = lines
      case n.kind
        NodeDocument: out = out.append("#document (title=#{doc.title})")
        NodeElement(tag: tag, attrs: attrs):
          attr_str = attrs.take(4).map(fn(a) "#{a.0}=\"#{a.1}\"" end).join(" ")
          header = if attr_str.empty?: "<#{tag}>" else: "<#{tag} #{attr_str}>"
          out = out.append("#{indent}#{header}")
        NodeText(text: t):
          trimmed = collapse_ws(t)
          if trimmed.empty?
            return (remaining, lines)
          end
          preview = if trimmed.byte_count > 60
            "#{trimmed.bytes.slice(0, 60).decode_utf8 or trimmed}..."
          else
            trimmed
          end
          out = out.append("#{indent}\"#{preview}\"")
        NodeComment(text: _): return (remaining, lines)
      end
      for cid in n.children
        break if rem <= 0
        (next_rem, next_out) = render_outline_node(doc, cid, depth + 1, rem, out)
        rem = next_rem
        out = next_out
      end
      (rem, out)
  end
end

fn void_tag_html?(tag: Text) : Bool
  tag == "area" or
    tag == "base" or
    tag == "br" or
    tag == "col" or
    tag == "embed" or
    tag == "hr" or
    tag == "img" or
    tag == "input" or
    tag == "link" or
    tag == "meta" or
    tag == "param" or
    tag == "source" or
    tag == "track" or
    tag == "wbr"
end

fn escape_html_text(s: Text) : Text
  if not s.contains?("&") and not s.contains?("<") and not s.contains?(">")
    return s
  end
  s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
end

fn escape_html_attr(s: Text) : Text
  if not s.contains?("&") and not s.contains?("\"")
    return s
  end
  s.replace("&", "&amp;").replace("\"", "&quot;")
end

fn serialize_node_html(doc: Document, id: Int, raw_parent?: Bool, parts: List(Text)) : List(Text)
  case doc.nodes.get(id)
    None: parts
    Some(n):
      case n.kind
        NodeDocument:
          var out = parts
          for cid in n.children
            out = serialize_node_html(doc, cid, false, out)
          end
          out
        NodeText(text: t): if raw_parent?: parts.append(t) else: parts.append(escape_html_text(t))
        NodeComment(text: t): parts.append("<!--#{t}-->")
        NodeElement(tag: tag, attrs: attrs):
          attr_str = attrs.map(fn(kv)
            if kv.1.empty? and (
              kv.0 == "checked" or kv.0 == "disabled" or kv.0 == "selected" or kv.0 == "open"
            )
              kv.0
            else
              "#{kv.0}=\"#{escape_html_attr(kv.1)}\""
            end
          end).join(" ")
          open_tag = if attr_str.empty?: "<#{tag}>" else: "<#{tag} #{attr_str}>"
          var out = parts.append(open_tag)
          return out if void_tag_html?(tag)
          raw_kid? = tag == "script" or tag == "style"
          for cid in n.children
            out = serialize_node_html(doc, cid, raw_kid?, out)
          end
          out.append("</#{tag}>")
      end
  end
end

## Serializes the child nodes of `id` into an HTML string.
fn inner_html(doc: Document, id: Int) : Text
  case doc.nodes.get(id)
    None: ""
    Some(n):
      raw_kid? = case n.kind
        NodeElement(tag: t, attrs: _): t == "script" or t == "style"
        NodeDocument | NodeText(text: _) | NodeComment(text: _): false
      end
      var parts = []
      for cid in n.children
        parts = serialize_node_html(doc, cid, raw_kid?, parts)
      end
      parts.join("")
  end
end

## Serializes the full `Document` into valid HTML (`<!doctype html>...`).
fn to_html(doc: Document) : Text
  "<!doctype html>#{inner_html(doc, doc.root)}"
end

## Formats an indented DOM tree outline up to `max_nodes` lines.
fn to_outline(doc: Document, max_nodes: Int) : Text
  (_, lines) = render_outline_node(doc, doc.root, 0, max_nodes, [])
  lines.join("\n")
end

test "DOM arena builds tree, queries attributes, links, forms, and Inertia data-page"
  d0 = empty()
  (d1, html_id) = add_element(d0, d0.root, "html", [])
  (d2, body_id) = add_element(d1, html_id, "body", [])
  (d3, app_id) = add_element(
    d2,
    body_id,
    "div",
    [("id", "app"), ("class", "main shell"), ("data-page", "{\"component\":\"Home\"}")]
  )
  (d4, form_id) = add_element(d3, app_id, "form", [("action", "/login"), ("method", "post")])
  (d5, lbl_id) = add_element(d4, form_id, "label", [("for", "email-input")])
  (d6, _) = add_text(d5, lbl_id, "Email")
  (d7, inp_id) = add_element(
    d6,
    form_id,
    "input",
    [("id", "email-input"), ("name", "email"), ("type", "email")]
  )
  (d8, link_id) = add_element(d7, body_id, "a", [("href", "/about")])
  (d9, _) = add_text(d8, link_id, "About us")

  assert has_class?(d9, app_id, "shell")
  assert extract_inertia_data_page(d9) == Some("{\"component\":\"Home\"}")
  assert find_label_for(d9, inp_id) == Some("Email")
  assert links(d9) == [(link_id, "About us", "/about")]
  fs = forms(d9)
  assert fs.size == 1
  f = fs.first or stop "form"
  assert f.action == "/login"
  assert f.method == "POST"
  assert f.controls.size == 1
end

test "DOM resolves <picture>/<source>, srcset, <select> options, and <details>/<summary>"
  d0 = empty()
  (d1, html_id) = add_element(d0, d0.root, "html", [])
  (d2, body_id) = add_element(d1, html_id, "body", [])
  (d3, pic_id) = add_element(d2, body_id, "picture", [])
  (d4, _) = add_element(
    d3,
    pic_id,
    "source",
    [("srcset", "/hero.avif 1x, /hero@2x.avif 2x"), ("type", "image/avif")]
  )
  (d5, _) = add_element(
    d4,
    pic_id,
    "source",
    [
      ("srcset", "/hero-160.jpg 160w, /hero-400.jpg 400w, /hero-900.jpg 900w"),
      ("type", "image/jpeg")
    ]
  )
  (d6, img_pic) = add_element(d5, pic_id, "img", [("src", "/fallback.png"), ("alt", "Hero")])
  (d7, img_ss) = add_element(
    d6,
    body_id,
    "img",
    [("src", "/skip.avif"), ("srcset", "/small.png 1x, /big.png 2x")]
  )
  (d8, sel_id) = add_element(d7, body_id, "select", [("name", "role")])
  (d9, opt1) = add_element(d8, sel_id, "option", [("value", "user")])
  (d10, _) = add_text(d9, opt1, "User")
  (d11, opt2) = add_element(d10, sel_id, "option", [("value", "admin"), ("selected", "")])
  (d12, _) = add_text(d11, opt2, "Admin")
  (d13, det_closed) = add_element(d12, body_id, "details", [])
  (d14, sum_closed) = add_element(d13, det_closed, "summary", [])
  (d15, _) = add_text(d14, sum_closed, "More")
  (d16, det_open) = add_element(d15, body_id, "details", [("open", "")])
  (d17, sum_open) = add_element(d16, det_open, "summary", [])
  (d18, _) = add_text(d17, sum_open, "Open")

  assert resolve_img_src(d18, img_pic) == "/hero-400.jpg"
  assert resolve_img_src(d18, img_ss) == "/small.png"
  assert image_srcs(d18) == ["/hero-400.jpg", "/small.png"]
  assert select_options(d18, sel_id) == [("user", "User", false), ("admin", "Admin", true)]
  assert details_summary_id(d18, det_closed) == Some(sum_closed)
  assert details_summary_id(d18, det_open) == Some(sum_open)
  assert initial_open_details(d18) == [det_open]
end

test "DOM supports attribute, text, child, classList, style, script_texts, graft_children, and to_html mutations"
  d0 = empty()
  (d1, html_id) = add_element(d0, d0.root, "html", [])
  (d2, head_id) = add_element(d1, html_id, "head", [])
  (d3, title_id) = add_element(d2, head_id, "title", [])
  (d4, body_id) = add_element(d3, html_id, "body", [])
  (d5, box_id) = add_element(d4, body_id, "div", [("id", "box"), ("class", "alpha")])
  (d6, s1_id) = add_element(d5, body_id, "script", [])
  (d7, _) = add_text(d6, s1_id, "console.log('hi')")
  (d8, s2_id) = add_element(d7, body_id, "script", [("src", "/app.js")])
  (d9, _) = add_text(d8, s2_id, "ignored_src()")
  (d10, s3_id) = add_element(d9, body_id, "script", [("type", "application/ld+json")])
  (d11, _) = add_text(d10, s3_id, "{}")

  d12 = set_text(d11, title_id, "Mutated Title")
  assert d12.title == "Mutated Title"
  d13 = set_attr(d12, box_id, "data-state", "ready")
  assert attr(d13, box_id, "data-state") == Some("ready")
  d14 = add_class(d13, box_id, "beta")
  assert has_class?(d14, box_id, "alpha") and has_class?(d14, box_id, "beta")
  (d15, tog1) = toggle_class(d14, box_id, "alpha")
  assert not tog1 and not has_class?(d15, box_id, "alpha")
  d16 = remove_class(d15, box_id, "beta")
  assert attr(d16, box_id, "class") is None

  d17 = set_inline_style(d16, box_id, "color", "#0284c7")
  d18 = set_inline_style(d17, box_id, "display", "none")
  assert get_inline_style(d18, box_id, "color") == "#0284c7"
  assert get_inline_style(d18, box_id, "display") == "none"
  d19 = set_inline_style(d18, box_id, "color", "")
  assert get_inline_style(d19, box_id, "color") == ""
  assert get_inline_style(d19, box_id, "display") == "none"

  (d20, det_p) = add_detached_element(d19, "p", [])
  (d21, det_t) = add_detached_text(d20, "Hello <b>World</b>")
  d22 = append_existing_child(d21, det_p, det_t)
  d23 = append_existing_child(d22, box_id, det_p)
  assert inner_text(d23, box_id) == "Hello <b>World</b>"
  (d24, det_s) = add_detached_element(d23, "span", [])
  d25 = set_text(d24, det_s, "First")
  d26 = insert_before_child(d25, box_id, det_s, det_p)
  assert (node(d26, box_id) or stop "box").children == [det_s, det_p]

  src_doc = empty()
  (sd1, sroot) = add_element(src_doc, src_doc.root, "div", [])
  (sd2, sem) = add_element(sd1, sroot, "em", [])
  (sd3, _) = add_text(sd2, sem, "Grafted")
  d27 = graft_children(d26, box_id, sd3, sroot)
  assert inner_text(d27, box_id).contains?("Grafted")
  d28 = remove_node(d27, det_s)
  assert not inner_text(d28, box_id).contains?("First")

  assert script_texts(d28) == [(s1_id, "console.log('hi')")]
  assert script_entries(d28) == [
    ScriptEntry(inline_code: Some("console.log('hi')"), src: None),
    ScriptEntry(inline_code: None, src: Some("/app.js"))
  ]
  assert supported_image_url?("/anim.gif")
  assert supported_image_url?("/hero.webp")
  assert supported_image_url?("data:image/gif;base64,R0lGOD==")
  assert supported_image_url?("data:image/webp;base64,UklGRg==")
  assert not supported_image_url?("/photo.avif")
  html_out = to_html(d28)
  assert html_out.starts_with?("<!doctype html><html>")
  assert html_out.contains?("&lt;b&gt;")
  assert html_out.contains?("<em>Grafted</em>")
  assert html_out.contains?("<script>console.log('hi')</script>")
end
