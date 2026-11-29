const fs = require('fs');

const bgB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/opening/title_black_gold.png").toString("base64");
const ringB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_ring.png").toString("base64");
const dialB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_dial.png").toString("base64");
const hourB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_hand_hour.png").toString("base64");
const minB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_hand_minute.png").toString("base64");
const sparkB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_spark.png").toString("base64");
const serifB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/HudSerif-Bold.ttf").toString("base64");
const cinzelB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/HudCinzel-Bold.ttf").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 黑金开场画面、衬线诗句与时钟加载环预览</title>
<style>
  @font-face {
    font-family: 'HudSerif';
    src: url("${serifB64}") format('truetype');
  }
  @font-face {
    font-family: 'HudCinzel';
    src: url("${cinzelB64}") format('truetype');
  }
  * { box-sizing: border-box; margin: 0; padding: 0; user-select: none; }
  body {
    background: #060504;
    width: 100vw;
    height: 100vh;
    overflow: hidden;
  }
  canvas {
    width: 100vw;
    height: 100vh;
    display: block;
    cursor: pointer;
  }
</style>
</head>
<body>
<canvas id="c"></canvas>
<script>
const canvas = document.getElementById('c');
const ctx = canvas.getContext('2d');

function loadImg(src) {
  const img = new Image();
  img.src = src;
  return img;
}
const imgBg = loadImg("${bgB64}");
const imgRing = loadImg("${ringB64}");
const imgDial = loadImg("${dialB64}");
const imgHour = loadImg("${hourB64}");
const imgMin = loadImg("${minB64}");
const imgSpark = loadImg("${sparkB64}");

const QUOTES = [
  { lines: ["大时钟碎裂的那天，长河停止了奔流。"], hold: 1.9 },
  { lines: ["每一座孤岛，都成为被永恒定格的切片。"], hold: 1.9 },
  { lines: ["神火在远方永恒焚烧，伪神在祭坛长眠。"], hold: 1.9 },
  { lines: ["醒来吧……诺米。", "敲碎停滞的假象，让世界的钟摆再次跳动。"], hold: 2.2, gold: true }
];

const LOADING_TIPS = [
  { pc: ["“ 巨木遮云，山脚客栈檐下的灯火总在黄昏准时亮起…… ”"], mobile: ["“ 巨木遮云，山脚客栈檐下的灯火", "总在黄昏准时亮起…… ”"] },
  { pc: ["“ 风停在断裂的表盘上，这里的时间早已不再流向明天。 ”"], mobile: ["“ 风停在断裂的表盘上，", "这里的时间早已不再流向明天。 ”"] },
  { pc: ["“ 唯有铭刻「时之印记」的古石与机关，方能回应碎时与回溯之力。 ”"], mobile: ["“ 唯有铭刻「时之印记」的古石与机关，", "方能回应碎时与回溯之力。 ”"] },
  { pc: ["“ 回溯的水痕还没干透，残柱底下不知谁留了一炉锻造的余温。 ”"], mobile: ["“ 回溯的水痕还没干透，", "残柱底下不知谁留了一炉锻造的余温。 ”"] },
  { pc: ["“ 穿越云海航道飞往异岛时，静止与流动的昼夜将在雾中交汇。 ”"], mobile: ["“ 穿越云海航道飞往异岛时，", "静止与流动的昼夜将在雾中交汇。 ”"] },
  { pc: ["“ 时针已经锈蚀，但日晷深处依然跳动着不息的回音。 ”"], mobile: ["“ 时针已经锈蚀，", "但日晷深处依然跳动着不息的回音。 ”"] }
];

const params = new URLSearchParams(location.search);
let mode = params.get('mode') || 'title'; // title | title_exit | cold_open | loading
let quoteIdx = parseInt(params.get('q') || '0', 10);
let quotePhase = params.get('phase') || 'fade_in';
let phaseTimer = parseFloat(params.get('t') || '0');
let progress = parseFloat(params.get('p') || '0.68');
let tipIdx = parseInt(params.get('tip') || '0', 10);
let tipTimer = 1.2;
let tipSwitching = false;
let frozen = params.get('freeze') === '1';

let mx = 0, my = 0, targetMx = 0, targetMy = 0;
let cursorX = -100, cursorY = -100;
let exitTimer = 0;
let clickX = 400, clickY = 300;
let rippleT = 1.0;

window.addEventListener('mousemove', e => {
  cursorX = e.clientX;
  cursorY = e.clientY;
  targetMx = (e.clientX / window.innerWidth - 0.5) * 2;
  targetMy = (e.clientY / window.innerHeight - 0.5) * 2;
});

window.addEventListener('mousedown', e => {
  clickX = e.clientX;
  clickY = e.clientY;
  rippleT = 0;
  if (mode === 'title') {
    mode = 'title_exit';
    exitTimer = 0;
  } else if (mode === 'cold_open') {
    if (quotePhase !== 'fade_out') {
      quotePhase = 'fade_out';
      phaseTimer = 0;
    }
  } else if (mode === 'loading') {
    tipSwitching = true;
    tipTimer = 0;
  }
});

function resize() {
  const dpr = window.devicePixelRatio || 1;
  canvas.width = window.innerWidth * dpr;
  canvas.height = window.innerHeight * dpr;
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
}
window.addEventListener('resize', resize);
resize();

function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
function drawRotatedImage(img, cx, cy, size, angle, alpha) {
  if (!img.complete || !img.naturalWidth || alpha <= 0.002) return;
  ctx.save();
  ctx.globalAlpha = clamp(alpha, 0, 1);
  ctx.translate(cx, cy);
  ctx.rotate(angle);
  ctx.drawImage(img, -size * 0.5, -size * 0.5, size, size);
  ctx.restore();
}

function drawDiamond(cx, cy, r, color, alpha) {
  ctx.save();
  ctx.globalAlpha = clamp(alpha, 0, 1);
  ctx.fillStyle = color;
  ctx.beginPath();
  ctx.moveTo(cx, cy - r);
  ctx.lineTo(cx + r, cy);
  ctx.lineTo(cx, cy + r);
  ctx.lineTo(cx - r, cy);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

function drawOrnament(cx, cy, halfW, gap, alpha) {
  if (halfW <= gap) return;
  ctx.save();
  for (const side of [-1, 1]) {
    const x0 = cx + side * gap;
    const x1 = cx + side * halfW;
    const g = ctx.createLinearGradient(x0, cy, x1, cy);
    g.addColorStop(0, \`rgba(232,184,111,\${0.85 * alpha})\`);
    g.addColorStop(1, 'rgba(232,184,111,0)');
    ctx.fillStyle = g;
    ctx.fillRect(Math.min(x0, x1), cy - 0.5, Math.abs(x1 - x0), 1.1);
    if (gap > 0) drawDiamond(x0 + side * 4, cy, 2.5, '#E8B86F', alpha * 0.9);
  }
  ctx.restore();
}

function drawChamferRect(x, y, w, h, cut) {
  ctx.beginPath();
  ctx.moveTo(x + cut, y);
  ctx.lineTo(x + w - cut, y);
  ctx.lineTo(x + w, y + cut);
  ctx.lineTo(x + w, y + h - cut);
  ctx.lineTo(x + w - cut, y + h);
  ctx.lineTo(x + cut, y + h);
  ctx.lineTo(x, y + h - cut);
  ctx.lineTo(x, y + cut);
  ctx.closePath();
}

function drawBlackGoldScene(w, h, k, masterA) {
  const imgAspect = 1536 / 864;
  let artW, artH, artX, artY;
  if (w / h >= imgAspect) {
    artH = h;
    artW = h * imgAspect;
    artX = (w - artW) * 0.5;
    artY = 0;
  } else {
    artW = w;
    artH = w / imgAspect;
    artX = 0;
    artY = h - artH;
  }
  const bgPx = -mx * 6 * k;
  const bgPy = -my * 4 * k;
  if (imgBg.complete && imgBg.naturalWidth) {
    ctx.save();
    ctx.globalAlpha = masterA;
    ctx.drawImage(imgBg, artX + bgPx, artY + bgPy, artW, artH);
    ctx.restore();
  }
  const horizonY = artY + bgPy + artH * 0.9045;
  ctx.save();
  ctx.strokeStyle = \`rgba(232,184,111,\${0.88 * masterA})\`;
  ctx.lineWidth = 1.25;
  ctx.beginPath();
  ctx.moveTo(0, horizonY);
  ctx.lineTo(w, horizonY);
  ctx.stroke();
  ctx.restore();

  // Pendulum glint
  drawRotatedImage(imgSpark, artX + bgPx + artW * 0.1565, artY + bgPy + artH * 0.123, 22 * k, 0, (0.35 + 0.35 * Math.sin(clock * 2.1)) * masterA);

  // Rising golden motes
  for (let i = 1; i <= 24; i++) {
    const life = (i * 0.618034 + clock * (0.042 + (i % 3) * 0.012)) % 1;
    const onRight = (i % 3 === 0);
    const normX = onRight ? 0.60 + ((i * 0.371) % 0.34) : 0.06 + ((i * 0.293) % 0.46);
    const baseY = onRight ? 0.88 : 0.84;
    const sx = artX + bgPx + artW * normX + Math.sin(clock * 0.9 + i * 1.7) * 8 * k;
    const sy = artY + bgPy + artH * (baseY - life * 0.55);
    drawRotatedImage(imgSpark, sx, sy, (8 + (i % 4) * 3) * k, clock * 0.3 + i, Math.sin(life * Math.PI) * 0.62 * masterA);
  }
  return { artX, artY, artW, artH, fgPx: mx * 5 * k, fgPy: my * 3 * k };
}

let last = performance.now();
let clock = 2.4;

function frame(now) {
  requestAnimationFrame(frame);
  const dt = frozen ? 0 : Math.min(0.05, (now - last) / 1000);
  last = now;
  clock += dt;
  if (rippleT < 1) rippleT = Math.min(1, rippleT + dt * 1.8);

  mx += (targetMx - mx) * Math.min(1, dt * 5);
  my += (targetMy - my) * Math.min(1, dt * 5);

  const w = window.innerWidth;
  const h = window.innerHeight;
  const isMobile = h < 560;
  // PC scale untouched; Mobile uses phone-friendly scale so text is big & legible!
  const k = isMobile
    ? clamp(Math.min(w / 844, h / 390), 0.92, 1.30)
    : clamp(Math.min(w / 1280, h / 720), 0.85, 1.55);
  const tk = isMobile ? k * 1.06 : k; // Extra typography legibility boost on mobile

  ctx.fillStyle = '#060504';
  ctx.fillRect(0, 0, w, h);

  if (mode === 'title' || mode === 'title_exit') {
    if (mode === 'title_exit') {
      exitTimer += dt;
      if (exitTimer >= 0.78) {
        mode = 'cold_open';
        quoteIdx = 0;
        quotePhase = 'fade_in';
        phaseTimer = 0;
      }
    }
    const exitP = mode === 'title_exit' ? clamp(exitTimer / 0.78, 0, 1) : 0;
    const masterA = 1 - exitP * exitP;
    const spinBoost = exitP * 1.8;

    const { artX, artY, artW, artH, fgPx, fgPy } = drawBlackGoldScene(w, h, isMobile ? k * 0.75 : k, masterA);
    const tx = artX + artW * 0.435 + fgPx;
    const ty = artY + artH * (isMobile ? 0.25 : 0.31) + fgPy - exitP * 16 * k;

    const ringScale = isMobile ? k * 0.74 : k;
    drawRotatedImage(imgRing, tx, ty - 6 * ringScale, 250 * ringScale, -clock * 0.035 - spinBoost, 0.20 * masterA);
    drawRotatedImage(imgDial, tx, ty - 6 * ringScale, 186 * ringScale, clock * 0.02 + spinBoost * 0.6, 0.12 * masterA);

    const scrim = ctx.createRadialGradient(tx, ty, 12 * ringScale, tx, ty, 108 * ringScale);
    scrim.addColorStop(0, \`rgba(6,5,4,\${0.92 * masterA})\`);
    scrim.addColorStop(0.65, \`rgba(6,5,4,\${0.68 * masterA})\`);
    scrim.addColorStop(1, 'rgba(6,5,4,0)');
    ctx.fillStyle = scrim;
    ctx.beginPath(); ctx.arc(tx, ty, 108 * ringScale, 0, Math.PI * 2); ctx.fill();

    // Rift needle
    ctx.save();
    const needleGrad = ctx.createLinearGradient(tx, ty - 46 * ringScale, tx, ty + 30 * ringScale);
    needleGrad.addColorStop(0, 'rgba(248,222,168,0)');
    needleGrad.addColorStop(0.5, \`rgba(248,222,168,\${0.75 * masterA})\`);
    needleGrad.addColorStop(1, 'rgba(248,222,168,0)');
    ctx.strokeStyle = needleGrad;
    ctx.lineWidth = 1.2;
    ctx.beginPath(); ctx.moveTo(tx, ty - 46 * ringScale); ctx.lineTo(tx, ty + 30 * ringScale); ctx.stroke();
    ctx.restore();
    drawRotatedImage(imgSpark, tx, ty - 8 * ringScale, 22 * ringScale, 0, 0.8 * masterA);

    const titleSize = Math.round((isMobile ? 46 : 58) * k);
    const titleGap = (isMobile ? 44 : 56) * k;
    ctx.save();
    ctx.font = \`700 \${titleSize}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.shadowColor = 'rgba(232,184,111,0.55)'; ctx.shadowBlur = 16 * k;
    ctx.fillStyle = \`rgba(248,222,168,\${masterA})\`;
    ctx.fillText('时', tx - titleGap, ty - 8 * ringScale);
    ctx.fillText('隙', tx + titleGap, ty - 8 * ringScale);
    ctx.restore();

    const subY = ty + (isMobile ? 31 : 42) * k;
    drawOrnament(tx, subY, (isMobile ? 132 : 155) * k, (isMobile ? 74 : 80) * k, 0.78 * masterA);
    ctx.save();
    ctx.font = \`700 \${Math.round((isMobile ? 11.5 : 11.5) * tk)}px 'HudCinzel', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(232,184,111,\${0.90 * masterA})\`;
    ctx.fillText('C H R O N O   R I F T', tx, subY);
    ctx.restore();

    ctx.save();
    const tagSize = Math.round((isMobile ? 15 : 14.5) * tk);
    ctx.font = \`700 \${tagSize}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(242,232,210,\${0.90 * masterA})\`;
    if (isMobile) {
      ctx.fillText('时间定格在毁灭前夜', tx, subY + 26 * k);
      ctx.fillText('直到她敲碎了伪神的圣像', tx, subY + 48 * k);
    } else {
      ctx.fillText('时间定格在毁灭前夜，直到她敲碎了伪神的圣像', tx, ty + 76 * k);
    }
    ctx.restore();

    const btnW = (isMobile ? 196 : 208) * k, btnH = (isMobile ? 38 : 38) * k;
    const btnX = tx - btnW * 0.5;
    const btnY = isMobile ? (subY + 70 * k) : (ty + 114 * k);
    ctx.save();
    drawChamferRect(btnX, btnY, btnW, btnH, 7 * k);
    ctx.fillStyle = \`rgba(12,10,8,\${0.82 * masterA})\`; ctx.fill();
    ctx.strokeStyle = \`rgba(232,184,111,\${0.82 * masterA})\`; ctx.lineWidth = 1.2; ctx.stroke();
    drawDiamond(btnX + 18 * k, btnY + btnH * 0.5, 3.2 * k, '#F8DEA8', 0.9 * masterA);
    drawDiamond(btnX + btnW - 18 * k, btnY + btnH * 0.5, 3.2 * k, '#F8DEA8', 0.9 * masterA);
    ctx.font = \`700 \${Math.round((isMobile ? 15.5 : 14) * tk)}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(248,222,168,\${masterA})\`;
    ctx.fillText('开 启 旅 途', tx, btnY + btnH * 0.5 + 0.5);
    ctx.restore();
  } else if (mode === 'cold_open') {
    const q = QUOTES[quoteIdx];
    phaseTimer += dt;
    const totalChars = q.lines.reduce((s, l) => s + Array.from(l).length, 0);
    const inDur = totalChars * 0.042 + 0.56;
    const outDur = totalChars * 0.026 + 0.54;
    if (!frozen) {
      if (quotePhase === 'fade_in' && phaseTimer >= inDur) { quotePhase = 'hold'; phaseTimer = 0; }
      else if (quotePhase === 'hold' && phaseTimer >= q.hold) { quotePhase = 'fade_out'; phaseTimer = 0; }
      else if (quotePhase === 'fade_out' && phaseTimer >= outDur) {
        if (quoteIdx < QUOTES.length - 1) { quoteIdx++; quotePhase = 'fade_in'; phaseTimer = 0; }
        else { mode = 'loading'; tipTimer = 0; }
      }
    }
    const cx = w * 0.5, cy = h * 0.5;
    const wmSize = Math.min(w, h) * (isMobile ? 0.82 : 0.68);
    drawRotatedImage(imgRing, cx, cy, wmSize, -clock * 0.025, 0.065);
    drawRotatedImage(imgDial, cx, cy, wmSize * 0.72, clock * 0.015, 0.045);

    const fontSize = Math.round((isMobile ? (q.gold ? 24 : 22) : (q.gold ? 22 : 20)) * tk);
    const lineH = fontSize * 1.95;
    const startY = cy - (q.lines.length - 1) * lineH * 0.5 - 6 * k;
    ctx.save();
    ctx.font = \`700 \${fontSize}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = q.gold ? '#F8DEA8' : '#F2E8D2';
    q.lines.forEach((l, li) => ctx.fillText(l, cx, startY + li * lineH));
    ctx.restore();

    const progY = h - (isMobile ? 28 : 44) * k;
    for (let i = 0; i < QUOTES.length; i++) {
      const px = cx + (i - (QUOTES.length - 1) * 0.5) * 18 * k;
      drawDiamond(px, progY, (i === quoteIdx ? 4.0 : 2.5) * k, i === quoteIdx ? '#F8DEA8' : '#8C7348', i === quoteIdx ? 0.92 : 0.35);
    }
    ctx.save();
    ctx.font = \`700 \${Math.round((isMobile ? 14 : 12) * tk)}px 'HudSerif', serif\`;
    ctx.textAlign = 'right'; ctx.textBaseline = 'middle';
    ctx.fillStyle = 'rgba(232,184,111,0.65)';
    ctx.fillText('轻触继续', w - (isMobile ? 28 : 56) * k, progY);
    ctx.restore();
  } else if (mode === 'loading') {
    // ================================================================
    // Step 3: Black-Gold Illustration + Roman Clock Circular Loading Ring
    //         + Progress Bar + Click-to-Switch Poetic Lore Tips!
    // ================================================================
    if (!frozen) {
      progress = (progress + dt * 0.08) % 1.0;
      tipTimer += dt;
      if (tipSwitching && tipTimer >= 0.32) {
        tipSwitching = false;
        tipIdx = (tipIdx + 1) % LOADING_TIPS.length;
        tipTimer = 0;
      } else if (!tipSwitching && tipTimer >= 5.5) {
        tipSwitching = true;
        tipTimer = 0;
      }
    }

    const { artX, artY, artW, artH, fgPx, fgPy } = drawBlackGoldScene(w, h, isMobile ? k * 0.75 : k, 1.0);
    const tx = artX + artW * 0.432 + fgPx;
    const ringScale = isMobile ? k * 0.68 : k;
    const ringCy = artY + artH * (isMobile ? 0.23 : 0.27) + fgPy;

    // 1. Roman Clock Circular Loading Ring
    const outerSz = 170 * ringScale;
    const dialSz = 128 * ringScale;
    const arcR = 66 * ringScale;

    // Obsidian soft scrim behind clock & text so everything is razor-legible
    const scrim = ctx.createRadialGradient(tx, ringCy + 35 * ringScale, 15 * ringScale, tx, ringCy + 35 * ringScale, 185 * ringScale);
    scrim.addColorStop(0, 'rgba(6,5,4,0.92)');
    scrim.addColorStop(0.7, 'rgba(6,5,4,0.68)');
    scrim.addColorStop(1, 'rgba(6,5,4,0)');
    ctx.fillStyle = scrim;
    ctx.beginPath(); ctx.arc(tx, ringCy + 35 * ringScale, 185 * ringScale, 0, Math.PI * 2); ctx.fill();

    drawRotatedImage(imgRing, tx, ringCy, outerSz, clock * 0.06, 0.32);
    drawRotatedImage(imgDial, tx, ringCy, dialSz, 0, 0.52);

    // Clock Hands sweeping with progress!
    const TAU = Math.PI * 2;
    drawRotatedImage(imgHour, tx, ringCy, dialSz * 0.92, progress * TAU, 0.72);
    drawRotatedImage(imgMin, tx, ringCy, dialSz * 0.96, progress * TAU * 4 + clock * 0.6, 0.85);

    // Circular Progress Arc + Leading Starlight Spark
    ctx.save();
    ctx.strokeStyle = 'rgba(232,184,111,0.20)';
    ctx.lineWidth = 2.0 * ringScale;
    ctx.beginPath(); ctx.arc(tx, ringCy, arcR, 0, TAU); ctx.stroke();

    const startAng = -Math.PI * 0.5;
    const endAng = startAng + clamp(progress, 0.01, 1) * TAU;
    ctx.shadowColor = 'rgba(248,222,168,0.75)';
    ctx.shadowBlur = 8 * ringScale;
    ctx.strokeStyle = '#F8DEA8';
    ctx.lineWidth = 2.8 * ringScale;
    ctx.lineCap = 'round';
    ctx.beginPath(); ctx.arc(tx, ringCy, arcR, startAng, endAng); ctx.stroke();
    ctx.restore();

    const tipX = tx + Math.cos(endAng) * arcR;
    const tipY = ringCy + Math.sin(endAng) * arcR;
    drawRotatedImage(imgSpark, tipX, tipY, 22 * ringScale, clock * 1.2, 0.95);

    // Percentage Badge right below outer ring
    const pctText = Math.round(progress * 100) + '%';
    const pctY = ringCy + outerSz * 0.5 + (isMobile ? 9 : 12) * ringScale;
    ctx.save();
    ctx.font = \`700 \${Math.round((isMobile ? 14.5 : 15) * tk)}px 'HudCinzel', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = '#F8DEA8';
    ctx.shadowColor = '#060504'; ctx.shadowBlur = 6;
    ctx.fillText(pctText, tx, pctY);
    ctx.restore();

    // 2. Stage Status + Sleek Black-Gold Progress Bar
    const statusY = pctY + (isMobile ? 19 : 24) * k;
    ctx.save();
    ctx.font = \`700 \${Math.round((isMobile ? 13.5 : 13.5) * tk)}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = 'rgba(232,184,111,0.92)';
    ctx.fillText('正在构筑时间切片 · 生成遗迹与客栈结构……', tx, statusY);
    ctx.restore();

    const barW = (isMobile ? 220 : 290) * k;
    const barH = Math.max(3, 4 * ringScale);
    const barX = tx - barW * 0.5;
    const barY = statusY + (isMobile ? 13 : 17) * k;

    ctx.save();
    ctx.fillStyle = 'rgba(20,16,12,0.9)';
    ctx.strokeStyle = 'rgba(232,184,111,0.40)';
    ctx.lineWidth = 1;
    ctx.fillRect(barX, barY, barW, barH);
    ctx.strokeRect(barX, barY, barW, barH);

    const fillW = barW * clamp(progress, 0, 1);
    if (fillW > 1) {
      const bg = ctx.createLinearGradient(barX, barY, barX + fillW, barY);
      bg.addColorStop(0, 'rgba(196,146,72,0.85)');
      bg.addColorStop(1, '#F8DEA8');
      ctx.fillStyle = bg;
      ctx.fillRect(barX, barY, fillW, barH);
      drawRotatedImage(imgSpark, barX + fillW, barY + barH * 0.5, 16 * ringScale, 0, 0.9);
    }
    drawDiamond(barX - 6 * k, barY + barH * 0.5, 2.8 * ringScale, '#E8B86F', 0.85);
    drawDiamond(barX + barW + 6 * k, barY + barH * 0.5, 2.8 * ringScale, '#E8B86F', 0.85);
    ctx.restore();

    // 3. Poetic Lore / Gameplay Tip (Click to switch!)
    let tipAlpha = 1;
    if (tipSwitching) tipAlpha = clamp(1 - tipTimer / 0.30, 0, 1);
    else tipAlpha = clamp(tipTimer / 0.45, 0, 1);

    const tipEntry = LOADING_TIPS[tipIdx];
    const tipLines = isMobile ? tipEntry.mobile : tipEntry.pc;
    const tipFontSize = Math.round((isMobile ? 14.5 : 15.5) * tk);
    const tipLineH = tipFontSize * 1.48;
    const tipStartY = barY + (isMobile ? 20 : 30) * k;
    ctx.save();
    ctx.font = \`700 \${tipFontSize}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(242,232,210,\${0.92 * tipAlpha})\`;
    ctx.shadowColor = '#060504'; ctx.shadowBlur = 6;
    tipLines.forEach((lineStr, i) => ctx.fillText(lineStr, tx, tipStartY + i * tipLineH));
    ctx.restore();

    const switchHintY = tipStartY + (tipLines.length - 1) * tipLineH + (isMobile ? 20 : 26) * k;
    ctx.save();
    ctx.font = \`700 \${Math.round((isMobile ? 12 : 12) * tk)}px 'HudSerif', serif\`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(232,184,111,\${0.55 + 0.25 * Math.sin(clock * 2.4)})\`;
    ctx.fillText('◆  轻触画面 · 切换旅途小贴士  ◆', tx, switchHintY);
    ctx.restore();
  }

  if (rippleT < 1) {
    ctx.save();
    ctx.strokeStyle = \`rgba(248,222,168,\${(1 - rippleT) * 0.65})\`;
    ctx.lineWidth = 1.6 * (1 - rippleT);
    ctx.beginPath(); ctx.arc(clickX, clickY, rippleT * 140, 0, Math.PI * 2); ctx.stroke();
    ctx.restore();
  }
}
requestAnimationFrame(frame);
</script>
</body>
</html>
`;

fs.writeFileSync("prototype/opening-preview.html", html, "utf8");
console.log("Generated prototype/opening-preview.html, size:", html.length);
