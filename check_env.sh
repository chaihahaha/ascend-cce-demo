#!/bin/bash
# 真机环境自检：aclInit / aclrtSetDevice 这类失败的定位工具
#   ./check_env.sh
# 输出包含：工具链信息、驱动/设备、目标芯片与实卡是否一致、关键库解析、
# 以及一个最小 ACL 冒烟测试（aclInit -> aclrtSetDevice -> aclrtGetSocName）
set -u
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/env.sh"

decode() {
    case "$1" in
      0)      echo "OK" ;;
      500000) echo "ACL_ERROR_INTERNAL_ERROR（工具链/驱动/库不匹配）" ;;
      500001) echo "ACL_ERROR_FAILURE" ;;
      500003) echo "ACL_ERROR_RT_FAILURE" ;;
      500004) echo "ACL_ERROR_DRV_FAILURE（驱动侧失败）" ;;
      107000) echo "ACL_ERROR_RT_PARAM_INVALID（参数非法）" ;;
      507000) echo "ACL_ERROR_RT_INTERNAL_ERROR（runtime 内部错误）" ;;
      507008) echo "ACL_ERROR_RT_SOC_VERSION（芯片型号与驱动/固件不匹配）" ;;
      507013) echo "ACL_ERROR_RT_SYS_DMA" ;;
      *)      echo "未归类（$1）" ;;
    esac
}

echo "===== 1. 工具链 ====="
echo "CANN      : $A"
echo "CANN 版本 : $CANN_VERSION"
echo "编译器    : $DEV_BISHENG"
echo "参数风格  : $FLAG_STYLE"
echo "目标芯片  : $SOC_VERSION   ($ARCH / $GEN)"

echo
echo "===== 2. 驱动 / 设备 ====="
if command -v npu-smi >/dev/null 2>&1; then
    npu-smi info 2>&1 | head -14
else
    echo "npu-smi : 不可用"
fi
echo "驱动版本: $(head -1 /usr/local/Ascend/driver/version.info 2>/dev/null || echo '未安装 /usr/local/Ascend/driver')"
if ls /dev/davinci* >/dev/null 2>&1; then
    ls -l /dev/davinci* 2>/dev/null | head -3
else
    echo "/dev/davinci* : 不存在（容器需要 --device 映射）"
fi

echo
echo "===== 3. LD_LIBRARY_PATH ====="
if [ -z "${LD_LIBRARY_PATH:-}" ]; then
    echo "（空 —— 只靠 set_env.sh / ld.so.conf，通常就是干净的）"
else
    old_ifs=$IFS; IFS=:
    for d in $LD_LIBRARY_PATH; do
        case "$d" in
            *devlib*) echo "    警告: $d" ; echo "          devlib 里是链接用的桩库（libascend_hal.so 仅 46KB），真机上会让 aclInit 失败" ;;
            *)        echo "    $d" ;;
        esac
    done
    IFS=$old_ifs
fi

echo
echo "===== 4. 目标芯片 vs 实卡 ====="
real_soc=$(npu-smi info 2>/dev/null | grep -oE "(Ascend)?9[15]0[A-Za-z]*[ _-][0-9A-Za-z]+|910B[0-9]" | head -1)
echo "kernel 目标 : $SOC_VERSION"
echo "实卡识别   : ${real_soc:-未识别}"
[ -n "$real_soc" ] && case "$real_soc" in
    *950*|*910B*|*910_93*) echo "提示: 若两者芯片代际不同，请用 SOC_VERSION=<实卡型号> 重新编译" ;;
esac

echo
echo "===== 5. 可执行文件的库解析 ====="
LDP=$HOST_RUN_PATH${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
for bin in "$DIR/build/add_npu" "$DIR/build/add_npu_sim"; do
    [ -x "$bin" ] || continue
    echo "--- $bin"
    LD_LIBRARY_PATH=$LDP ldd "$bin" 2>/dev/null | grep -E "ascend|hal|runtime|camodel" | sed 's/^/    /'
done
[ -x "$DIR/build/add_npu" ] || echo "（还没编 --npu：./build_npu_target.sh --npu）"

echo
echo "===== 6. 最小 ACL 冒烟测试 ====="
mkdir -p "$DIR/build"
SMOKE_SRC=$DIR/build/acl_smoke.cpp
cat > "$SMOKE_SRC" <<'EOF'
#include <cstdio>
#include "acl/acl.h"
static void dump(const char* what, aclError r)
{
    const char* msg = aclGetRecentErrMsg();
    printf("%-16s -> %d  %s\n", what, (int)r, msg ? msg : "");
}
int main()
{
    aclError r = aclInit(nullptr);
    dump("aclInit", r);
    if (r != ACL_SUCCESS) return 1;
    r = aclrtSetDevice(0);
    dump("aclrtSetDevice", r);
    if (r != ACL_SUCCESS) { aclFinalize(); return 2; }
    const char* soc = aclrtGetSocName();
    printf("%-16s -> %s\n", "aclrtGetSocName", soc ? soc : "(null)");
    aclrtResetDevice(0);
    aclFinalize();
    return 0;
}
EOF
if ! "$DEV_BISHENG" -O2 -std=c++17 "${CCE_INC[@]}" "$SMOKE_SRC" -o "$DIR/build/acl_smoke" \
        "${HOST_LIBS_NPU[@]}" 2>"$DIR/build/acl_smoke.log"; then
    echo "编译冒烟程序失败："; head -5 "$DIR/build/acl_smoke.log"
else
    missing=$(LD_LIBRARY_PATH=$LDP ldd "$DIR/build/acl_smoke" 2>/dev/null | awk '/not found/{print $1}' | paste -sd' ')
    if [ -n "$missing" ]; then
        echo "缺库: $missing"
        echo "  libascendcl.so 由 CANN 提供 —— 先 source $A/set_env.sh"
        echo "  libascend_hal.so 由驱动包提供 —— 检查 /usr/local/Ascend/driver 是否安装且与 CANN 版本匹配"
        echo "冒烟结果   : 跳过（动态库不齐，跑起来必然失败）"
    else
        out=$(LD_LIBRARY_PATH=$LDP "$DIR/build/acl_smoke")
        rc=$?
        echo "$out"
        first=$(echo "$out" | sed -n 's/.*-> \([0-9][0-9]*\).*/\1/p' | head -1)
        [ -n "$first" ] && echo "首个错误码 : $(decode "$first")"
        case "$rc" in
          0) echo "冒烟结果   : OK（驱动可用）" ;;
          1) echo "冒烟结果   : aclInit 就失败 —— 库/驱动/容器环境问题" ;;
          2) echo "冒烟结果   : aclrtSetDevice 失败 —— 设备号、权限或驱动版本问题" ;;
        esac
    fi
fi
