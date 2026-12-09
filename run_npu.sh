#!/bin/bash
# 真机运行：需要本机装了 NPU + 驱动/固件
# 建议先 source <CANN>/set_env.sh 再跑；出问题先跑 ./check_env.sh
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

BIN=$DIR/build/add_npu
[ -x "$BIN" ] || { echo "[run] 先执行 ./build_npu_target.sh --npu"; exit 1; }

# npu-smi 有输出就认为驱动基本可用；没有就给提示（容器里可能没装工具，不硬拦）
if ! { command -v npu-smi >/dev/null 2>&1 && npu-smi info >/dev/null 2>&1; } && ! ls /dev/davinci* >/dev/null 2>&1; then
    echo "[run] 没检测到 NPU：npu-smi 不可用且 /dev/davinci* 不存在" >&2
    echo "      容器里通常需要 --device=/dev/davinci0 --device=/dev/davinci_manager ..." >&2
    echo "      无卡验证请用 ./build_npu_target.sh --sim && ./run_sim.sh" >&2
    exit 1
fi

# 只把真实运行时目录放到最前面：devlib 里是链接桩，覆盖上去会让 aclInit 直接失败
export LD_LIBRARY_PATH=$HOST_RUN_PATH${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}

# 关键库自检：桩库只有几十 KB，真库是 MB 级；找不到也是明显信号
for so in libascendcl.so libascend_hal.so; do
    p=$(ldd "$BIN" 2>/dev/null | awk -v n="$so" '$1==n {print $3}')
    if [ -z "$p" ]; then
        echo "[run] 警告: $so 没解析到（ldd 显示 not found）" >&2
    elif [ -f "$p" ] && [ "$(stat -c%s "$p")" -lt 200000 ]; then
        echo "[run] 警告: $so -> $p 只有 $(( $(stat -c%s "$p") / 1024 ))KB，很可能是指向桩库" >&2
        echo "           干净的 LD_LIBRARY_PATH（只 source set_env.sh）通常就修好了" >&2
    fi
done

cd "$DIR"
"$BIN" "$@"
