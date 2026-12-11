# 项目进度

## 当前状态
- 阶段：Phase 0 — 技术验证准备
- 产品决策：已确认
- 仓库：`main` 跟踪 `origin/main`；本地有 7 个待推送功能/评估检查点
- iOS App：原生书架搜索/最近阅读排序/书籍移除、三种格式阅读入口和书签、TXT 章节目录/常见中文编码/阅读设置、EPUB 阅读外观/书目信息/封面导入、TXT/PDF 系统逐句朗读及音频中断状态恢复已搭建；模拟器构建通过，2026-12-11 已由 Xcode 安装并启动于用户 iPhone 14 Pro
- Mac Server：未创建
- 模型：iOS 开源模型未评估；M1 Pro 已跑通 Qwen3-TTS 0.6B 8-bit 短句生成，尚未听评/稳定性评估

## 已确认产品决策
- EPUB / PDF / TXT。
- 双语默认关闭；开启后原文一句、译文一句交替。
- iPhone 本地 TTS 优先，Mac 提供可选高质量 TTS。
- 开源优先，稳定性与真实设备表现优先。
- iOS 26+ SwiftUI，遵循 Apple HIG / Liquid Glass。
- 目标设备：iPhone 14 Pro；MacBook Pro M1 Pro 16GB。

## 下一步
1. 用真实 EPUB/PDF/TXT 样本验证导入、封面、句子提取与进度恢复；目前 EPUB 阅读位置可恢复，EPUB 句子提取未接入。
2. 在真实 iPhone 上检查书架、导入 TXT/PDF，并验证 Apple 系统 TTS、暂停/继续和后台播放；测试 sherpa-onnx 候选模型的中英文音质与性能。
3. 对 M1 Pro Qwen3-TTS 生成样本做人耳听评，并测长文持续运行、内存/热量。
4. 记录数据后再冻结默认 TTS Provider。
5. 完成 Phase 0 验收后开始 Phase 1。

## 已完成的规格核查
- 2026-12-11：Readium Swift Toolkit 仓库/官方指南初步核查。稳定版 3.11.1、BSD-3-Clause、最低 iOS 15.0；存在出版物打开、内容提取/搜索与 Navigator API。集成和稳定句子定位仍未验证，详见 `docs/TECH_DECISIONS.md` ADR-005。
- 本机有 Xcode 27.2、Swift 6.4.2 与 XcodeGen 2.49.1。`./scripts/verify.sh` 已成功构建 iOS Simulator 目标；iOS 27.2 iPhone 18 Pro 模拟器已启动并显示书架空状态。
- 模拟器首屏已做视觉检查；Xcode 已成功运行到 iPhone 14 Pro，待用户截图反馈界面。文件选择及阅读进度恢复还未用真实样本验收。

## 阻塞与风险
- Readium 内容提取 API 在 3.11.1 文档中标注为实验性且实现不完整，句子映射必须谨慎验证。
- EPUB 内容提取 API 在 Swift 6 strict concurrency 下存在隔离边界错误；目前保留 EPUB 阅读和定位，未将其强行包装成生产文本解析器。
- 开源 TTS 模型尚未集成或在目标设备验证；当前 `AVSpeechSynthesizer` 仅是系统 fallback。锁屏/耳机控制尚未实现。
- Xcode 已报告在已连接的 iPhone 14 Pro 上完成运行，用户已打开 App；目前只确认安装/启动，尚无用户界面检查或朗读结果。音频中断恢复逻辑尚未实机触发验证。
- iPhone 本地中文开源 TTS 的音质/速度尚未验证。
- Mac Qwen3-TTS 0.6B 8-bit 在 M1 Pro 16GB 的短句生成已测，MLX 峰值 5.662 GiB；长文稳定性、热量和听感未验证。
- PDF 复杂版面和扫描件需要单独评估。
- 第三方模型与模型权重许可证需逐项确认。
