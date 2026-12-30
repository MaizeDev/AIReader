# AIReader 交接状态

> 供新会话 / 新窗口直接继续，无需回看长对话。最近更新：2026-12-30 19:33 CST。

## 目标与时间

- 目标：对 AIReader 累计 24 小时深度打磨，**2026-12-29 21:28 起至 2026-12-30 21:28 止**。
- 当前：**已进行约 22 小时，剩余约 2 小时**（至今晚 21:28）。
- 已完成 **28 轮**审查与修复；本地 `main` **领先远端 99 个提交**（未推送，用户未要求推送）。
- 持续目标 id：`goal-5a952666-dd8d-4931-af1b-2a1defa9d389`（当前 paused；新窗口先 `update_goal` action=`resume`，revision 以 `get_goal` 为准）。到 21:28 后收口并给出最终评价。

## 当前可验证状态

- 工作区**干净**，`main...origin/main [ahead 99]`。
- 最近一次验证（2026-12-30 19:32）：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` **全部通过**；`xcodebuild test` 实测 **117 项测试，0 失败**；此前 `xcodebuild clean build` 无源码警告。
- 模拟器：
  - iPhone 18 Pro / iOS 27.2：`725F4E92-009C-4BEA-B3B8-0A35F159FBAA`（已装最新构建，书架有样书；外观已恢复浅色；字号默认 1.0）。
  - iPad Pro 13-inch (M5) / iOS 27.2：`F2128D76-C0D7-4947-9514-A7ABE4FAE479`（已 Shutdown，可复用）。
- 模拟器数据已清理：上一轮为验证 TXT 中段恢复而手工写入的 `reading.progress.474C908F-…`（offset 8000）已删除。

## 28 轮完成的主要交付（按主题）

1. **朗读状态机与网络**：暂停/完成竞态、jump 偏移、打断恢复仅限打断导致、音频会话激活/释放、音色切换清预取、取消语义（URLError.cancelled）、inspectKey 15s 超时、禁用缓存 + Cache-Control: no-store、后台分段、加载中停止不写段 0 断点（`hasStartedPlayback`）、PDF 朗读退出停止并传 bookId、EPUB 手动翻页同步跳段（含回环保护）、预取修剪。测试：取消不重试、缓存头、超时、分段边界/emoji/CRLF 等。
2. **阅读体验**：PDF 手写保存防抖（0.6s）与按页回滚（`PDFMarkup`）、空笔迹删除同步关系数组、退出手写后单指滚动恢复、PDF 搜索列出每页全部匹配（上限 500、truncated 提示）、PDF 目录缩略图自适应/320×420、阅读失败页「重试」+「返回书架」、点按/翻页清除选择残留、递归隐藏内嵌滚动指示器。
3. **阅读位置记忆**：`ReadingProgress`（PDF 页码 / TXT UTF-16 偏移 / EPUB 进度），读取即写入去重缓存；PDF 首帧页码由保存位置初始化；EPUB 折叠视口也上报进度；PDFMarkup 防抖；EPUB/TXT 恢复。
4. **TXT**：GB18030 字节恰为合法 UTF-8 的误判修复；左右 22% 边缘点按翻页；**从记忆位置恢复后可向左翻回上一页**（`TextPage.previousStart`，含单测）。
5. **书架/导入/存储**：删除书籍文件失败登记待清理并在启动重试；删除时仅在保存成功后清朗读/阅读进度；文件名路径校验；Books 目录排除 iCloud 备份（每进程只写一次属性，含测试）；标题清洗空值兜底「未命名书籍」；书名清洗缓存；导入失败友好中文映射；单本干净导入改为底部短提示；移除成功短提示；手动排序上下移与 VoiceOver 动作；多本删除统一 alert；空书架引导文案；粘贴/拖拽不动。
6. **设置/隐私**：Keychain `WhenUnlockedThisDeviceOnly`；先验证后保存 Key；清除确认；Scoped/Classic 中文释义；恢复默认语音；语速语义描述（慢/正常/快）；API Key 无障碍标签；朗读失败且与 Key 相关时「前往设置」（AppRouter 切 Tab）；无 Key 时先提示前往设置而非先弹同意框。
7. **新功能**：EPUB 目录入口（`EPUBContents` + 锚点展开测试）、阅读字号调节 0.8–1.6（底栏左侧，避开朗读按钮；`-reader.fontScale 1.4` 实测）、笔记 Tab 列出有手写/收藏的书并定位到第一处笔记页、搜索书名建议、搜索中文空态。
8. **工程/无障碍**：SwiftData 版本化 Schema（`AIReaderSchemaV1` / `AIReaderMigrationPlan`，stages 为空，含旧式未版本化磁盘存储兼容测试）；`scripts/select_simulator.py` 接受 iOS 26+ 且显式 UDID 不过滤版本；深色模式走查通过；iPad 6 列网格与 PDF 走查通过；`ReaderToolStyle` 禁用态不透明度；书架单 VoiceOver 元素、动态字体缩放、选中态对比度、删除确认文案对齐行为。

## 关键文件位置

- 进度与日志：`docs/workflow/PROGRESS.md`、`docs/workflow/LOG.md`（追加式，含每轮改动与验证证据）、本文件。
- 规则：`AGENTS.md`（每次改动跑 `./scripts/verify.sh`，通过后按功能单独提交，并更新 PROGRESS/LOG；未获要求不推送）。
- 代码入口：`Sources/Services/Speech/SpeechReader.swift`、`Sources/Presentation/Reader/{ReaderView,TextPages,PDFPages,PDFMarkup,PDFSearch,PDFContents,EPUBPages,EPUBContents}.swift`、`Sources/Services/{ReadingProgress,BookStorage,BookImportCommitter,BookBatchImporter}.swift`、`Sources/Presentation/Tabs/{NotesTabView,SearchTabView,SettingsTabView,MainTabView,AppRouter}.swift`。

## 下一步（新窗口建议顺序）

1. **收尾验证**（约 15 分钟）：`git status -sb` → `./scripts/verify.sh` 确认 117 项通过；干净构建查警告。
2. **补完被中断的模拟器验证**（可选）：TXT 书 `long`（bookId `474C908F-3EF1-4B84-A53A-3D09B1E83C46`，模拟器容器内有 `.txt`）中段恢复后向左翻页——修复已有单测 `testPreviousStartBacksUpFromRestoredMiddlePosition`；如需手工验证，可在偏好写入 `reading.progress.<该 id>` = `{"offset":8000}` 后打开该书翻页，验证后删除该 key（注意只能移入废纸篓的规则适用于文件，不要用 `rm`）。
3. **到 21:28 收口**：整理最终评价（已修复、遗留、风险），把目标标记 complete（`get_goal` 取 id/revision 后 `update_goal action=complete`）。

## 已知遗留 / 风险（不属于当前代码缺陷的）

- 真机验收仍缺：PDF 占屏比例与长文档滚动、Apple Pencil 手势、真机 Fish Audio 播放/后台音频/锁屏/钥匙串持久化、旧数据迁移实机验证。
- iPhone 模拟器上扫描 PDF 第 1 页在 PDFView 中出现中央细竖线：iPad 模拟器、Quick Look、PDFKit 离线渲染均无此线；判断为 iPhone 模拟器 PDFView 渲染伪影，待真机确认。
- 尚未实现的产品能力：英文/本地化、独立笔记管理、标注导出、OCR、跨设备同步；PDF 大纲与搜索可复用同一文档、朗读 jump/打断的注入式单测。
- 依赖环境事实：Xcode 27.2、iOS 27.2 模拟器运行时、SwiftPM 缓存需可写；`./scripts/verify.sh` 默认用 `SIMULATOR_UDID` 环境变量或自动挑选 iOS 26+ iPhone 模拟器。

## 工作区注意事项（交接时发现）

- 交接时 `Sources/Presentation/Tabs/SettingsTabView.swift` 出现**未提交改动**（19:37 写入）：新增 `@FocusState isKeyFieldFocused`，在保存并测试、清除 Key 时收起键盘。非本会话所写，已原样保留、未提交。新窗口请先 `git diff` 确认来源，验证通过后自行决定是否提交。
