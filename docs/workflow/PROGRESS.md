# 项目进度

## 当前状态
- 阶段：Phase 0 — 技术验证准备
- 产品决策：已确认
- 仓库：文档初始化（首次技术核查进行中）
- iOS App：未创建
- Mac Server：未创建
- 模型：未冻结、未部署

## 已确认产品决策
- EPUB / PDF / TXT。
- 双语默认关闭；开启后原文一句、译文一句交替。
- iPhone 本地 TTS 优先，Mac 提供可选高质量 TTS。
- 开源优先，稳定性与真实设备表现优先。
- iOS 26+ SwiftUI，遵循 Apple HIG / Liquid Glass。
- 目标设备：iPhone 14 Pro；MacBook Pro M1 Pro 16GB。

## 下一步
1. 建立最小 XcodeGen iOS 工程，固定 Readium 3.11.1，验证 EPUB/PDF/TXT 文本提取与位置映射。
2. 在真实 iPhone 上测试 sherpa-onnx 候选模型的中英文音质与性能。
3. 在 M1 Pro 16GB 上测试 Qwen3-TTS 可用运行路径。
4. 记录数据后再冻结默认 TTS Provider。
5. 完成 Phase 0 验收后开始 Phase 1。

## 已完成的规格核查
- 2026-12-11：Readium Swift Toolkit 仓库/官方指南初步核查。稳定版 3.11.1、BSD-3-Clause、最低 iOS 15.0；存在出版物打开、内容提取/搜索与 Navigator API。集成和稳定句子定位仍未验证，详见 `docs/TECH_DECISIONS.md` ADR-005。
- 本机有 Xcode 27.2 与 Swift 6.4.2；尚未安装 XcodeGen，尚无 Xcode 工程、源码或测试。

## 阻塞与风险
- `origin` 未公布任何 `main` 分支；当前本地 `main` 也没有提交历史，暂时不能安全推送。需要先恢复/核实远端分支后再按项目规则推送。
- XcodeGen 当前未安装，创建 XcodeGen 工程前需补齐本机工具链。
- iPhone 本地中文开源 TTS 的音质/速度尚未验证。
- Mac Qwen3-TTS 的 M1 Pro 16GB 内存占用尚未验证。
- PDF 复杂版面和扫描件需要单独评估。
- 第三方模型与模型权重许可证需逐项确认。
