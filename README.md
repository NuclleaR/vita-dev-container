# vita-dev-container

A container for PS Vita homebrew: build inside it, and run what you built in an emulator
that needs no monitor and no GPU. Works with podman and docker.

What the image has:

- [VitaSDK](https://vitasdk.org) with its whole library catalogue: vita2d, vitaGL, SDL2, SDL3, imgui,
  freetype and about 120 more (from the official VitaSDK image)
- `vita-mksfoex`, `vita-make-fself` and `vita-pack-vpk` for `.vpk`, and `vdpm` to look libraries up
- gcc, cmake, ninja, just, for host builds and tools next to the Vita build
- [Vita3K](https://vita3k.org) on a virtual display, driven by `vita-shot`
- `vita-sheet` and `magick-pixel` to look at and check screenshots

## Use it

```sh
git clone https://github.com/NuclleaR/vita-dev-container ~/dev/vita-dev-container
cd your-vita-project
~/dev/vita-dev-container/bin/vita cmake -G Ninja -B build
~/dev/vita-dev-container/bin/vita cmake --build build
~/dev/vita-dev-container/bin/vita vita-shot build/app.vpk shot:build/1.png key:CROSS wait:1 shot:build/2.png
```

`bin/vita <command>` runs the command in the container with the current folder mounted at `/work`.
Without a command it opens a shell. Only files under the current folder are visible inside.

The image is `ghcr.io/nucllear/vita-dev:latest`, pulled on first use. `mise run image` (or
`bin/vita --build-image`) builds `localhost/vita-dev` from `container/`, and once it exists that one is
used instead.

| Variable | Meaning |
| --- | --- |
| `CONTAINER_ENGINE` | `podman` or `docker`. By default podman if installed, else docker. |
| `VITA_IMAGE` | The image to run. |
| `UX0` | A folder under the current one to use as the memory card, `ux0:`. |
| `VITA_FS` | A folder anywhere with Sony's files for the emulator, see below. |
| `BOOT_WAIT` | Seconds `vita-shot` waits after the app starts (default 3). |

With docker the container runs as your user, so build output is not owned by root.

Plain docker or podman work as well:

```sh
docker run --rm -v "$PWD:/work" --user "$(id -u):$(id -g)" -e HOME=/tmp ghcr.io/nucllear/vita-dev cmake --build build
```

## The emulator

```sh
bin/vita vita-shot app.vpk shot:start.png key:CROSS tap:480,272 wait:1 burst:20:0.3:shots
bin/vita vita-sheet shots sheet.png
```

Every screenshot is 960×544, the Vita's screen. Buttons, both sticks, the screen and the rear touch
panel work. If the app crashes, `vita-shot` fails and prints the end of the emulator's log, with what
the app printed in it. Run `bin/vita vita-shot` without arguments for all steps.
[AGENT.md](AGENT.md) describes how to test an app this way.

### Sony's files

The image has none of Sony's files, and most homebrew does not need them. Two things do:

- the system fonts (`vita2d_load_default_pgf`, `vita2d_load_default_pvf`) need the firmware and its font package;
- vitaGL needs `libshacccg.suprx`, Sony's shader compiler, in `ur0:data/`.

If you have them, put them in a folder laid out like the Vita's storage and point `VITA_FS` at it:

```
vita-fs/ur0/data/libshacccg.suprx
vita-fs/vs0/...   vita-fs/sa0/...   vita-fs/os0/...   vita-fs/pd0/...
```

The storage folder of a Vita3K with the firmware installed (on Linux `~/.local/share/Vita3K/Vita3K`)
is laid out like that. The container only reads the folder, and never looks at the games in its `ux0`.

## Develop this repo

```sh
mise run check   # shellcheck and actionlint
mise run test    # wrapper tests, then build the example, run it in Vita3K and check pixels
```

CI does the same with docker and, on `main`, publishes the tested image to GHCR.

## License

MIT for this repo's files. The image bundles VitaSDK, its libraries and Vita3K under their own licenses.
