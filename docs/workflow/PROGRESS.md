# 项目进度

## 当前状态
- 阶段：Phase 0 — 技术验证准备
- 产品决策：已确认
- 仓库：`main` 跟踪 `origin/main`；本地有待推送检查点
- iOS App：原生书架搜索/最近阅读排序/书籍移除、三种格式阅读入口和书签、TXT 章节目录/常见中文编码/阅读设置、EPUB 阅读外观/书目信息/封面导入、TXT/PDF 系统逐句朗读、音频中断恢复及锁屏媒体控制已搭建；SwiftData 书签容器遗漏已修复，阅读进度改为节流保存；模拟器构建通过，修复版已在 2026-12-11 重新启动于用户 iPhone 14 Pro，等待用户复测 PDF/TTS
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
2. 用户复测修复版上的 PDF 首次/再次打开及 Apple 系统 TTS 连续朗读；随后检查暂停/继续和后台播放；测试 sherpa-onnx 候选模型的中英文音质与性能。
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
- 开源 TTS 模型尚未集成或在目标设备验证；当前 `AVSpeechSynthesizer` 仅是系统 fallback。锁屏/耳机命令已接入，但没有单独实机验证。
- 用户报告导入第二本 PDF 后 App 闪退，首次打开内容空白；再次打开后可显示，但原生 TTS 播放数秒又闪退。采集到的两份 iPhone 崩溃报告均为 SwiftData/CoreData 查询在 `NSSQLGenerator` 中触发 `SIGABRT`；数据库完整性检查通过，存有两本书和一条进度。代码检查发现 `BookReaderView` 查询 `ReadingBookmark`，但应用 ModelContainer 未注册该模型。已注册模型，并将朗读进度写入合并为每 4 秒至多一次，仍需用户用原有书籍复测，不能据此宣称崩溃已彻底解决。
- 修复版已由 Xcode 重启到已连接的 iPhone 14 Pro；设备进程可见。当前没有实时 iPhone 镜像可供检查，需用户复测并提供结果/新崩溃报告。
- iPhone 本地中文开源 TTS 的音质/速度尚未验证。
- Mac Qwen3-TTS 0.6B 8-bit 在 M1 Pro 16GB 的短句生成已测，MLX 峰值 5.662 GiB；长文稳定性、热量和听感未验证。
- PDF 复杂版面和扫描件需要单独评估。
- 第三方模型与模型权重许可证需逐项确认。
