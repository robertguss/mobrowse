## CSS selector matching against arena DOM trees (`query_selector` / `query_selector_all`).
module Mobrowse.Selector
expose matches_simple?, matches_complex?, matches_selector?, query_selector, query_selector_all
use Mobrowse.Css
use Mobrowse.Dom

fn element_children(doc: Dom.Document, parent_id: Int) : List(Int)
  case doc.nodes.get(parent_id)
    None: []
    Some(n): n.children.filter(fn(cid) Dom.tag_of(doc, cid) is Some(_) end)
  end
end

fn prev_element_sibling(doc: Dom.Document, node_id: Int) : Option(Int)
  n = try doc.nodes.get(node_id)
  pid = try n.parent
  sibs = element_children(doc, pid)
  var prev = None
  for sid in sibs
    return prev if sid == node_id
    prev = Some(sid)
  end
  None
end

fn matches_attr?(doc: Dom.Document, node_id: Int, a: Css.AttrSelector) : Bool
  case Dom.attr(doc, node_id, a.name)
    None: false
    Some(val):
      case a.op
        Css.AttrExists: true
        Css.AttrExact: val == a.value
        Css.AttrWord: val.words.contains?(a.value)
        Css.AttrPrefix: not a.value.empty? and val.starts_with?(a.value)
        Css.AttrSuffix: not a.value.empty? and val.ends_with?(a.value)
        Css.AttrSubstr: not a.value.empty? and val.contains?(a.value)
      end
  end
end

fn child_index_info(doc: Dom.Document, node_id: Int) : Option((Int, Int))
  n = try doc.nodes.get(node_id)
  pid = try n.parent
  sibs = element_children(doc, pid)
  var pos = 0
  for (idx, sid) in sibs.enumerate
    if sid == node_id
      pos = idx + 1
      return Some((pos, sibs.size))
    end
  end
  None
end

fn matches_pseudo?(doc: Dom.Document, node_id: Int, pseudo: Text) : Bool
  if pseudo == "root"
    return Dom.tag_of(doc, node_id) == Some("html")
  else if pseudo == "first-child"
    return case child_index_info(doc, node_id)
      Some((pos, _)): pos == 1
      None: false
    end
  else if pseudo == "last-child"
    return case child_index_info(doc, node_id)
      Some((pos, total)): pos == total
      None: false
    end
  else if pseudo == "only-child"
    return case child_index_info(doc, node_id)
      Some((_, total)): total == 1
      None: false
    end
  else if pseudo == "empty"
    return case doc.nodes.get(node_id)
      Some(n): n.children.empty?
      None: false
    end
  else if pseudo == "link" or pseudo == "any-link"
    return Dom.tag_of(doc, node_id) == Some("a") and Dom.has_attr?(doc, node_id, "href")
  else if pseudo == "checked"
    return Dom.has_attr?(doc, node_id, "checked")
  else if pseudo == "disabled"
    return Dom.has_attr?(doc, node_id, "disabled")
  else if pseudo.starts_with?("nth-child(") and pseudo.ends_with?(")")
    bs = pseudo.bytes
    arg = (bs.slice(10, bs.size - 1).decode_utf8 or "").trim
    return case child_index_info(doc, node_id)
      None: false
      Some((pos, _)):
        if arg == "odd"
          pos.floor_mod(2) == 1
        else if arg == "even"
          pos.floor_mod(2) == 0
        else
          case arg.to_int
            Some(k): pos == k
            None: false
          end
        end
    end
  else if pseudo.starts_with?("not(") and pseudo.ends_with?(")")
    bs = pseudo.bytes
    inner = (bs.slice(4, bs.size - 1).decode_utf8 or "").trim
    return not matches_selector?(doc, node_id, inner)
  else if pseudo.starts_with?("is(") and pseudo.ends_with?(")")
    bs = pseudo.bytes
    inner = (bs.slice(3, bs.size - 1).decode_utf8 or "").trim
    return matches_selector?(doc, node_id, inner)
  else if pseudo.starts_with?("where(") and pseudo.ends_with?(")")
    bs = pseudo.bytes
    inner = (bs.slice(6, bs.size - 1).decode_utf8 or "").trim
    return matches_selector?(doc, node_id, inner)
  end
  false
end

## Returns `true` when element `node_id` matches `sel`.
fn matches_simple?(doc: Dom.Document, node_id: Int, sel: Css.SimpleSelector) : Bool
  return false if sel.pseudo_element?
  tag = case Dom.tag_of(doc, node_id)
    Some(t): t
    None: return false
  end
  case sel.tag
    Some(want_tag) if want_tag != "*" and want_tag != tag: return false
    Some(_): Unit
    None: Unit
  end
  case sel.id
    Some(want_id): return false if Dom.id_attr(doc, node_id) != Some(want_id)
    None: Unit
  end
  if not sel.classes.empty?
    node_classes = Dom.classes(doc, node_id)
    for cls in sel.classes
      return false if not node_classes.contains?(cls)
    end
  end
  for a in sel.attrs
    return false if not matches_attr?(doc, node_id, a)
  end
  for p in sel.pseudos
    return false if not matches_pseudo?(doc, node_id, p)
  end
  true
end

fn match_from(
  doc: Dom.Document,
  node_id: Int,
  parts: List((Option(Css.Combinator), Css.SimpleSelector)),
  idx: Int
) : Bool
  (_, simple) = case parts.get(idx)
    Some(p): p
    None: return false
  end
  return false if not matches_simple?(doc, node_id, simple)
  return true if idx == 0

  (comb_opt, _) = parts.get(idx) or (None, simple)
  comb = case comb_opt
    Some(c): c
    None: return false
  end

  case comb
    Css.CombChild:
      pid = case doc.nodes.get(node_id)
        Some(n):
          case n.parent
            Some(p): p
            None: return false
          end
        None: return false
      end
      match_from(doc, pid, parts, idx - 1)
    Css.CombDescendant:
      var cur = case doc.nodes.get(node_id)
        Some(n): n.parent
        None: None
      end
      while cur is Some(aid)
        if Dom.tag_of(doc, aid) is Some(_)
          return true if match_from(doc, aid, parts, idx - 1)
        end
        cur = case doc.nodes.get(aid)
          Some(an): an.parent
          None: None
        end
      end
      false
    Css.CombAdjSibling:
      case prev_element_sibling(doc, node_id)
        Some(sid): match_from(doc, sid, parts, idx - 1)
        None: false
      end
    Css.CombGenSibling:
      var cur = prev_element_sibling(doc, node_id)
      while cur is Some(sid)
        return true if match_from(doc, sid, parts, idx - 1)
        cur = prev_element_sibling(doc, sid)
      end
      false
  end
end

## Returns `true` when element `node_id` matches complex selector `sel`.
fn matches_complex?(doc: Dom.Document, node_id: Int, sel: Css.ComplexSelector) : Bool
  return false if sel.parts.empty?
  match_from(doc, node_id, sel.parts, sel.parts.size - 1)
end

## Returns `true` when element `node_id` matches any selector in `sel_text`.
fn matches_selector?(doc: Dom.Document, node_id: Int, sel_text: Text) : Bool
  sels = Css.parse_selector_list(sel_text)
  for s in sels
    return true if matches_complex?(doc, node_id, s)
  end
  false
end

## Returns the first element ID in document order matching `sel_text`.
fn query_selector(doc: Dom.Document, sel_text: Text) : Option(Int)
  sels = Css.parse_selector_list(sel_text)
  return None if sels.empty?
  for n in doc.nodes
    if Dom.tag_of(doc, n.id) is Some(_)
      for s in sels
        return Some(n.id) if matches_complex?(doc, n.id, s)
      end
    end
  end
  None
end

## Returns all element IDs in document order matching `sel_text`.
fn query_selector_all(doc: Dom.Document, sel_text: Text) : List(Int)
  sels = Css.parse_selector_list(sel_text)
  return [] if sels.empty?
  var out = []
  for n in doc.nodes
    if Dom.tag_of(doc, n.id) is Some(_)
      var hit = false
      for s in sels
        if matches_complex?(doc, n.id, s)
          hit = true
          break
        end
      end
      if hit
        out = out.append(n.id)
      end
    end
  end
  out
end

test "selector matching supports combinators, attributes, and pseudos"
  d0 = Dom.empty()
  (d1, html_id) = Dom.add_element(d0, d0.root, "html", [])
  (d2, body_id) = Dom.add_element(d1, html_id, "body", [])
  (d3, ul_id) = Dom.add_element(d2, body_id, "ul", [("id", "nav"), ("class", "menu")])
  (d4, li1) = Dom.add_element(d3, ul_id, "li", [("class", "item")])
  (d5, a1) = Dom.add_element(d4, li1, "a", [("href", "https://example.com"), ("data-kind", "ext")])
  (d6, li2) = Dom.add_element(d5, ul_id, "li", [("class", "item active")])
  (d7, a2) = Dom.add_element(d6, li2, "a", [("href", "/home")])

  assert query_selector(d7, "#nav > li.active a[href^=\"/\"]") == Some(a2)
  assert query_selector(d7, "li:first-child a[data-kind=\"ext\"]") == Some(a1)
  assert query_selector(d7, "li.item + li > a") == Some(a2)
  assert query_selector_all(d7, "ul.menu li:not(.active)") == [li1]
end
