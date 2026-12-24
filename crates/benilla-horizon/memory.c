// wow-nx: the app's memory, for benilla.txt (benilla-app's switch.rs logs it every 10 s): the process's own memory
// against its limit (svcGetInfo). The Rust heap's bytes are counted in alloc.rs; the GPU blocks in the deko3d backend.
#include <switch.h>

int wownx_process_memory(unsigned long long *used, unsigned long long *total) {
    u64 u = 0, t = 0;
    if (R_FAILED(svcGetInfo(&t, InfoType_TotalMemorySize, CUR_PROCESS_HANDLE, 0))) return -1;
    if (R_FAILED(svcGetInfo(&u, InfoType_UsedMemorySize, CUR_PROCESS_HANDLE, 0))) return -1;
    *used = (unsigned long long)u;
    *total = (unsigned long long)t;
    return 0;
}
