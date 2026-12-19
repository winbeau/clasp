// Clasp 落地页脚本：首屏那块屏幕是用 HTML 按应用的交互复刻的——剪贴板历史面板、
// 智能框选（吸附窗口和元素）、贴图、文字识别、录屏控制条。内容全部是演示用的假数据。
(() => {
'use strict';
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];

// ---------------------------------------------------------------- 文案
const ZH = {
  download: '下载', downloadMac: '下载 macOS 版',
  title: '复制、截取、贴住。',
  lede: '剪贴板历史、截图、贴图和录屏，收进菜单栏里的一枚回形针。',
  'chip.clip': '剪贴板历史', 'chip.shot': '智能框选截图', 'chip.pin': '贴到桌面', 'chip.ocr': '本机文字识别', 'chip.rec': '框选录屏',
  'mb.app': '备忘录', 'mb.file': '文件', 'mb.edit': '编辑', 'mb.view': '显示', 'mb.window': '窗口',
  'w.notes': '备忘录', 'w.preview': '预览 — dunes.png',
  'doc.h': '发版清单', 'doc.1': '周五上线剪贴板面板。', 'doc.2': '按 ⌘1 截图，再按 ⌘T 贴到桌面。', 'doc.3': '2026 年预算：¥128,400，已批准。',
  'todo.1': '窗口智能框选', 'todo.2': '文字识别，完全离线', 'todo.3': '录一段演示视频',
  cap: 'dunes.png — 2880 × 1800 — Display P3',
  'hist.search': '搜索剪贴板历史', 'hist.all': '全部', 'hist.text': '文本', 'hist.image': '图片',
  'hist.hint': '↩ 粘贴 · ⌘T 贴到桌面 · ⌘P 置顶 · ⌘⌫ 删除',
  'rec.stop': '停止',
  's.history': '剪贴板历史', 's.history.d': '⇧⌘V · 文本和图片',
  's.shot': '截图', 's.shot.d': '⌘1 · 之后 ⌘T 贴图 · ⌘E 识字',
  's.record': '录屏', 's.record.d': '⌘2 · 框选区域录成 MP4',
  note: '可以直接操作：鼠标移到窗口上，点击或拖动框选，然后贴到桌面或识别文字。这一页里的内容都是示意。',
  'keys.label': '快捷键', 'keys.title': '一只手，五件工具',
  'k.shot': '框选截图', 'k.shot.d': '先冻结所有屏幕，自动吸附窗口和界面元素；滚轮切换层级。',
  'k.pin': '贴到桌面', 'k.pin.d': '选区原地浮在桌面上。可拖动、滚轮缩放，双击关闭。',
  'k.ocr': '识别文字', 'k.ocr.d': '系统 Vision 框架，离线识别。拖过几行就只复制那几行。',
  'k.rec': '框选录屏', 'k.rec.d': 'H.264 MP4，30 或 60 帧，可选录系统声音。再按一次停止。',
  'k.hist': '剪贴板历史', 'k.hist.d': '文本和图片，可搜索。复制的文件不记录，密码管理器的内容会跳过。',
  'k.set': '设置', 'k.set.d': '全局快捷键都能改，还有保存位置、帧率和历史条数。',
  'k.global': '全局', 'k.after': '框选之后', 'k.inapp': 'Clasp 内',
  'flow.label': '实现', 'flow.title': '只用系统框架',
  'flow.1': '采集', 'flow.2': '框选', 'flow.3': '识别', 'flow.4': '留下', 'flow.4.d': '剪贴板 · 贴图 · 文件',
  'flow.local': 'Swift、AppKit 和带液态玻璃的 SwiftUI。没有第三方依赖，不用账号，不联网。',
  'ins.label': '安装', 'ins.title': '装上它',
  'ins.1': '打开 <code>.dmg</code>，把 Clasp 拖进「应用程序」',
  'ins.2': '应用只做了 ad-hoc 签名，先清一次隔离标记：',
  'ins.3': '在系统设置里允许<b>屏幕录制</b>（截图、录屏）和<b>辅助功能</b>（自动粘贴、识别界面元素）',
  copy: '复制', 'ins.aside': '已经有别的剪贴板或截图工具占着 ⌘1 / ⌘2？先退出它，或者在设置里改键。',
  'foot.releases': '版本发布', 'foot.issues': '问题反馈',
};
const EN = {};
const TITLE = {
  en: 'Clasp — clipboard history, screenshots, pins and recording in one menu bar app',
  zh: 'Clasp：剪贴板历史、截图、贴图和录屏，一枚回形针',
};
// 脚本里生成的文案
const UI = {
  en: {
    count: n => `${n} item${n === 1 ? '' : 's'}`, empty: 'No matches', now: 'now', min: n => `${n} min`,
    pasted: 'Pasted into Notes', shotCopied: 'Screenshot copied', saved: 'Saved to ~/Pictures/Clasp',
    textCopied: n => `Copied ${n} line${n === 1 ? '' : 's'} of text`, noText: 'No text found', recSaved: 'Recording saved to ~/Pictures/Clasp',
    copy: 'Copy', copyText: 'Copy text', start: 'Start recording',
    tip: { ocr: 'Recognize text  ⌘E', pin: 'Pin to desktop  ⌘T', save: 'Save  ⌘S', cancel: 'Cancel  Esc' },
    clock: d => `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.getDay()]} ${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`,
  },
  zh: {
    count: n => `${n} 条`, empty: '没有匹配的记录', now: '刚刚', min: n => `${n} 分钟前`,
    pasted: '已粘贴到备忘录', shotCopied: '已复制截图', saved: '已保存到 ~/Pictures/Clasp',
    textCopied: n => `已复制 ${n} 行文字`, noText: '没有识别到文字', recSaved: '录屏已保存到 ~/Pictures/Clasp',
    copy: '复制', copyText: '复制文字', start: '开始录制',
    tip: { ocr: '文字识别  ⌘E', pin: '贴到桌面  ⌘T', save: '保存  ⌘S', cancel: '取消  Esc' },
    clock: d => `周${'日一二三四五六'[d.getDay()]} ${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`,
  },
};

let lang = 'en';
try { lang = localStorage.getItem('clasp-lang') || (navigator.language.startsWith('zh') ? 'zh' : 'en'); } catch { /* 预览环境没有 localStorage */ }
// ?lang=zh / ?lang=en 优先于记住的选择（分享链接、出图用）
const PARAMS = new URLSearchParams(location.search);
if (['zh', 'en'].includes(PARAMS.get('lang'))) lang = PARAMS.get('lang');
const ui = () => UI[lang];

function applyLang() {
  document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
  for (const el of $$('[data-i18n]')) {
    const key = el.dataset.i18n;
    if (!(key in EN)) EN[key] = el.innerHTML;
    el.innerHTML = lang === 'zh' ? (ZH[key] ?? EN[key]) : EN[key];
  }
  for (const el of $$('[data-i18n-ph]')) {
    const key = el.dataset.i18nPh;
    if (!(key in EN)) EN[key] = el.placeholder;
    el.placeholder = lang === 'zh' ? (ZH[key] ?? EN[key]) : EN[key];
  }
  $('#lang').textContent = lang === 'zh' ? 'EN' : '中文';
  document.title = TITLE[lang];
  $('#clock').textContent = ui().clock(new Date());
  renderHistory();
  drawShot();
}
$('#lang').addEventListener('click', () => {
  lang = lang === 'zh' ? 'en' : 'zh';
  try { localStorage.setItem('clasp-lang', lang); } catch { /* 忽略 */ }
  applyLang();
});

// ---------------------------------------------------------------- 屏幕缩放与坐标
const W = 1180, H = 740;
const screen = $('#screen'), wrap = $('#screenWrap'), desk = $('#desk');
let scale = 1;
function fit() {
  scale = wrap.clientWidth / W;
  screen.style.transform = `scale(${scale})`;
  wrap.style.height = `${H * scale}px`;
}
addEventListener('resize', fit);

// 页面坐标 → 屏幕内坐标（屏幕按 1180×740 排版，再整体缩放）
function point(e) {
  const r = screen.getBoundingClientRect();
  return { x: (e.clientX - r.left) / scale, y: (e.clientY - r.top) / scale };
}
function rectOf(el) {
  const r = el.getBoundingClientRect(), s = screen.getBoundingClientRect();
  return { x: (r.left - s.left) / scale, y: (r.top - s.top) / scale, w: r.width / scale, h: r.height / scale };
}
const FULL = { x: 0, y: 0, w: W, h: H };

// ---------------------------------------------------------------- 提示条
const toastEl = $('#toast');
let toastTimer;
function toast(text) {
  clearTimeout(toastTimer);
  toastEl.hidden = true;
  void toastEl.offsetWidth;   // 重新触发入场动画
  toastEl.textContent = text;
  toastEl.hidden = false;
  toastTimer = setTimeout(() => { toastEl.hidden = true; }, 1900);
}

// ---------------------------------------------------------------- 剪贴板历史
const THUMB = {
  dunes: 'linear-gradient(#2b3a7a, #e9837a 58%, #ffd08a)',
  chart: 'linear-gradient(135deg, #0f172a, #1e3a8a 60%, #38bdf8)',
  shot: 'linear-gradient(135deg, #6fb0ff, #b58cff 55%, #ff9d6c)',
};
let items = [
  { kind: 'text', mono: true, text: 'git commit -m "feat: glass panel"', c: '#1d1d1f', age: 1 },
  { kind: 'image', art: 'dunes', w: 2880, h: 1800, c: '#2F7BF6', age: 3 },
  { kind: 'text', text: { en: 'Review the capture overlay on Friday at 3 pm', zh: '周五下午三点评审截图遮罩的交互' }, c: '#FFCC00', age: 8 },
  { kind: 'text', mono: true, text: 'https://github.com/winbeau/clasp', c: '#30B0C7', age: 14 },
  { kind: 'image', art: 'chart', w: 1200, h: 800, c: '#A78BFA', age: 26 },
  { kind: 'text', mono: true, text: '#2F7BF6', c: '#FF453A', age: 41 },
];
let kind = 'all', query = '';
const textOf = it => (typeof it.text === 'string' ? it.text : it.text[lang]);
const esc = s => s.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function renderHistory() {
  const q = query.trim().toLowerCase();
  const visible = items.filter(it => (kind === 'all' || it.kind === kind) && (!q || (it.kind === 'text' && textOf(it).toLowerCase().includes(q))));
  $('#count').textContent = ui().count(visible.length);
  $('#rows').innerHTML = visible.length ? visible.map((it, i) => {
    const age = it.age === 0 ? ui().now : ui().min(it.age);
    const body = it.kind === 'text'
      ? `<div class="txt${it.mono ? ' mono' : ''}">${esc(textOf(it))}</div>`
      : `<div class="img"><div class="thumb" style="background-image:${THUMB[it.art]}"></div><small>${it.w} × ${it.h}</small></div>`;
    return `<div class="row${i === 0 ? ' on' : ''}" data-i="${items.indexOf(it)}">${body}<div class="meta"><i style="--c:${it.c}"></i>${age}</div></div>`;
  }).join('') : `<div class="empty">${ui().empty}</div>`;
}
$('#rows').addEventListener('click', e => {
  const row = e.target.closest('.row');
  if (!row) return;
  const [item] = items.splice(Number(row.dataset.i), 1);
  item.age = 0;
  items.unshift(item);
  renderHistory();
  $('#rows').scrollTop = 0;
  toast(ui().pasted);
});
$('#seg').addEventListener('click', e => {
  const button = e.target.closest('button');
  if (!button) return;
  kind = button.dataset.kind;
  $$('#seg button').forEach(b => b.classList.toggle('on', b === button));
  renderHistory();
});
$('#query').addEventListener('input', e => { query = e.target.value; renderHistory(); });

// ---------------------------------------------------------------- 框选：截图 / 录屏
const shot = $('#shot'), dim = $('#dim'), selEl = $('#sel'), badge = $('#badge');
const tools = $('#tools'), ocrLayer = $('#ocrLayer'), recBar = $('#recBar');
let mode = 'shot';        // shot | record
let sel = null;           // 已确定的选区
let hover = null;         // 鼠标下的吸附目标
let drag = null;          // { start, moved }
let ocrOn = false, recording = false, recTimer;

const ICON = {
  ocr: '<path d="M2 5V3.5A1.5 1.5 0 0 1 3.5 2H5M11 2h1.5A1.5 1.5 0 0 1 14 3.5V5M14 11v1.5a1.5 1.5 0 0 1-1.5 1.5H11M5 14H3.5A1.5 1.5 0 0 1 2 12.5V11M5 6h6M5 8.5h6M5 11h3.5"/>',
  pin: '<path d="M6 2h4l-.5 4 2 2.5h-7L6.5 6zM8 8.5V14"/>',
  save: '<path d="M8 2v8m0 0L5 7m3 3 3-3M3 12.5h10"/>',
  cancel: '<path d="m4 4 8 8M12 4l-8 8"/>',
  copy: '<path d="M5.5 5.5h7v8h-7zM3.5 10.5v-8h7"/>',
  rec: '<circle cx="8" cy="8" r="5.5"/><circle cx="8" cy="8" r="2.2" fill="currentColor" stroke="none"/>',
};
const svg = name => `<svg viewBox="0 0 16 16" aria-hidden="true">${ICON[name]}</svg>`;

// 鼠标下最内层的吸附目标：桌面上带 data-snap 的元素，没有就是整块屏幕
function snapAt(e) {
  const el = document.elementsFromPoint(e.clientX, e.clientY).find(n => n.matches('#desk [data-snap]'));
  return el ? rectOf(el) : FULL;
}

function drawShot() {
  if (shot.hidden) return;
  const active = sel || hover;
  dim.hidden = !!active;
  selEl.hidden = !active;
  recBar.hidden = !recording;
  if (!active) { tools.hidden = true; return; }

  Object.assign(selEl.style, { left: `${active.x}px`, top: `${active.y}px`, width: `${active.w}px`, height: `${active.h}px` });
  selEl.classList.toggle('hovering', !sel);
  selEl.classList.toggle('recording', recording);
  selEl.classList.toggle('low', active.y < 60);
  badge.textContent = `${Math.round(active.w * 2)} × ${Math.round(active.h * 2)}`;

  tools.hidden = !sel || !!drag || recording;
  if (!tools.hidden) {
    const t = ui().tip;
    tools.innerHTML = mode === 'record'
      ? `<button type="button" data-act="cancel" title="${t.cancel}">${svg('cancel')}</button>
         <button type="button" class="go red" data-act="record">${svg('rec')}${ui().start}</button>`
      : `<button type="button" data-act="ocr" title="${t.ocr}" class="${ocrOn ? 'on' : ''}">${svg('ocr')}</button>
         <button type="button" data-act="pin" title="${t.pin}">${svg('pin')}</button>
         <button type="button" data-act="save" title="${t.save}">${svg('save')}</button>
         <hr><button type="button" data-act="cancel" title="${t.cancel}">${svg('cancel')}</button>
         <button type="button" class="go" data-act="copy">${svg('copy')}${ocrOn ? ui().copyText : ui().copy}</button>`;
    place(tools, sel, 'right');
  }
  if (recording) place(recBar, sel, 'center');
}

// 放在选区下方的外侧；放不下就放上方；再放不下放进选区里
function place(el, r, align) {
  const w = el.offsetWidth, h = el.offsetHeight;
  let top = r.y + r.h + 8;
  if (top + h > H - 6) top = r.y - h - 8;
  if (top < 38) top = r.y + r.h - h - 8;
  let left = align === 'center' ? r.x + r.w / 2 - w / 2 : r.x + r.w - w;
  left = Math.min(Math.max(left, 6), W - w - 6);
  Object.assign(el.style, { left: `${left}px`, top: `${top}px` });
}

function clearOCR() { ocrOn = false; ocrLayer.innerHTML = ''; }

shot.addEventListener('pointermove', e => {
  if (recording) return;
  const p = point(e);
  if (drag) {
    if (drag.moved || Math.hypot(p.x - drag.start.x, p.y - drag.start.y) > 3) {
      drag.moved = true;
      const x = Math.min(Math.max(p.x, 0), W), y = Math.min(Math.max(p.y, 0), H);
      sel = { x: Math.min(drag.start.x, x), y: Math.min(drag.start.y, y), w: Math.abs(x - drag.start.x), h: Math.abs(y - drag.start.y) };
    }
  } else if (!sel) {
    hover = snapAt(e);
  }
  drawShot();
});
shot.addEventListener('pointerdown', e => {
  if (recording || e.target.closest('.tools, .rec-bar, .ocr-layer i')) return;
  shot.setPointerCapture(e.pointerId);
  hover = snapAt(e);
  sel = null;
  clearOCR();
  drag = { start: point(e), moved: false };
  drawShot();
});
shot.addEventListener('pointerup', () => {
  if (!drag) return;
  if (!drag.moved) sel = hover || FULL;         // 没有拖动：接受高亮的窗口 / 元素
  if (sel && (sel.w < 6 || sel.h < 6)) sel = null;
  drag = null;
  drawShot();
});
shot.addEventListener('pointerleave', () => { if (!sel && !drag) { hover = null; drawShot(); } });

ocrLayer.addEventListener('click', e => { if (e.target.tagName === 'I') e.target.classList.toggle('on'); });

tools.addEventListener('click', e => {
  const act = e.target.closest('button')?.dataset.act;
  if (!act || !sel) return;
  if (act === 'cancel') return setScene('idle');
  if (act === 'ocr') return toggleOCR();
  if (act === 'pin') { makePin(sel); return setScene('idle'); }
  if (act === 'save') { toast(ui().saved); return setScene('idle'); }
  if (act === 'copy') {
    if (ocrOn) {
      const picked = $$('i.on', ocrLayer).length || $$('i', ocrLayer).length;
      toast(ui().textCopied(picked));
    } else {
      items.unshift({ kind: 'image', art: 'shot', w: Math.round(sel.w * 2), h: Math.round(sel.h * 2), c: '#2F7BF6', age: 0 });
      toast(ui().shotCopied);
    }
    return setScene('idle');
  }
  if (act === 'record') {
    recording = true;
    const started = Date.now();
    const tick = () => {
      const s = Math.floor((Date.now() - started) / 1000);
      $('#recTime').textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
    };
    tick();
    recTimer = setInterval(tick, 250);
    drawShot();
  }
});
$('#recStop').addEventListener('click', () => { toast(ui().recSaved); setScene('idle'); });

// 文字识别：把选区里的每一行文字标出来，点一下选中
function toggleOCR() {
  if (ocrOn) { clearOCR(); return drawShot(); }
  const lines = $$('#desk .ocr').map(rectOf).filter(r => r.x >= sel.x - 1 && r.y >= sel.y - 1 && r.x + r.w <= sel.x + sel.w + 1 && r.y + r.h <= sel.y + sel.h + 1);
  if (!lines.length) return toast(ui().noText);
  ocrOn = true;
  ocrLayer.innerHTML = lines.map(r => `<i style="left:${r.x - sel.x - 3}px;top:${r.y - sel.y - 1}px;width:${r.w + 6}px;height:${r.h + 2}px"></i>`).join('');
  drawShot();
}

// 贴图：把选区那一块桌面原样复制出来，浮在原位
let pinTop = 1;
function makePin(r) {
  const pin = document.createElement('div');
  pin.className = 'pin';
  Object.assign(pin.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.w}px`, height: `${r.h}px` });
  const copy = desk.cloneNode(true);
  copy.removeAttribute('id');
  Object.assign(copy.style, { left: `${-r.x}px`, top: `${-r.y}px` });
  const label = document.createElement('em');
  pin.append(copy, label);
  pin.style.zIndex = ++pinTop;
  $('#pins').append(pin);

  let zoom = 1, grab = null, labelTimer;
  pin.addEventListener('pointerdown', e => {
    pin.setPointerCapture(e.pointerId);
    const p = point(e);
    grab = { dx: p.x - pin.offsetLeft, dy: p.y - pin.offsetTop };
    pin.style.zIndex = ++pinTop;   // 点到的贴图提到最上面（改 z-index，不挪节点，否则指针捕获会丢）
  });
  pin.addEventListener('pointermove', e => {
    if (!grab) return;
    const p = point(e);
    Object.assign(pin.style, { left: `${p.x - grab.dx}px`, top: `${p.y - grab.dy}px` });
  });
  pin.addEventListener('pointerup', () => { grab = null; });
  pin.addEventListener('dblclick', () => pin.remove());
  pin.addEventListener('wheel', e => {
    e.preventDefault();
    const next = Math.min(Math.max(zoom * Math.exp(-e.deltaY * 0.002), 0.4), 2.5);
    const cx = pin.offsetLeft + pin.offsetWidth / 2, cy = pin.offsetTop + pin.offsetHeight / 2;
    zoom = next;
    Object.assign(pin.style, { width: `${r.w * zoom}px`, height: `${r.h * zoom}px`, left: `${cx - r.w * zoom / 2}px`, top: `${cy - r.h * zoom / 2}px` });
    Object.assign(copy.style, { transform: `scale(${zoom})`, left: `${-r.x * zoom}px`, top: `${-r.y * zoom}px` });
    label.textContent = `${Math.round(zoom * 100)}%`;
    label.classList.add('show');
    clearTimeout(labelTimer);
    labelTimer = setTimeout(() => label.classList.remove('show'), 900);
  }, { passive: false });
}

// ---------------------------------------------------------------- 场景切换
let scene = 'history';
function setScene(next) {
  scene = next;
  clearInterval(recTimer);
  recording = false;
  sel = hover = drag = null;
  clearOCR();
  mode = next === 'record' ? 'record' : 'shot';
  $$('.states button').forEach(b => b.classList.toggle('on', b.dataset.scene === next));
  $('#hist').hidden = next !== 'history';
  $('#clip').classList.toggle('on', next === 'history');
  shot.hidden = next !== 'shot' && next !== 'record';
  if (next === 'history') renderHistory();
  // 进入框选场景时先选好一块，让工具条直接可见
  if (next === 'shot') sel = rectOf($('#desk .doc'));
  if (next === 'record') sel = rectOf($('#desk .w-photo'));
  drawShot();
}
$$('.states button').forEach(b => b.addEventListener('click', () => setScene(b.dataset.scene)));
$('#clip').addEventListener('click', () => setScene(scene === 'history' ? 'idle' : 'history'));
addEventListener('keydown', e => {
  if (e.key === 'Escape' && (scene === 'shot' || scene === 'record' || scene === 'history')) setScene('idle');
});

// ---------------------------------------------------------------- 其他
$('#copy').addEventListener('click', async () => {
  try { await navigator.clipboard.writeText($('#cmd').textContent); } catch { return; }
  const button = $('#copy'), old = button.textContent;
  button.textContent = '✓';
  setTimeout(() => { button.textContent = old; }, 1200);
});
setInterval(() => { $('#clock').textContent = ui().clock(new Date()); }, 30000);

fit();
applyLang();
// ?scene=shot 之类的参数用来直接打开某个场景（截图、分享用）
const initial = PARAMS.get('scene');
setScene(['history', 'shot', 'record', 'idle'].includes(initial) ? initial : 'history');
if (PARAMS.get('ocr') && sel) toggleOCR();
// ?frame=1 只留那块屏幕，给 README 和分享图出图用
if (PARAMS.get('frame')) document.body.classList.add('frame');
})();
