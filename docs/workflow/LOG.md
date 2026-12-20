# 工作日志

## 2026-12-20 · 收敛到基础框架

- 移除正文阅读、听书、TTS、播放、进度、书签、标注、解析缓存、书架分组和对应旧阶段测试。
- 保留书架、笔记、设置、搜索入口；书架保留本地书籍列表、EPUB/PDF/TXT 导入、封面、去重和导入结果。
- 精简 App 根入口、书籍模型和 Readium 集成；移除后台音频声明和未使用的 ReadiumNavigator 产品。
- 旧阶段产品、架构、路线图、UI 与 TTS 文档移除，当前范围记录见 [产品范围](../README.md)。
- 仓库中没有 Widget、Share Extension 或其他独立 App Extension target。
- 验证：`xcodegen generate` 通过；`./scripts/verify.sh` 在 iPhone Air / iOS 27.2 模拟器构建并运行当前单元测试，通过。
- 遗留：等待 iPhone 14 Pro 实机验收书架视觉与导入交互。
