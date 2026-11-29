const fs = require('fs');

const nomiB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_nomi_thinking.png").toString("base64");
const longnuB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_longnu_confident.png").toString("base64");
const fontPixelB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ArkPixel-12px-zh_hans.ttf").toString("base64");
const fontSerifB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ForgeSerif-SemiBold.ttf").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 游戏同款流光渐变对话系统 (In-Game Scrim Dialogue)</title>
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

  /* 游戏舞台视口 (1280x720 模拟时之遗迹实机) */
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

  .stage-hint {
    position: absolute;
    top: 20px;
    left: 20px;
    background: rgba(15, 23, 42, 0.85);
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
     角色立绘：彻底紧贴底边 (bottom: 0px 真实像素截断点贴死底边)
     严格等比：诺米 (718:1024), 斯缇希娅 (766:983) 严防拉伸变形！
     ============================================================ */
  .portrait-container {
    position: absolute;
    bottom: 0px; /* 100% 贴死屏幕底边！ */
    pointer-events: none;
    transition: transform 0.35s cubic-bezier(0.16, 1, 0.3, 1), opacity 0.3s ease, filter 0.3s ease;
    opacity: 0;
    transform: translateY(35px);
    z-index: 40;
  }
  .portrait-container img {
    height: 100%;
    width: 100%;
    object-fit: fill; /* 容器已严格等比算好，fill即精确等比 */
    image-rendering: pixelated;
    filter: drop-shadow(0 15px 35px rgba(0,0,0,0.85));
  }
  /* 诺米：高度 430px，宽度严格为 430 * (718/1024) = 301px */
  .portrait-nomi {
    left: 20px;
    height: 430px;
    width: 301px;
  }
  /* 斯缇希娅：高度 430px，宽度严格为 430 * (766/983) = 335px */
  .portrait-stixia {
    right: 20px;
    height: 430px;
    width: 335px;
  }

  .portrait-active {
    opacity: 1;
    transform: translateY(0);
    filter: drop-shadow(0 0 20px rgba(245, 158, 11, 0.35));
  }
  .portrait-dim {
    opacity: 0.32;
    transform: translateY(18px) scale(0.97);
    filter: brightness(0.4) drop-shadow(0 10px 15px rgba(0,0,0,0.5));
  }

  /* ============================================================
     对话底板：完全对齐游戏左侧任务栏 (左深右淡的一边深一边淡渐变底板)
     彻底摒弃封闭死框，采用通透的影视级渐变 Scrim
     ============================================================ */
  .dialogue-wrapper {
    position: absolute;
    bottom: 25px;
    left: 280px; /* 从诺米立绘右侧自然起始展开 */
    width: 720px;
    min-height: 155px;
    z-index: 30;
    cursor: pointer;
    /* 游戏同款：从深墨海蓝渐变向右淡出到完全透明！ */
    background: linear-gradient(90deg, 
      rgba(8, 14, 26, 0.95) 0%, 
      rgba(10, 18, 34, 0.92) 25%, 
      rgba(12, 22, 40, 0.75) 60%, 
      rgba(14, 24, 44, 0.25) 85%, 
      rgba(14, 24, 44, 0.0) 100%
    );
    backdrop-filter: blur(8px);
    -webkit-backdrop-filter: blur(8px);
    /* 左侧金色时印装饰竖线 (与左侧任务栏同款) */
    border-left: 3px solid #e0b253;
    /* 顶部与底部极细金色微光向右淡出渐变线 */
    box-shadow: 0 16px 36px rgba(0,0,0,0.7);
    padding: 16px 28px 18px 24px;
    transition: all 0.35s ease;
  }
  .dialogue-wrapper::before {
    content: '';
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 1px;
    background: linear-gradient(90deg, rgba(224, 178, 83, 0.8) 0%, rgba(224, 178, 83, 0.3) 40%, transparent 80%);
    pointer-events: none;
  }
  .dialogue-wrapper::after {
    content: '';
    position: absolute;
    bottom: 0;
    left: 0;
    right: 0;
    height: 1px;
    background: linear-gradient(90deg, rgba(224, 178, 83, 0.4) 0%, transparent 60%);
    pointer-events: none;
  }

  /* 说话人是右侧角色时的镜像反转 (右深左淡) */
  .dialogue-right {
    left: auto;
    right: 300px;
    border-left: none;
    border-right: 3px solid #e0b253;
    background: linear-gradient(270deg, 
      rgba(8, 14, 26, 0.95) 0%, 
      rgba(10, 18, 34, 0.92) 25%, 
      rgba(12, 22, 40, 0.75) 60%, 
      rgba(14, 24, 44, 0.25) 85%, 
      rgba(14, 24, 44, 0.0) 100%
    );
  }
  .dialogue-right::before {
    background: linear-gradient(270deg, rgba(224, 178, 83, 0.8) 0%, rgba(224, 178, 83, 0.3) 40%, transparent 80%);
  }
  .dialogue-right::after {
    background: linear-gradient(270deg, rgba(224, 178, 83, 0.4) 0%, transparent 60%);
  }

  /* 姓名栏：左上方带菱形时间宝石，游戏规范金色 (#E0B253) */
  .speaker-tag {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    margin-bottom: 10px;
    font-size: 16px;
    font-weight: 700;
    color: #e0b253; /* 游戏规范金色 */
    letter-spacing: 1.2px;
    font-family: 'ForgeSerif', 'ArkPixel12', serif;
    text-shadow: 1px 1px 0 #080c18;
  }
  .speaker-gem {
    width: 8px;
    height: 8px;
    background: #88d0ff; /* 冰蓝时间宝石 */
    transform: rotate(45deg);
    box-shadow: 0 0 8px #88d0ff;
    border: 1px solid #ffffff;
  }

  /* 对话正文：游戏规范象牙白 (#F6F0E2) + 1px 黑色投影，绝不遮挡！ */
  .dialogue-content {
    font-size: 19px;
    line-height: 1.8;
    color: #f6f0e2; /* 游戏规范象牙白 */
    font-weight: 500;
    letter-spacing: 0.8px;
    font-family: 'ArkPixel12', sans-serif;
    text-shadow: 1px 1px 0 #080c18;
    max-width: 580px;
  }

  /* 继续提示光标 */
  .next-cursor {
    position: absolute;
    bottom: 14px;
    right: 28px;
    color: #e0b253;
    font-size: 13px;
    font-weight: 700;
    font-family: 'ArkPixel12', sans-serif;
    display: flex;
    align-items: center;
    gap: 5px;
    animation: bounce 0.8s infinite alternate;
  }
  .next-cursor span {
    display: inline-block;
    width: 6px;
    height: 6px;
    background: #e0b253;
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
  <div class="stage-hint">
    <strong>[实机同款流光渐变底板]</strong> 真实等比贴底 · 左深右浅渐变 · 绝不挡字
  </div>

  <!-- 左侧：诺米半身立绘 (严格等比 301x430，贴死底边 bottom:0) -->
  <div id="portrait-nomi" class="portrait-container portrait-nomi portrait-active">
    <img src="${nomiB64}" alt="诺米">
  </div>

  <!-- 右侧：斯缇希娅半身立绘 (严格等比 335x430，贴死底边 bottom:0) -->
  <div id="portrait-stixia" class="portrait-container portrait-stixia">
    <img src="${longnuB64}" alt="斯缇希娅">
  </div>

  <!-- 游戏同款流光渐变对话栏 (一边深一边淡) -->
  <div id="dialogue-box" class="dialogue-wrapper" onclick="nextDialogue()">
    <div class="speaker-tag">
      <span class="speaker-gem"></span>
      <span id="speaker">诺米</span>
    </div>
    <div id="dialogue-text" class="dialogue-content"></div>
    <div class="next-cursor"><span></span> 点击继续</div>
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

function renderDialogue() {
  const line = scriptData[curIdx];
  document.getElementById("speaker").innerText = line.speaker;
  
  const pNomi = document.getElementById("portrait-nomi");
  const pStixia = document.getElementById("portrait-stixia");
  const box = document.getElementById("dialogue-box");

  if (line.side === "nomi") {
    pNomi.className = "portrait-container portrait-nomi portrait-active";
    pStixia.className = "portrait-container portrait-stixia portrait-dim";
    box.className = "dialogue-wrapper"; // 诺米说话：左深右浅
  } else {
    pNomi.className = "portrait-container portrait-nomi portrait-dim";
    pStixia.className = "portrait-container portrait-stixia portrait-active";
    box.className = "dialogue-wrapper dialogue-right"; // 斯缇希娅说话：右深左浅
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
  }, 28);
}

function nextDialogue() {
  curIdx = (curIdx + 1) % scriptData.length;
  renderDialogue();
}

renderDialogue();
</script>

</body>
</html>
`;

fs.writeFileSync("prototype/dialogue-box/dialogue-preview.html", html, "utf8");
console.log("HTML generated successfully! size: " + html.length);
