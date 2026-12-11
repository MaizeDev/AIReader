# 工作日志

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
