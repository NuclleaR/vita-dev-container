#!/bin/bash
# End-to-end check: build the example in the container, run it in the emulator, press every
# button, move the sticks, touch both panels, and compare pixels and the app's own input log.
# Then: a burst of screenshots, a contact sheet, and files going both ways on the memory card.
set -euo pipefail
cd "$(dirname "$0")/.."

out=build/smoke
rm -rf "$out"
mkdir -p "$out"

fail() { echo "FAIL: $*" >&2; exit 1; }

# expect_pixel <png> <x> <y> <RRGGBB> <what>
expect_pixel() {
    local got
    got=$(bin/vita magick-pixel "$1" "$2" "$3")
    [[ $got == "$4" ]] || fail "$5: pixel $2,$3 of $1 is $got, expected $4"
    echo "ok: $5"
}

# build <source folder> <build folder>
build() {
    bin/vita cmake -G Ninja -S "$1" -B "$2" >/dev/null
    bin/vita cmake --build "$2" >/dev/null
}

rm -rf examples/hello-vita2d/build
build tests/crash "$out/crash" &
crash_build=$!
build examples/hello-vita2d examples/hello-vita2d/build
app=examples/hello-vita2d/build/hello-vita2d.vpk
[[ -s $app ]] || fail "no $app"
echo "ok: example builds"

mkdir -p "$out/ux0/data" "$out/fs/ur0/data"
echo "seeded by the test" >"$out/ux0/data/hello-in.txt"
echo "from the firmware folder" >"$out/fs/ur0/data/hello-in.txt"
UX0=$out/ux0 VITA_FS=$out/fs bin/vita vita-shot "$app" "shot:$out/start.png" \
    key:CROSS "shot:$out/button.png" tap:480,380 "shot:$out/touch.png" rtap:200,300 "shot:$out/rear.png" \
    "burst:3:0.3:$out/burst" key:TRIANGLE wait:1 "shot:$out/dialog.png"

[[ $(bin/vita identify -format '%wx%h' "$out/start.png") == 960x544 ]] || fail "screenshot is not 960x544"
echo "ok: screenshot is exactly the screen"

expect_pixel "$out/start.png" 10 10 102040 "background"
expect_pixel "$out/start.png" 480 225 FF8000 "rectangle"
expect_pixel "$out/start.png" 480 380 FF8000 "circle"
expect_pixel "$out/start.png" 840 380 FF8000 "square"
expect_pixel "$out/button.png" 480 225 FFFFFF "the cross button recolours the rectangle"
expect_pixel "$out/button.png" 480 380 FF8000 "the cross button leaves the circle alone"
expect_pixel "$out/touch.png" 480 380 FFFFFF "tap recolours the circle"
expect_pixel "$out/touch.png" 840 380 FF8000 "tap leaves the rear panel alone"
expect_pixel "$out/rear.png" 840 380 FFFFFF "rear tap recolours the square"

for i in 1 2 3; do
    [[ -s $out/burst/$i.png ]] || fail "burst: no $out/burst/$i.png"
done
[[ ! -e $out/burst/4.png ]] || fail "burst: more shots than asked for"
expect_pixel "$out/burst/3.png" 10 10 102040 "burst shots show the app"

bin/vita vita-sheet "$out/burst" "$out/sheet.png"
[[ -s $out/sheet.png ]] || fail "no contact sheet"
echo "ok: contact sheet"

# The emulator draws the system dialogs itself, and without a font it draws them empty.
# The example's dialog says "MMMMMMMM", in this box.
bright=$(bin/vita convert "$out/dialog.png" -crop 140x24+410+232 +repage \
    -colorspace gray -threshold 80% -format '%[fx:int(1000*mean)]' info:)
(( bright >= 30 )) || fail "the system dialog has no text: $bright/1000 of its text box is bright"
echo "ok: system dialogs have text"

[[ $(cat "$out/ux0/data/hello-out.txt" 2>/dev/null) == "seeded by the test" ]] ||
    fail "memory card: the app did not copy hello-in.txt to hello-out.txt"
echo "ok: the memory card is a project folder, both ways"

[[ $(cat "$out/ux0/data/hello-ur0.txt" 2>/dev/null) == "from the firmware folder" ]] ||
    fail "VITA_FS: the app did not see ur0:data/hello-in.txt"
echo "ok: VITA_FS files are in the emulated Vita"

# Every key once except TRIANGLE, which the first run pressed and which opens the dialog. START is
# last: it makes the example exit, and that is a normal end of a run.
UX0=$out/ux0 bin/vita vita-shot "$app" \
    key:UP key:DOWN key:LEFT key:RIGHT key:CROSS key:CIRCLE key:SQUARE key:L key:R key:SELECT \
    key:LUP key:LDOWN key:LLEFT key:LRIGHT key:RUP key:RDOWN key:RLEFT key:RRIGHT \
    tap:0,0 tap:959,543 rtap:480,272 key:START ||
    fail "a run that ends with the app's own exit is reported as a failure"
echo "ok: the app may exit at the last step"

# Buttons are the bits of SceCtrlButtons. A rear tap is where the finger would be behind the screen;
# the rear panel is a bit lower than the screen, so its Y is not the same.
expected="buttons 000010
buttons 000040
buttons 000080
buttons 000020
buttons 004000
buttons 002000
buttons 008000
buttons 000100
buttons 000200
buttons 000001
left 0,-1
left 0,1
left -1,0
left 1,0
right 0,-1
right 0,1
right -1,0
right 1,0
front 0,0
front 959,543
rear 480,249
buttons 000008"
diff <(echo "$expected") "$out/ux0/data/hello-log.txt" >&2 || fail "the app got other input than vita-shot sent (< expected, > got)"
echo "ok: every key, both sticks and both touch panels reach the app"

if BOOT_WAIT=1 bin/vita vita-shot "$app" key:START wait:1 "shot:$out/after-exit.png" 2>"$out/exit.txt"; then
    fail "vita-shot succeeded although the app exited before the last step"
fi
grep -q 'exited' "$out/exit.txt" || fail "early exit: unclear message: $(cat "$out/exit.txt")"
[[ ! -e $out/after-exit.png ]] || fail "early exit: a screenshot of nothing was saved"
echo "ok: an app that exits early is an error"

# To the emulator a crash is an exit with code 0, so a crash at the last step must not look like one.
wait "$crash_build" || fail "tests/crash does not build"
for key in CROSS CIRCLE; do
    if BOOT_WAIT=1 bin/vita vita-shot "$out/crash/crash.vpk" "key:$key" 2>"$out/crash.txt"; then
        fail "vita-shot succeeded although the app crashed (key $key)"
    fi
    grep -q 'crashed' "$out/crash.txt" || fail "crash: unclear message: $(cat "$out/crash.txt")"
    grep -q 'last words of the app' "$out/crash.txt" || fail "crash: the app's own output is not shown: $(cat "$out/crash.txt")"
done
echo "ok: a crash at the last step is an error"

if bin/vita vita-shot no-such-file.vpk "shot:$out/none.png" 2>/dev/null; then
    fail "vita-shot succeeded for a missing file"
fi
echo "ok: missing app is an error"

for step in burst:0:1:x key:A tap:960,0 rtap:0,544 wait:soon jump:1; do
    status=0
    bin/vita vita-shot "$app" "$step" 2>/dev/null || status=$?
    [[ $status == 2 ]] || fail "vita-shot accepted $step (exit $status)"
done
echo "ok: bad steps are errors"

echo "all passed"
