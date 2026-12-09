#!/bin/bash
# NPU 域仿真运行：kernel 在 camodel 周期模型上执行，无需 NPU / 驱动
# dump（core*.dump / cceprint / profile_*.toml）落在 out/，不进仓库
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

[ -x "$DIR/build/add_npu_sim" ] || { echo "[run] 先执行 ./build_npu_target.sh --sim"; exit 1; }
export LD_LIBRARY_PATH=$SIM_LD_PATH:$LD_LIBRARY_PATH
mkdir -p "$DIR/out" && cd "$DIR/out"
exec "$DIR/build/add_npu_sim" "$@"
