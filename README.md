# 手写 CCE 算子：无昇腾硬件编译并运行（Ascend 950PR）

在**没有 NPU、没有驱动**的 x86 Linux 上，编译并真正执行一段**手写 CCE**（达芬奇 C，不是 Ascend C 的
`TPipe`/`TQue`/`LocalTensor` 封装）算子，芯片目标 `Ascend950PR_950z`（dav-3510 / arch35）。

- 算子：`z = x + y`，fp16，shape `(8, 2048)`，8 个 Vector 核，每核 8 块 × 256 个 half。
- 验证结果：设备目标码 `.aicore_binary` 段 `0x2318` 字节；camodel 仿真 `最大绝对误差 = 0.000000`、`RESULT: PASS`。

---

## 1. 环境要求

| 项 | 要求 |
|---|---|
| 操作系统 | x86_64 Linux（Ubuntu 22.04 / 24.04 实测） |
| CANN | **≥ 9.0**，本工程用 **9.2.1**（CANN 8.x 不支持 950 系列） |
| Python | 3.7 ~ 3.11，**只在安装 CANN 时用**，运行不依赖 |
| 硬件 | 不需要 NPU，也不需要驱动；camodel 周期模型代替硬件 |

---

## 2. 安装 CANN 9.2.1（非 root）

**① 下载 toolkit 安装包**（约 1.3 GB）

```bash
mkdir -p ~/cann-pkg && cd ~/cann-pkg
curl -L -O "https://ascend-repo.obs.cn-east-2.myhuaweicloud.com/CANN/CANN%209.2.1/Ascend-cann-toolkit_9.2.1_linux-x86_64.run"
chmod +x Ascend-cann-toolkit_9.2.1_linux-x86_64.run
```

链接若失效，到 [Ascend 社区版下载页](https://www.hiascend.com/developer/download/community) 取
CANN 9.x 的 `Ascend-cann-toolkit_*_linux-x86_64.run`。

**② 准备 3.7~3.11 的 Python**

安装脚本会拒绝 3.12+。若系统自带的 Python 版本过高，单独建一个：

```bash
conda create -y -p $HOME/py310 python=3.10
export PATH=$HOME/py310/bin:$PATH
python3 --version        # 必须是 3.10.x
```

**③ 安装到 `~/Ascend-9.2.1`**

```bash
./Ascend-cann-toolkit_9.2.1_linux-x86_64.run --install --quiet --install-path=$HOME/Ascend-9.2.1
```

**④ 确认装好了**

```bash
ls $HOME/Ascend-9.2.1/cann/set_env.sh
ls $HOME/Ascend-9.2.1/cann/tools/bisheng_compiler/bin/bisheng
ls $HOME/Ascend-9.2.1/cann/tools/simulator/dav_3510/lib
```

三者都在就齐了。**不用**手动 `source set_env.sh`，本工程 `env.sh` 会自己把路径接上。

---

## 3. 工程结构

```
ascend-cce-demo/
├── env.sh                  # 定位 CANN、芯片 -> dav 编号、仿真器库路径
├── src/
│   ├── kernel_add.cce      # 手写 CCE 算子（GM/UB 搬运 + 寄存器级向量指令）
│   └── main_npu.cpp        # Host 侧：ACL 初始化、分配、<<<>>> 下发、结果比对
├── build_npu_target.sh     # 编译：设备目标码；--with-sim 再产出 Host+Device 可执行程序
├── run_sim.sh              # camodel 仿真运行
├── CMakeLists.txt          # 官方 CMake 路线（LANGUAGE ASC + CMAKE_ASC_RUN_MODE）
├── cmake_build.sh          # sim / npu 两种模式
└── .gitignore              # 忽略构建产物与 dump
```

---

## 4. 复现步骤

```bash
git clone git@github.com:chaihahaha/ascend-cce-demo.git
cd ascend-cce-demo

./build_npu_target.sh --with-sim   # ① 编设备目标码  ② 编 Host+Device 可执行程序
./run_sim.sh                       # ③ camodel 仿真执行
```

**预期输出（第 ① 步）**

```
[build] CANN=/home/<user>/Ascend-9.2.1/cann  SOC=Ascend950PR_950z  架构=dav-3510
[build] 设备目标码内嵌在 x86 ELF 的 .aicore_binary 段里：
  [ 3] .aicore_binary    PROGBITS         0000000000000000  00000460
       0000000000002318  0000000000000000  WA       0     0     8
```

**预期输出（第 ③ 步，略去 camodel 的 `[DRVSTUB_LOG]` 刷屏）**

```
[NPU 仿真] 下发 add_custom kernel, blockDim=8
z[0]=0.0000  z[1]=0.7500  z[16383]=6.7500
最大绝对误差 = 0.000000, 超阈值元素数 = 0
[INFO] Total tick: 11043          # 每次略有波动，实测 11000 ~ 11060
RESULT: PASS
```

**官方 CMake 路线（等价，同样跑仿真）**

```bash
./cmake_build.sh sim     # 配置 + 编译 + 运行，产物在 build-cmake-sim/
./cmake_build.sh npu     # 真机模式，编译链接通过（本机无卡，只到链接）
```

---

## 5. 编译产物与执行链路

| 阶段 | 谁做的 | 产物 |
|---|---|---|
| 设备码 | `bisheng --asc-aicore-lang --npu-arch=dav-3510` | x86 ELF 里的 `.aicore_binary` 段（Davinci 目标码） |
| 宿主程序 | 同一个 bisheng | `add_npu`，`.aicore_binary` 作为 fatbin 内嵌其中 |
| 加载 + 下发 | ACL 运行时（`aclrtBinaryLoadFromData` / `aclrtLaunchKernelWithArgsArray`） | 目标码灌入核、按 blockDim 启动 |
| 执行 | camodel（`libruntime_camodel` + `libnpu_drv_camodel`） | 数值结果 + `Total tick` 周期数 |

`<<<>>>` 是 bisheng 的 kernel launch 语法，`main_npu.cpp` 里不需要任何 Ascend C 头文件，
只 `#include "kernel_add.cce"` + `acl/acl.h`。有真机时同一份宿主程序直接可用。

---

## 6. kernel 内几个必须遵守的约定

1. **向量指令必须写在 `__VEC_SCOPE__ { }` 里**，编译器据此做 SIMD 指令映射；不写会在 codegen 崩：
   `error in backend: Do not know how to split the result of this operator!`
2. **`__VEC_SCOPE__` 里的循环变量必须是 `uint16_t`**，否则报 `Induction variable must have a type uint16_t`。
3. **纯向量核函数要标 `__vector__`**（= `aiv`），否则 kernel 会同时编进 Cube 和 Vector 两遍，Cube 那遍报
   `... does not support the given target feature`。
4. **UB 搬运用 `*_align_v2` 系列**（`copy_gm_to_ubuf_align_v2` / `copy_ubuf_to_gm_align_v2`），
   老式 `copy_ubuf_to_gm` 在 3510 上不可用；长度和 stride **都以字节计**。
5. **只靠 `--npu-arch=` 选架构**，不要手传 `-D__NPU_ARCH__=3510`（会打乱头文件分支，报 fp8 相关错误）。

本次实现是单缓冲 + 每相 `pipe_barrier(PIPE_ALL)`，所以 `Total tick ≈ 11000`；
要做性能需要自己用 `set_flag` / `wait_flag` 排双缓冲流水。

---

## 7. 芯片 → dav 编号

| 产品 | `SOC_VERSION` | dav 编号 | 编译器给的宏 |
|---|---|---|---|
| **Ascend 950PR / 950DT** | `Ascend950PR_950z` | **`dav-3510`**（arch35） | `__CCE_AICORE__=310`、`__DAV_C310__`、`__NPU_ARCH__=3510` |
| Atlas A2 / A3（910B / 910_93） | `Ascend910B3` 等 | `dav-2201`（arch22） | `__CCE_AICORE__=220`、`__DAV_C220__` |
| Atlas 推理（310P） | `Ascend310P3` | `dav-2002` | `__CCE_AICORE__=200` |
| Atlas 200I/500 A2（310B） | `Ascend310B4` | `dav-3002` | `__CCE_AICORE__=300` |

有卡时 `env.sh` 会从 `npu-smi info` 自动取芯片名；无卡时默认 `Ascend950PR_950z`。

---

## 8. 换机器 / 换芯片

| 情况 | 要做的事 |
|---|---|
| CANN 装在 `/usr/local/Ascend`（root 装） | 不用改，`env.sh` 会依次探测 `~/Ascend-9.2.1/cann`、`~/Ascend/cann`、`/usr/local/Ascend/cann` |
| 装在别的位置 | `export ASCEND_HOME=<路径>/cann` 后再跑脚本 |
| 芯片不是 950PR | `export SOC_VERSION=Ascend910B3` 之类，`env.sh` 自动换成对应 dav |
| 跑真机 | `source $ASCEND_HOME/set_env.sh`，然后执行 `cmake_build.sh npu` 产出的 `build-cmake-npu/demo` |

> 换到 910B（C220）时，本 kernel 的 `vlds/vadd/vsts` 与 `*_align_v2` 搬运写法需要按 C220 的指令集调整。

---

## 9. 构建与仿真产物

`.gitignore` 已挡住 `build/`、`build-cmake-*/`、`out/`、`core*.dump`、`cceprint/` 等构建与仿真产物，
仓库里只有源码和脚本；`cmake_build.sh sim` / `run_sim.sh` 产生的 dump 都落在 `out/`。
