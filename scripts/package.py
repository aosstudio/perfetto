# SPDX-License-Identifier: Apache-2.0
"""Package and test both Profiler host tools at the paths Studio launches."""

import argparse
from gzip import GzipFile
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
from tempfile import TemporaryDirectory

from build_common.elf import check_elf
from build_common.fetch import fetch_verified
from build_common.linux_runtime import install
from build_common.native import HOSTS, check_native

TOOLS = ("traceconv", "trace_processor_daemon")


def tools(root: Path, host: str) -> list[Path]:
    suffix = ".exe" if host.endswith("-windows") else ""
    return [root / tool / (tool + suffix) for tool in TOOLS]


def notices(root: Path, external: Path, host: str) -> None:
    root.mkdir()
    shutil.copyfile("out/work/src/LICENSE", root / "Perfetto.txt")
    shutil.copyfile("out/inputs/llvm-LICENSE.txt", root / "LLVM.txt")
    shutil.copyfile("LICENSE", root / "Apache-2.0.txt")
    if host.endswith("-musl"):
        fts = json.loads(Path("locks/sources.json").read_text())["musl_fts"]
        name = "musl-fts-" + fts["version"]
        source = Path("out/inputs") / (name + ".tar.gz")
        fetch_verified(
            source,
            f"https://distfiles.alpinelinux.org/distfiles/v3.24/{source.name}",
            fts["sha256"],
        )
        with tarfile.open(source) as tar:
            license_file = tar.extractfile(name + "/COPYING")
            assert license_file is not None
            (root / "musl-fts.txt").write_bytes(license_file.read())
    (root / "NOTICE").write_text(
        "trace_processor_daemon and Perfetto\nCopyright The Android Open Source Project\nLicensed under the Apache License, Version 2.0.\nSQLite is in the public domain.\n",
        encoding="utf-8",
    )
    for module in (
        "abseil-cpp",
        "boringssl",
        "cel-spec",
        "envoy_api",
        "googleapis",
        "grpc",
        "protobuf",
        "protoc-gen-validate",
        "re2",
        "xds",
        "zlib",
        "zstd",
    ):
        shutil.copyfile(external / (module + "+") / "LICENSE", root / (module + ".txt"))
    shutil.copyfile(external / "grpc+/NOTICE.txt", root / "grpc-NOTICE.txt")
    for module, name in (
        ("protobuf", "utf8_range"),
        ("grpc", "address_sorting"),
        ("grpc", "xxhash"),
    ):
        shutil.copyfile(
            external / (module + "+") / "third_party" / name / "LICENSE",
            root / (name + ".txt"),
        )


def package(host: str, root: Path, archive: Path) -> None:
    files = tools(root, host)
    build = Path("out/work/src/bazel-bin")
    for src, dst in zip((build, build / "daemon"), files, strict=True):
        dst.parent.mkdir()
        shutil.copyfile(src / dst.name, dst)
        dst.chmod(0o755)
    notices(root / "license", Path("out/bazel/external"), host)
    if "-linux-" in host:
        install("perfetto", root, host, files)
    with (
        archive.open("wb") as raw,
        GzipFile(filename="", mode="wb", fileobj=raw, mtime=0) as gz,
        tarfile.open(fileobj=gz, mode="w|", format=tarfile.GNU_FORMAT) as tar,
    ):
        for path in sorted(root.rglob("*")):
            if path.is_file():
                info = tarfile.TarInfo(path.relative_to(root).as_posix())
                info.mode = 0o755 if path in files else 0o644
                info.size = path.stat().st_size
                with path.open("rb") as stream:
                    tar.addfile(info, stream)


def verify(host: str, root: Path, archive: Path) -> None:
    with tarfile.open(archive) as tar:
        tar.extractall(root, filter="data")
    files = tools(root, host)
    check_native(root, host, files)
    if "-linux-" in host:
        check_elf(root, host, files)
    elif host.endswith("-macos"):
        arch = "arm64" if host.startswith("aarch64") else "x86_64"
        subprocess.run(
            ["bash", "build-common/scripts/check-macho.sh", arch, "12.0", *files],
            check=True,
        )
    # Two ftrace print events enclose a single atrace slice.
    trace = root / "sample.trace"
    trace.write_bytes(
        bytes.fromhex(
            "0a280a2608001215080110011a0f120d427c317c616f7373747564696f120b086410011a051203457c31"
        )
    )
    output = root / "bundle.tar"
    symbolizer = shutil.which("llvm-symbolizer")
    if not symbolizer:
        raise FileNotFoundError("Add llvm-symbolizer to PATH for Profiler verification")
    subprocess.run([files[0], "bundle", trace, output], check=True, timeout=60)
    with tarfile.open(output) as tar:
        entry = tar.extractfile("trace.perfetto")
        if not entry or entry.read() != trace.read_bytes():
            raise ValueError("Trace missing or changed in bundle")
    daemon = subprocess.check_output(
        [
            files[1],
            "--server_timeout=1s",
            "--llvm_symbolizer_path",
            Path(symbolizer).as_posix(),
        ],
        text=True,
        timeout=30,
    )
    if "Server listening on 127.0.0.1:" not in daemon:
        raise ValueError(daemon)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("build", "verify"))
    parser.add_argument("host", choices=HOSTS)
    args = parser.parse_args()
    version = json.loads(Path("locks/sources.json").read_text())["perfetto"]["version"]
    archive = Path("out") / f"aosstudio-perfetto-{version}-{args.host}.tar.gz"
    with TemporaryDirectory(dir="out") as tmp:
        (package if args.action == "build" else verify)(
            args.host, Path(tmp).resolve(), archive
        )
    print(archive)
