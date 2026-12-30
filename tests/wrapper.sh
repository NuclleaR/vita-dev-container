#!/bin/bash
# Checks bin/vita without a real container: fake podman/docker on PATH log how they are called.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The only tools bin/vita gets, so a real podman or docker on this machine is never found.
mkdir -p "$work/sys"
for tool in bash env id dirname basename cat; do ln -s "$(command -v "$tool")" "$work/sys/$tool"; done
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }

# make_engine <name>: a fake engine that logs "<name> <args>" and says the local image exists
# only when HAS_LOCAL=1.
make_engine() {
    cat >"$work/bin/$1" <<EOF
#!/bin/bash
echo "$1 \$*" >>"$work/log"
if [[ \$1 == image && \$2 == inspect ]]; then
    [[ \${HAS_LOCAL:-0} == 1 && \$3 == localhost/vita-dev ]]
    exit
fi
exit 0
EOF
    chmod +x "$work/bin/$1"
}

# run <engines> [env...] -- <args>: run bin/vita with only those engines on PATH, from a project folder.
run() {
    rm -rf "${work:?}/bin" "${work:?}/log"
    mkdir -p "$work/bin" "$work/project" "$work/firmware"
    for e in $1; do make_engine "$e"; done
    shift
    local env=()
    while [[ $1 != -- ]]; do env+=("$1"); shift; done
    shift
    (cd "$work/project" && env -i PATH="$work/bin:$work/sys" HOME="$work" "${env[@]}" "$repo/bin/vita" "$@") \
        >"$work/out" 2>&1 && status=0 || status=$?
    touch "$work/log"
    # The engine's last "run" call, which has_run checks.
    ran=$(grep -E '^(podman|docker) run ' "$work/log" | tail -1 || true)
}

# has_run <grep args...>: the last "run" call matches.
has_run() { grep -q "$@" <<<"$ran"; }
last_run() { echo "$ran"; }

run "podman" -- cmake --build build
[[ $status == 0 ]] || fail "podman only: exit $status: $(cat "$work/out")"
has_run '^podman run ' || fail "podman only: no podman run in: $(cat "$work/log")"
has_run -- "-v $work/project:/work" || fail "podman only: the project is not mounted at /work"
if has_run -- '--user'; then fail "podman only: rootless podman must not get --user"; fi
has_run 'cmake --build build$' || fail "podman only: the command is not passed on"
ok "podman is used when it is the only engine"

run "docker" -- make
[[ $status == 0 ]] || fail "docker only: exit $status: $(cat "$work/out")"
has_run '^docker run ' || fail "docker only: no docker run in: $(cat "$work/log")"
has_run -- "--user $(id -u):$(id -g)" || fail "docker only: files would belong to root, no --user"
ok "docker is used when it is the only engine, as the calling user"

run "podman docker" -- make
has_run '^podman run ' || fail "both: podman is not preferred"
ok "podman is preferred when both are installed"

run "podman docker" CONTAINER_ENGINE=docker -- make
has_run '^docker run ' || fail "CONTAINER_ENGINE=docker is ignored"
ok "CONTAINER_ENGINE picks the engine"

run "" -- make
[[ $status != 0 ]] || fail "no engine: exit 0"
grep -qi 'podman or docker' "$work/out" || fail "no engine: unclear message: $(cat "$work/out")"
ok "no engine is an error that says what to install"

run "podman" HAS_LOCAL=1 -- make
has_run ' localhost/vita-dev make$' || fail "local image: not used: $(last_run)"
grep -q '^podman pull' "$work/log" && fail "local image: pulled anyway"
ok "a locally built image is used as it is"

run "podman" HAS_LOCAL=0 -- make
grep -q '^podman pull ghcr.io/nucllear/vita-dev:latest' "$work/log" || fail "no local image: not pulled from GHCR: $(cat "$work/log")"
has_run ' ghcr.io/nucllear/vita-dev:latest make$' || fail "no local image: GHCR image not run"
ok "without a local image the published one is pulled"

run "podman" VITA_IMAGE=example/img:1 -- make
has_run ' example/img:1 make$' || fail "VITA_IMAGE is ignored: $(last_run)"
ok "VITA_IMAGE picks the image"

run "podman" UX0=build/ux0 -- vita-shot app.vpk shot:a.png
has_run -- '-e UX0=build/ux0' || fail "UX0 is not passed into the container: $(last_run)"
ok "UX0 is passed into the container"

run "podman" BOOT_WAIT=20 -- vita-shot app.vpk shot:a.png
has_run -- '-e BOOT_WAIT=20' || fail "BOOT_WAIT is not passed into the container: $(last_run)"
run "podman" -- vita-shot app.vpk shot:a.png
if has_run 'BOOT_WAIT'; then fail "BOOT_WAIT is passed although it is not set: $(last_run)"; fi
if has_run 'vita-fs'; then fail "a firmware folder is mounted although VITA_FS is not set: $(last_run)"; fi
ok "BOOT_WAIT is passed into the container"

# The firmware is shared by all projects, so unlike UX0 it may be anywhere on the machine.
run "podman" VITA_FS="$work/firmware" -- vita-shot app.vpk shot:a.png
has_run -- "-v $work/firmware:/vita-fs:ro" || fail "VITA_FS is not mounted read-only: $(last_run)"
has_run -- '-e VITA_FS=/vita-fs' || fail "VITA_FS inside is not the mounted folder: $(last_run)"
run "podman" VITA_FS=../firmware -- vita-shot app.vpk shot:a.png
has_run -- "-v $work/firmware:/vita-fs:ro" || fail "a relative VITA_FS is not resolved: $(last_run)"
ok "VITA_FS is mounted read-only from anywhere"

run "podman" VITA_FS="$work/no-such-folder" -- vita-shot app.vpk shot:a.png
[[ $status != 0 ]] || fail "missing VITA_FS: exit 0"
[[ -z $ran ]] || fail "missing VITA_FS: the container ran anyway"
grep -q 'VITA_FS' "$work/out" || fail "missing VITA_FS: unclear message: $(cat "$work/out")"
ok "a VITA_FS that does not exist is an error"

run "podman" -- --build-image
grep -q "^podman build -t localhost/vita-dev -f $repo/container/Containerfile $repo/container" "$work/log" ||
    fail "--build-image: wrong build: $(cat "$work/log")"
ok "--build-image builds localhost/vita-dev from container/"

echo "all passed"
