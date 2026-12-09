#!/bin/bash
# 编译
#   ./build_npu_target.sh            只出设备目标码 build/add_kernel_<arch>.o（内嵌 .aicore_binary）
#   ./build_npu_target.sh --sim      另出 build/add_npu_sim：链接 camodel 仿真库，无需硬件
#   ./build_npu_target.sh --npu      另出 build/add_npu：链接真实运行时，上板用（需要驱动 + 已装 NPU）
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

MODE=dev
case "${1:-}" in
  ""|--dev) MODE=dev ;;
  --sim)    MODE=sim ;;
  --npu)    MODE=npu ;;
  *) echo "用法: $0 [--dev|--sim|--npu]" >&2; exit 1 ;;
esac

OUT=$DIR/build
mkdir -p "$OUT"
OBJ=$OUT/add_kernel_${ARCH}.o
COMMON=(-O2 -std=c++17 "${CCE_FLAGS[@]}" "${CCE_INC[@]}")

echo "[build] CANN=$A  版本=$CANN_VERSION"
echo "[build] SOC=$SOC_VERSION  架构=$ARCH  代数=$GEN  参数风格=$FLAG_STYLE"

# ① 设备目标码：手写 CCE -> Davinci 机器码
"$DEV_BISHENG" "${COMMON[@]}" -c "$DIR/src/kernel_add.cce" -o "$OBJ"
if readelf -S "$OBJ" | grep -q aicore_binary; then
    echo "[build] 设备目标码内嵌在 x86 ELF 的 .aicore_binary 段里："
    readelf -S "$OBJ" | grep -A1 aicore_binary | head -2
else
    echo "[build] 8.x 这里出的是 relocatable 设备码，.aicore_binary 在最终可执行文件里："
    readelf -S "$OBJ" | grep -E "aicore" | head -2
fi

# ② 宿主可执行程序：kernel 已标 __vector__，只走 AIV
EXTRA_RT=()
[ "$FLAG_STYLE" = cce-aicore-arch ] && EXTRA_RT=(-lruntime)   # 8.x 的真机桩走老 rt* 接口
case "$MODE" in
  dev) ;;
  sim)
    "$DEV_BISHENG" "${COMMON[@]}" "$DIR/src/main_npu.cpp" -o "$OUT/add_npu_sim" \
        "${HOST_LIBS[@]}" \
        -Wl,--disable-new-dtags -Wl,-rpath,"$DEV_SIM_LIBS" -Wl,-L"$DEV_SIM_LIBS" \
        -lruntime_camodel -lnpu_drv_camodel
    echo "[build] $OUT/add_npu_sim（camodel 仿真，无需硬件）" ;;
  npu)
    "$DEV_BISHENG" "${COMMON[@]}" "$DIR/src/main_npu.cpp" -o "$OUT/add_npu" \
        "${HOST_LIBS[@]}" "${EXTRA_RT[@]}"
    echo "[build] $OUT/add_npu（真机；运行时需要 source \$ASCEND_HOME_PATH/set_env.sh）" ;;
esac
echo "[build] done"
