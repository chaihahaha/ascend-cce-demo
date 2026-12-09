# 手写 CCE 算子：无昇腾硬件编译并运行（Ascend 950PR / 910B）

在一台**没有 NPU、没有驱动**的 x86 Linux 上，编译并真正执行一段**手写 CCE**（达芬奇 C，不是 Ascend C 的
`TPipe`/`TQue`/`LocalTensor` 封装）算子，同时在**真机**上可用。

- 算子：`z = x + y`，fp16，shape `(8, 2048)`，8 个 Vector 核，每核 8 块 × 256 个 half。
- 支持两代芯片、两代工具链，`./build_npu_target.sh` 一个参数切换设备码 / 仿真 / 真机三种产物。

## 实测矩阵

| 芯片 | CANN | 参数风格 | 设备码 | 仿真运行 |
|---|---|---|---|---|
| **Ascend 950PR**（dav-3510，C310） | 9.2.1 | `--npu-arch` + `--asc-aicore-lang` | ✅ `.aicore_binary` 0xe20 字节 | ✅ PASS，tick ≈ 10800 |
| **Ascend 910B3**（dav-2201，C220） | 9.2.1 | 同上 | ✅ 0xc08 字节 | ✅ PASS，tick ≈ 7000 |
| **Ascend 910B3** | **8.1.RC1** | `-x cce` + `--cce-aicore-arch` | ✅ 8.x 先出 relocatable，`--sim/--npu` 链接后可执行文件里是 `.aicore_binary` 0x7c0 | ✅ PASS，tick ≈ 7000 |

真机模式（`--npu`）在本机只验证到编译链接（无卡），二进制内嵌同一份设备码。

---

## 1. 环境要求

| 项 | 要求 |
|---|---|
| 操作系统 | x86_64 Linux（Ubuntu 22.04 / 24.04 实测） |
| CANN | **950 需要 ≥ 9.0**；**910B 从 8.x 起都可以**（本工程实测 8.1.RC1 / 9.2.1） |
| Python | 3.7 ~ 3.11，**只在安装 CANN 时用**，运行不依赖 |
| 硬件 | 不需要 NPU、不需要驱动；camodel 周期模型代替硬件 |

---

## 2. 安装 CANN（非 root）

**① 下载 toolkit 安装包**

```bash
mkdir -p ~/cann-pkg && cd ~/cann-pkg
# 9.2.1（950PR 必须 ≥ 9.0）
curl -L -O "https://ascend-repo.obs.cn-east-2.myhuaweicloud.com/CANN/CANN%209.2.1/Ascend-cann-toolkit_9.2.1_linux-x86_64.run"
chmod +x Ascend-cann-toolkit_9.2.1_linux-x86_64.run
```

8.x 的包同理，到 [Ascend 社区版下载页](https://www.hiascend.com/developer/download/community) 取对应版本。

**② 准备 3.7~3.11 的 Python**（安装脚本会拒绝 3.12+）

```bash
conda create -y -p $HOME/py310 python=3.10
export PATH=$HOME/py310/bin:$PATH
python3 --version        # 必须是 3.10.x
```

**③ 安装并自检**

```bash
./Ascend-cann-toolkit_9.2.1_linux-x86_64.run --install --quiet --install-path=$HOME/Ascend-9.2.1
ls $HOME/Ascend-9.2.1/cann/tools/bisheng_compiler/bin/bisheng    # 9.x 的编译器
ls $HOME/Ascend-9.2.1/cann/tools/simulator/dav_3510/lib          # 950 的仿真器
```

**不用**手动 `source set_env.sh`，`env.sh` 会自己把路径接上。

---

## 3. 工程结构

```
ascend-cce-demo/
├── env.sh                  # 定位 CANN / 编译器、芯片 -> 架构、参数风格、库路径
├── src/
│   ├── kernel_add.cce      # 手写 CCE 算子（两代芯片各一套写法）
│   └── main_npu.cpp        # Host 侧：ACL 初始化、分配、<<<>>> 下发、结果比对
├── build_npu_target.sh     # 编译：设备码 / 仿真可执行 / 真机可执行
├── run_sim.sh              # camodel 仿真运行（无需硬件）
├── run_npu.sh              # 真机运行（需要 NPU + 驱动）
├── check_env.sh            # 真机环境自检：驱动/设备/库解析 + 最小 ACL 冒烟
└── .gitignore              # 忽略构建产物与 dump
```

---

## 4. 复现步骤

```bash
git clone git@github.com:chaihahaha/ascend-cce-demo.git
cd ascend-cce-demo

./build_npu_target.sh --sim    # 编设备目标码 + 链接 camodel 的宿主程序
./run_sim.sh                   # camodel 上跑数值比对，输出周期数
```

**预期输出（编译）**

```
[build] CANN=/home/<user>/Ascend-9.2.1/cann  版本=9.2.1
[build] SOC=Ascend950PR_950z  架构=dav-3510  代数=c310  参数风格=npu-arch
[build] 设备目标码内嵌在 x86 ELF 的 .aicore_binary 段里：
  [ 3] .aicore_binary    PROGBITS         0000000000000000  00000460
       0000000000000e20  0000000000000000  WA       0     0     8
[build] .../build/add_npu_sim（camodel 仿真，无需硬件）
```

**预期输出（运行，略去 camodel 的 `[DRVSTUB_LOG]` 刷屏）**

```
[NPU] 下发 add_custom kernel, blockDim=8, SoC=Ascend950PR_9589    # 真机上这里打印实卡型号
z[0]=0.0000  z[1]=0.7500  z[16383]=6.7500
最大绝对误差 = 0.000000, 超阈值元素数 = 0
[INFO] Total tick: 10831          # 每次略有波动
RESULT: PASS
```

**三种产物**

| 命令 | 产物 | 用途 |
|---|---|---|
| `./build_npu_target.sh` | `build/add_kernel_<arch>.o` | 只出设备目标码，检查 `.aicore_binary` 段 |
| `./build_npu_target.sh --sim` | `build/add_npu_sim` | 链接 camodel，`./run_sim.sh` 在 x86 上跑 |
| `./build_npu_target.sh --npu` | `build/add_npu` | 链接真实 ACL 运行时，`./run_npu.sh` 上板 |

**真机完整流程**

```bash
source $ASCEND_HOME_PATH/set_env.sh      # 或者用你自己的 CANN 路径
./build_npu_target.sh --npu
./check_env.sh                           # 先自检：驱动 / 设备 / 库解析 / 最小 ACL 冒烟
./run_npu.sh
```

`check_env.sh` 会打印工具链、驱动版本、`/dev/davinci*`、`add_npu` 的库解析，并编译运行一个
只有 `aclInit` / `aclrtSetDevice` / `aclrtGetSocName` 的 20 行程序。**如果这个程序也失败，就与 kernel 无关**。

**换芯片 / 换工具链**（不用改脚本）

```bash
SOC_VERSION=Ascend910B3 ./build_npu_target.sh --sim && SOC_VERSION=Ascend910B3 ./run_sim.sh
ASCEND_HOME=~/Ascend/ascend-toolkit/8.1.RC1 SOC_VERSION=Ascend910B3 ./build_npu_target.sh --sim
```

**为什么没有 CMake 路线**

CANN 9.x 确实带 `find_package(ASC)`（`LANGUAGE ASC` + `CMAKE_ASC_RUN_MODE=sim|npu`），
但 8.x 没有这套 CMake 模块，同一份 `CMakeLists.txt` 在 8.1 上连配置都过不去。
两套构建各自维护一套编译参数，迟早会漂移（本工程早期的 CMake 脚本就因为 8.x 缺 `FindASC.cmake`
而只能跑一半）。本工程只有一个 `build_npu_target.sh`，直接调 bisheng，8.x / 9.x 共用一套逻辑。

需要 CMake 集成的，`git log` 里的 `cmake_build.sh`（commit `f33d4cf` 之前）可以直接取用，
或参考 `CMakeLists.txt` 的要点：`set_source_files_properties(src/main_npu.cpp PROPERTIES LANGUAGE ASC)`
+ `target_compile_options(... --asc-aicore-lang)` + `CMAKE_ASC_ARCHITECTURES=$ARCH`。

---

## 5. 编译产物与执行链路

| 阶段 | 谁做的 | 产物 |
|---|---|---|
| 设备码 | bisheng | x86 ELF 里的 `.aicore_binary` 段（Davinci 机器码） |
| 宿主程序 | 同一份源码 + ACL | `add_npu_sim` / `add_npu`，设备码作为 fatbin 内嵌其中 |
| 加载 + 下发 | ACL 运行时（`aclrtBinaryLoadFromData` / `aclrtLaunchKernelWithArgsArray`） | 目标码灌入核、按 blockDim 启动 |
| 执行 | camodel 或真实驱动 | 数值结果 + `Total tick` 周期数 |

`<<<>>>` 是 bisheng 的 kernel launch 语法，`main_npu.cpp` 里没有任何 Ascend C 头文件，
只 `#include "kernel_add.cce"` + `acl/acl.h`。

**`build/add_kernel_<arch>.o` 并不参与链接。** 它是同一份 kernel 单独再编一遍的产物，只用来肉眼确认
`.aicore_binary` 存在、有多大。真正的链路是一次调用完成：

```bash
bisheng ... src/main_npu.cpp -o build/add_npu      # kernel 被 #include 进来，同一次编译里处理
```

这一个命令同时产出三样东西：

1. 宿主的 `main()`（ACL 调用）；
2. 设备机器码，作为 `.aicore_binary` 段嵌进可执行文件；
3. 宿主侧的 `add_custom` 下发桩（反汇编里就是 `call __cce_rtKernelEagerLaunch`）。

所以可执行文件里 `nm` 能看到 `T add_custom`，`readelf -S` 能看到 `.aicore_binary`（两者大小与独立
`.o` 里的一致，因为是同一份源码编出来的）。

想做"设备码和宿主彻底分开"也可以：设备侧用 `--cce-aicore-only` 编出纯二进制，宿主侧不 `#include`
kernel，改用 `aclrtBinaryLoadFromData` 载入 + `aclrtBinaryGetFunction("add_custom")` 取函数 +
`aclrtLaunchKernel` 下发。本工程没走这条路，是因为它要多一层二进制提取和注册代码，对验证
"这份 CCE 能不能编、能不能跑"没有额外价值。

---

## 6. 8.x 与 9.x 的差异（`env.sh` 已自动处理）

| 项 | CANN 9.x | CANN 8.x |
|---|---|---|
| 编译器 | `tools/bisheng_compiler/bin/bisheng` | `x86_64-linux/ccec_compiler/bin/bisheng` |
| 目标架构 | `--npu-arch=dav-3510` | `-x cce --cce-aicore-arch=dav-c220-vec` |
| 语言开关 | `--asc-aicore-lang` | `-x cce` |
| 函数属性 | 编译器自动给 `__aicore__` / `__vector__` | 需自己 `#define __aicore__ [aicore]` |
| UB 数组 | `__ubuf__ half a[256]` 允许 | **不允许**，要写成 `(__ubuf__ half*)偏移` |
| ACL 头 | `include/acl/acl.h` | `x86_64-linux/include/acl/acl.h` |
| 仿真器 | `tools/simulator/dav_3510/lib` | `x86_64-linux/simulator/<芯片名>/lib` |

脚本判断方式不是读版本号，而是直接问编译器：

```bash
if "$DEV_BISHENG" --help 2>&1 | grep -q -- '--npu-arch'; then
    CCE_FLAGS=(--npu-arch="$ARCH" --asc-aicore-lang)
else
    CCE_FLAGS=(-x cce --cce-aicore-arch="$LEGACY")
fi
```

kernel 侧用 `__CCE_AICORE__` 分两套实现（见下节），8.x/9.x 都能编。

---

## 7. kernel 的两套写法与硬性约束

| | C310（950PR/950DT，`__CCE_AICORE__=310`） | C220（910B/910_93，`__CCE_AICORE__=220`） |
|---|---|---|
| GM→UB | `copy_gm_to_ubuf_align_v2`（长度/stride **按字节**） | `copy_gm_to_ubuf`（长度/stride **按 32B 块**） |
| 计算 | `__VEC_SCOPE__ { vlds → vadd → vsts }`，寄存器级 | `set_vector_mask` + `vadd(dst, src0, src1, ...)`，直接操作 UB 指针 |
| UB→GM | `copy_ubuf_to_gm_align_v2` | `copy_ubuf_to_gm` |

五条踩过的硬约束：

1. **向量指令必须写在 `__VEC_SCOPE__ { }` 里**（C310），否则 codegen 崩：
   `error in backend: Do not know how to split the result of this operator!`
2. **`__VEC_SCOPE__` 里的循环变量必须是 `uint16_t`**，否则报 `Induction variable must have a type uint16_t`。
3. **纯向量核函数要标 `__vector__`**（= `aiv`），否则 kernel 会同时编进 Cube 和 Vector 两遍，Cube 那遍报
   `... does not support the given target feature`。
4. **不要手传 `-D__NPU_ARCH__=3510`**，架构只由编译器参数决定（手传会打乱头文件分支，报 fp8 相关错误）。
5. **UB 用显式偏移 `(__ubuf__ half*)0`**，不用 `__ubuf__` 数组：8.x 编译器不接受数组带该属性，
   显式偏移两代都能编、也不需要额外分配。

本次实现是单缓冲 + 每相 `pipe_barrier(PIPE_ALL)`，所以 950 上 `Total tick ≈ 10800`；
要做性能需要自己用 `set_flag` / `wait_flag` 排双缓冲流水。

---

## 8. 芯片 → 架构编号

| 产品 | `SOC_VERSION` | dav 编号 | 代号 | 编译器给的宏 |
|---|---|---|---|---|
| **Ascend 950PR / 950DT** | `Ascend950PR_950z` | **`dav-3510`** | c310 | `__CCE_AICORE__=310`、`__DAV_C310__` |
| **Ascend 910B / 910_93** | `Ascend910B3` 等 | `dav-2201` | c220 | `__CCE_AICORE__=220`、`__DAV_C220__` |

有卡时 `env.sh` 会从 `npu-smi info` 自动取芯片名；无卡时默认 `Ascend950PR_950z`。
310P / 310B（M200 / M300）的 UB 是默认 Local Memory，写法不同，本工程会直接报错说明而不是编出一个坏产物。

> **950 的细分型号（`950z` / `957b` / `9589` …）共用 `dav-3510`**，编出来的设备码可以互跑。
> 程序启动时会打印实际运行的芯片（`aclrtGetSocName()`），例如真机上 `SoC=Ascend950PR_957b`、
> camodel 上 `SoC=Ascend950PR_9589`（那是仿真器自己的标签）。想让日志型号与实卡完全一致，就
> `SOC_VERSION=Ascend950PR_957b` 重编，产物内容不变。

---

## 9. 真机排错（aclInit / aclrtSetDevice 失败）

`aclInit` 失败时 kernel 还没开始跑，问题一定在**库、驱动或容器环境**，与 CCE 代码无关。
先跑 `./check_env.sh`，再对照下表。

| 错误码 | 含义 | 常见原因与处理 |
|---|---|---|
| `500000` | `ACL_ERROR_INTERNAL_ERROR`（通用内部错误） | ① `LD_LIBRARY_PATH` 里混进 CANN 的**链接桩**（`x86_64-linux/devlib` 下 `libascend_hal.so` 只有 46KB，真库来自驱动包）→ 只 `source set_env.sh`，别再手动加 devlib；② 驱动包没装或与 CANN 版本不匹配；③ 容器没映射 `/dev/davinci*` |
| `500004` | `ACL_ERROR_DRV_FAILURE` | 驱动/固件异常，`npu-smi info` 通常也会报错 |
| `507008` | `ACL_ERROR_RT_SOC_VERSION` | 编译用的 `SOC_VERSION` 与实卡不一致（如编成 950PR 却插 910B），用实卡型号重编 |
| `107000` | `ACL_ERROR_RT_PARAM_INVALID` | `aclrtSetDevice` 的设备号越界（多卡机器 `npu-smi info` 看实际 ID） |
| `libascend_hal.so: cannot open` | 驱动库找不到 | 驱动没装，或 `/etc/ld.so.conf.d/` 里没有 driver 路径（重装驱动包会写） |

排查顺序（每一步都能独立排除一类问题）：

```bash
npu-smi info                                   # 驱动 + 固件 + 卡是否正常
cat /usr/local/Ascend/driver/version.info      # 驱动版本，需与 CANN 主版本匹配
ls /dev/davinci*                               # 容器里没有就加 --device=/dev/davinci0 ...
unset LD_LIBRARY_PATH; source $ASCEND_HOME_PATH/set_env.sh   # 用干净的库路径
./check_env.sh                                 # 冒烟程序仍失败 = 环境问题
```

---

## 10. 换机器要改什么

| 情况 | 要做的事 |
|---|---|
| CANN 装在 `/usr/local/Ascend`（root 装） | 不用改，`env.sh` 会依次探测常见路径 |
| 装在别的位置 | `export ASCEND_HOME=<路径>/cann` 后再跑脚本 |
| 芯片不是 950PR | `export SOC_VERSION=Ascend910B3`，`env.sh` 自动换成 dav-2201 和对应写法 |
| 跑真机 | `source $ASCEND_HOME_PATH/set_env.sh`，然后 `./run_npu.sh` |

---

## 11. 构建与仿真产物

`.gitignore` 已挡住 `build/`、`out/`、`core*.dump`、`cceprint/` 等构建与仿真产物，
仓库里只有源码和脚本；`run_sim.sh` 产生的 dump 都落在 `out/`。
