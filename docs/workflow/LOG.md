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
