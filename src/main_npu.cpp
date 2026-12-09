/**
 * Host 侧：NPU 目标（仿真器 / 真机）运行入口
 * 与 kernel 放在同一编译单元，用 <<<>>> 语法下发任务（kernel 是手写 CCE，标了 __vector__，只走 AIV）。
 * 只用 ACL + libc：CANN 8.x 的 -x cce 不会自动链 libstdc++，这里刻意不用 STL。
 */
#include "kernel_add.cce"

#include <cstdio>
#include <cstdlib>
#include <cmath>
#include "acl/acl.h"

#define CHECK_ACL(expr)                                                              \
    do {                                                                             \
        aclError _ret = (expr);                                                      \
        if (_ret != ACL_SUCCESS) {                                                   \
            printf("[ERROR] %s:%d  %s -> aclError=%d\n", __FILE__, __LINE__, #expr,   \
                   (int)_ret);                                                       \
            return -1;                                                               \
        }                                                                            \
    } while (0)

int main()
{
    const size_t byteSize = TOTAL_LENGTH * sizeof(uint16_t);
    half *xHost = (half *)malloc(byteSize);
    half *yHost = (half *)malloc(byteSize);
    half *zHost = (half *)malloc(byteSize);

    CHECK_ACL(aclInit(nullptr));
    CHECK_ACL(aclrtSetDevice(0));
    aclrtContext context = nullptr;
    aclrtStream stream = nullptr;
    CHECK_ACL(aclrtCreateContext(&context, 0));
    CHECK_ACL(aclrtCreateStream(&stream));

    for (int32_t i = 0; i < TOTAL_LENGTH; i++) {
        xHost[i] = (half)((float)(i % 17) * 0.5f);
        yHost[i] = (half)((float)(i % 13) * 0.25f);
        zHost[i] = (half)0.0f;
    }

    uint8_t *x = nullptr, *y = nullptr, *z = nullptr;
    CHECK_ACL(aclrtMalloc((void **)&x, byteSize, ACL_MEM_MALLOC_HUGE_FIRST));
    CHECK_ACL(aclrtMalloc((void **)&y, byteSize, ACL_MEM_MALLOC_HUGE_FIRST));
    CHECK_ACL(aclrtMalloc((void **)&z, byteSize, ACL_MEM_MALLOC_HUGE_FIRST));
    CHECK_ACL(aclrtMemcpy(x, byteSize, xHost, byteSize, ACL_MEMCPY_HOST_TO_DEVICE));
    CHECK_ACL(aclrtMemcpy(y, byteSize, yHost, byteSize, ACL_MEMCPY_HOST_TO_DEVICE));

    const char* soc = aclrtGetSocName();       // 实际跑在哪种芯片上（camodel 会给它自己的标签）
    printf("[NPU] 下发 add_custom kernel, blockDim=%d, SoC=%s\n", BLOCK_NUM, soc ? soc : "unknown");
    add_custom<<<BLOCK_NUM, nullptr, stream>>>(x, y, z);
    CHECK_ACL(aclrtSynchronizeStream(stream));

    CHECK_ACL(aclrtMemcpy(zHost, byteSize, z, byteSize, ACL_MEMCPY_DEVICE_TO_HOST));

    int32_t errCount = 0;
    float maxDiff = 0.0f;
    for (int32_t i = 0; i < TOTAL_LENGTH; i++) {
        float golden = (float)xHost[i] + (float)yHost[i];
        float diff = fabsf(golden - (float)zHost[i]);
        if (diff > maxDiff) maxDiff = diff;
        if (diff > 1e-2f) errCount++;
    }
    printf("z[0]=%.4f  z[1]=%.4f  z[%d]=%.4f\n", (float)zHost[0], (float)zHost[1],
           TOTAL_LENGTH - 1, (float)zHost[TOTAL_LENGTH - 1]);
    printf("最大绝对误差 = %.6f, 超阈值元素数 = %d\n", maxDiff, errCount);

    aclrtFree(x);
    aclrtFree(y);
    aclrtFree(z);
    free(xHost);
    free(yHost);
    free(zHost);
    aclrtDestroyStream(stream);
    aclrtDestroyContext(context);
    aclrtResetDevice(0);
    aclFinalize();

    printf("%s\n", errCount == 0 ? "RESULT: PASS" : "RESULT: FAIL");
    return errCount == 0 ? 0 : 1;
}
