## Thin zero-dependency Canvas viewer HTML for MoBrowse v0.8.
## Renders ONLY MoBrowse's computed DisplayList commands — untrusted website HTML/CSS/JS never enters the host browser DOM.
module Ui
expose viewer_html

## Returns the standalone multi-tab Canvas viewer + DevTools Inspector web page.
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
          .tab-bar { display: flex; align-items: center; gap: 6px; padding: 6px 12px 0 12px; background: #020617; border-bottom: 1px solid #1e293b; overflow-x: auto; }
          .tab-item { display: inline-flex; align-items: center; gap: 6px; padding: 6px 10px; border-radius: 6px 6px 0 0; font-size: 12px; background: #0f172a; color: #94a3b8; border: 1px solid #1e293b; border-bottom: none; cursor: pointer; max-width: 210px; }
          .tab-item.active { background: #1e293b; color: #f8fafc; border-color: #334155; font-weight: 600; }
          .tab-title { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
          .tab-close { background: none; border: none; color: #64748b; cursor: pointer; padding: 0 2px; font-size: 13px; line-height: 1; }
          .tab-close:hover { color: #f87171; }
          .tab-new { background: #0f172a; color: #38bdf8; border: 1px solid #1e293b; border-radius: 6px; padding: 3px 9px; font-size: 14px; font-weight: 700; cursor: pointer; margin-bottom: 4px; }
          .tab-new:hover { background: #1e293b; }
          .chrome { display: flex; align-items: center; gap: 8px; padding: 8px 14px; background: #0f172a; border-bottom: 1px solid #1e293b; flex-wrap: wrap; }
          .brand { font-weight: 700; color: #38bdf8; letter-spacing: -0.02em; margin-right: 4px; font-size: 15px; }
          .btn { background: #1e293b; color: #e2e8f0; border: 1px solid #334155; border-radius: 6px; padding: 6px 10px; font-size: 13px; cursor: pointer; }
          .btn:hover:not(:disabled) { background: #334155; }
          .btn:disabled { opacity: 0.4; cursor: default; }
          .btn.active { background: #0284c7; border-color: #38bdf8; color: #ffffff; }
          .btn.pick-on { background: #b45309; border-color: #f59e0b; color: #ffffff; }
          .url-form { flex: 1; min-width: 220px; display: flex; gap: 6px; }
          .url-input { flex: 1; background: #020617; color: #f8fafc; border: 1px solid #334155; border-radius: 6px; padding: 6px 10px; font-size: 13px; font-family: ui-monospace, monospace; }
          .url-input:focus { outline: none; border-color: #38bdf8; }
          .presets { display: flex; gap: 4px; align-items: center; }
          .main { flex: 1; display: flex; min-height: 0; }
          .viewport-wrap { flex: 1; overflow: auto; background: #1e293b; padding: 18px; display: flex; justify-content: center; align-items: flex-start; position: relative; }
          .canvas-stage { position: relative; background: #ffffff; box-shadow: 0 20px 50px rgba(0,0,0,0.45); border-radius: 4px; }
          canvas { display: block; border-radius: 4px; }
          .floating-input { position: absolute; z-index: 20; font-size: 14px; padding: 4px 8px; border: 2px solid #0284c7; border-radius: 4px; background: #ffffff; color: #0f172a; outline: none; display: none; }
          .inspector { width: 410px; background: #0f172a; border-left: 1px solid #1e293b; display: none; flex-direction: column; min-height: 0; }
          .inspector.open { display: flex; }
          .insp-tabs { display: flex; border-bottom: 1px solid #1e293b; overflow-x: auto; }
          .insp-tab { flex: 1; padding: 8px 6px; font-size: 12px; font-weight: 600; background: none; border: none; color: #94a3b8; cursor: pointer; white-space: nowrap; }
          .insp-tab.active { color: #38bdf8; border-bottom: 2px solid #38bdf8; }
          .insp-body { flex: 1; overflow: auto; padding: 12px; font-family: ui-monospace, monospace; font-size: 12px; white-space: pre-wrap; word-break: break-word; color: #cbd5e1; }
          .console-bar { display: none; gap: 6px; padding: 8px 10px; border-bottom: 1px solid #1e293b; background: #020617; }
          .console-bar.open { display: flex; }
          .console-input { flex: 1; background: #0f172a; color: #f8fafc; border: 1px solid #334155; border-radius: 5px; padding: 5px 8px; font-family: ui-monospace, monospace; font-size: 12px; outline: none; }
          .console-input:focus { border-color: #38bdf8; }
          .status-bar { display: flex; justify-content: space-between; gap: 12px; padding: 5px 14px; background: #020617; border-top: 1px solid #1e293b; font-size: 12px; color: #94a3b8; font-family: ui-monospace, monospace; }
          .find-bar { display: none; align-items: center; gap: 8px; padding: 6px 14px; background: #0f172a; border-bottom: 1px solid #1e293b; font-size: 12px; }
          .find-bar.open { display: flex; }
          .find-input { width: 220px; background: #020617; color: #f8fafc; border: 1px solid #334155; border-radius: 5px; padding: 4px 8px; font-size: 12px; font-family: ui-monospace, monospace; }
          .find-input:focus { outline: none; border-color: #38bdf8; }
          .find-count { color: #94a3b8; font-family: ui-monospace, monospace; min-width: 72px; }
          .err { color: #fca5a5; }
        </style>
      </head>
      <body>
        <div class="tab-bar" id="tab-bar"></div>
        <div class="chrome">
          <span class="brand">MoBrowse 0.8</span>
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
          <button class="btn" id="btn-find" title="Find in page (Ctrl+F)">Find</button>
          <button class="btn" id="btn-pick" title="Pick element on canvas">Pick</button>
          <button class="btn" id="btn-inspector">Inspector</button>
          <a class="btn" id="btn-svg" href="/api/svg" download="mobrowse-page.svg" style="text-decoration:none">SVG</a>
          <a class="btn" id="btn-png" href="/api/screenshot" download="mobrowse-page.png" style="text-decoration:none">PNG</a>
        </div>
        <div class="find-bar" id="find-bar">
          <span style="color:#94a3b8">Find:</span>
          <input class="find-input" id="find-input" type="text" placeholder="Text in page..." spellcheck="false" />
          <span class="find-count" id="find-count">0 / 0</span>
          <button class="btn" id="find-prev" type="button">&uarr;</button>
          <button class="btn" id="find-next" type="button">&darr;</button>
          <button class="btn" id="find-close" type="button">&times;</button>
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
              <button class="insp-tab" data-tab="element">Element</button>
              <button class="insp-tab" data-tab="layout">Layout</button>
              <button class="insp-tab" data-tab="network">Network</button>
              <button class="insp-tab" data-tab="links">Links</button>
              <button class="insp-tab" data-tab="console">Console</button>
              <button class="insp-tab" data-tab="cmds">DisplayList</button>
            </div>
            <form class="console-bar" id="console-form">
              <input class="console-input" id="console-input" type="text" placeholder="JS: document.title" autocomplete="off" spellcheck="false" />
              <button class="btn primary" type="submit">Run</button>
            </form>
            <div class="insp-body" id="insp-body">Open Inspector or click Pick to inspect MoBrowse internals.</div>
          </aside>
        </div>
        <div class="status-bar">
          <span id="status-left">Ready — pure-Mo Multi-Tab Canvas DisplayList &amp; Raster PNG engine</span>
          <span id="status-right"></span>
        </div>
        <script>
          const canvas = document.getElementById('page-canvas');
          const ctx = canvas.getContext('2d');
          const tabBar = document.getElementById('tab-bar');
          const urlInput = document.getElementById('url-input');
          const btnBack = document.getElementById('btn-back');
          const btnFwd = document.getElementById('btn-fwd');
          const btnPick = document.getElementById('btn-pick');
          const btnInspector = document.getElementById('btn-inspector');
          const statusLeft = document.getElementById('status-left');
          const statusRight = document.getElementById('status-right');
          const inspector = document.getElementById('inspector');
          const inspBody = document.getElementById('insp-body');
          const consoleForm = document.getElementById('console-form');
          const consoleInput = document.getElementById('console-input');
          const consoleHistory = [];
          const floatingInput = document.getElementById('floating-input');
          const viewportWrap = document.getElementById('viewport-wrap');
          const btnFind = document.getElementById('btn-find');
          const findBar = document.getElementById('find-bar');
          const findInput = document.getElementById('find-input');
          const findCount = document.getElementById('find-count');

          let currentFrame = null;
          let currentInspect = null;
          let pickedNode = null;
          let pickMode = false;
          let activeTab = 'dom';
          let activeInputNodeId = null;
          let activeFormNodeId = null;
          let hydrateAttempts = 0;
          let hydrateInFlight = false;
          let hydrateKey = '';
          let lastScrollKey = '';
          let findQuery = '';
          let findMatches = [];
          let findIdx = 0;
          const imgCache = new Map();

          function getOffscreenRgbaCanvas(imgW, imgH, rgbaB64) {
            const key = `${imgW}x${imgH}:${rgbaB64}`;
            if (imgCache.has(key)) return imgCache.get(key);
            const bin = atob(rgbaB64);
            const arr = new Uint8ClampedArray(imgW * imgH * 4);
            const n = Math.min(arr.length, bin.length);
            for (let i = 0; i < n; i++) arr[i] = bin.charCodeAt(i);
            const off = document.createElement('canvas');
            off.width = imgW;
            off.height = imgH;
            off.getContext('2d').putImageData(new ImageData(arr, imgW, imgH), 0, 0);
            if (imgCache.size > 64) imgCache.clear();
            imgCache.set(key, off);
            return off;
          }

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

          function renderTabBar(frame) {
            tabBar.innerHTML = '';
            const tabs = frame.tabs || [];
            for (const t of tabs) {
              const item = document.createElement('div');
              item.className = 'tab-item' + (t['active?'] ? ' active' : '');
              item.title = t.url || t.title;
              const titleSpan = document.createElement('span');
              titleSpan.className = 'tab-title';
              titleSpan.textContent = t.title || t.url || t.id;
              item.appendChild(titleSpan);
              const closeBtn = document.createElement('button');
              closeBtn.className = 'tab-close';
              closeBtn.type = 'button';
              closeBtn.textContent = '×';
              closeBtn.title = 'Close tab';
              closeBtn.addEventListener('click', (e) => {
                e.stopPropagation();
                pickedNode = null;
                apiCall('/api/tabs/close', { id: t.id });
              });
              item.appendChild(closeBtn);
              item.addEventListener('click', () => {
                if (t['active?']) return;
                pickedNode = null;
                apiCall('/api/tabs/switch', { id: t.id });
              });
              tabBar.appendChild(item);
            }
            const addBtn = document.createElement('button');
            addBtn.className = 'tab-new';
            addBtn.type = 'button';
            addBtn.textContent = '+';
            addBtn.title = 'New tab';
            addBtn.addEventListener('click', () => {
              pickedNode = null;
              apiCall('/api/tabs/new', { url: null });
            });
            tabBar.appendChild(addBtn);
          }

          function computeFindMatches() {
            findMatches = [];
            const q = (findQuery || '').trim().toLowerCase();
            if (!q || !currentFrame) {
              findCount.textContent = '0 / 0';
              return;
            }
            ctx.save();
            for (const cmd of currentFrame.display_list.commands) {
              if (!cmd.draw_text) continue;
              const t = cmd.draw_text;
              const hay = (t.text || '').toLowerCase();
              let pos = hay.indexOf(q);
              if (pos < 0) continue;
              const style = t['italic?'] ? 'italic ' : '';
              const weight = t['bold?'] ? 'bold ' : '';
              const fam = t['monospace?'] ? 'ui-monospace, monospace' : 'system-ui, -apple-system, sans-serif';
              ctx.font = `${style}${weight}${t.font_size}px ${fam}`;
              while (pos >= 0) {
                const preW = pos > 0 ? ctx.measureText(t.text.slice(0, pos)).width : 0;
                const matW = Math.max(6, ctx.measureText(t.text.slice(pos, pos + q.length)).width);
                findMatches.push({ x: t.x + preW, y: t.y, w: matW, h: t.font_size * 1.3 });
                pos = hay.indexOf(q, pos + q.length);
              }
            }
            ctx.restore();
            if (findMatches.length === 0) {
              findIdx = 0;
              findCount.textContent = '0 / 0';
            } else {
              if (findIdx >= findMatches.length) findIdx = 0;
              findCount.textContent = `${findIdx + 1} / ${findMatches.length}`;
            }
          }

          function drawFindHighlights() {
            if (!findMatches.length) return;
            ctx.save();
            for (let i = 0; i < findMatches.length; i++) {
              const m = findMatches[i];
              if (i === findIdx) {
                ctx.fillStyle = 'rgba(249, 115, 22, 0.45)';
                ctx.fillRect(m.x - 1, m.y, m.w + 2, m.h);
                ctx.strokeStyle = '#ea580c';
                ctx.lineWidth = 1.5;
                ctx.strokeRect(m.x - 1, m.y, m.w + 2, m.h);
              } else {
                ctx.fillStyle = 'rgba(250, 204, 21, 0.38)';
                ctx.fillRect(m.x - 1, m.y, m.w + 2, m.h);
              }
            }
            ctx.restore();
          }

          function stepFind(delta) {
            if (!findMatches.length) return;
            findIdx = (findIdx + delta + findMatches.length) % findMatches.length;
            if (currentFrame) paintDisplayList(currentFrame);
            const m = findMatches[findIdx];
            if (m) {
              viewportWrap.scrollTo({ top: Math.max(0, m.y - 140), behavior: 'smooth' });
            }
          }

          function drawPickedOverlay() {
            if (!pickedNode || !pickedNode['found?']) return;
            const mb = pickedNode.margin_box;
            const bb = pickedNode.border_box;
            const cb = pickedNode.content_box;
            ctx.save();
            ctx.fillStyle = 'rgba(245, 158, 11, 0.22)';
            ctx.fillRect(mb.x, mb.y, mb.w, mb.h);
            ctx.fillStyle = 'rgba(16, 185, 129, 0.22)';
            ctx.fillRect(bb.x, bb.y, bb.w, bb.h);
            ctx.fillStyle = 'rgba(56, 189, 248, 0.28)';
            ctx.fillRect(cb.x, cb.y, cb.w, cb.h);
            ctx.strokeStyle = '#0284c7';
            ctx.lineWidth = 1.5;
            ctx.setLineDash([4, 2]);
            ctx.strokeRect(bb.x, bb.y, bb.w, bb.h);
            ctx.restore();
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

            let saveDepth = 0;
            for (const cmd of dl.commands) {
              if (cmd === 'pop_clip' || (cmd && cmd.pop_clip !== undefined)) {
                if (saveDepth > 0) {
                  ctx.restore();
                  saveDepth--;
                }
              } else if (cmd === 'pop_opacity' || (cmd && cmd.pop_opacity !== undefined)) {
                if (saveDepth > 0) {
                  ctx.restore();
                  saveDepth--;
                }
              } else if (cmd.push_opacity) {
                const o = cmd.push_opacity;
                ctx.save();
                ctx.globalAlpha = ctx.globalAlpha * Math.max(0, Math.min(1, Number(o.alpha ?? 1)));
                saveDepth++;
              } else if (cmd.push_clip) {
                const c = cmd.push_clip;
                ctx.save();
                roundRectPath(ctx, c.x, c.y, c.w, c.h, c.radius || 0);
                ctx.clip();
                saveDepth++;
              } else if (cmd.box_shadow) {
                const s = cmd.box_shadow;
                ctx.save();
                ctx.shadowColor = s.color;
                ctx.shadowBlur = s.blur || 0;
                ctx.shadowOffsetX = s.dx || 0;
                ctx.shadowOffsetY = s.dy || 0;
                ctx.fillStyle = s.color;
                roundRectPath(ctx, s.x, s.y, s.w, s.h, s.radius || 0);
                ctx.fill();
                ctx.restore();
              } else if (cmd.fill_rect) {
                const r = cmd.fill_rect;
                ctx.fillStyle = r.color;
                if (r.radius > 0) {
                  roundRectPath(ctx, r.x, r.y, r.w, r.h, r.radius);
                  ctx.fill();
                } else {
                  ctx.fillRect(r.x, r.y, r.w, r.h);
                }
              } else if (cmd.fill_linear_gradient) {
                const g = cmd.fill_linear_gradient;
                const rad = ((Number(g.angle_deg ?? 180) - 90) * Math.PI) / 180;
                const dx = Math.cos(rad);
                const dy = Math.sin(rad);
                const cx = g.x + g.w / 2;
                const cy = g.y + g.h / 2;
                const half = (Math.abs(g.w * dx) + Math.abs(g.h * dy)) / 2 || 1;
                const lg = ctx.createLinearGradient(
                  cx - dx * half,
                  cy - dy * half,
                  cx + dx * half,
                  cy + dy * half
                );
                for (const st of (g.stops || [])) {
                  const pos = Array.isArray(st) ? st[0] : st.pos;
                  const col = Array.isArray(st) ? st[1] : st.color;
                  lg.addColorStop(Math.max(0, Math.min(1, Number(pos ?? 0))), col);
                }
                ctx.fillStyle = lg;
                if ((g.radius || 0) > 0) {
                  roundRectPath(ctx, g.x, g.y, g.w, g.h, g.radius);
                  ctx.fill();
                } else {
                  ctx.fillRect(g.x, g.y, g.w, g.h);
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
              } else if (cmd.fill_circle) {
                const c = cmd.fill_circle;
                ctx.fillStyle = c.color;
                ctx.beginPath();
                ctx.arc(c.cx, c.cy, Math.max(0, c.r), 0, Math.PI * 2);
                ctx.fill();
              } else if (cmd.stroke_circle) {
                const c = cmd.stroke_circle;
                ctx.strokeStyle = c.color;
                ctx.lineWidth = c.line_width || 1;
                ctx.beginPath();
                ctx.arc(c.cx, c.cy, Math.max(0, c.r), 0, Math.PI * 2);
                ctx.stroke();
              } else if (cmd.draw_polyline) {
                const p = cmd.draw_polyline;
                if (p.points && p.points.length >= 2) {
                  ctx.beginPath();
                  ctx.moveTo(p.points[0][0], p.points[0][1]);
                  for (let i = 1; i < p.points.length; i++) {
                    ctx.lineTo(p.points[i][0], p.points[i][1]);
                  }
                  if (p['closed?']) ctx.closePath();
                  if (p.fill_color) {
                    ctx.fillStyle = p.fill_color;
                    ctx.fill();
                  }
                  if (p.stroke_color) {
                    ctx.strokeStyle = p.stroke_color;
                    ctx.lineWidth = p.line_width || 1;
                    ctx.stroke();
                  }
                }
              } else if (cmd.draw_image) {
                const im = cmd.draw_image;
                try {
                  const off = getOffscreenRgbaCanvas(im.img_w, im.img_h, im.rgba_b64);
                  ctx.drawImage(off, im.x, im.y, im.w, im.h);
                } catch (_err) {
                  ctx.fillStyle = '#f1f5f9';
                  ctx.fillRect(im.x, im.y, im.w, im.h);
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
            while (saveDepth > 0) {
              ctx.restore();
              saveDepth--;
            }

            computeFindMatches();
            drawFindHighlights();
            drawPickedOverlay();
            renderTabBar(frame);
            urlInput.value = frame.url;
            document.title = (frame.title ? frame.title + ' — ' : '') + 'MoBrowse';
            btnBack.disabled = !frame['can_back?'];
            btnFwd.disabled = !frame['can_forward?'];
            const ov = frame.overflow_count > 0 ? ` | OVERFLOW: ${frame.overflow_count}` : '';
            const ns = frame.network_stats || {};
            const netTag = ns.content_encoding ? ` · ${ns.content_encoding} ${ns.wire_bytes}/${ns.decoded_bytes}B` : '';
            const cacheTag = ns.cache_hits > 0 ? ` · ${ns.cache_hits} cached` : '';
            const pendCss = (frame.pending_stylesheets || 0) > 0 ? ` · loading ${frame.pending_stylesheets} css...` : '';
            const pendImg = frame.pending_images > 0 ? ` · loading ${frame.pending_images} img...` : '';
            statusRight.textContent = `[${frame.status}] ${frame.node_count} nodes · ${frame.rule_count} rules · ${frame.box_count} boxes · ${dl.commands.length} cmds${netTag}${cacheTag}${pendCss}${pendImg}${ov}`;
            statusLeft.textContent = frame.title || frame.url;
            statusLeft.className = '';
            const sKey = `${frame.active_tab_id}::${frame.url}`;
            if (sKey !== lastScrollKey) {
              lastScrollKey = sKey;
              if ((frame.scroll_y || 0) > 0) {
                viewportWrap.scrollTo({ top: Math.max(0, frame.scroll_y - 16), behavior: 'smooth' });
              }
            }
            if (inspector.classList.contains('open')) {
              loadInspect();
            }
            const nextEndpoint = (frame.pending_stylesheets || 0) > 0
              ? '/api/load_stylesheets'
              : (frame.pending_images > 0 ? '/api/load_images' : null);
            if (nextEndpoint && !hydrateInFlight && hydrateAttempts < 20) {
              const hKey = `${frame.active_tab_id}::${frame.url}`;
              if (hydrateKey !== hKey) {
                hydrateKey = hKey;
                hydrateAttempts = 0;
              }
              hydrateAttempts += 1;
              hydrateInFlight = true;
              fetch(nextEndpoint, { method: 'POST' })
                .then((r) => (r.ok ? r.json() : null))
                .then((nextFrame) => {
                  hydrateInFlight = false;
                  if (nextFrame && currentFrame && nextFrame.active_tab_id === currentFrame.active_tab_id && nextFrame.url === currentFrame.url) {
                    paintDisplayList(nextFrame);
                  }
                })
                .catch(() => {
                  hydrateInFlight = false;
                });
            }
          }

          function hideFloatingInput() {
            floatingInput.style.display = 'none';
            activeInputNodeId = null;
          }

          async function apiCall(path, bodyObj) {
            hideFloatingInput();
            hydrateAttempts = 0;
            hydrateInFlight = false;
            hydrateKey = '';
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

          function selectInspectorTab(tabName) {
            activeTab = tabName;
            document.querySelectorAll('.insp-tab').forEach((x) => {
              x.classList.toggle('active', x.dataset.tab === tabName);
            });
            inspector.classList.add('open');
            btnInspector.classList.add('active');
            renderInspectorTab();
          }

          function fmtRect(r) {
            return `x=${Math.round(r.x)} y=${Math.round(r.y)} w=${Math.round(r.w)} h=${Math.round(r.h)}`;
          }

          function renderInspectorTab() {
            consoleForm.classList.toggle('open', activeTab === 'console');
            if (activeTab === 'console') {
              const logs = (currentFrame && currentFrame.console_logs) ? currentFrame.console_logs : [];
              const errs = (currentFrame && currentFrame.script_errors) ? currentFrame.script_errors : [];
              const sections = [];
              if (logs.length) sections.push('=== CONSOLE LOGS ===\n' + logs.join('\n'));
              if (errs.length) sections.push('=== SCRIPT ERRORS ===\n' + errs.join('\n'));
              if (consoleHistory.length) sections.push('=== EVAL HISTORY ===\n' + consoleHistory.join('\n'));
              inspBody.textContent = sections.length ? sections.join('\n\n') : 'No console output yet. Enter JavaScript above and click Run.';
              return;
            }
            if (activeTab === 'element') {
              if (!pickedNode || !pickedNode['found?']) {
                inspBody.textContent = 'Enable Pick mode and click any element on the canvas to inspect its box model and computed styles.';
                return;
              }
              const cls = pickedNode.classes.length ? '.' + pickedNode.classes.join('.') : '';
              const idS = pickedNode.id_attr ? '#' + pickedNode.id_attr : '';
              const attrsS = pickedNode.attrs.map((a) => `  ${a[0]}="${a[1]}"`).join('\n');
              const cpropsS = (pickedNode.custom_props || []).map((kv) => `  ${kv[0]}: ${kv[1]}`).join('\n');
              inspBody.textContent =
                `<${pickedNode.tag}${idS}${cls}> (node #${pickedNode.node_id})\n` +
                (pickedNode.text_preview ? `Text: "${pickedNode.text_preview}"\n\n` : '\n') +
                `=== BOX MODEL ===\n` +
                `content: ${fmtRect(pickedNode.content_box)}\n` +
                `padding: ${fmtRect(pickedNode.padding_box)}\n` +
                `border:  ${fmtRect(pickedNode.border_box)}\n` +
                `margin:  ${fmtRect(pickedNode.margin_box)}\n\n` +
                `=== COMPUTED STYLE ===\n` +
                `display: ${pickedNode.display}\n` +
                `position: ${pickedNode.position} (z-index: ${pickedNode.z_index})\n` +
                `color: ${pickedNode.color} | bg: ${pickedNode.background}\n` +
                `font-size: ${pickedNode.font_size}px | overflow-hidden: ${pickedNode['overflow_hidden?']}\n` +
                (pickedNode.flex_summary ? `flex: ${pickedNode.flex_summary}\n` : '') +
                (pickedNode.grid_summary ? `grid: ${pickedNode.grid_summary}\n` : '') +
                (attrsS ? `\n=== ATTRIBUTES ===\n${attrsS}\n` : '') +
                (cpropsS ? `\n=== CUSTOM PROPERTIES ===\n${cpropsS}\n` : '');
              return;
            }
            if (activeTab === 'network') {
              if (!currentFrame) { inspBody.textContent = 'No frame loaded.'; return; }
              const ns = currentFrame.network_stats || {};
              const ratio = ns.decoded_bytes > 0 ? Math.round((100 * ns.wire_bytes) / ns.decoded_bytes) + '%' : '100%';
              const broken = (currentFrame.broken_assets || []).join('\n  ');
              inspBody.textContent =
                `=== DOCUMENT ===\n` +
                `URL: ${currentFrame.url}\n` +
                `Status: ${currentFrame.status}\n` +
                `Content-Encoding: ${ns.content_encoding || 'identity'}\n` +
                `Wire bytes: ${ns.wire_bytes || 0} B\n` +
                `Decoded bytes: ${ns.decoded_bytes || 0} B (${ratio} of decoded)\n\n` +
                `=== SUBRESOURCES ===\n` +
                `Stylesheets loaded: ${ns.stylesheet_count || 0}\n` +
                `Images decoded (PNG/JPEG/SVG): ${ns.image_count || 0}\n` +
                `SQLite cache hits: ${ns.cache_hits || 0}\n` +
                `Broken / failed assets: ${(currentFrame.broken_assets || []).length}` +
                (broken ? `\n  ${broken}` : '');
              return;
            }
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
            if (pickMode) {
              canvas.style.cursor = 'crosshair';
              statusLeft.textContent = `Pick element at (${Math.round(x)}, ${Math.round(y)})`;
              return;
            }
            const hit = hitAt(x, y);
            if (!hit) {
              canvas.style.cursor = 'default';
              statusLeft.textContent = currentFrame ? (currentFrame.title || currentFrame.url) : 'Ready';
              return;
            }
            if (hit.kind.hit_link) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Link -> ' + hit.kind.hit_link.href;
            } else if (hit.kind.hit_toggle_details) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = (hit.kind.hit_toggle_details['open?'] ? 'Collapse: ' : 'Expand: ') + hit.label;
            } else if (hit.kind.hit_submit) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Submit: ' + hit.label;
            } else if (hit.kind.hit_button) {
              canvas.style.cursor = 'pointer';
              statusLeft.textContent = 'Button: ' + (hit.label || hit.kind.hit_button.name || 'button');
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
            if (pickMode) {
              const res = await fetch('/api/inspect_at', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ x, y })
              });
              if (res.ok) {
                pickedNode = await res.json();
                if (currentFrame) paintDisplayList(currentFrame);
                selectInspectorTab('element');
              }
              return;
            }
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
            pickedNode = null;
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
            pickedNode = null;
            apiCall('/api/navigate', { url: urlInput.value });
          });

          btnBack.addEventListener('click', () => { pickedNode = null; apiCall('/api/back', {}); });
          btnFwd.addEventListener('click', () => { pickedNode = null; apiCall('/api/forward', {}); });
          document.getElementById('btn-reload').addEventListener('click', () => {
            pickedNode = null;
            hydrateAttempts = 0;
            hydrateInFlight = false;
            hydrateKey = '';
            apiCall('/api/reload', {});
          });

          document.querySelectorAll('[data-url]').forEach((b) => {
            b.addEventListener('click', () => { pickedNode = null; apiCall('/api/navigate', { url: b.dataset.url }); });
          });

          document.querySelectorAll('[data-w]').forEach((b) => {
            b.addEventListener('click', () => {
              document.querySelectorAll('[data-w]').forEach((x) => x.classList.remove('active'));
              b.classList.add('active');
              apiCall('/api/resize', { width: Number(b.dataset.w), height: Number(b.dataset.h) });
            });
          });

          btnPick.addEventListener('click', () => {
            pickMode = !pickMode;
            btnPick.classList.toggle('pick-on', pickMode);
            if (!pickMode) {
              pickedNode = null;
              if (currentFrame) paintDisplayList(currentFrame);
            }
          });

          btnInspector.addEventListener('click', (e) => {
            inspector.classList.toggle('open');
            e.target.classList.toggle('active');
            if (inspector.classList.contains('open')) loadInspect();
          });

          document.querySelectorAll('.insp-tab').forEach((t) => {
            t.addEventListener('click', () => selectInspectorTab(t.dataset.tab));
          });

          consoleForm.addEventListener('submit', async (e) => {
            e.preventDefault();
            const code = (consoleInput.value || '').trim();
            if (!code) return;
            try {
              const res = await fetch('/api/eval', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ code })
              });
              const data = await res.json();
              if (!res.ok) {
                consoleHistory.push('> ' + code + '\n! ' + (data.reason || JSON.stringify(data)));
                renderInspectorTab();
                return;
              }
              if (data.error) {
                consoleHistory.push('> ' + code + '\n! ' + data.error);
              } else {
                consoleHistory.push('> ' + code + '\n< ' + (data.result ?? 'undefined'));
              }
              if (data.frame) {
                paintDisplayList(data.frame);
              }
              consoleInput.value = '';
              renderInspectorTab();
            } catch (err) {
              consoleHistory.push('> ' + code + '\n! ' + err.message);
              renderInspectorTab();
            }
          });

          btnFind.addEventListener('click', () => {
            findBar.classList.add('open');
            btnFind.classList.add('active');
            findInput.focus();
            findInput.select();
          });

          findInput.addEventListener('input', () => {
            findQuery = findInput.value;
            findIdx = 0;
            if (currentFrame) paintDisplayList(currentFrame);
            if (findMatches.length) {
              viewportWrap.scrollTo({ top: Math.max(0, findMatches[0].y - 140), behavior: 'smooth' });
            }
          });

          findInput.addEventListener('keydown', (e) => {
            if (e.key === 'Enter') {
              e.preventDefault();
              stepFind(e.shiftKey ? -1 : 1);
            } else if (e.key === 'Escape') {
              e.preventDefault();
              findBar.classList.remove('open');
              btnFind.classList.remove('active');
              findQuery = '';
              findMatches = [];
              if (currentFrame) paintDisplayList(currentFrame);
            }
          });

          document.getElementById('find-prev').addEventListener('click', () => stepFind(-1));
          document.getElementById('find-next').addEventListener('click', () => stepFind(1));
          document.getElementById('find-close').addEventListener('click', () => {
            findBar.classList.remove('open');
            btnFind.classList.remove('active');
            findQuery = '';
            findMatches = [];
            if (currentFrame) paintDisplayList(currentFrame);
          });

          window.addEventListener('keydown', (e) => {
            if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'l') {
              e.preventDefault();
              urlInput.focus();
              urlInput.select();
            } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'f') {
              e.preventDefault();
              findBar.classList.add('open');
              btnFind.classList.add('active');
              findInput.focus();
              findInput.select();
            }
          });

          apiCall('/api/state', null);
        </script>
      </body>
    </html>
    """
end
