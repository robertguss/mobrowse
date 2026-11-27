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
image_srcs,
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

## Extracts unique non-empty `src` URLs of all `<img>` elements in document order.
fn image_srcs(doc: Document) : List(Text)
  var seen = Set.empty
  var out = []
  for iid in find_by_tag(doc, "img")
    if attr(doc, iid, "src") is Some(src)
      trimmed = src.trim
      if not trimmed.empty? and not seen.has?(trimmed)
        seen = seen.add(trimmed)
        out = out.append(trimmed)
      end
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
            var chosen = ""
            var first_opt = ""
            for opt_id in n.children
              if tag_of(doc, opt_id) == Some("option")
                ov = attr(doc, opt_id, "value") or inner_text(doc, opt_id)
                if first_opt.empty?
                  first_opt = ov
                end
                if has_attr?(doc, opt_id, "selected")
                  chosen = ov
                end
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
