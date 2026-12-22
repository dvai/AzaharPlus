# Azahar RF · SaveDeck Android ARM64 Libretro

本分支基于 [rfandango/azahar-rf 的 c6b535df8](https://github.com/rfandango/azahar-rf/tree/c6b535df8e9e157a91fa0f82ff7ab5872749cd73)。仓库的默认分支提供 Azahar Plus。构建 RF 时请指定本分支。

## 2026-12-22 的移植改动

- 输出 `azaharrf_libretro_android.so`，面向 Android 8.0 及以上的 ARM64 进程，要求 OpenGL ES 3.2。上游针对高通 Adreno 开发，本移植仍处于实验阶段。
- 适配 Libretro 的上下文生命周期和触屏输入。用 RF 的 Dynarmic 运行游戏，在持有 GLES 上下文的线程上解码图形命令。纹理缓存对 Vulkan 专有的快速路径使用通用回退实现。
- 使用 RF 的分数分辨率设置，提供 1× 至 4×，步长 0.25×。不包含独立应用附带的 Turnip 驱动、Vulkan 渲染器和 32 位 NCE 辅助程序。
- 使用前端传入的每游戏存档目录。SaveDeck 与 Azahar Plus 共用虚拟 SD 和 NAND，沿用 3DS 游戏内存档的同步规则，单独保存 RF 即时存档。切换核心前请在游戏内保存并正常退出。
- `host.patch` 记录 SaveDeck 的核心选择、存档、显示和输入改动，适用于对应版本的 Android 工程。构建动态库无需应用这个补丁。

## 从 Git 构建

在 macOS 或 Linux 准备 Git、Bash、Python 3、tar、patch、shasum、Ninja、CMake 3.30.3 和 Android SDK 中的 NDK 27.2.12479018。设置 ANDROID_HOME 指向 SDK。首次构建将检出锁定版本的子模块。

```sh
git clone --branch codex/azahar-rf-c6b535df8 --single-branch https://github.com/dvai/AzaharPlus.git azahar-rf
cd azahar-rf
bash savedeck/build.sh
```

产物位于 `savedeck/build/arm64-v8a/`，包括动态库和含对应源码的 ZIP。用 JOBS 指定并行度，用 RF_BUILD_DIR 指定独立的构建目录。修改核心源码后请先提交，再使用新的构建目录。

## 从发布包离线构建

解压下载包，进入 `source` 目录，设置相同的工具链，运行 `bash build.sh`。脚本解压 `upstream.tar.gz` 中的上游源码及依赖，应用 `savedeck.patch`，使用 `exports.map` 限定导出接口。`REVISION` 记录本次构建的 Git 提交。产物位于 `build/arm64-v8a/`。

## 许可

核心及其移植代码按 GPL-3.0-or-later 提供，参见仓库根目录 LICENSE.txt 或发布包 source/LICENSE。版权归 Citra、Azahar、Azahar RF 及相应贡献者所有。依赖保留各自许可证和版权声明，见 externals 及对应源码。SaveDeck 自有前端改动按 host.patch 内所附 MIT 许可提供。软件不提供任何担保。请自行提供合法取得的游戏和系统文件。
