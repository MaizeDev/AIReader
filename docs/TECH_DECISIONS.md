# 技术决策记录（ADR 摘要）

状态说明：Proposed = 候选；Accepted = 已确认方向；Validated = 已在目标设备验证。

## ADR-001：iPhone 原生 SwiftUI
状态：Accepted（方向）
理由：目标是 iPhone 优先、后台音频和系统集成。采用 Swift 6、SwiftUI、iOS 26+。具体架构仍需通过 Phase 0 验证。

## ADR-002：双端架构
状态：Accepted
iPhone 负责阅读、进度、基础 TTS、音频缓存；Mac 负责可选的高质量 AI 计算。Mac 不可用不能影响核心阅读。

## ADR-003：本地 TTS 候选
状态：Proposed，待设备验证
优先评估 sherpa-onnx iOS 支持的中文/英文模型（包括 Kokoro、Matcha 等实际可获得的模型）及 Apple 系统 TTS fallback。不得预先承诺 Kokoro 中文质量或 iPhone 实时性能。

## ADR-004：Mac TTS 候选
状态：Proposed，待设备验证
优先评估 Qwen3-TTS 的官方实现及可维护的 Apple Silicon/MLX 运行路径。先测 0.6B 等较小配置，再决定模型。不能把第三方适配描述为官方支持。

## ADR-005：EPUB 解析
状态：Proposed（完成初步仓库与文档核查，待工程集成验证）
- 核查日期：2026-12-11。
- 当前稳定发布版：Readium Swift Toolkit 3.11.1；4.0.0 仍为 alpha，不用于首个验证工程。
- 仓库许可证：BSD 3-Clause。Readium 的传递依赖和可选适配器仍需分别核对许可证；不要把主仓库许可证当作所有依赖的许可证。
- Swift Package 声明最低 iOS 15.0，与本项目 iOS 26+ 目标兼容；该声明不是本项目目标系统版本的建议。
- 官方指南提供 `AssetRetriever` + `PublicationOpener` 打开出版物，并分别提供 Navigator 展示与 Publication 内容提取/搜索能力。文本提取能力存在，但是否能保留本项目所需的稳定段落/句子映射、章节定位及阅读器交互，必须通过最小工程和真实 EPUB 样本验证。
- 3.11.1 的内容提取指南明确标注该能力仍属 experimental 且实现不完整；验证阶段只把它作为候选 API，不将其视为生产可用承诺。
- 当前最小工程已成功编译并接入 Readium EPUB Navigator。内容提取 API 在 Swift 6 strict concurrency 下与主线程隔离产生编译错误；没有用 `@unchecked Sendable` 等方式绕过。当前先保留稳定的 EPUB 阅读/定位能力，EPUB 句子提取另行验证。
- 官方仓库列出 EPUB reflowable、fixed-layout 与 PDF 支持；本项目仍将 PDFKit 作为 PDF 阅读实现候选，避免在没有样本验证前扩大 Readium 的职责。
- 初步结论：进入最小工程集成验证时，以 3.11.1 固定版本评估 `ReadiumShared`、`ReadiumStreamer`（打开/提取）及需要时的 `ReadiumNavigator`（EPUB 显示）。不启用 DRM/LCP 或第三方网络服务；本项目不实现 DRM 绕过。
- 未验证：XcodeGen 工程集成、Swift 6 strict concurrency 实际告警、SwiftUI 嵌入成本、章节与句子位置映射、导入失败恢复及目标设备表现。

## ADR-006：网络连接
状态：Accepted（分阶段）
先使用 Tailscale；只有确有跨网络访问需求时再配置 Cloudflare Tunnel。隧道不是模型运行平台。

## ADR-007：句子 ID 与音频缓存
状态：Accepted
句子有稳定 ID。音频缓存键包括句子文本哈希、模型/版本、声音、语言、语速、情绪等参数。

## ADR-008：双语默认行为
状态：Accepted
双语默认关闭；开启后按原文句子与对应译文句子交替播放。翻译数据保留，不因关闭双语删除。

## ADR-009：Liquid Glass
状态：Accepted（设计原则）
遵循目标 iOS SDK 对应的 Apple HIG。玻璃材质主要用于导航和功能控件，不用于大面积阅读正文或无差别卡片装饰。
