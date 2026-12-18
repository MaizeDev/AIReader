# TTS 模型评估计划

## 目标设备
- iPhone 14 Pro：本地离线 TTS。
- MacBook Pro M1 Pro，16GB RAM：本地 AI TTS。

## 候选方向
### iPhone
1. sherpa-onnx iOS：先验证框架当前版本、Swift 集成、模型许可证。
2. Kokoro：仅作为候选；必须单独测试中文质量和英文质量。
3. Matcha/VITS 等 sherpa-onnx 支持模型：按实际中文模型可用性测试。
4. AVSpeechSynthesizer：系统 fallback，不是开源方案。

### Mac
1. Qwen3-TTS：优先评估官方代码与模型。
2. Apple Silicon/MLX 路径：核实维护者、版本兼容性、是否为社区移植。
3. 轻量备用 TTS：如 Qwen3-TTS 无法在目标内存预算内稳定运行，再评估。

## 必测指标
- 发音准确率（人工听测与抽样转写）。
- 自然度、韵律、停顿。
- 明显底噪、爆音、破音。
- 首次模型加载时间。
- 首段音频延迟。
- 实时率：生成耗时 / 音频时长。
- 内存峰值。
- 连续 30 分钟稳定性。
- 设备温度和电量消耗。
- 模型文件大小与许可证。

## 测试文本
固定测试集包括中文叙述、至少 5 人物对话、数字与英文夹杂、英语教材、中英混排。保留人工校验过的标准文本。

## 验收方式
- 中文和英文分别评分，不用一种语言的表现推断另一种。
- 不把“模型可以加载”视为“可用于连续阅读”。
- 不把模型卡的语言列表视为实际音质保证。
- 在本文追加设备、版本、测试集、指标与结论，在 [工作日志](workflow/LOG.md) 链接结果。

## 决策门槛
只有满足音质、速度、内存、热量和许可证要求的模型，才能成为默认引擎。否则保留 Provider 接口并换模型，不要为某个模型重写业务层。

## 应用接入与验证范围

- Apple 系统语音已接入 TXT、PDF 文本和 EPUB 提取句子。已实现音频会话、后台模式与锁屏控制路径。真机中断恢复、耳机断连、离线可用性与听感待测。
- 当前本地工作区有中文声音筛选试验。模拟器注入数据只验证菜单，实际可用声音与缺失时的播放行为见 [开发队列](ROADMAP.md)。
- 开源 iPhone 引擎和 Mac 服务均未集成。实验时分别记录框架版本、权重来源、声音授权、目标设备可运行性、听感和长时表现。以下为历史实测，复跑前需准备对应隔离环境和权重。

## M1 Pro 初步运行记录（2026-12-11）
- 本机确认：MacBook Pro 18,3，Apple M1 Pro，16 GB RAM，macOS 27.2.1。
- 运行时：隔离环境 Python 3.14.5、MLX 0.32.5、MLX-Audio 0.6.10；Metal GPU 可用。安装目录和模型缓存都在 Git 忽略的 `build/` 下。
- 模型：`mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit`。模型卡标注 Apache-2.0，仓库代码 MLX-Audio 标注 MIT；该量化模型仓库也声明 Apache-2.0。没有将模型权重加入 Git。来源：[Qwen3-TTS 官方仓库](https://github.com/QwenLM/Qwen3-TTS)、[MLX-Audio](https://github.com/Blaizzy/mlx-audio)、[0.6B 8-bit 模型卡](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit)。
- 设备运行：已成功输出中文叙述、中文对白、中英混排和英文 WAV，均为 24 kHz。暖缓存加载时间 5.231 秒；本次 MLX 峰值分配 5.662 GiB，进程峰值 RSS 0.829 GiB。
- 单句合成数据：中文叙述 3.235 秒生成/4.320 秒音频（RTF 0.749）；中文对白 2.787/4.960 秒（0.562）；中英混排 5.432/8.880 秒（0.612）；英文叙述 3.565/6.080 秒（0.586）。四段均快于实时播放。
- 可重复脚本：`HF_HOME=build/hf-cache build/qwen-tts-venv/bin/python scripts/evaluate_mac_tts.py`。脚本生成的 WAV 位于 `build/mac-tts-evaluation/`。
- 状态区分：框架在此 Mac 可安装并使用 Metal；该 0.6B 量化权重已下载；目标机器短句生成已成功；人工听评、文本准确率、长文连贯性、30 分钟稳定性、热量和电池影响尚未完成。因此模型尚不能判定音质达标或冻结为默认 Provider。
