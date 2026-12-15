# 工作日志

## 2026-12-12 — 迷你播放条重做与 Apple Music 风格播放详情页

用户先把「现在的 player bar 太抽象、完全是个 BUG」当成主线，又给了两个 Apple Music 底部播放条参考工程（`AppleMusicBottombarSwiftUI`、`Apple Music Player Bottom Bar Transiltion`），要求点播放条能进播放详情页。

## 迷你播放条（`9b5baaf`）
- `ReadingPlayerBar` 重写为 Apple Music 结构：1:1 封面缩略图 + 书名/章节两行 + 右侧播放/暂停与下一句，整条可点即展开详情，只有两个按钮拦截自己的点击。
- 新增 `BookCoverThumbnail`（`BookCoverArtwork.swift`）：固定 1:1 裁切，无封面时用占位色加小书本图标，并给 `BookCoverArtwork` 加 `showsFormatBadge`，避免小尺寸下角标盖住封面。
- 夜间阅读时播放条跟随深色外观（`ReaderTheme.chromeColorScheme`），暖黄固定浅色，纸白跟随系统；降低透明度时仍用实色胶囊。

## 播放详情页（新增 `PlaybackDetailView.swift`）
- 从播放条用 `fullScreenCover` 打开，配 `.navigationTransition(.zoom)` + `matchedTransitionSource`，对齐 Apple Music 的展开过渡。
- 整页固定深色外观，背景取封面平均色做自上而下渐变（新增 `CoverColorSampler`），再压一层暗色与顶部暗角保证白字对比度；无封面时同一渐变兼作占位封面底。
- 内容：大封面（播放/暂停时 0.92↔1.0 缩放，减少动态效果时不动画）、书名 + 作者、当前句预览、进度胶囊 + 章节与「第 x / y 句」、上一句/播放/下一句、语速滑块、按语言的声音菜单。
- 顶部抓手可下拉关闭（超过 120pt 或预测位移超过 240pt），左上角另有 chevron 关闭按钮，两者都有 VoiceOver 标签。
- `DocumentIndex` 增加 `chapterTitle(for:)`，播放条与播放详情页共用章节标题；`ReadingPlaybackController.currentIndex` 改为 `@Published` 供页面观察。

## 语言识别修复（`2877dc4`）
- 截图暴露的真 bug：中文书里出现匈牙利语声音（Tünde），因为语言是逐句识别，短标题会被判错。
- 改为先算整本书主导语言，段落短于 20 字符时沿用它，长段落才重新识别。
- `Sentence.segmentationVersion` 升到 2，旧缓存自动失效。新增 `SentenceLanguageTests`（5 项）。

## 验证
- `./scripts/verify.sh`：构建成功，80 项单元测试全部通过（新增 `SentenceLanguageTests` 5 项、`CoverColorSamplerTests` 4 项）。
- 模拟器（iPhone 17 Pro Max / iOS 26.5）截图确认：TXT 示例书与带橙色封面的 EPUB 在纸白、夜间主题下的迷你播放条，播放详情页一屏放下全部控件，橙色封面取色渐变下白字清晰。
- 未验证：iPhone 14 Pro 实机观感；zoom 过渡与下拉关闭的实际动画（本机无 idb，无法点击）；播放态封面缩放；Dynamic Type 放大后的滚动表现；iPad 分栏下的封面宽度。

## 2026-12-12 — 朗读声音选择与语速记忆
- 按路线图 Phase 2 的「模型管理」方向做了第一步：把系统 TTS 的声音变成可选择、可持久化的设置，为后续接入开源引擎留出同一套偏好模型。
- 新增 `Sources/Domain/SpeechSettings.swift`：`SpeechRate`（0.4–0.7 收敛到 0.05 档位、倍速标签）、`SpeechVoice`/`SpeechVoiceQuality` 值模型、`SpeechVoiceCatalog`（按语言筛选、同一 identifier 去重、音质降序）、`SpeechLanguage`（语言前缀归一与展示名）、`SpeechPreferences` 与 `SpeechPreferencesStore`（UserDefaults 持久化）。
- 新增 `Sources/Services/SystemSpeechVoiceService.swift`：把非 Sendable 的 `AVSpeechSynthesisVoice` 一次性转成值模型，避免跨隔离域传递。
- `TTSRequest` 增加 `voiceIdentifier`；`AppleSystemTTSProvider` 优先使用选中声音，声音已被系统删除时退回语言默认声音，语速走 `SpeechRate.clamped`。
- `ReadingPlaybackController` 记住语速与每种语言的选中声音；保存的声音失效时自动退回该语言最高音质；声音列表未扫描时仍使用保存的 identifier。`BookReaderView` 在进入阅读页时扫描一次系统声音。
- `ReadingPlayerBar` 展开面板改为一个玻璃胶囊：速度滑块 + 分隔线 + 声音菜单（只列本书实际出现且系统有声音的语言）；新增 DEBUG 启动参数 `-AIReaderExpandPlayer`，便于没有 UI 自动化后端时截取展开态。
- 验证：`./scripts/verify.sh` 构建成功；单元测试 71 项通过（新增 17 项，覆盖语速收敛、语言前缀、声音排序去重、失效声音回退、偏好持久化与朗读请求参数）。模拟器（iPhone 17 Pro Max / iOS 26.5）截图确认展开面板在纸白与夜间主题下布局正常、声音菜单显示系统声音 "Meijia"。未在 iPhone 14 Pro 检查观感，也未听评不同声音的实际音质。

## 2026-12-12 — 开发顺序与技术决策状态校准
- 按既定路线图确认当前尚未越过 iPhone 14 Pro 实机验收关口；真实 EPUB/PDF/TXT 阅读、朗读、锁屏/耳机、外观与可访问性，以及 Qwen3-TTS 听评和持续运行测试仍待实际设备验证。
- 校准 `PROGRESS.md`：分支当前与 `origin/main` 同步；54 项测试是最近一次提交记录中的结果，上轮沙箱复跑未完成。
- 校准 ADR-005：Readium 已用于 EPUB Navigator、文本提取、句子模型和 Locator 联动，决策从“待工程集成”更新为“已接入实现、待目标设备和真实书籍验收”。记录 experimental API 的实际覆盖与定位风险。
- 未新增产品功能。进入模型管理、双语或 Mac 服务前仍按路线图完成现有设备验收。

## 2026-12-12 — 书架筛选排序完成与开发状态核对
- 检查 `git status`、分支历史及工作区后，确认没有中断中的未提交功能代码；最近完成的功能是 `523c63b` 书架格式筛选与排序。
- 该功能新增 EPUB/PDF/TXT 筛选、最近阅读/最近导入/书名/作者排序、搜索与展示名兼容，并持久化选项；新增 9 个单元测试。提交记录注明 `./scripts/verify.sh` 构建通过、54 项测试通过。
- 校正 `PROGRESS.md` 中待推送提交数、测试数和已实现书架能力。当前 `main` 比 `origin/main` 超前 18 个提交。
- 本轮尝试 `./scripts/verify.sh` 未能完成：Xcode/SwiftPM 缓存路径访问被沙箱拒绝，CoreSimulator 服务连接也失败，故本轮没有新的构建或测试结果。`xcodegen generate` 产生的工程文件差异已撤销。
- 下一步仍受真实设备验收约束：iPhone 14 Pro 上验证三种格式、播放/锁屏/耳机、外观与无障碍表现，并完成人耳听评。模拟器不能替代该验收。

## 2026-12-11 — 项目规格初始化
- 建立 AIReader 产品定位与核心需求。
- 确认 EPUB、PDF、TXT。
- 确认双语默认关闭，开启后原文句子与英文译文交替。
- 确认 iPhone 本地 TTS + Mac 可选 AI 服务的混合路线。
- 确认开源优先，但必须以目标设备测试结果决定模型。
- 确认 SwiftUI / Swift 6 / iOS 26+ 和克制使用 Liquid Glass。
- 当前没有生产代码；下一步进入 Phase 0 技术验证。

## 2026-12-11 — Readium Swift Toolkit 初步核查
- 查阅 Readium 官方仓库、3.11.1 的 Swift Package 声明与 LICENSE、官方入门/内容提取指南。
- 记录稳定版 3.11.1、BSD 3-Clause、最低 iOS 15.0，以及 Publication 打开、内容提取/搜索、Navigator 的职责；4.0.0 仍是 alpha，暂不纳入验证基线。
- 更新 ADR-005：Readium 仅通过最小工程验证后才定案；稳定句子定位、Swift 6 集成、阅读器嵌入和真实设备表现均未验证。
- 环境检查：Xcode 27.2、Swift 6.4.2 可用；XcodeGen 未安装。仓库无生产源码/测试，远端 `origin` 没有 `main` 分支可供核对。

## 2026-12-11 — 原生工程与书架导入入口
- 安装 XcodeGen 2.49.1；创建 Swift 6 / iOS 26 XcodeGen 工程并固定 Readium 3.11.1。
- 创建 SwiftData 书籍元数据模型与书架空状态/封面网格；接入 Files 导入 EPUB、PDF、TXT 并将源文件复制到应用私有 Application Support 目录，PDF 读取可用元数据和页数。
- 明确本阶段尚未完成格式文本提取、章节/句子模型、阅读器、音频、实机验证。
- 根据官方文档补记：Readium 3.11.1 内容提取能力标注为实验性且实现不完整；后续需要通过真实样本验证，不能预先依赖其达到生产级句子映射要求。
- 验证结果：`./scripts/verify.sh` 首次解析固定版本依赖后，iOS Simulator `BUILD SUCCEEDED`。iOS 27.2 iPhone 18 Pro 模拟器启动后显示书架空状态；仅为模拟器编译与首屏检查，不是 iPhone 14 Pro 实机验证，也未实测文件导入交互。

## 2026-12-11 — 三种格式基础阅读与进度模型
- 新增 TXT 原生段落阅读、PDFKit 连续页面阅读、Readium EPUB Navigator 阅读路径。
- 增加独立 `ReadingProgress`，保存 EPUB Locator、PDF 页码、TXT 段落及当前句子/章节引用。
- 增加统一出版物/章节/段落/句子值模型；TXT 与 PDF 文本解析生成稳定句子 UUID、语言代码和 UTF-16 文本范围。
- EPUB 当前保存和恢复 Readium Locator；内容提取仍未实现。Readium 3.11.1 的 Content API 被标注为实验性，且其非 Sendable 内容对象无法安全跨 Swift 6 隔离边界调用，故不通过不安全并发标注强行接入。
- 验证：`./scripts/verify.sh` 构建 iOS Simulator 成功；安装并启动后再次检查书架首屏。没有测试文件导入、内容排版、进度恢复或实机表现。

## 2026-12-11 — 离线逐句朗读基础
- 新增 `TTSProvider` 协议与 Apple `AVSpeechSynthesizer` 系统 fallback；TXT/PDF 有可连续播放的句子队列、暂停/继续、上一句/下一句和语速滑块。
- 当前句子在 TXT 阅读正文中高亮，朗读句子和进度模型共用稳定 Sentence ID。
- 配置 `.spokenAudio` AVAudioSession 与 XcodeGen Info.plist 中的 `UIBackgroundModes = [audio]`，为后台朗读提供系统配置。
- 验证：`./scripts/verify.sh` 构建通过；检查构建产物 Info.plist 确认 UIBackgroundModes 包含 audio。尚未实测语音输出、锁屏、耳机、音频中断或真实设备音质。

## 2026-12-11 — EPUB 书目信息与封面
- 导入 EPUB 时使用 Readium 打开本地出版物，读取标题和作者，并尝试取得封面图；封面副本保存在应用 Books 目录，SwiftData 记录文件名。
- 书架优先显示真实封面；无封面时显示生成式纯色封面。其他格式仍沿用现有元数据提取。
- 验证：`./scripts/verify.sh` 构建通过。尚未使用真实 EPUB 样本检查封面兼容性或导入失败清理。

## 2026-12-11 — 书架搜索
- 添加书名和作者搜索，匹配使用系统本地化标准规则；无匹配结果时显示系统搜索空状态。
- 验证：`./scripts/verify.sh` 构建通过。搜索行为仍需在设备上与真实图书数据检查。

## 2026-12-11 — TXT 阅读设置
- 阅读页加入跟随系统动态字体的字号比例，以及可保存的行距和纸白/暖黄/夜间底色选项。
- 设置目前应用于 TXT 阅读排版；PDF 保持原始页面呈现，EPUB 样式仍由 Readium Navigator 管理。
- 验证：`./scripts/verify.sh` 构建通过；尚未完成无障碍字体尺寸和夜间阅读的实机视觉检查。

## 2026-12-11 — 统一书籍封面展示
- 新增共用封面视图，书架和详情页都优先读取导入的 EPUB 封面，叠加渐变以保持标题可读；没有图片时回退到项目配色。
- 验证：`./scripts/verify.sh` 构建通过。不同封面比例与文字对比仍需真实书籍样本视觉检查。

## 2026-12-11 — 导入失败清理
- EPUB 解析或封面写入失败时，移除本次导入复制到 Books 目录的书籍和封面临时文件，避免产生无法管理的孤立文件。
- 验证：`./scripts/verify.sh` 构建通过；失败路径仍需真实损坏 EPUB 样本验证。

## 2026-12-11 — 朗读速度标签
- 将 AVSpeechSynthesizer 内部速率对应的误导性“倍速”改为慢/标准/较快/快，并同步 VoiceOver 当前值。
- 验证：`./scripts/verify.sh` 构建通过。真实语音速度感受仍需 iPhone 实机评估。

## 2026-12-11 — 最近阅读排序
- 书架及搜索结果按最近打开时间排序；从未打开的书按导入时间参与排序。
- 验证：`./scripts/verify.sh` 构建通过。排序需在多本真实图书间实测。

## 2026-12-11 — 跨格式阅读书签
- 新增 SwiftData 阅读书签，保存 TXT 段落/摘录、PDF 页码或 EPUB Locator；阅读页可添加书签并从书签列表跳回。
- 验证：`./scripts/verify.sh` 构建通过。不同内容格式的跳转与重启后持久化仍需用真实书籍验证。

## 2026-12-11 — EPUB 阅读外观设置
- 将已保存的字号比例与纸白/暖黄/夜间主题应用到 Readium EPUB Navigator，打开 EPUB 时初始化偏好，交互调整时立即更新。
- 验证：`./scripts/verify.sh` 构建通过；效果仍需使用不同排版的 EPUB 在设备上检查。

## 2026-12-11 — 常见中文 TXT 编码
- TXT 解析增加 UTF-8/UTF-16 BOM 识别、无 BOM UTF-16 空字节启发，以及 GB18030、Big5、Shift-JIS 回退解码。
- 验证：`./scripts/verify.sh` 构建通过；不同来源编码仍需以真实文件样本验收。

## 2026-12-11 — TXT 章节目录
- 识别常见中文“第X章/节/回/卷/部/篇”、英文 Chapter/Part/Book 标题以及序章/后记等独立标题，生成章节模型。
- TXT 阅读页新增目录表单，点选章节后跳转到该章节开头。
- 验证：`./scripts/verify.sh` 构建通过；章节规则需用多来源 TXT 样本校验误判率。

## 2026-12-11 — 本地移除书籍
- 书架长按书籍可发起移除，必须经过系统确认；确认后删除书籍记录、阅读进度、书签及应用沙盒中的书籍/封面文件。
- 先保存 SwiftData 变更，再清理沙盒文件；数据保存失败时回滚模型上下文。
- 验证：`./scripts/verify.sh` 构建通过；移除确认、SwiftData 级联清理与文件清理尚需设备交互验收。

## 2026-12-11 — M1 Pro Qwen3-TTS 初步实测
- 在目标 MacBook Pro M1 Pro / 16 GB 上安装 MLX 0.32.5 + MLX-Audio 0.6.10，并使用 Qwen3-TTS 0.6B CustomVoice 8-bit 生成中、英、对白和混排 WAV。
- 四段音频均为 24 kHz，RTF 0.562–0.749；暖缓存加载 5.231 秒，MLX 峰值内存 5.662 GiB。完整记录和限制见 `docs/TTS_EVALUATION.md`。
- 新增 `scripts/evaluate_mac_tts.py` 以复现实验；环境、缓存、权重和音频均在被忽略的 `build/` 内，未加入版本控制。
- 尚未人工听评音质、长文稳定性、热量或电池影响，不冻结默认引擎。

# 2026-12-11 — iPhone 14 Pro 首次安装启动
- 用户在 Xcode 中选择 Personal Team 并登录 Apple ID；通过 Wi‑Fi 连接的 iPhone 14 Pro 显示为在线。
- Xcode 运行 AIReader 成功并报告 “Finished running AIReader”；用户确认已在 iPhone 上打开 App。
- 这只验证了安装与启动，不代表书籍导入、界面质量或 TTS 已实机验收。下一步由用户检查书架，并用真实 TXT/PDF 验证朗读和后台行为。
- Xcode 曾在生成的项目文件写入本机 DEVELOPMENT_TEAM；后续 XcodeGen 重建工程时已清除该机器专属值，没有提交个人团队 ID。

# 2026-12-11 — 系统音频中断恢复
- Apple 系统 TTS 收到 AVAudioSession 中断时暂停当前句并同步播放器状态；中断结束且系统允许恢复时继续朗读，否则保持暂停。
- 系统通知只将原始数值传递到主线程处理，避免 Swift 6 并发隔离违规。
- 验证：`./scripts/verify.sh` 成功构建 iOS Simulator。来电、Siri 与其他音频会话打断仍需 iPhone 实机触发验收。

# 2026-12-11 — 锁屏和耳机朗读控制
- 接入系统 Now Playing 信息，锁屏显示书名/作者；添加播放、暂停、上一句、下一句媒体命令。
- 离开阅读页时停止朗读、撤销命令并清理 Now Playing 状态，避免残留控制目标。
- 验证：`./scripts/verify.sh` 成功构建 iOS Simulator；锁屏、耳机按键和控制中心操作仍需在 iPhone 14 Pro 实测。

# 2026-12-11 — PDF 阅读与原生 TTS 闪退诊断
- 用户报告第二本 PDF 导入后退出；首次打开空白，之后可加载，但原生系统 TTS 播放数秒后退出。通过 `devicectl` 从 iPhone 14 Pro 取得两份崩溃报告，均为 `SIGABRT`，栈包含 SwiftData/CoreData 查询路径（`NSSQLGenerator`）；SQLite 完整性检查通过，未见内存耗尽证据。
- 代码检查发现阅读页查询书签模型 `ReadingBookmark`，但应用 `ModelContainer` 仅注册 `Book` 与 `ReadingProgress`。将书签模型加入容器；阅读进度更新改为合并写入（最长 4 秒写一次），并在后台、页面退出和添加书签前刷新待保存状态。
- PDF 当前页仍即时更新于视图状态，持久化节流期间不会把 PDF 页面跳回旧进度。修正两个无效 SF Symbol 名称，并移除无相应媒体遥控 entitlement 的 playbackState 写入。
- `./scripts/verify.sh` 在最新代码上成功完成 iOS Simulator 构建；Xcode 已重新启动已连接的 iPhone 14 Pro 上的 AIReader 进程。上述问题原因是基于崩溃栈和代码不一致提出的强线索，需用户用已有 PDF 和系统 TTS 实机复测确认；未声称已通过稳定性验证。

# 2026-12-11 — PDF 实机复测结果
- 用户用修复版复测后确认 PDF 阅读和本地原生 TTS 已不再闪退或崩溃。

# 2026-12-11 — EPUB 原文逐句朗读
- Readium 3.11.1 EPUB Content API 提取文本元素，按阅读顺序资源构造内部章节/段落/句子模型，复用 Apple 系统 TTS 队列；为每句保存含选中文本上下文的 Readium Locator，朗读时请求 Navigator 跳转到句子位置。
- 读取 Readium 非 Sendable 对象的过程留在独立任务中，只返回 Sendable 内部文档模型，避免用不安全并发标注规避 Swift 6 检查。
- 提取失败或 EPUB 没有文本时仍显示原生阅读器，并提示朗读不可用。该 Content API 在 Readium 文档中标注为 experimental，实际 EPUB 的文本覆盖、句子跳转准确度和长书耗时仍需 iPhone 14 Pro 实机验收。
- 验证：`./scripts/verify.sh` 成功完成 iOS Simulator 构建；Xcode 已将新构建安装并启动于已连接的 iPhone 14 Pro，设备进程可见。无真实 EPUB 样本的自动集成验收，也未声称 EPUB 朗读已实机验证。
- 用户说明这是 Xcode 重装后首次启动 App 时，进入书架前黑屏约 3–5 秒；强退后再次启动立即进入书架。与 EPUB 抽取无关；安装后首次启动/SwiftData 初始化是可能原因但尚未用 Instruments 验证。

# 2026-12-11 — UI 与性能审查修复（第一轮）

按用户给出的问题清单，优先修「改动小、观感提升最大」的项，并按主题拆成独立 commit。

## 设计 tokens 与硬编码清理（22638bd）
- 新增 `Sources/Presentation/DesignSystem/`：`Palette`（含 `ReaderTheme`）、`Spacing`、`Radius`、`Typography`。
- 删除 `AIReaderPalette`，全项目不再有 `Color(red:` 硬编码；强调色统一走 `Palette.accent` / `ReaderTheme.accent`，并由外层 `.tint` 下发。
- 新增 `BookStorage`、`BookDisplayMetadata`、`BookCoverService` 三个小服务。
- 详情页改为读真实 `ReadingProgress`：有进度显示「继续阅读 · 第 X / N 页」，否则「开始阅读」。

## 性能与分段（7703e5d）
- 新增 `DocumentIndex`：解析完成后一次建立 `[sentenceID: (chapter, paragraph)]`、扁平段落数组、PDF 首页句索引、章节段落区间，阅读页不再在 `ForEach` 里 `flatMap` 整本书。
- TXT 分段按排版自适应：正文行普遍以句末标点收尾时视为「一行一段」，空行只作视觉间隔；否则按空行分段、段内合并。中文之间不再插空格。
- PDF 先把视觉行合并成段落（含英文断词连字符处理），再切句，朗读不再在行尾断破。
- 编码识别改为多候选打分，GB18030 不再抢在 Big5/Shift-JIS 前面吞掉正确结果。
- EPUB 抽取预建 `href → 阅读顺序下标` 字典；句子 locator 不再内嵌前后各 50 字上下文。
- 解析缓存迁到 `Caches`（不进 iCloud 备份），缓存版本号与 `Sentence.segmentationVersion` 绑定。

## 单元测试与 verify.sh（f7c814e）
- 新增 `Tests/`：TXT 分段、PDF 分段、编码识别、书名/作者清理、`DocumentIndex`、`TextLineJoiner`、`SourceLocator`。
- `project.yml` 增加 `AIReaderTests` 目标与 scheme 的 test action；`scripts/verify.sh` 改为先构建、再跑测试。
- 修正空行分段启发式：短文本下绝对条数阈值失效，改用正文行句末标点占比。

## 阅读页、播放条与封面（4762aeb）
- 封面：有图时只显示封面和右下角格式角标；无图占位卡不再写书名，标题在卡片外只出现一次。
- 播放条：改为悬浮玻璃胶囊（`GlassEffectContainer` + `.glassEffect` + `.glass`/`.glassProminent`），左右留边距，默认单行，倍速芯片点开才展开滑块，滑块两端有慢/快图标，数值显示 `1.0x`。
- 阅读页：顶部/底部 `scrollEdgeEffectStyle`；PDF 页面留边距并跟随阅读主题底色。
- PDF 朗读：`onSentenceChange` 里翻页跟随并用 `PDFAnnotation` 高亮当前句。
- EPUB 朗读：只在目标句不在可见区域时才跳转，用户手动翻页不再被每句拉回；并用 Readium `Decoration` 高亮当前句。
- 提示条不再是常驻 `regularMaterial` 矩形。

## 工具栏图标（38b0ba2）
- 书签列表改用 `bookmark.square`，添加书签保持 `bookmark` / `bookmark.fill` 状态切换，两者之间插入 `ToolbarSpacer` 分组。

## PDF 页面布局（281f1ed）
- 新增 `PDFContainerView` 在 `layoutSubviews` 后回调重算缩放，解决 `makeUIView` 时 `bounds` 为 0 导致的比例错误。
- 只通过 `pageBreakMargins` 控制留白，不再叠加 `contentInset`（叠加会让页面右侧被裁切）。
- PDF 导入时渲染第一页作为缩略封面。

## 补充测试（fc74207）
- EPUB 锚点按 href 排序、跳过不可解析 locator、越界位置回落最后一句、非 EPUB 格式不建锚点。
- 播放器速率换算为 `1.0x` / `1.2x`，并夹在 0.4–0.7 系统速率区间。

## 验证
- `./scripts/verify.sh`：构建 iOS Simulator 成功，41 个单元测试全部通过。
- 在 iPhone 17 Pro Max / iOS 26.5 模拟器上用 DEBUG 启动参数（`-AIReaderImportSample` / `-AIReaderOpenReader` / `-AIReaderEnterBook`）跑通 TXT、PDF、EPUB 三种格式的导入与阅读页，并截图确认：书架标题只出现一次、格式角标正常、TXT 分段正确、播放条单行悬浮、EPUB 与 PDF 顶部无大片空白、PDF 页面有左右边距。
- 未在 iPhone 14 Pro 实机验收；模拟器截图不能替代真机视觉与朗读检查。EPUB 高亮精度、PDF 扫描件与复杂版面仍未验证。

# 2026-12-12 — 审查修复第二轮（去重、进度持久化、无障碍、行距）

## 导入去重（2cdaa4）
- 新增 `BookFingerprint`：SHA-256 分块读取，1 MiB 一块，大文件不会整块进内存。
- `Book` 增加可选 `contentFingerprint`，旧记录为 nil 不受影响。
- 导入前先算指纹；命中原有记录时删除本次刚复制的书籍/封面文件，不插入新记录。
- 只有全部被跳过时才提示，正常导入保持安静。
- 新增 4 个指纹测试（同内容同指纹、异内容异指纹、64 位十六进制、2 MiB 大文件分块）。
- 模拟器实测：同一 EPUB 连续导入两次，书架只有一条记录。

## 进度持久化（13ddb4c）
- `flushProgressSave` 改为显式 `modelContext.save()`。此前只改内存属性、依赖 SwiftData 自动保存，4 秒节流内退出会丢掉最后位置。
- `scenePhase` 在 `.inactive` 时也保存，覆盖来电、控制中心、系统直接挂起。
- 保存失败时底部提示一次，不打断阅读。
- 模拟器实测：`default.store` 中进度行 `Z_OPT=1`，确认已落盘。

## 无障碍（225257b）
- 减少动态效果时播放条展开/收起不加动画。
- 降低透明度开启时，速度行用实色胶囊代替 `glassEffect`。
- 新增 DEBUG 参数 `-AIReaderTheme`，用于截图检查纸白/暖黄/夜间。
- 模拟器已检查暖黄与夜间：工具栏、正文、播放条对比度正常，播放条不再是固定浅灰。

## 底部避让（ef04b08）
- 播放条撑满宽度并补上底部内边距，使 `safeAreaInset` 高度与实际渲染一致。
- 正文底部再加 12pt 缓冲。
- 模拟器实测：长 TXT（10 章 × 20 段）滚到末尾，最后一段完整显示在播放条上方。
- 附带确认：`LazyVStack` 加了 `.scrollTargetLayout()` 后，`scrollPosition(id:)` 的跳转确实生效（滚到末尾段成功）。

## 行距统一（1634184）
- EPUB 阅读设置菜单补上行距滑块，与 TXT 共用 `reader.lineSpacing`。
- TXT 的 4…20pt 线性映射到 Readium 的 1.1…2.0 倍行高。
- 打开 EPUB 时把行高随字号、主题一起提交给 Navigator。

## 验证
- `./scripts/verify.sh`：构建成功，45 个单元测试全部通过。
- 模拟器（iPhone 17 Pro Max / iOS 26.5）逐项截图确认书架、详情、TXT/PDF/EPUB 阅读页、暖黄/夜间主题。
- 仍未在 iPhone 14 Pro 实机验收；EPUB 高亮精度、PDF 扫描件、锁屏与耳机控制仍需真机确认。

## 2026-12-13 — 阅读页左右留白设置
- 规格里 P0 写了「字体、字号、行距、主题和边距设置」，此前只缺边距。本轮补上窄 / 标准 / 宽三档左右留白，存入 `reader.margin`，跨书、跨 App 重启保持。
- 新增 `Sources/Domain/ReaderMargins.swift`：`ReaderMargin` 值模型（rawValue 稳定、未知值退回标准档、VoiceOver 描述）。
- 新增 `Sources/Domain/ReaderTypographyRules.swift`：把「行距点数 → EPUB 行高倍数」从视图里挪出来，改为可测试的纯函数。
- `BookReaderView`：TXT 正文与预览的水平内边距改用该设置；设置菜单新增「左右留白」分段；新增 DEBUG 参数 `-AIReaderMargin narrow|standard|wide`。
- `PDFReaderView`：`pageBreakMargins` 左右值改为由 `horizontalMargin` 传入，缩放重算跟着留白走，保证页面仍「刚好放进内容区域」。
- 首次尝试把留白同步给 Readium 的 `EPUBPreferences.pageMargins`，需要在 `EPUBPreferences` 里新增构造参数并重新构建工程；模拟器验证时 EPUB 正文整体消失（该 build 里 EPUB 也走了 TXT 分支）。为避免在没有实机验收的情况下改动已验收过的 EPUB 阅读路径，已撤回该改动，EPUB 仍由发布者样式控制版式，菜单里注明「作用于 TXT 与 PDF」。
- 验证：`./scripts/verify.sh` 构建成功，86 项单元测试全部通过（新增 `ReaderTypographyRulesTests` 6 项）。模拟器（iPhone 17 Pro Max / iOS 26.5）安装新构建后，用 `-AIReaderMargin` 截取窄 / 标准 / 宽三档，正文左右留白按 16 / 24 / 36 点变化，播放条与工具栏不受影响；PDF 留白未截图验证（书架上没有 PDF 样本）。EPUB 与实机观感仍未验证。

## 2026-12-13 — 句子朗读音频缓存层
- 实现 ADR-007 规定的缓存键：文本 + 引擎标识 + 引擎版本 + 声音 + 语言 + 语速一起 SHA-256，固定 64 位十六进制文件名（`.caf`），语速先收敛到档位再进哈希。
- 新增 `AudioCache`：Caches/SentenceAudio 目录、`.json` 元数据（文本哈希、时长、创建与访问时间）、命中即刷新访问时间、LRU 淘汰回预算（默认 300 MB），支持单条删除与整目录清空。
- `TTSRequest` 增加 `cachedAudioURL` 与 `speakableText`（去首尾空白，保证键与真正送进引擎的文本一致）。
- `AppleSystemTTSProvider` 增加 `AVAudioPlayer` 播放路径：命中缓存直接播放，暂停/继续/取消/中断与合成器路径行为一致；没命中仍走 `AVSpeechSynthesizer`。
- `ReadingPlaybackController` 在每句朗读前查缓存并填 `cachedAudioURL`，新增 `cacheKey(for:)` 与 `isCurrentSentenceCached()`。
- 缓存写入目前还没有生产者：`AVSpeechSynthesizer` 不能导出音频，系统 TTS 无法回填缓存；该层先就位，供后续 sherpa-onnx / Mac TTS 引擎直接复用同一套键与淘汰规则。
- 踩坑记录：iOS 上 `FileManager.attributesOfItem` 对不存在的路径会返回「文件存在时的属性」——删除成功后立刻检查 `fileExists` 仍可能为真。缓存命中判断因此依赖真实 `fileExists`，淘汰循环改为每轮重新枚举；`totalBytes == 0` 时写入前直接放弃，避免留下孤儿文件。
- 验证：`./scripts/verify.sh` 构建成功，101 项单元测试全部通过（新增 `AudioCacheTests` 15 项，覆盖键稳定性、各字段区分、语速收敛、读写删除、容量统计、LRU 淘汰与零预算行为）。未做设备上听音频缓存复播，因为没有引擎会产出缓存文件。

## 2026-12-13 — 书架手动排序（拖动）
- 规格里书架只剩「用户自定义分类和拖动手动排序」两项未做，本轮先补拖动排序。
- `Book` 增加 `manualOrder: Int?`（旧记录为 nil，不需要迁移）；`LibrarySortOrder` 增加 `manual`（标题「手动排序」，图标 `hand.draw`）。
- `LibraryFiltering.apply` 的 manual 分支：有手动序号的书按序号升序在前，没排过的按导入时间接在后面，新书不会消失。
- 新增 `LibraryFiltering.applyingManualOrder(_:orderedIDs:)`：拖拽结束后给整张书架重新编号成连续序号，避免新旧序号交叉导致顺序跳变。
- `LibraryView`：每个书架项 `.draggable(book.id.uuidString)` + `.dropDestination`，悬停目标有 1.04 倍缩放反馈；只在「手动排序」且没有搜索关键词时接受放下（其它排序下顺序由规则决定，拖了也会被覆盖），保存失败回滚并提示。
- 验证：`./scripts/verify.sh` 构建成功，106 项单元测试全部通过（新增 5 项手动排序测试）。模拟器安装新构建后书架显示正常；本机没有 idb，拖动交互本身没有在模拟器里真实操作过，实机也未验证。

## 2026-12-13 — 书架自定义分组
- 规格里书架最后一项「用户自定义分类」：新增 `ShelfGroup`（名称、显示序号、创建时间），`Book.groupID` 可选关联，一本书最多一个分组。
- `LibraryGroupFilter`（全部 / 未分类 / 某个分组）接入 `LibraryFiltering.apply`，分组过滤在格式与搜索之前；持久化的分组 ID 已不存在时退回「全部」，不会把书架筛空。
- `ShelfGroupRules` 纯函数：名称去空白并在换行处替换为空格、上限 20 字、重名自动加「 2」「 3」、空名回落「未命名分组」、分组排序（序号 → 创建时间 → 名称）、下一个序号、分组内书数。
- `LibraryView`：书架顶部加横向分组胶囊条（全部 / 未分类 / 各分组 / 新建），长按分组可删除；长按书通过「移入分组」子菜单归组；新建与删除都有确认弹窗，删除分组只把书退回未分类，不删书、进度或书签。
- 验证：`./scripts/verify.sh` 构建成功，119 项单元测试全部通过（新增 `ShelfGroupTests` 13 项）。模拟器安装新构建后书架分组筛选条显示正常；新建/归组/删除交互没有用 UI 自动化点击验证，实机也未验证。

## 2026-12-13 — 声音模型区分引擎（为接入开源 TTS 铺路）
- Phase 2 的「模型管理」还没开始，但声音选择现在是「按语言一个 identifier」，前提是所有声音都来自系统 TTS。接 sherpa-onnx 或 Mac TTS 时 identifier 会重名，缓存键也会撞。
- 新增 `SpeechEngine`（`appleSystem` / `sherpaONNX` / `remoteServer`），带稳定的 `providerID` 与中文引擎名；`SpeechVoice` 增加 `engine` 字段，默认系统声音，旧调用点不用改。
- `SpeechVoiceCatalog` 增加按引擎筛选（`voices(for:matching:in:)`）与「有声音的引擎列表」（`engines(in:)`）；`SpeechVoice.menuTitle` 给非系统声音补上引擎后缀，避免同名混淆。
- `AppleSystemTTSProvider.providerID` 改为引用 `SpeechEngine.appleSystem.providerID`，播放详情页声音菜单改用 `menuTitle`。
- 验证：`./scripts/verify.sh` 构建成功，125 项单元测试全部通过（新增 `SpeechEngineTests` 6 项，含「providerID 与缓存键常量一致」）。模拟器打开播放详情页，声音仍显示 "Meijia"，菜单未因改造出现回归；还没有第二个引擎可测。

## 2026-12-13 — 声音目录改为后台扫描
- 阅读页 `.task` 里原来是同步 `AVSpeechSynthesisVoice.speechVoices()`，首次触发语音资源索引时会挡住阅读页首帧（与用户报过的启动黑屏是同一类问题）。
- `SystemSpeechVoiceService.installedVoicesInBackground()` 在后台任务里完成枚举，只把 Sendable 的值模型带回主线程；`ReadingPlaybackController.reloadVoices()` 改为 `async`，且在 `loadBook()` 之后才调用。
- `SpeechVoiceCatalog.merging(_:into:)`：空扫描结果保留原列表（系统语音资源未就绪时不会把菜单清空），同 engine + identifier 以新结果为准，其它引擎的同名 identifier 不会被误删。
- 验证：`./scripts/verify.sh` 构建成功，129 项单元测试全部通过（新增 4 项合并测试）。模拟器进入阅读页正常，播放条与正文无回归；首帧耗时未用 Instruments 量化。

## 2026-12-13 — 播放详情页显示本句音频缓存状态
- 缓存层有了，但用户在界面上看不出来「这一句是离线可播的缓存，还是每次现场合成」。播放详情页进度行右侧加了一个小标签：命中缓存显示「已缓存」+ `arrow.down.circle.fill`，否则「现场合成」+ `waveform`。
- 状态来自 `ReadingPlaybackController.isCurrentSentenceCached()`，与真正朗读时查缓存走同一个键，不会出现「界面说已缓存、播放却重新合成」。
- VoiceOver 在朗读进度里一并读出缓存状态。
- 验证：`./scripts/verify.sh` 构建成功，129 项测试全部通过（复用已有的缓存键与控制器测试）。模拟器打开播放详情页，进度行完整显示「橙皮之下 · 1 ... 现场合成 第 1 / 25 句」，没有被挤断行。

## 2026-12-13 — 声音菜单按引擎分节并补「系统默认」项
- 原先菜单只能从具体声音里选，没有「交回系统按语言挑」的选项；接上第二个引擎后，系统声音和模型声音也会混成一列。
- `ReadingPlaybackController` 增加 `voices(for:engine:)` 与 `isUsingDefaultVoice(for:)`；`PlaybackDetailView.menuContent(for:)` 先给「系统默认」项（当前选择为默认时打勾），再按引擎分节，只有一个引擎时不加标题。
- 验证：`./scripts/verify.sh` 构建成功，131 项单元测试全部通过（新增 2 项：系统默认项状态、按引擎取声音）。模拟器打开播放详情页无回归；菜单展开态没有 UI 自动化点击验证。

## 2026-12-13 — 播放详情页「重读本句」
- 之前听不清一句只能点两次「上一句」（第二次还会覆盖暂停态），没有直接从当前句重来的入口。
- `ReadingPlaybackController` 新增 `replayCurrent()`（取消当前发音后从当前句重新朗读，暂停态也会重启）与 `play(sentences:jumpingTo:)`（跳到队列内指定句子并朗读，未知 ID 忽略）。
- 播放详情页走带行加第四个按钮「重读本句」（`arrow.counterclockwise`），行间距从 `xl` 收到 `md`，四个按钮在 iPhone 17 Pro Max 宽度下不挤。
- 验证：`./scripts/verify.sh` 构建成功，138 项单元测试全部通过（新增 `PlaybackTransportTests` 7 项，覆盖起点、重读、暂停态重读、空队列、跳句、未知句、无缓存时现场合成）。模拟器截图确认四钮一行排布正常；按钮触控没有 UI 自动化验证。

## 2026-12-13 — 从正文段落开始朗读（TXT）
- 之前只能在播放条/播放详情页里按「下一句」慢慢走到目标位置，没有「从这一段开始读」的入口。
- TXT 阅读页每段加上 `.contextMenu`「从这里朗读」，调用新的 `play(sentences:jumpingTo:)` 从该段第一句开始朗读；段落没有句子时不出菜单项。
- 保留 `.textSelection(.enabled)`：长按仍可选中文字，松开后出现系统菜单，其中包含「从这里朗读」。
- 验证：`./scripts/verify.sh` 构建成功，138 项测试全部通过。模拟器进入 TXT 阅读页布局无回归；长按菜单需要真实触控，本机没有 idb，未实际点击验证。

## 2026-12-13 — 阅读工具栏「开始朗读」
- 正文已经渲染出来后，工具栏多了一个 `play.circle` 按钮：直接按当前可见位置起读，不必先去找底部播放条。
- 已在朗读或暂停时，按钮继续当前句（`play(sentences:jumpingTo: activeSentenceID)`），不会从头重来；否则按 `startingSentenceID` 起读，它优先取界面正在看的位置，而不是 4 秒节流后才落盘的旧进度。
- 句子队列为空（例如 EPUB 提取不到文字）时按钮不出现，避免点了没反应。
- 验证：`./scripts/verify.sh` 构建成功，138 项测试通过。模拟器截图确认工具栏为「书签列表 / 书签 / 开始朗读 / 阅读设置」四个图标，不换行、不重叠；点击行为未做 UI 自动化验证。

## 2026-12-13 — 分组改名与顺序调整
- 之前分组只能新建和删除，建错名字或想做「正在读」置顶都只能删了重建（删了书会退回未分类）。
- `ShelfGroupRules.renamed(_:current:otherNames:)`：改名走与新建同一套清洗与去重规则；输入为空时保留原名，与其它分组重名时加「 2」。
- `ShelfGroupRules.moving(_:moved:before:)`：返回移动后的顺序；从前往后拖要按「移除后目标的新位置」插入，未知 ID 返回 nil。
- `LibraryView`：长按分组菜单新增「重命名分组」（复用同一个输入框状态，标题改为「重命名分组」）与「调整顺序 → 最前 / 最后」；排序写回连续 `sortIndex` 后保存，失败回滚。
- 验证：`./scripts/verify.sh` 构建成功，144 项单元测试全部通过（新增 6 项改名与移动测试）。模拟器书架与分组筛选条显示正常；长按菜单交互未做 UI 自动化验证。

## 2026-12-13 — EPUB 目录
- 之前阅读页只在 TXT 显示「目录」；EPUB 完全靠 Readium 内嵌阅读器的滚动，无法跳到指定章节。
- `ReadiumPublicationService` 从 `manifest.tableOfContents` 摘出目录树，经 `PublicationContentsFlattener` 摊平为 `[PublicationContentsItem]`（标题、缩进层级、locator JSON），随 `EPUBReaderSession` 交给阅读页。
- 跳转没走 `publication.locate(link)`：`Publication` 不是 `Sendable`，任何 `await` 到它的异步服务都会被 Swift 6 判为跨隔离域传递。改成用 `readingOrder` 里匹配的 href 自己构造 `Locator`（含 fragment 与 totalProgression），效果等同但不越界。
- 新增 `PublicationContentsSheet`：层级缩进、无标题分组不占行、定位失败的条目置灰不可点并显示 `location.slash`。
- 出版物没有 nav/NCX 时退回切句得到的章节列表（用 `chapter.sourceLocator` 跳转），目录按钮不再对 EPUB 隐藏。
- 验证：`./scripts/verify.sh` 构建成功，153 项单元测试全部通过（新增 `PublicationContentsTests` 9 项：扁平顺序、嵌套缩进、无标题分组、空白标题、条目上限、深度夹紧、locator 透传、值模型夹紧、空树）。模拟器用 `-AIReaderOpenContents` 打开目录 sheet，示例 EPUB 的 nav（1 条「第一章」）正确列出；点击跳转未做 UI 自动化验证。

## 2026-12-13 — 存储与缓存管理
- Phase 6 要求「存储管理」，之前只有 `AudioCache.totalSize()/removeAll()` 这类能力，没有任何入口。
- 新增 `StorageUsageService`：分别统计书籍文件（Application Support/Books）、解析缓存（Caches/ParsedDocuments）、朗读音频（Caches/SentenceAudio）的字节数与文件数，并提供「只清内容、保留目录」的清理方法。目录可注入，测试跑在临时目录上。
- `AudioCache.defaultRootDirectory` 与 `PublicationDocumentCacheService.directoryURL` 提取出来，存储统计与清理共用同一路径，避免两边各拼一份字符串。
- 新增 `StorageSettingsView`：三段列表（本机书籍只读 / 解析缓存 / 朗读音频），每段有说明文字与 destructive 清理按钮；空缓存时按钮禁用。统计与清理都放到 `Task.detached`，不阻塞主线程。
- 入口放在书架右上角菜单「存储与缓存」，新增 DEBUG 参数 `-AIReaderOpenStorage` 便于截图。
- 清理只针对可再生成的数据；书籍文件、阅读进度、书签都不在这里删除。
- 验证：`./scripts/verify.sh` 构建成功，162 项单元测试全部通过（新增 `StorageUsageTests` 9 项：递归统计、缺失目录、三段独立统计、分别清空互不影响、保留目录本身、缺失目录不抛错、零字节文案、可回收字节）。模拟器截图确认三段卡片与禁用态正确（书籍 87 KB / 解析缓存 14 KB / 朗读音频 0 KB）。

## 2026-12-13 — PDF 页码跳转与缩略图目录
- PDF 之前只能连续滚动，没有页码定位；扫描件（无文本层）连章节列表都拿不到，因为 `PDFDocumentService` 只按「有文字的页」建章节。
- 新增 `PDFPagesSheet`：顶部页码输入 + 跳转按钮，下面是缩略图网格（`LazyVGrid`，每格 `PDFPage.thumbnail`），当前页有强调色描边与「已选中」无障碍标记。
- 缩略图按 cell 懒生成，几百页的 PDF 也不会一次性渲染全部页面；文件读不出来时显示 `ContentUnavailableView` 而不是空白。
- 页码换算抽成 `PDFPageNavigation`（0 起下标 ↔ 1 起展示、输入解析、夹紧），界面据此禁用非法输入的跳转按钮。
- PDF 工具栏左侧新增「跳到页码」；`-AIReaderOpenContents` 对该格式也改为打开这个面板。
- 验证：`./scripts/verify.sh` 构建成功，168 项单元测试全部通过（新增 `PDFPageNavigationTests` 6 项：夹紧、空文档、合法输入、越界/非数字/小数拒绝、1 起展示、往返换算）。模拟器用新生成的 6 页示例 PDF 截图确认：页码填入 1、共 6 页、6 个缩略图、当前页描边正确。

## 2026-12-13 — 分组拖动换序
- 之前分组只能用长按菜单里的「最前 / 最后」，中间位置调不了。
- 分组 chip 支持 `.draggable` + `.dropDestination`：拖到某个分组上即插到该位置，并被拖动目标 chip 有 1.06 倍放大反馈。
- 顺序规则抽到 `ShelfGroupRules.moving(_:moved:onto:)` 并改了语义：往右拖落在目标之后、往左拖落在目标之前。按「一律插到目标之前」实现时，把相邻前一项拖到后一项上会算出与原来相同的顺序，看起来像拖拽失灵。
- 写回顺序统一走 `applyGroupOrder`，保存失败回滚并提示；「最前 / 最后」也复用同一条路径。
- 验证：`./scripts/verify.sh` 构建成功，173 项单元测试全部通过（新增 5 项拖拽测试 + 重写 2 项 `moving` 语义测试：向前/向后拖、拖到自己、序号保持连续）。模拟器确认书架与分组条渲染正常；拖拽手势本身没有 UI 自动化验证（本机无 idb）。

## 2026-12-13 — 多选导入的进度与逐本结果
- 之前 `handleImport` 用一个 `do` 包住整个循环：任何一本失败都会 `catch` 到外层并 `rollback`，已经处理成功的书也跟着丢；多选导入时也没有任何进度反馈。
- 改成逐本 `do/catch`：单本失败只记录「文件名 + 原因」，其余文件继续导入，最后一次保存。
- 导入过程中底部悬浮一个胶囊进度条（`正在导入 2/5`，带 `ProgressView(value:total:)`，VoiceOver 读「第 2 本，共 5 本」）。
- 新增 `ImportReport`（纯值模型）与 `ImportReportView`：按「已导入 / 已在书架 / 失败（原因）」分组列出，标题在有失败时明确写「部分书籍导入失败」，只有一本且是重复时才沿用原来的轻提示。
- 新增 DEBUG 参数 `-AIReaderOpenImportReport`，用样板报告检查排版（不参与真实导入）。
- 验证：`./scripts/verify.sh` 构建成功，181 项单元测试全部通过（新增 `ImportReportTests` 8 项：分类计数、概要文案、三种标题、空报告、单条标记、失败回退文件名、顺序保持）。模拟器截图确认三段分组、图标与原因换行排版正常；真实多选导入仍需要文件选择器交互，未做 UI 自动化验证。

## 2026-12-13 — ProcessingTask 任务模型与重试规则（附一次测试崩溃排查）
- 架构规则要求「任务必须支持状态、进度、失败原因和安全重试」，`docs/DATA_MODEL.md` 也早就列了 `ProcessingTask`，但代码里一直没有。本轮补上：
  - `ProcessingTask`（SwiftData）：类型、状态、进度、尝试次数/上限、错误信息、下次重试时间；类型覆盖正文解析、翻译、人物识别、语音合成。
  - `ProcessingTaskRules`（纯函数）：进度夹紧、失败后回队列或终态、可重试判定、指数退避（2/4/8/16/32，上限 60 秒）、退避到期判定。
  - `ProcessingTaskStore`：同书同类任务复用一条记录，`begin/succeed/fail/cancel` 写库，失败按额度排重试。
  - 接入阅读页：解析正文时记录任务；失败时把原因写进记录，并在提示条旁给「重试」按钮（此前失败只能退出重进）。
- **崩溃排查**：新增测试跑起来后 App 与测试宿主反复 SIGTRAP，弹出多次崩溃提示。逐步二分：
  1. 谓词版 `FetchDescriptor` 曾被认为有问题，改内存过滤；仍崩。
  2. 单独建「只含 ProcessingTask 的容器」通过；「包含全部 5 个模型的容器」也通过；「容器 + store.begin」也通过。
  3. 差异在测试写法：`let (store, _, bookID) = try makeStore()` 把 `ModelContainer` 解构到 `_`，容器随即释放，而 `ModelContext` 仍被使用 → fetch 时 trap。
  4. 改为 `Harness` 结构体持有容器，测试结束前容器一直存活；196 项测试全部通过，宿主不再崩溃。
- 说明：这轮"崩溃"全部来自测试宿主，正式 App 从未崩溃；但旧代码里那条「谓词更省」的注释是错的，已改回实事求是的说明。
- 运行验证：模拟器打开 PDF 后 `default.store` 出现 `ZPROCESSINGTASK` 表，行内容为 `documentParsing / succeeded / progress 1.0 / attempt 2`（两次打开书各一次尝试），App 连续运行 12 秒无新崩溃报告。
- `./scripts/verify.sh` 构建成功，196 项单元测试全部通过（新增 `ProcessingTaskRulesTests` 11 项 + `ProcessingTaskStoreTests` 6 项）。


## 2026-12-13 清掉 Xcode 运行时与编译警告
- 现象：真机构建弹「Up to date / Update to recommended settings」确认框，运行/分析时报 AVAudioSession、方向支持和源码警告。
- AVAudioSession 改为带状态标记的按需激活；`stop()` 先清标记再关闭。方向支持在 `project.yml` 与 `Sources/Info.plist` 同时声明。
- 其他修整：`applyingManualOrder` 调用显式丢弃返回值、只读 `budget` 改 `let`、Readium URL 比较改用 `isEquivalentTo(_:)`。
- 验证：`./scripts/verify.sh` 构建成功、196 项测试通过；generic iOS clean build 无源码警告；真机旋转和朗读未复测。

## 2026-12-13 AVAudioSession 风险前移到「开始朗读」
- 将会话准备显式化为 `prepareForPlayback()`，由控制器在每句开始前调用；已就绪时跳过重复激活。
- 去掉 `.duckOthers`，减少激活时对其他 App 的音频协调；`project.yml` 对齐 Xcode 27 推荐设置。
- 验证：`./scripts/verify.sh` 构建成功、197 项测试通过；真机运行时提示与音量体验未复测。

## 2026-12-13 — 音频缓存淘汰删除失败保护
- `evictIfNeeded()` 不再吞掉音频文件删除错误；错误传播给写入方，确保淘汰循环退出。
- 新增删除失败注入回归测试；定向 `AudioCacheTests` 通过。完整验证脚本尚未运行。

## 2026-12-13 — 损坏缓存回退到现场合成
- 缓存播放器构造、准备或启动失败时，立即报告具体缓存请求并现场合成；播放中失败时使用保存的原请求做相同回退。
- 控制器只清除仍对应当前句的缓存键，避免迟到的旧播放器回调删除其他句的缓存。
- 定向 `PlaybackTransportTests` 通过；完整验证脚本尚未运行。

## 2026-12-13 — 恢复失败重启当前句
- `resume()` 返回失败时不再停留在无法继续的暂停态；取消当前播放对象并从当前句重新发起朗读。音频中断结束后自动恢复失败也复用此路径。
- 新增两条回归测试覆盖手动继续和中断自动继续失败；定向 `PlaybackTransportTests` 通过。

## 2026-12-13 — 播放完成回调身份校验
- `TTSRequest` 携带每次播放唯一 ID，Provider 将 `AVSpeechUtterance` 身份映射到该 ID；取消/停止时清除映射。
- 控制器忽略非当前播放 ID 的迟到完成回调，防止跳句竞态造成重复推进。
- 新增跳句后注入旧完成事件的测试；定向 `PlaybackTransportTests` 通过。

## 2026-12-13 — 锁定 PDF 导入校验
- 导入元数据读取和 PDF 文本提取均检查 PDFKit 的 `isLocked`；锁定文档抛出明确密码保护错误。
- 用 PDFKit 生成带用户密码的测试 PDF，确认文本服务拒绝将它当作空文档；`PDFDocumentServiceTests` 定向通过。

## 2026-12-13 — 缓存状态查询不再触碰渲染期磁盘 I/O
- `AudioCache.existingAudioURL` 增加不刷新访问时间的查询方式；播放前默认刷新 LRU。
- 控制器将起播时的缓存命中结果发布为状态，缓存失败时同步清空；详情页每次渲染读取内存状态，不再重复解码/写回 JSON，也不改变 LRU。
- 定向 `AudioCacheTests`、`PlaybackTransportTests` 通过。

## 2026-12-13 — 音频会话准备与输出路由断开处理
- 增加显式 `prepareForPlayback()`，每次起播前准备会话；Provider 用激活状态避免重复同步激活调用，并移除 `.duckOthers`。
- 监听输出路由变化，活动朗读遇到旧设备断开时暂停；空闲时忽略。代码及控制器状态有自动化覆盖，实际拔耳机行为待真机验收。
- `./scripts/verify.sh` 构建通过；iPhone 17 Pro Max / iOS 26.5 模拟器 214 项通过。未做真机音量与耳机验证。

## 2026-12-13 — 书架组合筛选空态统一
- 新增 `LibraryEmptyState`，按书架数据、搜索关键词、格式筛选和分组筛选组合生成对应标题、说明、图标及是否提供重置操作。
- 筛选型空态的重置按钮清除搜索、格式和分组三种条件；纯搜索无结果保留搜索语境，不误清除用户输入。
- 核对发现 PDF/EPUB 已有工具栏「开始朗读」入口：PDF 使用当前页起点，EPUB 使用当前 locator 映射句子；修正进度清单中过期的“尚缺入口”描述。
- `./scripts/verify.sh` 构建成功；iPhone 17 Pro Max / iOS 26.5 模拟器 216 项通过。

## 2026-12-14 — 书架多选和批量移除
- 合入已有标签页、阅读与播放视图拆分、批量导入、音频和工程配置重构。选择期间隐藏标签栏，以封面勾选替代跳转和拖动。
- 单本和批量移除共用确认及清理流程。一次提交书籍、进度、书签和任务变更，成功后清理文件和解析缓存。新增内存数据库测试验证筛选外的数据保留及清空。
- iPhone 18 Pro / iOS 27.2 模拟器检查菜单、全选、已选状态及删除确认，未确认移除已有书。底栏中间改为显式图文排列后完整验证 220 项通过，最终图文布局、分享和分组交互待真机复核。

## 2026-12-14 — 书架网格和列表切换
- 「更多」将格式选项替换为网格、列表单选项。保留格式筛选和重置逻辑，避免旧偏好隐藏书籍。
- 列表展示封面、书名、作者、阅读位置与单本菜单，复用排序和批量选择。EPUB 只用全书比例，PDF 无总页数时显示页码，TXT 显示段落。
- 基于 9fee362 的独立副本运行 `./scripts/verify.sh`，iPhone Air / iOS 27.2 模拟器 222 项通过，0 失败。尚未检查界面交互和 iPhone 14 Pro 实机观感。

## 2026-12-14 — 书架标题栏随滚动收起
- 非空书架的滚动视图在 iOS 27 使用导航栏最小化，在 iOS 26 接入已有的 `hidesBarsOnSwipe`。多选和 VoiceOver 模式禁用自动收起，底部标签栏和播放条逻辑保持原样。
- 滚动时发现书名可能与系统时间重叠，改用书架底色保护顶部安全区，进入书籍后移除。
- 基于 22f49e2 的独立副本执行 `./scripts/verify.sh`，222 项通过，0 失败、0 跳过。用独立内存样本在 iPhone Air / iOS 27.2 网格与 iPhone 17 Pro Max / iOS 26.5 列表滑动并截图，检查收起、反向恢复、状态栏和底部按钮。深色、动态字体、辅助功能、多选和 iPhone 14 Pro 真机手感待验收。

## 2026-12-15 书架标题栏回滑背景
- `ShelfNavigationBar` 关闭顶部滚动边缘效果，明确显示导航栏的 `Palette.canvas` 背景。收起和恢复仍使用 iOS 27 的 `toolbarMinimizationBehavior` 和 iOS 26 的 `hidesBarsOnSwipe`，渐隐节奏由系统决定。
- 基于 c55e3cb 的独立副本执行 `./scripts/verify.sh`，224 项通过，0 失败、0 跳过。使用内存样本检查 iPhone Air / iOS 27.2 深色列表与 iPhone 17 Pro Max / iOS 26.5 浅色网格，回滑停稳后未见书名或封面透出。iPhone 14 Pro 实机待验收。
