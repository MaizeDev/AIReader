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
