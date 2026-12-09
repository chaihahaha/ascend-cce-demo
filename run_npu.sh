#!/bin/bash
# 真机运行：需要本机装了 NPU + 驱动/固件
# 建议先 source <CANN>/set_env.sh，再跑本脚本
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

[ -x "$DIR/build/add_npu" ] || { echo "[run] 先执行 ./build_npu_target.sh --npu"; exit 1; }
command -v npu-smi >/dev/null 2>&1 && npu-smi info >/dev/null 2>&1 || {
    echo "[run] npu-smi 不可用：本机没有可用的 NPU，或驱动没装" >&2
    echo "      无卡验证请用 ./build_npu_target.sh --sim && ./run_sim.sh" >&2
    exit 1; }

export LD_LIBRARY_PATH=$HOST_LD_PATH:$LD_LIBRARY_PATH
cd "$DIR"
exec "$DIR/build/add_npu" "$@"
