const fs = require('fs');
const fontPixelB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ArkPixel-12px-zh_hans.ttf").toString("base64");
const fontSerifB64 = "data:font/ttf;base64," + fs.readFileSync("assets/Fonts/ForgeSerif-SemiBold.ttf").toString("base64");

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>时隙 · 极简开局标题幕与黑屏序幕预览 (Opening Title Preview)</title>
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
    background: #03060a;
    width: 100vw;
    height: 100vh;
    overflow: hidden;
    font-family: 'ArkPixel12', sans-serif;
    display: flex;
    justify-content: center;
    align-items: center;
  }
  #game-stage {
    position: relative;
    width: 100%;
    max-width: 1280px;
    height: 720px;
    background: #050811;
    border: 1px solid #1e293b;
    box-shadow: 0 25px 60px rgba(0,0,0,0.95);
    overflow: hidden;
    display: flex;
    flex-direction: column;
    justify-content: center;
    align-items: center;
  }

  /* 旋转的暗金时钟日芒环 */
  .dial-bg {
    position: absolute;
    width: 480px;
    height: 480px;
    border: 1px solid rgba(224, 178, 83, 0.12);
    border-radius: 50%;
    animation: rotateDial 60s linear infinite;
    pointer-events: none;
  }
  @keyframes rotateDial {
    from { transform: rotate(0deg); }
    to { transform: rotate(360deg); }
  }
  .dial-tick {
    position: absolute;
    top: 0;
    left: 50%;
    width: 2px;
    height: 12px;
    background: rgba(224, 178, 83, 0.25);
    transform-origin: 50% 240px;
  }

  /* 主标题文字 */
  .title-wrapper {
    position: relative;
    z-index: 10;
    text-align: center;
    display: flex;
    flex-direction: column;
    align-items: center;
  }
  .main-title {
    font-size: 56px;
    font-family: 'ForgeSerif', 'ArkPixel12', serif;
    color: #fce7b2;
    letter-spacing: 14px;
    text-indent: 14px;
    font-weight: 700;
    text-shadow: 0 0 35px rgba(245, 158, 11, 0.4), 0 2px 4px rgba(0,0,0,0.9);
    margin-bottom: 12px;
  }
  .sub-title-en {
    font-size: 13px;
    letter-spacing: 7px;
    text-indent: 7px;
    color: #c59b46;
    font-weight: 600;
    margin-bottom: 24px;
  }
  .sub-title-quote {
    font-size: 15px;
    color: #e2e8f0;
    letter-spacing: 1.5px;
    opacity: 0.85;
    font-weight: 500;
    text-shadow: 0 1px 2px rgba(0,0,0,0.8);
    margin-bottom: 70px;
  }

  .click-tip {
    font-size: 13px;
    color: #e0b253;
    letter-spacing: 1.5px;
    animation: breathe 2s infinite ease-in-out;
    cursor: pointer;
    padding: 8px 16px;
    border-radius: 4px;
    background: rgba(224, 178, 83, 0.06);
    border: 1px solid rgba(224, 178, 83, 0.2);
  }
  @keyframes breathe {
    0%, 100% { opacity: 0.35; transform: scale(0.98); }
    50% { opacity: 0.95; transform: scale(1.02); }
  }
</style>
</head>
<body>

<div id="game-stage">
  <div class="dial-bg" id="dial"></div>

  <div class="title-wrapper">
    <div class="main-title">时  隙</div>
    <div class="sub-title-en">C H R O N O &nbsp; R I F T</div>
    <div class="sub-title-quote">“ 时间定格在毁灭前夜，直到她敲碎了伪神的圣像 ”</div>
    <div class="click-tip">[ 点击画面 · 开启旅途 ]</div>
  </div>
</div>

<script>
  const dial = document.getElementById('dial');
  for (let i = 0; i < 12; i++) {
    const tick = document.createElement('div');
    tick.className = 'dial-tick';
    tick.style.transform = 'rotate(' + (i * 30) + 'deg)';
    dial.appendChild(tick);
  }
</script>

</body>
</html>
`;

fs.writeFileSync("prototype/opening-preview.html", html, "utf8");
console.log("Written prototype/opening-preview.html");
