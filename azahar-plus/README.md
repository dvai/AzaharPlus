# Azahar Plus for SaveDeck · Android Libretro

本目录用于从 [dvai/AzaharPlus](https://github.com/dvai/AzaharPlus) 构建 SaveDeck 的实验性 3DS 核心。上游为 [AzaharPlus 2127.1-A](https://github.com/AzaharPlus/AzaharPlus/releases/tag/AZAHAR_PLUS_2127_1_A)，对应提交 `63fe7bbe554aa30a9e5f00f2a2ff2d47b66724c2`。适配代码遵循 GPL-3.0-or-later。请保留仓库的 [LICENSE.txt](../LICENSE.txt) 和各组件的许可声明。

## 从源码构建

在 macOS 或 Linux 上准备 Android SDK、NDK 27.2.12479018、CMake 3.30.3、Ninja、Git、Python 3、curl、patch、xz、gzip、tar 和 shasum。将 ANDROID_HOME 指向 SDK。保留上游提交历史，无需递归克隆子模块。

```sh
git clone https://github.com/dvai/AzaharPlus.git
cd AzaharPlus/azahar-plus
# 若本机没有 CMake 3.30.3，可安装到本地构建目录
python3 -m pip install --target build/cmake-tools cmake==3.30.3
JOBS=6 bash build.sh
```

脚本校验上游统一源码包的 SHA-256，使用其中固定版本的依赖，保留上游默认密钥头文件并开启 `ENABLE_BUILTIN_KEYBLOB=ON`。脚本将当前提交相对上游版本的 src、CMakeLists.txt 和 CMakeModules 修改生成补丁，应用到统一源码树并编译。修改代码后先提交再构建。构建末尾检查导出符号是否与 Libretro 接口一致。

- 动态库位于 `build/arm64-v8a/azaharplus_libretro_android.so`。
- 分发包位于 `build/arm64-v8a/azaharplus_libretro_android.so.zip`。分发时请保留完整的 source 目录，内含源码、补丁、构建脚本、许可证和对应的 Git 提交号 REVISION。
- 离线重建时，先准备上述工具，解压 ZIP 后进入 source 目录并运行 `bash build.sh`。要从 Git 重建同一版，可在构建前检出 REVISION 中的提交。

## 设备要求和测试

支持 Android API 26 以上的 arm64-v8a 设备，需要 OpenGL ES 3.2。默认 1 倍分辨率，最高 4 倍。使用有权运行的 .3ds、.cci、.cxi 或自制 .3dsx 文件。此构建开启内置默认密钥、关闭 Vulkan，不提供 CIA 安装。

首次启动游戏时检查下载、解压和缓存。再次启动应复用本地核心。检查双屏布局、下屏触控、摇杆、音频、分辨率切换、前后台切换、游戏内存档和即时存档。切换游戏后确认虚拟 SD 卡与 NAND 目录相互隔离。
