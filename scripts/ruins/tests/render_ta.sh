#!/bin/sh
# 固化的 TA 渲染验收：先跑 mcp build（dist 才是新代码），再执行
#   sh scripts/ruins/tests/render_ta.sh <set> <prefix>
# 废墟场景按帧分片建造；-build-budget 让软渲染下一帧多建一些（约 1~2 分钟就绪）。
# 第三个参数是每个机位等待帧数（默认 40，时刻已锁定；神木岛软渲染约 1 秒/帧）。
SET=$1; OUT=$2; WAIT=${3:-40}
cd /workspace && mkdir -p screenshots
timeout 1500 ./.cli/UrhoXRuntime ruins_main.lua -tapcode_dir=/workspace -tool_mode -graphicssurfaceless \
  -validate -validate-frames=12000 -validate-timeout=1400 -validate-output=screenshots/$OUT.json \
  -validate-test=/workspace/scripts/ruins/tests/TAViews.lua -ta-set=$SET -ta-out=screenshots/$OUT -ta-wait=$WAIT \
  -build-budget=0.5 -x 800 -y 600 -log info > screenshots/$OUT.log 2>&1
grep -a "TreeWater\|saved=\|ERROR: \[\|Lua error\|stack traceback" screenshots/$OUT.log | head -20
