#!/bin/sh
# HUD 快速预览：用实机干净截图做背景（.tmp/hud/bg_<模式>/bg.png），约 1 分钟出全部状态图。
#   sh scripts/ui/tests/hud_preview.sh <pc|m> <输出前缀> [宽] [高]
MODE=$1; OUT=$2; W=${3:-1280}; H=${4:-720}; DPR=${5:-1}; EXTRA=${6:-}
TOUCH=0; [ "$MODE" = "m" ] && TOUCH=1
cd /workspace && mkdir -p .tmp/hud
LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe EGL_PLATFORM=surfaceless timeout 115 ./.cli/UrhoXRuntime /workspace/scripts/ui/tests/HUDPreview.lua \
  -tapcode_dir=/workspace -tool_mode -graphicssurfaceless -hud-bg=/workspace/.tmp/hud/bg_$MODE \
  -hud-out=/workspace/.tmp/hud/${OUT}_ -hud-touch=$TOUCH -hud-dpr=$DPR $EXTRA -x $W -y $H -log info > .tmp/hud/$OUT.log 2>&1
grep -a "HUDPreview: done\|ERROR: \[\|Lua error\|Isolated error\|stack traceback" .tmp/hud/$OUT.log | head -20
