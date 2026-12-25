# 影现播放器 PolyFlixPlayer

作者：莫莫先生（GitHub [@hcllmsx](https://github.com/hcllmsx)，B站 [莫莫先生](https://space.bilibili.com/255947051)）

基于 Flutter 开发的跨平台万能播放器，支持 **Windows** 与 **Android**。

不仅支持播放几乎所有主流视频格式，还能够自动识别并播放影藏多态视频中“藏在里面的另一个视频”，并深度集成本地离线 AI 语音转录字幕、大模型智能翻译与双语字幕对照功能。

> 姊妹项目：[影藏 PolyFlix](https://github.com/hcllmsx/PolyFlix) —— 把文件藏进正常播放的 MP4 视频中。

---

## 核心特性

- **万能格式播放**：基于高性能 `media_kit`（libmpv / FFmpeg 内核），支持 MP4、MKV、MOV、FLV、WebM、AVI、TS 等主流视频格式，支持硬件解码加速。
- **智能识别双视频**：自动嗅探视频文件中的 PFLX 影藏标识，免解压、免重命名、无需密码，直接以流式方式解码播放隐藏视频，并支持一键提取导出。
- **本地 AI 语音转录**：基于 Whisper 实现完全离线的音频识别与时间戳对齐，全程无需联网；内置模型规格对照表（tiny ~ large-v3），支持按需导入与切换。
- **智能翻译与双语字幕**：
  - 支持本地离线翻译（腾讯混元 Hy-MT3 GGUF，基于 llama.cpp 引擎，完全无需联网与 API 密钥），以及百度翻译（大模型 / 传统模式，可提取片名辅助翻译）与 Azure Translator；
  - 支持内置字幕与 AI 字幕、原语与译语同屏上下对齐显示；
  - 支持将生成字幕导出为标准 SRT 文件（原语、译语、双语对照），支持字幕缓存清理。
- **后台 AI 任务队列**：支持后台异步转录与“转录完成自动预约翻译”流水线，主页状态栏实时跟踪进度，支持任务持久化管理与取消。
- **多端体验优化**：
  - **Windows 桌面端**：快捷键控制（空格 / 方向键 / M / Esc 等）、拖放视频文件换片、窗口比例自适应。
  - **Android 移动端**：横竖屏旋转自适应、低高度屏幕弹窗防溢出优化、沉浸式全屏与手势控制。

---

## 使用说明

### AI 语音识别与翻译

- **识别引擎**：开箱即用内置 CPU 推理；Windows 端可在设置页点「浏览全部引擎」查看并按对照表下载 whisper.cpp 官方预编译包（如 CUDA 12.4 / 11.8），再用「导入引擎」导入以启用 GPU 加速，识别速度可提升数倍。设置页的「浏览全部模型 / 浏览全部引擎」面板会按当前平台过滤，只显示本平台用得到的内容。
- **模型导入**：安装包不捆绑模型权重。在「设置」或「AI 字幕面板」下载对应的 `ggml-*.bin` 模型文件后，通过「导入模型」载入即可。推荐：
  - 追求速度与轻量：`ggml-tiny-q5_1.bin` 或 `ggml-base.bin`；
  - 日常通用：`ggml-small.bin`；
  - 搭配 GPU 引擎包：`ggml-large-v3-turbo-q5_0.bin`。
- **字幕翻译**：在「设置」→「AI 翻译设置」中按需选择：
  - **在线 API**：填入百度翻译（APP ID 与密钥）或 Azure 翻译（密钥与区域）凭据；
  - **本地模型（离线）**：在「设置」→「AI 翻译设置」选择「本地模型」后，再二选一：
    - **导入模型自动运行**（Windows 桌面端 / Android）：在设置页「浏览全部模型」查看官方 Hy-MT3 GGUF 对照表（ModelScope：`Tencent-Hunyuan/Hy-MT3-1.8B-GGUF` 等；手机端仅列 1.8B，Windows 还列出 7B / 30B-A3B）后下载并用「导入模型」导入，1.8B 推荐 Q4_K_M 或 Q8_0。**Windows 桌面端**与 **Android 端**（64 位 ARM、Android 9 及以上）均已内置 llama.cpp CPU 翻译引擎（`llama-b13710`），导入 GGUF 模型即可使用；Windows 端如需显卡加速，可在设置页「浏览全部引擎」对照 llama.cpp 官方 `b13710` 引擎包清单后下载（如 `llama-b13710-bin-win-vulkan-x64.zip` 约 30MB，或 CUDA 版本及其 cudart 运行库），再用「导入引擎」导入；`v1.x` 正式版标签只含源码与 `nightly-tag.txt`，没有二进制包。应用按需自动启动 `llama-server` 并加载内置对话模板，闲置 3 分钟自动关闭；
    - **连接已有服务**（桌面 / Android）：自行启动已加载翻译模型的 OpenAI 兼容服务（如 `llama-server --jinja`），在「本地服务地址」填 `http://127.0.0.1:8080/v1` 即可，软件内无需导入模型或引擎包；Android 端填电脑局域网 IP（服务端需 `--host 0.0.0.0` 并放行防火墙）。

### Windows 端

绿色免安装：解压后直接运行 `PolyFlixPlayer.exe`。字幕识别所需的音频处理组件（FFmpeg）已内置，**无需另行安装 FFmpeg、无需配置 PATH 或任何环境变量**。

### Android 端

下载 APK 后直接安装即可。

---

## 下载安装

软件通过夸克网盘分发，请扫描对应二维码下载最新版本：

<p align="center">
  <img src="docs/media/qr-quark-PolyFlixPlayer.svg" width="180" alt="夸克网盘下载二维码（Windows 版）" />
  &nbsp;&nbsp;
  <img src="docs/media/qr-quark-PolyFlixPlayer-Android.svg" width="180" alt="夸克网盘下载二维码（Android 版）" />
</p>

| 二维码 | 对应内容 |
|---|---|
| **Windows 版** | `PolyFlixPlayer` 绿色压缩包，解压后运行 `PolyFlixPlayer.exe` |
| **Android 版** | 安装包 APK，直接在手机上安装 |

> AI 语音模型与识别引擎包请从官方源下载：语音模型见 [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp)（模型清单见 [whisper.cpp models](https://github.com/ggml-org/whisper.cpp/tree/master/models)），识别引擎包见 [whisper.cpp Tags](https://github.com/ggml-org/whisper.cpp/tags)。应用内「设置 → 使用帮助」也整理了完整下载说明。

---

## 反馈与交流

- **QQ 频道社区**（推荐）：作者各项目的讨论分区，欢迎反馈问题、交流想法
  - 邀请链接：<https://pd.qq.com/s/1llhjcm8e9>
  - 频道号：`pd95909710`（可在 QQ 内搜索加入）
  - 扫码加入：

    <img src="assets/images/qqpd-mmxs.png" width="180" alt="QQ 频道二维码" />
- 提交问题或建议：[GitHub Issues](https://github.com/hcllmsx/PolyFlixPlayer/issues)

---

## 开源协议

本项目基于 [GNU General Public License v3.0](LICENSE)（GPL-3.0）协议开源。

---

## 致谢

本项目基于以下优秀的开源项目与框架构建：

- [Flutter](https://flutter.dev/) - 跨平台客户端 UI 框架
- [media_kit](https://github.com/media-kit/media-kit) - 基于 libmpv 的全平台媒体播放引擎
- [libmpv](https://mpv.io/) / [FFmpeg](https://ffmpeg.org/) - 核心音视频解码与流媒体处理
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) / [whisper_ggml](https://pub.dev/packages/whisper_ggml) - 本地 Whisper 语音识别推理
- [FFmpegKit](https://github.com/sk3llo/ffmpeg_kit_flutter) / [ffmpeg_kit_flutter_new_min](https://pub.dev/packages/ffmpeg_kit_flutter_new_min) - 音频提取与内置字幕流提取（LGPL-3.0，采用不含 GPL 编解码器的 `min` 变体）
- [llama.cpp](https://github.com/ggml-org/llama.cpp) / [Hy-MT3](https://github.com/Tencent-Hunyuan/Hy-MT3) - 本地 GGUF 推理与多语言翻译模型（Apache-2.0）

本仓库 [`third_party/`](third_party) 目录内置了 `whisper_ggml` 与 `media_kit_libs_android_video` 的源码副本（均为 MIT 许可，版权归各自作者所有），原始 `LICENSE` 与版权声明已随源码保留。
