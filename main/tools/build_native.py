"""Cross-platform & multi-architecture builder for TURN's C++17 GDExtension (TurnNative).

Builds native acceleration libraries for:
  - Windows x86_64   : main/native/bin/turn_native.windows.x86_64.dll
  - Windows ARM64    : main/native/bin/turn_native.windows.arm64.dll
  - macOS Universal  : main/native/bin/libturn_native.macos.dylib (arm64 + x86_64)
  - Linux x86_64     : main/native/bin/libturn_native.linux.x86_64.so
  - Linux ARM64      : main/native/bin/libturn_native.linux.arm64.so

Supports two modes automatically:
  1. Full cross-compilation (when clang++ + lld + llvm-dlltool + llvm-lipo are installed).
  2. Native host compilation (MSVC cl.exe on Windows, Xcode clang++ on macOS, g++/clang++ on Linux)
     when turn_native.cpp is modified locally without cross-linkers installed.
"""

from __future__ import annotations

import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

MAIN = Path(__file__).resolve().parents[1]
NATIVE_DIR = MAIN / "native"
SRC_CPP = NATIVE_DIR / "turn_native.cpp"
SRC_HDR = NATIVE_DIR / "gdextension_interface.h"
BIN_DIR = NATIVE_DIR / "bin"

ALL_TARGETS = (
    BIN_DIR / "turn_native.windows.x86_64.dll",
    BIN_DIR / "turn_native.windows.arm64.dll",
    BIN_DIR / "libturn_native.macos.dylib",
    BIN_DIR / "libturn_native.linux.x86_64.so",
    BIN_DIR / "libturn_native.linux.arm64.so",
)

UCRT_DEF = """LIBRARY ucrtbase.dll
EXPORTS
    acosf
    asinf
    atan2f
    atanf
    ceilf
    cosf
    expf
    fabsf
    floorf
    fmodf
    ldexpf
    logf
    malloc
    free
    realloc
    memcmp
    memcpy
    memmove
    memset
    powf
    sinf
    sqrtf
    tanf
"""

MACOS_TBD = """--- !tapi-tbd
tbd-version:     4
targets:         [ x86_64-macos, arm64-macos ]
install-name:    '/usr/lib/libSystem.B.dylib'
exports:
  - targets:     [ x86_64-macos, arm64-macos ]
    symbols:     [ ___sincosf_stret, ___sincos_stret, ___exp10f, _acosf, _asinf,
                   _atan2f, _atanf, _ceilf, _cosf, _expf, _fabsf, _floorf, _fmodf,
                   _free, _ldexpf, _logf, _malloc, _memcmp, _memcpy, _memmove,
                   _memset, _powf, _realloc, _sinf, _sqrtf, _tanf, _bzero, ___bzero, _memset_pattern4, _memset_pattern8, _memset_pattern16,
                   ___stack_chk_fail, ___stack_chk_guard, dyld_stub_binder ]
...
"""

LINUX_STUB_C = """
void cosf(void) {}
void expf(void) {}
void fmodf(void) {}
void powf(void) {}
void sinf(void) {}
void sqrtf(void) {}
void acosf(void) {}
void asinf(void) {}
void atan2f(void) {}
void ceilf(void) {}
void floorf(void) {}
void fabsf(void) {}
void memcpy(void) {}
void memmove(void) {}
void memset(void) {}
void memcmp(void) {}
"""



def _write_cross_headers(inc_dir: Path) -> None:
    inc_dir.mkdir(parents=True, exist_ok=True)
    (inc_dir / "stddef.h").write_text(
        "#pragma once\ntypedef __SIZE_TYPE__ size_t;\ntypedef __PTRDIFF_TYPE__ ptrdiff_t;\n#ifndef NULL\n#define NULL nullptr\n#endif\n",
        encoding="utf-8",
    )
    (inc_dir / "stdint.h").write_text(
        """#pragma once
typedef __INT8_TYPE__ int8_t;
typedef __UINT8_TYPE__ uint8_t;
typedef __INT16_TYPE__ int16_t;
typedef __UINT16_TYPE__ uint16_t;
typedef __INT32_TYPE__ int32_t;
typedef __UINT32_TYPE__ uint32_t;
typedef __INT64_TYPE__ int64_t;
typedef __UINT64_TYPE__ uint64_t;
typedef __INTPTR_TYPE__ intptr_t;
typedef __UINTPTR_TYPE__ uintptr_t;
""",
        encoding="utf-8",
    )
    (inc_dir / "cstddef").write_text(
        "#pragma once\n#include <stddef.h>\nnamespace std { using ::size_t; using ::ptrdiff_t; using nullptr_t = decltype(nullptr); }\n",
        encoding="utf-8",
    )
    (inc_dir / "cstdint").write_text(
        "#pragma once\n#include <stdint.h>\nnamespace std { using ::int8_t; using ::uint8_t; using ::int16_t; using ::uint16_t; using ::int32_t; using ::uint32_t; using ::int64_t; using ::uint64_t; using ::intptr_t; using ::uintptr_t; }\n",
        encoding="utf-8",
    )
    (inc_dir / "math.h").write_text(
        """#pragma once
extern "C" {
float sinf(float);
float cosf(float);
float tanf(float);
float asinf(float);
float acosf(float);
float atanf(float);
float atan2f(float, float);
float expf(float);
float logf(float);
float powf(float, float);
float sqrtf(float);
float fabsf(float);
float floorf(float);
float ceilf(float);
float fmodf(float, float);
}
""",
        encoding="utf-8",
    )
    (inc_dir / "string.h").write_text(
        """#pragma once
#include <stddef.h>
extern "C" {
void *memcpy(void *, const void *, size_t);
void *memmove(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);
size_t strlen(const char *);
}
""",
        encoding="utf-8",
    )

def _find_llvm_tool(names: list[str]) -> str | None:
    for name in names:
        hit = shutil.which(name)
        if hit:
            return hit
    for ver in ("18", "17", "16", "15", "14"):
        base = Path(f"/usr/lib/llvm-{ver}/bin")
        for name in names:
            cand = base / name
            if cand.is_file():
                return str(cand)
    return None


def _needs_rebuild(targets: tuple[Path, ...], force: bool = False) -> bool:
    if force:
        return True
    src_mtime = max(SRC_CPP.stat().st_mtime, SRC_HDR.stat().st_mtime)
    for t in targets:
        if not t.is_file() or t.stat().st_size == 0:
            return True
        if t.stat().st_mtime < src_mtime:
            return True
    return False


def _run(cmd: list[str]) -> None:
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if proc.returncode != 0:
        raise RuntimeError(f"Command failed ({' '.join(cmd)}):\n{proc.stdout}")


def build_all_cross(force: bool = False) -> bool:
    """Cross-compile Windows (x64+ARM64), macOS (Universal), and Linux (x64+ARM64) via Clang/LLD."""
    clangxx = _find_llvm_tool(["clang++"])
    lld_link = _find_llvm_tool(["lld-link"])
    ld64_lld = _find_llvm_tool(["ld64.lld"])
    ld_lld = _find_llvm_tool(["ld.lld"])
    dlltool = _find_llvm_tool(["llvm-dlltool"])
    lipo = _find_llvm_tool(["llvm-lipo", "llvm-lipo-14", "lipo"])
    if not all([clangxx, lld_link, ld64_lld, ld_lld, dlltool, lipo]):
        return False
    if not _needs_rebuild(ALL_TARGETS, force=force):
        return True

    BIN_DIR.mkdir(parents=True, exist_ok=True)
    common_flags = [
        "-std=c++17",
        "-O3",
        "-fno-exceptions",
        "-fno-rtti",
        "-fno-stack-protector",
        "-fno-math-errno",
        f"-I{NATIVE_DIR}",
    ]

    with tempfile.TemporaryDirectory(prefix="turn-native-build-") as tmp_s:
        tmp = Path(tmp_s)
        cross_inc = tmp / "sysinc"
        _write_cross_headers(cross_inc)
        cross_flags = ["-nostdinc", "-isystem", str(cross_inc), *common_flags]

        # 1. Windows x86_64 & ARM64 (.dll)
        def_path = tmp / "ucrtbase.def"
        def_path.write_text(UCRT_DEF, encoding="utf-8")
        win_entry_cpp = tmp / "win_dllmain.cpp"
        win_entry_cpp.write_text(
            'extern "C" { int _fltused = 0; int __stdcall _DllMainCRTStartup(void*, unsigned, void*) { return 1; } }\n',
            encoding="utf-8",
        )

        for arch, triple, m_dlltool, m_link, extra_c, out_name in [
            (
                "x64",
                "x86_64-pc-windows-msvc",
                "i386:x86-64",
                "X64",
                ["-msse4.2", "-mno-stack-arg-probe"],
                "turn_native.windows.x86_64.dll",
            ),
            (
                "arm64",
                "aarch64-pc-windows-msvc",
                "arm64",
                "ARM64",
                ["-mno-stack-arg-probe"],
                "turn_native.windows.arm64.dll",
            ),
        ]:
            imp_lib = tmp / f"ucrtbase_{arch}.lib"
            _run([str(dlltool), "-m", m_dlltool, "-d", str(def_path), "-l", str(imp_lib)])
            obj_main = tmp / f"turn_native_win_{arch}.obj"
            obj_entry = tmp / f"win_entry_{arch}.obj"
            _run([str(clangxx), f"--target={triple}", *cross_flags, *extra_c, "-c", str(SRC_CPP), "-o", str(obj_main)])
            _run([str(clangxx), f"--target={triple}", "-O2", "-c", str(win_entry_cpp), "-o", str(obj_entry)])
            out_dll = BIN_DIR / out_name
            _run([
                str(lld_link),
                "/DLL",
                f"/MACHINE:{m_link}",
                "/ENTRY:_DllMainCRTStartup",
                "/EXPORT:turn_native_library_init",
                f"/IMPLIB:{tmp / f'turn_{arch}.lib'}",
                f"/OUT:{out_dll}",
                str(obj_main),
                str(obj_entry),
                str(imp_lib),
            ])

        # 2. macOS Universal (x86_64 + arm64 Mach-O .dylib)
        tbd_path = tmp / "libSystem.B.tbd"
        tbd_path.write_text(MACOS_TBD, encoding="utf-8")
        mac_slices: list[Path] = []
        for arch, triple, extra_c in [
            ("x86_64", "x86_64-apple-macos11.0", ["-msse4.2"]),
            ("arm64", "arm64-apple-macos11.0", []),
        ]:
            obj_mac = tmp / f"turn_native_mac_{arch}.o"
            slice_dylib = tmp / f"libturn_native_{arch}.dylib"
            _run([str(clangxx), f"--target={triple}", *cross_flags, *extra_c, "-fPIC", "-c", str(SRC_CPP), "-o", str(obj_mac)])
            _run([
                str(ld64_lld),
                "-arch", arch,
                "-dylib",
                "-platform_version", "macos", "11.0.0", "14.0.0",
                "-install_name", "@rpath/libturn_native.macos.dylib",
                "-o", str(slice_dylib),
                str(obj_mac),
                str(tbd_path),
            ])
            mac_slices.append(slice_dylib)
        out_mac = BIN_DIR / "libturn_native.macos.dylib"
        _run([str(lipo), "-create", *(str(s) for s in mac_slices), "-output", str(out_mac)])

        # 3. Linux x86_64 & ARM64 (.so)
        out_lin_x64 = BIN_DIR / "libturn_native.linux.x86_64.so"
        if platform.system() == "Linux" and platform.machine() in ("x86_64", "amd64"):
            _run([
                str(clangxx),
                *common_flags,
                "-msse4.2",
                "-fPIC",
                "-shared",
                str(SRC_CPP),
                "-lm",
                "-o",
                str(out_lin_x64),
            ])
        else:
            stub_c = tmp / "stub.c"
            stub_c.write_text(LINUX_STUB_C, encoding="utf-8")
            stub_o = tmp / "stub_x64.o"
            stub_libm = tmp / "libm_x64.so"
            _run([str(clangxx), "--target=x86_64-linux-gnu", "-fPIC", "-c", str(stub_c), "-o", str(stub_o)])
            _run([str(ld_lld), "-shared", "-soname", "libm.so.6", str(stub_o), "-o", str(stub_libm)])
            obj_lx64 = tmp / "turn_lin_x64.o"
            _run([str(clangxx), "--target=x86_64-linux-gnu", *common_flags, "-msse4.2", "-fPIC", "-c", str(SRC_CPP), "-o", str(obj_lx64)])
            _run([str(ld_lld), "-shared", "-soname", "libturn_native.linux.x86_64.so", str(obj_lx64), str(stub_libm), "-o", str(out_lin_x64)])

        # Linux ARM64 (.so)
        stub_c = tmp / "stub_arm64.c"
        stub_c.write_text(LINUX_STUB_C, encoding="utf-8")
        stub_m_o = tmp / "stub_m_arm64.o"
        stub_libm = tmp / "libm.so.6"
        stub_libc = tmp / "libc.so.6"
        _run([str(clangxx), "--target=aarch64-linux-gnu", "-fPIC", "-c", str(stub_c), "-o", str(stub_m_o)])
        _run([str(ld_lld), "-shared", "-soname", "libm.so.6", str(stub_m_o), "-o", str(stub_libm)])
        _run([str(ld_lld), "-shared", "-soname", "libc.so.6", str(stub_m_o), "-o", str(stub_libc)])
        obj_larm = tmp / "turn_lin_arm64.o"
        out_lin_arm = BIN_DIR / "libturn_native.linux.arm64.so"
        _run([str(clangxx), "--target=aarch64-linux-gnu", *cross_flags, "-fPIC", "-c", str(SRC_CPP), "-o", str(obj_larm)])
        _run([
            str(ld_lld),
            "-shared",
            "-soname", "libturn_native.linux.arm64.so",
            str(obj_larm),
            str(stub_libm),
            str(stub_libc),
            "-o",
            str(out_lin_arm),
        ])

    return True


def build_host_only(force: bool = False) -> bool:
    """Fallback native host compiler when running locally without LLVM cross-linkers."""
    BIN_DIR.mkdir(parents=True, exist_ok=True)
    sys_name = platform.system()
    mach = platform.machine().lower()
    if sys_name == "Windows":
        is_arm = mach in ("arm64", "aarch64")
        out = BIN_DIR / ("turn_native.windows.arm64.dll" if is_arm else "turn_native.windows.x86_64.dll")
        if not _needs_rebuild((out,), force=force):
            return True
        cl = shutil.which("cl")
        clangxx = shutil.which("clang++")
        gxx = shutil.which("g++")
        if cl:
            _run([cl, "/std:c++17", "/O2", "/LD", "/EHsc-", "/GR-", f"/I{NATIVE_DIR}", str(SRC_CPP), f"/Fe:{out}"])
            return True
        if clangxx:
            _run([clangxx, "-std=c++17", "-O3", "-fno-exceptions", "-fno-rtti", "-shared", f"-I{NATIVE_DIR}", str(SRC_CPP), "-o", str(out)])
            return True
        if gxx:
            _run([gxx, "-std=c++17", "-O3", "-fno-exceptions", "-fno-rtti", "-static-libgcc", "-static-libstdc++", "-shared", f"-I{NATIVE_DIR}", str(SRC_CPP), "-o", str(out)])
            return True
    elif sys_name == "Darwin":
        out = BIN_DIR / "libturn_native.macos.dylib"
        if not _needs_rebuild((out,), force=force):
            return True
        clangxx = shutil.which("clang++")
        if clangxx:
            _run([
                clangxx, "-std=c++17", "-O3", "-fno-exceptions", "-fno-rtti", "-dynamiclib",
                "-arch", "arm64", "-arch", "x86_64", "-mmacosx-version-min=11.0",
                "-install_name", "@rpath/libturn_native.macos.dylib",
                f"-I{NATIVE_DIR}", str(SRC_CPP), "-o", str(out),
            ])
            return True
    elif sys_name == "Linux":
        is_arm = mach in ("arm64", "aarch64")
        out = BIN_DIR / ("libturn_native.linux.arm64.so" if is_arm else "libturn_native.linux.x86_64.so")
        if not _needs_rebuild((out,), force=force):
            return True
        cxx = shutil.which("clang++") or shutil.which("g++")
        if cxx:
            extra = [] if is_arm else ["-msse4.2"]
            _run([cxx, "-std=c++17", "-O3", *extra, "-fno-exceptions", "-fno-rtti", "-fPIC", "-shared", f"-I{NATIVE_DIR}", str(SRC_CPP), "-lm", "-o", str(out)])
            return True
    return all(t.is_file() for t in ALL_TARGETS)


def ensure_native_binaries(force: bool = False) -> None:
    if build_all_cross(force=force):
        return
    build_host_only(force=force)


if __name__ == "__main__":
    force_flag = "--force" in sys.argv
    ok = build_all_cross(force=force_flag)
    if not ok:
        ok = build_host_only(force=force_flag)
    for t in ALL_TARGETS:
        sz = t.stat().st_size if t.is_file() else 0
        print(f"  {t.name:<36} {sz / 1024:6.1f} KiB")
    sys.exit(0 if ok else 1)
