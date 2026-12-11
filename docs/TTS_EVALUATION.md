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
- 结果记录在 `docs/workflow/LOG.md` 或单独的测试报告中。

## 决策门槛
只有满足音质、速度、内存、热量和许可证要求的模型，才能成为默认引擎。否则保留 Provider 接口并换模型，不要为某个模型重写业务层。

## 当前工程状态（2026-12-11）
- 已实现 `TTSProvider` 抽象和 Apple `AVSpeechSynthesizer` fallback；TXT/PDF 句子可连续播放、暂停/继续、跳句、调速并显示当前句。
- 工程启用 iOS audio background mode，AVAudioSession 使用 spoken audio/playback 类别；尚未实测锁屏、耳机控制、音频中断恢复或真机后台续播。
- 尚未集成 sherpa-onnx 模型，也未评估 Apple fallback 的中英文音质、电量、速度和稳定性。代码接入不等于设备验收。
- EPUB 当前只有 Readium 阅读和定位能力，尚无统一句子提取，因此暂不显示逐句播放器。
