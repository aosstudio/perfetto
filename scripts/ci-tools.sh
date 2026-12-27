#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Run from the repository root on a hosted runner.
set -euo pipefail

host=${1:?Supply a host triplet}
arch=${host%%-*}
mkdir -p out
case "$host" in
    *-linux-*)
        platform=linux-x86_64
        digest=d302d22ed77ee5658b87857249baa579db84300ecebe0a1e9a357b5b20f80eb8
        sudo apt-get update
        sudo apt-get install -y --no-install-recommends clang-21 lld-21 patchelf
        echo /usr/lib/llvm-21/bin >> "$GITHUB_PATH"
        # Keep target headers and startup objects separate from the build machine.
        sysroot=/usr/include/target
        if [[ $host == *-gnu ]]; then
            deb=amd64
            if [[ $arch == aarch64 ]]; then deb=arm64; fi
            docker run --rm -v "$sysroot:/target" -e ARCH="$deb" \
                debian@sha256:ab3b3c8c5159eebfca4376430132d53c4d425f869c765ecbe47177a030da575d sh -ec '
                dpkg --add-architecture "$ARCH"
                apt-get update
                cd /tmp
                apt-get download libc6:"$ARCH" libc6-dev:"$ARCH" linux-libc-dev \
                    libgcc-s1:"$ARCH" libgcc-14-dev:"$ARCH" libstdc++6:"$ARCH" libstdc++-14-dev:"$ARCH"
                for file in *.deb; do dpkg-deb -x "$file" /target; done
                ln -s usr/lib /target/lib
                if [ "$ARCH" = amd64 ]; then ln -s usr/lib64 /target/lib64; fi
            '
        else
            docker run --rm -v "$PWD/out/apks:/packages" -e ARCH="$arch" \
                alpine@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf sh -ec '
                apk fetch --arch "$ARCH" --keys-dir "/usr/share/apk/keys/$ARCH" --no-cache \
                    --output /packages gcc libgcc libgcc-static libstdc++ libstdc++-dev \
                    musl musl-dev linux-headers musl-fts-dev
            '
            sudo mkdir -p "$sysroot"
            for file in out/apks/*.apk; do
                sudo tar --warning=no-unknown-keyword --exclude=".*" -xf "$file" -C "$sysroot"
            done
        fi
        echo "SYSROOT=$sysroot" >> "$GITHUB_ENV"
        ;;
    aarch64-macos)
        platform=darwin-arm64
        digest=f29ca3f3bf577eb1619aeeed401b64a10901c8da8031aaa4add54a4ad0e99e3a
        echo 'DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer' >> "$GITHUB_ENV"
        ;;
    x86_64-macos)
        platform=darwin-x86_64
        digest=ab0c51f2d51cb86c82b12be4901c7f4aa088afc39a7d71f610ed0f1d54f76de4
        echo 'DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer' >> "$GITHUB_ENV"
        ;;
    aarch64-windows)
        platform=windows-arm64.exe
        digest=6e3735e844e37e06cdf3a22778aeb451d47a2165e27e52a7af0c98f45030bd37
        llvm_digest=fa5a25df6a1405fdfb9942f4d5cc73bfc3b8b31cfd43ee2fbd43bd2e3168be01
        ;;
    x86_64-windows)
        platform=windows-x86_64.exe
        digest=64aff24f986df98291f4da2795fd4b3e831c0af3f74bd7aa8eb56c49cb28b1e3
        llvm_digest=16af05919cf36958dfb4ddaa4fc4d9d4ff577f5daeb76bc112ea49cd8ced82b2
        ;;
    *) exit 2 ;;
esac

fetch() {
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$1" -o "$2"
    if [[ $host == *-macos ]]; then
        echo "$3  $2" | shasum -a 256 -c -
    else
        echo "$3  $2" | sha256sum -c -
    fi
}

bazel=bazel-9.3.0-$platform
fetch "https://releases.bazel.build/9.3.0/release/$bazel" "out/$bazel" "$digest"
chmod +x "out/$bazel"
echo "BAZEL=$PWD/out/$bazel" >> "$GITHUB_ENV"
if [[ $host == *-windows ]]; then
    name=clang+llvm-23.1.6-$arch-pc-windows-msvc.tar.xz
    fetch "https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.6/$name" out/llvm.tar.xz "$llvm_digest"
    mkdir -p out/llvm
    "$SYSTEMROOT/System32/tar.exe" xf out/llvm.tar.xz -C out/llvm --strip-components 1 \
        '*/bin/clang-cl.exe' '*/bin/lld-link.exe' '*/bin/llvm-lib.exe' '*/lib/clang/*' \
        '*/bin/clang.exe' '*/bin/llvm-ar.exe' '*/bin/lld.exe' '*/bin/llvm-symbolizer.exe' '*/bin/LLVM-C.dll'
    echo "BAZEL_LLVM=$(cygpath -w "$PWD/out/llvm")" >> "$GITHUB_ENV"
    echo "BAZEL_SH=$(cygpath -w /bin/bash.exe)" >> "$GITHUB_ENV"
    cygpath -w "$PWD/out/llvm/bin" >> "$GITHUB_PATH"
elif [[ $host == *-macos ]]; then
    # Expose only the verifier. Keep Xcode's clang first on PATH.
    for tool in "$(brew --prefix)"/opt/llvm*/bin/llvm-symbolizer; do
        if [[ -x $tool ]]; then
            ln -s "$tool" out/llvm-symbolizer
            break
        fi
    done
    out/llvm-symbolizer --version
    echo "$PWD/out" >> "$GITHUB_PATH"
fi
