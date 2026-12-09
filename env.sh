#!/bin/bash
# 统一环境解析：CANN 路径 / 芯片 -> 架构 / 宏 / 仿真器库路径
# 三个构建脚本共同 source；换机器只需 export ASCEND_HOME、SOC_VERSION（都可省）

# ---------- 1. CANN 路径（9.x 布局：<path>/cann）----------
if [ -z "$ASCEND_HOME" ]; then
    for p in "$HOME/Ascend-9.2.1/cann" "$HOME/Ascend/cann" \
             "/usr/local/Ascend/cann" "$HOME/Ascend/ascend-toolkit/latest"; do
        [ -f "$p/set_env.sh" ] && [ -x "$p/tools/bisheng_compiler/bin/bisheng" ] && { ASCEND_HOME=$p; break; }
    done
fi
A=${ASCEND_HOME%/}
[ -x "$A/tools/bisheng_compiler/bin/bisheng" ] || {
    echo "[env] 找不到 CANN 9.x 的 bisheng。本工程走 CCE（dav-3510），需要 CANN ≥ 9.0（8.x 没有 950 支持）" >&2
    echo "[env] 请 export ASCEND_HOME=<CANN 9.x 根目录，通常是 .../cann>" >&2
    exit 1; }
export ASCEND_HOME=$A
export ASCEND_HOME_PATH=$A                    # bisheng 只认这个变量
export DEV_BISHENG=$A/tools/bisheng_compiler/bin/bisheng

# ---------- 2. 芯片型号（有卡时自动识别）----------
if [ -z "$SOC_VERSION" ] && command -v npu-smi >/dev/null 2>&1; then
    d=$(npu-smi info 2>/dev/null | grep -oE "9[15]0[A-Za-z]*_[0-9A-Za-z]+|910B[0-9]|310P[0-9]|310B[0-9]" | head -1)
    [ -n "$d" ] && SOC_VERSION=$d
fi
SOC_VERSION=${SOC_VERSION:-Ascend950PR_950z}
export SOC_VERSION

# ---------- 3. 芯片 -> dav 编号（--npu-arch 的取值，也决定仿真器目录）----------
case "$SOC_VERSION" in
  Ascend950PR*|Ascend950DT*) DEV_ARCH=dav-3510 ;;   # arch35，__NPU_ARCH__=3510
  Ascend910B*|Ascend910_93*) DEV_ARCH=dav-2201 ;;   # arch22，__NPU_ARCH__=2201
  Ascend310B*)               DEV_ARCH=dav-3002 ;;
  Ascend310P*|Ascend610*|Ascend910A|Ascend910ProA|Ascend910ProB|Ascend910PremiumA)
                             DEV_ARCH=dav-2002 ;;
  Kirin9030*)                DEV_ARCH=dav-3113 ;;
  *) echo "[env] 未知芯片: $SOC_VERSION（例: Ascend950PR_950z / Ascend910B3 / Ascend310P3）" >&2; exit 1 ;;
esac
export DEV_ARCH

# ---------- 4. 派生路径 ----------
DEV_SIM_LIBS=$A/tools/simulator/${DEV_ARCH//-/_}/lib          # 例: tools/simulator/dav_3510/lib
export DEV_SIM_LIBS
[ -d "$DEV_SIM_LIBS" ] || {
    echo "[env] 当前 CANN 没有 $DEV_ARCH 的仿真器（$DEV_SIM_LIBS）。可用：" >&2
    ls "$A/tools/simulator" 2>/dev/null | grep dav_ | sed 's/^/    /' >&2
    exit 1; }
