# 项目进度

## 2026-12-15 书架标题栏回滑背景
- 网格和列表保留系统收起与恢复动画。标题栏显示时使用书架底色，关闭顶部滚动边缘效果，避免书名透到标题后面。
- 独立副本 `./scripts/verify.sh` 通过 224 项。模拟器已检查深色列表与浅色网格的中途回滑，待 iPhone 14 Pro 实机确认过渡手感。

## 2026-12-14 书架标题栏随滚动收起
- 网格和列表向下浏览时隐藏书架标题、导入和更多按钮，反向滚动恢复。底部交互不变。
- 独立副本 `./scripts/verify.sh` 通过 222 项。iOS 27.2 网格及 iOS 26.5 列表已在模拟器检查收起与恢复，待 iPhone 14 Pro 实机验收。

## 2026-12-14 书架展示方式
- 「更多」提供网格和列表，默认网格并记住选择。移除格式菜单，保留筛选逻辑，启动时显示全部格式。
- 独立副本 `./scripts/verify.sh` 通过 222 项。列表排版、切换与多选待实机验收。

## 2026-12-14 书架批量选择
- 书架「… → 选择」支持点选、全选当前筛选结果、取消全选、批量移除、分组和分享。
- 合入已确认的标签页和视图拆分等重构。`./scripts/verify.sh` 通过 220 项，iPhone 14 Pro 实机验收待做。

## 2026-12-13 音频会话准备前移 + 工程设置对齐 Xcode 27（本轮）
1. `TTSProvider` 协议新增 `prepareForPlayback()`；`AppleSystemTTSProvider` 把「激活会话」从每句 `speak` 挪到显式准备里，`speak` 只在标记失效时兜底激活一次（无返回值、一次一处）。
2. `setCategory` 去掉 `.duckOthers`：激活时要求其他 App 让路是这条路径上最容易卡住的一步，朗读是独立有声内容，不需要压别人的背景音。
3. `ReadingPlaybackController.speakCurrentSentence()` 在 `speak` 前调用 `prepareForPlayback()`，上一句被外部打断后会话失效也能覆盖。
4. `project.yml` 增加 `xcodeVersion: 27.2` 与 Xcode 27 推荐设置（`ENABLE_USER_SCRIPT_SANDBOXING`、`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`、`STRING_CATALOG_GENERATE_SYMBOLS`），让 xcodegen 重新生成的工程与 Xcode 升级结果一致，不再弹「Update to recommended settings」。
5. `./scripts/verify.sh` 构建成功、214 项测试通过（含音频会话准备顺序与路由断开状态回归）；模拟器与 `generic/platform=iOS` clean build 无源码警告。
6. 尚未做：真机运行确认这三条 AVAudioSession 运行时提示确实消失（需要 Xcode 真机 Profile 复测），以及去掉 duck 后音量抢占的实际听感。

## 2026-12-13 Xcode 运行时与构建警告清零（本轮）
1. `TTSProvider` 音频会话改为带状态标记的按需激活：`isSessionActive` 为真时不再重复 `setActive(true)`，`stop()` 中先清标记再关闭；消除三处 AVAudioSession 主线程风险提示（第 66/69/112 行）。
2. `Info.plist` 与 `project.yml` 补 `UISupportedInterfaceOrientations`（iPhone 竖屏 + 左右横屏，iPad 另加倒置），消除「All interface orientations must be supported」校验警告。
3. `LibraryView` 未使用返回值改 `_ =`，`AudioCache.evictIfNeeded` 的 `var budget` 改 `let`，`ReadiumPublicationService` 的 `AnyURL ==` 改 `isEquivalentTo(_:)`；`Tests/LibraryFilteringTests` 两处同类未使用返回值一并标注。
4. `./scripts/verify.sh` 构建成功、196 项测试通过；模拟器与 `generic/platform=iOS` clean build 均无源码警告，产物 `Info.plist` 已确认包含三个方向。
5. 尚未做：实机运行确认旋转行为与朗读无回归。

## 2026-12-13 阅读页左右留白（本轮）
1. 新增窄 / 标准 / 宽三档阅读左右留白（16 / 24 / 36 点），存入 `reader.margin`，TXT 正文与 PDF 页面留白共用，阅读设置菜单内切换。
2. 新增 `ReaderMargins.swift` 与 `ReaderTypographyRules.swift`；行距 → EPUB 行高换算改为可测试纯函数。
3. EPUB 版式仍由发布者样式控制：`submitPreferences` 里的 `pageMargins` 一加上就导致模拟器 EPUB 正文消失，已撤回并在菜单注明适用范围。
4. `./scripts/verify.sh` 构建成功、86 项测试通过；模拟器截图确认三档留白差异，PDF 与实机未验证。

## 2026-12-13 句子音频缓存层（本轮）
1. 新增 `AudioCacheKey`（文本 + 引擎 + 版本 + 声音 + 语言 + 语速 → SHA-256）与 `AudioCache`（Caches 目录、JSON 元数据、访问时间刷新、LRU 淘汰、300 MB 预算）。
2. `AppleSystemTTSProvider` 支持直接播放命中缓存的音频文件；`ReadingPlaybackController` 朗读前查缓存。
3. 缓存写入暂无生产者：系统 TTS 无法导出音频，等 sherpa-onnx 或 Mac TTS 引擎接入后直接复用该层。
4. `./scripts/verify.sh` 构建成功、101 项测试通过；缓存复播未经设备听测。

## 2026-12-13 书架手动排序（本轮）
1. `Book.manualOrder` + `LibrarySortOrder.manual`：「手动排序」下按保存的序号排列，未排过的书按导入时间接在后面。
2. 书架项支持拖动换位，放下后整张书架重新编号；只在手动排序且无搜索关键词时接受拖动。
3. `./scripts/verify.sh` 构建成功、106 项测试通过；拖动交互仅编译与逻辑验证。

## 2026-12-13 书架自定义分组（本轮）
1. 新增 `ShelfGroup` 模型与 `Book.groupID`，书架顶部横向分组筛选条（全部 / 未分类 / 分组 / 新建），长按书可移入分组，长按分组可删除。
2. `LibraryGroupFilter` 与 `ShelfGroupRules` 抽成可测纯逻辑；分组 ID 失效时退回全部。
3. 删除分组只把书退回未分类，不删书与阅读数据。
4. `./scripts/verify.sh` 构建成功、119 项测试通过；分组交互仅编译与逻辑验证。

## 2026-12-13 声音模型区分引擎（本轮）
1. 新增 `SpeechEngine` 与 `SpeechVoice.engine`，声音目录、菜单与缓存键都能区分「系统声音 / 本地开源模型 / Mac 音频」。
2. `SpeechVoiceCatalog` 支持按引擎筛选与列出可用引擎；非系统声音在菜单里带引擎后缀。
3. `AppleSystemTTSProvider.providerID` 与缓存键常量统一到 `SpeechEngine`。
4. `./scripts/verify.sh` 构建成功、125 项测试通过；真实双引擎切换仍待引擎接入。

## 2026-12-13 声音目录改为后台扫描（本轮）
1. 系统声音枚举从阅读页 `.task` 的主线程同步调用改为后台任务，且在正文加载完成后再扫描。
2. `reloadVoices()` 改 `async`；新增 `SpeechVoiceCatalog.merging`，空扫描不清空已有声音。
3. `./scripts/verify.sh` 构建成功、129 项测试通过；首帧耗时未用 Instruments 量化。

## 2026-12-13 播放详情页缓存状态（本轮）
1. 播放详情页进度行右侧显示当前句是「已缓存」还是「现场合成」，VoiceOver 一并朗读。
2. 状态与朗读前查缓存共用同一个键，界面不会与播放行为不一致。
3. `./scripts/verify.sh` 构建成功、129 项测试通过；模拟器确认该行单行显示不挤压。

## 2026-12-13 声音菜单按引擎分节（本轮）
1. 个人声音菜单新增「系统默认」项；多引擎时按引擎分节，单引擎不加标题。
2. 控制器新增 `voices(for:engine:)` 与 `isUsingDefaultVoice(for:)`。
3. `./scripts/verify.sh` 构建成功、131 项测试通过。

## 2026-12-13 重读本句（本轮）
1. 控制器新增 `replayCurrent()` 与 `play(sentences:jumpingTo:)`。
2. 播放详情页走带行加「重读本句」按钮，四钮一行排布。
3. `./scripts/verify.sh` 构建成功、138 项测试通过。

## 2026-12-13 从正文段落开始朗读（本轮）
1. TXT 阅读页每段长按菜单新增「从这里朗读」，从该段第一句开始播放。
2. 复用控制器已有的 `play(sentences:jumpingTo:)`。
3. `./scripts/verify.sh` 构建成功、138 项测试通过；长按菜单未做触控验证。

## 2026-12-13 阅读工具栏开始朗读（本轮）
1. 阅读页工具栏新增「开始朗读」，按当前可见位置起读；已在朗读时继续当前句。
2. 没有可朗读句子时按钮不出现。
3. `./scripts/verify.sh` 构建成功、138 项测试通过；模拟器确认工具栏四图标不重叠。

## 2026-12-13 分组改名与顺序调整（本轮）
1. 长按分组可重命名（走同一套清洗/去重规则，空输入保留原名）。
2. 「调整顺序 → 最前 / 最后」把分组排到首尾并写回连续序号。
3. `./scripts/verify.sh` 构建成功、144 项测试通过。

## 2026-12-13 EPUB 目录（本轮）
1. EPUB 阅读页工具栏出现「目录」，数据来自出版物 nav/NCX；无 nav 的书退回切句章节列表。
2. `PublicationContentsFlattener` 负责层级与上限（纯函数、9 项单测）；跳转 locator 由 readingOrder 构造，不把非 Sendable 的 `Publication` 带出隔离域。
3. `./scripts/verify.sh` 构建成功、153 项测试通过；目录点击跳转未做 UI 自动化验证。

## 2026-12-13 存储与缓存管理（本轮）
1. 新增 `StorageUsageService` 与存储设置页：本机书籍只读展示，解析缓存与朗读音频可单独清理，目录保留。
2. 入口在书架右上角菜单；清理只涉及可再生成数据。
3. `./scripts/verify.sh` 构建成功、162 项测试通过；模拟器确认三段卡片、大小文案与空缓存禁用态。

## 2026-12-13 PDF 页码跳转与缩略图（本轮）
1. PDF 工具栏新增「跳到页码」：页码输入 + 缩略图网格，扫描件也能定位。
2. `PDFPageNavigation` 负责 0/1 起换算、输入校验与夹紧（6 项单测）。
3. `./scripts/verify.sh` 构建成功、168 项测试通过；模拟器用 6 页示例 PDF 截图确认。

## 2026-12-13 分组拖动换序（本轮）
1. 分组 chip 可直接拖动换位，规则为「向右落在目标之后、向左落在目标之前」。
2. `ShelfGroupRules.moving(_:moved:onto:)` 承接顺序计算，保存失败回滚。
3. `./scripts/verify.sh` 构建成功、173 项测试通过；拖拽手势未做 UI 自动化验证。

## 2026-12-13 多选导入进度与逐本结果（本轮）
1. 多选导入改为逐本处理：单本失败不再回滚整批，其余继续导入。
2. 底部胶囊进度条 + `ImportReportView`（已导入 / 已在书架 / 失败原因）。
3. `./scripts/verify.sh` 构建成功、181 项测试通过；真实多选导入未做 UI 自动化验证。

## 2026-12-13 ProcessingTask 任务模型（本轮）
1. 新增 `ProcessingTask`（SwiftData）、`ProcessingTaskRules`（状态/进度/退避纯函数）、`ProcessingTaskStore`。
2. 阅读页解析任务落库，失败时写入原因并给出「重试」按钮。
3. 排查并修复测试宿主反复 SIGTRAP：测试里把 `ModelContainer` 解构到 `_` 导致容器提前释放。
4. `./scripts/verify.sh` 构建成功、196 项测试通过；模拟器确认 `ZPROCESSINGTASK` 行写入成功。

## 当前状态
- 阶段：Phase 1（阅读器 MVP）主体完成，Phase 2（本地 TTS 与播放器）已接入系统 TTS，等待 iPhone 14 Pro 实机验收。
- 产品决策：已确认。
- 仓库：`main` 跟踪 `origin/main`；检查时工作区干净，分支与远端同步。
- iOS App：原生书架搜索、格式筛选与四种排序、书籍移除、三种格式阅读入口和书签、TXT 章节目录/常见中文编码/阅读设置、EPUB 阅读外观/书目信息/封面导入、PDF 首页缩略封面、TXT/PDF/EPUB 系统逐句朗读、朗读声音选择与语速记忆、Apple Music 风格迷你播放条与播放详情页、音频中断恢复及锁屏媒体控制已搭建。
- 最近记录的验证基线（2026-12-13 本轮复跑）：`./scripts/verify.sh` 构建成功、196 个单元测试通过（此前基线从 80 一路增至 181）。本轮获得完整磁盘权限后 SwiftPM/CoreSimulator 均可用，前几轮的沙箱缓存失败不再复现。
- Mac Server：未创建。
- 模型：iOS 开源模型未评估；M1 Pro 已跑通 Qwen3-TTS 0.6B 8-bit 短句生成，尚未听评/稳定性评估。

## 2026-12-12 迷你播放条与播放详情页（本轮）
按用户给的两个 Apple Music 参考工程，把播放器这一层重做：

1. 迷你播放条改为 Apple Music 结构：1:1 封面缩略图 + 书名/章节 + 播放/暂停 + 下一句，整条可点打开播放详情页；语速与声音收进详情页，底部只留一条控制带。
2. 新增播放详情页 `PlaybackDetailView`：全屏覆盖 + zoom 过渡，深色外观，背景用封面平均色渐变，含大封面、书名/作者、当前句、进度胶囊、上一句/播放/下一句、语速滑块、按语言的声音菜单；抓手下拉与左上角按钮都可关闭。
3. 新增 `CoverColorSampler` 与 `CoverColorSamplerTests`；`DocumentIndex` 补 `chapterTitle(for:)`；`ReadingPlaybackController.currentIndex` 改为可观察。
4. 顺手修掉截图里的真 bug：语言逐句识别会把中文短标题判成别的语言（出现匈牙利语声音），改为整本书主导语言兜底，`segmentationVersion` 升到 2。

`./scripts/verify.sh` 构建成功、80 项测试通过；模拟器（iPhone 17 Pro Max / iOS 26.5）在纸白与夜间主题下截图确认播放条与播放详情页布局；iPhone 14 Pro 实机观感、zoom/下拉动画、播放态封面缩放、Dynamic Type 与 iPad 布局仍未验证。

## 2026-12-12 朗读设置（本轮）
按路线图 Phase 2「模型管理」方向的第一步，只做系统 TTS 范围内的可验收小任务：

1. 语速 0.4–0.7 统一收敛到 0.05 档位，倍速标签与 VoiceOver 描述共用同一份规则；语速写入 `UserDefaults`，重新进入 App 后保持。
2. 系统声音目录转成 Sendable 值模型，按语言筛选、去重、按音质降序；用户可按中文/英文各选一个声音，选择持久化。
3. 选中声音被系统删除（例如增强音质被卸载）时自动退回该语言最高音质，不会退化成"没有声音"。
4. 播放条展开面板合并速度与声音两行，只列本书实际出现的语言。
5. 新增 17 项单元测试；模拟器检查纸白与夜间主题下的展开面板布局。

模拟器（iPhone 17 Pro Max / iOS 26.5）截图确认：展开面板为单个玻璃胶囊、速度滑块与声音菜单不重叠、声音菜单正确列出系统声音，正文在玻璃下方流动属 iOS 26 设计预期。iPhone 14 Pro 实机观感与不同声音的实际听感仍未验收。

## 2026-12-11 审查修复（本轮）
按用户列出的问题清单完成，按优先级顺序提交：

1. **设计 tokens**（`22638bd`）：新增 `Sources/Presentation/DesignSystem/{Palette,Spacing,Radius,Typography}.swift`，全部源码不再有 `Color(red:` 硬编码和 `AIReaderPalette`。
2. **性能与分段**（`7703e5d`）：新增 `DocumentIndex` 一次性建立句子/段落/章节索引，去掉 O(N²) `flatMap`；TXT/PDF 分段按排版自适应；编码识别改为打分；EPUB 抽取预建 href 下标、locator 不再内嵌上下文；缓存迁到 Caches 并与切句版本绑定。
3. **单元测试**（`f7c814e`）：新增 `Tests/`，`project.yml` 增加测试目标，`verify.sh` 改为「构建 → 测试」。
4. **阅读页与封面**（`4762aeb`）：封面有图时只留格式角标、无图占位不重复标题；播放条改为悬浮玻璃胶囊；阅读页顶部/底部 `scrollEdgeEffectStyle`；PDF 留边距并跟随主题；PDF 朗读跟随翻页并高亮；EPUB 只在句子不可见时才跳转。
5. **工具栏图标**（`38b0ba2`）：书签列表用 `bookmark.square`，与添加书签 `bookmark`/`bookmark.fill` 区分，中间插入 `ToolbarSpacer`。
6. **PDF 页面布局**（`281f1ed`）：用 `PDFContainerView` 在布局完成后计算缩放，只通过 `pageBreakMargins` 控制留白。
7. **EPUB 锚点与倍速测试**（`fc74207`）。
8. **导入去重**（`2cdaa4`）：`BookFingerprint` 用 SHA-256 分块计算内容指纹，`Book` 增加 `contentFingerprint`；同一份文件重复导入不再生成第二条记录，并清理刚复制的文件。
9. **进度持久化**（`13ddb4c`）：`flushProgressSave` 显式 `modelContext.save()`；`scenePhase` 在 `.inactive` 时也保存。
10. **无障碍**（`225257b`）：减少动态效果时关闭播放条动画；降低透明度时用实色胶囊代替玻璃。
11. **底部避让**（`ef04b08`）：播放条撑满宽度并补底部内边距，正文底部加视觉缓冲。
12. **行距统一**（`1634184`）：EPUB 菜单补上行距滑块，与 TXT 共享同一设置。

模拟器（iPhone 17 Pro Max / iOS 26.5）截图已确认：书架标题不重复、格式角标正常、TXT 分段正确、播放条单行悬浮、PDF/EPUB 顶部无大片空白、暖黄与夜间主题对比度正常、长 TXT 滚到末尾时末段不被播放条遮挡、同一 EPUB 重复导入只有一条记录。

## 已确认产品决策
- EPUB / PDF / TXT。
- 双语默认关闭；开启后原文一句、译文一句交替。
- iPhone 本地 TTS 优先，Mac 提供可选高质量 TTS。
- 开源优先，稳定性与真实设备表现优先。
- iOS 26+ SwiftUI，遵循 Apple HIG / Liquid Glass。
- 目标设备：iPhone 14 Pro；MacBook Pro M1 Pro 16GB。

## 下一步

### 代码层仍可做的（不依赖新依赖、不依赖实机）
1. 分组的层级（分组目前是平铺的，不支持子分组）。
2. ~~存储管理~~：已完成（2026-12-13）。
3. ~~PDF 与 EPUB 的「从这里朗读」入口~~：已核查现有工具栏「开始朗读」已按 PDF 当前页 / EPUB 当前 locator 选择起点；无需重复增加入口。
4. ~~书架搜索与分组筛选组合下的空态文案统一~~：已完成（2026-12-13），覆盖无书、无搜索结果、空分组、空格式及组合筛选。

### 依赖引擎或服务的
5. sherpa-onnx 中文/英文模型接入：声音目录走 `SpeechVoice.engine == .sherpaONNX`，合成完成后写入 `AudioCache`，缓存键已就绪。
6. Mac FastAPI 服务与 Qwen3-TTS Provider（Phase 4），`SpeechEngine.remoteServer` 已预留引擎标识。

### 依赖 iPhone 14 Pro 实机与听评
7. 用真实 EPUB/PDF/TXT 复测：导入、封面、逐句朗读、PDF 高亮与翻页跟随、字体/主题/留白/播放条在四种外观下的对比度。
8. 播放详情页 zoom 展开、抓手下拉关闭、语速滑块与声音菜单触控区域、Dynamic Type 放大后的滚动。
9. EPUB 高亮定位精度；提取文本与原文有出入时退化为页码/章节跟随。
10. 启动与阅读页首帧耗时（本轮把声音枚举移到后台，但未用 Instruments 量化）、暂停/继续、后台播放、锁屏与耳机控制。
11. M1 Pro Qwen3-TTS 样本人耳听评与长文稳定性、内存、热量；据此冻结默认 TTS Provider。

### 本轮已完成的代码任务（2026-12-13）
阅读页左右留白、句子音频缓存层、书架手动排序、书架自定义分组、声音按引擎区分、声音后台扫描、播放详情页缓存状态、音频会话准备与路由断开暂停、Xcode 27 工程设置、书架组合筛选空态。

## 已完成的规格核查
- 2026-12-11：Readium Swift Toolkit 仓库/官方指南初步核查。稳定版 3.11.1、BSD-3-Clause、最低 iOS 15.0；存在出版物打开、内容提取/搜索与 Navigator API。集成和稳定句子定位仍未验证，详见 `docs/TECH_DECISIONS.md` ADR-005。
- 本机有 Xcode 27.2、Swift 6.4.2 与 XcodeGen 2.49.1。`./scripts/verify.sh` 已成功构建 iOS Simulator 目标；iOS 27.2 iPhone 18 Pro 模拟器已启动并显示书架空状态。
- 已在 iOS 26.5 iPhone 17 Pro Max 模拟器上跑通导入 → 书架 → 详情 → 阅读页的完整路径（含 TXT/PDF/EPUB 三种格式），并截图检查布局。

## 阻塞与风险
- Readium 3.11.1 EPUB Content API 仍标记为 experimental 且实现不完整。已在独立任务内打开出版物并提取 HTML 正文，只把 Sendable 句子模型交回 UI；真实 EPUB 的提取完整性和性能仍待验收。
- EPUB 提取不到正文时保留 Readium 阅读器，并在页面提示不能朗读；扫描图片版和固定版 EPUB 的抽取能力不作承诺。
- 开源 TTS 模型尚未集成或在目标设备验证；当前 `AVSpeechSynthesizer` 仅是系统 fallback。锁屏/耳机命令已接入，但没有单独实机验证。
- 朗读声音来自系统已安装声音：增强/高级音质需要用户在系统设置里下载，未下载就不会出现在菜单里；目前按语言选择，不支持按书覆盖；开源 TTS 引擎接入后需要复用 `SpeechPreferences` 但引擎版本要进缓存键。
- TTS 音频缓存层已实现（键、存储、LRU、命中复播），但还没有任何引擎会写入缓存：系统 TTS 无法导出音频，需等本地开源引擎或 Mac TTS 接入。
- 用户报告导入第二本 PDF 后 App 闪退的问题已修复并实机确认。
- 用户确认 Xcode 重装后首次启动黑屏约 3–5 秒，强退后再次启动可立即进入书架；具体耗时来源尚未用 Instruments 定位。
- 播放详情页的 zoom 过渡、下拉关闭动画与播放态封面缩放只做过编译验证；本机没有 idb，无法在模拟器上真实点击播放条或拖动抓手。
- iPhone 本地中文开源 TTS 的音质/速度尚未验证。
- Mac Qwen3-TTS 0.6B 8-bit 在 M1 Pro 16GB 的短句生成已测，MLX 峰值 5.662 GiB；长文稳定性、热量和听感未验证。
- PDF 复杂版面和扫描件需要单独评估；朗读高亮依赖文本匹配，扫描件无文本层时只能跟随页码。
- 第三方模型与模型权重许可证需逐项确认。
- 书架当前支持 EPUB/PDF/TXT 格式筛选、自定义分组筛选，以及手动排序、最近阅读、最近导入、书名、作者五种排序；分组不能嵌套、不能改名或调整顺序。
- 阅读边距目前只作用于 TXT 与 PDF；EPUB 需要在实机上确认 Readium 的 `pageMargins` 行为后再决定是否接入。
- TTS 音频缓存仍未实现（见下一条）。

## 2026-12-13 音频路由断开处理（代码已接入，待真机验收）
- 监听 `AVAudioSession.routeChangeNotification`，输出设备断开时只对正在朗读的会话执行暂停；空闲状态不误置暂停。
- `PlaybackTransportTests` 覆盖活动播放暂停与空闲状态保持；本轮完整验证共 214 项通过。
- 用户暂时无耳机可实测：拔耳机后的实际系统路由行为与外放风险保留为待验收项，不视为真机验证完成。

## 2026-12-13 书架组合筛选空态统一
- 将书架空结果状态提取为 `LibraryEmptyState`，分别解释空书架、纯搜索无结果、空分组、纯格式无结果与搜索/格式/分组组合无结果。
- 只有筛选导致空结果时提供「清除筛选并显示全部」操作，并一次重置关键词、格式与分组。
- 顺手核实 PDF/EPUB 起读入口并非缺失：现有「开始朗读」按 PDF 当前页或 EPUB 当前 locator 选起点；已在下一步列表标注为已有实现。
- 验证：`./scripts/verify.sh` 构建成功；iPhone 17 Pro Max / iOS 26.5 模拟器 216 项测试通过（新增 2 项空态解析/重置策略测试）。
