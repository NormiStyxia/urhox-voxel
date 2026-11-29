const fs = require('fs');

const bgB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/opening/title_black_gold.png").toString("base64");
const ringB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_ring.png").toString("base64");
const dialB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_dial.png").toString("base64");
const sparkB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/rewind/rewind_spark.png").toString("base64");
const serifB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/HudSerif-Bold.ttf").toString("base64");
const cinzelB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/HudCinzel-Bold.ttf").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 黑金开场画面与衬线体粒子显影预览</title>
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
    display: flex;
    justify-content: center;
    align-items: center;
  }
  canvas {
    width: 100vw;
    height: 100vh;
    display: block;
    cursor: none;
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
const imgSpark = loadImg("${sparkB64}");

const QUOTES = [
  { lines: ["大时钟碎裂的那天，长河停止了奔流。"], hold: 2.0 },
  { lines: ["每一座孤岛，都成为被永恒定格的切片。"], hold: 2.0 },
  { lines: ["神火在远方永恒焚烧，伪神在祭坛长眠。"], hold: 2.0 },
  { lines: ["醒来吧……诺米。", "敲碎停滞的假象，让世界的钟摆再次跳动。"], hold: 2.6, gold: true }
];

const params = new URLSearchParams(location.search);
let mode = params.get('mode') || 'title'; // title | title_exit | cold_open
let quoteIdx = parseInt(params.get('q') || '0', 10);
let quotePhase = params.get('phase') || 'fade_in'; // fade_in | hold | fade_out
let phaseTimer = parseFloat(params.get('t') || '0');
let frozen = params.get('freeze') === '1';

let mx = 0, my = 0, targetMx = 0, targetMy = 0;
let cursorX = window.innerWidth * 0.44, cursorY = window.innerHeight * 0.48;
let exitTimer = 0;
let clickX = window.innerWidth * 0.44, clickY = window.innerHeight * 0.48;
let hoverBtn = false;

window.addEventListener('mousemove', e => {
  cursorX = e.clientX;
  cursorY = e.clientY;
  targetMx = (e.clientX / window.innerWidth - 0.5) * 2;
  targetMy = (e.clientY / window.innerHeight - 0.5) * 2;
});

window.addEventListener('mousedown', e => {
  clickX = e.clientX;
  clickY = e.clientY;
  if (mode === 'title') {
    mode = 'title_exit';
    exitTimer = 0;
  } else if (mode === 'cold_open') {
    if (quotePhase !== 'fade_out') {
      quotePhase = 'fade_out';
      phaseTimer = 0;
    }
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
  ctx.save();
  for (const side of [-1, 1]) {
    const x0 = cx + side * gap;
    const x1 = cx + side * halfW;
    const g = ctx.createLinearGradient(x0, cy, x1, cy);
    g.addColorStop(0, \`rgba(232,184,111,\${0.85 * alpha})\`);
    g.addColorStop(1, 'rgba(232,184,111,0)');
    ctx.fillStyle = g;
    ctx.fillRect(Math.min(x0, x1), cy - 0.5, Math.abs(x1 - x0), 1.1);
    if (gap > 0) drawDiamond(x0 + side * 4, cy, 2.6, '#E8B86F', alpha * 0.9);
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

let last = performance.now();
let clock = 2.4;

function frame(now) {
  requestAnimationFrame(frame);
  const dt = frozen ? 0 : Math.min(0.05, (now - last) / 1000);
  last = now;
  clock += dt;

  mx += (targetMx - mx) * Math.min(1, dt * 5);
  my += (targetMy - my) * Math.min(1, dt * 5);

  const w = window.innerWidth;
  const h = window.innerHeight;
  const k = Math.max(0.85, Math.min(1.45, Math.min(w / 1280, h / 720)));

  // Base obsidian fill (#060504 matches artwork background seamlessly)
  ctx.fillStyle = '#060504';
  ctx.fillRect(0, 0, w, h);

  if (mode === 'title' || mode === 'title_exit') {
    if (mode === 'title_exit') {
      exitTimer += dt;
      if (exitTimer >= 0.8) {
        mode = 'cold_open';
        quoteIdx = 0;
        quotePhase = 'fade_in';
        phaseTimer = 0;
      }
    }
    const exitP = mode === 'title_exit' ? clamp(exitTimer / 0.8, 0, 1) : 0;
    const masterA = 1 - exitP * exitP;

    // Fit 1536x864 artwork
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
    const fgPx = mx * 5 * k;
    const fgPy = my * 3 * k;

    if (imgBg.complete && imgBg.naturalWidth) {
      ctx.save();
      ctx.globalAlpha = masterA;
      ctx.drawImage(imgBg, artX + bgPx, artY + bgPy, artW, artH);
      ctx.restore();
    }

    // Extend seamless horizon line across ultrawide viewports
    const horizonY = artY + bgPy + artH * 0.9045;
    ctx.save();
    ctx.strokeStyle = \`rgba(232,184,111,\${0.88 * masterA})\`;
    ctx.lineWidth = 1.3;
    ctx.beginPath();
    ctx.moveTo(0, horizonY);
    ctx.lineTo(w, horizonY);
    ctx.stroke();
    ctx.restore();

    // Dynamic rotating astrolabe ring subtle overlay at upper-left clock
    const ulX = artX + bgPx + artW * 0.156;
    const ulY = artY + bgPy + artH * 0.015;
    const spinBoost = exitP * 1.8;
    drawRotatedImage(imgRing, ulX, ulY, artH * 0.56, clock * 0.04 + spinBoost, 0.22 * masterA);

    // Floating golden dust sparks rising from ruins & characters
    for (let i = 1; i <= 26; i++) {
      const life = (i * 0.618034 + clock * (0.045 + (i % 3) * 0.012)) % 1;
      const zoneRight = (i % 3 === 0);
      const normX = zoneRight
        ? 0.60 + ((i * 0.371) % 0.34)
        : 0.06 + ((i * 0.293) % 0.46);
      const baseNormY = zoneRight ? 0.88 : 0.84;
      const sx = artX + bgPx + artW * normX + Math.sin(clock * 0.9 + i * 1.7) * 8 * k;
      const sy = artY + bgPy + artH * (baseNormY - life * 0.55);
      const sa = Math.sin(life * Math.PI) * 0.65 * masterA;
      drawRotatedImage(imgSpark, sx, sy, (8 + (i % 4) * 3) * k, clock * 0.3 + i, sa);
    }

    // Twinkling sky stars
    const stars = [[0.208, 0.273, 18], [0.056, 0.296, 14], [0.348, 0.036, 14], [0.928, 0.181, 20]];
    for (let i = 0; i < stars.length; i++) {
      const [nx, ny, sz] = stars[i];
      const pulse = 0.25 + 0.55 * (0.5 + 0.5 * Math.sin(clock * 2.2 + i * 1.9));
      drawRotatedImage(imgSpark, artX + bgPx + artW * nx, artY + bgPy + artH * ny, sz * k, 0, pulse * masterA);
    }

    // ================================================================
    // Editorial Center-Upper Title Emblem (in pure dark sky negative space)
    // ================================================================
    const tx = artX + artW * 0.44 + fgPx;
    const ty = artY + artH * 0.31 + fgPy - exitP * 18 * k;

    // Subtle rotating astrolabe halo behind title
    drawRotatedImage(imgRing, tx, ty - 6 * k, 250 * k, -clock * 0.035 - spinBoost, 0.18 * masterA);
    drawRotatedImage(imgDial, tx, ty - 6 * k, 186 * k, clock * 0.02 + spinBoost * 0.6, 0.11 * masterA);

    // Soft obsidian radial scrim inside the ring so title characters have 100% clean contrast
    const scrim = ctx.createRadialGradient(tx, ty, 12 * k, tx, ty, 108 * k);
    scrim.addColorStop(0, \`rgba(6,5,4,\${0.92 * masterA})\`);
    scrim.addColorStop(0.65, \`rgba(6,5,4,\${0.68 * masterA})\`);
    scrim.addColorStop(1, 'rgba(6,5,4,0)');
    ctx.fillStyle = scrim;
    ctx.beginPath();
    ctx.arc(tx, ty, 108 * k, 0, Math.PI * 2);
    ctx.fill();

    // Warm golden ambient aura behind title
    const aura = ctx.createRadialGradient(tx, ty - 8 * k, 4 * k, tx, ty - 8 * k, 95 * k);
    aura.addColorStop(0, \`rgba(232,184,111,\${0.16 * masterA})\`);
    aura.addColorStop(1, 'rgba(232,184,111,0)');
    ctx.fillStyle = aura;
    ctx.beginPath();
    ctx.arc(tx, ty - 8 * k, 95 * k, 0, Math.PI * 2);
    ctx.fill();

    // Vertical Rift Needle & 4-point Star between 时 and 隙
    ctx.save();
    const needleGrad = ctx.createLinearGradient(tx, ty - 52 * k, tx, ty + 34 * k);
    needleGrad.addColorStop(0, 'rgba(248,222,168,0)');
    needleGrad.addColorStop(0.5, \`rgba(248,222,168,\${0.75 * masterA})\`);
    needleGrad.addColorStop(1, 'rgba(248,222,168,0)');
    ctx.strokeStyle = needleGrad;
    ctx.lineWidth = 1.2;
    ctx.beginPath();
    ctx.moveTo(tx, ty - 52 * k);
    ctx.lineTo(tx, ty + 34 * k);
    ctx.stroke();
    ctx.restore();
    drawRotatedImage(imgSpark, tx, ty - 10 * k, 24 * k, 0, (0.65 + 0.25 * Math.sin(clock * 2.4)) * masterA);

    // Main Serif Title: 时   隙
    ctx.save();
    const titleSize = Math.round(58 * k);
    ctx.font = \`700 \${titleSize}px 'HudSerif', serif\`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';

    // Blurred golden halo pass
    ctx.shadowColor = 'rgba(232,184,111,0.55)';
    ctx.shadowBlur = 18 * k + exitP * 24 * k;
    ctx.fillStyle = \`rgba(248,222,168,\${masterA})\`;
    ctx.fillText('时', tx - 56 * k, ty - 10 * k);
    ctx.fillText('隙', tx + 56 * k, ty - 10 * k);
    ctx.shadowBlur = 0;
    ctx.restore();

    // Cinzel Subtitle + Ornaments
    const subY = ty + 42 * k;
    drawOrnament(tx, subY, 155 * k, 82 * k, 0.78 * masterA);
    ctx.save();
    ctx.font = \`700 \${Math.round(11.5 * k)}px 'HudCinzel', serif\`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(232,184,111,\${0.88 * masterA})\`;
    ctx.fillText('C H R O N O   R I F T', tx, subY);
    ctx.restore();

    // Poetic Serif Tagline (NO sans-serif!)
    const tagY = ty + 76 * k;
    ctx.save();
    ctx.font = \`700 \${Math.round(14.5 * k)}px 'HudSerif', serif\`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(242,232,210,\${0.86 * masterA})\`;
    ctx.fillText('时间定格在毁灭前夜，直到她敲碎了伪神的圣像', tx, tagY);
    ctx.restore();

    // Interactive Black-Gold Filigree CTA Plaque
    const btnW = 208 * k, btnH = 38 * k;
    const btnX = tx - btnW * 0.5, btnY = ty + 114 * k;
    hoverBtn = cursorX >= btnX && cursorX <= btnX + btnW && cursorY >= btnY && cursorY <= btnY + btnH;
    const breathe = 0.72 + 0.28 * (0.5 + 0.5 * Math.sin(clock * 2.6));
    const btnGlow = hoverBtn ? 1.0 : breathe;

    ctx.save();
    drawChamferRect(btnX, btnY, btnW, btnH, 7 * k);
    ctx.fillStyle = \`rgba(12,10,8,\${0.78 * masterA})\`;
    ctx.fill();
    ctx.strokeStyle = \`rgba(232,184,111,\${(0.45 + 0.45 * btnGlow) * masterA})\`;
    ctx.lineWidth = hoverBtn ? 1.5 : 1.1;
    ctx.stroke();

    drawChamferRect(btnX + 3.5 * k, btnY + 3.5 * k, btnW - 7 * k, btnH - 7 * k, 4.5 * k);
    ctx.strokeStyle = \`rgba(232,184,111,\${0.22 * masterA})\`;
    ctx.lineWidth = 0.8;
    ctx.stroke();

    drawDiamond(btnX + 18 * k, btnY + btnH * 0.5, 3.2 * k, '#F8DEA8', btnGlow * masterA);
    drawDiamond(btnX + btnW - 18 * k, btnY + btnH * 0.5, 3.2 * k, '#F8DEA8', btnGlow * masterA);

    ctx.font = \`700 \${Math.round(14 * k)}px 'HudSerif', serif\`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = \`rgba(248,222,168,\${(0.82 + 0.18 * btnGlow) * masterA})\`;
    ctx.fillText('开 启 旅 途', tx, btnY + btnH * 0.5 + 0.5);
    ctx.restore();

    // Click Shockwave Ripple during title_exit
    if (exitP > 0) {
      ctx.save();
      ctx.strokeStyle = \`rgba(248,222,168,\${(1 - exitP) * 0.75})\`;
      ctx.lineWidth = 2 * (1 - exitP);
      ctx.beginPath();
      ctx.arc(clickX, clickY, exitP * 320 * k, 0, Math.PI * 2);
      ctx.stroke();
      ctx.restore();
    }
  } else if (mode === 'cold_open') {
    // ================================================================
    // Cold Open Mystery Verses: Pure Serif + Per-Char Appear & Dissolve VFX
    // ================================================================
    const q = QUOTES[quoteIdx];
    phaseTimer += dt;
    const totalChars = q.lines.reduce((s, l) => s + Array.from(l).length, 0);
    const inDur = totalChars * 0.042 + 0.58;
    const outDur = totalChars * 0.026 + 0.56;

    if (!frozen) {
      if (quotePhase === 'fade_in' && phaseTimer >= inDur) {
        quotePhase = 'hold';
        phaseTimer = 0;
      } else if (quotePhase === 'hold' && phaseTimer >= q.hold) {
        quotePhase = 'fade_out';
        phaseTimer = 0;
      } else if (quotePhase === 'fade_out' && phaseTimer >= outDur) {
        quoteIdx = (quoteIdx + 1) % QUOTES.length;
        quotePhase = 'fade_in';
        phaseTimer = 0;
      }
    }

    const cx = w * 0.5, cy = h * 0.5;
    // Ghostly rotating astrolabe watermark in the abyss
    const wmSize = Math.min(w, h) * 0.68;
    drawRotatedImage(imgRing, cx, cy, wmSize, -clock * 0.025, 0.065);
    drawRotatedImage(imgDial, cx, cy, wmSize * 0.72, clock * 0.015, 0.045);

    // Subtle rising golden embers in background
    for (let i = 1; i <= 14; i++) {
      const life = (i * 0.618034 + clock * 0.04) % 1;
      const sx = cx + Math.sin(i * 2.39996) * w * 0.36;
      const sy = cy + (0.5 - life) * h * 0.68;
      drawRotatedImage(imgSpark, sx, sy, 9 * k, 0, Math.sin(life * Math.PI) * 0.32);
    }

    const fontSize = Math.round((q.gold ? 22 : 20) * k);
    ctx.font = \`700 \${fontSize}px 'HudSerif', serif\`;
    ctx.textBaseline = 'middle';
    ctx.textAlign = 'center';

    const lineH = fontSize * 2.05;
    const startY = cy - (q.lines.length - 1) * lineH * 0.5 - 8 * k;
    const tracking = 2.5 * k;

    let globalCharIdx = 0;
    for (let li = 0; li < q.lines.length; li++) {
      const chars = Array.from(q.lines[li]);
      const widths = chars.map(ch => ctx.measureText(ch).width);
      const totalW = widths.reduce((a, b) => a + b, 0) + Math.max(0, chars.length - 1) * tracking;
      let curX = cx - totalW * 0.5;
      const baseLineY = startY + li * lineH;

      for (let ci = 0; ci < chars.length; ci++) {
        const ch = chars[ci];
        const cw = widths[ci];
        const charCx = curX + cw * 0.5;
        curX += cw + tracking;
        globalCharIdx++;

        let crispA = 1, glowA = 0, dy = 0, sparkA = 0;
        if (quotePhase === 'fade_in') {
          const u = clamp((phaseTimer - (globalCharIdx - 1) * 0.042) / 0.56, 0, 1);
          const ease = 1 - Math.pow(1 - u, 3);
          crispA = ease * ease;
          glowA = Math.sin(u * Math.PI) * 0.85;
          dy = (1 - ease) * 11 * k;
          if (u > 0.12 && u < 0.52) {
            sparkA = Math.sin((u - 0.12) / 0.40 * Math.PI) * 0.72;
          }
        } else if (quotePhase === 'hold') {
          crispA = 1;
          glowA = q.gold ? (0.25 + 0.15 * Math.sin(clock * 2.5)) : 0.12;
          dy = 0;
        } else if (quotePhase === 'fade_out') {
          const u = clamp((phaseTimer - (globalCharIdx - 1) * 0.026) / 0.54, 0, 1);
          const ease = u * u * (3 - 2 * u);
          crispA = Math.pow(Math.max(0, 1 - u * 1.4), 1.6);
          glowA = Math.sin(u * Math.PI) * 0.80;
          dy = -ease * 14 * k;
          if (u > 0.1 && u < 0.85 && (globalCharIdx % 2 === 0)) {
            const spX = charCx + Math.sin(globalCharIdx * 3.1 + u * 5) * 7 * k;
            const spY = baseLineY + dy - u * 18 * k;
            drawRotatedImage(imgSpark, spX, spY, 12 * k, u * 2, Math.sin((u - 0.1) / 0.75 * Math.PI) * 0.65);
          }
        }

        if (glowA > 0.01) {
          ctx.save();
          ctx.font = \`700 \${fontSize}px 'HudSerif', serif\`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.shadowColor = 'rgba(248,222,168,0.95)';
          ctx.shadowBlur = 14 * k;
          ctx.fillStyle = \`rgba(248,222,168,\${glowA * 0.65})\`;
          ctx.fillText(ch, charCx, baseLineY + dy);
          ctx.restore();
        }
        if (crispA > 0.005) {
          ctx.save();
          ctx.font = \`700 \${fontSize}px 'HudSerif', serif\`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillStyle = q.gold
            ? \`rgba(248,222,168,\${crispA})\`
            : \`rgba(242,232,210,\${crispA})\`;
          ctx.fillText(ch, charCx, baseLineY + dy);
          ctx.restore();
        }
        if (sparkA > 0.02) {
          drawRotatedImage(imgSpark, charCx, baseLineY + dy - 2 * k, 20 * k, 0, sparkA);
        }
      }
    }

    // Ornament divider beneath text
    let ornScale = 1;
    if (quotePhase === 'fade_in') ornScale = clamp(phaseTimer / 0.9, 0, 1);
    else if (quotePhase === 'fade_out') ornScale = clamp(1 - phaseTimer / 0.5, 0, 1);
    const ornY = startY + q.lines.length * lineH + 10 * k;
    drawOrnament(cx, ornY, 140 * k * ornScale, 12 * k, 0.55 * ornScale);
    drawDiamond(cx, ornY, 3 * k, '#E8B86F', 0.75 * ornScale);

    // Bottom 4 verse progress diamonds
    const progY = h - 46 * k;
    for (let i = 0; i < QUOTES.length; i++) {
      const px = cx + (i - (QUOTES.length - 1) * 0.5) * 18 * k;
      const active = i === quoteIdx;
      drawDiamond(px, progY, (active ? 3.8 : 2.4) * k, active ? '#F8DEA8' : '#8C7348', active ? 0.9 : 0.35);
    }
  }

  // Custom Astrolabe Golden Cursor
  ctx.save();
  ctx.strokeStyle = 'rgba(248,222,168,0.45)';
  ctx.lineWidth = 1;
  ctx.beginPath();
  ctx.arc(cursorX, cursorY, 9, 0, Math.PI * 2);
  ctx.stroke();
  drawDiamond(cursorX, cursorY, 2.2, '#F8DEA8', 0.85);
  ctx.restore();
}
requestAnimationFrame(frame);
</script>
</body>
</html>
`;

fs.writeFileSync("prototype/opening-preview.html", html, "utf8");
console.log("Generated prototype/opening-preview.html, size:", html.length);
