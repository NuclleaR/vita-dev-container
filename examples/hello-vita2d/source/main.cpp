#include <psp2/ctrl.h>
#include <psp2/kernel/processmgr.h>
#include <psp2/message_dialog.h>
#include <psp2/touch.h>
#include <vita2d.h>

#include <cstdio>

static void copyFile(const char* from, const char* to) {
    FILE* in = std::fopen(from, "rb");
    if (!in) return;
    FILE* out = std::fopen(to, "wb");
    if (out) {
        char buf[256];
        size_t n;
        while ((n = std::fread(buf, 1, sizeof buf, in)) > 0) std::fwrite(buf, 1, n, out);
        std::fclose(out);
    }
    std::fclose(in);
}

// Every input the app gets is one line in hello-log.txt, so a test can check what arrived.
static FILE* inputLog;

template <typename... Args>
static void logInput(const char* format, Args... args) {
    if (!inputLog) return;
    std::fprintf(inputLog, format, args...);
    std::fflush(inputLog);
}

// -1, 0 or 1 for a stick axis, which rests at about 128.
static int direction(int axis) { return axis < 64 ? -1 : axis > 192 ? 1 : 0; }

static void logStick(const char* name, int x, int y, int (&last)[2]) {
    const int now[2] = {direction(x), direction(y)};
    if ((now[0] || now[1]) && (now[0] != last[0] || now[1] != last[1])) {
        logInput("%s %d,%d\n", name, now[0], now[1]);
    }
    last[0] = now[0];
    last[1] = now[1];
}

struct Point {
    int x;
    int y;
};

// True once for every new touch on the panel. The panel reports twice the screen's resolution.
static bool newTouch(SceTouchPortType port, bool& held, Point& point) {
    SceTouchData touch{};
    sceTouchPeek(port, &touch, 1);
    const bool now = touch.reportNum > 0;
    const bool started = now && !held;
    held = now;
    if (started) point = {touch.report[0].x / 2, touch.report[0].y / 2};
    return started;
}

// tests/smoke.sh looks for this text in the middle of the screen.
static void openDialog() {
    SceMsgDialogUserMessageParam message{};
    message.buttonType = SCE_MSG_DIALOG_BUTTON_TYPE_OK;
    message.msg = reinterpret_cast<const SceChar8*>("MMMMMMMM");
    SceMsgDialogParam param;
    sceMsgDialogParamInit(&param);
    param.mode = SCE_MSG_DIALOG_MODE_USER_MSG;
    param.userMsgParam = &message;
    sceMsgDialogInit(&param);
}

int main() {
    // tests/smoke.sh puts these files in place and compares what comes back on the memory card.
    copyFile("ux0:data/hello-in.txt", "ux0:data/hello-out.txt");
    copyFile("ur0:data/hello-in.txt", "ux0:data/hello-ur0.txt");
    inputLog = std::fopen("ux0:data/hello-log.txt", "wb");

    vita2d_init();
    // tests/smoke.sh checks these colours in the screenshot.
    constexpr unsigned navy = RGBA8(0x10, 0x20, 0x40, 0xFF);
    constexpr unsigned orange = RGBA8(0xFF, 0x80, 0x00, 0xFF);
    constexpr unsigned white = RGBA8(0xFF, 0xFF, 0xFF, 0xFF);
    vita2d_set_clear_color(navy);
    vita2d_font* font = vita2d_load_font_file("app0:font.ttf");

    sceCtrlSetSamplingMode(SCE_CTRL_MODE_ANALOG);
    sceTouchSetSamplingState(SCE_TOUCH_PORT_FRONT, SCE_TOUCH_SAMPLING_STATE_START);
    sceTouchSetSamplingState(SCE_TOUCH_PORT_BACK, SCE_TOUCH_SAMPLING_STATE_START);

    bool pressed = false, touched = false, rearTouched = false;
    bool frontHeld = false, rearHeld = false;
    unsigned lastButtons = 0;
    int left[2] = {}, right[2] = {};

    while (true) {
        SceCtrlData pad{};
        sceCtrlPeekBufferPositive(0, &pad, 1);
        const unsigned down = pad.buttons & ~lastButtons;
        lastButtons = pad.buttons;
        if (down) logInput("buttons %06x\n", down);
        logStick("left", pad.lx, pad.ly, left);
        logStick("right", pad.rx, pad.ry, right);
        if (down & SCE_CTRL_CROSS) pressed = !pressed;
        if (down & SCE_CTRL_TRIANGLE) openDialog();
        if (sceMsgDialogGetStatus() == SCE_COMMON_DIALOG_STATUS_FINISHED) sceMsgDialogTerm();

        Point point;
        if (newTouch(SCE_TOUCH_PORT_FRONT, frontHeld, point)) {
            logInput("front %d,%d\n", point.x, point.y);
            const int dx = point.x - 480;
            const int dy = point.y - 380;
            if (dx * dx + dy * dy <= 60 * 60) touched = !touched;
        }
        if (newTouch(SCE_TOUCH_PORT_BACK, rearHeld, point)) {
            logInput("rear %d,%d\n", point.x, point.y);
            rearTouched = !rearTouched;
        }

        vita2d_start_drawing();
        vita2d_clear_screen();
        vita2d_draw_rectangle(330, 180, 300, 90, pressed ? white : orange);
        vita2d_draw_fill_circle(480, 380, 60, touched ? white : orange);
        vita2d_draw_rectangle(780, 320, 120, 120, rearTouched ? white : orange);
        if (font) {
            vita2d_font_draw_text(font, 330, 100, white, 40, "Hello, vita2d!");
            vita2d_font_draw_text(font, 160, 510, white, 24,
                                  "Cross, tap or rear touch: recolour, Triangle: dialog, START: exit");
        }
        vita2d_end_drawing();
        vita2d_common_dialog_update();
        vita2d_swap_buffers();

        // START leaves only after its line is in the log.
        if (down & SCE_CTRL_START) break;
    }

    if (inputLog) std::fclose(inputLog);
    vita2d_wait_rendering_done();
    if (font) vita2d_free_font(font);
    vita2d_fini();
    sceKernelExitProcess(0);
}
