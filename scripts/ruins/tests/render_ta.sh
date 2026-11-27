#!/bin/sh
# 固化的 TA 渲染验收：先跑 mcp build（dist 才是新代码），再执行
#   sh scripts/ruins/tests/render_ta.sh <set> <prefix>
# 废墟场景约 8000~10000 帧才就绪，帧数给足；输出 screenshots/<prefix><view>.png 与 <prefix>.log。
SET=$1; OUT=$2
cd /workspace && mkdir -p screenshots
timeout 1500 ./.cli/UrhoXRuntime ruins_main.lua -tapcode_dir=/workspace -tool_mode -graphicssurfaceless \
  -validate -validate-frames=12000 -validate-timeout=1400 -validate-output=screenshots/$OUT.json \
  -validate-test=/workspace/scripts/ruins/tests/TAViews.lua -ta-set=$SET -ta-out=screenshots/$OUT -ta-wait=200 \
  -x 800 -y 600 -log info > screenshots/$OUT.log 2>&1
grep -a "TreeWater\|saved=\|ERROR: \[\|Lua error\|stack traceback" screenshots/$OUT.log | head -20
