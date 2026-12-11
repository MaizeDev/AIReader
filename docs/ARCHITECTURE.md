# 技术架构

## 1. 总体原则
采用 iPhone App + 可选 Mac AI 服务。iPhone 是产品主端；Mac 是增强型计算节点，不是阅读器运行的前提。

## 2. iPhone 分层
- Presentation：SwiftUI 页面与 Design System。
- Domain：Book、Chapter、Paragraph、Sentence、Character、Voice、Playback 等领域模型。
- Application：导入、阅读、播放、翻译、任务编排用例。
- Infrastructure：SwiftData、文件系统、PDFKit、Readium、音频引擎、网络客户端。
- Providers：TTSProvider、TranslationProvider、CharacterAnalysisProvider 等协议及实现。

建议协议：
- `TTSProvider`
- `BookImportProvider`
- `TranslationProvider`
- `CharacterAnalysisProvider`
- `AudioCache`
- `AIServiceClient`

具体实现不得泄漏到 View 层。

## 3. iPhone 技术候选
- Swift 6 / SwiftUI / iOS 26+
- SwiftData（需评估迁移与大文本存储；音频和原始书籍放文件系统）
- AVFoundation / AVAudioSession
- PDFKit
- Readium Swift Toolkit（EPUB，先验证版本、许可证、集成成本）
- Vision（扫描 PDF OCR）
- sherpa-onnx（本地 TTS 候选框架）
- Apple AVSpeechSynthesizer（fallback，不视为开源引擎）

**注意：框架支持某模型，不代表该模型在 iPhone 14 Pro 上可用或音质达标。**

## 4. Mac 服务
候选基线：
- Python 3.12+
- FastAPI + Pydantic
- SQLite（任务和元数据）
- 文件系统（书籍中间产物、音频）
- Qwen3-TTS（候选，必须实机验证）
- MLX/社区适配（仅在验证兼容性、维护状态、许可证后采用）
- 可替换的 LLM / 翻译 Provider

M1 Pro 16GB 限制：
- 不假设 35B 模型与 TTS 可以同时常驻。
- 优先单任务队列、按需加载和模型卸载。
- 先测量内存峰值、首包延迟、实时率、热量与长时间稳定性。
- Mac 睡眠或关机时，手机仍可用本地能力。

## 5. 网络
阶段 1：Tailscale 私有网络。
阶段 2（按需）：Cloudflare Tunnel + 强身份验证。
不依赖公网 IP，不开放家庭路由器入站端口。

安全：
- API Token 或设备身份认证。
- 默认只绑定 loopback；仅通过受控隧道暴露。
- 文件路径白名单，拒绝任意路径读取。
- 上传大小和并发限制。
- 不在日志记录全文。
- 不向第三方发送书籍，除非用户明确选择。

## 6. 数据流
导入 → 格式解析 → 统一出版物结构 → 章节/段落/句子切分 → 本地阅读/朗读。
可选 AI 流程：选定章节 → 翻译/人物分析任务 → 结果审核与保存 → TTS → 音频缓存 → iPhone 下载。

## 7. 关键故障原则
- Mac 不可达：本地阅读与本地 TTS 继续。
- TTS 模型加载失败：切换已验证 fallback，提示用户。
- 翻译失败：保留原文，不阻塞阅读。
- 人物分析不确定：标记待审核，不强行指定。
- 网络中断：任务状态可恢复，避免重复生成已完成音频。
