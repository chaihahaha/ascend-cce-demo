#!/bin/bash
# 官方路线（CANN 9.x）：CMake + ASC 语言，一个变量切换运行模式
#   ./cmake_build.sh sim    NPU 域仿真（camodel，无需 NPU，有 cycle 数据）
#   ./cmake_build.sh npu    真机/上板（本机只能验证到编译链接）
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

MODE=${1:-sim}
case "$MODE" in
  sim|npu) ;;
  *)   echo "用法: ./cmake_build.sh [sim|npu]" >&2; exit 1 ;;
esac
BUILD=$DIR/build-cmake-$MODE
export LD_LIBRARY_PATH=$A/lib64:$A/x86_64-linux/lib64:$A/devlib:$A/x86_64-linux/devlib:$LD_LIBRARY_PATH

echo "[cmake] mode=$MODE  架构=$DEV_ARCH  CANN=$A"
rm -rf "$BUILD"
cmake -B "$BUILD" -DCMAKE_ASC_RUN_MODE=$MODE -DCMAKE_ASC_ARCHITECTURES=$DEV_ARCH >/dev/null
cmake --build "$BUILD" -j"$(nproc)" 2>&1 | tail -3

if [ "$MODE" = "sim" ]; then
    mkdir -p "$DIR/out" && cd "$DIR/out"      # dump 落在 out/
    echo "[cmake] 运行 $BUILD/demo"
    exec "$BUILD/demo"
else
    echo "[cmake] 上板运行: source \$ASCEND_HOME_PATH/set_env.sh && $BUILD/demo"
fi
