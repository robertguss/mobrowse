## Shared MCP (Model Context Protocol, JSON-RPC 2.0 `2025-03-26`) server for MoBrowse.
module Mobrowse.Mcp
expose protocol_version,
RpcRequest,
ProtocolReply(..),
McpTab,
McpSession,
parse_request,
encode_result,
encode_error,
tool_result_text,
tool_result_image,
tool_screenshot_from_dl,
tool_screenshot_result_json,
tool_definitions_json,
is_known_tool?,
apply_focus_ref,
handle_protocol,
arg_text,
opt_text,
arg_int,
opt_int,
opt_float,
opt_bool,
format_page_summary,
format_tabs_text,
new_session,
active_tab,
replace_active_tab,
tab_exists?,
handle_message,
run_stdio
use Http
use Json
use Mobrowse.Dom
use Mobrowse.Js
use Mobrowse.Net
use Mobrowse.Paint
use Mobrowse.Png
use Mobrowse.Raster
use Mobrowse.Session
use Mobrowse.Url

protocol_version = "2025-03-26"

struct RpcRequest
  id_json: Option(Text)
  method: Text
  params: Map(Text, Json)
end

enum ProtocolReply
  Handled(json: Text)
  Notification
  ToolCall(id_json: Text, name: Text, args: Map(Text, Json))
end

struct McpTab
  id: Text
  view: Session.PageView
end

struct McpSession
  active_tab_id: Text
  tabs: List(McpTab)
  next_tab_num: Int
  viewport_w: Float
  viewport_h: Float
  fetch_config: Net.FetchConfig
end

fn parse_id_json(obj: Map(Text, Json)) : Option(Text)
  case obj.get("id")
    None: None
    Some(Json.Null): Some("null")
    Some(Json.String(s)): Some(Json.to_text(Json.String(s)))
    Some(Json.Number(n)): Some(Json.to_text(Json.Number(n)))
    Some(Json.Boolean(_)) | Some(Json.Array(_)) | Some(Json.Object(_)): None
  end
end

## Parses a single JSON-RPC 2.0 request line/payload.
fn parse_request(raw: Text) : Result(RpcRequest, (Option(Text), Int, Text))
  parsed = try Json.parse(raw).map_error(fn(_) (None, -32700, "Parse error") end)
  case parsed
    Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_): Error((
      None,
      -32600,
      "Invalid Request: expected JSON object"
    ))
    Json.Object(obj):
      id_opt = parse_id_json(obj)
      if obj.get("jsonrpc") is Some(jv)
        case jv
          Json.String(ver) if ver == "2.0": Unit
          Json.Null | Json.Boolean(_) | Json.Number(_) | Json.String(_) | Json.Array(_) | Json
            .Object(_): return Error((id_opt, -32600, "Invalid Request: jsonrpc must be \"2.0\""))
        end
      end
      method = case obj.get("method")
        Some(Json.String(m)) if not m.empty?: m
        None | Some(_): return Error((id_opt, -32600, "Invalid Request: missing string method"))
      end
      params = case obj.get("params")
        None: {}
        Some(Json.Null): {}
        Some(Json.Object(p)): p
        Some(_): return Error((id_opt, -32602, "Invalid params: expected object"))
      end
      Ok(RpcRequest(id_json: id_opt, method: method, params: params))
  end
end

## Encodes a JSON-RPC 2.0 success response given raw encoded `id_json` and `result_json`.
fn encode_result(id_json: Text, result_json: Text) : Text
  "{\"jsonrpc\":\"2.0\",\"id\":#{id_json},\"result\":#{result_json}}"
end

## Encodes a JSON-RPC 2.0 error response.
fn encode_error(id_json: Option(Text), code: Int, message: Text) : Text
  id_part = id_json or "null"
  msg_j = Json.to_text(Json.String(message))
  "{\"jsonrpc\":\"2.0\",\"id\":#{id_part},\"error\":{\"code\":#{code},\"message\":#{msg_j}}}"
end

## Encodes an MCP `tools/call` text content result object.
fn tool_result_text(body: Text, is_error?: Bool) : Text
  item = Json.to_text(Json.Object({"type": Json.String("text"), "text": Json.String(body)}))
  err_s = if is_error?: "true" else: "false"
  "{\"content\":[#{item}],\"isError\":#{err_s}}"
end

## Encodes an MCP `2025-03-26` `tools/call` image content result with base64 image payload and caption text.
fn tool_result_image(b64_png: Text, mime: Text, caption: Text) : Text
  img_item = Json.to_text(
    Json.Object({
      "type": Json.String("image"),
      "data": Json.String(b64_png),
      "mimeType": Json.String(mime)
    })
  )
  txt_item = Json.to_text(Json.Object({"type": Json.String("text"), "text": Json.String(caption)}))
  "{\"content\":[#{img_item},#{txt_item}],\"isError\":false}"
end

fn str_prop(desc: Text) : Json
  Json.Object({"type": Json.String("string"), "description": Json.String(desc)})
end

fn int_prop(desc: Text) : Json
  Json.Object({"type": Json.String("integer"), "description": Json.String(desc)})
end

fn num_prop(desc: Text) : Json
  Json.Object({"type": Json.String("number"), "description": Json.String(desc)})
end

fn bool_prop(desc: Text) : Json
  Json.Object({"type": Json.String("boolean"), "description": Json.String(desc)})
end

fn tool_def(name: Text, desc: Text, props: Map(Text, Json), required: List(Text)) : Json
  req_arr = Json.Array(required.map(fn(r) Json.String(r) end))
  schema = Json.Object({
    "type": Json.String("object"),
    "properties": Json.Object(props),
    "required": req_arr,
    "additionalProperties": Json.Boolean(false)
  })
  Json.Object({"name": Json.String(name), "description": Json.String(desc), "inputSchema": schema})
end

## Returns the JSON array of all 14 MoBrowse MCP tool definitions.
fn tool_definitions_json() : Text
  defs = [
    tool_def(
      "mobrowse_navigate",
      "Navigate the active browser tab to an http://, https://, or about: URL and return a page summary with numbered interactive [ref]s.",
      {"url": str_prop("Target URL or relative URL to open.")},
      ["url"]
    ),
    tool_def(
      "mobrowse_snapshot",
      "Return the active tab URL, title, visible text preview, console output, and numbered interactive [ref] elements.",
      {},
      []
    ),
    tool_def(
      "mobrowse_click",
      "Click an interactive element by numeric [ref] ID or viewport (x, y) coordinates; triggers JS handlers, form submission, checkboxes, details, or navigation.",
      {
        "ref": int_prop("Numeric [ref] ID from the latest snapshot."),
        "x": num_prop("Viewport X coordinate in pixels (used with y when ref is omitted)."),
        "y": num_prop("Viewport Y coordinate in pixels (used with x when ref is omitted).")
      },
      []
    ),
    tool_def(
      "mobrowse_type",
      "Set the text value or selected option of an input, textarea, or select element identified by [ref].",
      {
        "ref": int_prop("Numeric [ref] ID of the input/textarea/select control."),
        "value": str_prop("Text value or option label/value to set.")
      },
      ["ref", "value"]
    ),
    tool_def(
      "mobrowse_submit",
      "Submit a form directly or by clicking a submit [ref] button.",
      {
        "form_node_id": int_prop("Optional DOM node ID of the <form> to submit."),
        "button_ref": int_prop("Optional [ref] ID of the submit button to click.")
      },
      []
    ),
    tool_def(
      "mobrowse_eval_js",
      "Evaluate JavaScript in the active tab persistent sandboxed DOM + JS runtime and return the result, console logs, errors, and updated snapshot.",
      {"code": str_prop("JavaScript code to execute in the current page context.")},
      ["code"]
    ),
    tool_def("mobrowse_back", "Navigate back one step in the active tab history stack.", {}, []),
    tool_def(
      "mobrowse_forward",
      "Navigate forward one step in the active tab history stack.",
      {},
      []
    ),
    tool_def(
      "mobrowse_tabs_list",
      "List all open browser tabs with tab_id, title, url, and active flag.",
      {},
      []
    ),
    tool_def(
      "mobrowse_tab_new",
      "Open a new browser tab (optionally navigating to a URL) and switch to it.",
      {"url": str_prop("Optional initial URL to load in the new tab.")},
      []
    ),
    tool_def(
      "mobrowse_tab_switch",
      "Switch the active browser tab to the specified tab_id.",
      {"tab_id": str_prop("Target tab ID from mobrowse_tabs_list.")},
      ["tab_id"]
    ),
    tool_def(
      "mobrowse_tab_close",
      "Close a browser tab by tab_id (refuses to close the last remaining tab).",
      {"tab_id": str_prop("Tab ID to close.")},
      ["tab_id"]
    ),
    tool_def(
      "mobrowse_screenshot",
      "Rasterize the active browser tab into an image/png screenshot via MoBrowse's pure-Mo software rasterizer.",
      {
        "max_width": int_prop("Optional max image width in CSS pixels (64..1280, default 800)."),
        "max_height": int_prop("Optional max image height in CSS pixels (64..1200, default 600)."),
        "full_page": bool_prop("When true, capture full content height instead of viewport height.")
      },
      []
    ),
    tool_def(
      "mobrowse_press_key",
      "Dispatch a keydown event (e.g. Enter, Escape, Tab, ArrowDown) on the focused element or specified [ref], submitting an enclosing form on unprevented Enter.",
      {
        "key": str_prop("Keyboard key name (e.g. Enter, Escape, ArrowDown, a)."),
        "ref": int_prop("Optional numeric [ref] element to focus before sending keydown.")
      },
      ["key"]
    )
  ]
  Json.to_text(Json.Array(defs))
end

fn initialize_result_json() : Text
  obj = Json.Object({
    "protocolVersion": Json.String(protocol_version),
    "capabilities": Json.Object({"tools": Json.Object({"listChanged": Json.Boolean(false)})}),
    "serverInfo": Json.Object({"name": Json.String("mobrowse"), "version": Json.String("0.7.0")})
  })
  Json.to_text(obj)
end

## Handles MCP JSON-RPC protocol envelopes (`initialize`, `ping`, `tools/list`, notifications) and parses `tools/call`.
fn handle_protocol(raw: Text) : ProtocolReply
  req = case parse_request(raw)
    Ok(r): r
    Error((id_opt, code, msg)): return Handled(json: encode_error(id_opt, code, msg))
  end
  if req.method.starts_with?("notifications/")
    return Notification
  end
  id_j = case req.id_json
    Some(ij): ij
    None: return Notification
  end
  if req.method == "initialize"
    return Handled(json: encode_result(id_j, initialize_result_json()))
  end
  if req.method == "ping"
    return Handled(json: encode_result(id_j, "{}"))
  end
  if req.method == "tools/list"
    return Handled(json: encode_result(id_j, "{\"tools\":#{tool_definitions_json()}}"))
  end
  if req.method == "tools/call"
    tname = case req.params.get("name")
      Some(Json.String(n)) if not n.empty?: n
      None | Some(_): return Handled(
        json: encode_error(Some(id_j), -32602, "Invalid params: missing tool name")
      )
    end
    args = case req.params.get("arguments")
      None: {}
      Some(Json.Null): {}
      Some(Json.Object(m)): m
      Some(_): return Handled(
        json: encode_error(Some(id_j), -32602, "Invalid params: arguments must be object")
      )
    end
    return ToolCall(id_json: id_j, name: tname, args: args)
  end
  Handled(json: encode_error(Some(id_j), -32601, "Method not found: #{req.method}"))
end

## Extracts a required string argument from an MCP tool `arguments` map.
fn arg_text(args: Map(Text, Json), key: Text) : Result(Text, Text)
  case args.get(key)
    Some(Json.String(s)): Ok(s)
    None | Some(_): Error("missing required string argument '#{key}'")
  end
end

## Extracts an optional string argument from an MCP tool `arguments` map.
fn opt_text(args: Map(Text, Json), key: Text) : Option(Text)
  case args.get(key)
    Some(Json.String(s)): Some(s)
    None | Some(_): None
  end
end

## Extracts a required integer argument from an MCP tool `arguments` map.
fn arg_int(args: Map(Text, Json), key: Text) : Result(Int, Text)
  case args.get(key)
    Some(Json.Number(n)):
      case Json.to_int(n)
        Some(v): Ok(v)
        None: Error("argument '#{key}' must be an integer")
      end
    None | Some(_): Error("missing required integer argument '#{key}'")
  end
end

## Extracts an optional integer argument from an MCP tool `arguments` map.
fn opt_int(args: Map(Text, Json), key: Text) : Result(Option(Int), Text)
  case args.get(key)
    None | Some(Json.Null): Ok(None)
    Some(Json.Number(n)):
      case Json.to_int(n)
        Some(v): Ok(Some(v))
        None: Error("argument '#{key}' must be an integer")
      end
    Some(_): Error("argument '#{key}' must be an integer")
  end
end

## Extracts an optional numeric float argument from an MCP tool `arguments` map.
fn opt_float(args: Map(Text, Json), key: Text) : Result(Option(Float), Text)
  case args.get(key)
    None | Some(Json.Null): Ok(None)
    Some(Json.Number(n)):
      case Json.to_float(n)
        Some(v): Ok(Some(v))
        None: Error("argument '#{key}' must be a number")
      end
    Some(_): Error("argument '#{key}' must be a number")
  end
end

## Extracts an optional boolean argument from an MCP tool `arguments` map.
fn opt_bool(args: Map(Text, Json), key: Text) : Result(Option(Bool), Text)
  case args.get(key)
    None | Some(Json.Null): Ok(None)
    Some(Json.Boolean(b)): Ok(Some(b))
    Some(_): Error("argument '#{key}' must be a boolean")
  end
end

## Returns `true` when `name` matches one of MoBrowse's 14 MCP tool names.
fn is_known_tool?(name: Text) : Bool
  name == "mobrowse_navigate" or
    name == "mobrowse_snapshot" or
    name == "mobrowse_click" or
    name == "mobrowse_type" or
    name == "mobrowse_submit" or
    name == "mobrowse_eval_js" or
    name == "mobrowse_back" or
    name == "mobrowse_forward" or
    name == "mobrowse_tabs_list" or
    name == "mobrowse_tab_new" or
    name == "mobrowse_tab_switch" or
    name == "mobrowse_tab_close" or
    name == "mobrowse_screenshot" or
    name == "mobrowse_press_key"
end

fn truncate_text(raw: Text, max_chars: Int) : Text
  bs = raw.bytes
  return raw if bs.size <= max_chars
  "#{Url.lossy_utf8(bs.slice(0, max_chars))}\n...(truncated)"
end

## Formats a concise agent-friendly text summary + `[ref]` snapshot + console output for a `PageView`.
fn format_page_summary(view: Session.PageView, extra_header: Option(Text)) : Text
  snap = Session.agent_snapshot(view)
  snap_txt = Session.format_agent_snapshot(snap)
  visible = Paint.to_plain_text_with_details(view.doc, view.styles, view.state.open_details.to_set)
    .trim
  var parts = []
  if extra_header is Some(h)
    parts = parts.append(h).append("")
  end
  parts = parts.append(snap_txt)
  if not view.state.js_state.console_logs.empty?
    parts = parts.append("").append("Console:")
    for line in view.state.js_state.console_logs
      parts = parts.append("  #{line}")
    end
  end
  if not view.state.js_state.errors.empty?
    parts = parts.append("").append("Script Errors:")
    for err in view.state.js_state.errors
      parts = parts.append("  #{err}")
    end
  end
  if not visible.empty?
    parts = parts.append("").append("Visible Text:").append(truncate_text(visible, 3500))
  end
  parts.join("\n")
end

## Formats an open-tabs summary list for `mobrowse_tabs_list`.
fn format_tabs_text(tabs: List((Text, Text, Text, Bool))) : Text
  var lines = ["Tabs (#{tabs.size}):"]
  for (id, ttl, url, act?) in tabs
    mark = if act?: "*" else: " "
    show_title = if ttl.empty?: "(untitled)" else: ttl
    show_url = if url.empty?: "about:blank" else: url
    lines = lines.append("  [#{mark}] #{id} | #{show_title} | #{show_url}")
  end
  lines.join("\n")
end

## Creates an initial single-tab stdio `McpSession`.
fn new_session(viewport_w: Float, viewport_h: Float) : McpSession
  tab1 = McpTab(id: "tab-1", view: Session.default_tab(viewport_w, viewport_h))
  McpSession(
    active_tab_id: "tab-1",
    tabs: [tab1],
    next_tab_num: 2,
    viewport_w: viewport_w,
    viewport_h: viewport_h,
    fetch_config: Net.default_config()
  )
end

## Returns the active tab inside `sess`.
fn active_tab(sess: McpSession) : Result(McpTab, Text)
  for t in sess.tabs
    return Ok(t) if t.id == sess.active_tab_id
  end
  case sess.tabs.first
    Some(first_t): Ok(first_t)
    None: Error("no open tabs")
  end
end

## Replaces the active tab's `PageView` in `sess`.
fn replace_active_tab(sess: McpSession, view: Session.PageView) : McpSession
  var next_tabs = []
  for t in sess.tabs
    if t.id == sess.active_tab_id
      next_tabs = next_tabs.append(McpTab(id: t.id, view: view))
    else
      next_tabs = next_tabs.append(t)
    end
  end
  var out = sess
  out.tabs = next_tabs
  out
end

## Returns true if `tab_id` exists in `sess`.
fn tab_exists?(sess: McpSession, tab_id: Text) : Bool
  for t in sess.tabs
    return true if t.id == tab_id
  end
  false
end

fn ref_click_coords(r: Session.AgentRef) : (Float, Float)
  dx = if r.w >= 4.0: r.w / 2.0 else: 1.0
  dy = if r.h >= 4.0: r.h / 2.0 else: 1.0
  (r.x + dx, r.y + dy)
end

fn find_ref_by_id(view: Session.PageView, ref_id: Int) : Result(Session.AgentRef, Text)
  snap = Session.agent_snapshot(view)
  for r in snap.refs
    return Ok(r) if r.ref_id == ref_id
  end
  Error("ref [#{ref_id}] not found on current page")
end

## Sets `focused_node_id` on `view` to the DOM node referenced by `ref_id`.
fn apply_focus_ref(view: Session.PageView, ref_id: Int) : Result(Session.PageView, Text)
  r = try find_ref_by_id(view, ref_id)
  var st = view.state
  var jst = st.js_state
  jst.focused_node_id = Some(r.node_id)
  st.js_state = jst
  var out = view
  out.state = st
  Ok(out)
end

fn clamp_int(v: Int, lo: Int, hi: Int) : Int
  if v < lo: lo else if v > hi: hi else: v
end

## Rasterizes `dl` using `mobrowse_screenshot` arguments and encodes the MCP `ImageContent` result JSON.
fn tool_screenshot_from_dl(dl: Paint.DisplayList, url: Text, args: Map(Text, Json)) : Result(
  Text,
  Text
)
  def_cfg = Raster.mcp_config()
  mw = case try opt_int(args, "max_width")
    Some(v): clamp_int(v, 64, 1280)
    None: def_cfg.max_width
  end
  mh = case try opt_int(args, "max_height")
    Some(v): clamp_int(v, 64, 1200)
    None: def_cfg.max_height
  end
  fp? = (try opt_bool(args, "full_page")) or def_cfg.full_page?
  rcfg = Raster.RasterConfig(
    max_width: mw,
    max_height: mh,
    scale: 1.0,
    full_page?: fp?,
    background_rgba: def_cfg.background_rgba
  )
  (rw, rh, png_bs) = Raster.to_png_sized(dl, rcfg)
  b64 = Png.rgba_to_base64(png_bs)
  caption = "Screenshot #{rw}x#{rh} (#{png_bs.size} bytes PNG) — #{url}"
  Ok(tool_result_image(b64, "image/png", caption))
end

## Rasterizes `view` using `mobrowse_screenshot` arguments and encodes the MCP `ImageContent` result JSON.
fn tool_screenshot_result_json(view: Session.PageView, args: Map(Text, Json)) : Result(Text, Text)
  tool_screenshot_from_dl(view.display_list, view.state.url, args)
end

fn tool_navigate(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  url = try arg_text(args, "url")
  cur = try active_tab(sess)
  nv = try Session.navigate_with_config(network, cur.view.state, url, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, None)))
end

fn tool_snapshot(sess: McpSession) : Result((McpSession, Text), Text)
  cur = try active_tab(sess)
  Ok((sess, format_page_summary(cur.view, None)))
end

fn tool_click(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  cur = try active_tab(sess)
  ref_opt = try opt_int(args, "ref")
  (cx, cy) = case ref_opt
    Some(rid):
      r = try find_ref_by_id(cur.view, rid)
      ref_click_coords(r)
    None:
      x_opt = try opt_float(args, "x")
      y_opt = try opt_float(args, "y")
      case (x_opt, y_opt)
        (Some(xv), Some(yv)): (xv, yv)
        (None, _) | (_, None): return Error("provide 'ref' or both numeric 'x' and 'y'")
      end
  end
  (nv, act) = try Session.click_at_with_config(network, cur.view, cx, cy, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, Some("Click outcome: #{act}"))))
end

fn tool_type(sess: McpSession, args: Map(Text, Json)) : Result((McpSession, Text), Text)
  rid = try arg_int(args, "ref")
  val = try arg_text(args, "value")
  cur = try active_tab(sess)
  r = try find_ref_by_id(cur.view, rid)
  nv = Session.set_input_value(cur.view, r.node_id, val)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, Some("Typed '#{val}' into [#{rid}] #{r.role}"))))
end

fn tool_submit(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  cur = try active_tab(sess)
  btn_opt = try opt_int(args, "button_ref")
  if btn_opt is Some(brid)
    r = try find_ref_by_id(cur.view, brid)
    (cx, cy) = ref_click_coords(r)
    (nv, act) = try Session.click_at_with_config(network, cur.view, cx, cy, sess.fetch_config)
    next_s = replace_active_tab(sess, nv)
    return Ok((next_s, format_page_summary(nv, Some("Submitted via [#{brid}]: #{act}"))))
  end
  fid_opt = try opt_int(args, "form_node_id")
  fid = case fid_opt
    Some(id): id
    None:
      case Dom.forms(cur.view.doc).first
        Some(f): f.form_id
        None: return Error("no <form> found on current page")
      end
  end
  nv = try Session.submit_form_with_config(network, cur.view, fid, None, None, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, Some("Submitted form ##{fid}"))))
end

fn tool_eval_js(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  code = try arg_text(args, "code")
  cur = try active_tab(sess)
  (nv, jres) = try Session.eval_js_with_nav(network, cur.view, code, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  if jres.error is Some(err)
    return Error("JS error: #{err}")
  end
  header = "JS result: #{Js.val_to_text(jres.value)}"
  Ok((next_s, format_page_summary(nv, Some(header))))
end

fn tool_back(sess: McpSession, network: Network) : Result((McpSession, Text), Text)
  cur = try active_tab(sess)
  nv = try Session.back_with_config(network, cur.view.state, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, None)))
end

fn tool_forward(sess: McpSession, network: Network) : Result((McpSession, Text), Text)
  cur = try active_tab(sess)
  nv = try Session.forward_with_config(network, cur.view.state, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, None)))
end

fn tool_tabs_list(sess: McpSession) : Result((McpSession, Text), Text)
  rows = sess.tabs.map(
    fn(t) (t.id, t.view.doc.title, t.view.state.url, t.id == sess.active_tab_id) end
  )
  Ok((sess, format_tabs_text(rows)))
end

fn tool_tab_new(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  tid = "tab-#{sess.next_tab_num}"
  base = Session.default_tab(sess.viewport_w, sess.viewport_h)
  nv = case opt_text(args, "url")
    Some(u) if not u.trim.empty?: try Session.navigate_with_config(
      network,
      base.state,
      u,
      sess.fetch_config
    )
    None | Some(_): base
  end
  var next_s = sess
  next_s.tabs = sess.tabs.append(McpTab(id: tid, view: nv))
  next_s.active_tab_id = tid
  next_s.next_tab_num = sess.next_tab_num + 1
  Ok((next_s, format_page_summary(nv, Some("Opened active tab '#{tid}'"))))
end

fn tool_tab_switch(sess: McpSession, args: Map(Text, Json)) : Result((McpSession, Text), Text)
  tid = try arg_text(args, "tab_id")
  return Error("tab '#{tid}' not found") if not tab_exists?(sess, tid)
  var next_s = sess
  next_s.active_tab_id = tid
  cur = try active_tab(next_s)
  Ok((next_s, format_page_summary(cur.view, Some("Switched to tab '#{tid}'"))))
end

fn tool_tab_close(sess: McpSession, args: Map(Text, Json)) : Result((McpSession, Text), Text)
  tid = try arg_text(args, "tab_id")
  return Error("tab '#{tid}' not found") if not tab_exists?(sess, tid)
  return Error("cannot close the last remaining tab") if sess.tabs.size <= 1
  var remaining = []
  for t in sess.tabs
    if t.id != tid
      remaining = remaining.append(t)
    end
  end
  next_active = if sess.active_tab_id == tid
    case remaining.first
      Some(ft): ft.id
      None: sess.active_tab_id
    end
  else
    sess.active_tab_id
  end
  var next_s = sess
  next_s.tabs = remaining
  next_s.active_tab_id = next_active
  cur = try active_tab(next_s)
  Ok((
    next_s,
    format_page_summary(cur.view, Some("Closed '#{tid}'; active tab is '#{next_active}'"))
  ))
end

fn tool_press_key(sess: McpSession, network: Network, args: Map(Text, Json)) : Result(
  (McpSession, Text),
  Text
)
  key = try arg_text(args, "key")
  var cur_view = (try active_tab(sess)).view
  if try opt_int(args, "ref") is Some(rid)
    cur_view = try apply_focus_ref(cur_view, rid)
  end
  (nv, act) = try Session.press_key_with_config(network, cur_view, key, sess.fetch_config)
  next_s = replace_active_tab(sess, nv)
  Ok((next_s, format_page_summary(nv, Some("Key '#{key}' outcome: #{act}"))))
end

fn dispatch_stdio_tool(sess: McpSession, network: Network, name: Text, args: Map(Text, Json)) : (
  McpSession,
  Text
)
  if name == "mobrowse_screenshot"
    return case active_tab(sess)
      Error(msg): (sess, tool_result_text(msg, true))
      Ok(cur):
        case tool_screenshot_result_json(cur.view, args)
          Ok(res_j): (sess, res_j)
          Error(msg): (sess, tool_result_text(msg, true))
        end
    end
  end
  res = if name == "mobrowse_navigate"
    tool_navigate(sess, network, args)
  else if name == "mobrowse_snapshot"
    tool_snapshot(sess)
  else if name == "mobrowse_click"
    tool_click(sess, network, args)
  else if name == "mobrowse_type"
    tool_type(sess, args)
  else if name == "mobrowse_submit"
    tool_submit(sess, network, args)
  else if name == "mobrowse_eval_js"
    tool_eval_js(sess, network, args)
  else if name == "mobrowse_back"
    tool_back(sess, network)
  else if name == "mobrowse_forward"
    tool_forward(sess, network)
  else if name == "mobrowse_tabs_list"
    tool_tabs_list(sess)
  else if name == "mobrowse_tab_new"
    tool_tab_new(sess, network, args)
  else if name == "mobrowse_tab_switch"
    tool_tab_switch(sess, args)
  else if name == "mobrowse_tab_close"
    tool_tab_close(sess, args)
  else if name == "mobrowse_press_key"
    tool_press_key(sess, network, args)
  else
    Error("unknown tool '#{name}'")
  end
  case res
    Ok((next_s, body)): (next_s, tool_result_text(body, false))
    Error(msg): (sess, tool_result_text(msg, true))
  end
end

## Handles one raw JSON-RPC 2.0 line against an in-memory stdio `McpSession`.
fn handle_message(sess: McpSession, network: Network, raw: Text) : (McpSession, Option(Text))
  case handle_protocol(raw)
    Notification: (sess, None)
    Handled(json: j): (sess, Some(j))
    ToolCall(id_json: id_j, name: name, args: args):
      if is_known_tool?(name)
        (next_s, result_json) = dispatch_stdio_tool(sess, network, name, args)
        (next_s, Some(encode_result(id_j, result_json)))
      else
        (sess, Some(encode_error(Some(id_j), -32601, "Unknown tool: #{name}")))
      end
  end
end

## Runs a line-delimited JSON-RPC 2.0 MCP server loop reading from `console.read_line` and writing responses with `console.print`.
fn run_stdio(console: Console, network: Network, viewport_w: Float, viewport_h: Float) : Result(
  Unit,
  Text
)
  var sess = new_session(viewport_w, viewport_h)
  while true
    case console.read_line
      None: return Ok(Unit)
      Some(line):
        trimmed = line.trim
        continue if trimmed.empty?
        (next_s, out_opt) = handle_message(sess, network, trimmed)
        sess = next_s
        if out_opt is Some(out_line)
          console.print(out_line)
        end
    end
  end
  Ok(Unit)
end

test "MCP protocol errors, capabilities handshake, and 14 tool schemas"
  assert parse_request("{bad") is Error((None, -32700, _))
  assert parse_request("[]") is Error((None, -32600, _))
  assert handle_protocol("{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"unknown/op\"}") is
    Handled(json: err_j)
  assert err_j.contains?("\"code\":-32601")

  assert handle_protocol(
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\"}}"
  ) is
    Handled(json: init_j)
  assert Json.parse(init_j) is Ok(Json.Object(init_obj))
  assert init_obj.get("result") is Some(Json.Object(res_obj))
  assert res_obj.get("protocolVersion") == Some(Json.String("2025-03-26"))

  assert handle_protocol("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}") is
    Notification

  assert handle_protocol("{\"jsonrpc\":\"2.0\",\"id\":\"abc\",\"method\":\"tools/list\"}") is
    Handled(json: list_j)
  assert Json.parse(list_j) is Ok(Json.Object(list_obj))
  assert list_obj.get("result") is Some(Json.Object(lres))
  assert lres.get("tools") is Some(Json.Array(tools))
  assert tools.size == 14
end

test "MCP stdio session end-to-end: navigate, JS click, eval_js, screenshot, press_key, form submit, back/forward, tabs"
  start_html = "<html><head><title>MCP Start</title></head><body><h1>Start</h1><p id=\"cnt\">0</p><button id=\"inc\" type=\"button\">+1</button><form action=\"/search\" method=\"GET\"><input type=\"text\" name=\"q\" placeholder=\"Search\"><button type=\"submit\">Go</button></form><script>var c=0;document.getElementById('inc').addEventListener('click',function(){c=c+1;document.getElementById('cnt').textContent=''+c;console.log('inc='+c);});</script></body></html>"
  search_html = "<html><head><title>Search Result</title></head><body><h1>Results</h1><p>Matched: mobrowse</p></body></html>"
  about_html = "<html><head><title>Second Tab</title></head><body><p>Tab Two Body</p></body></html>"
  net = Network.fake_scripted([
    ("GET", "/start", [Network.Respond(response: Http.reply(200, start_html))]),
    ("GET", "/search", [Network.Respond(response: Http.reply(200, search_html))]),
    ("GET", "/search", [Network.Respond(response: Http.reply(200, search_html))]),
    ("GET", "/two", [Network.Respond(response: Http.reply(200, about_html))])
  ])

  lines = [
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}",
    "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}",
    "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_navigate\",\"arguments\":{\"url\":\"http://mcp.local/start\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_click\",\"arguments\":{\"ref\":1}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_eval_js\",\"arguments\":{\"code\":\"document.getElementById('cnt').textContent\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_screenshot\",\"arguments\":{\"max_width\":320,\"max_height\":200}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_type\",\"arguments\":{\"ref\":2,\"value\":\"mobrowse\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_press_key\",\"arguments\":{\"ref\":2,\"key\":\"Enter\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_back\"}}",
    "{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_submit\",\"arguments\":{\"button_ref\":3}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":11,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_back\"}}",
    "{\"jsonrpc\":\"2.0\",\"id\":12,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_forward\"}}",
    "{\"jsonrpc\":\"2.0\",\"id\":13,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_new\",\"arguments\":{\"url\":\"http://mcp.local/two\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":14,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tabs_list\"}}",
    "{\"jsonrpc\":\"2.0\",\"id\":15,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_switch\",\"arguments\":{\"tab_id\":\"tab-1\"}}}",
    "{\"jsonrpc\":\"2.0\",\"id\":16,\"method\":\"tools/call\",\"params\":{\"name\":\"mobrowse_tab_close\",\"arguments\":{\"tab_id\":\"tab-2\"}}}"
  ]
  con = Console.fake_input(lines)
  assert run_stdio(con, net, 900.0, 600.0) == Ok(Unit)
  assert con.printed.size == 16
  assert (con.printed.get(2) or "").contains?("MCP Start")
  assert (con.printed.get(3) or "").contains?("inc=1")
  assert (con.printed.get(4) or "").contains?("JS result: 1")
  shot_line = con.printed.get(5) or ""
  assert shot_line.contains?("\"type\":\"image\"") and
    shot_line.contains?("\"mimeType\":\"image/png\"")
  assert (con.printed.get(7) or "").contains?("Search Result")
  assert (con.printed.get(9) or "").contains?("Search Result")
  assert (con.printed.get(10) or "").contains?("MCP Start")
  assert (con.printed.get(11) or "").contains?("Search Result")
  assert (con.printed.get(12) or "").contains?("Tab Two Body")
  assert (con.printed.get(13) or "").contains?("tab-2")
  assert (con.printed.get(15) or "").contains?("Closed 'tab-2'")
end
