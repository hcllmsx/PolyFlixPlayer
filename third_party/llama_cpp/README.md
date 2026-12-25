# llama.cpp 内置翻译引擎（供本地离线翻译使用）

Windows 与 Android 的内置 CPU 翻译引擎均来自 llama.cpp 官方发布包：

- 版本：`b13710`（tag `b13710`）
- 资产：
  - Windows：`llama-b13710-bin-win-cpu-x64.zip`（<https://github.com/ggml-org/llama.cpp/tags>）
  - Android：`llama-b13710-bin-android-arm64.tar.gz`（同上）
- 许可证：llama.cpp 为 MIT（见同目录 `LICENSE`）；Windows 包内 `libomp.dll` 附带 `LICENSE-LLVM-OpenMP`

## Android（`android/app/src/main/jniLibs/arm64-v8a/`）

官方 NDK 预编译，CPU-only，API 28，16KB 页对齐；均已用 NDK r29 `llvm-strip --strip-unneeded` 去掉调试符号（约 31MB）：

| 文件 | 说明 |
|---|---|
| `libllama_server.so` | 由官方 `llama-server` 改名（Android 只解压 `lib*.so` 到 nativeLibraryDir） |
| `libllama-server-impl.so`、`libllama-common.so`、`libllama.so`、`libmtmd.so`、`libggml.so`、`libggml-base.so` | 运行时依赖 |
| `libggml-cpu-android_armv8.0_1.so` 等 7 个 | CPU 后端变体，ggml 按 CPU 指令集自动打分选最优 |

说明：

- Android 10+ 禁止执行应用数据目录里的文件，所以引擎必须作为 jniLibs 随 APK 分发，
  安装后由系统解压到 `nativeLibraryDir`（`android/app/build.gradle.kts` 中
  `useLegacyPackaging = true` 保证是真实文件）。
- 依赖库没有 RUNPATH，启动时由 `LlamaServerSession` 通过 `LD_LIBRARY_PATH`
  指向 `nativeLibraryDir`。

## Windows（`third_party/llama_cpp/windows_cpu/`）

从官方 `win-cpu-x64.zip` 中只挑出运行 `llama-server` 必需的二进制（约 49MB，文件未修改）：

| 文件 | 说明 |
|---|---|
| `llama-server.exe`、`llama-server-impl.dll`、`llama-common.dll`、`llama.dll`、`mtmd.dll` | 服务端及其依赖 |
| `ggml.dll`、`ggml-base.dll`、`libomp.dll` | ggml 基础库与 OpenMP 运行时 |
| `ggml-cpu-x64.dll`、`ggml-cpu-sse42.dll`、`ggml-cpu-sandybridge.dll`、`ggml-cpu-ivybridge.dll`、`ggml-cpu-haswell.dll`、`ggml-cpu-piledriver.dll`、`ggml-cpu-skylakex.dll`、`ggml-cpu-cascadelake.dll`、`ggml-cpu-cooperlake.dll`、`ggml-cpu-cannonlake.dll`、`ggml-cpu-icelake.dll`、`ggml-cpu-alderlake.dll`、`ggml-cpu-sapphirerapids.dll`、`ggml-cpu-zen4.dll` | CPU 后端变体；启动时 ggml 按本机 CPU 指令集自动选择最高可用一档，最低覆盖 x64 基线（老 CPU 也能运行） |
| `LICENSE-LLVM-OpenMP` | `libomp.dll` 的许可证 |

说明：

- `windows/CMakeLists.txt` 在安装阶段把本目录复制到 `<应用目录>/data/engine/translation/cpu/`，
  `LlamaEnginePackManager` 将其识别为内置 CPU 引擎；用户另导入的 CUDA / Vulkan 引擎包仍按
  `CUDA > Vulkan > 内置 CPU` 的优先级生效。
- 依赖系统自带的 VC++ 运行时（`VCRUNTIME140.dll` / `MSVCP140.dll`），与 Flutter 桌面应用本身的要求一致。

## 升级内置引擎

1. 从官方 Releases 下载同一 tag 的 `win-cpu-x64.zip` 与 `android-arm64.tar.gz`；
2. Windows：按上表重新挑出文件覆盖 `third_party/llama_cpp/windows_cpu/`，同步 `LICENSE-LLVM-OpenMP`；
3. Android：重新解压 `lib*.so` 与 `llama-server`，strip 后覆盖 `jniLibs/arm64-v8a/`（`llama-server` 改名 `libllama_server.so`）；
4. 修改 `lib/subtitle/translation/llama_engine_pack.dart` 中的 `kBundledLlamaEngineVersion`，
   并更新本文件、`third_party/llama_cpp/LICENSE`、帮助页与更新日志中的版本号。
