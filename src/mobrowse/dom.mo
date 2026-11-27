## Arena-based immutable DOM tree representation and query/form/link extraction helpers.
module Mobrowse.Dom
expose NodeKind(..),
Node(..),
Document(..),
FormControl(..),
FormSpec(..),
empty,
add_element,
add_element_lower,
add_text,
add_comment,
set_title,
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
      t.starts_with?("data:image/svg+xml")
  end
  no_hash = (t.split("#").first or t)
  path_only = (no_hash.split("?").first or no_hash)
  not (
    path_only.ends_with?(".webp") or
      path_only.ends_with?(".avif") or
      path_only.ends_with?(".gif") or
      path_only.ends_with?(".ico") or
      path_only.ends_with?(".bmp")
  )
end

fn supported_mime?(mime: Text) : Bool
  low = (mime.split(";").first or mime).trim.ascii_lowercase
  low.empty? or
    low == "image/png" or
    low == "image/jpeg" or
    low == "image/jpg" or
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
    [("srcset", "/hero.webp 1x, /hero@2x.webp 2x"), ("type", "image/webp")]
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
    [("src", "/skip.webp"), ("srcset", "/small.png 1x, /big.png 2x")]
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
