# AOSStudio Perfetto

Perfetto host tools for the AOSStudio Profiler. The IDE uses `traceconv` to bundle traces and `trace_processor_daemon` to load and query them. Both tools run on the development computer and are installed with AOSStudio.

The host targets are x86-64 and ARM64 on Linux (glibc 2.38 or later, or musl), macOS 12 or later and Windows 10 or later.

The build scripts are licensed under Apache 2.0. The tools include code from [Perfetto](https://github.com/google/perfetto) and the [Android Open Source Project](https://android.googlesource.com/platform/tools/base/). Their licenses and third-party notices accompany the binaries.
