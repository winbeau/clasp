// Clasp 落地页脚本：首屏那块屏幕是用 HTML 按应用的交互复刻的——剪贴板历史面板、
// 智能框选（吸附窗口和元素）、贴图、文字识别、录屏控制条。内容全部是演示用的假数据。
(() => {
'use strict';
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];

// ---------------------------------------------------------------- 文案
const ZH = {
  download: '下载', downloadMac: '下载 macOS 版',
  title: '<span>剪贴板历史、</span><span>截图、</span><span>贴图和录屏，</span><span>都在菜单栏的</span><span>一枚回形针里。</span>',
  req: '0.1.0 版，需要 macOS 26 或更高版本。',
  'mb.app': '备忘录', 'mb.file': '文件', 'mb.edit': '编辑', 'mb.view': '显示', 'mb.window': '窗口',
  'w.notes': '备忘录', 'w.preview': 'dunes.png',
  'doc.h': '发版清单', 'doc.1': '周五上线剪贴板面板。', 'doc.2': '按 ⌘1 截图，再按 ⌘T 贴到桌面。', 'doc.3': '2026 年预算：¥128,400，已批准。',
  'todo.1': '窗口智能框选', 'todo.2': '文字识别，完全离线', 'todo.3': '录一段演示视频',
  cap: '傍晚的沙丘，纳米布沙漠',
  'hist.search': '搜索',
  'rec.stop': '停止',
  's.history': '剪贴板历史', 's.shot': '截图', 's.record': '录屏',
  note: '这块屏幕是可以操作的示意：框选一个窗口，贴到桌面，再选上面的字。',
  'keys.title': '快捷键',
  'g.any': '任何地方', 'g.after': '框选之后',
  'k.shot': '截图', 'k.shot.d': '所有屏幕先定格。鼠标指到窗口或控件上会自动选中，也可以自己拖一个框。',
  'k.rec': '录屏', 'k.rec.d': '框一块区域录成 MP4，再按一次 ⌘2 停止。',
  'k.hist': '剪贴板历史', 'k.hist.d': '复制过的文本和图片。直接打字搜索，回车粘贴到刚才的应用。复制的文件和密码管理器里的内容不记录。',
  'k.copy': '复制', 'k.copy.d': '把选区复制成图片。',
  'k.pin': '贴到桌面', 'k.pin.d': '选区留在原位，浮在所有窗口上面。上面的文字可以像普通文字一样选中、复制。',
  'k.ocr': '识别文字', 'k.ocr.d': '标出选区里的每一行文字。在本机完成，支持中文和英文。',
  'k.save': '保存', 'k.save.d': '存进「下载」，也可以在设置里换文件夹。',
  'keys.note': '⌘1、⌘2、⇧⌘V 可以在设置里改，按 ⌘, 打开设置。',
  'ins.title': '安装',
  'ins.1': '下载 <a href="https://github.com/winbeau/clasp/releases/latest">.dmg</a>，打开后把 Clasp 拖进「应用程序」。',
  'ins.2': 'Clasp 没有经过 Apple 公证，首次打开会被系统拦下。在终端里执行一次：',
  'ins.2b': '或者先打开一次，再到「系统设置 › 隐私与安全性」里点「仍要打开」。',
  'ins.3': '第一次截图时系统会申请<b>录屏与系统录音</b>权限。从历史粘贴、选中单个控件还需要<b>辅助功能</b>权限。',
  copy: '复制', 'ins.aside': '已经有别的工具占着 ⌘1 或 ⌘2？先退出它，或者在设置里改键。',
  'ins.local': 'Clasp 不联网，不用账号，历史只存在这台 Mac 上。免费，MIT 许可开源。',
  'foot.releases': '版本发布', 'foot.issues': '问题反馈',
};
const EN = {};
const TITLE = {
  en: 'Clasp: clipboard history, screenshots, pins and recording for macOS',
  zh: 'Clasp：剪贴板历史、截图、贴图和录屏',
};
// 脚本里生成的文案
const UI = {
  en: {
    empty: 'No results', now: 'now', min: n => `${n} min`,
    pasted: 'Pasted', shotCopied: 'Copied', saved: 'Saved',
    textCopied: () => 'Copied', noText: 'No text', recSaved: 'Saved',
    copy: 'Copy', copyText: 'Copy text', start: 'Record',
    tip: { ocr: 'Recognize text  ⌘E', pin: 'Pin to desktop  ⌘T', save: 'Save  ⌘S', cancel: 'Cancel  Esc', copy: 'Copy  ⌘C', record: 'Start recording  ↩' },
    clock: d => `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.getDay()]} ${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`,
  },
  zh: {
    empty: '没有结果', now: '刚刚', min: n => `${n} 分钟`,
    pasted: '已粘贴', shotCopied: '已复制', saved: '已保存',
    textCopied: () => '已复制', noText: '没有文字', recSaved: '已保存',
    copy: '复制', copyText: '复制文字', start: '录制',
    tip: { ocr: '识别文字  ⌘E', pin: '贴到桌面  ⌘T', save: '保存  ⌘S', cancel: '取消  Esc', copy: '复制  ⌘C', record: '开始录制  ↩' },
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
  for (const el of $$('[data-i18n-label]')) {
    const key = el.dataset.i18nLabel;
    if (!(key in EN)) EN[key] = el.getAttribute('aria-label');
    const label = lang === 'zh' ? (ZH[key] ?? EN[key]) : EN[key];
    el.setAttribute('aria-label', label);
    el.title = label;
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
  shot: 'url(assets/wallpaper.jpg)',
};
let items = [
  { kind: 'text', text: 'git commit -m "feat: glass panel"', c: '#1d1d1f', age: 1 },
  { kind: 'image', art: 'dunes', w: 2880, h: 1800, c: '#2F7BF6', age: 3 },
  { kind: 'text', text: { en: 'Review the capture overlay on Friday at 3 pm', zh: '周五下午三点评审截图遮罩的交互' }, c: '#FFCC00', age: 8 },
  { kind: 'text', text: 'https://github.com/winbeau/clasp', c: '#30B0C7', age: 14 },
  { kind: 'image', art: 'chart', w: 1200, h: 800, c: '#A78BFA', age: 26 },
  { kind: 'text', text: '#2F7BF6', c: '#FF453A', age: 41 },
];
let query = '';
const textOf = it => (typeof it.text === 'string' ? it.text : it.text[lang]);
const esc = s => s.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function renderHistory() {
  const q = query.trim().toLowerCase();
  const visible = items.filter(it => !q || (it.kind === 'text' && textOf(it).toLowerCase().includes(q)));
  $('#rows').innerHTML = visible.length ? visible.map((it, i) => {
    const age = it.age === 0 ? ui().now : ui().min(it.age);
    const body = it.kind === 'text'
      ? `<div class="txt">${esc(textOf(it))}</div>`
      : `<div class="img"><div class="thumb" style="background-image:${THUMB[it.art]}"></div></div>`;
    return `<div class="row${i === 0 ? ' on' : ''}" data-i="${items.indexOf(it)}"><i style="--c:${it.c}"></i>${body}<div class="meta">${age}</div></div>`;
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
$('#query').addEventListener('input', e => { query = e.target.value; renderHistory(); });

// ---------------------------------------------------------------- 框选：截图 / 录屏
const shot = $('#shot'), dim = $('#dim'), selEl = $('#sel');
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

  tools.hidden = !sel || !!drag || recording;
  if (!tools.hidden) {
    const t = ui().tip;
    tools.innerHTML = mode === 'record'
      ? `<button type="button" data-act="cancel" title="${t.cancel}">${svg('cancel')}</button>
         <button type="button" class="go red" data-act="record" title="${t.record}">${ui().start}</button>`
      : `<button type="button" data-act="ocr" title="${t.ocr}" class="${ocrOn ? 'on' : ''}">${svg('ocr')}</button>
         <button type="button" data-act="pin" title="${t.pin}">${svg('pin')}</button>
         <button type="button" data-act="save" title="${t.save}">${svg('save')}</button>
         <button type="button" data-act="cancel" title="${t.cancel}">${svg('cancel')}</button>
         <button type="button" class="go" data-act="copy" title="${t.copy}">${ocrOn ? ui().copyText : ui().copy}</button>`;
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
      $('#recTime').textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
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
    pin.style.zIndex = ++pinTop;   // 点到的贴图提到最上面（改 z-index，不挪节点，否则指针捕获会丢）
    if (e.target.closest('.ocr')) return;   // 落在文字上是选字，不是拖动
    getSelection().removeAllRanges();
    pin.setPointerCapture(e.pointerId);
    const p = point(e);
    grab = { dx: p.x - pin.offsetLeft, dy: p.y - pin.offsetTop };
  });
  pin.addEventListener('pointermove', e => {
    if (!grab) return;
    const p = point(e);
    Object.assign(pin.style, { left: `${p.x - grab.dx}px`, top: `${p.y - grab.dy}px` });
  });
  pin.addEventListener('pointerup', () => { grab = null; });
  pin.addEventListener('dblclick', e => { if (!e.target.closest('.ocr')) pin.remove(); });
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
  $$('.scenes button').forEach(b => { b.classList.toggle('on', b.dataset.scene === next); b.setAttribute('aria-selected', b.dataset.scene === next); });
  $('#hist').hidden = next !== 'history';
  $('#clip').classList.toggle('on', next === 'history');
  shot.hidden = next !== 'shot' && next !== 'record';
  if (next === 'history') renderHistory();
  // 进入框选场景时先选好一块，让工具条直接可见
  if (next === 'shot') sel = rectOf($('#desk .doc'));
  if (next === 'record') sel = rectOf($('#desk .w-photo'));
  drawShot();
}
$$('.scenes button').forEach(b => b.addEventListener('click', () => setScene(b.dataset.scene)));
$('#clip').addEventListener('click', () => setScene(scene === 'history' ? 'idle' : 'history'));
const KEY_ACT = { c: 'copy', e: 'ocr', s: 'save' };
addEventListener('keydown', e => {
  if (e.key === 'Escape' && (scene === 'shot' || scene === 'record' || scene === 'history')) return setScene('idle');
  // 框选之后：⌘C 复制、⌘E 识别文字、⌘S 保存，回车开始录制（⌘T、⌘1、⌘2 被浏览器占着，页面里按不到）
  if (shot.hidden || !sel || recording || String(getSelection())) return;
  const act = (e.metaKey || e.ctrlKey) ? KEY_ACT[e.key.toLowerCase()] : (e.key === 'Enter' ? (mode === 'record' ? 'record' : 'copy') : null);
  const button = act && tools.querySelector('[data-act="' + act + '"]');
  if (!button) return;
  e.preventDefault();
  button.click();
});

// ---------------------------------------------------------------- 其他
$('#copy').addEventListener('click', async () => {
  try { await navigator.clipboard.writeText($('#cmd').textContent); } catch { return; }
  const button = $('#copy'), old = button.textContent;
  button.textContent = ui().shotCopied;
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
