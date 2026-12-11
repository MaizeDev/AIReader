# AIReader

个人使用的原生 iPhone 智能阅读与有声书项目。iPhone 负责阅读、离线播放和基础 TTS；Mac 可选提供高质量 TTS、翻译和小说人物分析服务。

**当前状态：Phase 0 技术验证与原生阅读 MVP 开发中。基础书架和三种格式阅读路径已可构建；真实文件、朗读质量与实机体验仍待验证。**

## 开始阅读
1. `AGENTS.md`：所有 AI 开发者必须遵守。
2. `docs/PRODUCT.md`：产品需求与范围。
3. `docs/ARCHITECTURE.md`：系统架构。
4. `docs/ROADMAP.md`：分阶段开发计划。
5. `docs/workflow/PROGRESS.md`：当前进度与下一步。
6. `docs/TTS_EVALUATION.md`：TTS 模型验证计划。

## 本地构建
需要 Xcode 27+、iOS 26 SDK 和 XcodeGen：

```sh
xcodegen generate
./scripts/verify.sh
```

工程目前处于技术验证期。已接入 EPUB/PDF/TXT 导入、书架搜索和最近阅读排序、封面/书目信息、TXT/PDF 阅读、EPUB Readium 导航、跨格式进度与书签、书架移除、TXT 章节目录与常见中文编码、TXT/EPUB 阅读外观设置，以及 TXT/PDF 的 Apple 系统逐句朗读。

仍待实现或验收：EPUB 句子提取与逐句朗读、开源本地 TTS 模型、后台/锁屏/耳机控制、真实书籍样本验证、iPhone 14 Pro 实机测试和 MacBook Pro M1 Pro 16GB 模型评估。模拟器构建通过不代表上述设备和内容验证已通过。

第一项工程任务是技术验证，不是直接生成完整 App。必须在真实 iPhone 14 Pro 和 MacBook Pro M1 Pro 16GB 上测试候选模型，再冻结技术选型。
