# z3-bundle

Pinned, self-contained MIT-licensed Z3 executables built for all six Manuscript platforms and checked against Manuscript's OS floor requirements:

- **Linux (`amd64`, `arm64`):** built in `manylinux_2_28` (AlmaLinux 8, glibc 2.28) with `-static-libstdc++ -static-libgcc`, no GMP, no `libz3.so`, verified by `check-glibc-floor.sh`.
- **macOS (`amd64`, `arm64`):** built with `MACOSX_DEPLOYMENT_TARGET=12.0`, static `libz3`.
- **Windows (`amd64`, `arm64`):** built with `clang-cl` + `lld-link` and static CRT (`/MT`), zero runtime DLL dependencies.

## Layout

Each release publishes `SHA256SUMS` and six archives named `z3-<version>-<os>-<arch>.tar.gz`, each containing:

- `bin/z3` (`bin/z3.exe` on Windows)
- `LICENSE.txt`

## Cutting a release

1. Update `z3-version` if bumping Z3 and push to `main`.
2. Tag `z3-<version>-r1` (reuses the green `main` build artifacts) and push the tag.
3. Copy `SHA256SUMS` into `cmake/toolchain/z3.lock` in `manuscript-lang/manuscript`.
