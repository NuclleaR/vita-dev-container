# AGENT.md

Instructions for coding agents, both in this repo and in PS Vita projects that use it.
`CLAUDE.md` is a link to this file.

## What this repo is

A container image for PS Vita homebrew, for podman and docker. It holds the whole toolchain and an
emulator, so building and checking a Vita app needs nothing installed on the machine apart from the
container engine, and needs no monitor and no GPU.

- `container/Containerfile`: the image. The base is the official VitaSDK image, pinned by a dated tag.
  Vita3K is downloaded with a pinned build number and SHA-256 sum, as an AppImage: that one brings its
  own glibc, and the plain build needs a newer one than the base has.
- `container/vita-shot`: runs an app in Vita3K on a virtual display (Xvfb) with a CPU-only Vulkan driver
  (lavapipe), presses keys, moves the sticks, touches both panels and takes screenshots.
- `container/vita-sheet`: puts a folder of screenshots on one labelled contact sheet.
- `container/magick-pixel`: prints the colour of one pixel of a PNG, for tests.
- `bin/vita`: runs a command in the container with the current folder mounted at `/work`.
- `examples/hello-vita2d`: a small app, and what the smoke test runs.
- `tests/wrapper.sh`: checks `bin/vita` against fake engines; `tests/smoke.sh`: builds the example,
  runs it in Vita3K and checks pixels, every input, the burst, the sheet and the memory card, and that
  a crash (`tests/crash`) is reported.

## Build

Run everything through `bin/vita` from the project's folder. The container sees only that folder, so
every input and output must be under it. `/tmp` on the host is not visible inside.

```sh
~/dev/vita-dev-container/bin/vita cmake -G Ninja -B build
~/dev/vita-dev-container/bin/vita cmake --build build
```

`$VITASDK` is set, and the toolchain is on `PATH`. The CMake toolchain file is
`$VITASDK/share/vita.toolchain.cmake`, and `$VITASDK/share/vita.cmake` has `vita_create_self` and
`vita_create_vpk`. `bin/vita vdpm list` shows the installed libraries, `bin/vita vdpm files NAME` what
one of them has. For an undefined `sce…` symbol, find the stub library that has it:

```sh
bin/vita bash -c 'cd $VITASDK/arm-vita-eabi/lib; for l in lib*_stub.a; do arm-vita-eabi-nm $l 2>/dev/null | grep -q " T sceTouchPeek$" && echo $l; done'
```

## Run the emulator

```sh
bin/vita vita-shot <app.vpk> <step>...
```

| Step | Does |
| --- | --- |
| `shot:FILE.png` | saves the screen, 960×544 |
| `key:NAME` | presses CROSS CIRCLE SQUARE TRIANGLE L R START SELECT, UP DOWN LEFT RIGHT (d-pad), LUP LDOWN LLEFT LRIGHT (left stick), RUP RDOWN RLEFT RRIGHT (right stick) |
| `tap:X,Y` | touches the screen, X 0–959, Y 0–543 |
| `rtap:X,Y` | touches the rear panel behind that point of the screen |
| `wait:SECONDS` | lets the app run |
| `burst:N:SECONDS:DIR` | N screenshots SECONDS apart, as `DIR/1.png` … `DIR/N.png` (padded, so they sort) |

- Each run installs the `.vpk` into a fresh, throwaway emulated Vita, and stops only the emulator it
  started. Your own Vita3K and desktop are never touched.
- `BOOT_WAIT` (default 3) is the number of seconds between the app starting and the first step.
- `UX0=build/emu/ux0 bin/vita vita-shot …` uses that folder as the memory card (`ux0:`). Put test files
  there before the run (`ux0:data/x` is `build/emu/ux0/data/x`), and read what the app wrote after it.
  The app itself is installed there too, in `app/TITLEID`. Without `UX0` the card is empty and is thrown away.
- `VITA_FS=~/vita-fs bin/vita vita-shot …` adds Sony's files to the emulated Vita, see below.
- `bin/vita vita-sheet DIR sheet.png [columns]` makes one picture of a burst. Look at it rather than at
  one shot.
- `bin/vita magick-pixel FILE.png X Y` prints `RRGGBB`, for checks in scripts.
- The touch panels report twice the screen's resolution: `tap:480,272` arrives as 960,544.

### When the app crashes or exits

`vita-shot` fails if the app crashes, exits before the last step, or exits with a code other than 0, and
prints the end of the emulator's log. An app that exits normally during the last step is fine.

What the app prints with `sceClibPrintf` is in that log, so printing before a suspicious place helps.
A crash looks like `Invalid write at 0x0 … (pc 0x810011ea)`. The log's addresses are `0x1000` higher than
those in the ELF file (compare `Loaded module segment 0 @ [0x81001000 …` with the `0x81000000` the file is
linked at), so subtract that. The ELF is the CMake target, not `eboot.bin`; build with `-g` to get lines:

```sh
bin/vita arm-vita-eabi-addr2line -f -e build/app 0x810001ea
```

## Test a change on screen

Every change that is visible on the screen is checked in the emulator before it is called done. A build
that compiles is not a check.

1. **Scripted input is the reliable way.** `key:` and `tap:` go through a virtual keyboard and mouse, and
   their timing depends on how fast the emulator runs. For a scenario of more than a press or two, compile
   the input into a test build. Count it in frames, not seconds.
2. **Never put scripted input into the project's own sources.** Copy the tracked files to a folder under
   the project that git ignores, for example `build/emu/src`, and change the copy:

   ```sh
   mkdir -p build/emu/src
   git ls-files -z | rsync -a --from0 --files-from=- ./ build/emu/src/
   ```

   New files must be known to git first (`git add -N <file>`).
3. In the copy, replace what the app reads from `sceCtrlPeekBufferPositive()` (and `sceTouchPeek()`) with a
   list of steps. For example, where input is read:

   ```cpp
   struct Step { unsigned buttons; int tap_x = -1; int tap_y = -1; int wait = 45; };   // wait: frames
   static constexpr Step kSteps[] = { {SCE_CTRL_CROSS}, {SCE_CTRL_DOWN}, {0, 480, 272}, {SCE_CTRL_START} };
   static int frame = 0, next_frame = 120;
   static std::size_t step = 0;
   pad.buttons = 0;
   touch.reportNum = 0;
   if (++frame >= next_frame && step < std::size(kSteps)) {
       const Step& now = kSteps[step++];
       next_frame = frame + now.wait;
       pad.buttons = now.buttons;
       if (now.tap_y >= 0) {
           touch.reportNum = 1;
           touch.report[0].x = now.tap_x * 2;
           touch.report[0].y = now.tap_y * 2;
       }
   }
   ```

4. Build the copy from the project root, so the container sees both the copy and the output, then
   record it:

   ```sh
   bin/vita cmake -G Ninja -S build/emu/src -B build/emu/build
   bin/vita cmake --build build/emu/build
   UX0=build/emu/ux0 bin/vita vita-shot build/emu/build/app.vpk burst:40:0.3:build/emu/shots
   bin/vita vita-sheet build/emu/shots build/emu/sheet.png
   ```

5. Look at the sheet and at the files in `build/emu/ux0/data`. **Check that the scenario reached its end**,
   for example its last screen or a file it writes, before you call it passed. A scenario that stopped half
   way looks fine in the first shots.

## What the emulator cannot show

- **The system fonts.** They belong to Sony's firmware, which the image does not have, so
  `vita2d_load_default_pgf()` and `vita2d_load_default_pvf()` return NULL. Ship a font with the app, as
  `examples/hello-vita2d` does. The emulator draws system dialogs (`sceMsgDialog…`) itself, with DejaVu Sans.
- **vitaGL.** It compiles shaders with Sony's `libshacccg.suprx`, and without that file `vglInit()`
  returns 0. vita2d and SDL2 bring compiled shaders and work.
- **Timing and speed.** The CPU draws everything here, so the emulator is not a measure of performance.

The first two work if the user has the files: `VITA_FS` points at a folder with `ur0/data/libshacccg.suprx`
and the firmware's `vs0`, `sa0`, `os0`, `pd0`. Ask for that folder. Do not download Sony's files, and never
commit them or add them to the image.

Vita3K does not emulate everything. What matters is also checked on a real console.

## Working on this repo

- Tools come from `mise.toml`. `mise run check` lints (shellcheck, actionlint), `mise run test` runs
  `tests/wrapper.sh` and then `tests/smoke.sh`. `mise run image` rebuilds `localhost/vita-dev`, which
  `bin/vita` then prefers over the published image.
- Every change in behaviour comes with a test that fails without it. Behaviour of `bin/vita` is tested
  with fake engines in `tests/wrapper.sh`. Behaviour of the scripts inside the image is tested in
  `tests/smoke.sh`, in the real emulator.
- Both engines matter: test locally with podman, and CI tests with docker. Rootless podman maps root in
  the container to the caller; docker gets `--user` from `bin/vita`, so nothing in the image may assume
  it runs as root.
- To update Vita3K, take a build number from the Vita3K-builds releases and change its SHA-256 as well.
  `vita-shot` reads the emulator's log (`Game started:`, `The app exited with code`, the crash lines), so
  run the smoke test after it.
- To update VitaSDK, change the dated tag. Do not use `latest`, or the build changes by itself.
- CI (`.github/workflows/ci.yml`) builds the image, runs the tests with docker, and on `main` pushes the
  tested image to `ghcr.io/nucllear/vita-dev` as `latest` and `sha-<commit>`.
