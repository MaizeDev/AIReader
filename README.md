# AIReader

个人使用的原生 iPhone 智能阅读与有声书项目。iPhone 负责阅读、离线播放和基础 TTS；Mac 可选提供高质量 TTS、翻译和小说人物分析服务。

**当前状态：Phase 0 技术验证。原生 iOS 工程骨架与本地书架导入入口已开始搭建；文本解析、阅读、播放及实机体验仍待实现和验证。**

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

工程目前处于技术验证期。当前可导入 EPUB、PDF、TXT 文件并将源文件保存在本机；完整解析、阅读器、朗读及真实设备体验仍在开发中。

第一项工程任务是技术验证，不是直接生成完整 App。必须在真实 iPhone 14 Pro 和 MacBook Pro M1 Pro 16GB 上测试候选模型，再冻结技术选型。
