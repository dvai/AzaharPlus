# Azahar RF · SaveDeck Android ARM64 Libretro

本分支基于 [rfandango/azahar-rf 的 c6b535df8](https://github.com/rfandango/azahar-rf/tree/c6b535df8e9e157a91fa0f82ff7ab5872749cd73)。仓库的默认分支提供 Azahar Plus。构建 RF 时请指定本分支。

## r2 · 2026-12-23

在 SaveDeck 的「核心选项」里选择图形后端、Vulkan 驱动和原生执行方式。更改这三项后请退出游戏再打开。

- 默认使用 OpenGL ES 和 Dynarmic。在图形后端选择 Vulkan 后，RF 自行创建 Vulkan 1.1 设备和 Android 交换链，向 AImageReader 提交 RGBA 帧。SaveDeck 通过 EGLImage 把硬件缓冲区复制到 Libretro 帧缓冲，沿用触控、双屏布局和画面滤镜。此方案需要 GLES 呈现环境，性能可能与独立版不同。
- 默认使用系统 Vulkan 驱动。可在 Android 11 及以上的 Adreno 设备上选用 RF 发行版的 Mesa Turnip A650 v53。启动时尝试创建图形设备，无法使用该驱动时尝试系统驱动。Vulkan 预检失败或上次驱动初始化意外中止时回到 GLES。此版本没有开放任意驱动导入。
- NCE 默认关闭。需 Android 9 及以上、支持 ARM32 的处理器和系统、兼容的内存映射、已启用的 JIT 和已安装的 ARM32 辅助程序。不能启动 NCE 时保留原有 CPU 后端。
- Android 工程集成时将上游 `src/core/arm/nce/nce_shared.h` 和 `src/core/arm/nce/runner/` 按相同结构复制到 `tools/azahar-rf/nce/` 下。应用 `nce-gradle.patch` 后由 NDK 构建静态 ARM32 程序，随应用安装到 libsaveplayer.so 所在目录。仅替换下载的核心不能安装辅助程序。前端补丁 `host.patch` 包含受校验的驱动安装逻辑和核心设置。
- 驱动来自 [RF c6b535df8-rc](https://github.com/rfandango/azahar-rf/releases/tag/c6b535df8-rc)，按上游提供的二进制文件分发。脚本检查发行包和驱动的 SHA-256，两个加载库从上游固定的 libadrenotools 源码构建。驱动和辅助组件的许可见 `THIRD-PARTY.txt`。

## 初版 · 2026-12-22

- 输出 `azaharrf_libretro_android.so`，面向 Android 8.0 及以上的 ARM64 进程，要求 OpenGL ES 3.2。上游针对高通 Adreno 开发，本移植仍处于实验阶段。
- 适配 Libretro 的上下文生命周期和触屏输入。用 RF 的 Dynarmic 运行游戏，在持有 GLES 上下文的线程上解码图形命令。纹理缓存对 Vulkan 专有的快速路径使用通用回退实现。
- 使用 RF 的分数分辨率设置，提供 1× 至 4×，步长 0.25×。
- 使用前端传入的每游戏存档目录。SaveDeck 与 Azahar Plus 共用虚拟 SD 和 NAND，沿用 3DS 游戏内存档的同步规则，单独保存 RF 即时存档。切换核心前请在游戏内保存并正常退出。
- `host.patch` 记录 SaveDeck 的核心选择、存档、显示和输入改动，适用于对应版本的 Android 工程。构建动态库无需应用这个补丁。

## 从 Git 构建

在 macOS 或 Linux 准备 Git、Bash、Python 3、tar、curl、unzip、patch、shasum、Ninja、CMake 3.30.3 和 Android SDK 中的 NDK 27.2.12479018。设置 ANDROID_HOME 指向 SDK。首次构建将检出锁定版本的子模块，并下载 RF 官方发行包提取驱动。

```sh
git clone --branch codex/azahar-rf-c6b535df8 --single-branch https://github.com/dvai/AzaharPlus.git azahar-rf
cd azahar-rf
bash savedeck/build.sh
```

产物位于 `savedeck/build/arm64-v8a/`，包括动态库和含对应源码的 ZIP。用 JOBS 指定并行度，用 RF_BUILD_DIR 指定独立的构建目录。修改核心源码后请先提交，再使用新的构建目录。

## 从发布包离线构建

完整解压下载包，保留与 source 并列的 rf-turnip-v53 目录，进入 `source` 目录，设置相同的工具链，运行 `bash build.sh`。脚本解压 `upstream.tar.gz` 中的上游源码及依赖，应用 `savedeck.patch`，使用 `exports.map` 限定导出接口。`REVISION` 记录本次构建的 Git 提交。产物位于 `build/arm64-v8a/`。

## 许可

核心及其移植代码按 GPL-3.0-or-later 提供，参见仓库根目录 LICENSE.txt 或发布包 source/LICENSE。版权归 Citra、Azahar、Azahar RF 及相应贡献者所有。依赖保留各自许可证和版权声明，见 externals 及对应源码。SaveDeck 自有前端改动按 host.patch 内所附 MIT 许可提供。软件不提供任何担保。请自行提供合法取得的游戏和系统文件。
