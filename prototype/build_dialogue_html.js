const fs = require('fs');

const nomiB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_nomi_thinking.png").toString("base64");
const longnuB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/portrait_longnu_confident.png").toString("base64");
const scrollB64 = "data:image/png;base64," + fs.readFileSync("assets/ui/dialogue/scroll_dialogue_box.png").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 像素卷轴对话框与半身立绘预览 (Dialogue UI Prototype)</title>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; user-select: none; }
  body {
    background: #0f172a;
    width: 100vw;
    height: 100vh;
    overflow: hidden;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "PingFang SC", sans-serif;
    display: flex;
    justify-content: center;
    align-items: center;
  }
  #game-stage {
    position: relative;
    width: 100%;
    max-width: 1280px;
    height: 720px;
    background: radial-gradient(circle at 50% 30%, #1e293b 0%, #090d16 100%);
    border: 1px solid #334155;
    box-shadow: 0 20px 50px rgba(0,0,0,0.8);
    overflow: hidden;
  }
  .stage-hint {
    position: absolute;
    top: 24px;
    left: 24px;
    background: rgba(15, 23, 42, 0.75);
    border: 1px solid #475569;
    padding: 8px 16px;
    border-radius: 6px;
    font-size: 13px;
    color: #94a3b8;
    z-index: 10;
  }
  .stage-hint strong { color: #f59e0b; }

  /* 立绘容器 (层级在对话框后面，胸口以下自然被卷轴遮挡) */
  .portrait-container {
    position: absolute;
    bottom: 90px;
    width: 360px;
    height: 480px;
    pointer-events: none;
    transition: all 0.35s cubic-bezier(0.18, 0.89, 0.32, 1.28);
    opacity: 0;
    transform: translateY(30px);
    z-index: 15;
  }
  .portrait-container img {
    width: 100%;
    height: 100%;
    object-fit: contain;
    image-rendering: pixelated;
    filter: drop-shadow(0 15px 25px rgba(0,0,0,0.6));
  }
  .portrait-left {
    left: 80px;
  }
  .portrait-right {
    right: 80px;
  }
  .portrait-active {
    opacity: 1;
    transform: translateY(0);
  }
  .portrait-dim {
    opacity: 0.35;
    transform: translateY(20px) scale(0.95);
    filter: brightness(0.5) drop-shadow(0 10px 15px rgba(0,0,0,0.4));
  }

  /* 卷轴对话框主体 */
  .dialogue-wrapper {
    position: absolute;
    bottom: 25px;
    left: 50%;
    transform: translateX(-50%);
    width: 92%;
    max-width: 1080px;
    height: 200px;
    z-index: 30;
    cursor: pointer;
  }
  .scroll-bg {
    position: absolute;
    top: 0;
    left: 0;
    width: 100%;
    height: 100%;
    background-image: url("${scrollB64}");
    background-size: 100% 100%;
    background-repeat: no-repeat;
    image-rendering: pixelated;
    filter: drop-shadow(0 14px 28px rgba(0,0,0,0.7));
  }

  /* 名字铭牌 (精确对准左上角小铭牌) */
  .speaker-name {
    position: absolute;
    top: 15px;
    left: 120px;
    font-size: 16px;
    font-weight: 800;
    color: #451a03;
    letter-spacing: 1px;
    z-index: 35;
  }

  /* 对话文本区 (居中在羊皮纸平整区域) */
  .dialogue-content {
    position: absolute;
    top: 66px;
    left: 95px;
    right: 95px;
    bottom: 30px;
    z-index: 35;
    font-size: 18px;
    line-height: 1.75;
    color: #291807;
    font-weight: 600;
    letter-spacing: 0.5px;
  }

  /* 继续提示光标 */
  .next-cursor {
    position: absolute;
    bottom: 24px;
    right: 85px;
    z-index: 35;
    color: #92400e;
    font-size: 13px;
    font-weight: 700;
    animation: bounce 0.8s infinite alternate;
  }
  @keyframes bounce {
    from { transform: translateY(0); }
    to { transform: translateY(-5px); }
  }
</style>
</head>
<body>

<div id="game-stage">
  <div class="stage-hint">
    <strong>[剧情对话系统演示]</strong> 点击下方卷轴对话框任意位置继续下一句
  </div>

  <!-- 诺米半身立绘 (左侧) -->
  <div id="portrait-nomi" class="portrait-container portrait-left portrait-active">
    <img src="${nomiB64}" alt="诺米">
  </div>

  <!-- 龙娘半身立绘 (右侧) -->
  <div id="portrait-longnu" class="portrait-container portrait-right">
    <img src="${longnuB64}" alt="龙娘">
  </div>

  <!-- 卷轴对话栏 -->
  <div class="dialogue-wrapper" onclick="nextDialogue()">
    <div class="scroll-bg"></div>
    <div id="speaker" class="speaker-name">诺米 · Nomi</div>
    <div id="dialogue-text" class="dialogue-content"></div>
    <div class="next-cursor">▼ 点击继续</div>
  </div>
</div>

<script>
const scriptData = [
  {
    speaker: "诺米 · Nomi",
    side: "nomi",
    text: "头好痛……这里是客栈？我为什么会躺在客房里……之前到底发生了什么？"
  },
  {
    speaker: "伙伴 · 龙娘",
    side: "longnu",
    text: "哼，你终于醒啦！刚才睡得跟小猪一样。我都把翅膀热好身了，快出来看阳台！"
  },
  {
    speaker: "诺米 · Nomi",
    side: "nomi",
    text: "阳台？……那是……远方的孤岛正朝天空喷薄出一束奇怪的蓝光？"
  },
  {
    speaker: "伙伴 · 龙娘",
    side: "longnu",
    text: "没错！听说那是「时之遗迹」的镇时圣像有异动。走吧诺米，乘上我的龙背，我们过去瞧瞧！"
  }
];

let curIdx = 0;
let textTimer = null;

function renderDialogue() {
  const line = scriptData[curIdx];
  document.getElementById("speaker").innerText = line.speaker;
  
  const pNomi = document.getElementById("portrait-nomi");
  const pLongnu = document.getElementById("portrait-longnu");

  if (line.side === "nomi") {
    pNomi.className = "portrait-container portrait-left portrait-active";
    pLongnu.className = "portrait-container portrait-right portrait-dim";
  } else {
    pNomi.className = "portrait-container portrait-left portrait-dim";
    pLongnu.className = "portrait-container portrait-right portrait-active";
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

fs.mkdirSync("prototype/dialogue-box", { recursive: true });
fs.writeFileSync("prototype/dialogue-box/dialogue-preview.html", html, "utf8");
console.log("HTML generated successfully! size: " + html.length);
