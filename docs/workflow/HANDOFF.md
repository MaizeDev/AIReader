# AIReader 交接状态

> 供新会话 / 断线重连后直接继续，无需回看长对话。

## 当前状态（2026-12-29）

- 目标：24 小时持续打磨，00:00 起算；禁止中途 commit / push；删除只能进废纸篓。
- 最近一次验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，57 项测试，0 失败。
- 工作区未提交：文档整理、朗读功能、语速/进度/预取。`scripts/evaluate_mac_tts.py` 已移入废纸篓。

## 本轮已完成

1. Fish Audio 朗读：`FishAudioClient`（`/apikey/self`、`/v1/tts`，默认 `s3-pro-free`）、`SpeechKeychain`、`SpeechSegmenter`、`SpeechReader`（播放/暂停/续播/预取/本地语速）。
2. 设置页：Scoped Key 配置 + 连接测试（显示 Scoped/Classic 与 `tts:write`）+ 语速 0.5x–2.0x（`@AppStorage("speech.rate")`）。
3. 阅读器：EPUB/TXT 整本朗读、PDF 当前页朗读、首次朗读数据流向确认、EPUB 文本按需提取、离开页面停止、分段进度显示。
4. 测试：`Tests/SpeechTests.swift`（分段、鉴权头、免费模型、错误码映射）。

## 下一步候选（未做）

- 音色选择（Fish Audio 公共 voice id）与设置项。
- 真机验收：音频播放、后台音频会话、Keychain 持久化、长文本分段续播。
- 朗读中断后的自动恢复（网络抖动重试）。

## 已知风险

- 免费模型 `s3-pro-free` 有 fair-use 限制，不建议用于超长整本书连续朗读。
- App 内尚未在真机验证实际播放；仅模拟器编译与单元测试通过。
- 免费模型不支持服务端 speed，语速为本地 `AVAudioPlayer.rate`。
- 当前会话上下文已超过免费模型约 60k 上限，继续长对话会再次触发 `free_request_too_large`；建议新开会话或使用付费模型继续。
