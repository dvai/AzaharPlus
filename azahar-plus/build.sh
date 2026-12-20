#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME}}"
ndk="$sdk/ndk/27.2.12479018"
export PATH="$PWD/build/cmake-tools/cmake/data/bin:$PATH:$sdk/cmake/3.30.3/bin:$sdk/cmake/3.22.1/bin"
case "$(uname -s)" in
    Darwin) host=darwin-x86_64 ;;
    Linux) host=linux-x86_64 ;;
    *) echo "Use macOS or Linux" >&2; exit 1 ;;
esac
llvm="$ndk/toolchains/llvm/prebuilt/$host/bin"
core=azaharplus_libretro_android.so
mkdir -p build/arm64-v8a build/jniLibs/arm64-v8a
archive=build/upstream.tar.gz
if [[ -f upstream.tar.gz ]]; then
    archive=upstream.tar.gz  # Offline rebuild from the core ZIP
elif [[ ! -f "$archive" ]]; then
    upstream=build/upstream.tar.xz
    if [[ ! -f "$upstream" ]]; then
        curl -fsSL --retry 3 -o "$upstream.part" \
            https://github.com/AzaharPlus/AzaharPlus/releases/download/AZAHAR_PLUS_2127_1_A/azaharplus-2127.1-A-unified-source.tar.xz
        mv "$upstream.part" "$upstream"
    fi
    echo "b30a9efd2d6611837c10fe95d487d04f7f886642c75896b969421b37f3f983e0  $upstream" | shasum -a 256 -c -
    # Omit the unused key blob from both the build tree and the redistributed source.
    python3 - "$upstream" <<'PY' | gzip -n > "$archive.part"
import sys, tarfile
with tarfile.open(sys.argv[1], "r|xz") as source, tarfile.open(fileobj=sys.stdout.buffer, mode="w|") as dest:
    for member in source:
        if not member.name.endswith("/src/core/hw/default_keys.h"):
            dest.addfile(member, source.extractfile(member) if member.isfile() else None)
PY
    mv "$archive.part" "$archive"
fi
digest=$(gzip -dc "$archive" | shasum -a 256 | cut -d' ' -f1)
[[ "$digest" == cc590e90a5712d9f7fb999c9d81278fbc78578cd06eb39ea4fa84b08fae8d891 ]] || {
    echo "Unexpected Azahar Plus source digest" >&2; exit 1;
}
base=63fe7bbe554aa30a9e5f00f2a2ff2d47b66724c2
if [[ -f upstream.tar.gz && -f savedeck.patch ]]; then
    changes=savedeck.patch
    revision=$(cat REVISION)
else
    # Use the checked-out fork's changes against the unified source release.
    git -C .. cat-file -e "$base^{commit}" || {
        echo "Clone with full history or fetch upstream commit $base." >&2
        exit 1
    }
    revision=$(git -C .. rev-parse HEAD)
    changes=build/savedeck.patch
    git -C .. diff --no-ext-diff --no-color --no-renames --abbrev=12 -U1 "$base" HEAD -- src CMakeLists.txt CMakeModules > "$changes"
    git -C .. diff --quiet HEAD -- src CMakeLists.txt CMakeModules azahar-plus || {
        echo "Commit your source and build changes first." >&2
        exit 1
    }
fi
printf '%s\n' "$revision" > build/REVISION
stamp=$(shasum -a 256 "$changes" exports.map | shasum -a 256 | cut -d' ' -f1)
if [[ ! -f build/source/.patched || "$(cat build/source/.patched)" != "$stamp" ]]; then
    mkdir -p build/source
    : > build/source/.patched
    tar -xzf "$archive" --strip-components 1 -C build/source
    patch -d build/source -p1 < "$changes"
    echo "$stamp" > build/source/.patched
fi

cmake -S build/source -B build/native -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_PLATFORM=android-26 -DANDROID_ABI=arm64-v8a -DANDROID_STL=c++_static \
    -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON -DCMAKE_BUILD_TYPE=Release \
    -DENABLE_LIBRETRO=ON -DENABLE_BUILTIN_KEYBLOB=OFF -DENABLE_OPENGL=ON \
    -DENABLE_VULKAN=OFF -DENABLE_LTO=OFF -DCITRA_WARNINGS_AS_ERRORS=OFF -DENABLE_GDBSTUB=OFF \
    -DCMAKE_SHARED_LINKER_FLAGS="-Wl,--version-script=$PWD/exports.map"
cmake --build build/native --target azahar_libretro -j "${JOBS:-6}"
binary="build/arm64-v8a/$core"
"$llvm/llvm-strip" --strip-unneeded -o "$binary" "build/native/bin/Release/$core"
"$llvm/llvm-nm" -D --defined-only "$binary" | awk '{print $3}' | LC_ALL=C sort > build/exports.txt
sed -n 's/^_\(retro_.*\)/\1/p' build/source/src/citra_libretro/libretro.osx.def | LC_ALL=C sort | diff - build/exports.txt
cp "$binary" "build/jniLibs/arm64-v8a/lib$core"
python3 - "$binary" "$archive" "$changes" <<'PY'
from pathlib import Path
import sys, zipfile
binary, archive, changes = map(Path, sys.argv[1:])
pending = binary.with_suffix(".zip.part")
with zipfile.ZipFile(pending, "w", compression=zipfile.ZIP_DEFLATED) as out:
    out.write(binary, binary.name)
    out.write("build/source/LICENSE.txt", "source/LICENSE")
    out.write(changes, "source/savedeck.patch")
    out.write("build/REVISION", "source/REVISION")
    for name in ["README.md", "build.sh", "exports.map"]:
        out.write(name, "source/" + name)
    out.write(archive, "source/upstream.tar.gz", compress_type=zipfile.ZIP_STORED)
pending.replace(str(binary) + ".zip")
PY
shasum -a 256 "$binary" "$binary.zip"
