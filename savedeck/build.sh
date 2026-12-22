#!/usr/bin/env bash
# SaveDeck Android ARM64 Libretro port. GPL-3.0-or-later.
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME}}"
ndk="$sdk/ndk/27.2.12479018"
export PATH="$sdk/cmake/3.30.3/bin:$PATH:$sdk/cmake/3.22.1/bin"
case "$(uname -s)" in
    Darwin) host=darwin-x86_64 ;;
    Linux) host=linux-x86_64 ;;
    *) echo "Use macOS or Linux" >&2; exit 1 ;;
esac
llvm="$ndk/toolchains/llvm/prebuilt/$host/bin"
base=c6b535df8e9e157a91fa0f82ff7ab5872749cd73
core=azaharrf_libretro_android.so
out="${RF_BUILD_DIR:-$PWD/build}"
mkdir -p "$out/arm64-v8a"
out="$(cd "$out" && pwd)"
if [[ -f upstream.tar.gz && -f savedeck.patch && -f REVISION ]]; then
    archive="$PWD/upstream.tar.gz"
    changes="$PWD/savedeck.patch"
    revision=$(cat REVISION)
else
    git -C .. diff --quiet HEAD -- src CMakeLists.txt CMakeModules savedeck || {
        echo "Commit your changes before building" >&2; exit 1;
    }
    revision=$(git -C .. rev-parse HEAD)
    changes="$out/savedeck.patch"
    git -C .. diff --no-renames --no-color "$base" HEAD -- src CMakeLists.txt CMakeModules > "$changes"
    archive="$out/upstream.tar.gz"
    if [[ ! -f "$archive" ]]; then
        # Assemble a source release from tracked files only. Include recursively pinned dependencies.
        temp=$(mktemp -d "$out/sources.XXXXXXXX")
        export RF_EXPORT_ROOT="$temp/upstream"
        mkdir -p "$RF_EXPORT_ROOT"
        git -C .. archive "$base" | tar -xf - -C "$RF_EXPORT_ROOT"
        git -C .. submodule update --init --recursive
        git -C .. submodule foreach --recursive --quiet '
            set -e
            mkdir -p "$RF_EXPORT_ROOT/$displaypath"
            git archive --output="$RF_EXPORT_ROOT/module.tar" "$sha1"
            tar -xf "$RF_EXPORT_ROOT/module.tar" -C "$RF_EXPORT_ROOT/$displaypath"
            rm "$RF_EXPORT_ROOT/module.tar"
        '
        COPYFILE_DISABLE=1 tar -czf "$archive.part" -C "$temp" upstream
        mv "$archive.part" "$archive"
        python3 -c 'import sys,shutil;shutil.rmtree(sys.argv[1])' "$temp"
    fi
fi
stamp=$(cat "$archive" "$changes" exports.map | shasum -a 256 | cut -d' ' -f1)
if [[ ! -f "$out/inputs" || "$(cat "$out/inputs")" != "$stamp" ]]; then
    if [[ -e "$out/work" ]]; then
        echo "Existing source directory differs. Set RF_BUILD_DIR to a fresh directory." >&2
        exit 1
    fi
    mkdir "$out/work"
    tar -xzf "$archive" --strip-components 1 -C "$out/work"
    patch -d "$out/work" -p1 < "$changes"
    echo "$stamp" > "$out/inputs"
fi
printf '%s\n' "$revision" > "$out/work/GIT-COMMIT"
echo unknown > "$out/work/GIT-TAG"
cmake -S "$out/work" -B "$out/native" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    "-DCMAKE_C_FLAGS=-ffile-prefix-map=\"$out/work\"=/azahar-rf" \
    "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=\"$out/work\"=/azahar-rf" \
    -DANDROID_PLATFORM=android-26 -DANDROID_ABI=arm64-v8a -DANDROID_STL=c++_static \
    -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON -DCMAKE_BUILD_TYPE=Release \
    -DENABLE_LIBRETRO=ON -DENABLE_OPENGL=ON -DENABLE_VULKAN=OFF \
    -DENABLE_LTO=OFF -DCITRA_WARNINGS_AS_ERRORS=OFF -DENABLE_GDBSTUB=OFF \
    -DCMAKE_SHARED_LINKER_FLAGS="-Wl,--version-script=$PWD/exports.map"
cmake --build "$out/native" --target azahar_libretro -j "${JOBS:-6}"
binary="$out/arm64-v8a/$core"
"$llvm/llvm-strip" --strip-unneeded -o "$binary" "$out/native/bin/Release/$core"
"$llvm/llvm-nm" -D --defined-only "$binary" | awk '{print $3}' | LC_ALL=C sort > "$out/exports.txt"
sed -n 's/^_\(retro_.*\)/\1/p' "$out/work/src/citra_libretro/libretro.osx.def" | LC_ALL=C sort | diff - "$out/exports.txt"
python3 - "$binary" "$archive" "$changes" "$revision" "$out/work/LICENSE.txt" <<'PY'
from pathlib import Path
import sys, zipfile
binary, archive, changes, revision, license_file = sys.argv[1:]
with zipfile.ZipFile(binary + ".zip.part", "w", compression=zipfile.ZIP_DEFLATED) as z:
    z.write(binary, Path(binary).name)
    z.write(license_file, "source/LICENSE")
    z.write(changes, "source/savedeck.patch")
    z.writestr("source/REVISION", revision + "\n")
    for name in ("README.md", "build.sh", "exports.map", "host.patch"):
        z.write(name, "source/" + name)
    z.write(archive, "source/upstream.tar.gz", compress_type=zipfile.ZIP_STORED)
Path(binary + ".zip.part").replace(binary + ".zip")
PY
shasum -a 256 "$binary" "$binary.zip"
