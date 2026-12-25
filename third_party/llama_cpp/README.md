# llama.cpp Android 内置引擎（供本地离线翻译使用）

`android/app/src/main/jniLibs/arm64-v8a/` 下的引擎二进制来自 llama.cpp 官方发布包：

- 版本：`b13683`（tag `b13683`）
- 资产：`llama-b13683-bin-android-arm64.tar.gz`（<https://github.com/ggml-org/llama.cpp/releases>）
- 构建：官方 NDK 预编译，CPU-only，API 28，16KB 页对齐

入库文件（均已用 NDK r29 `llvm-strip --strip-unneeded` 去掉调试符号，约 31MB）：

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
- 要升级引擎：重新解压官方 `android-arm64` 包，替换上表文件并重新 strip，
  保持 `libllama_server.so` 命名即可。
- 许可证见同目录 `LICENSE`（MIT）。
