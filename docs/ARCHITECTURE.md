# 系统架构与技术决策

iPhone 独立完成导入、阅读和基础朗读。Mac 是规划中的可选计算节点。当前实现以 [工程配置](../project.yml) 和 [应用入口](../Sources/AIReaderApp.swift) 为准。下文以 `61d313c` 为代码基线，本地未提交功能单独标明。

## 从文件到播放

| 环节 | 入口与责任 |
| --- | --- |
| 导入 | `LibraryView+Import` 处理选择并展示最终报告。`BookBatchImporter` 按指纹去重，并发上限为 3，按选择顺序返回。`BookImportService` 复制文件、检查格式、提取元数据和封面。`BookImportCommitter` 隔离批次保存并处理失败清理，见 ADR-010。 |
| 解析 | `PlainTextDocumentService`、`PDFDocumentService`、`ReadiumPublicationService` 提取内容。`PublicationDocumentCacheService` 复用解析结果。`ProcessingTaskStore` 跟踪解析任务。 |
| 定位 | [PublicationDocument](../Sources/Domain/PublicationDocument.swift) → Chapter → Paragraph → Sentence。[DocumentIndex](../Sources/Domain/DocumentIndex.swift) 建立索引，连接阅读、目录、书签与朗读。 |
| 阅读 | [BookReaderView](../Sources/Presentation/BookReaderView.swift) 与 `Presentation/BookReader/` 下的扩展组织加载、排版、定位、进度和控制层。视图中已有的保存与任务编排逻辑随对应修复逐步移入服务。 |
| 播放 | [ReadingPlaybackController](../Sources/Services/ReadingPlaybackController.swift) 负责队列、缓存命中、音频会话和系统控制。[TTSProvider](../Sources/Services/TTSProvider.swift) 接入 Apple 系统合成。离开阅读页可继续播放，续听独立于阅读位置，见 ADR-012。 |

上述文件分布在 `Sources/Domain`、`Sources/Services`、`Sources/Presentation`。新增能力沿用现有边界，翻译、人物分析和远端客户端按需引入协议。

### 来源与句子身份

- TXT 用段落和 UTF-16 偏移定位，排版变化后根据文本锚点重新分页。
- PDFKit 以从 0 开始的页索引定位，界面页码从 1 开始。无文本页可以阅读，无法靠文本抽取朗读。精确文本块高亮和扫描件 OCR 仍需验证。
- EPUB 由 Readium 打开，Navigator 展示，Locator JSON 保存位置。positions 表示出版物位置，不能直接解释为物理页。内容提取仍有实验性限制，定位不足时退回章节或位置跟随。
- [切句服务](../Sources/Services/SentenceSegmentationService.swift) 使用 `NLTokenizer`。句子身份包含书籍、章节、来源定位、段落与句子序号及规范化文本等信息。当前切句版本为 2。跨版本重切句可能改变 ID，变更前需设计基于原始锚点的映射和旧数据测试。

## 持久化边界

| 位置 | 当前数据与恢复行为 |
| --- | --- |
| SwiftData | `Book` 保存书目与文件引用，`ShelfGroup` 保存分组，`ReadingBookmark` 保存书签，`ReadingProgress` 每书一条，`ProcessingTask` 记录任务状态、进度、尝试次数和错误。`ListeningProgress` 单独保存上次听到的句子和来源位置。 |
| `Application Support/Books` | 导入的书籍副本与封面。原始来源由用户持有。`ReaderHighlightStore` 另存 `<bookID>.highlights.json`，采用原子写入。用户标注不可按缓存清除。 |
| `Caches/ParsedDocuments` | 可重建的二进制 plist，结合版本、文件大小与修改时间判断有效性。 |
| `Caches/SentenceAudio` | CAF 与 JSON 元数据，已有读取、写入接口、淘汰与损坏回退。当前生产播放链路没有写入调用。需明确可淘汰缓存与用户选择离线保留的下载之间的边界。 |
| 用户偏好 | 阅读外观、语速和选声等轻量设置，具体键以源码为准。 |

**后续数据模型。** 译文按句子、目标语言和模型区分，保留状态与人工编辑来源。人物档案保存别名、声音配置和锁定状态。对白归属允许说话人为空，保留情绪、置信度、来源和审核状态。声音配置关联引擎、语言、参数与试听。音频资产记录句子、缓存键、文件引用、格式与时长。大型内容放文件系统，数据库保留引用。人工修改不得被重新分析覆盖。

## 技术决策记录

保留原 ADR 编号供代码和历史提交引用。已采纳表示工程方向，设备验证结论单独记录在 [工作日志](workflow/LOG.md) 和 [TTS 评估](TTS_EVALUATION.md)。

| 编号 | 状态 | 选择与依据 |
| --- | --- | --- |
| ADR-001 | 已采纳 | Swift 6、SwiftUI 与 iOS 原生框架便于整合后台音频和系统交互。工程由 XcodeGen 生成。 |
| ADR-002 | 已采纳 | iPhone 独立运行。Mac 增强计算可断开，本地阅读和朗读继续。 |
| ADR-003 | 候选 | Apple 系统语音已接入。评估 sherpa-onnx 的 Kokoro、Matcha/VITS 等可获得模型。中英文分别选型，是否共用模型待听测。 |
| ADR-004 | 候选 | Mac 先测 Qwen3-TTS 0.6B。社区 MLX 适配与官方实现分开评估，默认模型、进程隔离和调度待定。 |
| ADR-005 | 已接入 | EPUB 锁定 Readium Swift Toolkit 3.11.1，使用 Shared、Streamer、Navigator。2026-12-11 核查主库为 BSD 3-Clause，传递依赖和可选适配器需分别核查。不启用 LCP。固定版、长书提取、覆盖率与句级精度待实测。PDF 继续使用 PDFKit。 |
| ADR-006 | 已采纳 | 先验证 Tailscale 私网。确有跨网需求再评估 Cloudflare Tunnel 和强认证，不开放家庭路由器入站端口。 |
| ADR-007 | 已采纳 | 稳定句子 ID 关联原文、翻译、人物和播放。[音频键](../Sources/Domain/AudioCacheKey.swift) 应包含实际合成文本哈希、引擎或模型及版本、声音 ID、语言、语速和其他影响输出的参数。长期下载格式待测。 |
| ADR-008 | 已采纳 | 双语默认关闭，开启后逐句交替，关闭保留译文。 |
| ADR-009 | 已采纳 | Liquid Glass 用于导航和功能控件，正文与列表保持清晰稳定，见 [UI 指南](UI_GUIDELINES.md)。 |
| ADR-010 | 已接入 | [批量导入](../Sources/Services/BookImportCommitter.swift) 在同一容器的独立 `ModelContext` 中一次保存，成功后才计入书架。失败只回滚本批，按 UUID 文件名清理 `Books` 内未被引用的副本和封面。`UserDefaults` 的 `library.pendingImportCleanup` 仅保存待清理文件名，下次非空导入重新检查数据库引用并重试。 |
| ADR-011 | 已接入 | 进度写入使用每书独立且关闭自动保存的上下文，保留待写位置直到显式保存成功。书签使用每次操作独立的上下文，按书和位置防止重复添加，按书和书签 ID 删除。两者均不提交或回滚共享上下文。 |
| ADR-012 | 已接入 | 按书分开阅读与听书。播放器每次开始一句时存句子 ID、来源和 UTF-16 偏移，旧库不推断听书记录。播放详情优先续听，阅读页显式起播才跟随，手动导航后保留阅读位置。 |
| ADR-013 | 已接入 | [移除书籍](../Sources/Services/BookStorage.swift)使用独立上下文，先在单一数据库旁原子记录待清理项，再保存删除；失败或中断重试时按数据库和待保存引用复查，只清理本地副本、封面、本书解析结果与高亮，不删共享音频。后台编码完成后，解析缓存仅在书籍和文件仍匹配时与删除串行发布。 |

## Mac 服务与 API 草案

Phase 4 才实施。候选为 Python 3.12+、FastAPI、Pydantic、SQLite 和文件存储。M1 Pro 16 GB 优先单任务队列、按需加载与卸载。先测内存、首包、实时率、热量和长时稳定性，再决定 TTS 与 LLM 能否并行。

用户选择章节并确认数据流向后，客户端提交任务、查询状态、审核结果并下载音频。断线重连复用任务，避免重复合成。默认只绑定 loopback，经受控通道访问。使用令牌或设备身份认证，文件路径限制在允许的目录内。以下契约尚未冻结。

### 基础
- `GET /api/v1/health`
- `GET /api/v1/capabilities`

### 书籍与任务
- `POST /api/v1/books` 按需上传待分析内容，默认不上传整本书。
- `POST /api/v1/books/{book_id}/chapters/{chapter_id}/translate`
- `POST /api/v1/books/{book_id}/chapters/{chapter_id}/analyze-characters`
- `GET /api/v1/tasks/{task_id}`
- `POST /api/v1/tasks/{task_id}/cancel`

### 人物
- `GET /api/v1/books/{book_id}/characters`
- `PATCH /api/v1/characters/{character_id}`

### TTS
- `POST /api/v1/tts/jobs`
- `GET /api/v1/audio/{audio_id}`
- `GET /api/v1/voices`

### 任务响应
任务响应包含 task_id、status（queued/running/succeeded/failed/cancelled）、progress、created_at、updated_at 和失败时的 error。

### 安全
- 所有非健康检查端点都需认证。
- 请求体大小、并发和超时受限。
- 禁止客户端传入任意文件系统路径。
- 使用短期音频下载 URL 或认证下载端点。
- 不记录完整书籍文本、翻译全文或音频数据到普通日志。
- API 版本化，避免破坏旧客户端。
