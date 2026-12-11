# 待决策事项

以下问题必须通过 Phase 0 证据解决，不允许凭假设冻结：
1. iPhone 默认中文 TTS：Kokoro、Matcha 或其他模型？
2. iPhone 英文 TTS：是否与中文使用同一模型？
3. sherpa-onnx 当前 iOS 集成方式、模型格式和许可证是否满足要求？
4. Mac 是否能在 M1 Pro 16GB 上稳定运行 Qwen3-TTS 0.6B？
5. Mac TTS 是否需要独立服务进程，如何与 LLM 任务调度？
6. EPUB 解析采用 Readium 的哪一层 API？
7. PDF 阅读与朗读如何准确映射页面、文本块和句子？
8. 句子分割与重新分割后的稳定 ID 映射策略？
9. 音频缓存默认使用 WAV、FLAC 还是 AAC？
10. Mac 端是否需要 Cloudflare Tunnel？默认先用 Tailscale。
