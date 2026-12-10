import {
  VibeWebHIDClient,
  VENDOR_CMD,
  serializeAudioDSP,
  serializeFeedback,
  formatHexLine,
} from './vibe-hid.js';

const state = {
  profile: 't3code',
  layer: 0,
  hand: 'right',
  selected: 'ok',
  dsp: { micGainDB: 6, softMuteMs: 25, releaseDeclickMs: 18, tailHoldMs: 150, pttMode: 0, autoStopSec: 300 },
  fb: { mirrorLeftHand: false, hapticLevel: 2, ledBrightness: 75, ledRMSBreath: true, meetingMicMode: false },
  asciiMacros: [
    { slot: 'K8 长按', text: 'continue' },
    { slot: 'Fn + K3', text: 'plan first' },
    { slot: 'Fn + K4', text: 'run tests' },
    { slot: 'Fn + K6', text: 'check edge cases' },
    { slot: 'Fn + K7', text: 'summarize diff' },
  ],
  customActions: {},
};

const hexLogEl = document.getElementById('hexLog');
function appendLog(dir, wire64) {
  const ts = new Date().toTimeString().slice(0, 8);
  const cmdHex = '0x' + wire64[1].toString(16).padStart(2, '0');
  const line = `[${ts}] ${dir} cmd=${cmdHex} len=${wire64[3]} | ${formatHexLine(wire64)}`;
  const div = document.createElement('div');
  div.textContent = line;
  hexLogEl.appendChild(div);
  hexLogEl.scrollTop = hexLogEl.scrollHeight;
}

const client = new VibeWebHIDClient({
  onStatus(st, sim) {
    document.getElementById('connDot').className = sim ? 'dot sim' : 'dot';
    document.getElementById('connText').textContent = `${sim ? '模拟联调' : 'WebHID 已连'} · ${st.mode} · ${st.batteryPercent}%`;
    document.getElementById('fwRemote').textContent = st.remoteFw;
    document.getElementById('fwDongle').textContent = st.dongleFw;
    document.getElementById('connectBtn').textContent = sim ? '连接 Vibe Remote (WebHID)' : '断开设备';
  },
  onLiveInput(controlIdx, phase) {
    const map = ['dial','nav','ok','wheel','side_l','side_r','k1','k2','k3','k4','k5','k6','k7','k8'];
    const id = map[controlIdx];
    if (id && phase !== 0) {
      state.selected = id;
      renderMapping();
    }
  },
  onFrameLog: appendLog,
});

// Tabs
document.querySelectorAll('.tab-btn').forEach(btn => {
  btn.addEventListener('click', () => {
    const t = btn.dataset.tab;
    document.querySelectorAll('.tab-btn').forEach(b => b.classList.toggle('active', b === btn));
    document.querySelectorAll('.tab-page').forEach(p => p.classList.toggle('active', p.id === 'tab-' + t));
    if (t === 'mapping') requestAnimationFrame(drawLeaders);
  });
});

// Theme toggle
if (window.matchMedia('(prefers-color-scheme: dark)').matches) {
  document.documentElement.dataset.theme = 'dark';
}
document.getElementById('themeBtn').addEventListener('click', () => {
  document.documentElement.dataset.theme = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
});

// Connect WebHID
document.getElementById('connectBtn').addEventListener('click', async () => {
  if (!client.simulated) {
    await client.disconnect();
    return;
  }
  try {
    await client.connect();
  } catch (err) {
    alert(err.message);
  }
});

// Mapping Data Model (1:1 with companion-macos)
function buildModel() {
  const l1 = state.layer === 1;
  const left = state.hand === 'left';
  const prof = state.profile;

  const m = {
    dial:   { side:'left',  tag:'DIAL', name:'外圈旋钮', two:true,  t: l1 ? [['逆时针','音量 -',true],['顺时针','音量 +',true]] : [['逆时针', prof==='chrome'?'上一标签':'上一线程', prof!=='global'],['顺时针', prof==='chrome'?'下一标签':'下一线程', prof!=='global']] },
    nav:    { side:'left',  tag:'4向',  name:'四向导航', two:true,  t: l1 ? [['拨动','鼠标微移',true],['按住','加速光标',true]] : [['点按','方向键',false],['按住','连发 70ms',false]] },
    side_l: { side:'left',  tag:'左侧', name: left ? '语音侧键 PTT' : 'Fn 切层键', voice: left, two:true, t: [['按住','切 Layer 1',false],['双侧2s','锁机防误触',false]] },
    k1:     { side:'left',  tag:'K1',   name:'删除',     t: l1 ? [['单击','⌘⇧Z 重做',true],['双击','—',false],['长按','—',false]] : [['单击','Backspace',false],['双击','⌘Z 撤销',false],['长按','清空整段',prof==='t3code']] },
    k3:     { side:'left',  tag:'K3',   name:'Tab / 模式', t: l1 ? [['单击','⌘⇧4 截图',true],['双击','—',false],['长按','宏:plan',true]] : [['单击','Tab',false],['双击','未设置',false],['长按','切 Plan 模式',prof==='t3code'||prof==='cursor']] },
    k5:     { side:'left',  tag:'K5',   name:'切软件',   t: l1 ? [['单击','⌘[ 后退',true],['双击','—',false],['长按','—',false]] : [['单击','⌘Tab 秒切',false],['双击','调度中心',false],['长按','保持应用栏',false]] },
    k7:     { side:'left',  tag:'K7',   name:'粘贴 / 复制', t: l1 ? [['单击','播放/暂停',true],['双击','—',false],['长按','宏:summary',true]] : [['单击','⌘V 粘贴',false],['双击','⌘X 剪切',false],['长按','⌘C 复制',false]] },

    ok:     { side:'right', tag:'OK',   name:'中心确认', t: l1 ? [['单击','鼠标左键',true],['双击','左键双击',true],['长按','左键拖拽',true]] : [['单击','Enter 发送',false],['双击','Space',false],['长按','⇧Enter 换行',prof==='t3code'||prof==='cursor']] },
    side_r: { side:'right', tag:'右侧', name: left ? 'Fn 切层键' : '语音侧键 PTT', voice: !left, two:true, t: [['按住','切 Layer 1',false],['双侧2s','锁机防误触',false]] },
    k2:     { side:'right', tag:'K2',   name:'Esc / 打断', t: l1 ? [['单击','鼠标右键',true],['双击','⌘W 关闭',false],['长按','—',false]] : [['单击', prof==='chrome'?'⌘W 关标签':'Esc 打断AI', prof!=='global'],['双击','未设置',false],['长按','Ctrl+C',false]] },
    wheel:  { side:'right', tag:'滚轮', name:'44齿滚轮', t: l1 ? [['滑动','页面缩放',true],['中键','⌘0 还原',true],['长按','鼠标中键',false]] : [['滑动','平滑滚 Diff',prof==='t3code'],['中键','切倍率',false],['长按','跳至底部',prof==='t3code']] },
    k4:     { side:'right', tag:'K4',   name:'命令 / 聚焦', t: l1 ? [['单击','⌃Space',true],['双击','—',false],['长按','宏:tests',true]] : [['单击','⌘K 面板',false],['双击','⌘P 搜文件',prof==='cursor'],['长按','聚焦对话框',prof==='t3code'||prof==='cursor']] },
    k6:     { side:'right', tag:'K6',   name:'刷新 / 切页', t: l1 ? [['单击','⌘] 前进',true],['双击','—',false],['长按','宏:edge',true]] : [['单击','⌘R 刷新',prof==='chrome'],['双击','⌃Tab 切页',prof==='chrome'],['长按','⌘⇧R 强刷',prof==='chrome']] },
    k8:     { side:'right', tag:'K8',   name:'新建 / 宏', t: l1 ? [['单击','查电量 LED',true],['双击','会议常开麦',true],['长按','—',false]] : [['单击', prof==='chrome'?'⌘T 新标签':'⌘N 新线程', prof!=='global'],['双击','切 Profile',false],['长按','宏:continue',prof==='t3code']] },
  };

  if (left) {
    [['k1','k2'],['k3','k4'],['k5','k6'],['k7','k8']].forEach(([a, b]) => {
      [m[a].name, m[b].name] = [m[b].name, m[a].name];
      [m[a].t, m[b].t] = [m[b].t, m[a].t];
    });
  }
  const glyphs = left
    ? { k1:'⎋', k2:'⌫', k3:'⌘', k4:'⇥', k5:'↻', k6:'⧉', k7:'+', k8:'⌘V' }
    : { k1:'⌫', k2:'⎋', k3:'⇥', k4:'⌘', k5:'⧉', k6:'↻', k7:'⌘V', k8:'+' };
  Object.entries(glyphs).forEach(([k, g]) => { document.getElementById('g-' + k).textContent = g; });

  // Apply user inline edits
  Object.entries(state.customActions).forEach(([ck, val]) => {
    const [p, l, id, idx] = ck.split(':');
    if (p === prof && Number(l) === state.layer && m[id] && m[id].t[Number(idx)]) {
      m[id].t[Number(idx)][1] = val;
      m[id].t[Number(idx)][2] = true;
    }
  });
  return m;
}

function renderMapping() {
  const m = buildModel();
  const leftIds = ['dial', 'nav', 'side_l', 'k1', 'k3', 'k5', 'k7'];
  const rightIds = ['ok', 'side_r', 'k2', 'wheel', 'k4', 'k6', 'k8'];

  const renderCard = (id) => {
    const it = m[id];
    const hasHot = !it.voice && it.t.some(x => x[2]);
    const cls = ['map-card', hasHot ? 'overridden' : '', state.selected === id ? 'selected' : ''].filter(Boolean).join(' ');
    const body = it.voice
      ? `<div class="trigs"><div class="voice-bar"><span>按住说话 · 双击免提</span><span>硬件 PTT</span></div></div>`
      : `<div class="trigs${it.two ? ' two' : ''}">${it.t.map(([k, a, hot], i) =>
          `<div class="trig${hot ? ' hot' : ''}" data-edit="${id}:${i}"><div class="tk">${k}</div><div class="ta">${a}</div></div>`
        ).join('')}</div>`;
    return `<div class="${cls}" data-card="${id}"><div class="map-head"><span><span class="key-tag">${it.tag}</span>${it.name}</span></div>${body}</div>`;
  };

  document.getElementById('leftCol').innerHTML = leftIds.map(renderCard).join('');
  document.getElementById('rightCol').innerHTML = rightIds.map(renderCard).join('');

  document.querySelectorAll('[data-card]').forEach(el => {
    el.addEventListener('click', () => { state.selected = el.dataset.card; renderMapping(); });
  });
  document.querySelectorAll('[data-edit]').forEach(el => {
    el.addEventListener('click', (e) => {
      e.stopPropagation();
      const [id, idx] = el.dataset.edit.split(':');
      const cur = m[id].t[Number(idx)][1];
      const next = prompt(`修改 ${m[id].tag} (${m[id].t[Number(idx)][0]}) 动作名称或快捷键：`, cur);
      if (next && next.trim()) {
        state.customActions[`${state.profile}:${state.layer}:${id}:${idx}`] = next.trim();
        renderMapping();
      }
    });
  });

  requestAnimationFrame(() => drawLeaders(m));
}

function drawLeaders(model) {
  const grid = document.getElementById('canvasGrid');
  const svg = document.getElementById('leaderSvg');
  if (!grid || grid.offsetWidth === 0) return;
  const gR = grid.getBoundingClientRect();
  const m = model || buildModel();
  let html = '';

  Object.keys(m).forEach(id => {
    const card = grid.querySelector(`[data-card="${id}"]`);
    const pt = document.getElementById('pt-' + id);
    if (!card || !pt) return;
    const cR = card.getBoundingClientRect();
    const pR = pt.getBoundingClientRect();
    const isLeft = m[id].side === 'left';

    const x1 = isLeft ? (cR.right - gR.left + 2) : (cR.left - gR.left - 2);
    const y1 = cR.top + cR.height / 2 - gR.top;
    let x2 = pR.left + pR.width / 2 - gR.left;
    let y2 = pR.top + pR.height / 2 - gR.top;
    if (id === 'dial') { x2 = pR.left + pR.width * 0.24 - gR.left; y2 = pR.top + 8 - gR.top; }
    if (id === 'side_l') { x2 = pR.left - gR.left; y2 = pR.top + pR.height * 0.34 - gR.top; }
    if (id === 'side_r') { x2 = pR.right - gR.left; y2 = pR.top + pR.height * 0.34 - gR.top; }
    if (id === 'wheel') { y2 = pR.bottom - 7 - gR.top; }

    const dx = Math.abs(x2 - x1);
    const cp1x = isLeft ? x1 + dx * 0.44 : x1 - dx * 0.44;
    const cp2x = isLeft ? x2 - dx * 0.34 : x2 + dx * 0.34;
    const cp2y = id === 'wheel' ? y2 + 12 : y2;

    const isSel = state.selected === id;
    const hot = !m[id].voice && m[id].t.some(x => x[2]);
    let stroke = 'rgba(142,142,147,0.55)', w = 1.3;
    if (m[id].voice) { stroke = '#22c55e'; w = 1.6; }
    if (hot) { stroke = '#f59e0b'; w = 1.6; }
    if (isSel) { stroke = '#007aff'; w = 2.1; }

    html += `<path d="M ${x1} ${y1} C ${cp1x} ${y1}, ${cp2x} ${cp2y}, ${x2} ${y2}" fill="none" stroke="${stroke}" stroke-width="${w}" stroke-linecap="round"/>`;
    html += `<circle cx="${x2}" cy="${y2}" r="${isSel ? 3.2 : 2.3}" fill="${stroke}" stroke="#fff" stroke-width="0.9"/>`;
  });
  svg.innerHTML = html;
}

// Toolbar wiring
document.getElementById('profileSel').addEventListener('change', (e) => {
  state.profile = e.target.value;
  const idx = { global: 0, t3code: 1, cursor: 2, chrome: 5 }[state.profile] ?? 0;
  client.sendCommand(VENDOR_CMD.SET_ACTIVE_PROFILE, [idx]);
  renderMapping();
});
document.querySelectorAll('#layerSeg button').forEach(b => b.addEventListener('click', () => {
  state.layer = Number(b.dataset.layer);
  document.querySelectorAll('#layerSeg button').forEach(x => x.classList.toggle('active', x === b));
  renderMapping();
}));
document.querySelectorAll('#handSeg button').forEach(b => b.addEventListener('click', () => {
  state.hand = b.dataset.hand;
  state.fb.mirrorLeftHand = (state.hand === 'left');
  document.querySelectorAll('#handSeg button').forEach(x => x.classList.toggle('active', x === b));
  client.sendCommand(VENDOR_CMD.FEEDBACK_CFG, serializeFeedback(state.fb));
  renderMapping();
}));
document.getElementById('syncNvsBtn').addEventListener('click', async function () {
  const profIdx = { global: 0, t3code: 1, cursor: 2, chrome: 5 }[state.profile] ?? 0;
  await client.sendCommand(VENDOR_CMD.WRITE_CONFIG, [profIdx, state.fb.mirrorLeftHand ? 1 : 0]);
  this.textContent = '已写入 NVS ✓';
  setTimeout(() => { this.textContent = '写入硬件 NVS'; }, 1200);
});

// DSP & Feedback Sliders
const bindRange = (id, lblId, key, fmt) => {
  const el = document.getElementById(id);
  el.addEventListener('input', () => {
    state.dsp[key] = Number(el.value);
    document.getElementById(lblId).textContent = fmt(el.value);
  });
};
bindRange('inpGain', 'lblGain', 'micGainDB', v => `+${v} dB`);
bindRange('inpSoftMute', 'lblSoftMute', 'softMuteMs', v => `${v} ms`);
bindRange('inpDeclick', 'lblDeclick', 'releaseDeclickMs', v => `${v} ms`);
bindRange('inpTailHold', 'lblTailHold', 'tailHoldMs', v => `${v} ms`);
document.getElementById('inpLed').addEventListener('input', e => {
  state.fb.ledBrightness = Number(e.target.value);
  document.getElementById('lblLed').textContent = `${e.target.value}%`;
});
document.querySelectorAll('#pttSeg button').forEach(b => b.addEventListener('click', () => {
  state.dsp.pttMode = Number(b.dataset.ptt);
  document.querySelectorAll('#pttSeg button').forEach(x => x.classList.toggle('active', x === b));
}));
document.querySelectorAll('#hapticSeg button').forEach(b => b.addEventListener('click', () => {
  state.fb.hapticLevel = Number(b.dataset.hap);
  document.querySelectorAll('#hapticSeg button').forEach(x => x.classList.toggle('active', x === b));
}));
document.getElementById('chkRms').addEventListener('change', e => { state.fb.ledRMSBreath = e.target.checked; });
document.getElementById('chkMeeting').addEventListener('change', e => { state.fb.meetingMicMode = e.target.checked; });
document.getElementById('saveDspFbBtn').addEventListener('click', async function () {
  await client.sendCommand(VENDOR_CMD.AUDIO_DSP_CFG, serializeAudioDSP(state.dsp));
  await client.sendCommand(VENDOR_CMD.FEEDBACK_CFG, serializeFeedback(state.fb));
  this.textContent = '已同步 ✓';
  setTimeout(() => { this.textContent = '同步 DSP 与反馈至硬件 NVS'; }, 1200);
});

// Macros
function renderMacros() {
  document.getElementById('macroList').innerHTML = state.asciiMacros.map((m, i) => `
    <div class="macro-row">
      <strong class="mono">${m.slot}</strong>
      <input type="text" class="mono" data-midx="${i}" value="${m.text}" maxlength="48" placeholder="纯 ASCII 指令（≤48B）">
      <span class="mono" style="font-size:11px;color:var(--muted);text-align:right;" id="mlen-${i}">${m.text.length}/48B</span>
    </div>
  `).join('');
  document.querySelectorAll('[data-midx]').forEach(inp => {
    inp.addEventListener('input', () => {
      const clean = inp.value.replace(/[^\x20-\x7E]/g, '').slice(0, 48);
      if (inp.value !== clean) inp.value = clean;
      const i = Number(inp.dataset.midx);
      state.asciiMacros[i].text = clean;
      document.getElementById('mlen-' + i).textContent = `${clean.length}/48B`;
    });
  });
}
document.getElementById('saveMacroBtn').addEventListener('click', async function () {
  await client.sendCommand(VENDOR_CMD.WRITE_CONFIG, [0x10, state.asciiMacros.length]);
  this.textContent = '已写入 NVS ✓';
  setTimeout(() => { this.textContent = '写入 NVS'; }, 1200);
});
document.getElementById('exportBtn').addEventListener('click', () => {
  const blob = new Blob([JSON.stringify({ dsp: state.dsp, fb: state.fb, asciiMacros: state.asciiMacros, customActions: state.customActions }, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = 'vibe-remote-config.json';
  a.click();
});

// Protocol monitor actions
document.getElementById('pingStatusBtn').addEventListener('click', () => client.sendCommand(VENDOR_CMD.GET_STATUS));
document.getElementById('pairBtn').addEventListener('click', () => client.sendCommand(VENDOR_CMD.PAIRING_CTRL, [1]));
document.getElementById('clearLogBtn').addEventListener('click', () => { hexLogEl.innerHTML = ''; });

window.addEventListener('resize', () => drawLeaders());
renderMapping();
renderMacros();
client.sendCommand(VENDOR_CMD.GET_STATUS);
