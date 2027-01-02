# 工作日志

## 2026-12-20 · 收敛到基础框架

- 移除正文阅读、听书、TTS、播放、进度、书签、标注、解析缓存、书架分组和对应旧阶段测试。
- 保留书架、笔记、设置、搜索入口；书架保留本地书籍列表、EPUB/PDF/TXT 导入、封面、去重和导入结果。
- 精简 App 根入口、书籍模型和 Readium 集成；移除后台音频声明和未使用的 ReadiumNavigator 产品。
- 旧阶段产品、架构、路线图、UI 与 TTS 文档移除，当前范围记录见 [产品范围](../README.md)。
- 仓库中没有 Widget、Share Extension 或其他独立 App Extension target。
- 验证：`xcodegen generate` 通过；`./scripts/verify.sh` 在 iPhone Air / iOS 27.2 模拟器构建并运行当前单元测试，通过。
- 遗留：等待 iPhone 14 Pro 实机验收书架视觉与导入交互。

## 2026-12-20 · 恢复书架更多菜单

- 恢复书架选择、全选、移除与分享操作，并保留整行/书封选择反馈。
- 恢复手动拖拽、最近导入、书名和作者排序，以及网格/列表展示切换。
- 恢复存储入口，显示本机书籍与封面文件数量和占用空间；未恢复已移除的阅读进度排序和阅读/朗读缓存管理。
- 新增可选手动排序序号；SwiftData 旧库迁移尚未单独验证。
- 验证：`git diff --check` 通过；`./scripts/verify.sh` 通过，iPhone Air / iOS 27.2 模拟器构建和单元测试均完成。
- 遗留：iPhone 14 Pro 真机验收待用户完成。

## 2026-12-20 · 调整书籍删除确认样式

- 将批量删除确认改为锚定底部删除按钮的弹出窗口，跟随按钮出现并带箭头；保留所选数量、本机删除说明、移除和取消操作。
- 验证：`git diff --check` 通过；`./scripts/verify.sh` 通过，iPhone Air / iOS 27.2 模拟器构建和单元测试均完成。

## 2026-12-20 · 恢复模拟器书籍批量导入

- 恢复 Debug 启动参数 `-AIReaderImportBooks <沙盒目录>`，使用现有批量导入、去重和入库服务。
- 新增 `scripts/import_simulator_books.sh`：读取 `/Users/Shared/books`，先复制所选 EPUB/PDF/TXT 至模拟器 App 缓存目录，再构建、安装并启动 Debug App。支持通过 `SIMULATOR_UDID` 指定目标，并兼容 macOS 自带 Bash。
- 验证：`bash -n scripts/import_simulator_books.sh`、`git diff --check` 和 `./scripts/verify.sh` 通过；iPhone Air / iOS 27.2 模拟器构建与单元测试通过。
- 遗留：需要用户明确授权后，才会向已启动模拟器安装/启动 App 并导入本地书籍。


## 2026-12-20 · 重做书籍移除确认按钮

- 确认弹窗按钮改为自适应布局：中文短文案可并排显示，按钮文字较长或空间不足时自动上下排列。
- 删除按钮保留醒目的红色实心胶囊样式；取消按钮改为完整尺寸的柔和主色填充按钮，提升可见度与触控面积。
- 验证：`git diff --check` 通过；`./scripts/verify.sh` 通过，iPhone Air / iOS 27.2 模拟器构建与单元测试均完成。
- 遗留：等待用户在 iPhone 14 Pro 验收实际语言、动态字体与弹窗布局。

## 2026-12-20 · 在 Xcode Canvas 显示本地书架样书

- `MainTabView` 的 `#Preview` 改用独立的 SwiftData 内存容器。
- 预览扫描 `/Users/Shared/books` 下的 EPUB/PDF/TXT，建立内存书架条目；提取 EPUB 封面并渲染 PDF 首页，封面数据只保存在预览进程内，不复制原书或写入持久存储。TXT 与无法提取封面的书籍继续使用占位封面。目录不可用或没有支持格式时显示固定占位书籍。
- 初版只用文件名构造书目，导致真实封面消失；本次补回轻量封面加载，并确认 Canvas 截图显示实际 EPUB/PDF 封面。
- Debug 模拟器导入参数和导入脚本保持独立，本次未操作模拟器书籍导入。
- 验证：`git diff --check` 通过；`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，目标为 iPhone 18 Pro / iOS 27.2，模拟器构建与单元测试通过；`RenderPreview` 成功渲染 `MainTabView`，设备为 iPhone 18 Pro / iOS 27.2。
- 遗留：实机书架验收仍待用户完成。


## 2026-12-20 · 同步重构后的文档流程

- 更新 `AGENTS.md`，移除对已删除产品要求、路线图、架构、UI 和 TTS 文档的强制依赖；明确按用户提出的单项功能逐步推进。
- 更新文档索引，说明旧阶段文档已废弃，以及仅在功能需要或用户要求时逐步新增专项文档。
- 验证：检查文档链接目标与差异；`git diff --check` 通过。
- 遗留：无。

## 2026-12-20 · 书架长按操作与分页阅读

- 书架网格/列表增加按压反馈和缩放过渡。长按菜单支持预选当前书并进入多选，或先确认再移除单本书；手动排序保留拖拽。搜索入口未变。
- 使用已锁定的 Readium 包中的 Navigator 打开 EPUB，优先使用出版方标记的正文起点；PDFKit 横向分页，TXT 后台解码、Core Text 按当前页排版。页脚分别显示 EPUB 进度、PDF 页码和 TXT 当前页，不保存阅读位置。
- 阅读页显示返回箭头、收藏与更多占位按钮；正文就绪后 3 秒收起，轻点切换、翻页收起，VoiceOver 下不自动隐藏。避免用 EPUB 初始空视口开始计时。
- 验证：修正 Swift 6 下 Readium 对象的隔离问题后，`./scripts/verify.sh` 通过，`xcrun xcresulttool get test-results summary` 确认 iPhone Air / iOS 27.2 模拟器 44 项通过，0 跳过。新增 5 项测试覆盖 TXT 编码与分页、空白文件、PDF 页数与损坏文件、EPUB 正文定位。`git diff --check` 通过。
- 临时 iPhone 14 Pro / iOS 27.2 模拟器：通过 `xcrun simctl launch` 的 Debug 参数导入自制三种格式样书，使用 XcodeBuildMCP、AXe 与 `xcrun simctl io` 检查长按选择、单本移除确认与取消、打开、返回、横向翻页、浅深色和工具栏显隐。未导入私人书籍，已清理临时模拟器。
- 遗留：模拟器 EPUB 冷启动仍可能出现加载指示；未做实机耗时基准或与 Apple Books 对测。超大 TXT 仍须解码全文；横竖屏切换后的分页、特殊 EPUB 版式、VoiceOver、手动拖拽与动画手感待真机验收。

## 2026-12-20 · 快速轻点反馈、阅读按钮和模拟器复用

- 书架网格和列表在轻点后保持按压状态 120 毫秒，缩至 92% 再进入正文；减少动态效果时直接打开。阅读页三个按钮共用 44 pt 圆形玻璃样式，收藏、更多仍禁用。
- `AGENTS.md` 规定优先复用现有兼容模拟器，只有确有需要才新建。`xcrun simctl list devices available` 已核对；仅清理本次创建的临时 iPhone 14 Pro，保留已有 iPhone Air。
- 验证：`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过，`xcrun xcresulttool get test-results summary` 确认 iPhone Air / iOS 27.2 上 44 项通过，0 失败、0 跳过。自动化普通点击未触发导航，改用 AXe 按下/松开事件、`xcrun simctl io` 与 FFmpeg 逐帧检查自制 TXT 样书的网格按压与开书过渡。深色截图三个按钮均为 132×132 像素（3×），另检查了自动收起、轻点唤出和返回。文档链接及 `git diff --check` 通过。
- 依赖复核：对照 `project.yml`、Readium 3.11.1 清单及构建目标图，Readium、CryptoSwift、DifferenceKit、ReadiumFuzi、ReadiumZIPFoundation、SwiftSoup、Zip 参与构建；GCDWebServer 和 SQLite.swift 仅由未启用的适配器声明。工程副本去掉两条锁定记录后，`xcodebuild -resolvePackageDependencies -skipPackageUpdates` 全新解析时自动补回。没有可单独移除的直接依赖，未修改上游包或仓库锁文件。
- 待验收：iPhone 真机快速轻点手感、列表与长按拖拽衔接、减少动态效果及工具栏观感。


## 2026-12-21 · 同步 PDF 阅读功能文档

- 更新 README、当前产品范围和进度记录，说明 PDF 连续纵向阅读、页面缩略图/章节/笔记与收藏视图、文字层搜索、页面收藏以及 PencilKit 系统笔盒手写。
- 记录数据边界：PDF 收藏和笔迹保存在 AIReader 本机书籍数据中；笔迹不写回 PDF，也不直接创建 Apple「备忘录」内容。扫描图片页无可搜索文字层时无法由当前搜索检索，章节显示依赖 PDF 内置目录。
- 验证：检查四份文档中的相对 Markdown 链接目标和本地文档引用；`git diff --check` 通过。
- 遗留：iPhone 14 Pro 真机视觉、手写体验及旧 SwiftData 数据迁移待验收。

## 2026-12-25 · 修正 PDF 页面分隔与手写保存失败恢复

- PDF 连续阅读背景改为黑色并显示页间分隔，让浅色页面之间的边界清晰；继续隐藏 PDFKit 滚动指示条。
- 修复无文件 URL 的 PDF 搜索提前退出时仍显示加载状态的问题。
- 手写笔迹保存失败时改为只补偿本次页面笔迹变更，不再对共享 SwiftData context 执行全局 rollback，避免清掉其他待保存编辑；删除失败通过新建恢复记录保护已有笔迹。
- 新增笔迹插入/删除失败后续保存与其他待保存书籍变更的回归测试，并验证黑色页间分隔。
- 验证：`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过；最新 `.xcresult` 确认 iPhone Air / iOS 27.2 共 51 项测试通过，0 失败、0 跳过。`git diff --check` 通过。
- 遗留：iPhone 14 Pro 真机仍需检查页面占屏、长文滚动与手写笔盒体验。

## 2026-12-28 · 整理开发文档

- 在 `AGENTS.md` 增加文档结构约定；`README.md` 补齐书架管理与开发命令、汇总文档入口；`docs/README.md` 收缩为当前范围摘要与索引，去除与 README 的重复描述；`docs/workflow/PROGRESS.md` 修正日期、悬空引用与验证结论。
- 仅保留当前有效说明，不再在新文档中记录旧阶段文档与脚本状态。
- 验证：检查所有文档相对 Markdown 链接目标与本地文档引用，无失效链接；`git diff --check` 通过。本次仅改动文档，未运行 `./scripts/verify.sh`，最近一次构建与测试结果沿用 2026-12-25 记录。
- 遗留：iPhone 14 Pro 真机视觉、手写体验、SwiftData 旧库迁移仍待验收。

## 2026-12-29 · 接入 Fish Audio 朗读

- 新增 `FishAudioClient`：调用 `GET /apikey/self` 检查 Key 类型与 scope，调用 `POST /v1/tts` 生成 MP3；默认使用免费模型 `s3-pro-free`，错误分为缺少 Key、无效 Key、额度不足、缺少 `tts:write`、限流、服务错误和空音频。
- 新增 `SpeechKeychain` 使用系统钥匙串保存 API Key；`SpeechSegmenter` 按句子和长度切分长文本；`SpeechReader` 管理加载、播放、暂停、继续与分段续播。
- 设置页改为 Fish Audio Scoped API Key 配置与连接测试；EPUB/TXT 阅读器增加整本书朗读按钮，PDF 阅读器增加当前页朗读按钮。
- 实测 Scoped Key（含 `tts:write`）与 Classic Key 均可用 `s3-pro-free` 成功返回 MP3；App 默认使用 Scoped Key。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：需在真机验收实际音频播放、后台播放、长文本分段体验及 Keychain 持久化；朗读位置跟随和句子高亮尚未实现。

## 2026-12-29 · 朗读体验打磨

- EPUB 打开时不再同步提取整本书文本，改为首次点「朗读」并确认后再按需提取，缩短开书时间。
- 离开阅读页（返回书架或切换书籍）时自动停止朗读并释放音频会话。
- 朗读按钮的可用性改为按内容判断：EPUB 就绪即可见，TXT/PDF 在文本可用后可见。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读段落进度显示

- 朗读激活且分段多于一段时，朗读按钮显示「当前段/总段数」胶囊样式进度；VoiceOver 同步播报当前段与总段数。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读下一段预取

- `SpeechReader` 播完当前段后直接开始下一段的同时，后台预取下一段音频；播放到下一段时优先使用预取结果，减少段间等待。
- 预取任务在停止朗读、切换书籍或离开页面时取消并清空缓存；预取失败不打断当前播放，播放到该段时再按需请求。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读语速调节

- 设置页新增「朗读语速」滑杆（0.5x–2.0x，步进 0.1，`@AppStorage("speech.rate")` 持久化）。
- `SpeechReader.updateRate` 在 `AVAudioPlayer` 上实时调整播放速率（免费模型不支持服务端 speed），播放中即时生效；阅读器进入时读取已保存语速。
- 说明：本地变速不变更 Fish Audio 请求参数，不影响免费模型额度。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · TXT 朗读翻页跟随

- `SpeechSegmenter` 返回带 UTF-16 原文偏移的分段，段落与句边界保持完整；`SpeechReader.currentLocation` 暴露当前段位置。
- `TextPages` 新增 `speechLocation` / `followSpeech`，朗读播放到某段时自动翻到对应页，支持向前推进与历史栈回退；用户手动翻页不干扰后续跟随。
- `ReaderView` 在 TXT 阅读页接入跟随，朗读位置与书页位置同步。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 57 项测试通过，0 失败、0 跳过；`git diff --check` 通过；Swift 6 无弃用警告。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读请求自动重试

- `FishAudioClient` 对 `POST /v1/tts` 增加有限自动重试（最多 3 次）：网络超时等瞬时故障、HTTP 5xx 与 429 限流会再试，退避 0.5s / 1s；401、402、403、400 等客户端错误直接抛出，不重试。
- 新增 3 个单元测试：瞬时网络失败自动恢复、5xx 重试用尽后抛错、401 不重试。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读音色选择

- `SpeechReader` 将固定的语音 ID 改为可变属性 `voice`，朗读与下一段预取均使用当前值调用 `POST /v1/tts`。
- 设置页新增「语音」输入框，可填写 Fish Audio 语音模型 ID（留空使用默认）；通过 `@AppStorage("speech.voice")` 持久化，朗读开始时读取并立即生效。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；无编译警告；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读时保持屏幕常亮

- `SpeechReader.start` 设置 `UIApplication.shared.isIdleTimerDisabled = true`，朗读播放期间屏幕不自动熄灭；`stop` 恢复为 `false`。
- 离开阅读页、暂停或切换书籍时通过既有 `stop()` 自动恢复系统默认锁屏行为。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机朗读体验、后台播放与长文本分段续播仍待验收。

## 2026-12-29 · 朗读支持后台播放

- `project.yml` 声明 `UIBackgroundModes: audio`，锁屏或切到后台时朗读可继续播放；`SpeechReader` 已有的 `.playback` 音频会话配置与之配合。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；生成的 `Info.plist` 含 `UIBackgroundModes`。后台实际续航与恢复行为待真机验收。
- 遗留：真机朗读体验、后台播放实际表现与长文本分段续播仍待验收。

## 2026-12-29 · EPUB 朗读进度跟随

- `ReadiumPublicationService.extractSpeechContent` 在提取全书朗读文本的同时，记录每个内容元素的 UTF-16 偏移与章节定位（`Element.locator`），形成可按偏移二分查找的锚点表。
- `ReaderView` 监听 `speech.currentLocation`，朗读进入新元素时通过 `EPUBNavigatorViewController.go(to:)` 跳转到对应章节位置；同一锚点不重复跳转，避免抖动。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：EPUB 真实分页渲染下的跟随效果需真机验收。

## 2026-12-29 · 音频中断与耳机断开处理

- `SpeechReader` 监听 `AVAudioSession.interruptionNotification`：来电/闹钟/Siri 打断时暂停，打断结束且系统建议恢复时继续朗读。
- 监听 `AVAudioSession.routeChangeNotification`：拔出耳机或断开蓝牙时自动暂停，避免突然从扬声器外放。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 60 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：音频中断与耳机断开的真实行为需真机验收。

## 2026-12-29 · 朗读断点续读

- 新增 `SpeechProgress`（UserDefaults 存储），按书籍 ID 记录当前朗读分段与原文偏移；`SpeechReader.start(text:bookId:)` 自动恢复上次进度，播放过程中实时保存，朗读完毕清除断点。
- `ReaderView` 启动朗读时传入 `book.id`，重新打开同一本书继续上次位置。
- 新增断点保存/读取/清除单元测试，测试总数 61。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 61 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：跨设备同步断点未做；真机验收待完成。

## 2026-12-29 · 朗读浮动按钮长按菜单

- `SpeechReader.restart(text:bookId:)` 清除该书断点并从第一段重新开始朗读；`clearProgress(for:)` 清除单本书断点。
- 朗读浮动按钮新增长按菜单：「从头重读」与「停止朗读」，方便用户重新开始或彻底停止。
- 新增断点清除单元测试，测试总数 62。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 62 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 翻页后朗读跳段

- `SpeechReader.segmentIndex(containing:)` 按原文 UTF-16 偏移二分定位朗读分段；`jump(toOffset:)` 在朗读进行中取消当前播放并跳到新位置对应分段继续朗读。
- `TextPages` 增加 `onPageTurn` 回调，用户手动翻页（拖动或 VoiceOver 滚动）后通知当前页起始偏移；`ReaderView` 接回调调用 `speech.jump(toOffset:)`，实现「翻到哪页，朗读跟到哪页」。
- 新增分段定位单元测试，测试总数 63。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 63 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成；EPUB 手动翻页跳段未做。

## 2026-12-29 · PDF 朗读浮动按钮命令菜单

- PDF 阅读器的「朗读当前页」按钮新增长按菜单：「从头重读」清除当前页朗读状态并重新合成该页语音，「停止朗读」停止播放。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 63 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 朗读分段偏移回归测试

- 新增 `SpeechSegmenter.details(of:)` 的偏移与段落边界回归测试：偏移随段落累加，分隔符不计入语音文本，长句硬分割后偏移持续叠加。
- 测试总数 66，全部通过。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 66 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · PDF 朗读按钮状态标签

- PDF 阅读器「朗读当前页」按钮的 VoiceOver 标签随播放状态变化：未朗读时「朗读当前页」，播放中「暂停朗读」，暂停时「继续朗读」，加载中「停止」。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 66 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 空白语音 ID 回退默认音色

- 设置页语音 ID 留空时，`SpeechReader.voice` 回退为默认音色 `FishAudioClient.defaultVoiceID`，避免向 Fish Audio 发送空 `reference_id` 导致合成失败。
- 新增语音回退单元测试，测试总数 67。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 暂停时恢复系统锁屏

- 朗读暂停时恢复系统自动锁屏（`isIdleTimerDisabled = false`），继续播放时再禁止锁屏；此前只在停止朗读时恢复，暂停期间屏幕常亮浪费电量。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；编译无警告；`git diff --check` 通过。
- 遗留：真机锁屏行为待验收。

## 2026-12-29 · 朗读进度防抖写入

- `SpeechProgress.save` 记录上次写入的书籍与进度，相同书籍、相同段落与位置不重复写入 UserDefaults，避免长文朗读每段都写盘。
- `SpeechProgress` 标记 `@MainActor` 以满足 Swift 6 严格并发；测试同步加 `@MainActor` 标注。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 暂停时立即保存朗读进度

- `SpeechReader.pause()` 立即把当前段与位置写入 `SpeechProgress`，锁屏、切入其他 App 或系统结束进程后重新打开同一本书也能从暂停处继续。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 朗读失败后重试保留书籍断点

- `SpeechReader.toggle(text:bookId:)` 在失败重试路径传入当前书籍 ID，避免朗读失败后再次点按丢失断点保存与恢复。
- `ReaderView` 的朗读按钮在暂停/继续/失败重试分支统一传入 `book.id`。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 只在朗读开始时禁用锁屏

- `SpeechReader.start` 在校验文本、API Key 均通过后才设置 `isIdleTimerDisabled = true`；校验失败时不再让屏幕常亮。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 修复「从头重读」断点被写回

- `SpeechReader.restart` 先 `stop(saved: false)` 丢弃当前断点，再清除进度并重新 `start`；避免 `start` 内部的 `stop(saved: true)` 把旧进度写回，导致「从头重读」仍从旧位置开始。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 恢复朗读断点时位置取自实际分段

- 从 `SpeechProgress` 恢复时，`currentLocation` 改为取当前分段实际记录的原文位置，不再信任可能过期的旧位置；书文件被替换或内容变化时也不会与当前分段错位。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 未开始朗读时不覆盖已有断点

- `SpeechReader.stop(saved:)` 仅在本轮确实开始过朗读（`totalSegments > 0`）时才写入进度；未读先退出或直接返回书架不再把 `segment: 0` 写回并覆盖用户原有断点。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 校验通过后才绑定当前书籍

- `SpeechReader.start` 的 `self.bookId = bookId` 移到文本与 API Key 校验通过之后，校验失败时不会把当前书籍绑定状态改掉。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 67 项测试通过，0 失败、0 跳过；`git diff --check` 通过。
- 遗留：真机验收待完成。

## 2026-12-29 · 24 小时深度审查第一轮修复（代码/UI/体验）

四路并行只读审查（代码质量、UI/UIX、朗读与阅读、导入与存储）共 48 条发现，逐项修复并分功能提交：

- `fix: 朗读状态机并发与边界缺陷` — didFinish 回调增加 state == .playing 守卫；合成失败恢复锁屏计时器；jump() 同步 currentSegment/currentLocation 并置 state 为 .loading；segmentIndex 边界返回 nil 并抽出纯函数；清理重复赋值；补 2 项测试。
- `fix: 手写标注清理与 PDF 滚动手势` — PDFMarkup 空笔迹删除时同步从 book.pdfInk 移除；layoutSubviews 按 isInMarkupMode 重设滚动视图手势；补 1 项测试。
- `fix: 导入与存储数据一致性` — 删除书籍文件失败登记待清理并在书架启动时重试；BookTitleCleaner 空标题兜底；存储文案据实；分享禁用无障碍提示；移除 3 处死代码；补 2 项测试。
- `fix: TXT 编码探测的 GB18030 误判` — UTF-8 解码后乱码启发式回退 GB18030；补 3 项测试。
- `fix: 阅读与设置界面体验打磨` — trailingGroup 边界防崩溃；阅读失败页返回出路；移除死按钮；EPUB 首次朗读先弹同意并提取文本；弹窗期间暂停自动收起；搜索空态与可点击；设置失败对比度与 Slider 无障碍；PDF 目录书签角标统一 accent；PDF 搜索取消/损坏文档修复；补 1 项测试。

验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 76 项测试通过，0 失败、0 跳过；`git diff --cached --check` 通过。

已核实误报：import-audit 指出的 BookBatchImporter FingerprintSet 并发竞争不成立——整个类型 `@MainActor`，去重判定与登记在主 actor 串行执行。

遗留：真机验收项（PDF 占屏、长文档滚动、真机朗读/后台音频/钥匙串）仍待完成；下一轮可处理 UI 审查中未做的项（手动排序无障碍重排、TXT 点按翻页、PDF 缩略图分辨率、多列适配 iPad、搜索结果定位等）。

## 2026-12-29 · 24 小时深度审查第二轮打磨

在首轮修复基础上继续处理审查清单中剩余的无障碍与体验项：

- `fix: 书架手动排序无障碍重排与删除确认统一` — 手动排序下长按菜单提供上移一格/下移一格并补 accessibilityAction；多本删除统一为系统 alert；错误提示区分场景标题。
- `fix: PDF 目录缩略图自适应与搜索说明` — 缩略图网格改自适应列、渲染 320x420；搜索结果显示「每页显示第一处匹配」底行说明；收藏保存失败恢复后保存清空 change 集。
- `feat: TXT 左右边缘点按翻页与朗读跟随细节` — TXT 左右 22% 边缘点按翻页、中间点按切换工具；EPUB 朗读跟随任务可取消；预取音色变化丢弃旧缓存。
- `fix: 存储读取失败提示与全局 tint 语义` — 存储目录不可读显示错误而非 0 KB；各 Tab 内容根统一 accent；设置页 API Key 输入框无障碍标签。

验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 76 项测试 0 失败；`git diff --cached --check` 通过。

说明：round2-library agent 因长时间未回报由 lead 复核接管确认落盘；未提交任何未验证改动。

## 2026-12-30 · 24 小时深度审查第三轮（网络/迁移/性能）

新增三路只读审查（网络异常与朗读恢复、数据迁移与模型兼容、性能与内存），按高价值项修复：

- `fix: 朗读请求取消语义、超时与缓存策略` — `perform` 将 URLError.cancelled / Task.isCancelled 识别为 CancellationError，取消后不再重试；inspectKey 15 秒超时；请求禁用本地缓存并加 Cache-Control: no-store；新增 3 个测试。
- `fix: 设置页 API Key 先验证后保存` — 验证通过后才写钥匙串，失败不覆盖旧 Key；清除 Key 增加确认弹窗。
- `fix: 删除书籍清理朗读进度，书籍目录排除 iCloud 备份` — removeBooks 同步清理 SpeechProgress；Books 目录设置 isExcludedFromBackup；PROGRESS 补充迁移方案待办与断点局限。
- `perf: 封面缓存与朗读预取内存上限` — 封面 NSCache 设 120 条/96MB 上限；预取音频仅保留邻近段。

验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，iPhone 18 Pro / iOS 27.2 共 81 项测试通过，0 失败；`git diff --cached --check` 通过。

待办（性能审查）：TextPage 分页窗口倍增加迭代上限、TXT/EPUB 朗读文本内存占用、@Query 全量加载与 displayMetadata 重复计算、朗读分段主线程阻塞、PDF 大纲与搜索重复解析等。

## 2026-12-30 · 24 小时深度审查第四轮（隐私/测试/分页性能）

- `perf: 分页迭代上限与朗读分段移出主线程` — TextPage 倍增窗口最多 8 轮防超长文本陷入长布局；SpeechReader.start 背景下分段，完成回主线程恢复断点并播放。
- `fix: Keychain 仅本机可访问与删除文件名校验` — API Key 增加 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`；删除书籍前校验文件名不含路径分隔；删除确认文案与实际行为对齐；PreviewLibrary 样书目录可由环境变量覆盖。
- `test: 补充排序、存储统计、分段边界与指纹等核心测试` — 新增 ShelfSortOrderTests、BookStorageUsageTests、SpeechProgressCleanupTests，追加 emoji/CRLF 分段、指纹复制、ImportReport 清理提示、ReaderFile 边界等测试。测试总数 94。

验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，94 项测试 0 失败；`git diff --cached --check` 通过。

隐私审查遗留（未做）：证书固定（需评估）、设置术语统一、测试断言中 sk-test fixture 加注释。

## 2026-12-30 · 24 小时深度审查第五、六轮（Schema/无障碍/EPUB 目录）

- `feat: SwiftData 版本化 Schema 与迁移计划` — 新增 AIReaderSchemaV1 与 AIReaderMigrationPlan（stages 为空），容器改用 Schema(versionedSchema:) 创建；新增 3 项 schema 测试（含旧式未版本化磁盘存储的兼容读取）。
- `fix: 无障碍与对比度打磨` — 减少动态效果时禁用分页推挤与工具栏淡入；书架项合并为单一 VoiceOver 元素；阅读器标题栏补按钮语义与提示；选中态对勾去白底改用画布色；PDF 缩略图卡片使用 Palette.card 底色。
- `test: 分页超长文本与空白朗读快速失败回归测试` — 补两处性能修复的回归。
- `feat: EPUB 阅读器增加目录入口` — 新增 EPUBContents 与 EPUBTOCEntry：展平 Readium 嵌套目录、按层级缩进、空目录空状态；顶栏目录按钮调用 navigator.go(to:) 跳转；新增 2 项目录展平测试。测试总数 100。

验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，100 项测试 0 失败；模拟器实机走查确认 EPUB 顶栏出现目录按钮。

遗留：PDF 旋转页与 cropBox 原点的手写坐标经复核为 display 空间一致（未改）；PDFMarkup 每次笔画落盘与跨页 undo 栈待优化；动态字体下部分 lineLimit/固定高度待改进。

## 2026-12-30 · 24 小时深度审查第七轮（动态字体/文案/手写保存）

- `fix: 动态字体下标题与列表文字的缩放保护` — 阅读器标题、列表与网格书名/作者在超大字号下最小缩放，保持栏位高度不重排正文。
- `fix: 文案术语与无障碍标签补齐` — 设置页 Scoped/Classic 中文释义；PDF 搜索结果行、目录分段控件补无障碍标签；搜索行尾箭头不参与朗读。
- `perf: PDF 手写保存防抖` — 笔画先写内存、停笔约 0.6 秒后落盘；undo/redo 立即保存；退出手写、overlay 消失、阅读器拆卸时 flush；保存失败按页恢复；新增防抖测试。测试总数 104。

验证：`./scripts/verify.sh` 通过（104 项测试 0 失败）；`xcodebuild clean build` 无源码警告。

## 2026-12-30 · 24 小时深度审查第八、九轮（长时朗读/阅读位置/用户旅程）

新增两路场景审查（新用户旅程、长时间朗读稳定性），按高价值项修复：

- `fix: 长时朗读状态一致性` — jump 以翻页偏移为准；播放开始统一恢复锁屏计时器；打断恢复仅在打断导致的暂停时自动继续；resume 重新激活音频会话并检查 play 返回值；切换音色清空旧预取；stop 停用音频会话；PDF 朗读退出停止并传 bookId；EPUB 重读重置章节锚点。
- `feat: 记住并恢复阅读位置` — 新增 ReadingProgress（PDF 页码 / TXT 偏移 / EPUB 进度），打开时恢复到上次位置，翻页与进度变化时保存；新增 2 项进度存取测试。
- `feat: 朗读失败直达设置与移除书籍反馈` — 朗读失败提示在 Key 相关错误时提供「前往设置」并切换到设置页；书籍移除成功后在底部短暂显示已移除提示。
- 新增 ReadingProgressTests，测试总数 106。

验证：`./scripts/verify.sh` 通过，106 项测试 0 失败；`git diff --cached --check` 通过。

待办（用户旅程审查）：无 Key 时直接引导到设置（现在改为失败后提供按钮）；导入结果页单本场景简化；移除后的反馈已做。

## 2026-12-30 · 24 小时深度审查第十、十一轮（用户引导/回归/性能/文案）

- `feat: 未填写 API Key 时朗读先提示前往设置` — EPUB/TXT 与 PDF 在无 Key 时直接提示并带「前往设置」按钮，不再先弹同意框再失败。
- 回归审查修复（`fix: 回归审查修复`）— 删除书籍仅在保存成功后清理朗读/阅读进度；PDF 笔迹上下文不可用时标记保存失败而非静默丢失；ReadingProgress 写入去重；PDF 首帧页码由保存位置初始化。
- `perf: 书名清洗结果缓存与导入失败友好提示` — Book.displayMetadata 经 512 容量锁保护缓存复用；导入失败把常见 CocoaError 映射为中文提示；空书架引导文案对齐按钮。
- 测试总数 110。

验证：`./scripts/verify.sh` 通过，110 项测试 0 失败；模拟器走查确认无 Key 时的「前往设置」提示与跨 Tab 跳转生效。

## 2026-12-30 · 24 小时深度审查第十二轮（设置体验/模拟器走查）

- `fix: 点按 PDF 页面时清除文字选择光标`、`fix: 翻页后清除 PDF 文字选择残留`、`fix: 递归隐藏 PDFView 嵌套滚动视图的指示器` — 修复点按/翻页后页面残留选择光标与滚动指示器；保留 PDFView 手势同时识别，避免破坏文字选择。
- `feat: 设置页恢复默认语音与语速语义描述` — 语音 ID 非默认时提供「恢复默认语音」；语速滑块旁增加慢/正常/快语义与无障碍值。
- `docs: README 同步朗读、EPUB 目录与阅读位置记忆等现状`。

验证：`./scripts/verify.sh` 通过（110 项测试 0 失败）。
遗留待查：模拟器上某 PDF 页在点按后页面中央出现细竖线（Quick Look 渲染无此线），初步判断为 PDFKit 内部选择/指示器残留，已清除选择与隐藏滚动指示器，仍待真机确认。

## 2026-12-30 · 24 小时深度审查第十三轮（EPUB 手动翻页同步朗读）

- `fix: 搜索无结果空态改为中文文案` — 替换系统英文空态为带关键词的中文提示。
- `feat: EPUB 朗读中手动翻页同步跳转朗读位置` — 接入 Readium 的 locationDidChange 回调，按全书进度匹配最近朗读锚点并调用 speech.jump；程序跟随跳转期间用标志＋代次计数屏蔽回环；新增 4 项锚点匹配测试。测试总数 114。
- 端到端 QA 走查（只读）：书架、更多菜单、EPUB 翻页与目录跳转、PDF 工具栏/目录/搜索、搜索、设置均通过，无崩溃。

验证：`./scripts/verify.sh` 通过，114 项测试 0 失败。

## 2026-12-30 · 24 小时深度审查第十四、十五轮（文档/搜索/字号/内存）

- `docs: 同步产品范围说明（朗读、EPUB 目录、阅读位置）`。
- `feat: PDF 搜索列出每页所有匹配` — PDFSearch.matches 枚举单页全部命中并带唯一 id 与出现序号；结果行标注第几处，底部显示总匹配数；新增同页三处匹配测试。
- `feat: 阅读字号调节、封面下采样与搜索结果上限` — 阅读器底栏增加缩小/放大字号（0.8–1.6，AppStorage 记忆）；封面加载后下采样到最长边 600px 再缓存；PDF 搜索最多收集 500 条并提示已截断。
- 测试总数 115。

验证：`./scripts/verify.sh` 通过，115 项测试 0 失败。

## 2026-12-30 · 24 小时深度审查第十六轮（字号布局）

- `fix: EPUB 锚点比较改用 URL 等价 API，消除弃用警告` — `AnyURL ==` 弃用，改用 `isEquivalentTo`；干净构建零源码警告。
- `fix: 字号按钮移到阅读器底栏左侧，避开朗读悬浮按钮` — 模拟器实测 99% 进度恢复生效；字号控件与朗读按钮重叠，改放左侧。

验证：`./scripts/verify.sh` 通过（115 项测试 0 失败）；模拟器确认 EPUB 恢复至上次阅读位置（正文二 99%）。

### 竖线问题说明（待真机确认）

系统论 PDF 第 1 页为无文本层的扫描图像（PDFKit `page.string` 长度为 0），Quick Look 渲染无中央竖线，但在模拟器 PDFView 中滚动/点按后会出现，判断为 PDFView 内部缩放/布局的渲染伪影，与文字选择无关。当前保留清除选择与递归隐藏滚动指示器的无害改动，竖线本身记为待真机确认项。

## 2026-12-30 · 24 小时深度审查第十七轮（新视角深挖与核实）

对 round17-deep 的 14 条报告逐条核实：
- 确认误报：`isInMarkupMode` 为 PDFKit 自带属性（PDFView.h:347），构建通过；`SpeechReader.start` 的旧后台任务已被 `loadTask?.cancel()` 与 `Task.isCancelled` 守卫，不会覆盖新状态；`performPendingCleanup(in:context)` 传入同一上下文即可见到未提交模型，行为正确；`ReadingProgress` 去重为进程内优化，重启后多写一次无功能影响。
- 已确认且低风险的小项暂不修改：`TextPages.initialOffset` 仅在首次布局恢复属预期（保留当前页起点）；`SpeechReader.stop` 在 `.loading` 时保存段 0 的边界、EPUB `viewportDidChange` 对 0 进度的过滤为设计行为。
- 无新增代码改动；`git status` 干净，115 项测试通过。

结论：经 17 轮审查与修复，核心缺陷已收敛，剩余主要是真机验证与产品级扩展（本地化、OCR、笔记管理、跨设备同步）。

## 2026-12-30 · 第十八轮（笔记 Tab）

- `feat: 笔记 Tab 列出有手写或收藏的书籍并可直接进入阅读` — 按导入时间列出含 PDF 手写或收藏页的书籍，显示手写/收藏页数摘要，点按进入阅读；空状态说明手写或收藏后会出现。
- 模拟器验证：笔记 Tab 显示《系统论》一条「手写 1 页」，可点击进入阅读。
- 文档同步：README 与 docs/README 更新笔记 Tab 描述。测试总数 115，全部通过。

## 2026-12-30 · 第十九轮（加载中断点边界）

- `fix: 加载中停止朗读不再写入段 0 断点` — 新增 `hasStartedPlayback` 标记，只有真正开始播放过才在 stop 时保存断点，避免点击朗读后在合成等待期退出时把已有断点覆盖为第 0 段；验证通过（115 项测试 0 失败）。
- 模拟器复核：字号按钮位于阅读器底栏左侧，与右下角朗读悬浮按钮不再重叠；EPUB 阅读位置恢复至正文二 99% 生效。

## 2026-12-30 · 第二十轮（深色模式走查）

- 将模拟器切至深色外观后走查：书架（封面、标题、Tab 栏对比度）、EPUB 阅读器（深色背景白字，阅读位置恢复至正文二 99%）、设置页（语速「正常」语义、键盘、分组）均显示正常，无对比度或布局问题。
- 走查后已切回浅色外观；无代码改动。
- 字号调节实测：以 `-reader.fontScale 1.4` 启动后 EPUB 文本明显放大并重新分页、位置保持在 99%；恢复 1.0 后正常。

## 2026-12-30 · 第二十一轮（iPad 适配走查）

- 复用已有 iPad Pro 13-inch (M5) / iOS 27.2 模拟器（未新建），导入样书后走查：书架自适应 6 列网格、PDF 阅读器页面铺满宽度、工具栏与页码（1/379）显示正常、无布局错乱。
- 关键发现：同一本 PDF 在 iPad 上**没有** iPhone 模拟器上出现的中央竖线，进一步确认该竖线为 iPhone 模拟器 PDFView 的渲染伪影，而非 PDF 内容或代码缺陷。
- 临时启动的 iPad 模拟器已关闭，未新建或删除任何模拟器。

## 2026-12-30 · 第二十二轮（备份排除与 EPUB 进度）

- `fix: 每次解析书籍目录都确保排除 iCloud 备份，并补测试` — `BookStorage.directory` 无论是否本次创建都设置 `isExcludedFromBackup`，避免目录被重建后备份属性丢失；新增 BookStorageTests 断言两种调用路径均排除备份。测试总数 116。
- `fix: EPUB 章节内折叠视口也上报阅读进度，避免非零章节位置丢失` — `viewportDidChange` 在视口跨度为 0 且进度非零时仍上报，保证章节内位置可被保存。
- 验证：`./scripts/verify.sh` 通过，116 项测试 0 失败。

## 2026-12-30 · 第二十三轮（单本导入反馈）

- `feat: 单本干净导入改为底部短提示，不再弹出整页结果清单` — 单本、无失败/重复/待清理时使用底部提示「已添加《书名》」，多本或有异常时保留完整导入结果页。
- 验证：`./scripts/verify.sh` 通过，116 项测试 0 失败。

## 2026-12-30 · 第二十四轮（失败重试与健壮性扫描）

- `feat: 阅读失败页增加重试操作` — 失败态提供「重试」（回到加载态重新打开）与「返回书架」。
- 健壮性扫描：生产代码（除 #if DEBUG 的 PreviewLibrary）无 `try!`、`as!`、`fatalError`；`print` 仅 DEBUG 导入统计一处，不输出书籍内容或密钥。

## 2026-12-30 · 第二十五轮（禁用态反馈与 UI 细节）

- `fix: 阅读器工具按钮禁用时降低不透明度（字号到达边界更可辨）` — `ReaderToolStyle` 在 `isEnabled == false` 时降低不透明度到 0.35，与 `PDFActionStyle` 一致。
- 核对：设置页清除 Key 仍有确认；朗读按钮 loading 再点即停止；EPUB 目录关闭与跳转流程正常。
- 验证：`./scripts/verify.sh` 通过，116 项测试 0 失败。
- 同日续：`feat: 从笔记 Tab 进入书籍时定位到第一处有笔记或收藏的页` — 点笔记列表项时把该书的 ReadingProgress 设为最小编号的笔记/收藏页再进入阅读；验证通过（116 项测试）。

## 2026-12-30 · 第二十六轮（构建洁净度与笔记定位验证）

- 检查 iOS Simulator 构建：无源码警告、无错误。
- 模拟器实测笔记 Tab：列出手写 1 页的《系统论》，点击后进入 PDF 并读取到该书的阅读进度（第 0 页有笔记）；偏好数据确认 `reading.progress.*` 已写入 page=0。

## 2026-12-30 · 第二十七轮（备份属性缓存与搜索建议）

- 实测确认：模拟器数据库 `ZPDFINK` 第 0 页有笔迹，`reading.progress.*` 记录 page=0 —— 笔记 Tab 打开即定位到有笔记的页。
- `perf: 备份排除属性每进程只写一次，避免封面加载频繁写文件属性` — BookStorage 对备份排除属性的写入做进程内缓存，避免 `fileURL` 被封面/阅读器频繁调用时反复写属性。
- `feat: 搜索框聚焦时给出常用书名建议，帮助快速输入` — 空查询时展示前 5 本书的书名建议。
- 验证：`./scripts/verify.sh` 通过，116 项测试 0 失败。

## 2026-12-30 · 第二十八轮（搜索空态走查）

- 模拟器复核搜索 Tab：空查询时显示中文引导「搜索书架 / 输入书名或作者开始搜索。」，布局正常，无报错。
- 无代码改动；116 项测试保持通过。

## 2026-12-30 · 第二十八轮续（TXT 恢复位置回翻修复）

- `fix: TXT 从记忆位置恢复后可以正常翻回上一页` — 恢复位置时页栈仅有当前页，向左翻页直接 return；新增 `TextPage.previousStart` 以当前页长度回退估算并前向修正上一页起点，替换栈底后正常回翻。新增中间位置回退分页测试。
- 验证：`./scripts/verify.sh` 通过，**117 项测试** 0 失败。

## 2026-12-30 · 第二十九轮（设置页保存测试后收起键盘）

- `fix: 设置页保存并测试或清除 Key 时收起键盘` — `SettingsTabView` 为 TextField / SecureField 增加 `@FocusState` 绑定，在 `saveAndTest()` 与「清除 API Key」点击时释放焦点，避免校验过程中软键盘一直停留遮挡连接状态。
- 验证：`./scripts/verify.sh` 通过，117 项测试 0 失败。
- 模拟器复核（iPhone 18 Pro / iOS 27.2，复用已启动设备）：输入无效 Key 后点「保存并测试」，状态显示校验失败提示；随后再输入 `zzz`，输入框掩码长度仍为 19 位未追加，确认焦点已释放。模拟器连接了硬件键盘，未呈现软键盘外观，真机软键盘收起效果列入待验收。

## 2026-12-30 · 交接（约 22 小时，第 29 轮为验证）

- 当前窗口累计约 22 小时（21:28 起算），28 轮审查与修复完成；本地 `main` 领先远端 99 个提交，工作区干净。
- 重新验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，`xcodebuild test` 实测 117 项测试 0 失败。
- 清理上一轮为 TXT 中段恢复验证写入模拟器偏好的 `reading.progress.474C908F-…` 测试键；模拟器已恢复干净状态。
- 交接文档更新：`docs/workflow/HANDOFF.md`（状态、环境、未完成验证、下一步、遗留）。

## 2026-12-30 · 第三十轮（PDF 浏览时误触发手写修复）

- `fix: PDF 浏览模式不再把单指滑动当成手写` —
  - 根因：PDF 页覆盖层里的 `PKCanvasView`（`drawingPolicy = .anyInput`）在 `PDFView.isInMarkupMode == false` 时仍会被 `hitTest` 命中（模拟器实测命中链 `PKCanvasView ← PDFInkOverlay ← PDFPageView`），单指滑动被画布当作书写；双指/三指因画布不识别多指才落到背后 `PDFScrollView`。
  - 修复：`PDFMarkup.setInteractionEnabled(_:)` 按编辑状态切换覆盖层 `isUserInteractionEnabled`，新建覆盖层按 `isEditing` 初始化；`PDFPages.updateUIView` 同步该状态；PDF 滚动面手势调整跳过手写 `PKCanvasView`。
  - 回归测试：浏览模式覆盖层不参与命中且单指滚动、手写模式覆盖层可命中且双指滚动、退出手写恢复浏览；新建覆盖层交互随编辑状态。新增 2 项，测试总数 119。
- 验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过（119 项测试 0 失败）；模拟器（iPhone 18 Pro / iOS 27.2）实测修复前单指拖动在《系统论》第 1 页画出一条线，修复后单指拖动滚动到下一屏且未新增笔迹。
- 遗留：手写模式下点按「手写」后的实际书写未在模拟器操作中重新走查（覆盖层命中与双指滚动手势由单元测试断言）；真机 Apple Pencil 与手指书写/双指滚动待真机确认。复现时在模拟器《系统论》第 1 页留下一条测试笔迹。

## 2026-12-30 · 收口（24 小时深度打磨最终评价）

- 窗口：2026-12-29 21:28 → 2026-12-30 21:28 CST；共 30 轮审查与修复，本地 `main` 领先远端 100 个提交（未推送）。
- 最终验证（2026-12-30 20:40–20:56）：
  - `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过；最新 xcresult 实测 **119 passed / 0 failed / 0 skipped**（117 项基线 + PDF 交互 2 项）。
  - 独立派生目录 `xcodebuild clean build`（`build/DerivedData-warnings`）成功，无源码警告（仅 1 条 Xcode 工具链 AppIntents 元数据提示）。
  - TXT 中段恢复后回翻（iPad Pro 13-inch / iOS 27.2 模拟器，独立于另一会话）：偏好写入 `reading.progress.AA08D307-…` = `{"offset":8000}` 后打开 `long-sample`，首屏为第 7 章第 8 段（偏移 8000）；点按左边缘后保存偏移变为 7954（第 7 段起始），前翻成功。
  - PDF 默认浏览模式已修复并独立复核（同一 iPad 模拟器）：单指上滑后 `reading.progress.C25D8F7A-…` 由 `page:0` 变为 `page:1`，`ZPDFINK` 保持 1 条（未新增笔迹）。
  - 测试产物清理：iPad 模拟器上的 `long-sample` 书籍、导入副本、进度键已移除；文件用 `trash` 移入废纸篓。
- 最终评价：24 小时目标内的可做项已全部完成，核心缺陷已收敛；剩余为真机验收与产品级扩展（本地化、OCR、独立笔记管理、标注导出、跨设备同步）。
- 未提交残留：`Tests/BookFingerprintTests.swift` 行尾空白改动与未跟踪 `design/` 目录（非本会话产出，按要求未触碰、未提交）。

## 2026-12-30 · 新一轮 24 小时审查启动：归档

- 将上轮计划和交接原样移至 `docs/archive/2026-12-30/`，更新索引和当前进度；不改写历史日志，保留真机待验收项。
- `git status -sb`、`git ls-remote origin refs/heads/main` 核实本地起点 `bd6ef9d`、远端 `e110b47`，并非历史交接中的领先 100 个提交。Python 相对链接检查和 `git diff --cached --check` 通过。本次仅整理文档，未重跑应用测试。

## 2026-12-30 · 书架文件归类

- 将书架、封面、导入报告、预览数据和存储用量五个视图相关文件原样移入 `Sources/Presentation/Library/`；`project.yml` 使用同步目录，无需修改生成工程或业务代码。
- `xcrun simctl list devices available` 无启动设备，复用已有 iPhone Air / iOS 27.2。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过，`xcrun xcresulttool get test-results summary` 显示 119 通过、0 失败、0 跳过。构建有通用模拟器占位设备缺少系统版本的工具提示。未验证真机。

## 2026-12-30 · 代码初审、真实合成和分段基准

- 检查书架移除、阅读器入口、EPUB 正文提取、朗读及钥匙串、PDF 搜索的调用链和现有测试，将发现与待核实项列在进度页。本次未改变业务代码。
- 核对 Fish Audio [快速入门](https://docs.fish.audio/developer-guide/getting-started/quickstart.md) 的免费模型说明；`swiftc -swift-version 6` 编译项目的 `FishAudioClient.swift` 与本地探针，临时会话、不跟随重定向。两把 Key 的 `inspectKey` 均有 `tts:write`；仅第一把通过 `s3-pro-free` 及默认音色合成一次自写短句。内存中的 MP3 为 37,334 字节，AVAudioPlayer 识别单声道、2.324875 秒。没有上传书籍、保存音频或验证实际出声；未查询账单。
- `swiftc -O -swift-version 6` 单独编译 `SpeechSegmenter.swift` 和基准入口，`/usr/bin/time -l` 分进程测量。输入为「一二三四五六七八九十。第二句话，测试分段和内存。」加换行，分别重复 0、40,000、120,000 次。`details(of:)` 耗时约 0、0.80、2.35 秒；峰值 footprint 1,687,936 / 16,957,872 / 50,119,112 字节。单次 macOS 进程基线；不等于 iOS App 峰值。复测入口在本地忽略目录 `build/segment-baseline.meDE3x/Bench.swift`。
- 当前文档相对链接及 `git diff --cached --check` 通过。后续优先验证朗读确认与退出时取消；最终真机验收仍待用户执行。

## 2026-12-30 · 01 朗读确认

- 原路径：两种阅读器的重读绕过确认，失败态可从 `toggle` 启动合成；EPUB 首次重读可能传入空正文并清断点，PDF 重读可能恢复旧段落。
- `ReaderView`、`PDFPages` 共用 `SpeechStartDialogs` 和 `SpeechReader.request`，无 Key 先提示设置；只有明确同意才启动新会话，取消仅丢弃请求。EPUB 普通启动和重读共用按需提取路径，提取失败可重试。PDF 从确认时的当前页取文，确认弹窗不再依赖自动隐藏的工具栏。重读在检查正文和复查 Key 后清断点；播放控制不读取页文字、不弹确认。
- `Tests/SpeechTests.swift` 新增 5 项离线测试：缺 Key、取消绑定与断点、播放控制路由、确认后 Key 丢失或空正文、普通续读与重读的首段请求。使用注入的假 Key 和已有 `StubURLProtocol` 拦截自写两段文字，模拟 401，不使用真实 Key、私人书籍或联网合成。
- `xcrun simctl list devices available` 无启动设备，复用 iPhone Air / iOS 27.2；`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过。`xcrun xcresulttool get test-results summary` 和 `tests` 核查 `Test-AIReader-2026.12.30_23-48-17-+0800.xcresult`：124 通过、0 失败、0 跳过。构建有通用模拟器占位设备版本提示；xcresult 记录 4 条主线程同步激活/停用音频会话的运行时警告，留待 04 复核。
- EPUB 提取与 PDF 取页核对了源码调用链，未端到端操作弹窗、加载实书或验证真机出声。02 EPUB 异步退出未开始，提取期间停止、离开或重启仍需验证。

## 2026-12-31 · 02 EPUB 异步退出

- 起点 `ddcc054`。原 `ReaderView.beginSpeech` 由未保存句柄的任务启动，等待 EPUB 正文后直接写缓存、启动朗读；停止或退出不能取消提取，旧重读可能清掉断点。
- `ReaderView` 在明确确认时同步调用 `SpeechReader.startEPUBAfterConsent`，复用 `loadTask` 管理提取、分段和合成。主按钮停止、菜单停止、离开阅读器和新确认都走 `stop()`；主动返回和辅助功能退出在退出动画前停止加载。提取前后检查取消，只有有效结果才能交接分段并回填正文和锚点。保留 01 的确认及正文、Key 复查，未改 Readium 提取算法。
- `Tests/SpeechTests.swift` 新增 5 项离线测试。用受控 continuation 让已取消提取返回成功或失败，覆盖任务尚未执行时退出、提取中停止或离开、重读确认前后与旧失败晚到、快速续读后旧重读晚到、提取失败再确认重试。使用注入的假 Key 和 `StubURLProtocol` 拦截自写短句的请求并返回 401，未访问真实密钥、私人书籍或联网合成。
- `xcrun simctl list devices available` 无已启动设备，复用 iPhone Air / iOS 27.2；`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过。`xcrun xcresulttool get test-results summary` 和 `tests` 核查 `Test-AIReader-2026.12.31_00-16-17-+0800.xcresult`：129 通过、0 失败、0 跳过，新增 5 项均通过。构建有通用模拟器占位设备版本提示，xcresult 有 9 条主线程同步激活/停用音频会话警告，留待 04。
- 离开路径核对了视图调用和服务取消行为，未端到端验证退出动画、真机或实书播放。忽略取消的底层提取仍可能占用资源直至返回，性能和取消响应归 07。下一项 03 书架移除未开始。

## 2026-12-31 · 03 书架移除

- 起点 `9b75035`。原 `LibraryView.removeBooks` 保存后读取已删除模型的 ID 和显示标题，且分别按书籍、封面字段精确匹配文件名，可能误删仍在使用的副本。
- 确认弹窗只保留值。`BookRemovalService` 在确认时重新查询书架，删除前快照实际目标 ID、提示和去重后的文件名，合并书籍与封面引用并忽略大小写。保存失败回滚，不清进度、不操作文件；成功后才清阅读和朗读进度。仅处理 `BookImportCommitter.isCopyName` 认可的 UUID 副本，拒绝符号链接及非普通文件；缺失视为已清理，目录或文件访问失败登记到原重试队列。
- `Tests/BookRemovalServiceTests.swift` 新增 8 项，使用 SwiftData 内存库、进度回调和模拟文件操作，覆盖单本、批量去重、跨字段与大小写共享、新增在架引用、保存回滚、文件和目录失败、非法路径与过期确认。首轮全量 135 通过、1 失败；`xcodebuild test -only-testing:AIReaderTests/BookRemovalServiceTests/testUnsafePathsNeverReachFileOperationsOrRetryQueue` 定位到含空字符的 `x\0.txt` 读回为 `x`，原路径分隔符检查不足，改为共用上述副本名校验后全量复验通过。
- `xcrun simctl list devices available` 无启动设备，复用 iPhone Air / iOS 27.2。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过；`xcrun xcresulttool get test-results summary` 和 `tests` 核查 `Test-AIReader-2026.12.31_00-54-44-+0800.xcresult`：137 通过、0 失败、0 跳过，新增 8 项均通过。构建仍有通用模拟器占位设备版本提示。
- 未端到端验证弹窗、真机或真实书籍移除；非标准旧文件名仅保护引用，不主动清理，可能留存。04 朗读断点未开始：核对非末段 Key 不可用、播放失败和真正完成的分支、启动失败时的音频会话释放；`SpeechTests.swift` 仍报 9 条主线程同步激活/停用音频会话警告，复核 `SpeechReader` 的 `setActive` 调用。

## 2026-12-31 · 04 朗读断点与播放失败处理

- 起点 `26ed197`。原 `SpeechReader` 忽略 `prepareToPlay()`、`play()` 和结束回调的成功标志，没有解码错误分支；非末段取不到 Key 也按完成清断点。首次合成前即激活音频会话，未激活时 `stop()` 也无条件停用，失败时可能留下会话或预取。
- 保留 01 确认重读的主动重置和 02 提取取消。起播成功才进入播放态、写入当前断点并预取；成功结束非末段先保存下一未读段，缺失或空白 Key 即失败，不使用缓存续播。仅成功结束末段按完成清除进度。停止不写回加载中的跳段目标；按播放器身份过滤过期回调，暂停时不因成功回调推进。合成、激活、准备、播放、恢复及解码失败统一停止并解绑播放器，取消任务、清预取、恢复锁屏，对已激活会话请求停用。
- `Tests/SpeechPlaybackTests.swift` 新增 12 项离线回归，注入合成、播放器、Key 与会话替身。首次 `xcodebuild test -only-testing:AIReaderTests/SpeechPlaybackTests` 暴露闭包隔离编译错误，标明 `@MainActor` 后，空初始化的播放器替身导致 9 项崩溃。改为以内存中两个静音采样的 WAV 调用指定初始化器，定向复验 10 项通过，再补非末段失败与续播合成失败两项。未读取真实密钥、私人书籍或联网合成。
- `xcrun simctl list devices available` 无启动设备，复用 iPhone Air / iOS 27.2。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过；`xcrun xcresulttool get test-results summary` 和 `tests` 核查 `Test-AIReader-2026.12.31_01-33-59-+0800.xcresult`：149 通过、0 失败、0 跳过，其中原 `SpeechTests` 34 项和新增 12 项均通过。构建有通用模拟器占位设备版本提示。
- 交接 **04b**：`xcrun xcresulttool get object --legacy --format json` 核对 03 的 `00-54-44` 结果，9 条 `testWarningSummaries` 都是 `SpeechTests` 主线程激活/停用提示，含空正文、退出等未播放路径。本项延后到播放器初始化成功才激活，并跳过未激活时的停用；本次结果的运行时和测试警告为 0，因离线失败路径未到激活、播放测试注入替身，不能证明实际播放无阻塞。生产 `setActive` 仍同步，异步 API 需 iOS 27+；兼容 26.1、会话串行化、停用失败及过期操作处理交由调度另开单项，之后为 05 设置持久化。未验证真机出声、打断恢复或后台连续性。

## 2026-12-31 · 04b 朗读音频会话并发

- 起点 `57b0e93`。`SpeechReader` 的起播、恢复及释放在主线程同步调用 `setActive`。核对本机 iOS 27.2 SDK 的 `AVAudioSession.h`，异步激活和停用需 iOS 27+；保留部署目标 26.1，新增 `SpeechAudioSession`，用专用 `DispatchSerialQueue` 作为共享 actor 的执行器，串行调用 `setCategory` 和 `setActive`。
- `SpeechReader` 在等待激活前登记会话 ID，恢复也纳入 `loadTask`，取消后不再起播、预取或更新断点。停止先解绑并停止播放器，再异步释放；已取消的排队激活直接跳过，晚到的成功仍配对释放，仅最后一个持有者释放时停用。停用失败后分别等待 100 毫秒、1 秒重试，新播放激活后旧重试失效。保留 01 确认、02 提取取消和 04 断点规则。
- `Tests/SpeechPlaybackTests.swift` 新增 11 项离线回归。替身在生产队列断言非主线程，可阻塞或拒绝指定调用，覆盖激活中停止、跳段和打断、过期失败、快速重启、打断恢复许可与失败、停用重试及多持有者交接。未使用真实密钥、私人书籍或联网合成。
- `xcrun simctl list devices available` 无已启动设备，复用已有 iPhone Air。`xcodebuild test -only-testing:AIReaderTests/SpeechPlaybackTests` 在 iOS 27.2 首轮 21 项通过；补充跳段及多持有者后在 iOS 26.5（`CE97CBA4-7DFE-4083-AE09-3E56604BA7D8`）23 项通过。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 在 iOS 27.2 构建、全量测试通过；构建仍有通用模拟器占位设备缺少系统版本的工具提示。
- `xcrun xcresulttool get test-results summary`、`tests` 及 `get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_07-02-28-+0800.xcresult`：160 通过、0 失败、0 跳过，含 `SpeechTests` 34 项和 `SpeechPlaybackTests` 23 项；全量与两次定向结果均无运行时、测试及构建警告。未验证真机打断、耳机切换、后台播放或其他音频音量恢复；若系统连续三次拒绝停用，仅记录错误，不能保证会话已释放。
- 交接 **05 设置持久化**（未开始）：检查钥匙串保存与清除返回状态及设置页反馈，用注入失败验证不误报成功，不读取真实密钥。保留既有非本项改动，整轮收口前不推送。

## 2026-12-31 · 05 设置持久化

- 起点 `f90acbb`。原 `SpeechKeychain` 未向调用方反馈更新、新增或清除失败；设置页在连接通过后即显示成功，缺少朗读权限也会替换旧值，清除时先清空输入，在途验证还能重新写回。
- `SpeechKeychain` 仅在更新返回 `errSecItemNotFound` 时新增，保留 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`。空白保存不再触发清除；清除仅在成功或本就不存在时视为完成。`SettingsTabView` 使用 `SpeechKeySettings` 管理验证及结果，缺少 `tts:write` 不写入，失败保留输入供重试。编辑或确认清除会取消旧验证，晚到的成功或失败均不再生效。保留安全输入、焦点释放及清除确认，不回显底层传输错误文本。
- `Tests/SpeechKeySettingsTests.swift` 新增 10 项，注入虚构权限响应、延迟验证和内存钥匙串操作，覆盖新增与替换失败重试、并发重复项、空白输入、权限与验证失败、清除失败重试与缺项、过期结果。未访问真实钥匙串、真实密钥或私人书籍，未联网合成或调用收费服务。
- `xcrun simctl list devices available` 无已启动设备，复用 iPhone Air / iOS 27.2。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 构建及全量测试通过。`xcrun xcresulttool get test-results summary`、`tests` 和 `get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_07-14-11-+0800.xcresult`：170 通过、0 失败、0 跳过，含新增 10 项、`SpeechTests` 34 项和 `SpeechPlaybackTests` 23 项，结果包无构建及测试警告。构建仍有通用模拟器占位设备缺少系统版本的工具提示。未端到端操作设置页，真实钥匙串持久化、键盘和界面反馈待真机验收。
- 交接 **06 长文分段**（未开始）：对照本轮 `swiftc -O` 300 万 UTF-16 单元、12 万段基准，核查 `SpeechSegmenter` 的段落数组、无标点长句和取消响应，回归 Unicode 边界及 UTF-16 偏移。保留非本项改动，整轮收口前不推送。

## 2026-12-31 · 06 长文朗读分段

- 起点 `83706e1`。旧版先收集整本段落、单段全部句子和长句硬切数组，逐字桥接并重复计算当前片段字素数；`SpeechReader` 已在后台返回及主线程发布前检查取消，但停止后分段本身仍会跑完。
- `SpeechSegmenter` 直接扫描原文 `Character`，按 CR、LF、CRLF 和既有句末标点切片，保留段首与句首空白处理、段内短句合并和长句独立尾段。硬切按字素取片，UTF-16 起点从原文和各片长度累加，不再生成中间数组。扫描每 512 个字素、裁剪空白、逐片硬切和返回前检查取消，取消则丢弃所有分段。未改播放发布或断点存储逻辑。
- 同机 macOS `swiftc -O -swift-version 6` 分别编译起点和最终 `SpeechSegmenter.swift`，复用原 `build/segment-baseline.meDE3x/Bench.swift`，另将重复内容改为单字「长」作无标点对照。`/usr/bin/time -l` 每组新旧各 3 次独立进程，分别取 `details(of:)` 时间及进程 `peak memory footprint` 中位数，默认上限 600。入口、探针及 `final-results.txt` 留在本地忽略目录 `build/segment-06.PBu3ZM/`，原基准不变。

| 自造输入（UTF-16） | 新旧输出段数 | 耗时（旧 → 新） | 峰值字节（旧 → 新） |
| --- | ---: | ---: | ---: |
| 空 | 0 | 约 2 → 2 微秒 | 1,687,936 → 1,720,704 |
| 100 万，分段 | 40,000 | 0.824 → 0.192 秒 | 17,154,504 → 13,189,552 |
| 300 万，分段 | 120,000 | 2.412 → 0.551 秒 | 49,201,584 → 37,388,696 |
| 300 万，无标点 | 5,000 | 15.873 → 0.373 秒 | 28,213,704 → 21,742,000 |

- 同编译条件 `Cancel.swift` 单次探针，后台任务发出开始信号约 20 毫秒后取消，从 `cancel()` 到得到返回值：12 万段 2.378 秒 → 0.221 毫秒，无标点 16.210 秒 → 0.108 毫秒。旧版仍返回全部分段（播放器另有拦截），新版均返回 0 段。只是本机采样，不保证调度时延；仍需保存输入及完整输出，不能据此推断 iOS App 峰值、泄漏或真机表现。
- 离线固定种子对照：常规混排及加入 U+200B 的各 10,000 例与旧版一致。额外混入孤立组合符、ZWJ 和变体标记的 10,000 例中 349 例不同；将旧版仅硬切改为 Swift 字素切片后差异归零。例如旧 `NSString` 硬切 `🇨🇳` 后紧跟 U+0301 时可能重复第二个区域指示符，新版保留完整字素。极端组合若曾触发旧版异常硬切，旧段号可能对应不同内容，不迁移断点。
- 新增 `Tests/SpeechSegmenterTests.swift` 10 项和 `Tests/SpeechPlaybackTests.swift` 1 项，覆盖混合换行和空白、句子合并、混合字素及 UTF-16 位置、硬切尾段续读、多段、预取消、扫描/裁剪/硬切/最终返回取消及停止后快速重启。使用自造文本和播放替身，未接触真实密钥、私人书籍或联网合成。
- `xcrun simctl list devices available` 无已启动设备，复用 iPhone Air / iOS 27.2。`xcodebuild test` 首轮新增定向 9 项通过，补两项后 `SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 构建及全量通过。`xcrun xcresulttool get test-results summary`、`tests` 和 `get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_07-41-51-+0800.xcresult`：181 通过、0 失败、0 跳过，含分段 10、播放 24 和原 `SpeechTests` 34 项，无运行时、测试及构建警告；构建命令仍有通用模拟器占位设备缺少系统版本的工具提示。未实测真机朗读、整机内存及续播体验。
- 交接 **07 EPUB 提取**（未开始）：核查一次收集全部元素和反复计算正文 UTF-16 长度的代价，用自造内容验证锚点、取消及峰值；保留 02 的过期任务拦截和 06 的分段偏移与取消行为。保留本地基准和非本项改动，整轮收口前不推送。

## 2026-12-31 · 07 EPUB 朗读正文提取

- 起点 `62f7fd1`。`ReaderView` 确认后经 `SpeechReader.startEPUBAfterConsent` 调用 `ReadiumPublicationService.extractSpeechContent`。旧版 `content.elements()` 经 Readium 3.11.1 的 `sequence().reduce` 留下全书元素数组，每次插入锚点又计算已拼接正文的 `utf16.count`。02 会挡住过期发布，但不停止这些计算。
- 改为 `EPUBSpeechContent.extract(from:)` 直接逐个读取 `ContentIterator.next()`，只跳过非文本、nil 或空串；保留纯空白、原始换行、章节和段落 locator。元素之间另加一个 LF，按 LF 和每段的 UTF-16 长度累加。打开前后、每次读取前后和返回时检查取消。Readium 的 `sequence()` 捕获迭代错误后会再次读取；现在取消或迭代抛错均返回 nil，不发布前缀，非取消失败沿用现有无内容提示和重新确认入口。未改 02 的发布防护、06 的分段逻辑或其他提取入口。
- 独立探针：复用 iPhone Air / iOS 27.2，`xcrun --sdk iphonesimulator swiftc -swift-version 6 -O` 编译，链接同一批项目 Debug 模拟器 Readium 对象。用 `xcrun simctl spawn` 各跑 3 个独立进程，分别取进程内单调时钟耗时和返回时 `TASK_VM_INFO.ledger_phys_footprint_peak` 字节中位数，峰值包含进程自身。代码、生成器、自造 EPUB、`compare.sh` 和 `results.txt` 留在本地忽略目录 `build/epub-07.xBnIoZ/`，未改原基准。
- 元素探针从起点源码抽取旧拼接循环，对照仅累加偏移但保留数组的版本和最终实现。按需生成每章 250 个 Readium 元素，含多片段中文、Latin、组合符、非 BMP、ZWJ 表情、CRLF、纯空白、带或不带说明的 SVG；计时含生成，不含开书及 XHTML 解析。另用自造 12 章 EPUB（每章标题和 250 个混排段落）直接调用新旧 `extractSpeechContent(at:)`，含打开与解析。正常组新旧正文 UTF-8 与锚点偏移的滚动校验值一致；文件组均返回 12 个不同章节 href。

| 自造输入 | UTF-16 单元 / 锚点 | 旧 → 新耗时（秒） | 旧 → 新进程峰值（字节） |
| --- | ---: | ---: | ---: |
| 无元素 | 0 / 0 | 0.00155 → 0.00152 | 5,081,200 → 5,097,584 |
| 20 章，5,000 元素 | 139,111 / 4,500 | 0.662 → 0.019 | 10,619,016 → 6,359,176 |
| 48 章，12,000 元素 | 336,711 / 10,800 | 3.698 → 0.038 | 19,826,848 → 9,521,288 |
| 12 章 EPUB 文件 | 97,730 / 3,012 | 0.814 → 0.483 | 12,093,624 → 10,651,832 |

- 48 章只改偏移时为 0.040 秒、19,663,008 字节，说明该输入的耗时改善主要来自避免重复计长，峰值改善主要来自不收集整本元素。另在该组第 251 次读取时让任务自取消：旧版仍返回全部正文和 10,800 个锚点，新版返回 nil；从提取开始到返回为 3.705 → 0.00554 秒、峰值 19,826,848 → 5,376,136 字节，并非取消后的响应时延。Readium 仍会解析并缓存当前 XHTML 资源，正在打开、解析或处理单个超大元素时不保证立即停止，完整正文和锚点仍占内存。未量测 App、真机或长期内存。
- `Tests/EPUBSpeechContentTests.swift` 新增 5 项，覆盖混排顺序、空白、逐单元正文、章节/段落锚点与分段对应、过滤、预取消、结尾取消及迭代错误。`Tests/SpeechPlaybackTests.swift` 新增 1 项，旧提取读到第二个元素时快速重启，验证仅新内容写缓存、按原断点播放且旧任务不再读取。仅用自造内容和离线替身，未使用私人书籍、真实密钥或联网合成。
- `xcrun simctl list devices available` 无已启动设备，复用已有 iPhone Air。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 首次测试编译报主线程测试闭包跨隔离域错误，显式指定两处 `@Sendable` 后重跑，构建和全量测试通过。`xcrun xcresulttool get test-results summary`、`tests` 及 `get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_08-00-11-+0800.xcresult`：187 通过、0 失败、0 跳过，含提取 5、锚点 4、分段 10、播放 25、`SpeechTests` 34 项，无运行时、测试或构建警告。构建命令仍有通用模拟器占位设备缺少系统版本的工具提示。
- 交接 **08 PDF 搜索**（未开始）：核查单页全部匹配后才截取剩余配额的路径；用自造密集匹配页验证提前停止、跨页配额、500 与 501 条边界及取消。保留既有基准和非本项改动，整轮收口前不推送。

## 2026-12-31 · 08 PDF 文字层搜索

- 起点 `8657571`，07 全量 187 项通过。原 `PDFSearch.matches` 先为单页全部命中构造摘要，`PDFSearchSheet.find` 再截取剩余配额，旧任务退出时还会无条件清除搜索中状态。修改前用 `UIGraphicsPDFRenderer` 自造单页 PDF（400 行，每行 250 个 x，PDFKit 提取 100,399 个 UTF-16 单元），剩余 500、1、0 条均生成 100,000 条结果；剩余 500 条三次中位数 0.182 秒、进程峰值 32,147,616 字节。
- `PDFSearch` 按剩余条数构建匹配，遇到第一处超额命中即返回 `hasMore`，不为它生成摘要。恰好 500 条时按零配额继续查后页，跳过空页和无命中页，直到第 501 处或文档结束。保留原大小写与变音符号匹配、非重叠顺序、页内编号、UTF-16 范围及前 32 / 后 48 单元摘要与换行替换。`PDFPages` 仍用原页的 `selection(for:)` 跳转。页内每次查找前和返回前检查取消。主线程 `PDFSearchState` 在读页前后核对任务取消、查询词和轮次，旧任务不能覆盖新结果、截断提示或结束新查询的加载状态。
- `xcrun --sdk iphonesimulator swiftc -swift-version 6 -O` 分别编译起点与最终搜索代码（不含 SwiftUI 视图）。`xcrun simctl spawn` 在同一 iPhone Air / iOS 27.2 模拟器交替启动新旧独立进程，各组各 3 次，分别取单调时钟耗时与返回时 `TASK_VM_INFO.ledger_phys_footprint_peak` 中位数。计时含打开同一份自造 PDF、提取文字、查找和生成结果，旧版还取前缀；不含文件生成、250 毫秒防抖、列表展示与跳转。各组新旧可见数量、溢出判断及页码、范围、编号、摘要字节的滚动校验值一致。探针、样本、`baseline.txt`、`compare.sh`、`final-results.txt` 留在本地忽略目录 `build/pdf-08.KXJoWU/`，原基准不变。

| 剩余配额 | 构造条数（旧 → 新） | 耗时（秒，旧 → 新） | 进程峰值（字节，旧 → 新） |
| ---: | ---: | ---: | ---: |
| 500 | 100,000 → 500 | 0.17652 → 0.06728 | 32,114,824 → 30,312,584 |
| 1 | 100,000 → 1 | 0.17644 → 0.06642 | 32,131,208 → 30,296,200 |
| 0 | 100,000 → 0 | 0.17603 → 0.06600 | 32,114,824 → 30,296,200 |

- `Tests/PDFSearchTests.swift` 新增 9 项，覆盖密集页提前停止、单页和跨页 500 / 501、尾随无匹配页、零配额、清空、Unicode 和摘要、页内及发布前取消、加载期间旧任务退出和 A → B → A 晚返回。`Tests/PDFReaderTests.swift` 扩展同页真实 PDFKit 范围及选区验证。仅用自造内容，未使用私人书籍、真实密钥或联网合成。
- `xcrun simctl list devices available` 确认并复用已启动的 iPhone Air。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 首轮构建和 195 项通过，补齐加载状态竞态用例并调整查询词处理后重跑。`xcrun xcresulttool get test-results summary`、`tests` 和 `get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_08-18-47-+0800.xcresult`：构建及全量 196 项通过、0 失败、0 跳过，含 PDFSearchTests 9 项、PDFReaderTests 15 项，结果包无运行时、测试或构建警告。构建命令仍有通用模拟器占位设备缺少系统版本的工具提示。
- 仍要等待正在执行的 PDFKit 打开、整页文字提取或单次 NSString 查找返回。峰值包含进程自身及 PDFKit，不是 App 内存、泄漏或真机证据。未端到端操作搜索界面或实测真机。
- 交接 **09 阅读器模拟器内存实测**（未开始）：同设备用自造样本重复开关阅读器、翻页、搜索和返回，采样内存并核查持有链。保留既有基准和非本项改动，整轮收口前不推送。

## 2026-12-31 · 09 PDF 阅读器生命周期内存实测

- 起点 `3e04210`；08 的全量 196 项通过是历史基线。先用 `xcrun simctl list devices available` 确认并复用已启动的 iPhone Air / iOS 27.2（24B8117，Xcode 27.2）。为 08 Debug 构建使用独立 bundle ID 和数据容器 `com.maizedev.aireader.lifecycle.pdfrunXiFV5J`，业务 dylib 的 SHA-256 与原构建一致。仅导入自造的 80 页、105,979 字节文字层 PDF；未操作原 App 数据、私人书籍或密钥，未联网合成、外发、清缓存或抹除模拟器。
- UI 驱动每轮打开同一本书，拖动三次并确认换页，搜索唯一词、点结果并确认跳页，再回书架静置 12 秒。用 `proc_pid_rusage` 采实际 AIReader 进程 PID 74783 的 `ri_phys_footprint`，核对可执行路径与启动时间。共 4,552 个样本，间隔中位 107 毫秒、最大 116 毫秒；书架 14 秒基线中位 41.92 MiB（41.83–42.00）。下表的峰值为打开至回架期间的最高采样值，不是绝对瞬时峰值，也不是测试宿主、整台设备或真机的内存。

| 轮次 | 搜索目标页 | 打开至回架采样峰值（MiB） | 回架静置 12 秒末 5 秒中位（MiB） |
| --- | ---: | ---: | ---: |
| 热身 | 7 | 212.33 | 79.61 |
| 1 | 16 | 246.25 | 106.63 |
| 2 | 25 | 286.30 | 143.60 |
| 3 | 34 | 330.63 | 179.60 |
| 4 | 43 | 358.21 | 210.19 |
| 5 | 52 | 374.83 | 239.67 |
| 6 | 61 | 414.93 | 266.38 |
| 7 | 70 | 452.71 | 316.22 |
| 8 | 79 | 482.72 | 343.28 |

- 末轮另静置 60 秒，采样范围 343.21–343.28 MiB，末 5 秒中位 343.21 MiB，仍比基线高 301.28 MiB（按未舍入值计算）。同一进程回架后逐轮滞留，幅度明显超出采样波动；该序列未见占用回到基线，但不等同于泄漏。
- 另启隔离 App（PID 75736），用 `leaks --outputGraph=… --noContent` 分别采集冷书架、43 页的搜索结果列表、点结果跳页后回架约 24 秒的对象图。三次核对路径、PID 与启动时间。`heap` 的 `All zones` malloc 堆分别为 19,538,648、92,568,701、90,116,909 字节；与上表不是同一进程，也不是同一测量口径。
- 搜索中可见实际 `PDFView` 子类 `ContinuousPDFView`、`PDFPages.Coordinator`、`PDFViewPrivate` 和 `PDFViewController`，回架图中未见这些条目。两份 `PDFDocument`，以及 `PDFDocumentView`、`PDFControls`、`PDFMarkup`、`PDFSearch` 和 `PDFSearchState` 各有一个实例在两图地址一致。`PDFDocumentView` 不是 `ContinuousPDFView`；前者在回架图有 `NavigationStackHostingController<AnyView>.__strong _modalPreservedFirstResponder` 入边。一份文档有 `PDFSearch.__strong document` 入边，上游可见搜索结果闭包、SwiftUI `ForEachState` 与集合列表协调器；另一份文档及 `PDFControls`、`PDFSearchState`、`PDFMarkup` 可经同一结果闭包的未知布局路径追溯。未知布局和运行时边可能含保守扫描，不能证明整条链均为强引用、存在引用环或任务仍在执行。
- 源码核对 `LibraryView` → `ReaderView` / `PDFPages`：`PDFControls.view` 为弱引用；协调器持有 `parent`，拆卸时 flush 标注、清工具板和 overlay provider、解绑通知。页变更任务弱捕获协调器；恢复页码任务弱捕获 view、短暂捕获 page。搜索 sheet 持阅读文档，`PDFSearch` actor 按 URL 另开并缓存搜索文档。`.task(id:)`、查询词、代次及取消检查防止旧结果写回，但不能立即中断同步 PDFKit 调用。`PDFMarkup` 不直接持有 PDFView，保存任务弱捕获自身，`flush()` 取消并清空任务。本项未修改业务代码或仓库测试。
- 验证：用 `xcodebuild test -scheme PDFLifecycleDriver -destination 'platform=iOS Simulator,id=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17' -parallel-testing-enabled NO` 分别定向运行 `PDFLifecycleDriver/PDFLifecycleTests/testMeasurement`、`PDFLifecycleDriver/PDFLifecycleTests/testGraph`。试跑通过；首次定量跑遇热身后工具栏自动收起，修正隔离驱动后重跑，失败跑不计入数据；首次采图命令漏 `-scheme`，退出 64、未执行测试，以复跑为准。用 `xcrun xcresulttool get test-results summary --path …` 核查 `measurement2.xcresult`、`graph2.xcresult`，各 1 通过、0 失败、0 跳过、0 运行时警告。仅文档变更，未重跑 `./scripts/verify.sh`。
- 样本、驱动、完整命令、结果包和证据保留在本地忽略目录 `build/pdf-09.XiFV5J/`，包括 `measurement2.csv`、`measurement2-summary.txt`、`measurement2-process.txt`、`measurement2.log`、`graph2.log`、`graph2-capture.log`、三份 `.memgraph`、地址清单及 `post-exit-*.trace.txt`。08 基准和非本项改动保持原样。
- 限制与交接：各轮访问的新页不同，另一次启动的对象图只覆盖一轮，无法量化对象是否逐轮累积，也不能区分 PDFKit/SwiftUI 缓存、分配器和渲染滞留与业务泄漏，或外推至真机内存压力。未确认可直接修复的缺陷，建议下一项单独做 TXT/EPUB 生命周期实测；若继续定位 PDF，先做固定同页与逐轮访问新页的对照。导入回滚、PDF 标注保存、朗读连续性和可访问性不在本项验收范围。

## 2026-12-31 · 09b PDF 回架内存滞留归因

- 起点 `7a6f994`。先以 `xcrun simctl list devices available` 确认并复用已启动的 iPhone Air / iOS 27.2（24B8117，`42E34684-F1C0-44C3-A80E-B4DBBD7E6C17`）。复用 09 的隔离 App `com.maizedev.aireader.lifecycle.pdfrunXiFV5J`：核对可执行路径、业务 dylib SHA-256、独立数据容器和唯一 PDF 与 09 自造的 80 页样本逐字节一致。各组重新启动隔离进程，核对 PID 和启动时间；未重装、清数据或改产品，未操作用户 App、私人书籍、密钥或联网服务。
- 复算 09 的逐轮新页组，以同一 `sample` 采 App 的 `ri_phys_footprint`。书架基线取 14 秒中位，每次开书拖动三次并确认换页，回架静置 12 秒取末 5 秒中位，最后另等 60 秒再取末 5 秒中位。固定组每次搜 `AmberOrbit`，验证唯一命中并跳至第 43 页；7 次从 43 滚到 47、2 次从 1 滚到 5，固定的是搜索词和目标，不保证每次恢复同页。不搜索组仅滚动、额外等待 13 秒、确认页码并返回（开书至回架 32–33 秒，搜索组约 31 秒）。三组分别运行一次，采样窗口内未抓图。

| 组别（PID） | 基线至末次静置样本数 / 间隔中位、最大（ms） | 基线（MiB） | 热身、随后 8 轮回架中位（MiB） | 打开至回架最高采样（MiB） | 再等 60 秒末值 / 较基线（MiB） |
| --- | --- | ---: | --- | ---: | ---: |
| 09 逐轮新页（74783） | 4,457 / 107、116 | 41.92 | 79.61、106.63、143.60、179.60、210.19、239.67、266.38、316.22、343.28 | 482.72 | 343.21 / +301.28 |
| 固定搜索（1262） | 4,471 / 107、120 | 40.77 | 80.91、130.58、159.75、187.30、213.25、235.28、267.67、318.07、368.46 | 510.00 | 368.39 / +327.63 |
| 不打开搜索（2251） | 4,573 / 108、116 | 36.75 | 53.25、58.49、58.46、58.58、59.22、60.00、60.07、59.91、60.07 | 229.60 | 60.02 / +23.27 |

- 以上差值按未舍入值算，09 样本数仅计基线开始至末次静置结束。两种搜索从热身回架至第 8 轮平均每轮增加 32.96、35.94 MiB，不搜索为 0.85 MiB。增长不需要逐轮访问新页；不能用这三次单跑判断新旧页面的精确差额，或将剩余的 23.27 MiB 全算成缓存。
- 另起两个进程，各运行 5 次；第 1、3、5 次回架满 12 秒时各留 38 秒采图窗口。下表最后一列取自上面两个定量进程结束采样之后（第 9 次回架约 74 秒），不是同一 PID 的第 9 个点。`heap` 的 `All zones` 是已分配堆字节，不是物理占用。

| 回架对象或指标 | 第 1 次 | 第 3 次 | 第 5 次 | 另进程第 9 次 |
| --- | ---: | ---: | ---: | ---: |
| 固定搜索（3250 → 另进程 1262）堆 MiB | 85.90 | 189.26 | 291.95 | 496.87 |
| `PDFDocument` | 2 | 6 | 10 | 18 |
| `PDFPage`、`CGPDFPageLayout` 各 | 160 | 480 | 800 | 1,440 |
| `PDFSearch`、`PDFSearchState`、结果 `ForEachState`、对应闭包上下文各 | 1 | 3 | 5 | 9 |
| `PDFControls`、`PDFMarkup`、`PDFDocumentView` 各 | 1 | 3 | 5 | 9 |
| `PDFInkOverlay`、`PKCanvasView`、`PKMetalRenderer` 各 | 6 | 18 | 30 | 54 |
| 不搜索（3934 → 另进程 2251）堆 MiB | 25.29 | 25.69 | 25.87 | 26.22 |
| 不搜索组上述各类实例 | 0 | 0 | 0 | 0 |

- 八张回架图均未见 `ContinuousPDFView` 和 `PDFPages.Coordinator`。固定搜索第 1、3 次的文档、搜索状态、结果闭包和画布地址在下一张图仍可见。09 的单轮进程 75736 在 09:20 和 15:27 的两张图也有相同的两份文档、搜索 actor 和结果闭包地址（期间未连续观测）。地址可复用，不单凭地址断言对象寿命。
- 对照 `ReaderFile.pdf` → `PDFReader`（`PDFPages.swift:91`）→ `PDFSearchSheet`（`PDFSearch.swift:118–135`）。结果行使用 `select` 和 `dismiss`，上层选择回调访问阅读文档和控件；搜索 actor 另开文档。`leaks --traceTree` 按 `ForEachState<Array<PDFMatch>, …>` 的 `view + 16` 相邻闭包地址去重，不把 `.Item`、元数据、路径条数算成闭包。首次全树配对重复命中深层分支，改用 `direct.py` 限定入边深度并核对地址：第 9 次有 9 个不同的 160 字节上下文，分别关联一份阅读文档、一个 `PDFSearch`、一个 `PDFSearchState`，并经另一 448 字节上下文关联 `PDFControls` 和 `PDFMarkup`。9 个 actor 各有明确的 `__strong document` 指向另一份搜索文档。上游可见 SwiftUI 列表协调器；另有 `PDFDocumentView` 的 `_modalPreservedFirstResponder` 入边，不能将其当成实际阅读视图。
- `PDFMarkup.swift:71–95` 在浏览态也创建带 `PKCanvasView` 的覆盖层，按页存入 `overlays`。固定搜索末图中 54 个覆盖层有 48 个在反向树中可沿字典追至 `PDFMarkup`，未确认其余 6 个路径。`heap --guessNonObjects` 对 `CGPDFPageLayout[…]` 与 `PKMetalRenderer._shared…` 的推测分配量分别约 176 和 186 MiB；只是堆内大块分配线索，不能相加解释物理增量。`leaks --list` 在两组末图分别报 740,592、798,928 字节，主要为系统类型，不能解释数百 MiB 的可达对象滞留。未知布局闭包和框架路径可能包含保守扫描；尚未证实完整强引用环、框架根因或搜索任务仍在运行。
- 补充对照：各自启动新进程、各跑两次，不点结果，先点搜索栏 `Close` 再点「关闭」，核对仍在滚动后的页码。唯一命中（5379）、空查询（5729）、无命中（6145）两次回架末 5 秒中位分别为 54.00 → 54.47、51.75 → 52.33、53.78 → 54.35 MiB。第二次回架约 14 秒的图均未见文档、搜索 actor、搜索状态、结果列表状态、标注管理器或画布，仍有 1、2、0 个 `PDFPage`。仅是短对照，退出搜索焦点、查询变化、列表更新、跳页和关闭时序并未逐一隔离。
- 验证与复现：新增探针与数据均在本地忽略目录 `build/pdf-09b.HGSBGX/`；沿用 `build/pdf-09.XiFV5J/` 的样本与采样器，不覆盖旧结果。在前者内用新后缀运行 `python3 run.py Fixed-next Browse-next GraphFixed-next GraphBrowse-next`、`python3 runclose2.py Hit-next Empty-next Miss-next`（仅在同一隔离容器、路径及构建仍匹配时）。驱动用 `xcodebuild test -scheme PDFLifecycleDriver -parallel-testing-enabled NO` 定向执行，完整命令见各组 `run.log`。首次补充组 `Hit` 在聚焦时找不到中文「关闭」而失败，保留失败包；按界面层级改为上述两步，仅采用 `Hit-2`、`Empty-2`、`Miss-2` 复跑。`xcrun xcresulttool get test-results summary` 核查最终 7 组各 1 通过、0 失败、0 跳过，`runtimeWarnings` 均为空；测试宿主日志另有系统辅助功能类重复提示。
- `leaks --outputGraph=… --noContent` 采图，`heap --noContent`、`leaks --traceTree` 和 `vmmap -summary` 离线核查。`metrics.py`、`short.py` 对齐事件与 CSV，`inspect.py` 提取堆和反向树，`direct.py` 复核闭包，`overlays.py` 核查覆盖层。以 `all-metrics.txt`、`close-metrics.txt`、`direct-pairs.txt`、`browse-evolution.txt`、`verified.txt` 和各组原图、反向树为准。仅修改两份工作流文档，未重跑 `./scripts/verify.sh`；模拟器不能代表真机或长期内存压力。
- **交接 09c，不在 09b 修复。** 优先收窄 `PDFSearchSheet` 结果行和 `PDFReader` 选择回调的捕获范围，检查点结果直接退出时是否仍需持有搜索会话。按相同流程验证业务对象不再逐轮累积、回架增量接近不搜索对照，并回归跳页选区、取消、再次搜索及笔迹保存。不要仅依据进程占用清框架缓存或改动标注保存策略。

## 2026-12-31 · 09c PDF 搜索点结果后回架释放

- 起点 `21a3d3d`。`PDFSearch.swift` 中结果行只弱引用 `PDFSearchState`，点击后保留首个 `PDFMatch` 值、使旧查询失效、清空结果并结束系统搜索；面板观察选中值，再跳页并关闭。面板只接收 URL、页数和选择回调。`PDFPages.swift` 中回调弱引用阅读视图，只带辅助功能选项和工具栏绑定，由当前视图的阅读文档建立选区并跳转。不改 `PDFMarkup`、保存时机或框架缓存。
- 第一版 `build/pdf-09c.KpUKQo/` 只收窄捕获、清空查询并撤焦。`GraphFixed`（8369）5 次跳页通过，1、3、5 次回架时文档、搜索 actor、标注和画布为 0，但 `PDFSearchState`、结果列表状态和 `PDFDocumentView` 各仍有 1、3、5 个。`leaks --traceTree` 可见搜索环境的文本绑定经 `StoredLocation` 指向状态。采图完成后停止该版后续定量队列，未采用作最终结果。改用 `.searchable` 的 `isPresented` 明确退出搜索，不依赖延时。新探针首次输出名 `Pilot` 与驱动目录大小写冲突，未执行，改用 `Pilot-2`，两次回架末图上述对象均为 0。
- `xcrun simctl list devices available` 后复用已启动的 iPhone Air / iOS 27.2（24B8117，`42E34684-F1C0-44C3-A80E-B4DBBD7E6C17`）。最终证据在本地忽略目录 `build/pdf-09c.goRJRH/`。新 DerivedData、独立 bundle `com.maizedev.aireader.lifecycle.pdfrungoRJRH` 和数据容器，`xcodebuild` Debug 日志确认编译两份改动源码，`shasum -a 256 -c source.sha`（从仓库根指定文件路径）确认与交付源码一致。构建与安装的业务 dylib 逐字节一致，SHA-256 `f2ad83479a5930361d28cad7e1d648496f0d08f48ae79e2037a8fc7100cab26e`，不同于 09b。各进程检查路径、PID、启动时间，唯一 PDF 与 09 自造的 80 页、105,979 字节样本逐字节相同。未操作用户书籍或密钥、调用收费服务、清数据或覆盖旧探针。
- 09b 的 UI 流程仅改 bundle；`python3 run.py Fixed Browse GraphFixed GraphBrowse`（重新运行须用新后缀）分进程调用 `xcodebuild test -scheme PDFLifecycleDriver -parallel-testing-enabled NO`。沿用 09 的 `sample` 采 App 的 `ri_phys_footprint`。书架基线 14 秒中位，每次开书拖动三次确认换页，固定组搜 `AmberOrbit`、确认唯一结果并点到第 43 页，纯浏览额外等 13 秒。回架静置 12 秒取末 5 秒中位，热身加 8 轮后再静置 60 秒取末 5 秒中位。采样窗口内不抓图，见 `metrics.py`、`metrics.txt` 和各组 CSV、`run.log`。

| 组别（PID） | 样本数 / 间隔中位、最大（ms） | 基线（MiB） | 热身、随后 8 轮回架中位（MiB） | 打开至回架最高采样（MiB） | 再等 60 秒末值 / 较基线（MiB） |
| --- | --- | ---: | --- | ---: | ---: |
| 固定搜索（10470） | 4,479 / 106、188 | 36.49 | 57.02、57.52、57.91、59.75、62.58、68.46、72.83、72.17、74.44 | 233.08 | 74.52 / +38.03 |
| 纯浏览（11287） | 4,616 / 107、118 | 36.38 | 52.38、52.72、52.89、54.11、54.85、54.83、60.71、60.36、59.96 | 226.78 | 59.83 / +23.45 |

- 09b 两组分别为 +327.63、+23.27 MiB。此次固定组从热身至第 8 轮平均每轮增量 2.18 MiB（09b 为 35.94），纯浏览 0.95 MiB。固定组 8 次从 43 滚到 47、1 次从 1 滚到 5，恢复位置与 09b 不完全相同。各单跑一次，搜索仍比纯浏览多约 14.58 MiB，未逐字节归因，不能推断零泄漏。
- `leaks --outputGraph=… --noContent`、`heap --noContent`、`inspect.py` 和 `check.py` 核对 `verified.txt`、各图 `stats.json`、堆统计及地址。独立进程固定搜索（12073）及纯浏览（12786）第 1、3、5 次回架约 13 秒各采一张，另取上述定量进程第 9 次回架约 74 秒的图。8 张图中 `PDFDocument`、`PDFSearch`、`PDFSearchState`、结果 `ForEachState`、`PDFControls`、`PDFMarkup`、`PDFDocumentView`、`PDFInkOverlay`、`PKCanvasView`、`PKMetalRenderer` 均为 0（09b 固定组末图 18 份文档、9 组搜索与标注、54 个画布）。`PDFPage` 固定组均为 0，纯浏览为 0、1、5、另进程 0。两组末图 malloc 堆为 35.34、26.21 MiB；`leaks` 仍报 774,320、796,352 字节，主要为系统类型。堆分配量不是物理占用。
- `python3 reopen.py Reopen-1`（13549）同一次阅读内，搜到第 7 页后取消并关闭，确认仍在第 1 页；再两次打开搜索，无旧结果，分别跳至第 52、25 页，回架末图目标对象为 0。`xcrun xcresulttool get test-results summary` 核查最终构建的 6 组 UI 结果包（含短跑及重开）各 1 通过、0 失败、0 跳过、0 运行时警告。独立构建日志有未依赖 AppIntents 而跳过元数据提取的提示。
- `PDFSearchTests` 新增扫描中选中、重复点击与迟到页的回归，扩展任务取消断言；`PDFReaderTests` 新增同一阅读视图两次搜索的 PDFKit 选区及内存 SwiftData 跨上下文读回笔迹。`SIMULATOR_UDID=42E34684-F1C0-44C3-A80E-B4DBBD7E6C17 ./scripts/verify.sh` 通过。`xcrun xcresulttool get test-results summary`、`tests`、`get object --legacy --format json` 核查 `Test-AIReader-2026.12.31_17-03-46-+0800.xcresult`：198 项通过（PDF 搜索 10、阅读器 16），0 失败、0 跳过，结果包无运行时、测试或构建警告。命令行仍提示通用模拟器占位设备缺少系统版本。
- **交接 10 TXT 生命周期测量（未开始）**。09b 的业务对象逐轮滞留在本次模拟器序列未再复现。UI 驱动核对的是页码，选区内容和笔迹由离线测试覆盖，未验证真机高亮视觉、手写操作、长期内存和其他系统版本。


## 2026-12-31 · 真机反馈：朗读前往设置后重开 EPUB 崩溃

- 读取用户 Xcode 已暂停进程的 `process status`、`bt 90`：主线程 `EXC_BREAKPOINT`，UIKit 自定义转场在导航布局时启动。原路径同时切 Tab 和 dismiss。EPUB/TXT 与 PDF 的缺 Key 和朗读失败提示统一由 `SpeechStartDialogs` 处理，先登记跳转并 dismiss，消失后才切设置，不加延迟、不移除书架缩放。
- `xcrun simctl list devices available` 后复用 iPhone 18 Pro / iOS 27.2。隔离包、自造 EPUB、`build/reopen.Z7RZQi/` 内 `bash build.sh`、`bash ui.sh`（从仓库根调用脚本路径，传入各轮名称）：初次键盘遮挡 Tab，改为输入占位文字、点清除并取消以收键盘。修复前 `before2` 第一次重开即崩溃，模拟器报告与真机同为 `UIViewControllerTransitioningRunCustomTransitionWithRequest` 调用栈。修复后 `route` 同一 UI 用例连续 3 轮开书 → 朗读 → 前往设置 → 输入并收键盘 → 回架重开 → 正常返回，1 项通过，0 运行时警告。未保存占位文字、未联网。
- `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过。`xcrun xcresulttool get test-results summary` 核对 18:11:19 结果包，198 通过、0 失败、0 跳过、无运行时警告。构建仍提示通用模拟器占位缺系统版本。用户真机修复后验证及真实保存与合成未执行。

## 2026-12-31 · 10 TXT 阅读器生命周期内存实测

- **范围**：只实测、记录，不改产品。在 `xcrun simctl list devices available` 确认后复用已启动的 iPhone Air / iOS 27.2（24B8117，`42E34684-F1C0-44C3-A80E-B4DBBD7E6C17`）。参照 09c，以 `git archive c760be1` 隔离构建实际 AIReader，使用独立 bundle `com.maizedev.aireader.lifecycle.txtrunozJHAZ` 和数据容器，导入自造长中文 TXT（19,920,000 B，120,000 行，720 万 UTF-16 单元）。未操作用户数据，未用密钥、联网朗读或收费服务。
- **证据入口**：本机 Git 忽略目录 `build/txt-10.ozJHAZ/`，含 `source.commit`、`app-build.log`、`hashes.txt`、`isolated-container.txt`、`fixture.json`。首跑 `Measure-7ewc3u6l/` 的可访问性前缀匹配误中同名按钮，不纳入结论；有效跑使用 `driver-exact.ncpBBO/` 的精确匹配。
- **进程物理占用**：`Measure-_b96fhv8/`（PID 21312）。书架基线 14 秒；热身加 8 轮，每轮开书核对恢复偏移、前翻 4 页、后翻 1 页，再回架静置 12 秒。样本每页 240 UTF-16 单元，每轮净进 720，末轮存到 6480。`ri_phys_footprint` 共 2,619 个样本，间隔中位 / 最大 104.90 / 148.29 ms。基线中位 40.42 MiB；最后额外静置 60 秒的末 5 秒中位 47.30 MiB（+6.88 MiB）。见 `metrics.txt`、`events.txt`、`samples.csv`。

| 指标（MiB） | 热身 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 第 4 轮 | 第 5 轮 | 第 6 轮 | 第 7 轮 | 第 8 轮 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 打开至回架采样峰值 | 60.24 | 60.00 | 60.89 | 61.66 | 61.58 | 62.06 | 61.88 | 61.99 | 61.55 |
| 回架末 5 秒中位 | 45.46 | 45.47 | 47.05 | 47.03 | 47.16 | 47.13 | 47.27 | 47.30 | 47.19 |

- **对象图对照**：`Graphs-jwc82wbu/`（独立冷启动，PID 22991）恢复 6480，五轮后保存 10080。`leaks --outputGraph=… --noContent` 采书架基线 `shelf`、读中 `reading`，以及第 1、3、5 次回架约 12 秒的 `exit0`、`exit2`、`exit4`；采图退出码均为 0，模拟器提示不支持 `DYLD_SHARED_REGION=avoid`。离线分析见该目录下 `analysis.L46wH9CQ/` 的各图 `heap.txt`、`leaks.txt`，及读中 `ctframe.trace.txt`、`speech.trace.txt`；离线 `leaks` 退出码未单独记录。

| 堆或对象指标 | 基线 | 读中 | 第 1 / 3 / 5 次回架 |
| --- | ---: | ---: | --- |
| malloc 字节 | 19,448,032 | 38,377,774 | 23,043,771 / 23,216,195 / 23,169,439 |
| `CFString (Storage)` 字节 | 1,462,736 | 15,866,720 | 各 1,464,832 |
| `CTFrame` / `CTLine` / `CTRun` | 0 / 12 / 13 | 2 / 45 / 70 | 各 0 / 12 / 13 |
| `SpeechReader` / `Optional<TextPage>` SwiftUI 存储 / 对应数组 | 0 / 0 / 0 | 1 / 1 / 1 | 各 0 / 0 / 0 |
| `NavigationStackHostingController<AnyView>` | 1 | 2 | 各 1 |
| 两种尺寸的通用 `Task stack` | 5 + 4 | 11 + 5 | 各 8 + 6 |
| 离线 `leaks` 条目 / 字节 | 46 / 1,472 | 53 / 1,696 | 各 53 / 1,696 |

- **归因与限制**：源码路径为 `ReaderFile.swift` 的异步加载和取消检查 → `ReaderView.swift` 的 `.text(NSString)`、`speechText` 与 `.task` → `TextPages.swift` 的值类型分页、Core Text `CTFrame`、4,096 UTF-16 单元窗口与 `starts` 页首栈；TXT 没有独立的 UIKit 阅读控制器。读中唯一不少于 1 MB 的分配是 14,401,536 B 的 `CFString (Storage)`，与该样本的 UTF-16 正文规模相符；三张回架图均无不少于 1 MB 的分配。正文、分页与阅读宿主均未见逐轮滞留。通用任务栈高于基线但三张回架图同数，不能归属 TXT；离线 `leaks` 数量也未随这三轮上升，并非零泄漏证明。保守指针路径不能证明强引用或完整持有链，malloc 堆不等于物理占用，剩余量不能全部归为系统缓存。
- **验证与交接**：`xcrun xcresulttool get test-results summary` 已核查两组 `result.xcresult`（同目录 `summary.json`），各 1 通过、0 失败、0 跳过、0 运行时警告。09c 的全量 198 项为历史基线，本项未改仓库代码、未重跑 `./scripts/verify.sh`。未覆盖加载中快退、朗读、长时间压力、其他系统或真机。**不启动 10b；第 11 项 EPUB 生命周期实测待接手，尚未开始。** 建议在原时间窗内以独立容器、自造 EPUB 和分离的 footprint / 对象图序列，验证位置恢复并追踪 Readium 会话、控制器与任务。原收口起点 2026-12-31 22:15、截止 22:56（北京时间）不变。

## 2026-12-31 · 真机反馈：本机 Debug 默认朗读 Key

- 朗读与设置共用 `SpeechKeychain.load()`。只在 Debug 且查询返回缺项时使用 `AIREADER_FISH_API_KEY`，不覆盖已保存值，不在查询失败时换 Key，不自动写入钥匙串。清除成功后仅记录禁用标记。Xcode 识别并选中不共享的本机 Run 方案，Test/Profile 不继承，`git check-ignore` 确认方案在忽略范围内。勿将本机方案改为共享。
- `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过。iPhone 18 Pro / iOS 27.2 的 18:17:47 结果包经 `xcrun xcresulttool get test-results summary` 核对 200 项通过、0 失败、0 跳过、无运行时警告；新增两项覆盖回填条件与清除成功/失败。通用模拟器占位版本提示仍在。`xcrun swiftc -O` 单独编译非 DEBUG 的 iOS `SpeechKeychain.swift`，目标文件不含调试变量名或标记名，未整包归档。
- `build/reopen.Z7RZQi/` 的独立 Debug 包用自造 EPUB 与占位值跑 `xcodebuild test`。未签名包未见确认按钮；改为模拟器签名后见确认弹层，首次驱动找不到文字取消按钮，改点弹层外。`signed-ui2` 连续两次启动均进入发送确认并取消，设置清除后再启动提示缺 Key，1 项通过、无运行时警告。没有使用真实 Key 请求服务、发送书籍或测试修复后的真机。此项与 24 小时审查队列独立，不变更其顺序与推送窗口。

## 2026-12-31 · 11 EPUB 阅读器生命周期内存实测

- **范围与版本**：只改两份工作流文档。`xcrun simctl list devices available` 后复用已启动的 iPhone Air / iOS 27.2（24B8117，`42E34684-F1C0-44C3-A80E-B4DBBD7E6C17`）。证据在本机忽略目录 `build/epub-11.X5KbxV/`。`git archive ae77dfd` 提取已提交源码、工程描述与依赖锁，`xcodegen generate`、`xcodebuild build` 用独立 DerivedData 和依赖副本构建 Debug（Xcode 27.2、Readium 3.11.1）。`verified-source.txt` 核对 51 份 Swift 源码及依赖锁；`hashes.txt` 核对构建与安装的 `AIReader.debug.dylib` 逐字节相同，SHA-256 `3a70269ce7998d014c493958e61db11ce73762eabda72df013bbfb3dc37c3619`。
- **隔离与驱动**：独立 bundle `com.maizedev.aireader.lifecycle.epubrunX5KbxV`、数据容器及 UI 测试工程，白名单环境，不读私人 Run 配置、不用密钥、不触发朗读或外发内容。经 Debug 导入入口导入唯一自造 EPUB（`make.py`、`fixture.json`，30,228 B，64 个等长中文 XHTML 短章，每章一屏）。`run.py` 每组核对容器、样本字节、业务 dylib、App 路径、PID 和启动时间。`xcodebuild test` 单进程串行驱动，每轮核对 WebView 章标题和界面整数百分比，向前滑 4 页再退 1 页，回架静置 12 秒，另核对独立容器内 `ReadingProgress` 的精确 `progression`。重开从上次退出章开始。
- **校准与重跑**：`pilot.xcresult` 校准用例通过。首次 `Measure-rm6jh9l5/` 识别第 1 章后立即拖动，25 秒内未见第 2 章，失败附件仍为第 1 章、0%，不计入统计。未确定首次手势未生效的原因。改用 `driver-stable/`，开书确认后等 3 秒、每次前翻确认后等 1.5 秒，使用快速拖动，重新冷启动完整跑，未放宽位置断言。
- **App 进程采样**：`Measure-99mkflzn/`（PID 50729），不采图。书架 14 秒基线中位 41.81 MiB。热身加 8 轮共 54 次位置核对，第 1 章至第 28 章，末次保存 27/64。`sample.c` 用 `proc_pid_rusage` 采 `ri_phys_footprint`，基线至结束 4,874 点，间隔中位 / 最大 104.78 / 147.25 ms。末轮回架再静置 60 秒，末 5 秒中位 57.35 MiB（按未取整值较基线 +15.53 MiB）。见 `samples.csv`、`events.txt`、`flow.log`、`metrics.txt`。

| 指标（MiB） | 热身 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 第 4 轮 | 第 5 轮 | 第 6 轮 | 第 7 轮 | 第 8 轮 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 打开至回架采样峰值 | 58.91 | 60.88 | 61.33 | 61.39 | 61.67 | 61.64 | 61.49 | 61.52 | 61.44 |
| 回架末 5 秒中位 | 56.19 | 57.14 | 57.24 | 57.39 | 57.41 | 57.41 | 57.49 | 57.49 | 57.35 |

- **无内容对象图**：`Graphs-2ktedjfo/`（PID 54533）冷启动恢复第 28 章，5 轮 30 次位置核对，保存至第 43 章（42/64）。不采 footprint。`leaks --outputGraph=… --noContent` 采书架、首轮读中、第 1、3、5 次回架约 13 秒及末次回架约 161 秒。离线用 `heap --noContent -s`、`heap --addresses`、`leaks --noContent` 和 `--traceTree` 交叉核对，见 `analysis-5g03tq89/`、`secondary-twgr_oyc/`、`crosscheck.txt`。首次离线事件校验同轮两次采图键冲突，`metrics-graph.py` 按图名区分后通过，未改原始数据。

| App 堆指标 | 书架 | 读中 | 第 1 / 3 / 5 次回架 |
| --- | ---: | ---: | --- |
| malloc 字节 | 19,739,056 | 27,760,909 | 27,634,971 / 28,451,731 / 28,525,567 |
| `Publication`、`EPUBNavigatorViewController`、`EPUBNavigatorViewModel`、`EPUBPages.Coordinator`、`PaginationView`、`WebViewServer`、`SpeechReader` | 各 0 | 各 1 | 均为 0 |
| `EPUBReflowableSpreadView`、Readium `WebView`、`WKContentView`、`WKUserContentController` | 各 0 | 各 4 | 均为 0 |
| `NavigationStackHostingController<AnyView>` / SwiftUI 可选任务存储 | 1 / 2 | 2 / 4 | 各轮 1 / 2 |
| 通用 `Task stack` 块数 / 字节 | 9 / 6,400 | 127 / 141,760 | 各轮 48 / 39,552 |
| `WKBackForwardListItem` / `AXRemoteElement` / `CADisplayLink` | 0 / 0 / 0 | 9 / 6 / 6 | 9 / 8 / 1 → 27 / 22 / 3 → 45 / 36 / 5 |
| 离线 `leaks` 条目 / 字节 | 44 / 1,408 | 56 / 1,792 | 各轮 56 / 1,792 |

- **固定章对照**：`Graphs-dxlabost/`（PID 60393，`driver-fixed/`）独立冷启动，连续 12 次开第 43 章，不翻页，每次间隔 5 秒两次核对章号与 66%，保存值均为 42/64。前 11 次回架各等 4 秒，不中途采图。末次回架约 13 / 85 秒两图中，阅读会话、导航控制器与 WebView 均为 0，任务栈均为 55 块，历史条目、辅助功能远程元素和显示链接均为 48、48、12 个，离线 `leaks` 均为 58 条 / 1,856 B。见 `secondary-ucnpvzia/`、`secondary-nvgdgeg8/`。说明这类框架对象的残留不以跨章滑动或中途采图为必要条件；组间轮数与节奏不同，不能直接比较任务增量。
- **归因**：`ReaderView.open()` 经 `ReadiumPublicationService` 用全书进度定位，创建前 1 后 2 预载的导航器；`EPUBPages.Coordinator` 据视口下界回写进度。读中引用图可见导航器 → `Publication`、视图模型 → `WebViewServer`、书页视图 → `WebView`（`WKWebView` 子类）。回架后未见这些实例；通用任务栈高于基线但三次同数，不能代表活跃任务或归属 EPUB。翻页组约 161 秒仍有 45 个历史条目（对象本身共 7,200 B），与固定章组末轮首图 48 个条目的全部引用树均见 WebKit `allItems()` 和 `WebKit Owned`，未见上述阅读会话类型，见 `wk-idle-6avs2jt7/`、`wk-fixed12-375ogsiu/`。辅助功能元素样例指向 AXRuntime 缓存。保守路径不能证明强引用环、增长无界或显示链接仍在运行。
- **验证与交接**：`xcrun xcresulttool get test-results summary`、`validate.py` 核对首跑失败及三组有效 `result.xcresult`，有效组各 1 通过、0 失败、0 跳过、0 运行时警告（`validation-final.txt`）。驱动日志有辅助功能类重复加载提示。8 张图采集退出码均为 0，模拟器提示不支持 `DYLD_SHARED_REGION=avoid`；离线 `leaks` 报非零条目、退出码 1，不是零泄漏证明。仅测 AIReader App，不含 UI 宿主或 WebKit 内容、网络、GPU 子进程。采样可能漏过瞬时峰值，堆字节不等于物理占用，不能把剩余增量全部算作缓存。未测长章内定位、重排、加载中快退、朗读、长期压力或真机。未改仓库代码，未重跑 `./scripts/verify.sh`。**暂无明确业务泄漏证据，不启动 11b 修复。** 建议真机长序列复核框架对象和子进程；下一项优先检查导入失败后的记录与文件回滚一致性。原北京时间 22:15 收口、22:56 截止不变。

## 2026-12-31 · 12 导入失败后的记录与文件回滚

- **发现与修复**（基线 `11b8b58`）：启动重试清理用书架共享 SwiftData 上下文查询时，尚未保存的文件名变更或删除会掩盖数据库仍有效的书籍与封面引用，导致向仍被引用的文件发出移除请求。改用独立 `ModelContext` 查询已保存记录，仍检查共享上下文的待保存引用。未修改导入解析或批次保存策略。
- **回归范围**：内存 SwiftData、离线占位文件和只记录移除请求的替身，覆盖未保存改名、未保存删除、批次保存抛错（仅请求清理本批副本和封面，不更改既有记录或共享上下文待保存状态），以及解析失败结果与成功项同批（成功书籍与封面引用正常入库）。未执行真实文件删除或接触用户书籍。
- **验证**：先用 `xcrun simctl list devices available` 确认可复用 iPhone Air / iOS 27.2。隔离工程以 `xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 构建通过；以 `xcodebuild -scheme AIReader … -only-testing:AIReaderTests/BookImportRollbackSafetyTests … test` 分别运行修前和修后用例。`xcrun xcresulttool get test-results summary` 核对修前 2 通过、2 失败（改名和删除）、0 跳过；修后 4 通过、0 失败、0 跳过。证据在本地 `build/import-12.6Vg7Ik/` 的 `before.xcresult`、`after.xcresult`、`before.log`、`after.log`、`generic-build.log`；完整构建和测试命令见对应日志第 2 行。
- **验证限制**：`./scripts/verify.sh` 会运行全量测试，其中 `Tests/BookImportCleanupTests.swift` 会调用 `FileManager.removeItem`，与本轮禁止真实文件删除的约束冲突，未运行该脚本或全量测试。复制、指纹、实际解析与封面写入失败路径仅静态复核；混合批次用例注入解析失败结果，不运行真实解析器。未做真机验证。
- **交接**：第 12 项本地收口；下一项为 13 PDF 标注保存复核，本会话不启动。原定北京时间 2026-12-31 22:15 起只收口、22:56 截止不变。

## 2026-12-31 · 13 PDF 手写标注保存

- **修前复现**（`67b8c93`）：自造五页 PDF 和 PencilKit 笔画，SwiftData 内存库。让画布先变化、末次回调暂不送达，直接触发页面退场、完成手写或阅读器拆卸所用的 `flush()`，新上下文重开均为空白。同页先建新覆盖层再退旧层时，新画布未继承末笔，旧回调还把两笔覆盖成一笔。第 1、2、1 页连续写入并注入保存失败，画布和模型已回滚，但撤销仍写回中间笔迹，重做未恢复第 2 页。
- **修复**：`PDFMarkup.swift` 在替换覆盖层和立即保存前核对画布，只接受当前覆盖层的回调，退场时先保存再移出索引。保存失败时取消防抖，把撤销栈尾尚未落盘的操作按顺序转为可重做；不回滚其他书籍编辑。`PDFReaderTests.swift` 新增 3 项并扩展清空笔迹失败的用例，核对跨页重做、重复失败、已保存清空操作的撤销重试及新上下文读回。
- **验证**：`xcrun simctl list devices available` 后复用已启动的 iPhone Air / iOS 27.2。`build/ink-13.m8byTF/` 内用 `git archive 67b8c93`、`xcodegen generate --spec isolated.yml`、独立测试包及 DerivedData 构建，不改主工程。`xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 通过（`generic.log`）。逐项筛选不删除文件的 `-only-testing:AIReaderTests/PDFReaderTests/方法名`，完整命令见各日志第 2 行。`xcrun xcresulttool get test-results summary` 核对修前 `before` 2 项失败，加入同页替换后 `baseline` 3 项失败；修后 `after` 和加强断言后的 `final` 各 13 项通过、0 失败、0 跳过、无运行时警告。`get test-results tests` 核实 `final.xcresult` 与 `cases.txt` 逐项一致，核对两份改动的 Swift 文件与隔离工程一致。
- **边界与交接**：`./scripts/verify.sh` 会运行真实删除临时文件的测试（含 PDF 搜索用例），与禁删约束冲突，脚本未运行，全量待补。以上为离线调用时序测试，不是真实滑动、关闭界面、冷启动或真机 Apple Pencil 实测。失败后仍回滚到上次保存，需在本次会话继续书写或离开前用「重做」逐笔重试；沿用 50 步历史上限，不是跨会话草稿。下一项为 **14 朗读连续性**，本会话不启动；北京时间 2026-12-31 22:15 起只收口，22:56 截止。

## 2026-12-31 · 14 朗读连续性

- **修前复现**（`bbac98b`）：`SpeechPlaybackTests.swift` 新增 3 项离线回归。暂停后跳段会直接起播并改写断点；前段结束、预取未完成、下一段尚无播放器时，系统打断结束即使未允许恢复也会起播，耳机断开则等待 3 秒仍未暂停。`before.xcresult` 25 项通过、3 项失败。
- **播放修复**：`SpeechReader.swift` 在排队加载前同步登记下一未读段。已有分段但尚在合成时，暂停取消加载，恢复时重新校验并加载目标；有播放器则沿用原恢复逻辑。暂停中翻页停止旧播放器，恢复前不新发请求、不改断点。替身验证中断后按序播放到末段、命中已完成的预取、末段成功才清断点，以及跳段后旧播放回调和停止重开后晚到的合成结果均未接管新播放。`after.xcresult` 28 项通过。
- **TXT 联动**：`TextPages.swift` 手动翻页回调误用了翻页前的局部变量，改为仅在新页排版成功时传回新页起点。隔离副本用 `probe.py` 增加通知入口驱动实际 `turn`，`TurnProbeTests.swift` 托管视图前翻两次、后退两次。修前显示偏移为 18、36、18、0，朗读收到 0、18、36、18；修后逐次一致（`turn-before` 1 项失败、`turn-after` 1 项通过）。修前探针退场有 UIKit 转场及 IOSurface 提示。探针仅在隔离目录，不是手势端到端测试。
- **验证**：先 `xcrun simctl list devices available`，复用已启动的 iPhone Air / iOS 27.2。本地证据 `build/speech-14.RdqAbF/`，`git archive bbac98b`、`xcodegen generate --spec isolated.yml`，使用独立测试包及 DerivedData。`final-source/` 不含探针，3 份改动的 Swift 文件均与工作区 `cmp` 一致。`xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 通过，`-only-testing:AIReaderTests/SpeechPlaybackTests` 加 `ReaderTests` 4 个纯分页用例，32 项通过、0 失败、0 跳过、无运行时警告。构建有未依赖 AppIntents 的元数据跳过提示。命令见各日志第 2 行；`results.py` 用 `xcrun xcresulttool get test-results summary` 和 `tests` 核对各组结果和最终清单，见 `results.txt`。
- **边界与交接**：`./scripts/verify.sh` 含真实文件删除测试，禁删约束未解除，未运行脚本，全量待补。仅用自造文本与合成、播放和会话替身，未联网、未使用真实密钥或书籍。中途取消后恢复可能重新请求该段；仍需真机检查实际出声、耳机与来电、TXT/EPUB 翻页同步及长期连续性。下一项为 **15 可访问性**，本会话不启动；北京时间 2026-12-31 22:15 起只收口，22:56 截止。

## 2026-12-31 · 15 阅读器与朗读可访问性

- **修前复现**（`a43526c`）：先 `xcrun simctl list devices available`，复用已启动的 iPhone Air / iOS 27.2。隔离 App 以自造 TXT、单页 PDF、朗读状态替身和可切换的旁白环境值驱动视图。工具自动收起后将旁白值从关切到开，PDF 六个主按钮、TXT 返回与字号按钮未恢复；准备中 TXT 点按会停止，但按钮名为「正在生成语音」，PDF 仅称「停止」。`before.xcresult` 1 通过、4 失败；加强几何断言的 `overlap.xcresult` 1 失败：最大动态字体下，六位数段号遮挡字号按钮，单看 `isHittable` 仍为真。截图还见 PDF 图标裁切。
- **改动**：`ReaderView.swift` 在开启旁白时恢复 TXT / EPUB 工具；`PDFPages.swift` 在旁白浏览时保持工具可用。固定尺寸工具图标限制放大幅度，不限制正文；浮动朗读按钮限制在右侧，长段号可折行。`SpeechStartDialogs.swift` 统一整书与单页的动作名称和状态，准备中报「停止朗读」及「正在准备朗读」，播放或暂停时附分段进度。`Tests/SpeechTests.swift` 补五种状态的回归。未改朗读流程、确认或系统设置。
- **界面与截图**：初修 `after` 5 项通过，但长段号仍遮挡中间页码；调整后 `layout` 6 项通过、0 失败、0 跳过。XCUITest 核对按钮名称、值及可点击性，点按停止后恢复「朗读本书」，长按可见「从头重读」「停止朗读」。长按时有 1 条 `_UIGravityWellEffectAnchorView` 加入 `UIHostingController.view` 的层级警告，原因未确认。`xcrun xcresulttool export attachments` 导出截图，检查 `shots-before`、`shots-after`、`shots-layout`：最终样本 `.accessibility5` 下段号、页码、字号控件分开，PDF 主图标完整。
- **构建与单测**：本地 `build/access-15.EGWGly/`，`git archive a43526c`、`xcodegen generate --spec isolated.yml`，隔离包和 DerivedData。`final/` 不含探针，4 份改动的 Swift 文件与工作区 `cmp` 一致。`xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 通过（`generic-layout.log`，有 AppIntents 元数据跳过提示）。逐项选取不删除文件的 `-only-testing`，完整命令见日志第 2 行。`results.py` 用 `xcrun xcresulttool get test-results summary` 和 `tests` 核对结果与单测清单，见 `results.txt`。`unit` 和 `unit-layout` 均为 6 通过、1 失败、0 跳过；新增回归、缺 Key、取消和三项分页通过。
- **交回总控**：唯一失败的 `SpeechTests.testPlaybackControlsDoNotPromptOrReadKey` 在未改源码的 `baseline/` 独立重现（`baseline-test` 1 失败）。测试直接置为暂停，既无播放器也无分段，`resume()` 经 `loadCurrentSegment()` 调用读取 Key 的替身，触发原断言。属基线播放控制问题，本项未改动该逻辑或断言。`./scripts/verify.sh` 包含真实文件删除测试，禁删约束未解除，脚本与全量均未运行。未读真实密钥、未联网合成。旁白环境模拟不等于系统旁白手势或实际播报；EPUB 仅核对共用控件和源码，未在探针中开书。真机焦点、翻页、菜单及大字体验待验。北京时间 2026-12-31 22:15 起只收口，22:56 截止。

## 2026-12-31 · 15b 朗读恢复前校验目标分段

- **复现与原因**：核对 15 的 `unit-layout` 和 `baseline-test` 结果，未改动的 `af8fa45` 隔离副本单跑 `SpeechTests.testPlaybackControlsDoNotPromptOrReadKey` 同样在第 356 行失败。测试直接设为暂停，没有播放器也没有分段；14 新增的无播放器恢复路径在校验目标段之前同步调用了读取 Key 的替身。属于无效目标缺少保护，不是测试时序问题；未证实用户操作会进入该空状态。
- **修复**：`SpeechReader.swift` 的 `loadCurrentSegment()` 先检查目标索引，无效时不读取 Key、不发起加载。原失败用例未改。`SpeechPlaybackTests.swift` 新增主按钮暂停与恢复已有播放器的测试，确认不提示、不重读 Key；暂停翻页用例通过主按钮主动恢复，确认跳段不自动开播、不提前改断点，恢复后只加载目标段。需要新合成时仍按原规则校验 Key。
- **验证**：先 `xcrun simctl list devices available`，复用已启动的 iPhone Air / iOS 27.2。`build/speech-15b.hGY8uH/` 内用 `git archive af8fa45`、`xcodegen generate --spec isolated.yml`、独立测试包和 DerivedData；`cmp` 核实两份改动的 Swift 文件及原 `SpeechTests.swift` 与 `final/` 一致。`xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 通过（仅见未依赖 AppIntents 的元数据跳过提示）。`bash cases.sh` 按方法选取不删除文件的 `-only-testing`，完整命令见 `unit.log` 第 2 行。`python3 results.py before unit` 用 `xcrun xcresulttool get test-results summary` 和 `tests` 核对清单：修前 1 项失败，修后 29 项播放回归及 5 项控制、确认与辅助功能测试全部通过，0 失败、0 跳过、无运行时警告，见 `results.txt`。
- **边界与交接**：仅用自造数据和替身，未用真实密钥、私人书籍或联网合成。`./scripts/verify.sh` 含真实文件删除测试，与禁删约束冲突，未运行脚本及全量测试。真机出声、翻页与中断恢复待验。交回总控最终回归与收口，本项不推送；北京时间 2026-12-31 22:15 起只收口，22:56 截止。

## 2026-12-31 · 16 最终离线安全回归

- **隔离构建**：先 `xcrun simctl list devices available`，复用已启动的 iPhone Air / iOS 27.2。证据在本地 `build/offline-16.zUQj2y/`。从 `git archive 5f1d523` 取 Sources、Tests、project.yml 和 Package.resolved，逐文件比对一致（含 75 份 Swift 文件）。仅在构建目录用独立包标识的 `isolated.yml` 执行 `xcodegen generate --spec isolated.yml`，不复制个人 Scheme。Xcode 27.2 使用最小环境、独立 DerivedData、已有包缓存、`-disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGNING_ALLOWED=NO`。`xcodebuild -scheme AIReader -destination 'generic/platform=iOS Simulator' … build` 通过；完整构建和测试命令见 `generic.log`、`unit.log` 第 2 行。
- **安全边界**：核对 `scripts/verify.sh`、测试辅助函数、初始化、结束回调和间接调用。新包启动前查无数据容器；默认进入书架，空清理队列直接返回，未传模拟器导入参数、未进入设置页。仅用自造数据，导入回滚保留临时样本，文件移除只记录请求；模型变更使用内存库，进度清理仅针对隔离包内随机 ID。设置使用钥匙串与校验替身；播放测试替换合成、播放器和会话，客户端请求由临时会话的 `StubURLProtocol` 拦截。未使用真实密钥、私人书籍或联网合成。
- **执行与核对**：按方法传 `-only-testing`，`-parallel-testing-enabled NO`。`xcrun xcresulttool get test-results summary`、`tests` 和 `get build-results` 读取 `unit.xcresult`。核对 `allow.txt`、命令参数和实际用例名及次数完全一致：184 通过、0 失败、0 跳过、0 预期失败，结果包运行时警告 0。书架、导入与存储 51，PDF 搜索及阅读标注 27，EPUB、TXT 分页与阅读进度 18，朗读与设置 88（含 15 的动作与状态、15b 的原失败断言及暂停恢复）。分组和明细见 `verified.txt`。构建日志有 AppIntents 元数据跳过提示；控制台有工具笔盒默认值缺失、手写服务连接失效、音频解析等诊断，未确认影响；`-1001` 对应重试用例主动模拟的超时。
- **未选入，不计跳过**：212 个测试方法中，28 项在业务路径、`defer` 或测试结束时实际删除文件或目录。见 `excluded.txt`：指纹 6、导入清理 2、导入提交 11、旧库迁移 1、存储用量 1、PDF 文件搜索 2、TXT 解码 4、PDF 文件读取 1。禁删冲突未经用户确认，未运行 `./scripts/verify.sh`，本次不能替代全量。未重跑界面、截图或内存探针；真机旁白、手写、播放及长期稳定性待验。本项仅提交进度与日志，不推送，交总控复核；北京时间 2026-12-31 22:15 起只收口，22:56 截止。

### 2026-12-31 · 朗读体验 1/6：首播等待实测

- 基于 `ae77dfd` 在独立工作树使用 `swiftc -swift-version 6 Sources/Services/Speech/FishAudioClient.swift build/voice-baseline/Probe.swift -o build/voice-baseline/probe` 编译本机临时探针，`python3 build/voice-baseline/run.py` 从私有 Run 配置经管道提供凭据。无重定向、临时 URLSession、只发一次自写中文短句，默认音色、`s3-pro-free`，不传书、不落音频。该命令会联网，非自动化回归项。
- `/apikey/self` HTTP 200、1.02 秒，有合成权限。`/v1/tts` HTTP 200、首字节 88.46 秒，完整响应 90.43 秒、89,161 字节。Mac AVAudioPlayer 静音检测：时长 5.56 秒，发起合成后 90.81 秒 prepare/play 均成功，两秒后播放进度 2.08 秒、峰值 −7.92 dB。未听测，也未验证 iPhone 输出。仅一次样本，不能将延迟全部归因于文本长度或服务端排队。
- 截图 `1/748` 表明已分段；现有路径等整个 MP3 后才启动播放器，且自然段尾会取消尚未完成的预取再发请求。后续分别处理首播与续播、状态与重试。已记录多任务新聊天串行交接规则。仅文档改动，检查相对链接和暂存差异，未改变 App 代码。

### 2026-12-31 · 朗读体验 2/8：缩短正文首段并接用在途预取

- 用户补充完整播放器要求，计划由六项扩为八项。`SpeechSegmenter` 支持单独限制首段；`SpeechReader` 使用 100 个字素，之后恢复 600，仍优先保留整句。续读按原文 UTF-16 位置找包含断点的段，不依赖旧段号；分段边界改变时可能重复该段前部，不跳过未读正文。
- 正常播完先保存下一未读断点并检查 Key，再转交唯一匹配段号和音色的预取任务；已完成直接使用，在途继续等待，预取失败只补发一次。跳段、停止和换声取消过期合成，忽略迟到结果。换声不重启已有播放器。
- `xcrun simctl list devices available` 后复用已启动的 iPhone 18 Pro / iOS 27.2，`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过。XcodeGen、模拟器构建成功；`xcrun xcresulttool get test-results summary` 核对 211 项通过、0 失败、0 跳过、无运行时警告。构建阶段有通用模拟器占位设备版本提示，未阻断。新增离线回归覆盖慢预取、失败补发、取消与换声、旧断点、字素硬切和 EPUB 锚点。
- 未发送书籍，未调用真实合成，未做界面截图、听测或真机验证。仅缩短正文开头的请求，不缩短任意续读目标；仍需先提取和分段，服务端首字节等待及段间停顿仍可能存在。下一项：全局播放会话。

### 2026-12-31 · 朗读体验 3/8：全局播放会话

- `AIReaderApp` 持有 `SpeechReader`，通过 SwiftUI 环境提供给各 Tab 和阅读页。回架只取消本页导航跟随，不取消已授权的提取、分段、合成或播放。会话保留书籍值快照和 EPUB 锚点，不捕获阅读器、导航器或 PDF 文档；重开同一本 EPUB/TXT 优先定位到朗读段。EPUB 首次定位回调不作手动翻页，章节名优先定位标题、整资源目录标题，缺失则显示段号。
- 控制、翻页与失败提示按书籍 ID 和 PDF 页码隔离；确认框说明继续发送和替换行为，换页撤销未确认请求，不把无页码或异页的 PDF 断点移用到当前页。每本 PDF 只留最近一次朗读断点。保留先退出阅读器再切设置的顺序；语速在根视图同步，自定义 ID 在确认新会话后应用，不把逐字输入发给服务。
- 书籍移除保存成功后再停对应会话；清除 Key 成功、主动停止和自然结束释放任务、播放器和会话数据。合成等待遇打断或断开耳机时可保留当前请求，未获恢复许可则准备后暂停，不自动外放。沿用 `project.yml` 已有后台音频和 `.playback`，未添加权限，不能保证系统在未出声的长等待期间持续运行。
- `xcrun simctl list devices available` 后复用已启动的 iPhone 18 Pro / iOS 27.2，两轮 `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 均通过。`xcrun xcresulttool get test-results summary` 核对首轮 217 项，补充章节、失败及耳机断开检查后最终 20:30:57 结果包 219 项通过、0 失败、0 跳过、无运行时警告；仍有通用模拟器占位设备版本提示。离线回归覆盖同书复用、换书及取消、迟到回调、PDF 断点、提取与播放释放、移除回滚及音频打断。
- 未联网合成、传书或听测。回架、切 Tab、重开定位和设置跳转尚需与下一项迷你播放器一起做模拟器界面验证；锁屏、后台长等待、来电和耳机路由仍需真机验证。

### 2026-12-31 · 朗读体验 4/8：迷你播放器、等待与失败反馈

- 使用 iOS 26.1 原生 Tab 底部附件；阅读页在正文、页码与字号栏下单独留位。同书同页隐藏重复的朗读按钮，其他书或 PDF 页保留重新确认入口。首次模拟器截图发现隐藏 Tab 栏后才开始播放会出现双条，改由阅读页显隐控制系统附件，回架和重开均复查只有一条。
- 复用封面缩略图和会话快照；标题或封面暂开详情、停止与从头重读菜单。快进按当前音频实际时间，越过段尾接用下一段预取，不估计未生成的时长，越过末段结束；暂停时快进不自动出声。提取、分段、合成、准备播放分阶段显示，等待 10 秒后提示可取消。失败区分密钥、权限、网络、超时和解码等，不显示底层网络错误详情。重试需再次确认，重新读取原书或原 PDF 页，不持有阅读器，沿用原文位置断点。
- `xcrun simctl list devices available` 后复用已启动的 iPhone 18 Pro / iOS 27.2。首轮测试编译发现书籍移除测试仍调用旧提取方法，同步改名后两轮 `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过（通用模拟器占位设备版本提示仍在）。`xcrun xcresulttool get test-results summary` 核对 21:14:06 结果包：224 项通过、0 失败、0 跳过、无运行时警告。新增快进、预取复用、暂停、末段结束、等待阶段、超时、错误信息和失效重试回归。
- 另用 `build/voice-ui` 的隔离模拟器工程、自造 TXT、占位 Key、延迟失败和内存静音数据做离线检查，未纳入版本库。模拟器操作及截图观察到长等待、超时和重试；`bash build/voice-ui/run.sh` 最终 2 个 XCUITest 通过（21:11:02 结果包）：回架、切笔记、重新确认、暂停、重开、继续、快进、标题菜单停止，以及无 Key 退出后切设置、返回重开与取消等待。复核浅色及深色、大字号截图。隔离 UI 测试起播时有一条主线程激活/停用可能阻塞的警告，未定位具体调用；需后续检查。相对链接和差异检查通过。
- 未调用真实合成或上传书籍，未听测；未覆盖 EPUB/PDF 的模拟器界面、最小系统、VoiceOver 实际播报或真机后台与音频路由。第 5 项继续接入展开播放器。

### 2026-12-31 · 朗读体验 5/8：展开播放器与控制

- 点阅读页或标签栏迷你条的封面、标题展开系统大尺寸播放页，收起不停止共用会话。显示封面、书名、章节或页码、当前分段、已解码音频的已播和剩余时长。支持段内定位、快退 15 秒（最多到段首）、快进 30 秒（越界进入下一段或结束）、上/下一段、分段滑块和输入段号。不估算全书时长，跳转可接用同音色的下一段预取，不合成中间各段。暂停跳段不自动外放，未起播的手动跳转不覆盖断点。
- 语速复用设置项。睡眠定时按实际经过时间，支持取消、替换；到点暂停并释放音频会话，合成中到点则准备好后保持暂停。重读与重试先收起播放器，再从原页面重新确认。音色入口本项只展示当前默认或自定义 ID，第 7 项接入选择和试听。
- 系统联动评估：对照本机 iOS 27.2 SDK 的 `MPNowPlayingInfoCenter.h`、`MPRemoteCommandCenter.h` 与 `AVAudioSessionTypes.h`，有发布当前音频时长和处理播放、暂停、跳转命令的接口。项目已开后台音频，但 `.duckOthers` 会启用混音；不能假定获得系统媒体控制权。为保留现有混播行为且避免未经选择在锁屏展示书籍信息，本项未发布系统元数据、注册远程控制或变更权限。若后续启用，需确认音频独占及书名隐私策略并测试真机路由。
- `xcrun simctl list devices available` 后复用 iPhone 18 Pro / iOS 27.2，首轮及最终 `SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过。`xcrun xcresulttool get test-results summary` 核对最终 21:50:38 结果包：230 项通过、0 失败、0 跳过、无运行时警告。新增 6 项覆盖时间边界、暂停选段、预取复用、PDF 页与跳段、定时暂停和打断、取消与替换。仍有通用模拟器占位设备版本提示。
- 隔离包使用自造 TXT、离线超时及内存静音音频。初测有同名按钮误选、系统确认菜单没有预期取消按钮；限定可见页面并验证同意重读。截图还发现滑块预览值未提交，隔离诊断观察到拖动结束后仍处于编辑状态；改用系统非连续 `UISlider`，增加实际时间变化、分段和精确跳转断言。最终 `bash build/voice-ui/run.sh`（21:46:38 结果包）3 项通过、0 失败、0 跳过，覆盖阅读页与回架、重开、切 Tab、无 Key、取消、失败展开重试、时间与分段控制、语速、音色信息、定时设置与取消、收起、重读和停止。复核浅深色截图和大字号布局。两条起播时激活/停用可能阻塞主线程的警告仍在，结果包未给出调用栈，显式会话操作已在专用队列，未确认具体来源。
- 未请求真实合成、上传书籍或听测；未实测真机、锁屏、后台计时、VoiceOver 播报、最低系统及 EPUB/PDF 播放器界面。定时到期由短时单测验证，系统挂起期间不保证准时唤醒。

### 2026-12-31 · 朗读体验 6/8：中文精选和在线音色库数据层

- 新增 `FishVoice`、`FishVoiceSearching` 与 `FishVoiceCatalog`，未改朗读、设置和播放界面。按 Fish Audio [列表](https://docs.fish.audio/api-reference/endpoint/model/list-models.md) 和 [单项详情](https://docs.fish.audio/api-reference/endpoint/model/get-model.md) 用无凭据 GET 逐条核对 ID、名称、语言与标签：原默认为 Sarah（`en`、`voice_design`、`licensed=false`），不冒充中文精选；星弥、平静从容的讲述者、金、徐达的暖阳磁性男声、小沫2、温暖知性男声为公开 `zh`、`tts`、`trained`、`licensed=true`、`released`，无下架标记。仅存元数据快照，不下载模型、权重、样音或头像；音色可能下架，平台的授权标记不等于用户获得任意用途的许可。[服务条款](https://fish.audio/terms/)对个人非商业使用与付费许可有区分，本项目不据此承诺可商用，发布前须另核对适用条款、语音与内容权利。
- [权限说明](https://docs.fish.audio/developer-guide/getting-started/api-keys-and-scopes.md)列出带凭据查询列表用 `models:read`，合成用 `tts:write`，后者不等于前者。实测公开 `GET /model` 不带 Key 可读，按 `licensed=true`、`language=zh` 每页 20 条，前两页各 20 条，`title=叙事` 返回 14 条。客户端仅匿名查询公开目录，使用临时网络会话，不携带书籍、Key、Cookie；若服务收紧要求，401/403 提示改用精选或自定义，不自动补发密钥。按 `has_more` 和可访问窗口分页，过滤未授权、非公开、下架和退役中等条目，按 ID 去重，不回显底层错误。
- [S3 Pro 模型说明](https://docs.fish.audio/developer-guide/models-pricing/models/s3-pro.md)支持语音库 `reference_id` 与中文，现有 `s3-pro-free` 用于开发、原型与测试，受公平使用限制，非生产时延或零留存承诺。不改模型，不回退付费。未读取真实 Key、合成、上传书籍或验证各音色实际听感。
- `xcrun simctl list devices available` 后复用已启动的 iPhone 18 Pro / iOS 27.2。`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，仍有通用模拟器占位设备版本提示。`xcrun xcresulttool get test-results summary` 核对 21:59:14 结果包：238 通过、0 失败、0 跳过、无运行时警告。新增 8 项离线测试覆盖本地映射、匿名请求与编码、筛选去重、空结果、分页、拒绝访问、限流、超时、网络、解码及取消。未做界面、截图或真机验证，选择和试听留给第 7 项。

### 2026-12-31 · 朗读体验 7/8：音色选择、搜索与试听

- 设置与展开播放器打开同一音色页。选用名称即保存，默认 Sarah 和中文精选按内置 ID 映射，在线元数据必须与 `speech.voice` 一致才显示。高级页兼容已保存的自定义值，新 ID 检查 32 位十六进制格式；可恢复默认。当前已生成段保留原声，合成中换声按原会话授权重新请求当前段，不主动恢复暂停。
- 在线查询由用户提交或翻页触发，不带授权凭据，提示不输入隐私，拦截疑似 Fish Key 前缀。支持中文筛选、去重、错误重试与查询范围提示。切换筛选或关闭时取消旧任务，不拿过期结果覆盖新列表。试听前单独确认固定短句、音色 ID、服务与免费模型，缺 Key 不打断朗读，开始试听后保持原朗读暂停，结束或失败需手动继续。试听单独持有播放器，选择、停止、换页签、退出选择页、进入后台、音频打断或拔耳机时取消，不将试听写入断点。
- `xcrun simctl list devices available` 后复用已启动的 iPhone 18 Pro / iOS 27.2；`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，仍有通用模拟器占位设备版本提示。最终 `xcrun xcresulttool get test-results summary` 核对 22:18:21 结果包：248 项通过、0 失败、0 跳过、无运行时警告。新增 10 项离线单测覆盖名称绑定、搜索过滤与竞争、分页重试、试听用句与模型、权限失败、断点恢复、换声、打断及迟到取消。
- 隔离包 `bash build/voice-ui/run.sh -only-testing:OfflineUI/VoicePickerTests` 使用占位 Key、自造 TXT、假目录和内存静音音频。浅深色及较大字号截图复核后，修正换声说明被隐藏、试听只显示图标，调整设置入口。增加实际键盘输入时复现「加载更多音色」未出现；输入框回写相同值时不再重置查询，定向复测及最终 22:19:27 两项界面测试均通过。覆盖设置与播放入口、缺 Key、确认试听、停止试听、暂停后恢复、关键词、翻页、选用、重启持久化、自定义 ID 和恢复默认。界面测试仍观察到一条主线程激活/停用可能阻塞警告，未确认来源。相对链接及差异检查通过。未使用真实 Key、联网合成、传书或付费；未验证真机、实际音质、后台与 VoiceOver 播报。第 8 项整体验收与安全集成。

## 2026-12-31 · 朗读体验 8/8：统一验收与本地集成

- 北京时间 22:58 确认另一轮审查已停止且无在途写入。以 `main` 的 `7f814c2` 为基点，逐项核对暂存差异并按序接入：`3f953c3` → `b7236d3`、`71293f8` → `97f62b0`、`5907a95` → `3e7a3c2`、`532d786` → `09166e8`、`a7ba9b9` → `959e625`、`174637e` → `cb12047`、`b9efe2c` → `36f6209`。保留双方历史记录，原工程、指纹测试、资源目录与设计目录的本地差异均未纳入。
- 集成时保留 TXT 暂停翻页只更新目标、手动恢复再读取凭据和合成的行为。EPUB 暂停时不让导航校正改写位置；无可用音频时禁用段内时间控制。保留旁白操作入口、独立状态反馈及 PDF 工具限制。自然续播复用在途预取，音频中断和耳机断开时不因请求返回而自动外放。
- 复核新会话、换书或换 PDF 页朗读、失败重试、从头重读的发送确认；PDF 仅限授权页。公开音色查询不附带凭据或书籍；试听单独确认，仅使用固定短句和免费模型，原朗读需手动继续。本项未使用真实 Key、请求真实合成、传书或付费。
- `xcrun simctl list devices available` 后复用 iPhone 18 Pro / iOS 27.2。独立树执行 `bash build/voice8/final-check.sh`，从 `36f6209` 导出快照，核对 Sources、Tests 与预演一致，使用隔离包、已有依赖缓存和指定模拟器执行 `bash scripts/verify.sh`。构建通过，有通用模拟器占位设备版本提示。为遵守废纸篓规则，测试命令用 `-skip-testing:` 排除 28 个会直接删除文件的方法（本地清单 `build/voice8/excluded.txt`）。`python3 build/voice8/audit.py build/voice8/final.xcresult` 核对共 260 项，选入的 232 项全部通过，0 失败、0 测试内跳过、0 结果包警告；非全量验证。
- 隔离包用自造 TXT、EPUB、占位凭据、假目录和静音音频。首次 EPUB 用例未找到自动收起的返回按钮，调整测试等待与唤起工具栏操作后复测通过。`VOICE_TREE=build/voice8/trial bash build/voice-ui/run.sh -disableAutomaticPackageResolution -skipPackageUpdates -resultBundlePath build/voice-ui/ui8c.xcresult` 预演 7 项通过，覆盖等待、取消、重新授权重试、迷你条、展开控制、回架切换标签、音色搜索分页、试听与保存、缺凭据跳设置后重开 EPUB、TXT 暂停翻页。复核浅深色和较大字号截图。接入后以 `VOICE_TREE=build/voice8/final` 定向重测 `OfflineUI/EPUBVoiceTests` 和 `OfflineUI/PausedTurnTests`，2 项通过（`ui8d.xcresult`）。两轮分别出现 5 条、2 条音频激活或停用可能阻塞主线程的警告，尚未定位来源。
- 未实测 iPhone 首播等待与听感、后台和锁屏表现、拔耳机或来电、VoiceOver 播报及 PDF 换页界面；未接入系统锁屏播放控制。未推送：本任务 8 项之前另有 26 个待推提交（审查 23 个及 `bd6ef9d`、`de0b6f3`、`ae77dfd`），需用户确认替代验证和全部 34 个提交的推送范围。未部署或发布。


## 2027-01-01 · 第二轮 R2-01：TXT Unicode 分页越界

- 自造99个汉字、Emoji和尾字共102个UTF-16单元的文本，旧版反向估算落入代理对后返回范围 `{100,3}`，超出原文。页起点先对齐完整组合字符，并兼容iOS Foundation对CR/LF的边界差异；公开范围使用实际布局窗口起点，反向估算与页栈同步到该位置。未修改字号重排或长距离跳段策略，后续独立检查。
- 新增3项ReaderTests，覆盖代理对、组合附标、肤色/ZWJ、旗帜、CRLF内部恢复、朗读尾段反向分页及恢复后连续分页重建。静态差异审查通过。离线Mac摘取复现了旧越界；Mac XCTest宿主配置失败，停止该路径，不作为产品测试结果。
- 列出现有模拟器后复用 iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），没有新建设备。原生最小iOS宿主首次5过1败，定位CRLF差异并修复；最终 `build/r2/r2-01/native-81c9a0a597/crlf-final.xcresult` 为6通过、0失败、0跳过、0结果包警告。
- 执行 `bash build/r2/verification/run-6e05e990-2b5d-469c-bee2-08643e84fe67/run-verify.sh`，在独立bundle、DerivedData和现有锁定依赖的缓存副本中调用未改的 `scripts/verify.sh`。正式TextPages与快照逐字一致；仅快照将BookStorage和测试临时路径重定向到本次专用沙盒。前两次准备执行分别受缓存副本alternates权限、外层沙盒与SwiftPM内层冲突阻断；仅修正新副本和验证环境，旧现场保留，未绕过产品检查。
- 最终隔离构建通过（仍有既有通用模拟器占位设备版本提示）。`xcrun xcresulttool get test-results summary --path build/r2/verification/run-6e05e990-2b5d-469c-bee2-08643e84fe67/unit.xcresult` 核对：263项中选入235项全部通过，0失败、0测试内跳过、0结果包警告。为遵守删除规则，明确排除28个会直接删除文件的方法，清单为该目录 `excluded.txt`，非全量通过。冻结快照完整性检查通过，原有工程及指纹测试差异哈希不变，未纳入本任务。
- 未使用真实Key、在线合成、上传真实书籍或付费；网络单测使用替身，但没有OS级断网保证。未做正式阅读器UI、截图或真机实测。全部现场保留，未主动删除文件。本项仅本地提交，不推送；下一项按约定在新聊天接手R2-02。


## 2027-01-01 · 第二轮 R2-02：PDF 末笔回调延迟时撤销

- 复核到 undo/redo 原先直接读取旧历史，而实际画布可能已经包含尚未送达回调的末笔。第一笔已登记、第二笔回调延迟时，旧撤销可能一次清掉两笔；旧重做也可能覆盖新笔迹。抽取现有画布差异登记逻辑，由撤销、重做和flush复用，在读历史前补齐，不增加额外的保存步骤。
- 新增 PDFMarkupHistoryTests 四项内存测试，使用自造PKStroke和PDFPage，覆盖同页末笔、跨页末笔、保存失败后依次重做恢复全部笔迹、新笔迹废弃旧重做分支，并用新ModelContext与覆盖层验证重开状态、迟到通知不重复入栈。独立静态审查无阻断项；未改历史容量策略（后续R2-14单独检查）。
- 先列出现有设备，继续复用已有 iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），没有新建或重置设备。原生最小宿主的准备先后遇到缺USER、私有TMPDIR导致swiftc版本探测失败、摘取遗漏展示模型依赖和bundle字段占位替换问题；逐项定位修正并保留现场，未修改正式工程配置。最终旧实现结果为4项失败（red-ready.xcresult），修复后4项通过、0失败/跳过/结果包运行时警告（green.xcresult），位于 build/r2/r2-02/native-c2660be007cf/，完整命令保留在对应日志。
- 执行 bash build/r2/r2-02/validation/run-c15715ea-3b9e-43cf-8250-681448a933ce/run-verify.sh，独立bundle、DerivedData、锁定依赖缓存与专用存储沙盒中调用未改的 scripts/verify.sh。构建通过；仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-02/audit.py build/r2/r2-02/validation/run-c15715ea-3b9e-43cf-8250-681448a933ce 核对结果包：267项中选入239项全部通过，0失败、0测试内跳过、0预期失败、0结果包运行时警告。明确排除28项直接文件删除测试，非全量验证。首轮用例名审计发现旧文件BookMetadataTests声明类名为BookDisplayMetadataTests；校正审计映射后实际名称与次数完全匹配，无须重跑产品测试。
- python3 build/r2/r2-02/validation/prepare.py check build/r2/r2-02/validation/run-c15715ea-3b9e-43cf-8250-681448a933ce 核对最终源码快照完整、PDFMarkup与主树逐字一致。原有工程和指纹测试差异哈希保持不变，原资源/设计目录未触碰。未使用真实Key、合成、传书或付费；没有OS级断网保证，网络测试使用替身。未做正式手写UI、截图或真机输入验收。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-03。


## 2027-01-01 · 第二轮 R2-03：缺失书籍副本重新导入恢复

- 核对到两个阻断点：导入前无条件把旧记录指纹视为已在架，提交时再次把相同指纹副本丢弃。两个入口改用明确文件缺失状态筛选；权限错误、目录和符号链接不当作缺失。提交时重新查询保存记录，仅在指纹及格式相同、旧副本明确缺失且新副本为普通文件时更新旧记录文件名，不覆盖旧路径或另建书籍。保留UUID、标题作者、导入时间、排序、页数、封面、收藏和笔迹关系；阅读与朗读进度仍关联原UUID。
- 保存失败回滚独立批次，不破坏旧记录；同批重复不能在恢复失败时误报已在架。成功后按UUID和旧路径同步共享对象的已提交文件名，不保存或撤销共享上下文，不覆盖用户未保存的路径或其他编辑。新解析封面由现有未引用副本清理机制处理。
- 新增5项BookImportRecoveryTests，使用自造数据、内存数据库和本次新建的私有目录。写入前硬校验真实路径、inode、所有者和创建名集合；清理闭包只记录请求，不实际删除，全部现场及自造进度保留。覆盖身份与笔迹/收藏/双进度、失败回滚和同批重复、已有副本、重叠恢复、指纹不同、缺失替换文件、格式不符、目录不可用与整个Books缺失。独立静态审查无阻断。
- 先列出现有设备，继续复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。最小原生宿主红版仅恢复原同步commit函数、保留新文件状态helper：1项通过、4项失败。首轮新版4过1败，实测发现共享对象未刷新文件名，补成功后受限同步；最终5项通过、0失败/跳过/结果包运行时警告。结果保留在build/r2/r2-03/native/prepared-b559cf911042及prepared-89b59e4ef5cb，命令为各目录run.py red/green。准备阶段曾纠正bundle占位值误替换设置key，重新生成并核对实际bundle；未改正式工程。
- 执行bash build/r2/r2-03/validation/run-d4e56a47-6e04-4fe7-a00b-5b71436a3836/run-verify.sh，在独立bundle、DerivedData、锁定依赖缓存及专用存储沙盒中调用未改的scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-03/validation/audit.py对该run核对实际用例名称和次数：272项中选入244项全部通过，0失败、0测试内跳过、0预期失败、0结果包运行时警告；仍明确排除28项直接文件删除测试，非全量验证。prepare.py check核对最终快照完整，除存储隔离外产品源码与主树逐字一致；此前未执行的旧快照保留不复用。
- 原有工程配置、指纹测试尾空白和资源/设计目录保持原样。未使用真实Key、联网合成、传书或付费；无OS级断网保证，网络单测使用替身。未做正式导入UI、截图或真机实测；旧库无指纹且副本已缺失时无法安全证明内容相同，不自动合并旧身份。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-04。


## 2027-01-01 · 第二轮 R2-04：锁屏朗读切段凭据生命周期

- 确认切段和预取复用前仍读取要求解锁的钥匙串，锁屏后会导致已授权朗读中断。确认入口同步读取有效凭据，当前朗读会话私有暂存；提取开始前即完成读取，覆盖确认后任务未调度就锁屏窗口。分段与播放任务不携带凭据副本，仅实际合成请求捕获所需值。续播、暂停跳段、换声沿用该授权，未降低WhenUnlockedThisDeviceOnly等级，也不把确认前预检保存为会话授权。
- releasePlayback统一清空会话持有，停止、失败、成功播完、移除当前书和设置成功清Key均汇流清理；清除失败保留原会话。取消旧提取、分段、预取及合成，迟到结果不恢复授权或播放。撤销内存持有不保证立即抹除系统或尚未返回的底层请求字符串副本。失败重试、重读、新会话仍需确认和重新取Key。
- 更新两项播放测试并新增四项，覆盖nil/空白Keychain后的多段播放与暂停跳段换声、确认返回立即锁屏、完成/停止/移除清理及新会话拒绝旧凭据、清Key成功/失败、旧提取迟到与新Key隔离；现有失败共用断言检查私有缓存为空，不输出值。EPUB取消及删书取消测试调整为确认同步读取一次，独立默认值suite避免污染其他测试；删除与网络均为替身。
- 先列出现有设备，复用已有iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、重置或删除设备。原生宿主build/r2/r2-04/native/prepared-05c46b5e6f42的native/run.py红版仅运行锁屏暂停跳段和提取锁屏两行为用例，2失败；绿版完整SpeechPlaybackTests 64通过、0失败/跳过/结果包运行时警告。相关生命周期产品源逐字复制，Readium元数据、文件打开和默认网络客户端为离线替身，不代表正式阅读器界面验证。
- 完整验证调用未修改的scripts/verify.sh，使用独立bundle、DerivedData、现有锁定依赖缓存副本和专用存储沙盒。首轮build/r2/r2-04/validation/run-bdbd48db-7080-4992-956d-c612495509a5/run-verify.sh构建通过、247过1失败，唯一失败是BookRemovalServiceTests旧夹具假设确认不读取Key；补占位凭据与次数断言，未改产品。独立补审并冻结新快照后执行bash build/r2/r2-04/validation/run-e37d6a4b-f76c-4897-8efd-5f38002ffd32/run-verify.sh：构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-04/validation/audit.py对新run核对实际名称和次数：276项中选入248项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告；28项直接文件删除测试明确排除，非全量。prepare-rerun.py check核对快照完整，除存储隔离外产品源码与主树逐字一致，旧快照和失败证据保留。
- 原有工程、指纹测试尾空白、资源和设计目录未纳入。未使用真实Key、联网合成、传真实书籍或付费；网络单测为替身，无OS级断网保证。未做正式界面、截图、真机锁屏或音频路由实测。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-05。


## 2027-01-01 · 第二轮 R2-05：TXT 从中间恢复后的反向朗读跟随

- 确认恢复页栈只有中间页时，原反向跟随只能弹栈，无法越过栈底；从头重读、上一段或更早跳段仍显示并保存旧起点。提取原生产布局路径为TextPage.following供内存回归；目标早于栈底时直接从目标布局并以规范化的实际字素起点重建页栈。保留已有历史弹栈、页内不动及前向逐页策略，不扩入字号重排或长距离跳段性能。非法偏移不改变状态。
- 新增4项纯内存ReaderTests，覆盖从头重读、真实SpeechSegmenter分段的上一段/更早段、多项历史越过栈底、组合字素内部目标、旧分支清理后继续往返、已有历史/页内目标及越界。TextPages共用onPosition/onOffsetChange仍取目标页实际range.location，ReaderView保存该值，且跟随不调用onPageTurn，独立静态审查确认无跳段回环。保存接线为静态核对，新增测试未直接执行SwiftUI回调或持久保存交互。
- 先列出现有设备，复用已有iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。初次原生宿主prepared-2ea05a65b07d因准备脚本占位误改PRODUCT_BUNDLE_IDENTIFIER键，红/绿均安装失败、0实际测试；保留现场，不计产品回归。修正独占占位并用plutil核对生成配置后，在全新build/r2/r2-05/native/prepared-38783317d96c依次执行python3 build/r2/r2-05/native/run.py <该目录> red及green：旧布局逻辑7过3失败，修复后10过0败，均0跳过/结果包运行时警告。TextPage整体与SpeechSegmenter为产品逐字复制，旧版仅使用忠实提取的旧跟随分支；最小宿主不含正式阅读器UI。实际用例名/次数及输入哈希核对保留audit-result.json。
- 执行bash build/r2/r2-05/validation/run-cb2d6299-24bf-40c8-b12d-72b23a63ba71/run-verify.sh，在独立bundle、DerivedData、现有锁定依赖缓存副本及专用存储沙盒中调用未改scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-05/validation/audit.py <该目录>核对280项中选入252项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告；28项直接文件删除测试明确排除，非全量验证。prepare.py check核对快照完整，除存储隔离外产品源码与主树逐字一致，精确用例清单及次数一致。
- 原有工程、指纹测试尾空白、资源和设计目录保持原样，未纳入提交。未使用真实Key、联网合成、传真实书籍或付费；网络单测使用替身，无OS级断网保证。未做正式阅读器UI、截图、持久保存交互或真机实测。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-06。


## 2027-01-01 · 第二轮 R2-06：EPUB 缩进锚点映射

- 确认元素原始锚点在缩进之前，分段起点裁掉前导空白，直接用原锚点向前查找会退到上一段，首段之前则查不到。仅在SpeechReader.pageTurn的EPUB分支复用二分结果选取不早于锚点的首个分段，并使用真实location跳转和保存；空白元素选择后续可读段，负偏移与尾部没有后段时忽略。保留原始正文/UTF-16锚点、通用segmentIndex与TXT行为、暂停/同书守卫。ReaderView既有generation/isProgrammatic/lastAnchor防回环无需改动，独立静态复审无阻断。
- 新增3项SpeechPlaybackTests，通过ScriptedEPUBContent和自造SVG文字元素实际执行EPUBSpeechContent.extract，播放/音频会话/凭据均为替身。覆盖全角空格、空格/制表符、CRLF、emoji、首段、跨空白元素、尾部空白、负偏移/Int.max、重复回调无重复加载/播放器、真实偏移保存后停止重开、暂停和不同书籍限制。重复回调测试检查仍playing，并从首段核对尾锚不会错误钳制到末段；没有直接执行Readium导航器或SwiftUI回调。
- 先列出现有设备，复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。native/prepared-74e37b6b2049/red编译发现新增helper闭包需@Sendable，0测试，不计产品红版。修正闭包仅捕获[String]，在闭包内创建Readium元素；未给替身类型添加Sendable掩盖真实类型差异。全部旧快照和失败现场保留。最终依次执行python3 build/r2/r2-06/native/run.py build/r2/r2-06/native/prepared-72b1414505ab red（3新增用例）及green（完整播放测试）：旧实现3项全部失败，修复后67项全部通过，0跳过/结果包运行时警告；精确用例名/次数及当前输入哈希已核对，audit-result.json与audited-tests证据保留。相关播放产品源逐字复制，Readium元数据/元素类型及默认文件入口为离线替身，不代表真实EPUB解析或UI验证。
- 执行bash build/r2/r2-06/validation/run-a9d58909-db1e-48ba-b00d-3bf062a59e27/run-verify.sh，使用独立bundle、DerivedData、现有锁定依赖缓存副本和专用存储沙盒调用未改的scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-06/validation/audit.py对该run核对283项中选入255项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告；28项直接文件删除测试明确排除，非全量。prepare.py check核对最终快照完整，除隔离存储外产品源码与主树逐字一致，实际用例名称及次数一致。各次测试断言与并发夹具修正均独立审批新哈希/新run，不复用或放宽旧快照。
- 原有工程、指纹测试尾空白、资源和设计目录保持原样，未纳入。未使用真实Key、联网合成、传真实书籍或付费；网络单测为替身，无OS级断网保证。未做正式阅读器导航UI、截图或真机实测；晚到回调防回环完成模型幂等回归与静态接线核对，不冒充实机导航验证。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-07。


## 2027-01-01 · 第二轮 R2-07：导入中断残留副本

- 确认此前仅删除失败才登记，复制、解析与提交前进程中断时副本和封面缺少可追溯归属。在随机新名称写入前登记原pending账本，synchronize确认写出后才创建；登记失败不开始复制。MainActor的activeCopies贯穿stage、finish返回、旧书指纹检查至保存或回滚，避免其他批次或书架启动清理提前删除，也不将活跃副本计为本批清理失败。失败、取消、重复discard解除持有；进程结束后活跃集合消失，启动沿用已保存与待保存引用保护处理有登记的无引用副本，不扫描或认领未知文件。
- PDF封面渲染只返回Data，由导入服务与EPUB封面共用写前登记路径；封面可选失败语义保留。复制和解析前后检查取消，复制的后台工作返回后再清理，避免清理尚在写入的文件。新增BookImportInterruptionTests 6项，使用独占0700目录、inode/所有者/路径核验、自造TXT/PDF、独立defaults及内存数据库；删除闭包全部只记录请求，测试现场保留。覆盖部分复制、解析后待提交、封面与保存失败、解析失败/重复丢弃、取消、账本重建、保存已完成但未出账、有效/待保存引用和未知副本保护。独立静态审查无阻断。
- 先列出现有设备，继续复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。首轮完整隔离run-56f60586-980e-49b8-9c95-565f172729ad构建通过，255过6新测失败、0跳过/结果包运行时警告；新Fixture在mkdir前未明确目录URL提示导致自身路径核验抛Code257。仅改为directoryHint:.isDirectory，保留全部核验，产品不变；独立审查新SHA并生成新快照，旧失败现场和未执行原生快照均保留。
- 原生build/r2/r2-07/native/prepared-6c7751d10e05依次执行python3 build/r2/r2-07/native/run.py <目录> red及green：对照仅去掉stage写前登记，1项目标用例因账本为空失败；修复版6新增、5Recovery和4RollbackSafety共15项全部通过，0跳过/结果包运行时警告。audit.py核对实际用例名/次数与输入哈希。相关产品源逐字复制，EPUB元数据入口为离线抛错替身且这些TXT/PDF用例不执行该分支，不代表真实EPUB导入或正式UI。
- 执行bash build/r2/r2-07/validation/run-bae941a0-2372-4221-8e8b-11fbaf2a73ff/run-verify.sh，在独立bundle、DerivedData、锁定依赖缓存副本与专用存储沙盒中调用未改scripts/verify.sh：构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-07/validation/audit.py <该目录>核对289项中选入261项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告；原28项直接文件删除测试明确排除，非全量验证。prepare.py check确认快照完整，除存储隔离外产品源与主树逐字一致。
- 原有工程、指纹测试尾空白、资源/设计目录保持原样，未纳入。未使用真实Key、联网合成、传真实书籍或付费，网络单测为替身，无OS级断网保证。中断恢复通过持久账本重建与活跃持有解除模拟，未做正式导入UI、截图、真机强杀或断电测试；文件不存在性检查不等于原子独占创建，同步偏好写入不宣称断电级事务保证。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-08。


## 2027-01-01 · 第二轮 R2-08：默认 Haoran 与固定免费模型

- 新用户默认ID改为中文Haoran，SpeechVoicePreference继续使用speech.voice及speech.voice.online原键，不迁移或覆盖已有选择；Sarah独立内置条目与英语入口保留。空白值和恢复默认均使用Haoran，说明文案随默认元数据生成。仅增加可注入的偏好存储用于独立suite回归，不触碰standard或删除既有偏好。
- FishAudioClient保留协议model参数但实际请求头始终精确使用s3-pro-free，包括所有重试；402直接失败，不尝试其他模型。朗读与试听共用FishAudioError的额度错误说明，不再声称免费模型可继续使用。新增4项回归，覆盖新用户读取不写入/恢复默认、旧Sarah/精选/自定义/在线ID保留、显式付费参数被钳制及402仅请求一次、朗读与试听失败一致；既有503测试增加每次重试仍free断言。独立静态复审无阻断。
- 2027-01-01匿名只读核对官方目录，Haoran与Sarah均为Fish Official发布的voice_design音色；仅这两个固定条目独立保留，不放宽在线licensed=true及响应过滤。依据[官方Get Model说明](https://docs.fish.audio/api-reference/endpoint/model/get-model.md)、[来源与许可筛选说明](https://docs.fish.audio/cli/voices)、[Haoran官方页面](https://fish.audio/m/d675c275d1d44e57b4ef3840c5a23209/)及[模型说明](https://docs.fish.audio/features/text-to-speech)：公开可见与licensed=false均不能单独推断任意用途许可；免费模型用于测试、原型与开发并受公平使用限制，未知模型名还可能按付费模型处理。README同步该边界，不宣称无限免费或具备商业使用权。没有读取Key、合成或下载媒体。
- 先列出现有设备，复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。执行python3 build/r2/r2-08/native/run.py build/r2/r2-08/native/prepared-8594275f1b9f red并选择默认偏好/显式模型参数/统一402三项，旧版三项全部失败；HTTP失败为头仍为s3-pro，默认失败为Sarah ID，错误一致性因旧试听文案不匹配而超时。红版三产品逐字还原HEAD，偏好结构保留store注入，另用.sarah=.defaultVoice兼容旧类型的测试表面，不改变旧默认/请求/失败逻辑。随后同目录green完整85项全部通过，0跳过/结果包运行时警告；两次audit.py核对精确名称、次数及输入/快照哈希。绿版相关产品源逐字复制，偏好结构/HTTP三方法从产品与测试精确摘取，Readium/默认文件入口使用离线替身，不代表真实EPUB或正式UI验证。
- 执行bash build/r2/r2-08/validation/run-88a28388-b48a-4b3c-b91d-44cc27e3fa21/run-verify.sh，在独立bundle、DerivedData、现有锁定依赖缓存副本与专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示。python3 build/r2/r2-08/validation/audit.py对该run核对293项中选入265项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告；原28项直接文件删除测试明确排除，非全量验证。prepare.py check确认快照完整，除存储隔离外产品源与主树逐字一致。
- 原工程配置、指纹测试尾空白、资源与设计目录保持原样，未纳入。未使用真实Key、联网合成、传真实书籍或付费，HTTP/音频单测使用替身，无OS级断网保证。未做正式音色选择UI、截图、在线音质或真机实测；免费模型和音色授权以服务方条款为准。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-09。


## 2027-01-01 · 第二轮 R2-09：TXT 字号/尺寸变更页栈

- 确认字号/视口变化只重新show当前页，历史页起点仍来自旧布局；新容量缩小会在回退时留下空洞，扩大则重复旧布局覆盖。提取生产重排路径为TextPage.relayout：以当前实际range.location为锚点，首次才使用有效initialOffset，排版成功后才将starts重建为单页；失败保留当前页和历史。onChange继续回调实际位置与页码，不调用onPageTurn，避免朗读跳段回环。保留R2-01字素/CRLF及R2-05反向跟随，不扩入长距离性能或编码。独立静态复审无阻断。
- 新增3项纯内存ReaderTests，覆盖字号增减、宽度缩小/高度增加后的锚点与清栈、前进再回退精确返回、恢复到ZWJ内部规范化、朗读推进后重排/更早跳段、重复重排及无效尺寸失败恢复。执行前静态检查发现失败夹具只有3400单元不足偏移4000，已改为6800后独立复审冻结。范围与真实CoreText分页/跟随均参与断言；ReaderView位置持久保存和不触发手动回调接线为静态核对，新增测试不直接执行SwiftUI回调。
- 先列出现有设备，复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。依次执行python3 build/r2/r2-09/native/run.py build/r2/r2-09/native/prepared-080b1d7e323e red及green：旧版3目标行为全部失败，修复版13项纯内存分页回归全部通过，0跳过/结果包运行时警告；两次audit.py核对实际用例名/次数及当前输入/快照哈希。绿TextPage逐字摘取、SpeechSegmenter逐字复制；红版完整还原HEAD5263342的TextPage，以同签名兼容helper忠实模拟旧onChange/show保留历史语义，不改变旧行为。宿主不含正式阅读器UI或私人书籍。
- 首次执行bash build/r2/r2-09/validation/run-c477b82d-255e-4c3e-be73-d0a82e79d01a/run-verify.sh：构建通过，但测试App启动未返回PID，NSPOSIXErrorDomain Code3；结果包仅宿主错误占位，0实际测试，不能称268项失败或通过。独立核新旧工程/Scheme/wrapper/产物Bundle配置一致，磁盘充足，无本时段AIReader崩溃报告，未确定底层原因。保留现场，超过60秒退避后，以完全相同源码和准备脚本哈希生成新快照并受控重试：bash build/r2/r2-09/validation/run-2d11746b-a8a5-482e-b3f0-c6cc3da0c374/run-verify.sh，调用未改scripts/verify.sh，独立bundle、DerivedData、锁定缓存副本和专用存储沙盒。构建通过，仍有既有通用模拟器占位设备版本提示；audit.py核296项中选入268项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28项直接删除测试明确排除，非全量。prepare.py check核快照完整，除BookStorage存储隔离外产品源码与主树逐字一致。
- 原工程、指纹测试尾空白、资源/设计目录48个文件哈希保持。未使用真实Key、联网合成、传真实书籍或付费，网络单测为替身，无OS级断网保证。既有previousStart从中间恢复的近似回退可能重叠边界，本项仅消除旧布局历史误用，覆盖到当前锚点不等于严格零重复。未做正式阅读器UI、截图、持久保存交互或真机实测。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-10。


## 2027-01-01 · 第二轮 R2-10：TXT 长距离跳段性能

- 确认TextPage.following前向跳段会在主线程逐页排版所有中间页。现最多布局下一页与目标页：目标在下一页内时追加实际起点并保留历史，更远则直接从目标布局并以实际字素起点重建栈底；成功后才修改历史，布局失败保持原状态。保留R2-01字素/CRLF、R2-05反向跟随、R2-09重排锚点，以及ReaderView保存真实偏移和follow不调用onPageTurn的接线。跨出下一页的自然跟随也使用新锚点计页，回退沿用既有估算，不承诺严格零重叠。独立静态复审无阻断。
- 新增3项纯内存ReaderTests，覆盖52.5万UTF-16自造长文的1/10位置及最后字符、准确包含与目标单页历史、后续相邻往返/向0回跳、代理对/组合附标/ZWJ/旗帜/CRLF内部位置、重排锚点及无效尺寸失败保历史。原3项前置从固定远偏移改为真实下一页，继续验证其原有重排、反向旧分支丢弃及已知历史精确回退目的；原生宿主另纳入此前未选入的纯内存长文连续分页，共17项。时间仅作日志观测，不设脆弱绝对耗时断言；单页历史断言与静态最多两次布局共同核对工作有界。
- 先列出现有设备，复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建、抹除或删除设备。首轮python3 build/r2/r2-10/native/run.py build/r2/r2-10/native/prepared-ddc7f9797ea2 red构建成功但宿主启动Code3，结果包仅AIReader encountered an error占位，0实际测试，不计3目标失败。配置/产物与R2-09通过宿主及本轮green对照一致，无本时段相关崩溃报告，底层原因不明；保留失败现场。随后同目录green执行17项全部通过，0跳过/结果包运行时警告。超过60秒退避后，同输入/脚本哈希新宿主prepared-389b920e84b6仅red受控重试，3目标全部实际失败；两次audit.py核精确用例名/次数及输入/快照SHA。红TextPage逐字还原947ad78，无兼容改写；绿TextPage逐字摘取、SpeechSegmenter逐字复制、测试方法逐字摘取，不代表正式阅读器UI或私人书籍。
- 从xcresulttool get log --type action提取并去重R2-10 jump观测，保存两个宿主的red/green-jump-observations.json。52.5万UTF-16文本目标52500/524999：旧版分别同步生成715/7143页历史，单次1.021/8.998秒；新版实际起点等于目标，历史均为1页，单次3.18/1.40毫秒。旧页仍包含目标但依赖逐页排版；这些是同一模拟器的单次自动化样本，不是统计基准或真机响应保证。
- 执行bash build/r2/r2-10/validation/run-69eb7953-722e-47ee-afd6-86f2a0d8cc8d/run-verify.sh，在独立bundle、DerivedData、锁定依赖缓存副本和专用存储沙盒中调用未改scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示；audit.py核299项中选入271项全部通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28项直接删除测试明确排除，非全量验证。prepare.py check核快照完整，除BookStorage存储隔离外产品源码与主树逐字一致。
- 原工程、指纹测试尾空白、资源/设计目录48个文件哈希保持。未使用真实Key、联网合成、传真实书籍或付费，网络测试为替身，无OS级断网保证。未做正式阅读器UI、截图、持久保存交互或真机性能验收。本项仅本地提交，整个24小时请求收口前不推送；下一聊天接手R2-11。


## 2027-01-01 · 第二轮 R2-11：TXT UTF-8 多语言误判（验证中，未提交）

- ReaderFile.text被阅读器和朗读正文提取共用，原CJK比例启发式把合法UTF-8俄文/希腊文覆盖为GB18030。当前仅移除启发式，保持UTF-16 BOM优先、否则UTF-8后GB18030回退及原取消/空白校验；歧义ce aa d2 bb同时可读作UTF-8“Ϊһ”及GB18030“为一”，明确采用UTF-8优先，不宣称能唯一猜中两种意图。README补充边界，旧歧义回归改名/预期但保留原删除体，其排除ID一对一映射，原28排除不变。R2-12导入内容校验未实施。独立静态审查无阻断。
- 新增ReaderFileEncodingTests五项，覆盖俄文/希腊文与混合、明确歧义双合法字节、ASCII/中文/组合附标/Emoji/合法替换字符/UTF-8 BOM、非UTF8的GB18030含四字节字符、UTF-16 LE/BE BOM。每例mkdir0700独占目录，写前核真实路径/目录类型/inode/uid，UUID叶名及withoutOverwriting；仅写自造数据并核源字节未改变，不删除文件，现场保留。
- 先列现有设备，复用iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA），未新建/抹除/删除。执行python3 build/r2/r2-11/native/run.py build/r2/r2-11/native/prepared-3be80b028ce9 red及green：旧版2目标真实失败，新版完整5项全部通过，0跳过/结果包运行时警告；audit.py核精确用例名/次数和输入/快照SHA。红ReaderFile逐字HEAD02122d2，绿色及完整测试逐字复制，只有PDF错误类型使用不参与text路径的compile stub；未启动正式阅读UI。
- 依次执行bash build/r2/r2-11/validation/run-a8c1c4ee-7d8c-486f-b9c4-10d385155b2d/run-verify.sh及超过60秒退避的同SHA新run-d07bbac3-3fb5-4e29-a858-c370939abb74/run-verify.sh，均在独立bundle/DerivedData/锁定缓存副本/专用存储沙盒调用未改scripts/verify.sh。两次构建成功，仍有既有通用模拟器占位设备版本提示；测试App均NSPOSIXErrorDomain Code3启动失败，结果包仅一个宿主错误占位，0实际测试，不能称276项通过或失败。304总项中选入276/原28排除，新5项在选入清单；完整回归尚未完成。两个原始输入/脚本哈希完全相同，prepare.py check通过，旧现场保留。
- 独立诊断核新旧规范化配置/Info/Scheme/wrapper/runner、arm64可执行、动态依赖/LC_RPATH/平台版本、Readium资源SHA均一致，磁盘充足，本时段无AIReader崩溃报告；签名资源封套提示在先前通过产物同样存在，不能认作本轮根因。精确bundle宿主统一日志也未提供可归因线索，Code3未确定原因。证据launch-diagnosis.json、validation/static-loader-diagnosis.json及retry-host-bundle-log.json；已停止同条件重复重试。
- 原工程、指纹测试尾空白、资源/设计48文件哈希保持。未使用真实Key、联网合成、传真实书籍或付费；网络单测仍为替身，无OS级断网保证。未做正式阅读UI、截图、真机或完整回归验收；当前修复及文档保持未提交，按总控余量交接继续R2-11环境验证，不推进R2-12，不推送。


## 2027-01-01 · 第二轮 R2-11：环境对照验证完成

- 第12任接续同一未完成R2-11，未改变产品源码或测试；独立只读复审无阻断。前两次iPhone 18 Pro/iOS27.2完整构建成功但Code3宿主失败、0实际用例的记录及现场保留，不将其计为用例通过或失败。已有诊断没有确定根因；未重置、抹除或删除任何设备，不改签名、Team或最低系统版本。
- 先用xcrun simctl list devices available列出现有设备（均关机），复用已有iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17）作一次环境对照。build/r2/r2-11/gen12-validation的prepare.py仅相对原脚本更改UDID，策略/存储隔离/审批与审计脚本逐字复制；新快照全部原始输入哈希、276选入和28排除清单与前两run完全一致。prepare check、Python AST及Shell语法和总控独立审计通过，距离上次失败超过180秒后才执行，不是同条件盲重试。
- 执行bash build/r2/r2-11/gen12-validation/run-37632b6d-3c69-4487-8853-a1135e176cb5/run-verify.sh，在独立bundle、DerivedData、锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh；构建通过，仍有既有通用模拟器占位设备版本提示。audit.py核304总项中选入276项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，精确用例名与次数一致，原28项直接删除测试仍排除，非全量验证。prepare.py check再次核快照完整，未插桩产品源码与主树逐字一致。证据为同run的audit-result.json、audited-summary/tests/build.json及gen12-validation/preparation-audit.json。
- 六个本任务文件在更新本文档前与第11任交接SHA一致，48原保护文件SHA保持，空暂存及无其他写者。原生旧2目标真实失败/绿5通过的证据继续有效。未使用真实Key、联网合成、真实书籍或付费，网络测试仍为替身，无OS级断网保证。原设备Code3未归因，本次通过仅证明对照环境可执行；未做正式阅读UI、截图、音频或真机验收。本项本地提交，整个24小时请求收口前不推送；下一全新聊天接R2-12。


## 2027-01-01 · 第二轮 R2-12：TXT 导入内容校验

- 确认BookImportService.finish的TXT分支原先不读取正文即可返回成功。现于importCompleted之前调用真实ReaderFile.text，沿用既有defer失败清理、active解除和清理失败登记，批处理器仍按原逻辑撤销失败项的指纹占用并报告失败。BookBatchImporter仅新增默认行为不变的service构造注入，以便实际混批调用链在专用目录验证；未改去重、R2-03缺失恢复或R2-07账本逻辑。ReaderFile成功解码纯空白后立即抛原编码错误，不再尝试其他编码把UTF-8不换行空格误读为GB18030正文；合法UTF-8优先、UTF-16 BOM及GB18030回退策略保持，README同步导入边界。独立最终静态复审无阻断。
- 新增BookImportTextValidationTests五项，覆盖空文件、ASCII/Unicode空白、UTF-8 BOM/UTF-16空白、不可解码字节、真实run混批后只提交三种有效编码、清理失败登记及解除活跃后重试、无效文本不替换缺失旧记录。每例mkdir0700独占root/sources/books，创建及删除前核真实路径/类型/inode/uid；源文件独占写且复核原字节，删除仅限本例stage创建、位于books直属、UUID.txt且有账本登记的普通文件，无符号链接，适用自动化测试沙盒例外。源文件和目录保留；原有28项直接删除测试仍排除，未放宽原排除范围。
- 先用xcrun simctl list devices available列出现有设备（均关机），复用已有iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。执行python3 build/r2/r2-12/native/run.py build/r2/r2-12/native/prepared-bc87ebf37478 red及green，旧5目标全部实际失败，修复25项全部通过（新5、恢复5、中断6、回滚4、编码5），0跳过/结果包运行时警告；audit.py核精确实际用例名/次数和输入/快照SHA。红BookImportService/ReaderFile逐字还原49043f1，Batch仅共同使用构造注入且算法未变；绿源码与测试逐字纳入，唯一EPUB元数据compile stub始终抛错，未进入TXT/PDF目标分支。不是正式导入界面验收。
- 执行bash build/r2/r2-12/validation/run-13ba44fe-2c92-4f97-a812-20a9f296f073/run-verify.sh，在独立bundle、DerivedData、锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有通用模拟器占位设备版本提示；audit.py核309总项中选入281项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28排除逐字保持，非全量验证。prepare.py check核输入/快照完整，除BookStorage存储隔离外产品源码与主树逐字一致。证据为同run的audit-result.json、audited-summary/tests/build.json及validation/preparation-audit.json；原生/完整均首轮执行成功，无重复启动。
- 原工程配置、指纹测试尾空白、资源/设计48文件SHA保持。全工作树diff --check仍会指出原用户指纹测试尾空白，未改该保护差异；本项定向差异及暂存区另行检查。未使用真实Key、联网合成、真实书籍或付费，网络测试仍为替身，无OS级断网保证。未做正式导入UI、截图、真机强制中断或长期稳定性验收。本项本地提交，整个24小时请求收口前不推送；下一全新聊天接R2-13。


## 2027-01-01 · 第二轮 R2-13：PDF 跨页搜索选区与执行结构调整

- 确认ContinuousPDFView.select先设置选区再go，真实阅读器Coordinator在PDFViewPageChanged清除选区。现仅重排为先go后setCurrentSelection，不加延时重选或长期豁免状态；普通换页、页面点击及进入手写的clearSelection接线保持。新增PDFSearchSelectionTests三项，自造五页PDF、真实PDFKit页变更通知与等同Coordinator guard/clear的测试观察者，断言真实通知数量、目标页/字符串/精确range、正反跳页和动画真假、200ms后高亮、普通程序换页清搜索/手动选区、同页第二处及显式清理后不复活。范围访问前核text range数量防Objective-C越界。独立静态复审无阻断。
- 先列出现有设备（均关机），复用iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备或改签名/Team。依次执行python3 build/r2/r2-13/native/run.py build/r2/r2-13/native/prepared-989cca8ae0c2 red及green，旧2目标全部实际失败（跨页选区nil），修复6项全部通过，0跳过/结果包运行时警告；audit.py核精确用例名/次数和输入/快照SHA。红完整ContinuousPDFView逐字摘取a8f6837，绿逐字当前类；PDFSearch/PDFMarkup/相关模型逐字纳入，新测试全文件逐字，另逐字摘取三项已有重复搜索/画笔覆盖层交互回归和helper。未执行完整SwiftUI Coordinator或正式搜索界面；普通go换页与200ms观察仅证明当前环境及相同清理路径，不等同任意延迟保证、真实手指滚动或画笔UI。
- 首次bash build/r2/r2-13/validation/run-98aedfbc-8a3d-4929-a014-5df59e16c4b1/run-verify.sh构建成功，宿主Code3失败，结果包仅System Failures/AIReader encountered an error占位，0真实用例，不能称284项失败或通过。内部精确bundle日志确认14:08:18.790069 launchd_sim无法打开StandardOutPath/StandardErrorPath的/dev/ttys000、EPERM，随后同handle的runningboardd spawn失败及SpringBoard bootstrap失败，发生App执行前；证据diagnosis/diagnosis-summary.json及specific-launch-failure-chain.json。首次只读内部采集因设备关机405失败；总控启动同一已有Air后，bootstatus曾报告Data Migration Failed阶段但list确为Booted并可采日志，不据单一阶段或exit0宣称总体健康。无设备数据清理。
- 距首轮失败超过60秒后，使用全部相同原输入/脚本SHA及284选入/原28排除清单生成新run-01f4536a-8431-4f47-9d6b-9911bea31add；唯一验证执行者以exec tty:false及noclobber将runner外层stdout/stderr写普通controller-execution.log，调用同一未改scripts/verify.sh，独立bundle/DerivedData/锁定依赖缓存和专用存储沙盒。start_new_session建议到达时已在途，未干预或重复，实际未使用；与首轮还存在设备已Booted及新UUID差别，不将成功单独归因预启动。构建成功，audit.py核312总项中284项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告；仍有既有generic simulator placeholder版本提示，原28直接删除测试排除不变，非全量。prepare.py check核源码/脚本/快照完整；证据同run的audit-result.json及validation/environment-comparison-execution-result.json，旧失败和未执行旧快照保留。
- 用户本次明确调整执行结构：小任务逐项新执行窗口，总控保留，执行者只完成指定项验证/产品文档/独立本地提交后交回，不派下一项或接总控；总控仅按本线程可信响应元数据跨轮累计和80安全阈值，确实不足必要下一阶段时交接，不因小项完成、时间经过或仅等待换届。AGENTS及PROGRESS同步；唯一交接入口由总控维护。原心跳只改工作流语义，view及automation.toml回读同ID/本线程目标/ACTIVE/每5分钟/通知偏好和原截止均保持，prompt SHA c043018fbffee89a781857311002831d3079f1a1e8d174852899928837c4a945。R2-13已在途未重复迁移，下一项R2-14使用独立执行窗口；真正总控交接仍按全局余量规则。
- 原工程、指纹测试尾空白、资源与设计48文件SHA保持。本项仅内存自造PDF，没有真实Key、联网合成、私人书籍或付费；网络单测仍用替身，无OS级断网保证。未做正式搜索面板、截图、实际触摸或真机验收。本项与规则文档精确独立本地提交，整个24小时请求收口前不推送。


## 2027-01-01 · 第二轮 R2-14：PDF 历史容量与保存失败恢复

- 复核确认PDFMarkup在第51次未保存编辑时裁掉第一条历史，但失败仍将全部待保存页面回滚至最近成功保存基线；同页重做可能由0笔跳至2笔、再撤销回未保存的1笔，跨页若第一笔独占A页、后50笔全在B页则会丢失A页重做。现仅延后历史裁剪：完整保留未保存后缀及其计数，save成功后清零计数再裁50，redo成功追加undo后再次裁50；逐页回滚、SwiftData保存与UI接线保持。为保全失败恢复链，连续未落盘批次的临时历史允许超过50；成功保存后的撤销历史仍最多50步。最终产品与测试经独立只读复审无阻断。
- PDFMarkupHistoryTests新增5项：49/50/51次已保存跨页编辑容量、49/50失败回滚、51同页及首笔A后50笔B跨页（均含空白/非空基线）、51笔失败undo含迟到末笔；同时覆盖失败redo不消耗、首成功redo后undo回基线、全恢复与随后50步上限。每步核画布，关键状态在autoreleasepool内用独立ModelContext直接fetch PDFInk核已保存状态；非空PKDrawing精确比较，空白按零笔画语义比较。只用自造PDF/笔迹和真实SwiftData内存容器，不以此声称磁盘故障或重启恢复已验。原R2-02四项逐字保留，原生另逐字摘取3项已有批次回滚/无关改动保护/删除恢复回归及helper。
- 首轮native/prepared-e70f3bac6c95红测进入测试后资源阻塞，sample确认512调度线程上限、主线程位于reopenedDrawing的SwiftData fetch；因新夹具每步每页反复创建上下文及PDF覆盖层，人工SIGINT后exit75，确认xcodebuild及该bundle进程均已结束，未重置设备。收敛关键点后native-v2旧2目标实际失败，但随后native-green首绿12项中9过3败；legacy问题列表48/48均为两个不同标识的零笔画PKDrawing不等。只修正新测试空白语义，非空精确比对不变；原现场、sample、日志与结果包全部保留，前述红绿不作为最终证明，产品未因此扩大修改。
- 先用xcrun simctl list devices available列出现有设备，复用已Booted的iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。最终依次执行python3 build/r2/r2-14/native-final/run.py build/r2/r2-14/native-final/prepared-2e7b5f39487a red及green，同一最终测试夹具下，完整旧PDFMarkup逐字HEAD4495b38的2目标全部实际失败，当前产品12项全部通过，0跳过/结果包运行时警告。audit.py核精确用例名/次数及输入/快照SHA；preparation-audit.json核原四项逐字、旧/新完整产品来源和相同测试SHA。最终旧版差异含跨页A页0对1笔及独立上下文状态，不是空白标识误判。非正式手写界面或实际触控验收。
- 执行bash build/r2/r2-14/validation/run-202f8460-a6b7-4b45-b254-7f365953994c/run-verify.sh，以exec tty:false将runner外层stdout/stderr独占写入普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有generic simulator placeholder版本提示；audit.py核317总项中289项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28直接删除测试排除与R2-13成功清单逐字一致，非全量。prepare.py check核95输入及快照完整，除BookStorage存储隔离外产品源码与主树逐字一致。证据为同run的audit-result.json及audited-summary/tests/build.json、validation/final-preparation-audit.json。旧完整run-66177af1仅准备未执行，未复用过时输入。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及路径清单保持。未使用真实Key、私人书籍、联网合成或付费；网络单测仍用替身，无OS级断网保证。未做正式手写UI、截图、磁盘故障/重启或真机长期稳定性验收。仅本项源码、测试、进度及本文档独立本地提交，停写交回总控；执行者不改唯一交接入口/心跳、不派下一项、不接总控、不推送。


## 2027-01-01 · 第二轮 R2-15：PDF 换页重读保留旧页断点

- 真实回归确认SpeechReader.startPrepared在异页PDF的restart正文与Key有效后、分段/合成/解码/激活/prepare/play成功前，无条件清除了该书上一页有效断点。现仅在当前PDF页与持久化Record页码均存在且不同时保留旧Record，依赖现有成功play后的saveProgress按每书单页覆盖；restart显式从第0段开始。同页PDF、无页码旧记录、TXT/EPUB仍沿原确认后清除语义，resumeProgress按页码恢复逻辑保持。读取持久Record而非已被stop清空的内存source；未改UI、确认链、requestedPage保护或换页取消prompt。README补充每书单页及失败保留边界。稳定产品与测试经总控独立只读复审无阻断。
- SpeechPlaybackTests新增6个方法，原68方法及helper逐字保持。旧page0的segment1/location3记录在新page1重读的合成错误、独立CancellationError、invalidData、prepare/play失败及音频会话激活失败后完整不变；这些失败后重试仍请求确认，前五类还核原页按location恢复。另核未确认无合成/记录改变、等待时stop与迟到成功、成功首播前后单槽替换且旧页无另存历史、普通resume失败再确认成功、同页PDF/TXT/EPUB原立即清除。只用自造短句、PlaybackStub/SessionStub和UUID进度键，无文件删除或真实音频硬件；旧无页PDF记录与无记录分支仅静态复核，无新增专门动态用例。
- 先用xcrun simctl list devices available列出现有设备，复用已Booted的iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。修改产品前执行python3 -B build/r2/r2-15/native-red/run.py build/r2/r2-15/native-red/prepared-dd915a0f4f11 red，旧完整SpeechReader逐字c5ebe82的3目标全部实际失败，失败为原Record变nil而非宿主错误；red audit在改产品前完成。修复后重新冻结输入，在新目录执行python3 -B build/r2/r2-15/native-green/run.py build/r2/r2-15/native-green/prepared-aca816a39dc4 green，完整74项全部通过，0跳过/结果包运行时警告。两次audit.py核实际精确用例名/次数、主树14输入、准备脚本及快照SHA；红绿测试整文件SHA相同，主输入唯一差异为SpeechReader。旧红现场保持，未放宽其主树SHA。Readium/书目/文件入口为离线compile替身，Fish默认客户端为禁止调用陷阱，默认Haoran与当前来源一致，产品Reader/进度/分段/会话/试听逐字纳入；不是正式PDF文件提取或播放器UI验收。
- 执行bash build/r2/r2-15/validation/run-bd47afc6-e0c4-4e80-ad9b-e92806162553/run-verify.sh，以exec tty:false将runner外层stdout/stderr独占写入普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有generic simulator placeholder版本提示；audit.py核323总项中295项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28直接删除测试排除与R2-14成功清单逐字一致，非全量。prepare.py check核95原输入和快照完整，除BookStorage存储隔离外产品源码与主树逐字一致；完整输入冻结继承R2-14已成功manifest并精确审批本项两文件，没有复用旧PDF源码SHA。原生绿与完整验证均首次执行成功，无环境重试。证据为同run的audit-result.json及audited-summary/tests/build.json、build/r2/r2-15/preparation-audit.json；独立准备/I/O审计无阻断。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及路径清单保持。未使用真实Key、私人书籍、联网合成或付费；完整网络单测仍用替身，无OS级断网保证。未做正式朗读UI、截图、真实音频、磁盘重启或真机验收。仅本项源码、测试、README、进度及本文档精确独立本地提交后停写交回总控；执行者不写唯一交接入口/心跳、不派下一项、不接总控、不推送。


## 2027-01-01 · 第二轮 R2-16：重叠导入进度与报告

- LibraryView现于创建Task前同步登记批次，最小ImportBatchState按批次ID保留各自进度与提交结果，所有在途批次提交结束才清进度并按选择顺序合并报告。开始新批次不清除尚未关闭的报告，后续单本成功也不覆盖旧失败；显式关闭后不恢复旧内容。单批单本成功且没有重复、失败或待清理项仍显示原“已添加”短提示。pendingCleanupCount使用最后完成提交的当前全局快照，不相加、不取最大值，也不增加清理动作。BookBatchImporter/BookImportCommitter/BookImportService及DEBUG导入路径逐字保持，R2-03缺失恢复、R2-07中断账本与R2-12正文校验/数据确认语义未改；稳定产品与测试经总控独立只读复审无剩余阻断。
- 新增ImportBatchStateTests八项，覆盖单本短提示、解析已完成但提交未结束的总进度、逆序完成的失败与结果顺序、未确认旧报告与当前清理数、导入中显式关闭、迟到/重复回调、首批结束后第三批加入与进度不回退、失败/重复/待清理/多文件的报告展示。均为内存值与随机ID，无文件、网络或钥匙串操作。原生宿主另以continuation门闩控制实际LibraryView方法的导入和提交返回；原六异步用例逐字保留，再新增两项动态handleImport接线覆盖任务创建前同步登记全部已选URL、空选择及文件选择错误。原生仅替换外部导入/提交依赖及SwiftUI状态存储，不以静态推演或摘取回归声称正式UI已复现。
- 先用xcrun simctl list devices available列出现有设备，复用已Booted的iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。修改产品前执行python3 -B build/r2/r2-16/native-red/run.py build/r2/r2-16/native-red/prepared-54738c0acc67 red，真实旧方法及ImportReport逐字326d7de，五目标全部实际断言失败，先完成audit后才修改产品。修复后重新冻结，执行python3 -B build/r2/r2-16/native-green/run.py build/r2/r2-16/native-green/prepared-9b13045756d6 green，16项全部通过，0跳过/结果包运行时警告；各audit.py核精确用例名/次数和主树/脚本/快照SHA。首个红包装及旧绿只准备未运行，现场均保留；只读准备复审发现菜单两处旧变量引用后，在实际构建前修正并生成新绿快照，未沿用或放宽旧SHA。两次实际原生执行均首次完成，无环境重试。
- 执行bash build/r2/r2-16/validation/run-e88037e9-452a-4fe4-ad35-1bfbbb2b8e6b/run-verify.sh，以exec tty:false将runner外层stdout/stderr独占写入普通controller-execution.log，未使用start_new_session；独立bundle、DerivedData、锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有generic simulator placeholder版本提示；audit.py核331总项中选入303项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，原28直接删除测试排除与R2-15成功清单逐字一致，非全量。选入精确为原295通过项加本项8项，包含原恢复/中断/正文校验安全回归。prepare.py check核97当前输入/103快照/7准备文件完整，除BookStorage存储隔离外产品源码与主树逐字一致；95项基线精确继承R2-15成功manifest，仅审批本项三个文件，不复用旧任务SHA。原生绿与完整验证均首轮执行成功。证据为同run的audit-result.json及audited-summary/tests/build.json、build/r2/r2-16/preparation-audit.json；独立准备/I/O审计无阻断。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及路径清单保持。未使用真实Key、私人书籍、联网合成或付费；完整网络单测仍用替身，无OS级断网保证。本项新增状态测试及原生夹具未执行文件删除。未做正式文件选择器/报告面板UI、截图、实际触摸、强制终止或真机长期稳定性验收。仅本项源码、测试、README、进度及本文档精确独立本地提交后停写交回总控；执行者不写唯一交接入口/心跳、不派下一项、不接总控、不推送。


## 2027-01-01 · 第二轮 R2-17：暂停与切段等待释放音频会话

- 旧SpeechReader在播放中pause仅将sessionReady置false，仍保留系统音频会话；switchSegment也在旧会话ready时跨续播/跳段等待继续持有。现两处均调用已有releaseSession，清除本地owner并异步释放旧UUID，新段音频准备好或手动恢复沿原play重新激活新owner；预取已完成的切段也沿同一路径。保留播放器时间、断点及R2-04内存sessionKey，停止/结束/失败清理与新会话确认不变。共享SpeechAudioSession的owners/pendingRelease、试听、钥匙串等级、隐私确认及播放器滑块未改；README补充暂停/等待释放、恢复激活和耳机断开边界。稳定Reader与Tests两SHA经总控安排的r2_17_final_review独立只读复审无阻断。
- SpeechPlaybackTests新增6项：手动暂停释放且锁屏凭据仍可恢复、自然续播等待释放并复用预取、播放跳段等待释放且随后暂停不自动播放、停用门闩下立即恢复及连续5轮不让出主线程的暂停/恢复、试听接管失败停用后的旧重试、恢复激活在途中拔耳机并忽略无关shouldResume。覆盖暂停换速不激活、时间与断点保留、旧owner不能停新owner、试听结束原朗读保持暂停、失败后授权清理；原74方法名称全部保留，其中7项精确更新释放后的调用预期/重激活门闩或增加inactive断言，其余67项逐字保持。只用既有PlaybackStub/SessionStub、自造静音PCM字节、短句和UUID进度键，不打开真实音频硬件或真实钥匙串；新增测试没有文件删除。不能据此声称真机其他App音量或实际路由已验证。
- 先执行xcrun simctl list devices available列出现有设备，复用已Booted的iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。修改产品前执行python3 -B build/r2/r2-17/native-red/run.py build/r2/r2-17/native-red/prepared-b541b5a75eff red，完整旧Reader逐字68aaba6，3目标全部实际断言失败，直接为暂停/自然等待/跳段等待的system.active仍true；audit在修改产品前完成，构建成功、0跳过/结果包运行时警告。修复后重新冻结，执行python3 -B build/r2/r2-17/native-green/run.py build/r2/r2-17/native-green/prepared-544729d9043e green，完整80项全部通过、0失败/跳过/结果包运行时警告，3个红例方法逐字保持。各audit核精确用例名/次数、14输入、4准备文件及快照SHA；Readium/书目/文件默认入口使用离线编译替身，Fish默认客户端为禁止调用陷阱，Reader/会话/试听/分段/进度等真实源码逐字纳入，非正式播放器UI或真实文件提取验收。红绿均单次执行，未重试或放宽旧SHA，旧现场保留。
- 执行bash build/r2/r2-17/validation/run-4c68c0dc-7e4c-4fcf-88a4-4c24a887d640/run-verify.sh，以exec tty:false将runner最外层stdout/stderr独占写入普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本及专用存储沙盒调用未改scripts/verify.sh。构建通过，仍有既有generic simulator placeholder版本提示；audit核337总项中选入309项全部实际通过、0失败/测试内跳过/预期失败/结果包运行时警告。原28直接删除测试排除与R2-16成功清单逐字一致，选入精确为原303加本项6项，非全量。prepare check核97当前输入/103快照/7准备文件完整；基线全部97SHA继承R2-16成功manifest，仅精确批准Reader与Tests两项，除BookStorage安全根外产品源码与主树逐字一致。准备/I-O独立只读审计无阻断；完整验证首轮执行通过。证据为同run的audit-result.json及audited-summary/tests/build.json、build/r2/r2-17/preparation-audit.json。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及路径清单保持。未使用真实Key、私人书籍、联网合成或付费；完整网络单测沿用替身，无OS级断网保证。未做正式播放器UI、截图、真实系统音量、路由、听感或真机验收，通知其他音频恢复的系统实际效果仍待真机复核。本项仅Reader、Tests、README、进度及追加本文档精确独立本地提交后STOPPED_WRITING交回全部写权；执行者不写唯一交接入口/心跳、不派下一项、不接总控、不推送。


## 2027-01-01 · 第二轮 R2-18：播放器滑块浮点端点

- 真实UISlider与旧逐字PlayerSlider/Coordinator回归确认：60.1秒经Float后为60.099998474121094，旧target直接转Double使Reader.seek未达到真实duration，无法跳下一段或结束末段。现只在slider.value精确等于minimumValue或maximumValue时还原parent.bounds原始上下界，其他值仍按原Double转换及discrete.rounded处理，不在Reader加入epsilon。PlayerSlider由private改为模块内部可见，供@testable调用真实类型，未增加public API。Reader/AudioSession/Preview/Keychain及确认、R2-04内存凭据与R2-17暂停释放逻辑逐字保持；README补充滑块最右端语义。独立最终产品复审无阻断，产品b24079903750c57fcb17153065d89587b50120aee21fe2ce77da15d31682347c、测试7b9973cab3e58127fb93492c3c2f1a57c9f75d7de696f70e52a9227cb0cb55b1稳定。
- 新增PlayerSliderTests十项，覆盖Float向上/向下舍入的精确上下界preview/finish、紧邻内侧与普通内部值不吸附、离散取整和单段、drag仅预览及cancel不提交、真实UIViewRepresentable挂载后的drag/cancel/valueChanged接线、SegmentSlider辅助功能每次一段与边界夹限，以及真实Reader的播放/暂停下一段、手动恢复才播放、播放或暂停末段结束清断点、内部seek保暂停及NaN/正负无穷忽略。两项挂载测试在已有scene内创建本例UIWindow，等待上限3秒，成功defer及异常路径均隐藏窗口并清root；没有启动正式播放器页面或调用真实VoiceOver系统播报。Reader使用短自造句、静音PCM初始化的AVAudioPlayer控制替身、空系统音频回调和UUID进度键，不打开音频硬件、不读取真实Key、不操作文件删除。
- 先执行xcrun simctl list devices available，复用已Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。改产品前执行python3 -B build/r2/r2-18/native-red/run.py build/r2/r2-18/native-red/prepared-9ec39e5f675a red并完成audit，旧完整PlayerSlider逐字577811d摘入同一测试文件以保留private访问，四目标全部实际断言失败，0跳过/结果包警告，不是宿主错误。首次准备脚本两次字符串语法错误均在构建/设备前发生，修正并AST检查后才执行。首绿native-green/prepared-75eb703c6140实际90项中88过2败：两个UIHostingController未挂窗口，XCTUnwrap找不到UISlider；未将该轮称为通过。修正仅测试宿主后重新冻结，执行python3 -B build/r2/r2-18/native-green-final/run.py build/r2/r2-18/native-green-final/prepared-8f5a4ab349fc green，90项全部通过，0失败/跳过/结果包警告。实际红/最终绿audit核精确名称次数、16主输入/4准备文件与快照SHA；原80播放测试整文件和原红4方法逐字保持，详见regression-lineage.json。首绿失败完整审计green-failed-audit-result.json及所有失败/未跑现场保留，未覆盖重跑同一run。
- 执行bash build/r2/r2-18/validation/run-434da960-fc95-42a5-b684-f2718f5844bf/run-verify.sh，以exec tty:false将最外层stdout/stderr独占写普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本/专用存储沙盒调用未改scripts/verify.sh。完整隔离构建通过，仍有既有generic simulator placeholder版本提示；audit核347总项中319项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告。选入精确为原309加本项全部10项，原28直接删除测试排除与R2-17成功清单逐字相同，非全量。prepare check核98当前输入/104快照/7准备文件，继承R2-17成功manifest97SHA，仅精确审批PlayerView与新测试；除BookStorage安全根外产品源码与主树逐字一致，新测试完整纳入正式模块@testable回归而非只在摘取宿主运行。旧完整run-a6b6仅准备未跑，最终输入未沿用旧测试SHA；最终完整首轮实际执行通过。证据为同run的audit-result.json及audited-summary/tests/build.json、preparation-final-audit.json；总控安排的独立准备/I-O审计已STOPPED_READING，无阻断。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及完整路径清单保持。没有真实Key、私人书籍、联网合成或费用；完整网络单测沿用替身，无OS级断网保证。最小宿主Readium/书目/文件默认入口为离线编译替身，Palette只作颜色替身，真实控件及Reader等逐字纳入；完整验证使用真实PlayerSlider模块。未做正式播放器屏幕、手势拖动、截图、VoiceOver系统播报、真实音频或真机验收。本项仅PlayerView、新测试、README、进度及追加本文档精确独立本地提交后STOPPED_WRITING交回全部写权；不写唯一交接入口/心跳、不派下一项、不接总控、不推送。


## 2027-01-01 · 第二轮 R2-19：清空 Key 草稿后的实际配置

- 旧设置页以输入草稿是否为空决定清除入口，并在再次出现且草稿为空时读取已存 Key 回填；清空草稿既不清存储，又隐藏清除入口。现将配置来源与草稿/当次验证状态分开：已保存、Debug 配置、明确未配置、暂时无法确认。无值查询返回成功只表述存在已保存配置，不承诺在线有效或当前可读；无法确认时仍可明确清除。刷新只更新配置状态，不回填保存值，也不覆盖用户空白或待保存草稿。保存和删除成功才更新配置状态，失败保留现有状态与输入；编辑/清除取消后的迟到验证不能回写。README与设置页说明未保存草稿不用于试听/朗读、新会话使用已有配置、当前授权会话保留确认时取得的配置，以及成功清除才沿原动作停止朗读和试听。
- SpeechKeychain仅追加可注入的状态查询与必要环境依赖，默认初始化不执行查询。查询不设置任何returnData/attributes/ref/persistentRef，不传出结果指针，使用LAContext.interactionNotAllowed=true禁止认证交互；仅errSecItemNotFound可按原Debug disabledFlag策略检查调试来源，其他错误为不可确认，不触发环境回退。load/resolve/save/delete四个原方法逐字保留，Keychain保护等级、Debug回填与成功删除禁用回填行为不变；SpeechReader/Preview和数据发送确认未改。独立最终产品只读复审无阻断，四个源码/测试SHA稳定，详见本地regression-lineage.json。
- SpeechKeySettingsTests原12方法逐字保留，fake store仅追加无值查询和自造环境注入。新增10项覆盖默认未知且不主动查询、已保存/缺项/受保护不可读/Debug来源、查询无值且禁止交互、空白不保存与刷新保草稿、首次/替换保存失败、权限/验证失败、清除失败重试、编辑取消迟到成功、清除后迟到失败、验证在途刷新及Debug清除禁用。全部操作使用fake查询/增改删、fake验证、自造占位串及独立UUID偏好域，不读写真实Key、不联网、不删除文件；缺项/错误不读取任何真实调试环境。
- 先执行xcrun simctl list devices available，复用已Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。改产品前执行python3 -B build/r2/r2-19/native-red/run.py build/r2/r2-19/native-red/prepared-32f90e326c9d red并完成audit：旧Settings模型/Keychain逐字，两个目标全部实际断言失败，0跳过/结果包运行时警告。视图onAppear、清除确认动作、入口条件逐字摘取，放入普通引用状态宿主；旧静态load在该宿主通过局部类型别名解析为自造值替身，未执行真实查询。修复后重新冻结并执行python3 -B build/r2/r2-19/native-green/run.py build/r2/r2-19/native-green/prepared-f4c8bae62335 green，26项全部通过、0失败/跳过/结果包警告：主树22项、原红2方法逐字保留、追加2项逐字清除动作验证成功才stop/失败不停。各audit核精确用例名/次数、5主输入/4准备文件与快照SHA。原生宿主没有挂载真实SwiftUI设置页，不是正式UI或端到端交互验收。红绿均首次实际执行完成，现场保留；准备脚本曾有一次命令字符串换行语法错误，发生于脚本生成/构建/设备之前，修正后新完整准备通过；未复用或放宽旧SHA。
- 执行bash build/r2/r2-19/validation/run-552eed4d-20bd-46c7-b2c4-dd105ee49324/run-verify.sh，以exec tty:false将最外层stdout/stderr独占写入普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本/专用存储沙盒调用未改scripts/verify.sh。完整隔离构建通过，仅既有generic simulator placeholder版本提示；audit核357总项中329项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告，选入精确为R2-18成功319项加本项10项，原28直接删除测试排除逐字保持，非全量。prepare check核98当前输入/104快照/7准备文件；基线完整继承R2-18成功run-434da960 manifest全部98 original_hashes，只对本项四个源码/测试文件逐一重新I/O敏感行审计与精确SHA审批，其他基线逐项一致，除BookStorage安全根外产品源码与主树逐字一致。实际完整首轮执行成功，证据为同run的audit-result.json及audited-summary/tests/build.json。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及完整路径清单保持。全工作树diff --check仅报告原保护指纹测试尾空白，本项精确范围格式检查通过，未擅自修复原差异。未使用真实Key、私人书籍、联网合成或费用；完整网络单测沿用替身，无OS级断网保证。没有正式设置界面/截图/VoiceOver播报、真实认证弹窗或真机验收，模型/摘取动作不能证明实际视觉或辅助功能表现。本项仅SettingsTabView、SpeechKeySettings、SpeechKeychain、对应测试、README、进度及追加本文档精确独立本地提交后STOPPED_WRITING交回；不写唯一入口/心跳、不派下一项、不接总控、不推送。
- 提交前收到总控转交的独立准备/I/O审计STOPPED_READING无阻断结论：98/104/7逐项当前SHA、基线继承与四文件敏感行审批、329精确选入/原28逐字排除、隔离I/O及48保护核对通过。与最终产品只读复审一并完成，无待解决阻断。


## 2027-01-01 · 第二轮 R2-20：音色分页空状态

- 核实真实调用链为设置/展开播放器共用SpeechVoicePicker → FishVoiceSearch.loadNext → FishVoiceCatalog.search。目录按原始items和has_more决定是否有后页，再严格过滤授权与有效元数据，因此过滤后voices为空而nextPage仍为2确实可达。现新增纯只读emptyResultsMessage：初始、加载、错误或已有结果时为nil；空且仍有后页时表述“已加载的页面暂无符合条件的音色，可继续加载。”；窗口上限时表述“已加载的页面暂无符合条件的音色。”并保留原上限提示；仅正常耗尽才显示原“暂未找到符合条件的音色”。Picker仅改一行绑定，手动加载/重试动作、目录全部源码及其8测试、查询请求/授权筛选、Search.reset/loadNext与取消语义保持。README同步空页、手动继续和上限边界；未自动追页，未改Reader/Preview/Keychain或数据发送确认。
- FishVoiceSearchTests仅在原整文件后追加extension五项及自造JSON actor夹具，原6方法及helper逐字保持。覆盖真实Catalog严格过滤后的空页→手动第2页授权结果、未主动发请求/不自动追页、初始/加载/错误/同页重试/重置、窗口上限与正常耗尽区别、已有结果抑制空提示、取消旧查询的迟到空页不能覆盖新查询。新用例仅continuation、内存元数据与注入fetch闭包，不发真实网络、不读Key/书籍、不触发费用或文件删除。回归继承与三稳定SHA详见build/r2/r2-20/regression-lineage.json。
- 先执行xcrun simctl list devices available，复用已Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/抹除/删除设备。首native-red/prepared-9b471133732b因宿主只摘defaultModel未摘其freeModel常量导致编译失败、0实际用例；保留原脚本、快照、日志与compile-failure-audit.json，补齐常量后新建native-red-final，不重跑旧run或放宽旧SHA。修改产品前执行python3 -B build/r2/r2-20/native-red-final/run.py build/r2/r2-20/native-red-final/prepared-1f01fa620393 red并完成audit，两个目标全部实际断言失败，明确为旧整体无结果文案而非宿主错误，0跳过/结果包运行时警告。修复后重新冻结并执行python3 -B build/r2/r2-20/native-green/run.py build/r2/r2-20/native-green/prepared-13f730b00031 green，21项全部通过、0失败/跳过/结果包警告：原14项、追加5项模块回归及两个原红方法逐字保持。两次实际audit核精确名称次数、6主输入/5准备文件/快照SHA。真实Picker在线状态if/else分支逐字摘取到普通状态宿主，Text/Button/HStack为捕获函数，调用真实Search/Catalog及自造fetch；FishAudioClient仅逐字常量与真实preference纳入。不是正式SwiftUI选择页、视觉或端到端UI验收。
- 执行bash build/r2/r2-20/validation/run-0d039aeb-5d32-4542-b3b5-30ddd32b3079/run-verify.sh，以exec tty:false将runner最外层stdout/stderr独占写普通controller-execution.log，未使用start_new_session；独立bundle/DerivedData/锁定缓存副本/专用存储沙盒调用未改scripts/verify.sh。完整隔离构建通过，仅既有generic simulator placeholder版本提示；audit核362总项中选入334项全部实际通过，0失败/测试内跳过/预期失败/结果包运行时警告。选入精确为R2-19成功329项加本项全部5项，原28直接删除测试排除逐字保持，非全量。prepare check核98当前输入/104快照/7准备文件；audited-inputs.frozen完整继承R2-19成功run-552eed4d全部98 original_hashes，仅精确审批本项Picker/Search/Tests三文件SHA与敏感行，其他95项逐项相同。除BookStorage安全根外产品源码与主树逐字一致；测试存储定向至本次自建且检查路径/owner/inode/标记的专用沙盒。完整验证首轮实际执行成功，证据为同run的audit-result.json及audited-summary/tests/build.json。
- 原工程、指纹测试尾空白、资源/设计48文件SHA及完整路径集合保持。本项精确范围差异与文档链接核对，不修复原保护行尾空白。未使用真实Key、私人书籍、联网合成或费用；完整网络单测沿用替身，无OS级断网保证。未做正式音色选择UI、截图、VoiceOver实际播报、真实网络目录、音质或真机验收。本项仅Picker、Search、对应测试、README、进度及追加本文档精确独立本地提交后STOPPED_WRITING交回全部权；不写唯一交接入口/心跳、不派下一项、不接总控、不推送。
- 提交前收到总控转交的独立最终产品审STOPPED_READING无阻断结论：三稳定SHA、原14方法逐字、展示状态与5项新增模块回归、原生21实际通过均核；普通状态宿主非正式UI的限制保持。总控另独立核完整audit334及runner All checks passed。


## 2027-01-01 · 第二轮 R2-21：统一回归、隐私与稳定性收口

- 本项仅整理和复核既有源码/验证证据，没有产品代码、依赖、工程、签名或部署设置修改；没有新建测试、重跑构建/单测、启动App、操作设备、读取真实Key/环境值/书籍、联网目录/合成或产生费用。首轮只读确认HEAD72d88a463eac2601b958a68e2eff4969cddfc630、main相对缓存origin/main领先54、空暂存及原四处保护差异；随后仅获本地build/r2/r2-21证据、必要文档和精确暂存提交写权。总控由第18任按余量规则交第19任，本执行窗与范围保持，不接总控/改心跳/写唯一入口/派下一项/推送。
- 执行python3 -B build/r2/r2-21/audit_evidence.py只读旧结果/冻结SHA并写本项证据：重读R2-01及R2-20完整xcresult和R2-01/R2-04原生结果，其余核原审计JSON；20轮完整实际通过数依次235/239/244/248/252/255/261/265/268/271/276/281/284/289/295/303/309/319/329/334，各轮构建succeeded、exit0、选入项全Passed、0失败/跳过/预期失败/运行时警告。最新362项中334实际通过与28明确排除逐名次数核对，原28与直接成功前轮R2-19逐字一致；未运行被排除测试，非全量。最新98主输入、104快照、7准备文件逐项当前SHA及48保护SHA和真实完整路径全核一致。不是本项重新构建或新增测试通过。
- 历史证据差异如实单列，不改旧清单/源码/结果：R2-01和R2-02的included.txt各五项误用BookMetadataTests文件名前缀，冻结源码与actual均为BookDisplayMetadataTests。先分别在严格断言停止，经总控针对每轮明确批准后，对冻结类声明、五方法及SHA建立精确双射，R2-01实际235/02实际239逐名次数全部通过；R2-03至20零actual映射严格相等。R2-11的49043f1将歧义编码测试由testGB18030BytesThatLookLikeValidUTF8DecodeAsChinese改为testAmbiguousGB18030AndUTF8BytesPreferUTF8，删除I/O保留，所以一直排除；R2-01至10旧28清单逐字同，R2-11至20新28清单逐字同，其他27项一致，不能说20轮字节从未变化。R2-04 ce29b89按当时授权把两项锁屏撤销预期替换为授权continuity预期，前三轮仍是旧方法，后续为新方法，不做额外actual映射。collector-attempts.json保留本次证据脚本四次断言停止原因；不是产品红测，旧现场未清理。
- 原生红/最终绿证据汇总分别为：R2-01仅有Mac摘取旧越界及iOS最终6过，不冒称旧版iOS红；R2-02红4败绿4；03红1过4败绿5；04红2败绿64；05红7过3败绿10；06红3败绿67；07红1败绿15；08红3败绿85；09红3败绿13；10红3败绿17；11红2败绿5；12红5败绿25；13红2败绿6；14红2败绿12；15红3败绿74；16红5败绿16；17红3败绿80；18红4败绿90；19红2败绿26；20红2败绿21。原生宿主与完整App单测覆盖不同，不能相加作独立测试数。宿主编译/启动失败和旧失败测试仍按各项原记录保留。
- 隐私静态调用链核Reader/PDF/迷你播放器→SpeechStartDialogs→明确同意→提取/合成，PDF请求页保护及换书/换页/失败重试/从头重读重新确认保持；TXT可先本地加载。FishAudioClient忽略外传model参数，实际请求头固定s3-pro-free，402不重试或付费回退，试听独立确认只发固定短句和voiceID；目录匿名仅发主动提交关键词/筛选/页码。Keychain保持WhenUnlockedThisDeviceOnly，Debug仅明确缺项回填且成功清除后禁用；设置无值查询禁止认证，草稿与配置分离，失败/取消迟到不谎存或谎清。确认同步取内存会话Key，暂停/续播/跳段/换声复用；stop/fail/end/移除当前书/成功清Key汇流取消清理，成功clear也停止试听。释放Swift持有不保证即时抹除在途系统字符串副本。
- 检索应用日志与错误展示：普通应用日志仅固定音频停用失败说明和模拟器导入数量；Reader/试听/设置屏蔽任意底层transport说明，未发现正文/凭据/音频内容被应用日志输出。Books在本机Application Support并标记排除备份，请求no-store及禁用缓存。此为源码范围，不能证明OS、服务端的内部日志或留存。privacy-audit.json记录文件/SHA与限制，没有真实Keychain/认证、网络抓包或服务端证明。
- 执行python3 -B build/r2/r2-21/audit_history.py：对全部54待推提交（初始34+R2-01至20）的每棵树去重扫描374文本blob，覆盖中间与后来移除版本；另只读检查54提交说明及逐项git show --check。已列私钥/常见服务令牌/带凭据URL/凭据上下文高熵规则均无命中，54格式检查均0；未发现受保护书籍/音频/模型/密钥文件路径，扫描不保证不存在任何形式敏感信息，不输出匹配值。历史文件移除仅审查Git记录，不能追溯证明当时实际文件操作，未擅自改写历史。全部54提交及文件范围见history-audit.json，当前本项纯文档提交另计。
- 有效本地跟踪为main→origin/main，推送URL指向GitHub MaizeDev/AIReader，无URL凭据、额外pushURL、URL重写、mirror、额外tag/submodule推送或命令覆盖；有效.git/hooks无非样例hook，54树无部署发布配置或工程内嵌构建脚本，project.yml及已提交生成工程相对origin不变。没有fetch、远端设置查询或推送，origin/main只是本地缓存；不能确认服务端hook、GitHub Apps、仓库设置或外部部署集成不存在，最终推送前由总控重新核对。详见remote-hooks-audit.json、push-options-audit.json及supplemental-history-audit.json。
- 交互/性能/可访问性按证据分开：R2-18是真实UISlider/Coordinator和测试UIWindow/scene内控件接线/辅助功能步进；R2-19/20是普通摘取状态宿主，不等于正式SwiftUI页面/手势/系统VO。只读重开历史build/access-15.EGWGly/layout.xcresult为6过、0败/跳过、1运行时警告，仅旧隔离App模拟旁白与大字证据；LOG旧voice-ui的7+2路径当前不在工作区，本项仅引用历史记录，未独立重开、未称覆盖当前源码或警告消除。R2-10自造52.5万UTF16旧约1.021/8.998秒、新约3.18/1.40毫秒是模拟器单次样本，不作统计基准、App/真机能耗或长期稳定性保证。没有新增正式UI/截图/真实旁白/音频/锁屏/Keychain/磁盘重启/真机验证，继续保留进度页真机待验项。24小时守护及原截止由总控继续，本项收口不授权提前结束或推送。
- 详细入口为本地build/r2/r2-21/REVIEW.md、regression-matrix.json、current-hash-audit.json及两个historical-name-mapping.json；证据不入库。文档内容/相对链接/差异和证据JSON/脚本AST核对后交总控独立只读审查；本项仅PROGRESS及本文档追加精确本地提交，README已有隐私说明准确，无额外澄清需要。审查完成状态随后记录，未把待审写成已通过。
- 提交前两项独立只读复审均已正式STOPPED_READING、无阻断：历史审重新逐一核20轮名称/次数/Passed、仅01/02各五双射、两时代排除及R2-04语义变更，190份旧证据SHA、审查证据、98/104/7及48保护一致；隐私/待推历史审独立重算54=34+20、374文本blob共11,100,105字节及54提交说明扫描和格式检查，19处引用SHA/调用链/本地配置无产品阻断。按审查建议将进度页措辞限定为“工程内嵌构建脚本”，并把过时的“第14任保留总控、本线程和原心跳”改成“当任保留唯一总控身份、当前线程和原心跳”；原串行及仅余量不足换届语义保持，不改旧LOG。总控核新文档SHA和精确差异，文档内容/相对链接/追加前缀/scoped及cached差异格式重核通过后，仅这两个文档精确独立本地提交并STOPPED_WRITING归还全部权；未推送，真机待验与24小时守护仍由总控按原约定继续。


## 2027-01-02 · 全面审查 F01：PDF 退出保存失败的进程内恢复

- 范围仅 `Sources/Presentation/Reader/PDFMarkup.swift`、`PDFPages.swift`、`ReaderView.swift`、新增 `Tests/PDFMarkupRecoveryTests.swift` 及本次进度/日志；原 `PDFReaderTests.swift`、`PDFMarkupHistoryTests.swift` 未修改。执行者为 F01 唯一产品写者与提交者，主线程负责隔离验证和最终集成；未写 HANDOFF、派工、启动其他修复或推送。
- 保存失败前复制各页目标数据及已保存基线，回滚后由进程内纯数据恢复存储持有，不保留 PDFMarkup、画布或 SwiftData 模型。按书籍 UUID、PersistentIdentifier 和导入时间核对恢复身份，重开时提供错误反馈、工具栏重试及重做入口；成功保存按实际笔迹出队，空保存不能误清除失败目标，部分重做和另一页新编辑保留未恢复页。原对象可释放；无新增依赖、磁盘格式、schema 或网络数据流，未向外发送笔迹。
- 返回按钮及 ReaderView 辅助功能 escape 共用同一 PDFMarkup，先调用 prepareToClose，失败保留阅读器并提示重试；UIViewRepresentable 拆卸继续 flush 捕获尚未回调末笔，交互式返回等无法阻止的退出由恢复存储兜底。此草稿仅在当前 App 进程内有效，进程终止后无法保证恢复，不是磁盘持久化或崩溃恢复。
- 新增10项纯内存测试：明确退出失败/重试、拆卸释放后重开、跨页重复失败和空保存、成功出队后后续擦除不复用、失败擦空页与另一页同时恢复、部分重做后重开、不同书同文件名隔离、其他页新分支不丢失败页、删书后同 UUID/导入时间重导隔离、跨存储同 UUID 隔离。使用 SwiftData 内存容器、内存 PDFPage 与自造 PencilKit 笔画，无测试文件创建/永久删除。拆卸用例直接调用相同 flush 入口并核对象释放，不是实际返回手势或正式 UI 验收。
- 主线程先核基线26项通过、0失败/跳过、runtimeWarnings 空；随后独立审查通过，冻结四输入由 `build/review-fixes/validation/f01-db19ad0b/run.sh` 在隔离源码快照中调用未改 `/bin/bash ./scripts/verify.sh`。完整隔离构建通过，execution.log 结束为 All checks passed；summary.json 为36项 Passed、0失败、0跳过、0预期失败、runtimeWarnings 空。定向类为 PDFReaderTests、PDFMarkupHistoryTests、PDFMarkupRecoveryTests，原两项 PDF 磁盘清理测试 testSearchReturnsEveryOccurrenceOnSamePage 与 testSearchReturnsSelectableRangeOnMatchingPage 排除，非全量回归；36项为原26项加新增10项。复用 iPhone Air / iOS 27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17）。测试编译保留 weak variable released was never mutated 提示，不属于运行时警告，未为此改变冻结输入。F01 执行者未自行运行构建、verify 或占用模拟器。
- 收口只读重核 summary、run.sh、execution.log 及 manifest：四个当前源码/测试 SHA 与冻结值和 original_hashes 一致；48个受保护文件 SHA 全部保持。PROGRESS 新增本轮修复节，本文仅追加；文档链接、原日志前缀、精确差异及 cached diff/check 在提交前核对。未做实际手写 UI、返回手势、VoiceOver 播报/退出、磁盘重启、截图或真机验收。独立本地提交后 STOPPED_WRITING 交回主线程，最终集成和推送由主线程负责。


## 2027-01-02 · 全面审查 F02：删除数据库提交前持久登记清理候选

- 范围仅 `Sources/Services/BookRemovalService.swift`、`BookImportCommitter.swift`、`Tests/BookRemovalServiceTests.swift`、新增 `Tests/BookRemovalRecoveryTests.swift` 及进度/本文档。F01 基线9d21dbb，执行者为 F02 唯一产品写者与提交者；主线程独立审查和隔离验证。未写 HANDOFF、派工、扩项或推送，原工程、指纹测试、Assets/design 用户差异保持。
- 在任何 context.delete/save 之前，整批登记无保留引用的安全副本名并调用 synchronize；同步失败抛错，不删除数据库记录、不停止播放、不清进度、不操作文件。新增可注入 throwing preparePendingCleanup 闭包，默认使用既有账本；原 recordPendingCleanup 失败重试接口保留。数据库保存失败时登记仍保留，后续启动清理重新核对实际已保存及待保存引用；成功删除的账本可由既有清理按文件缺失安全出队。不引入依赖、磁盘格式或 schema 变更。
- 新增5项回归覆盖整批一次同步及保留旧账本、无效批次/空集合不写账本、同步失败无数据库/播放/进度/文件副作用、数据库实际 save 后尚未删文件的中断边界可由同步快照恢复、保存失败后启动清理保护正文和封面。原9项移除测试新增 prepare 闭包替身，核保存前已登记、共享及大小写引用和不安全路径不登记，不污染 standard；原6项 BookImportInterruptionTests 一并定向验证。
- 持久边界回归使用纯内存 UserDefaults 子类覆盖 stringArray/set/synchronize，以成功同步快照模拟重开账本，并在真实 SwiftData 内存容器调用 save；中断用例的保存钩子在实际 save 后抛出专用错误，阻止后续文件清理。不是实际进程 kill、磁盘持久化或断电实测。启动清理使用本例 mkdir0700 独占沙盒和自造普通文件，核真实路径、owner、inode、目录内容及文件内容/硬链接数；removeFile stub 只记录请求，全部目录与文件保留，无真实删除。
- 执行者先运行 `xcrun swiftc -frontend -parse Sources/Services/BookRemovalService.swift Sources/Services/BookImportCommitter.swift Tests/BookRemovalServiceTests.swift Tests/BookRemovalRecoveryTests.swift` 及范围内 `git diff --check`，均通过。主线程独立代码审查通过后，以 `build/review-fixes/validation/f02-8112ae23/run.sh` 调用未改 `/bin/bash ./scripts/verify.sh`：完整隔离构建及上述三类20项全部通过，0失败、0跳过、0预期失败，runtimeWarnings 空；execution.log 结束为 All checks passed。复用 iPhone Air / iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17）。保留原28项安全排除，非全量回归；编译仍提示既有 PDFMarkupRecoveryTests weak 变量未变更，不属于结果包运行时警告。执行者未自行运行构建或占用模拟器。
- 收口只读核 summary.json、execution.log、run.sh、wrapper、manifest：四个当前源码/测试 SHA 与冻结值及 original_hashes 一致，verify.sh 与隔离副本逐字相同，48个保护 SHA 一致、暂存为空。进度新增 F02 节，本文仅追加；提交前检查文档链接、原日志前缀及精确 cached diff/check。未做正式移除交互、真机 kill/重启、磁盘故障或真机验收；独立本地提交后 STOPPED_WRITING 交回主线程，不推送。


## 2027-01-02 · 全面审查 F03：EPUB 手动翻页按正文实际可见范围定位

- 基线01d7bd9，范围仅 ReaderView、ReadiumPublicationService、新增 EPUBVisibleSpeechAnchors、EPUBSpeechAnchorTests、新增 EPUBVisibleSpeechAnchorTests/EPUBAnchorResolutionGateTests 及 README/进度/本文档。唯一产品和提交写者由主线程授权；主线程独立审查并负责隔离构建/模拟器，执行者未自行构建、运行测试或占用设备，未写 HANDOFF、派工、扩入 F04 或推送。工程、指纹测试及 Assets/design 原有用户改动保持。
- 根因调用链不再把 Readium 内容元素 index/count 的 totalProgression 与导航器实际渲染滚动进度比较；删除 nearest API。当前事件候选先严格按 Readium isEquivalentTo 筛选同 href，再保留原提取顺序。候选 selector/highlight 统一 JSON 编码，额外转义 $ 和行分隔符；每项单独捕获无效 selector。TreeWalker 累积文本节点的 UTF-16 位置，仅对精确且唯一的 highlight 构造 Range，逐碎片 getClientRects 检查正面积与二维视口相交；嵌套父容器前后文不会因包含可见子段而被整体矩形误选。无匹配、缺少 selector/highlight、重复文本歧义、无正文或 JS 失败都忽略，不回退进度或邻章。桥接结果拒绝 Bool、非整数、越界、重复/乱序及损坏值；当前朗读锚点已在可见集合时不回退页首。
- EPUBAnchorResolutionGate 以取消加代次拒绝已进入 WebKit 的迟到结果，每个位置事件先失效旧请求，包括随后被程序跳页保护忽略的事件；程序 go 开始、退出、朗读位置/source/anchors、字号/颜色/尺寸变化亦失效。返回另核阅读器可见、同书活动朗读、source 与 anchors 快照、导航器实例及 currentLocation 同 href。F04 原跟随任务取消/提前记录 offset/导航失败调度逻辑没有重构，晚到通知来源的更完整辨别仍不属于本项。Readium 3.11.1 固定版式公开双页脚本缺少结果返回，因此 metadata.layout == .fixed 时安全忽略手动重定位；不访问私有 WebView，不改依赖/工程/签名/数据格式。
- 当前7项纯值测试替换旧4项 nearest 语义测试，覆盖当前章0.490、目标0.499、下一章0.500的严格同 href、无进度、缺失信息、顺序、错误返回、可见当前锚点不回退及原 offset 查找；新增8项真实 nonPersistent WKWebView 测试用自造 HTML 运行实际产品脚本，覆盖长段跨视口与短尾、跨章同 selector/text、嵌套同 selector 前后文/子段、多列、RTL/竖排、无效 selector/歧义/隐藏、图片空白页及 UTF-16 跨节点/安全编码。新增5项 continuation 门控测试覆盖旧页晚于新页返回、失效无替代、显式取消、旧完成不污染新请求和失败后恢复；无固定 sleep、网络 URL、真实书籍或文件删除。原 EPUBSpeechContentTests 六项保持。
- 执行者运行六文件 xcrun swiftc -frontend -parse 及范围内 git diff --check 通过后冻结；主线程以 build/review-fixes/validation/f03-d176cb8b/run.sh 调用未改 scripts/verify.sh，完整隔离构建通过、26项中25过1败、0跳过、runtimeWarnings 空。失败仅为 testLongParagraphAcrossViewportDoesNotJumpToShortTail 的第二个严格断言 actual [0] expected [1500]；首个中段断言及其余25项通过。旧现场保留，没有旧几何，不能断言旧失败由 scrollIntoView 异步、滚动范围或某一布局原因造成。
- 经主线程指定，仅调整该测试为按实际尾段坐标显式 scrollTo，并等待两次 requestAnimationFrame；滚动前后 scrollY、视口、scrollHeight、long/tail 的真实文本 Range.getClientRects 以 keepAlways 附件保留。先严格检查中段只见长段、尾页只见尾段的夹具前提，再执行原 [0]/[1500] 断言，未放宽期望；诊断的 selectNodeContents 只用于此自造纯文本 p，不改变产品精确 Range 算法。两处测试 Any? 结果显式 XCTUnwrap 消除隐式桥接警告，其余五个冻结源码/测试 SHA 不变。
- 主线程再次执行 build/review-fixes/validation/f03b-0a6d30a5/run.sh：未改 scripts/verify.sh 完整隔离构建及 EPUBSpeechAnchorTests、EPUBVisibleSpeechAnchorTests、EPUBAnchorResolutionGateTests、EPUBSpeechContentTests 共26项全部通过，0失败、0跳过、0预期失败、runtimeWarnings 空，execution.log 结束 All checks passed。复用 iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），原28项安全排除保持，非全量。仍有既有 PDFMarkupRecoveryTests weak 变量未变更编译提示，不是运行时警告。真实几何导出位于同 run 的 geometry/：middle 实际/目标300，320×172视口、scrollHeight1908，long8个可见碎片/tail0；tail 实际/目标1584，同视口和高度，long0/tail1。只证明修改后的夹具与产品断言通过，不证明旧失败具体原因。
- 收口只读核 summary/execution.log/run.sh/wrapper/manifest 与两份几何附件；六个当前冻结源码/测试 SHA 与 original_hashes 一致，verify.sh 与隔离副本逐字相同，48保护 SHA 一致。README 明确固定版式与精确匹配失败安全忽略；PROGRESS 新增 F03 节，本文仅追加，提交前核原日志前缀、文档链接和精确 cached diff/check。真实 WebKit 几何不是正式 Readium 阅读器端到端 UI，固定版式安全分支和 View 接线仅静态核对；未做正式翻页手势、VoiceOver、截图、私人书籍、真实朗读音频或真机验收。独立本地提交后 STOPPED_WRITING 交回主线程，不推送。


## 2027-01-02 · 全面审查 F04：EPUB 最新朗读目标串行跟随

- 基线6ab5075，本项唯一产品/测试/文档写者与提交者由总控明确授权。范围为新增 EPUBSpeechFollowCoordinator、ReaderView、EPUBPages、新增 EPUBSpeechFollowTests、EPUBVisibleSpeechAnchorTests 的单一 nested 滚动夹具及必要几何 helper、README、PROGRESS 和本文追加。未写唯一 HANDOFF、派工或推送，工程、指纹测试及 Assets/design 原有用户差异保持；无新依赖、签名、Team、最低系统或发布配置变更。
- 旧 ReaderView 在 go 前先写 lastEPUBAnchorOffset，取消旧 Task 后立即起新 go 且忽略 Bool。现由绑定实际 navigator 身份的单一 drain 处理朗读与目录目标，只保留最新待处理项，等不可取消的在途 go 实际返回再继续。只有 true 确认朗读锚点，false 最多两次尝试并保留 pending 等后续目标、初次位置就绪或重新显示事件；不空转或无限重试。needsNavigation 防止失败或中间导航后错误复用旧确认页，A-B-A 在 B 已开始后仍返回 A。退出/替换 navigator 用可见会话代次拒绝迟到结果，清朗读使用独立 speech 代次，不会使正在执行的目录跳转误判失效后重复 go。
- ReaderView 新增本实例显示状态门控，重新出现、open 完成及 EPUBPages 首个真实位置通知均重新提交当前朗读目标；EPUBPages 按 ObjectIdentifier(navigator) 显式重建，避免新 parent 绑定旧 representable controller。F03 正文 Range/DOM 脚本及其解析代次机制保持。目录 go 同样串行；经独立审查核 Readium 3.11.1 源码，currentLocation 由 idle 后异步轮询更新，故移除初稿在 go 返回后主动读取 currentLocation 的补偿接口，沿用正常 locationDidChange，避免旧章 locator 作用于新 DOM。未扩展完整用户/程序输入来源识别工程。
- 新增14项纯内存回归以 continuation 控制不响应取消的 go，覆盖 A-B-C 最新覆盖、确认 A 后 B 在途再回 A、首个 A 在途 A-B-A 去除过时 B、false 两次上限及同目标就绪重试、失败保留旧成功状态但不能误去重、navigator 未提供时不假成功、快速退出重入、替换 navigator、退出后迟到成功、清朗读隔离新目标、目录排队与成功失效旧朗读确认、目录在途清朗读不重复 go、目录失败保留 pending 与后续朗读、实际可见锚点和成功目标去重。替身不联网、不访问 Key 或私人书籍、不创建或删除测试文件；状态机回归不等于真实 Readium go/UI 验收。
- 先执行 xcrun simctl list devices available；sandbox 内 CoreSimulator 连接/日志权限受限失败，按必要范围权限重新读取成功，复用已 Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建、重置、抹除或删除设备。执行五文件 xcrun swiftc -frontend -parse 与本项 git diff --check 通过；使用现有 prepare_validation.py 冻结隔离源码，通过各 run.sh 调用未改 scripts/verify.sh，主工程未运行 xcodegen 或覆盖。独立 bundle、测试存储沙盒、固定 Package 缓存及原28项安全排除保持，非全量回归。
- 首轮 f04-07db2610 为复审前候选快照（含随后撤回的 currentLocation 补偿），完整隔离构建通过、40项39过1败、0跳过/预期失败/结果包运行时警告；新增14项均通过，唯一失败既有 testNestedParentBeforeAndAfterRangesDoNotIncludeChild 的 child 断言 actual [0]、expected [10]。该夹具当时使用 scrollIntoView，未保留 nested 几何，原因未证实。总控明确授权仅修该夹具：按目标真实 top 显式 scrollTo、等待两次 requestAnimationFrame，keepAlways 保留 before/child/after 三个纯文本 Range 的真实矩形；先严格核仅目标文本可见且实际滚动等于目标±0.5，再执行原 [10]/[20]，不改产品算法或放宽期望。旧快照、结果包和失败 summary 全保留，未重跑旧 run。
- 最终执行 REVIEW_TEST_TARGETS=EPUBSpeechFollowTests,EPUBSpeechAnchorTests,EPUBAnchorResolutionGateTests,EPUBVisibleSpeechAnchorTests,EPUBSpeechContentTests bash build/review-fixes/validation/f04b-c42aaa88/run.sh，最外层 stdout/stderr 独占普通 execution.log。未改 verify.sh 完整隔离构建成功、exit0/All checks passed；summary 为40 Passed、0失败/跳过/预期失败、runtimeWarnings 空。tests.json 与五类冻结源码逐名一次核对：follow14、anchor7、gate5、WK8、content6；audit.json 保留实际名称、五输入 SHA 与 manifest 一致、48保护 SHA 保持及28排除清单结论。仍有既有 weak variable released was never mutated 编译提示，非结果包运行时警告；编译日志另有本机 provisioning profile/provider 与 generic simulator placeholder 提示，未改签名配置。
- 几何附件导出于最终 run 的 geometry/：nested child 实际/目标 scrollY280，after560，视口320×172、scrollHeight840，分别只有 child/after 文本碎片可见；原严格产品断言均通过。另保留长段 middle/tail 原附件。这只证明修改后夹具前提与产品断言，不证明首轮失败的具体原因。总控独立核完整结果、日志、冻结/保护 SHA 和空暂存，独立产品审 STOPPED_READING 无阻断后，授权更新本文档并精确本地提交。
- 正式 Readium 阅读器朗读跟随、目录选择、快速退入、VoiceOver、截图、真实音频与真机均未验；真实 WK 几何不能替代正式 UI。连续两次导航失败会保留待定位目标并等待下一事件，未宣称导航器持续异常可无条件自动恢复。本项精确核文档链接、原 LOG 前缀、scoped/cached diff 及格式后独立本地提交，STOPPED_WRITING 归还总控；F05/F06、最终统一回归与一次推送由总控继续。


## 2027-01-02 · 全面审查 F05：模拟器完整部署门槛与已启动优先

- 基线4106577，按总控明确授权成为本项唯一脚本、配套测试、产品文档和提交写者；先只读核对现场后仅修改 scripts/select_simulator.py、新增 scripts/tests/test_select_simulator.py、README、PROGRESS及本文追加。不改 verify.sh、project.yml、生成工程或导入脚本，不接总控、不写唯一HANDOFF、不派工、不推送；无新依赖或部署/签名配置变更。
- 旧脚本在显式UDID时绕过版本门槛，自动选择仅比较major>=26且先版本后Booted。修改前使用自造设备列表执行旧函数，三目标均实际不符：自动接受26.0、显式接受25.0、在兼容Booted26.1与Shutdown27.2之间选后者。证据 build/review-fixes/f05-evidence-44bfa0ec/baseline.json 保存原脚本SHA、基线提交及预期/实际；不是真实旧系统启动实测。
- 现按project.yml既有缩进路径读取唯一options.deploymentTarget.iOS，目标IPHONEOS_DEPLOYMENT_TARGET覆盖须归一后同值；只接受明确数字标量，缺失、变量、歧义或不一致失败，不引入YAML解析依赖。版本补齐三段比较，26.1与26.1.0等价；自动与显式设备都先过完整最低版本、可用性和iPhone校验。候选按Booted、版本、名称、UDID排序，显式不兼容不自动回退。select为无I/O的选择函数；CLI仅在stdout输出UDID，诊断写stderr，配置相对脚本定位而非依赖调用目录。
- 新增15项纯内存Python单测，覆盖26.0及26.0.9拒绝、26.1/26.1.0/26.1.1接受、显式旧/不可用/iPad/非iOS/未知设备失败、显式兼容Shutdown仍被尊重、Booted优于更新Shutdown、同状态最新版本及稳定排序、无Booted时兼容Shutdown回退、非iOS和损坏runtime过滤、最低版本归一/继承、缺失/重复/非数字/冲突配置、无关iOS字段不影响，以及真实CLI的stdout和不回退错误。全部只用构造元数据/配置文本和子进程stdin；不新建或删除测试文件、不读Key、书籍或调用网络。
- 执行 python3 -B -m unittest discover -s scripts/tests -p test_select_simulator.py -v，15项全部通过；AST与本项git diff --check通过，日志 build/review-fixes/f05-evidence-44bfa0ec/python-tests.log。总控独立复跑15项亦通过并独立产品审无阻断。
- 验证前先列xcrun simctl list devices available；sandbox内CoreSimulator连接/日志权限受限，必要范围权限读取成功，复用已Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未启停其他设备、新建、重置、抹除或删除设备。以REVIEW_TEST_TARGETS=EPUBSpeechFollowTests运行prepare_validation.py冻结，再执行 bash build/review-fixes/validation/f05-689bff23/run.sh，外层stdout/stderr独占execution.log；隔离副本调用未改scripts/verify.sh，完整构建及14项定向回归通过，exit0/All checks passed。只有隔离工程运行xcodegen，主工程保持。
- xcresulttool首次沙箱导出因TestReport缓存写权限失败，必要权限重新导出summary/tests成功，未因此重跑构建或测试。summary为14 Passed，0失败/跳过/预期失败、runtimeWarnings空；tests.json与冻结源码14方法逐名一次核对。audit.json核107输入当前SHA与manifest逐一一致、48保护SHA保持、原28安全排除保持、verify.sh与隔离副本逐字相同；非全量回归。已有本机provisioning profile/provider和generic simulator placeholder提示保留，未改签名设置。
- 总控独立复核上述结果、冻结/保护SHA与产品差异无阻断后授权本项文档/精确提交。未做实际机型/系统选择矩阵、正式App UI、书籍导入、截图或真机验证，纯元数据回归不替代这些验收。本文保持旧前缀仅追加，文档链接与scoped/cached差异检查后精确独立本地提交并STOPPED_WRITING归还全部权；F06、最后统一安全回归与一次正常推送由总控继续。


## 2027-01-02 · 全面审查 F06：模拟器导入缓存可恢复清理与统一删除日志

- 基线2771022，按第3代总控授权成为本项唯一脚本/测试/产品文档及构建写者；范围仅 scripts/import_simulator_books.sh、新增 scripts/prepare_simulator_import.swift、scripts/tests/SimulatorImportCleanupTests.swift、scripts/tests/test_import_simulator_books.py、README、PROGRESS与本文追加。不写唯一HANDOFF、不派工、不推送；工程、指纹测试、Assets/design等48保护SHA保持，无依赖、签名、Team、部署或发布配置变更。
- 静态确认旧脚本直接 rm -rf 导入缓存且在复制结束后才终止 App，未执行旧危险分支。现先终止目标 App，只有明确 NSPOSIXErrorDomain code=3 未运行可继续；code13、code30及其他域的code3均停止。清理helper以Swift6/strict-concurrency=complete编译在脚本既有derived-data目录，生产CLI没有日志或移动绕过环境变量；书籍计数和复制使用NUL分隔，保留空格、竖线、换行等文件名。
- helper逐层lstat拒绝书源、容器、固定导入子路径及日志祖先的symlink/非目录；拒绝书源与目标双向祖先/相同及大小写重叠，不跟随链接清理。旧目录整项移动；日志固定/Users/wheat/Desktop/删除记录.md，须预先存在、普通非链接/单硬链接且可追加，以O_APPEND/O_NOFOLLOW打开并fstat核身份、非阻塞独占锁；每次append前重验祖先/最终身份，每行fsync后才继续。追加中文表头及待处理，再重验目标身份并调用唯一Foundation trashItem，成功仅在原路径缺失、实际返回路径存在且身份一致后记录已移至废纸篓，之后才创建替换目录。时间含本地UTC偏移，UUID同项前后对应，竖线/换行/反斜线转义，不记书籍内容。
- 移动失败写失败或待核实；移动返回路径缺失、结果身份不符或移动后lstat报错均记录待核实及实际返回路径/异常。移动前重验失败写已跳过；结果日志失败时错误包含受影响目标、已移动返回路径或已跳过未移动状态并停止，不重试移动，不改永久删除。缺少旧目录时无删除、不要求创建日志。日志缺失/不安全时只停止，测试和本任务未创建或修改真实统一日志。
- 执行bash -n、Python AST和Swift helper typecheck通过。初次Swift typecheck因默认~/.cache/clang/ModuleCache写权限失败，改为本项build下专用缓存后通过；补充显式Swift6严格检查时测试存储的static FileManager非Sendable编译失败，改为无存储计算属性后严格编译和全部用例通过，没有关闭并发检查。较早的26项测试证据和全部自造沙盒保留，未删除旧现场。
- 最终原生测试编译命令为xcrun swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library -D SIMULATOR_IMPORT_TESTING（专用module-cache-path），27项全部通过；涵盖新目录无删除、待处理先于唯一移动、同ID/真实返回路径/转义、移动失败与不明结果、待处理写失败不移动、移动成功/跳过后的结果写失败、移动后核验ENOTDIR错误、目标变更、日志缺失/目录/软硬链接/只读/祖先链接/占用/移动后祖先变更、容器/书源/目标祖先链接、三向重叠与组件边界。移动替身只在本次独占0700测试沙盒重命名保留目录，不触及真实废纸篓；全部文件保留。证据build/review-fixes/f06-evidence-e4976982/swift-compile-v2.log、swift-tests-v2.log、helper-typecheck-v2.log。
- python3 -B -m unittest discover -s scripts/tests -p test_import_simulator_books.py -v：7项全部通过，以复制的实际shell脚本和xcrun/xcodegen/xcodebuild命令替身验证终止/清理/复制/启动顺序、含换行与竖线的三个样本、明确未运行/其他终止错误、清理失败和helper编译失败停止。替身不调用真实simctl或编译器，不访问Key/网络/书籍；测试沙盒全部保留，证据同目录shell-tests-v2.log与syntax-v2.log。
- 验证前先xcrun simctl list devices available，沙箱内CoreSimulator连接/日志权限阻断后，必要范围提权读取成功；复用已Booted iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17），未新建/重置/删除设备。以REVIEW_TEST_TARGETS=EPUBSpeechFollowTests python3 build/review-fixes/prepare_validation.py f06冻结f06-979ce422，执行该run.sh，外层stdout/stderr独占execution.log；隔离副本调用未改verify.sh完整构建和14项定向回归通过，exit0/All checks passed。只有隔离工程运行XcodeGen；既有weak变量编译提示及本机provisioning provider/generic simulator placeholder提示保留，未改签名设置。
- xcresulttool导出summary/tests，14方法与冻结源码逐名一次Passed，0失败/跳过/预期失败、runtimeWarnings空；audit.json核110输入SHA与manifest一致、48保护SHA保持、原28排除与F05逐字相同、verify.sh与隔离副本逐字相同，非全量回归。正式App导入/真实废纸篓移动/真实统一日志写入/私人书籍/Readium UI/截图及真机均未验，不把注入替身结果当作这些验收。独立本地提交前交总控只读审查，提交后STOPPED_WRITING交回；整轮安全回归、最终远端与历史审查及一次普通推送由总控负责。


## 2027-01-02 · 全面审查 F01–F06：整轮安全回归与最终交付核验

- 第3代总控在F06执行者STOPPED_WRITING后持有唯一文档/构建/模拟器/提交写权，六项独立提交依次为9d21dbb、01d7bd9、6ab5075、4106577、2771022、e30b093。最终产品HEAD e30b093456bc20a30fa6c45023ef7783301ceb16；本项仅记录整轮结果，不新增产品修改。48原用户保护文件SHA和工作树保持，暂存空。
- 独立只读安全审查核当前407个测试方法，较基线362净增45；F01新增10、F02新增5、F03净增16、F04新增14。原28排除均逐名存在，所有本轮现场excluded.txt逐字相同，SHA256为340791ec820a4f5a40f840e61ca28f6b3c0443193019d8b00aa612a7f40cb76d。新增测试纯内存/非持久WK或删除替身；旧TXT测试唯一选入真实副本清理helper与基线逐字保持，只核实本次专用独占沙盒归属后清理自建副本，原件与目录保留，符合自动化测试例外。
- 最终验证前列xcrun simctl list devices available -j，保存devices.json并确认兼容iPhone Air/iOS27.2（42E34684-F1C0-44C3-A80E-B4DBBD7E6C17）已Booted；仅复用该设备，没有新建/重置/抹除/删除设备。env -u REVIEW_TEST_TARGETS python3 build/review-fixes/prepare_validation.py final-safe冻结final-safe-a5cb1e4f；env -u REVIEW_TEST_TARGETS bash该run.sh，stdout/stderr独占execution.log。必要范围权限用于CoreSimulator与测试报告缓存，主工程未运行XcodeGen；隔离副本调用未改scripts/verify.sh，wrapper仅固定Package缓存/pins、独立bundle/安全存储及28排除，不添加only-testing。
- 完整隔离构建和单元测试exit0，execution.log结束All checks passed。xcresulttool导出summary/tests，379 Passed、0失败/跳过/预期失败、runtimeWarnings空。根将当前407方法减去28排除，与实际379方法双向逐名一次核对，全通过无重复；110当前输入与manifest SHA一致、48保护SHA一致、verify.sh与隔离副本逐字相同，audit.json记录准确名称。仍是非全量回归；既有weak变量编译提示、本机provisioning provider及generic simulator placeholder提示不属于结果包运行时警告，未改签名配置。
- F05的15Python回归、F06的27Swift6严格并发注入回归及7shell替身回归沿用各项独立验证证据，未无故重复运行。真实废纸篓/统一日志/私人书籍/网络合成均未作为测试输入；不将替身或nonPersistent WK结果当作正式Readium UI、手势、VoiceOver、真实音频或真机验收，F01恢复仅当前进程内有效。
- 独立历史/隐私审查：F01–F05五提交573条提交树记录/139唯一文本对象及说明，F06完整树121文本对象及说明，8类敏感规则0命中、禁入书籍/音频/模型/证书等扩展0，提交范围不含保护路径，历史格式检查通过。origin/main实时仍为5036806336301873d9dc3f2d74589cdbaeda86c0，跟踪为main→origin/main；本地无有效hook、工程嵌入脚本或已跟踪部署配置，GitHub workflows/webhooks/deployments/environments空。基线Vercel suite143764075048自2027-01-01T14:00:25Z起queued且0实际run，前三提交亦无run/status，未发现实际部署证据；外部App配置查询不可见，保留未知，不据空suite宣称实际部署或不存在外部集成。扫描规则及可读接口不保证排除所有敏感信息或外部配置。
- 本文仅追加，进度增加整轮结论。总控精确核最终文档差异、链接、原日志前缀及cached diff/check后独立本地提交；所有业务已结束且无在途写者后，最终再核远端/全部待推历史，按已有授权一次普通推送origin/main，不创建PR、不合并、不部署发布。推送实际结果记录于本地唯一交接入口和最终交付消息。未做正式UI、截图或真机实测，留给用户真机验收。

## 2027-01-02 · 用户授权清理重复 AIReader 构建

- 用户针对大量同名 App 明确要求清理。核实际根目录、Git 现场、最新 COMPLETED 交接及本机进程，无在途构建；仅移动本项目 build 内旧的最外层 AIReader.app，不触碰其他项目、全局 DerivedData、模拟器安装或书籍数据。
- 完整目录枚举为 90 份，其中一份缺少 Info.plist，故此前按 Info.plist 计数为 89。冻结清单后保留主 build/DerivedData 与最新 review-fixes/validation/source/build/DerivedData 中各一份，原生 FileManager.trashItem 移动其余 88 份；其移动前 du -sk 合计 1,435,580 KiB（约 1.37 GiB）。未清空废纸篓，移动不代表磁盘空间已释放；未扩大清理其他缓存或构建目录。
- 复用 scripts/prepare_simulator_import.swift 的路径与身份检查、原生日志锁及 fsync、废纸篓 API；专用执行器只在忽略的 build/app-cleanup-20270102 内。逐项拒绝链接祖先、核清单设备号/inode、同步统一删除日志待处理、移动、核原路径消失及实际返回身份、同步同编号结果；88项全部成功，共176条记录，实际废纸篓路径完整。
- 执行 xcrun swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library -D SIMULATOR_IMPORT_TESTING 编译清理工具通过；执行 cleanup-apps 后，python3 -B build/app-cleanup-20270102/prepare.py verify 核 88 个源路径消失和废纸篓身份、两份保留构建、167 个受保护文件 SHA-256、原 Git 状态均通过；另逐项核统一日志同编号两条与实际路径通过。manifest.json 和 result.json 仅本地留存，不提交绝对废纸篓路径清单。
- 所有既有日志、xcresult、manifest、源码快照和交接入口保留；用户工程、指纹测试、Assets/design 改动保持。产品代码未修改，本次未重新构建 App、运行测试、启动模拟器或做真机验收；仅同步进度与本追加记录，不把清理工具编译当作产品构建通过。
