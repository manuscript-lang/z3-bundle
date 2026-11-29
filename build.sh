#!/bin/sh
# Builds the pinned static z3 executable for the host: `sh build.sh <os> <arch>`.
# Writes to dist/, with a .sha256 beside it:
#   z3-<version>-<os>-<arch>.tar.gz   bin/z3[.exe], LICENSE.txt
# The version is the single pin in z3-version. Built statically (no libz3 shared library,
# no GMP, static C++ runtime on Linux/Windows, macOS 12.0 floor on Darwin) and verified
# against check-glibc-floor.sh on Linux.
# Set Z3_WORK to keep the source and build trees somewhere else (default: ./work).
set -eu
os=$1
arch=$2
repository=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
version=$(tr -d '[:space:]' < "$repository/z3-version")
work=${Z3_WORK:-$repository/work}
out=$repository/dist
mkdir -p "$work" "$out"
cd "$work"

if [ ! -d z3 ]; then
    mkdir -p z3
    curl --fail --location --retry 3 -sS -o src.tar.gz \
        "https://github.com/Z3Prover/z3/releases/download/z3-$version/z3-$version-source.tar.gz"
    tar -xzf src.tar.gz --strip-components=1 -C z3
    rm src.tar.gz
fi

set -- -G Ninja -S z3 -B build -DCMAKE_BUILD_TYPE=Release \
    -DZ3_BUILD_LIBZ3_SHARED=OFF \
    -DZ3_BUILD_EXECUTABLE=ON \
    -DZ3_BUILD_TEST_EXECUTABLES=OFF \
    -DZ3_ENABLE_EXAMPLE_TARGETS=OFF \
    -DZ3_BUILD_DOCUMENTATION=OFF \
    -DZ3_BUILD_PYTHON_BINDINGS=OFF \
    -DZ3_BUILD_DOTNET_BINDINGS=OFF \
    -DZ3_BUILD_JAVA_BINDINGS=OFF \
    -DZ3_BUILD_JULIA_BINDINGS=OFF \
    -DZ3_USE_LIB_GMP=OFF \
    -DZ3_SINGLE_THREADED=OFF

case "$os" in
    darwin)
        osx_arch=x86_64
        [ "$arch" = arm64 ] && osx_arch=arm64
        set -- "$@" -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 "-DCMAKE_OSX_ARCHITECTURES=$osx_arch" ;;
    windows)
        win_target=--target=x86_64-pc-windows-msvc
        [ "$arch" = arm64 ] && win_target=--target=aarch64-pc-windows-msvc
        set -- "$@" -DCMAKE_C_COMPILER=clang-cl -DCMAKE_CXX_COMPILER=clang-cl \
            -DCMAKE_LINKER=lld-link \
            -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded \
            "-DCMAKE_PROJECT_INCLUDE=$(cygpath -m "$repository/ccache-windows.cmake")" \
            "-DCMAKE_C_FLAGS=$win_target" "-DCMAKE_CXX_FLAGS=$win_target" ;;
    *)
        # Linux binary runs on glibc 2.28 and later: CI builds in manylinux_2_28 (AlmaLinux 8)
        # and links libstdc++ and libgcc statically.
        linux_flags=
        gcc_dir=$(ls -d /opt/rh/gcc-toolset-*/root/usr/lib/gcc/*-redhat-linux/* 2>/dev/null | sort -V | tail -n 1)
        [ -n "$gcc_dir" ] && linux_flags="--gcc-install-dir=$gcc_dir"
        set -- "$@" -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
            "-DCMAKE_C_FLAGS=$linux_flags" "-DCMAKE_CXX_FLAGS=$linux_flags" \
            "-DCMAKE_EXE_LINKER_FLAGS=$linux_flags -fuse-ld=lld -static-libstdc++ -static-libgcc" ;;
esac

if command -v ccache >/dev/null 2>&1; then
    set -- "$@" -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache
    ccache --zero-stats >/dev/null
fi

cmake "$@"
cmake --build build --target shell

if command -v ccache >/dev/null 2>&1; then
    ccache --show-stats
fi

exe=
[ "$os" = windows ] && exe=.exe
z3_bin=build/z3$exe
[ -f "$z3_bin" ] || { echo "missing built z3 binary at $z3_bin" >&2; exit 1; }

# Smoke-check the freshly built binary on native runners.
"$z3_bin" --version
probe=$(printf '(declare-const x Int)\n(assert (= (+ x 1) 3))\n(check-sat)\n' | "$z3_bin" -in -smt2)
[ "$probe" = "sat" ] || { echo "unexpected z3 probe output: $probe" >&2; exit 1; }

stage=$work/stage
rm -rf "$stage"
mkdir -p "$stage/z3/bin"
cp "$z3_bin" "$stage/z3/bin/z3$exe"
cp z3/LICENSE.txt "$stage/z3/LICENSE.txt"

case "$os" in
    windows) ;;
    darwin) strip -x "$stage/z3/bin/z3" ;;
    *) strip --strip-unneeded "$stage/z3/bin/z3"
        sh "$repository/check-glibc-floor.sh" "$stage/z3/bin/z3" ;;
esac

asset=z3-$version-$os-$arch.tar.gz
tar -czf "$out/$asset" -C "$stage/z3" bin LICENSE.txt
(
    cd "$out"
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$asset" > "$asset.sha256"; else shasum -a 256 "$asset" > "$asset.sha256"; fi
)
echo "sizes (bytes, stripped binary then archive):"
wc -c "$stage/z3/bin/z3$exe" "$out/$asset"
