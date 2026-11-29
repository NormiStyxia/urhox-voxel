const fs = require('fs');

const nomiB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_nomi_thinking.png").toString("base64");
const longnuB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_longnu_confident.png").toString("base64");
const scrollB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/scroll_dialogue_box.png").toString("base64");
const fontPixelB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ArkPixel-12px-zh_hans.ttf").toString("base64");
const fontSerifB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ForgeSerif-SemiBold.ttf").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 对话框风格 AB 测试 (Dialogue Box AB Test)</title>
<style>
  @font-face {
    font-family: 'ArkPixel12';
    src: url("${fontPixelB64}") format('truetype');
  }
  @font-face {
    font-family: 'ForgeSerif';
    src: url("${fontSerifB64}") format('truetype');
  }

  * { box-sizing: border-box; margin: 0; padding: 0; user-select: none; }
  body {
    background: #060911;
    width: 100vw;
    height: 100vh;
    overflow: hidden;
    font-family: 'ArkPixel12', -apple-system, sans-serif;
    display: flex;
    justify-content: center;
    align-items: center;
  }

  /* 游戏舞台视口 (1280x720 模拟实机场景) */
  #game-stage {
    position: relative;
    width: 100%;
    max-width: 1280px;
    height: 720px;
    background: radial-gradient(circle at 50% 25%, #182234 0%, #060911 100%);
    border: 1px solid #334155;
    box-shadow: 0 25px 60px rgba(0,0,0,0.9);
    overflow: hidden;
  }

  /* 顶部 AB 测试控制栏 */
  .ab-control-bar {
    position: absolute;
    top: 20px;
    left: 50%;
    transform: translateX(-50%);
    display: flex;
    gap: 12px;
    background: rgba(15, 23, 42, 0.9);
    backdrop-filter: blur(8px);
    border: 1px solid #475569;
    padding: 8px 18px;
    border-radius: 30px;
    z-index: 60;
    box-shadow: 0 10px 25px rgba(0,0,0,0.6);
  }
  .ab-btn {
    background: #1e293b;
    color: #94a3b8;
    border: 1px solid #334155;
    padding: 6px 18px;
    border-radius: 20px;
    font-size: 13px;
    font-weight: 700;
    font-family: 'ArkPixel12', sans-serif;
    cursor: pointer;
    transition: all 0.2s ease;
  }
  .ab-btn:hover {
    color: #f8fafc;
    border-color: #64748b;
  }
  .ab-btn.active {
    background: #d97706;
    color: #ffffff;
    border-color: #f59e0b;
    box-shadow: 0 0 14px rgba(245, 158, 11, 0.45);
  }

  .stage-hint {
    position: absolute;
    top: 20px;
    left: 20px;
    background: rgba(15, 23, 42, 0.8);
    border: 1px solid #334155;
    padding: 8px 16px;
    border-radius: 6px;
    font-size: 13px;
    color: #94a3b8;
    z-index: 50;
    font-family: 'ArkPixel12', sans-serif;
  }
  .stage-hint strong { color: #f59e0b; }

  /* ============================================================
     角色立绘：彻底靠左右两侧贴平底边 (bottom: 0px 贴平截断)
     严格避开中央文字安全区！压在最上层 (z-index: 40)
     ============================================================ */
  .portrait-container {
    position: absolute;
    bottom: 0px; /* 严格与屏幕底部对齐贴平！ */
    width: 285px;
    height: 440px;
    pointer-events: none;
    transition: transform 0.38s cubic-bezier(0.16, 1, 0.3, 1), opacity 0.3s ease, filter 0.3s ease;
    opacity: 0;
    transform: translateY(40px);
    z-index: 40;
  }
  .portrait-container img {
    width: 100%;
    height: 100%;
    object-fit: contain;
    object-position: bottom center; /* 图片贴底 */
    image-rendering: pixelated;
    filter: drop-shadow(0 15px 30px rgba(0,0,0,0.75));
  }
  /* 诺米在左侧贴边 */
  .portrait-left {
    left: 10px;
  }
  /* 斯缇希娅在右侧贴边 */
  .portrait-right {
    right: 10px;
  }
  .portrait-active {
    opacity: 1;
    transform: translateY(0);
    filter: drop-shadow(0 0 20px rgba(245, 158, 11, 0.3));
  }
  .portrait-dim {
    opacity: 0.32;
    transform: translateY(18px) scale(0.96);
    filter: brightness(0.4) drop-shadow(0 10px 15px rgba(0,0,0,0.5));
  }

  /* ============================================================
     对话框整体容器：中央安全区宽度 660px (X = 310px ~ 970px)
     绝对没有任何立绘遮挡！支持滑入插入与消散动画
     ============================================================ */
  .dialogue-wrapper {
    position: absolute;
    bottom: 25px;
    left: 50%;
    transform: translateX(-50%) translateY(0);
    width: 660px;
    z-index: 30;
    cursor: pointer;
    transition: transform 0.4s cubic-bezier(0.16, 1, 0.3, 1), opacity 0.35s ease;
  }
  .dialogue-exit {
    opacity: 0;
    transform: translateX(-50%) translateY(35px);
    pointer-events: none;
  }

  /* ------------------------------------------------------------
     【方案 A：复古羊皮卷轴风格 (Scroll)】
     ------------------------------------------------------------ */
  .style-scroll {
    aspect-ratio: 1536 / 601;
  }
  .style-scroll .scroll-bg {
    position: absolute;
    top: 0;
    left: 0;
    width: 100%;
    height: 100%;
    background-image: url("${scrollB64}");
    background-size: 100% 100%;
    background-repeat: no-repeat;
    image-rendering: pixelated;
    filter: drop-shadow(0 14px 28px rgba(0,0,0,0.75));
  }
  .style-scroll .speaker-name {
    position: absolute;
    top: 20%;
    left: 19%;
    width: 20%;
    height: 8%;
    display: flex;
    align-items: center;
    justify-content: flex-start;
    text-align: left;
    font-size: 16px;
    font-weight: 700;
    color: #451a03;
    letter-spacing: 1px;
    z-index: 35;
    font-family: 'ArkPixel12', sans-serif;
    text-shadow: 0 1px 1px rgba(255,255,255,0.5);
  }
  .style-scroll .dialogue-content {
    position: absolute;
    top: 34%;
    left: 10%;
    right: 10%;
    bottom: 20%;
    z-index: 35;
    font-size: 17px;
    line-height: 1.75;
    color: #2b1808;
    font-weight: 600;
    letter-spacing: 0.8px;
    padding: 8px 18px;
    display: flex;
    align-items: center;
    font-family: 'ArkPixel12', sans-serif;
  }
  .style-scroll .next-cursor {
    position: absolute;
    bottom: 18%;
    right: 10%;
    z-index: 35;
    color: #92400e;
    font-size: 13px;
    font-weight: 700;
    font-family: 'ArkPixel12', sans-serif;
    animation: bounce 0.8s infinite alternate;
  }

  /* ------------------------------------------------------------
     【方案 B：时之遗迹线上同款 · 矢量深海军蓝玻璃 (Navy Glass HUD)】
     完全对齐 HudKit.lua / Glass.lua 线上真实规范：
     - 深海军蓝竖向渐变磨砂玻璃 (rgba(26,38,66,0.88) -> rgba(10,16,32,0.95))
     - 八边形切角 (Chamfer 8px)
     - 1px 鎏金发丝边 (C.gold rgba(232,192,112,0.65))
     - 顶部 1px 微白内高光 (rgba(255,255,255,0.12))
     - 冰蓝菱形时间宝石 (C.freeze #88D0FF)
     - 象牙白正文 (C.ivory #F6F0E2) + 1px 黑色错位投影
     ------------------------------------------------------------ */
  .style-hud {
    height: 175px;
    background: linear-gradient(180deg, rgba(26, 38, 66, 0.92) 0%, rgba(10, 16, 32, 0.96) 100%);
    backdrop-filter: blur(14px);
    -webkit-backdrop-filter: blur(14px);
    /* 8px 八边切角 Chamfer */
    clip-path: polygon(
      8px 0%, calc(100% - 8px) 0%,
      100% 8px, 100% calc(100% - 8px),
      calc(100% - 8px) 100%, 8px 100%,
      0% calc(100% - 8px), 0% 8px
    );
    box-shadow: 0 16px 36px rgba(0,0,0,0.85);
  }
  /* 鎏金发丝外边框与顶部微高光 (通过伪元素实现精准切角描边) */
  .style-hud::before {
    content: '';
    position: absolute;
    inset: 0;
    clip-path: polygon(
      8px 0%, calc(100% - 8px) 0%,
      100% 8px, 100% calc(100% - 8px),
      calc(100% - 8px) 100%, 8px 100%,
      0% calc(100% - 8px), 0% 8px
    );
    border: 1px solid rgba(232, 192, 112, 0.65); /* C.gold 发丝边 */
    pointer-events: none;
    z-index: 34;
  }
  /* 顶部 1px 细微高光 */
  .style-hud::after {
    content: '';
    position: absolute;
    top: 1px;
    left: 10px;
    right: 10px;
    height: 1px;
    background: linear-gradient(90deg, transparent 0%, rgba(255,255,255,0.2) 20%, rgba(255,255,255,0.2) 80%, transparent 100%);
    pointer-events: none;
    z-index: 35;
  }

  /* 方案 B 姓名铭牌：内嵌在对话框左上方，带冰蓝时间宝石 */
  .style-hud .speaker-name {
    position: absolute;
    top: 14px;
    left: 28px;
    height: 28px;
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 16px;
    font-weight: 700;
    color: #e8c070; /* C.gold 线上规范金 */
    letter-spacing: 1.2px;
    z-index: 45;
    font-family: 'ForgeSerif', 'ArkPixel12', serif;
    text-shadow: 1px 1px 0 #080c18;
  }
  /* 冰蓝时间菱形宝石 (C.freeze) */
  .style-hud .speaker-name .hud-gem {
    width: 8px;
    height: 8px;
    background: #88d0ff;
    transform: rotate(45deg);
    box-shadow: 0 0 8px #88d0ff;
    border: 1px solid #ffffff;
  }

  /* 方案 B 对话正文：绝对安全的居中区域，绝不遮挡！ */
  .style-hud .dialogue-content {
    position: absolute;
    top: 48px;
    left: 28px;
    right: 28px;
    bottom: 20px;
    z-index: 35;
    font-size: 18px;
    line-height: 1.85;
    color: #f6f0e2; /* C.ivory 线上规范象牙白 */
    font-weight: 500;
    letter-spacing: 0.8px;
    display: flex;
    align-items: center;
    font-family: 'ArkPixel12', sans-serif;
    text-shadow: 1px 1px 0 #080c18;
  }

  /* 方案 B 继续光标：金色菱形晶石 */
  .style-hud .next-cursor {
    position: absolute;
    bottom: 10px;
    right: 22px;
    z-index: 35;
    color: #e8c070;
    font-size: 13px;
    font-weight: 700;
    font-family: 'ArkPixel12', sans-serif;
    display: flex;
    align-items: center;
    gap: 4px;
    animation: bounce 0.8s infinite alternate;
  }
  .style-hud .next-cursor span {
    display: inline-block;
    width: 6px;
    height: 6px;
    background: #e8c070;
    transform: rotate(45deg);
  }

  @keyframes bounce {
    from { transform: translateY(0); }
    to { transform: translateY(-4px); }
  }
</style>
</head>
<body>

<div id="game-stage">
  <!-- 顶部 AB 测试切换条 -->
  <div class="ab-control-bar">
    <button id="btn-style-scroll" class="ab-btn active" onclick="switchStyle('scroll')">方案 A：复古羊皮卷轴 (Scroll)</button>
    <button id="btn-style-hud" class="ab-btn" onclick="switchStyle('hud')">方案 B：时之遗迹线上同款 · 深海军蓝玻璃 (Navy Glass)</button>
  </div>

  <div class="stage-hint">
    <strong>[剧情对话演示]</strong> 点击对话框继续下一句
  </div>

  <!-- 左侧：诺米半身立绘 (最外层，绝对不挡字) -->
  <div id="portrait-nomi" class="portrait-container portrait-left portrait-active">
    <img src="${nomiB64}" alt="诺米">
  </div>

  <!-- 右侧：斯缇希娅半身立绘 (最外层，绝对不挡字) -->
  <div id="portrait-stixia" class="portrait-container portrait-right">
    <img src="${longnuB64}" alt="斯缇希娅">
  </div>

  <!-- 对话框主体 (支持动态切换方案 A 与方案 B) -->
  <div id="dialogue-box" class="dialogue-wrapper style-scroll" onclick="nextDialogue()">
    <div id="scroll-layer" class="scroll-bg"></div>

    <div id="speaker" class="speaker-name">诺米</div>
    <div id="dialogue-text" class="dialogue-content"></div>
    <div id="cursor" class="next-cursor">▼ 点击继续</div>
  </div>
</div>

<script>
const scriptData = [
  {
    speaker: "诺米",
    side: "nomi",
    text: "头好痛……这里是客栈？我为什么会躺在客房里……之前到底发生了什么？"
  },
  {
    speaker: "斯缇希娅",
    side: "stixia",
    text: "哼，你终于醒啦！刚才睡得跟小猪一样。我都把翅膀热好身了，快出来看阳台！"
  },
  {
    speaker: "诺米",
    side: "nomi",
    text: "阳台？……那是……远方的孤岛正朝天空喷薄出一束奇怪的蓝光？"
  },
  {
    speaker: "斯缇希娅",
    side: "stixia",
    text: "没错！听说那是「时之遗迹」的镇时圣像有异动。走吧诺米，乘上我的龙背，我们过去瞧瞧！"
  }
];

let curIdx = 0;
let textTimer = null;
let currentStyle = 'scroll';

function renderDialogue() {
  const line = scriptData[curIdx];
  const speakerEl = document.getElementById("speaker");
  
  if (currentStyle === 'hud') {
    speakerEl.innerHTML = '<span class="hud-gem"></span>' + line.speaker;
  } else {
    speakerEl.innerText = line.speaker;
  }
  
  const pNomi = document.getElementById("portrait-nomi");
  const pStixia = document.getElementById("portrait-stixia");

  if (line.side === "nomi") {
    pNomi.className = "portrait-container portrait-left portrait-active";
    pStixia.className = "portrait-container portrait-right portrait-dim";
  } else {
    pNomi.className = "portrait-container portrait-left portrait-dim";
    pStixia.className = "portrait-container portrait-right portrait-active";
  }

  const textEl = document.getElementById("dialogue-text");
  textEl.innerText = "";
  if (textTimer) clearInterval(textTimer);
  let charIdx = 0;
  textTimer = setInterval(() => {
    if (charIdx < line.text.length) {
      textEl.innerText += line.text[charIdx];
      charIdx++;
    } else {
      clearInterval(textTimer);
    }
  }, 30);
}

function nextDialogue() {
  curIdx = (curIdx + 1) % scriptData.length;
  renderDialogue();
}

window.switchStyle = function(styleName) {
  currentStyle = styleName;
  document.getElementById('btn-style-scroll').classList.toggle('active', styleName === 'scroll');
  document.getElementById('btn-style-hud').classList.toggle('active', styleName === 'hud');
  
  const box = document.getElementById('dialogue-box');
  const scrollBg = document.getElementById('scroll-layer');
  const cursor = document.getElementById('cursor');

  if (styleName === 'scroll') {
    box.className = 'dialogue-wrapper style-scroll';
    scrollBg.style.display = 'block';
    cursor.innerHTML = '▼ 点击继续';
  } else {
    box.className = 'dialogue-wrapper style-hud';
    scrollBg.style.display = 'none';
    cursor.innerHTML = '<span></span> 点击继续';
  }
  renderDialogue();
};

const urlParams = new URLSearchParams(window.location.search);
if (urlParams.get('style') === 'hud') {
  switchStyle('hud');
}

renderDialogue();
</script>

</body>
</html>
`;

fs.writeFileSync("prototype/dialogue-box/dialogue-preview.html", html, "utf8");
console.log("HTML generated successfully! size: " + html.length);
