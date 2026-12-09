#!/bin/bash
# 用 CCE 编译器把 kernel_add.cce 编成真正的 NPU 目标码（不需要硬件）
#   产物 1：build/add_kernel_<dav>.o  —— x86 ELF 里内嵌 .aicore_binary 段（CANN 9.x 格式）
#   加 --with-sim 再产出 2：build/add_npu —— Host+Device 可执行程序，可在 camodel 仿真器里跑
# 用法：./build_npu_target.sh [--with-sim]
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

OUT=$DIR/build
mkdir -p "$OUT"
INC="-I$A/include -I$A/include/base"
OBJ=$OUT/add_kernel_${DEV_ARCH}.o

echo "[build] CANN=$A  SOC=$SOC_VERSION  架构=$DEV_ARCH"

# ① 设备目标码：--asc-aicore-lang 就是 CCE 方言的开关（等价 -x cce）
"$DEV_BISHENG" -O2 -std=c++17 --npu-arch=$DEV_ARCH --asc-aicore-lang \
    -c "$DIR/src/kernel_add.cce" -o "$OBJ" $INC
echo "[build] 设备目标码内嵌在 x86 ELF 的 .aicore_binary 段里："
readelf -S "$OBJ" | grep -A1 aicore_binary | head -2
file "$OBJ"

# ② Host+Device 可执行程序（kernel 已标 __vector__，只走 AIV）
if [ "$1" = "--with-sim" ]; then
    "$DEV_BISHENG" -O2 -std=c++17 --npu-arch=$DEV_ARCH --asc-aicore-lang \
            "$DIR/src/main_npu.cpp" -o "$OUT/add_npu" $INC \
        -L$A/lib64 -L$A/x86_64-linux/devlib -lascendcl \
        -Wl,--disable-new-dtags -Wl,-rpath,$DEV_SIM_LIBS -Wl,-L$DEV_SIM_LIBS \
        -lruntime_camodel -lnpu_drv_camodel
    file "$OUT/add_npu"
fi
echo "[build] done"
