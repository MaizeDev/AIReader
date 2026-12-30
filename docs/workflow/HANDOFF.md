# AIReader 交接状态

> 供新会话 / 断线重连后直接继续，无需回看长对话。最近更新：2026-12-30 07:52 CST。

## 当前状态

- 目标：累计 24 小时深度打磨（2026-12-29 21:28 起至 2026-12-30 21:28 止）。当前约 12.6 小时，已完成 22 轮审查与修复。
- 最近一次验证：`SIMULATOR_UDID=725F4E92-009C-4BEA-B3B8-0A35F159FBAA ./scripts/verify.sh` 通过，**116 项测试，0 失败**；`xcodebuild clean build` 无源码警告。
- 工作区干净；本地 `main` 领先远端约 48 个提交（未推送，用户未要求推送）。
- 模拟器 iPhone 18 Pro / iOS 27.2（725F4E92-009C-4BEA-B3B8-0A35F159FBAA）已安装最新构建，书架已有样书（债务危机/咸的玩笑/系统论 PDF 等）。
- 持续目标 id：goal-5a952666-dd8d-4931-af1b-2a1defa9d389（每次新会话需 update_goal resume 才能自动续跑）。

## 已完成的主要改动（按功能）

- 朗读状态机：暂停/完成竞态、jump 偏移与状态、打断恢复仅限打断导致、音频会话激活/释放、音色切换清理预取、取消语义、inspectKey 超时、cache-control no-store、后台分段。
- 阅读：PDF 手写保存防抖与回滚、空笔迹清理、滚动手势恢复、EPUB 目录入口、阅读位置记忆（ReadingProgress：PDF 页码/TXT 偏移/EPUB 进度）、TXT 左右边缘点按翻页、EPUB 朗读中手动翻页同步跳转、减少动态效果。
- 导入/存储：删除文件失败登记待清理、启动清理、删除书籍清进度（保存成功后）、Books 目录排除 iCloud 备份、TXT GB18030 误判修复、书名空值兜底、死代码移除、导入失败友好映射、书名清洗缓存。
- 设置/隐私：Keychain 仅本机可访问、先验证后保存 Key、清除确认、Scoped/Classic 中文释义、恢复默认语音按钮、语速语义描述。
- 无障碍：书架单元素、动态字体缩放、选中态对比度、PDF 搜索行与目录分段标签、搜索中文空态。
- 工程：SwiftData 版本化 Schema 与迁移计划（stages 为空）。
- 第十八~十九轮：笔记 Tab 列出有手写/收藏的书籍；加载中停止朗读不写入段 0 断点（hasStartedPlayback）；ReadingProgress 读取同步去重缓存。
- 第二十轮：深色模式走查（书架/EPUB/设置正常）；字号倍率 1.4 实测生效并重新分页；模拟器已恢复浅色与默认字号。
- 第二十一轮：iPad Pro 13-inch (M5) 走查——书架 6 列网格、PDF 铺满宽度与工具栏正常；同一 PDF 在 iPad 无 iPhone 模拟器上的中央竖线，确认属 iPhone 模拟器渲染伪影；iPad 模拟器已关闭。
- 第十四~十六轮：产品范围文档同步、PDF 搜索列出每页全部匹配（上限 500）、阅读器字号调节（0.8–1.6）、封面下采样到 600px、EPUB 锚点比较去弃用警告、字号按钮移到左侧。
- 第十七轮：新视角深挖审查（14 条报告逐条核实，均为误报或设计取舍），无代码改动；`scripts/select_simulator.py` 改为接受 iOS 26+ 且显式指定 UDID 不过滤版本。

## 验证与提交规范

- 每次改动后跑 `./scripts/verify.sh`，通过后按功能单独提交，并更新 `docs/workflow/PROGRESS.md`、`docs/workflow/LOG.md`。
- 每个新会话开始：先读 `docs/workflow/PROGRESS.md`、`LOG.md` 末尾、`git status -sb`、`git log --oneline -5`。

## 下一步候选（未做 / 待验证）

- PDF 渲染：模拟器上某 PDF 页在点按/滚动后页面中央出现细竖线（Quick Look 渲染无此线，疑为 PDFKit 内部残留），已尝试清除选择与隐藏滚动指示器，待真机确认。
- 真机验收：朗读播放、后台音频、锁屏计时器、Kiosk 手势、SwiftData 旧数据迁移。
- 可选优化：PDF 搜索分批展示结果、PDF 大纲与搜索复用文档、本地化（英文界面）、独立笔记管理、标注导出、OCR。
- 测试覆盖可继续补：PDF 搜索、朗读 jump/打断的注入测试。
