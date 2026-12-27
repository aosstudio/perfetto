# Profiler host tools

Use a recursive checkout, Python 3.11 or later, GNU Make, Bash, curl, Bazel 9.3.0 and a C++20 toolchain. Put the target host’s `llvm-symbolizer` on PATH for verification.

- On macOS, the preparation script uses the system patch tool to apply the [Studio fix for multithreaded symbolization](https://github.com/google/perfetto/pull/6430) supplied by the same tools/base revision.
- On Windows, enable long paths and allow symlink creation for Bazel's Python tools. Use Git Bash, Visual Studio C++ Build Tools with the Windows SDK and a native LLVM toolchain with clang-cl, lld-link and llvm-lib. For LLVM outside the default installation directory, set `BAZEL_LLVM` to the directory containing `bin`. Visual Studio 18 with MSVC 14.52 requires Clang 22 or later.
- Linux packaging uses Debian 13 development headers, Clang, GNU binutils, patchelf and the extraction tools listed in the build-common Linux runtime documentation.

Run `make check`, `make build HOST=x86_64-linux-gnu` and `make verify HOST=x86_64-linux-gnu`. Set `HOST` to the target host. The architecture is `x86_64` or `aarch64` and the suffix is `linux-gnu`, `linux-musl`, `macos` or `windows`. Use a separate working directory per target. Verify on the target host.

For Linux cross builds, set `SYSROOT` to the absolute path of a target root containing the libc development files and a single GCC installation with C++ headers. Use Clang and LLD on the build machine. Make the root visible under a built-in compiler include directory such as `/usr/include/target` in an isolated build container so that Bazel accepts the system headers. For musl this input is required. Use Alpine 3.24 with `musl-fts-dev` 1.2.7-r7 in the target root. The tools link FTS statically and include its BSD license. Bazel builds the protocol generators for the build machine.

The Perfetto release supplies the generated C++ build graph. The Android Studio tools/base revision supplies the service implementation and both protocol definitions. Gitiles timestamps vary between requests. The daemon lock covers sorted relative UTF-8 filenames, each followed by a NUL and the raw SHA-256 of its contents. Only those inputs enter the build. Keep this revision aligned with the Profiler client when changing Studio versions.

The archive under `out/` is relative to `plugins/android/resources/`. Exclude the previous `traceconv` and `trace_processor_daemon` directories from the shared IDE before extracting the host package. Preserve the neighboring `perfetto/<android-abi>` device files. Verify the extracted tools on the matching host. The smoke test bundles a small ftrace recording, compares its bytes and starts the loopback gRPC server with a short idle timeout.

## GitHub Actions

CI checks the scripts on pull requests and main. In Build, select one or more host triplets or choose all. Clear the default x86-64 glibc selection to build only other hosts. Dispatch macOS separately when runners are scarce. The Linux build jobs use Clang 21 and LLD on x86-64 with Debian 13 or Alpine 3.24 target sysroots. A separate verification job runs each Linux artifact on the matching architecture and libc. Windows and macOS run verification on the build host.

Build uploads the archives before verification. Successful main builds publish the selected packages to Nightly and preserve other hosts. Release promotes the complete set of eight archives for the locked Perfetto version from Nightly. Supply a positive AOSStudio build revision for the version tag.
