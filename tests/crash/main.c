// An app that crashes on demand, for tests/smoke.sh: CROSS writes to address 0, CIRCLE calls it.
#include <psp2/ctrl.h>
#include <psp2/kernel/clib.h>
#include <psp2/kernel/threadmgr.h>

int main(void) {
    volatile unsigned address = 0;
    while (1) {
        SceCtrlData pad;
        sceCtrlPeekBufferPositive(0, &pad, 1);
        if (pad.buttons & (SCE_CTRL_CROSS | SCE_CTRL_CIRCLE)) sceClibPrintf("last words of the app\n");
        if (pad.buttons & SCE_CTRL_CROSS) *(volatile int*)address = 1;
        if (pad.buttons & SCE_CTRL_CIRCLE) ((void (*)(void))address)();
        sceKernelDelayThread(16 * 1000);
    }
}
