#!/bin/bash
# 环境解析：被其它脚本 source
#   1. 定位 CANN   2. 芯片 -> 架构代数   3. 按工具链版本选编译器参数   4. 库路径
# 可提前 export 覆盖：ASCEND_HOME（CANN 根目录）、SOC_VERSION（芯片型号）
#
# 同时兼容两种 CANN 布局：
#   9.x : tools/bisheng_compiler/bin/bisheng          + tools/simulator/dav_3510/lib
#   8.x : x86_64-linux/ccec_compiler/bin/bisheng      + x86_64-linux/simulator/<芯片名>/lib

# ---------- 1. CANN 根目录 ----------
if [ -z "${ASCEND_HOME:-}" ]; then
    for p in "$HOME/Ascend-9.2.1/cann" "$HOME/Ascend/cann" \
             "$HOME/Ascend/ascend-toolkit/latest" \
             "/usr/local/Ascend/cann" "/usr/local/Ascend/ascend-toolkit/latest"; do
        [ -f "$p/set_env.sh" ] || [ -d "$p/compiler" ] || continue
        { [ -x "$p/tools/bisheng_compiler/bin/bisheng" ] ||
          [ -x "$p/x86_64-linux/ccec_compiler/bin/bisheng" ]; } && { ASCEND_HOME=$p; break; }
    done
fi
A=${ASCEND_HOME%/}

# ---------- 2. 编译器 ----------
DEV_BISHENG=
for b in "$A/tools/bisheng_compiler/bin/bisheng" \
         "$A/x86_64-linux/ccec_compiler/bin/bisheng" \
         "$A/compiler/ccec_compiler/bin/bisheng"; do
    [ -x "$b" ] && { DEV_BISHENG=$b; break; }
done
[ -n "$DEV_BISHENG" ] || {
    echo "[env] 在 ${A:-<未设置>} 里找不到 bisheng 编译器。" >&2
    echo "      请 export ASCEND_HOME=<CANN 根目录>（含 bisheng 的那一层）" >&2
    exit 1; }
export ASCEND_HOME=$A
export ASCEND_HOME_PATH=$A                    # bisheng 只认这个变量
export DEV_BISHENG

# ---------- 3. 芯片型号 ----------
if [ -z "${SOC_VERSION:-}" ] && command -v npu-smi >/dev/null 2>&1; then
    info=$(npu-smi info 2>/dev/null)
    d=$(echo "$info" | grep -oE "9[15]0[A-Za-z]*_[0-9A-Za-z]+|910B[0-9]|310P[0-9]|310B[0-9]" | head -1)
    # npu-smi 常把芯片名和型号分开打印（如 950PR / 957b），抓不到完整名字时归到同代默认型号
    [ -z "$d" ] && echo "$info" | grep -q "950PR" && d=Ascend950PR_950z
    [ -n "$d" ] && SOC_VERSION=$d
fi
SOC_VERSION=${SOC_VERSION:-Ascend950PR_950z}
export SOC_VERSION

# ---------- 4. 芯片 -> 架构代数 / dav 编号 ----------
#   GEN   : kernel 里走哪套 CCE 写法（c310 / c220）
#   ARCH  : CANN >= 9 的 --npu-arch 取值
#   LEGACY: CANN 8.x 的 --cce-aicore-arch 取值
case "$SOC_VERSION" in
  Ascend950PR*|Ascend950DT*)
      GEN=c310; ARCH=dav-3510; LEGACY=dav-c310-vec ;;
  Ascend910B*|Ascend910_93*)
      GEN=c220; ARCH=dav-2201; LEGACY=dav-c220-vec ;;
  *)
      echo "[env] 不支持的芯片: $SOC_VERSION" >&2
      echo "      本工程 kernel 只实现了 C310（950PR/950DT）和 C220（910B/910_93）两代；" >&2
      echo "      310P/310B（M200/M300）的 UB 是默认 Local Memory，写法不同，需要另写一份。" >&2
      exit 1 ;;
esac
export GEN ARCH LEGACY

# ---------- 5. 工具链版本 -> 编译器参数风格 ----------
# 9.x 起用 --npu-arch + --asc-aicore-lang；8.x 只有 -x cce + --cce-aicore-arch
# 直接问编译器自己支持哪个参数，比读版本号可靠（8.x 各 RC 之间也有差异）
if "$DEV_BISHENG" --help 2>&1 | grep -q -- '--npu-arch'; then
    FLAG_STYLE=npu-arch
    CCE_FLAGS=(--npu-arch="$ARCH" --asc-aicore-lang)
else
    FLAG_STYLE=cce-aicore-arch
    CCE_FLAGS=(-x cce --cce-aicore-arch="$LEGACY")
fi
export FLAG_STYLE

# 版本号：8.x 的 version.info 里 Version 是内部号（如 7.7.0.1.238），版本在 version_dir；9.x 反过来
_ver_dir=$(sed -n 's/^version_dir=//p' "$A/compiler/version.info" 2>/dev/null | head -1)
_ver=$(sed -n 's/^Version=//p' "$A/compiler/version.info" 2>/dev/null | head -1)
case "$_ver_dir" in
  [0-9]*.[0-9]*) CANN_VERSION=$_ver_dir ;;
  *)             CANN_VERSION=${_ver:-unknown} ;;
esac
[ -z "$CANN_VERSION" ] && [ -f "$A/version.cfg" ] && CANN_VERSION=$(head -1 "$A/version.cfg")
export CANN_VERSION=${CANN_VERSION:-unknown}

# 950 只有 CANN >= 9.0 认识，8.x 的工具链连 dav 编号都没有
if [ "$GEN" = c310 ] && [ "$FLAG_STYLE" != npu-arch ]; then
    echo "[env] CANN $CANN_VERSION 不支持 $SOC_VERSION（950 系列需要 CANN >= 9.0）" >&2
    echo "      当前工具链只认 8.x 参数；请装 CANN 9.x，或 export SOC_VERSION=Ascend910B3 换用 910B 分支" >&2
    exit 1
fi

# ---------- 6. 头文件 / 库路径 ----------
CCE_INC=()
for d in "$A/include" "$A/include/base" "$A/x86_64-linux/include"; do
    [ -d "$d" ] && CCE_INC+=(-I"$d")
done
export CCE_INC

# 宿主（ACL）库目录：真实库在前，stub 在后（8.x 的 devlib 里是 stub，只能用于链接）
HOST_LIBS=()
for d in "$A/lib64" "$A/runtime/lib64" "$A/x86_64-linux/lib64" "$A/fwkacllib/lib64" "$A/x86_64-linux/devlib"; do
    [ -d "$d" ] && HOST_LIBS+=(-L"$d")
done
HOST_LIBS+=(-lascendcl)
export HOST_LIBS
# 真机额外要老 rt* 接口（8.x 的 <<<>>> 桩用 rtFunctionRegister）
HOST_LIBS_NPU=("${HOST_LIBS[@]}")
[ "$FLAG_STYLE" = cce-aicore-arch ] && HOST_LIBS_NPU+=(-lruntime)
export HOST_LIBS_NPU

# 仿真器库：9.x 按 dav 编号分目录，8.x 按芯片名分目录
DEV_SIM_LIBS=
for d in "$A/tools/simulator/${ARCH//-/_}/lib" "$A/x86_64-linux/simulator/$SOC_VERSION/lib"; do
    [ -d "$d" ] && { DEV_SIM_LIBS=$d; break; }
done
export DEV_SIM_LIBS
[ -n "$DEV_SIM_LIBS" ] || {
    echo "[env] 当前 CANN 没有 $SOC_VERSION 的仿真器" >&2
    echo "      找过: tools/simulator/${ARCH//-/_}/lib、x86_64-linux/simulator/$SOC_VERSION/lib" >&2
    exit 1; }

# 运行时的动态库搜索路径：真机只用宿主真实库（绝不放 devlib 里的链接桩），仿真再加上 camodel
HOST_RUN_DIRS=()
for d in "$A/runtime/lib64" "$A/lib64" "$A/x86_64-linux/lib64"; do
    [ -d "$d" ] && HOST_RUN_DIRS+=("$d")
done
export HOST_RUN_PATH=$(printf '%s\n' "${HOST_RUN_DIRS[@]}" | paste -sd:)
# 仿真要链到链接桩（camodel 提供实现），真机不能带：桩库会把驱动真库顶掉
SIM_STUB_DIRS=()
for d in "$A/x86_64-linux/devlib" "$A/devlib" "$A/fwkacllib/lib64"; do
    [ -d "$d" ] && SIM_STUB_DIRS+=("$d")
done
_sim_extra=
[ ${#SIM_STUB_DIRS[@]} -gt 0 ] && _sim_extra=:$(printf '%s\n' "${SIM_STUB_DIRS[@]}" | paste -sd:)
export SIM_LD_PATH=$DEV_SIM_LIBS:$HOST_RUN_PATH$_sim_extra
