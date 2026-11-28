#!/bin/sh
# 关卡内 HUD 实机截图：先跑 mcp build，再执行
#   sh scripts/ui/tests/hud_shots.sh <前缀> [touch] [宽] [高]
# touch=1 切到触屏 HUD。输出 screenshots/hud/<前缀>_<状态>.png
OUT=$1; TOUCH=${2:-0}; W=${3:-1280}; H=${4:-720}; DPR=${5:-1}; ONLY=${6:-}
cd /workspace && mkdir -p screenshots/hud
LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe EGL_PLATFORM=surfaceless \
timeout 1500 ./.cli/UrhoXRuntime ruins_main.lua -tapcode_dir=/workspace -tool_mode -graphicssurfaceless \
  -validate -validate-frames=20000 -validate-timeout=1400 -validate-output=screenshots/hud/$OUT.json \
  -validate-test=/workspace/scripts/ui/tests/HUDShots.lua -hud-out=screenshots/hud/${OUT}_ -hud-touch=$TOUCH -hud-dpr=$DPR ${ONLY:+-hud-only=$ONLY} \
  -build-budget=0.5 -x $W -y $H -log info > screenshots/hud/$OUT.log 2>&1
grep -a "HUDShots\|ERROR: \[\|Lua error\|stack traceback\|Isolated error" screenshots/hud/$OUT.log | head -40
