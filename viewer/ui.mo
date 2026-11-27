## Thin zero-dependency Canvas viewer HTML for MoBrowse.
## Renders ONLY MoBrowse's computed DisplayList commands (`FillRect`, `StrokeRect`, `DrawText`,
## `DrawLine`) — untrusted website HTML/CSS/JS never enters the host browser DOM.
module Ui
expose viewer_html

## Returns the standalone Canvas viewer + DevTools Inspector web page.
fn viewer_html() : Text
  """
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>MoBrowse — Pure-Mo Canvas Browser</title>
        <style>
          * { box-sizing: border-box; }
          html, body { margin: 0; padding: 0; height: 100%; background: #0b1120; color: #e2e8f0; font-family: system-ui, -apple-system, sans-serif; }
          body { display: flex; flex-direction: column; overflow: hidden; }
          .chrome { display: flex; align-items: center; gap: 8px; padding: 10px 14px; background: #0f172a; border-bottom: 1px solid #1e293b; flex-wrap: wrap; }
          .brand { font-weight: 700; color: #38bdf8; letter-spacing: -0.02em; margin-right: 4px; font-size: 15px; }
          .btn { background: #1e293b; color: #e2e8f0; border: 1px solid #334155; border-radius: 6px; padding: 6px 10px; font-size: 13px; cursor: pointer; }
          .btn:hover:not(:disabled) { background: #334155; }
          .btn:disabled { opacity: 0.4; cursor: default; }
          .btn.active { background: #0284c7; border-color: #38bdf8; color: #ffffff; }
          .url-form { flex: 1; min-width: 240px; display: flex; gap: 6px; }
          .url-input { flex: 1; background: #020617; color: #f8fafc; border: 1px solid #334155; border-radius: 6px; padding: 6px 10px; font-size: 13px; font-family: ui-monospace, monospace; }
          .url-input:focus { outline: none; border-color: #38bdf8; }
          .presets { display: flex; gap: 4px; align-items: center; }
          .main { flex: 1; display: flex; min-height: 0; }
          .viewport-wrap { flex: 1; overflow: auto; background: #1e293b; padding: 18px; display: flex; justify-content: center; align-items: flex-start; position: relative; }
          .canvas-stage { position: relative; background: #ffffff; box-shadow: 0 20px 50px rgba(0,0,0,0.45); border-radius: 4px; }
          canvas { display: block; border-radius: 4px; }
          .floating-input { position: absolute; z-index: 20; font-size: 14px; padding: 4px 8px; border: 2px solid #0284c7; border-radius: 4px; background: #ffffff; color: #0f172a; outline: none; display: none; }
          .inspector { width: 390px; background: #0f172a; border-left: 1px solid #1e293b; display: none; flex-direction: column; min-height: 0; }
          .inspector.open { display: flex; }
          .insp-tabs { display: flex; border-bottom: 1px solid #1e293b; }
          .insp-tab { flex: 1; padding: 8px; font-size: 12px; font-weight: 600; background: none; border: none; color: #94a3b8; cursor: pointer; }
          .insp-tab.active { color: #38bdf8; border-bottom: 2px solid #38bdf8; }
          .insp-body { flex: 1; overflow: auto; padding: 12px; font-family: ui-monospace, monospace; font-size: 12px; white-space: pre-wrap; word-break: break-word; color: #cbd5e1; }
          .status-bar { display: flex; justify-content: space-between; gap: 12px; padding: 5px 14px; background: #020617; border-top: 1px solid #1e293b; font-size: 12px; color: #94a3b8; font-family: ui-monospace, monospace; }
          .badge { color: #38bdf8; }
          .err { color: #fca5a5; }
        </style>
      </head>
      <body>
        <div class="chrome">
          <span class="brand">MoBrowse</span>
          <button class="btn" id="btn-back" title="Back">&larr;</button>
          <button class="btn" id="btn-fwd" title="Forward">&rarr;</button>
          <button class="btn" id="btn-reload" title="Reload">&#8635;</button>
          <form class="url-form" id="nav-form">
            <input class="url-input" id="url-input" type="text" value="about:mobrowse" spellcheck="false" />
            <button class="btn active" type="submit">Go</button>
          </form>
          <div class="presets">
            <button class="btn" data-url="about:mobrowse">Start</button>
            <button class="btn" data-url="about:showcase">Showcase</button>
            <button class="btn" data-url="https://example.com">example.com</button>
            <button class="btn" data-url="https://news.ycombinator.com">HN</button>
          </div>
          <div class="presets">
            <button class="btn active" id="vp-desktop" data-w="1100" data-h="800">Desktop</button>
            <button class="btn" id="vp-tablet" data-w="768" data-h="800">Tablet</button>
            <button class="btn" id="vp-mobile" data-w="390" data-h="844">Mobile</button>
          </div>
          <button class="btn" id="btn-inspector">Inspector</button>
          <a class="btn" id="btn-svg" href="/api/svg" download="mobrowse-page.svg" style="text-decoration:none">SVG</a>
        </div>
        <div class="main">
          <div class="viewport-wrap" id="viewport-wrap">
            <div class="canvas-stage" id="canvas-stage">
              <canvas id="page-canvas" width="1100" height="800"></canvas>
              <input class="floating-input" id="floating-input" type="text" />
            </div>
          </div>
          <aside class="inspector" id="inspector">
            <div class="insp-tabs">
              <button class="insp-tab active" data-tab="dom">DOM</button>
              <button class="insp-tab" data-tab="layout">Layout</button>
              <button class="insp-tab" data-tab="links">Links</button>
              <button class="insp-tab" data-tab="cmds">DisplayList</button>
            </div>
            <div class="insp-body" id="insp-body">Open Inspector to inspect MoBrowse internals.</div>
          </aside>
        </div>
        <div class="status-bar">
          <span id="status-left">Ready — pure-Mo Canvas DisplayList renderer</span>
          <span id="status-right"></span>
        </div>
        <script>
          const canvas = document.getElementById('page-canvas');
          const ctx = canvas.getContext('2d');
          const urlInput = document.getElementById('url-input');
          const btnBack = document.getElementById('btn-back');
          const btnFwd = document.getElementById('btn-fwd');
          const statusLeft = document.getElementById('status-left');
          const statusRight = document.getElementById('status-right');
          const inspector = document.getElementById('inspector');
          const inspBody = document.getElementById('insp-body');
          const floatingInput = document.getElementById('floating-input');

          let currentFrame = null;
          let currentInspect = null;
          let activeTab = 'dom';
          let activeInputNodeId = null;
          let activeFormNodeId = null;

          function roundRectPath(c, x, y, w, h, r) {
            const rad = Math.max(0, Math.min(r || 0, Math.min(w, h) / 2));
            c.beginPath();
            c.moveTo(x + rad, y);
            c.lineTo(x + w - rad, y);
            c.quadraticCurveTo(x + w, y, x + w, y + rad);
            c.lineTo(x + w, y + h - rad);
            c.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
            c.lineTo(x + rad, y + h);
            c.quadraticCurveTo(x, y + h, x, y + h - rad);
            c.lineTo(x, y + rad);
            c.quadraticCurveTo(x, y, x + rad, y);
            c.closePath();
          }

          function paintDisplayList(frame) {
            currentFrame = frame;
            const dl = frame.display_list;
            const dpr = window.devicePixelRatio || 1;
            const w = Math.max(120, Math.ceil(dl.width));
            const h = Math.max(120, Math.ceil(dl.height));
            canvas.style.width = w + 'px';
            canvas.style.height = h + 'px';
            canvas.width = Math.floor(w * dpr);
            canvas.height = Math.floor(h * dpr);
            ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

            ctx.fillStyle = dl.bg_color || '#ffffff';
            ctx.fillRect(0, 0, w, h);

            for (const cmd of dl.commands) {
              if (cmd.fill_rect) {
                const r = cmd.fill_rect;
                ctx.fillStyle = r.color;
                if (r.radius > 0) {
                  roundRectPath(ctx, r.x, r.y, r.w, r.h, r.radius);
                  ctx.fill();
                } else {
                  ctx.fillRect(r.x, r.y, r.w, r.h);
                }
              } else if (cmd.stroke_rect) {
                const r = cmd.stroke_rect;
                ctx.strokeStyle = r.color;
                ctx.lineWidth = r.line_width || 1;
                if (r.radius > 0) {
                  roundRectPath(ctx, r.x, r.y, r.w, r.h, r.radius);
                  ctx.stroke();
                } else {
                  ctx.strokeRect(r.x, r.y, r.w, r.h);
                }
              } else if (cmd.draw_line) {
                const l = cmd.draw_line;
                ctx.strokeStyle = l.color;
                ctx.lineWidth = l.line_width || 1;
                ctx.beginPath();
                ctx.moveTo(l.x1, l.y1);
                ctx.lineTo(l.x2, l.y2);
                ctx.stroke();
              } else if (cmd.draw_text) {
                const t = cmd.draw_text;
                const style = t['italic?'] ? 'italic ' : '';
                const weight = t['bold?'] ? 'bold ' : '';
                const fam = t['monospace?'] ? 'ui-monospace, monospace' : 'system-ui, -apple-system, sans-serif';
                ctx.font = `${style}${weight}${t.font_size}px ${fam}`;
                ctx.fillStyle = t.color;
                ctx.textBaseline = 'top';
                ctx.fillText(t.text, t.x, t.y + 1);
                if (t['underline?']) {
                  const tw = ctx.measureText(t.text).width;
                  ctx.strokeStyle = t.color;
                  ctx.lineWidth = 1;
                  ctx.beginPath();
                  ctx.moveTo(t.x, t.y + t.font_size + 1);
                  ctx.lineTo(t.x + tw, t.y + t.font_size + 1);
                  ctx.stroke();
                }
              }
            }

            urlInput.value = frame.url;
            document.title = (frame.title ? frame.title + ' — ' : '') + 'MoBrowse';
            btnBack.disabled = !frame['can_back?'];
            btnFwd.disabled = !frame['can_forward?'];
            const ov = frame.overflow_count > 0 ? ` | OVERFLOW: ${frame.overflow_count}` : '';
            statusRight.textContent = `[${frame.status}] ${frame.node_count} nodes · ${frame.rule_count} rules · ${frame.box_count} boxes · ${dl.commands.length} cmds${ov}`;
            statusLeft.textContent = frame.title || frame.url;
            statusLeft.className = '';
            if (inspector.classList.contains('open')) {
              loadInspect();
            }
          }

          function hideFloatingInput() {
            floatingInput.style.display = 'none';
            activeInputNodeId = null;
          }

          async function apiCall(path, bodyObj) {
            hideFloatingInput();
            statusLeft.textContent = 'Loading...';
            try {
              const res = await fetch(path, {
                method: bodyObj === null ? 'GET' : 'POST',
                headers: bodyObj === null ? {} : { 'Content-Type': 'application/json' },
                body: bodyObj === null ? undefined : JSON.stringify(bodyObj)
              });
              const data = await res.json();
              if (!res.ok) {
                statusLeft.textContent = 'Error: ' + (data.reason || JSON.stringify(data));
                statusLeft.className = 'err';
                return null;
              }
              paintDisplayList(data);
              return data;
            } catch (err) {
              statusLeft.textContent = 'Request failed: ' + err.message;
              statusLeft.className = 'err';
              return null;
            }
          }

          async function loadInspect() {
            const res = await fetch('/api/inspect');
            if (!res.ok) return;
            currentInspect = await res.json();
            renderInspectorTab();
          }

          function renderInspectorTab() {
            if (!currentInspect) return;
            if (activeTab === 'dom') {
              inspBody.textContent = currentInspect.dom_outline;
            } else if (activeTab === 'layout') {
              inspBody.textContent = 'Horizontal overflows: ' + currentInspect.overflow_count + '\n\n' + currentInspect.layout_outline;
            } else if (activeTab === 'links') {
              const ls = currentInspect.links.map((l, i) => `[${i+1}] ${l.label}\n    ${l.href}`).join('\n');
              const fs = currentInspect.forms.map(f => `Form #${f.form_id} ${f.method} ${f.action} (${f.controls.length} controls)`).join('\n');
              inspBody.textContent = '=== LINKS ===\n' + (ls || '(none)') + '\n\n=== FORMS ===\n' + (fs || '(none)');
            } else {
              inspBody.textContent = JSON.stringify(currentFrame ? currentFrame.display_list.commands.slice(0, 120) : [], null, 2);
            }
          }

          function hitAt(x, y) {
            if (!currentFrame) return null;
            const hrs = currentFrame.display_list.hit_regions || [];
            for (let i = hrs.length - 1; i >= 0; i--) {
              const h = hrs[i];
              if (x >= h.x && x <= h.x + h.w && y >= h.y && y <= h.y + h.h) return h;
            }
            return null;
          }

          canvas.addEventListener('mousemove', (e) => {
            const rect = canvas.getBoundingClientRect();
            const x = e.clientX - rect.left;
            const y = e.clientY - rect.top;
            const hit = hitAt(x, y);
            if (!hit) {
              canvas.style.cursor = 'default';
              statusLeft.textContent = currentFrame ? (currentFrame.title || currentFrame.url) : 'Ready';
              return;
            }
            if (hit.kind.hit_link) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Link -> ' + hit.kind.hit_link.href;
            } else if (hit.kind.hit_submit) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Submit: ' + hit.label;
            } else if (hit.kind.hit_checkbox) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Toggle: ' + hit.label;
            } else if (hit.kind.hit_input) {
              canvas.style.cursor = 'text';
              statusLeft.textContent = 'Input: ' + (hit.label || hit.kind.hit_input.input_type);
            }
          });

          canvas.addEventListener('click', async (e) => {
            const rect = canvas.getBoundingClientRect();
            const x = e.clientX - rect.left;
            const y = e.clientY - rect.top;
            const hit = hitAt(x, y);
            if (hit && hit.kind.hit_input) {
              const inp = hit.kind.hit_input;
              activeInputNodeId = hit.node_id;
              activeFormNodeId = null;
              for (const other of currentFrame.display_list.hit_regions) {
                if (other.kind.hit_submit) { activeFormNodeId = other.kind.hit_submit.form_node_id; break; }
              }
              floatingInput.style.left = hit.x + 'px';
              floatingInput.style.top = hit.y + 'px';
              floatingInput.style.width = hit.w + 'px';
              floatingInput.style.height = hit.h + 'px';
              floatingInput.type = inp.input_type === 'password' ? 'password' : 'text';
              floatingInput.value = inp.value || '';
              floatingInput.placeholder = inp.placeholder || '';
              floatingInput.style.display = 'block';
              floatingInput.focus();
              return;
            }
            if (!hit) { hideFloatingInput(); return; }
            await apiCall('/api/click', { x, y });
          });

          floatingInput.addEventListener('input', async () => {
            if (activeInputNodeId === null) return;
            const res = await fetch('/api/input', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ node_id: activeInputNodeId, value: floatingInput.value })
            });
            if (res.ok) {
              const frame = await res.json();
              currentFrame = frame;
            }
          });

          floatingInput.addEventListener('keydown', async (e) => {
            if (e.key === 'Enter' && activeFormNodeId !== null) {
              e.preventDefault();
              await apiCall('/api/submit', { form_node_id: activeFormNodeId });
            } else if (e.key === 'Escape') {
              hideFloatingInput();
            }
          });

          document.getElementById('nav-form').addEventListener('submit', (e) => {
            e.preventDefault();
            apiCall('/api/navigate', { url: urlInput.value });
          });

          btnBack.addEventListener('click', () => apiCall('/api/back', {}));
          btnFwd.addEventListener('click', () => apiCall('/api/forward', {}));
          document.getElementById('btn-reload').addEventListener('click', () => apiCall('/api/reload', {}));

          document.querySelectorAll('[data-url]').forEach((b) => {
            b.addEventListener('click', () => apiCall('/api/navigate', { url: b.dataset.url }));
          });

          document.querySelectorAll('[data-w]').forEach((b) => {
            b.addEventListener('click', () => {
              document.querySelectorAll('[data-w]').forEach((x) => x.classList.remove('active'));
              b.classList.add('active');
              apiCall('/api/resize', { width: Number(b.dataset.w), height: Number(b.dataset.h) });
            });
          });

          document.getElementById('btn-inspector').addEventListener('click', (e) => {
            inspector.classList.toggle('open');
            e.target.classList.toggle('active');
            if (inspector.classList.contains('open')) loadInspect();
          });

          document.querySelectorAll('.insp-tab').forEach((t) => {
            t.addEventListener('click', () => {
              document.querySelectorAll('.insp-tab').forEach((x) => x.classList.remove('active'));
              t.classList.add('active');
              activeTab = t.dataset.tab;
              renderInspectorTab();
            });
          });

          apiCall('/api/state', null);
        </script>
      </body>
    </html>
    """
end
