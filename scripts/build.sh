#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

host=${1:?Supply a host triplet}
case "$host" in
    x86_64-linux-gnu|aarch64-linux-gnu|x86_64-linux-musl|aarch64-linux-musl) config=linux ;;
    x86_64-macos|aarch64-macos) config=macos ;;
    x86_64-windows|aarch64-windows)
        config=windows
        # Keep Git Bash from converting absolute Bazel labels to Windows paths.
        export MSYS2_ARG_CONV_EXCL='//'
        ;;
    *) echo "Unsupported host $host" >&2; exit 2 ;;
esac

root=$PWD
args=(--config="$config")
if [[ $host == aarch64-windows ]]; then
    # Use upb's SEH workaround for clang-cl in both protoc and the host tools.
    # https://github.com/llvm/llvm-project/issues/47432
    # https://github.com/protocolbuffers/protobuf/commit/849e1cbf91afbb70615f0978b336cf8a8f33733e
    args+=(--host_per_file_copt=upb/wire/encode.c@/D__SEH__ --per_file_copt=upb/wire/encode.c@/D__SEH__)
fi
if [[ $config == linux ]]; then
    export CC=clang CXX=clang++
    gcc_target=$host
    if [[ $host == *-musl ]]; then
        : "${SYSROOT:?Supply the Alpine target sysroot with musl-fts-dev}"
        gcc_target=${host%%-*}-alpine-linux-musl
        args+=("--linkopt=-Wl,-Bstatic,-lfts,-Bdynamic")
    fi
    if [[ -n ${SYSROOT:-} ]]; then
        gcc=("$SYSROOT/usr/lib/gcc/$gcc_target"/*)
        if [[ ${#gcc[@]} != 1 || ! -f ${gcc[0]}/libgcc.a ]]; then
            echo "Expected one GCC installation in $SYSROOT" >&2
            exit 2
        fi
        # Bazel builds protoc and the gRPC plugin for the build machine.
        # Only target actions should see these headers and libraries.
        args+=(--features=-layering_check --features=-module_maps)
        if [[ $host == aarch64-* && $(uname -m) == x86_64 ]]; then
            args+=(--platforms=//daemon:linux_arm64 --extra_toolchains=//daemon:cross_arm64)
        fi
        for opt in "--target=$host" "--sysroot=$SYSROOT" "--gcc-install-dir=${gcc[0]}"; do
            args+=("--copt=$opt" "--linkopt=$opt")
        done
        args+=("--linkopt=-fuse-ld=$(command -v ld.lld)" "--linkopt=-Wl,--build-id=sha1")
    fi
fi
mkdir -p out/tmp
export TMPDIR=$root/out/tmp USE_BAZEL_VERSION=9.3.0
cd out/work/src
"${BAZEL:-bazel}" --batch --output_user_root="$root/out/cache" --output_base="$root/out/bazel" \
    --nosystem_rc --nohome_rc --noworkspace_rc --bazelrc="$root/bazel/bazelrc" \
    build "${args[@]}" --jobs="${BUILD_JOBS:-4}" \
    //:traceconv //daemon:trace_processor_daemon
