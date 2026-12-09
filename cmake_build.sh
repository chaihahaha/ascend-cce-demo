#!/bin/bash
# 官方路线（CANN 8.1+）：CMake + ASC 语言，一个变量切换运行模式
#   ./cmake_build.sh sim    NPU 域仿真（camodel，无需 NPU，有 cycle 数据）
#   ./cmake_build.sh npu    真机/上板
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

MODE=${1:-sim}
case "$MODE" in
  sim|npu) ;;
  *) echo "用法: ./cmake_build.sh [sim|npu]" >&2; exit 1 ;;
esac

[ -f "$A/x86_64-linux/tikcpp/ascendc_kernel_cmake/asc_modules/FindASC.cmake" ] || {
    echo "[cmake] 当前 CANN（$CANN_VERSION）没有 ASC 的 CMake 支持（find_package(ASC) 不可用）。" >&2
    echo "        这条路线要 CANN >= 9.0；请改用 ./build_npu_target.sh --sim|--npu（直接调 bisheng）。" >&2
    exit 1; }

BUILD=$DIR/build-cmake-$MODE
export LD_LIBRARY_PATH=$SIM_LD_PATH:$LD_LIBRARY_PATH

echo "[cmake] mode=$MODE  架构=$ARCH  芯片=$SOC_VERSION  CANN=$CANN_VERSION"
rm -rf "$BUILD"
cmake -B "$BUILD" -DCMAKE_ASC_RUN_MODE=$MODE -DCMAKE_ASC_ARCHITECTURES=$ARCH >/dev/null
cmake --build "$BUILD" -j"$(nproc)" 2>&1 | tail -3

if [ "$MODE" = "sim" ]; then
    mkdir -p "$DIR/out" && cd "$DIR/out"      # dump 落在 out/
    echo "[cmake] 运行 $BUILD/demo"
    exec "$BUILD/demo"
else
    echo "[cmake] 上板运行: source \$ASCEND_HOME_PATH/set_env.sh && $BUILD/demo"
fi
