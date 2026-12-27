# SPDX-License-Identifier: Apache-2.0
"""Prepare the Bazel workspace using the same service sources and protos as Studio."""

from base64 import b64decode
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

from build_common.fetch import fetch_verified


def sources(archive: Path) -> dict[str, bytes]:
    # Gitiles varies tar timestamps. Only extract the files covered by our hash.
    files = {}
    with tarfile.open(archive, "r|gz") as tar:
        for member in tar:
            name = member.name
            if not name.endswith((".cc", ".h", ".proto")) or name.endswith("_test.cc"):
                continue
            if not member.isfile() or name in files:
                raise ValueError(f"Invalid daemon source {name}")
            entry = tar.extractfile(member)
            assert entry is not None
            files[name] = entry.read()
    return files


def source_digest(archive: Path) -> str:
    digest = sha256()
    for name, data in sorted(sources(archive).items()):
        digest.update(name.encode() + b"\0" + sha256(data).digest())
    return digest.hexdigest()


def main() -> None:
    lock = json.loads(Path("locks/sources.json").read_text())
    version = lock["perfetto"]["version"]
    revision = lock["daemon"]["revision"]
    cache = Path("out/inputs")
    upstream = cache / f"v{version}.tar.gz"
    daemon = cache / f"daemon-{revision}.tar.gz"
    fetch_verified(
        upstream,
        f"https://github.com/google/perfetto/archive/refs/tags/v{version}.tar.gz",
        lock["perfetto"]["sha256"],
    )
    fetch_verified(
        daemon,
        f"https://android.googlesource.com/platform/tools/base/+archive/{revision}/profiler/native/trace_processor_daemon.tar.gz",
        lock["daemon"]["sources_sha256"],
        checksum=source_digest,
    )
    notice = lock["llvm_license"]
    fetch_verified(cache / "llvm-LICENSE.txt", notice["url"], notice["sha256"])
    root = Path("out/work")
    if root.exists():
        shutil.rmtree(root)
    with tarfile.open(upstream) as tar:
        tar.extractall(root, filter="data")
    src = root / f"perfetto-{version}"
    for name, data in sources(daemon).items():
        target = src / "daemon" / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    shutil.copyfile("bazel/MODULE.bazel", src / "MODULE.bazel")
    shutil.copyfile("bazel/BUILD.bazel", src / "daemon/BUILD.bazel")
    if sys.platform == "win32":
        # Windows has no Bazel sandbox to hide gRPC's stale generated headers.
        shutil.copyfile("bazel/grpc-upb.patch", src / "grpc-upb.patch")
        with (src / "MODULE.bazel").open("a", encoding="utf-8") as module:
            module.write(
                '\nsingle_version_override(module_name = "grpc", '
                'patches = ["//:grpc-upb.patch"], patch_strip = 1)\n'
            )
    if sys.platform == "darwin":
        # Use Studio's own posix_spawnp fix for multithreaded symbolization.
        # https://issuetracker.google.com/issues/528480763
        # https://github.com/google/perfetto/pull/6430
        patch = cache / "perfetto-mac-fork-fix.patch"
        fetch_verified(
            patch,
            f"https://android.googlesource.com/platform/tools/base/+/{revision}/bazel/bzlmod/perfetto-mac-fork-fix.patch?format=TEXT",
            lock["daemon"]["macos_patch_sha256"],
            transform=b64decode,
        )
        subprocess.run(["patch", "-p1"], cwd=src, input=patch.read_bytes(), check=True)
    src.rename(root / "src")


if __name__ == "__main__":
    main()
