cmake_minimum_required(VERSION 3.16)
# 官方推荐路径（CANN 8.1+）：ASC 语言 + CMAKE_ASC_RUN_MODE 切换运行模式
#   cmake -DCMAKE_ASC_RUN_MODE=sim ..   NPU 域仿真（camodel，无需 NPU，有 cycle 数据）
#   cmake -DCMAKE_ASC_RUN_MODE=npu ..   真机/上板
# 需要先 source $ASCEND_HOME_PATH/set_env.sh（bisheng 靠 ASCEND_HOME_PATH 找 CANN）
# cmake_build.sh 会把 ARCH 传进来；直接跑 cmake 时按环境变量 ARCH 取，缺省 950PR

if(DEFINED ENV{ARCH})
  set(_asc_arch_default "$ENV{ARCH}")
else()
  set(_asc_arch_default "dav-3510")
endif()
set(CMAKE_ASC_ARCHITECTURES "${_asc_arch_default}" CACHE STRING "NPU 架构: dav-3510=950PR/950DT, dav-2201=910B/910_93")
list(APPEND CMAKE_MODULE_PATH "$ENV{ASCEND_HOME_PATH}/x86_64-linux/tikcpp/ascendc_kernel_cmake/asc_modules")

find_package(ASC REQUIRED)
project(ascend_cce_demo LANGUAGES ASC CXX)

# 同一个源文件里既有 kernel 又有 <<<>>> 下发，按 ASC 语言编译（扩展名是 .cpp，需要显式指定）
# kernel 本身是 src/kernel_add.cce，被 main_npu.cpp #include 进来，
# 所以 CMake 只需管 main_npu.cpp；CANN 9.x CMake 默认的后缀是 .asc，用 .cce 时不必改 CMAKE_ASC_SOURCE_FILE_EXTENSIONS。
add_executable(demo src/main_npu.cpp)
set_source_files_properties(src/main_npu.cpp PROPERTIES LANGUAGE ASC)
set_target_properties(demo PROPERTIES LINKER_LANGUAGE ASC)
target_compile_options(demo PRIVATE $<$<COMPILE_LANGUAGE:ASC>:--asc-aicore-lang>)
target_include_directories(demo PRIVATE
  $ENV{ASCEND_HOME_PATH}/include
  $ENV{ASCEND_HOME_PATH}/include/base
  $ENV{ASCEND_HOME_PATH}/compiler/tikcpp/tikcfw
  $ENV{ASCEND_HOME_PATH}/compiler/tikcpp/tikcfw/interface
  $ENV{ASCEND_HOME_PATH}/compiler/tikcpp/tikcfw/impl)
