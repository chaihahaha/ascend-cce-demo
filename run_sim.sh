#!/bin/bash
# NPU 域仿真运行：kernel 跑真实 Davinci 目标码 + camodel 周期模型（无需 NPU）
# camodel 的产物（core*.dump / cceprint / profile_*.toml）都落在 out/，不污染工程目录
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

[ -x "$DIR/build/add_npu" ] || { echo "[run] 先执行 ./build_npu_target.sh --with-sim"; exit 1; }
export LD_LIBRARY_PATH=$DEV_SIM_LIBS:$A/lib64:$A/x86_64-linux/lib64:$A/devlib:$A/x86_64-linux/devlib:$LD_LIBRARY_PATH
mkdir -p "$DIR/out" && cd "$DIR/out"
exec "$DIR/build/add_npu" "$@"
