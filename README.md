# AIReader

个人使用的 iPhone 阅读器。可导入 EPUB、PDF、TXT，在本机阅读、保存进度并用 Apple 系统语音逐句朗读。Mac AI 服务、双语翻译和人物配音仍在规划中。

## 继续开发

先读 [项目规则](AGENTS.md)，再从 [当前进度](docs/workflow/PROGRESS.md) 进入 [开发队列与验收条件](docs/ROADMAP.md)。[工作日志](docs/workflow/LOG.md) 按时间记录改动和验证证据。

| 想了解什么 | 查阅 |
| --- | --- |
| 用户需求、默认行为与范围 | [产品要求](docs/PRODUCT.md) |
| 代码入口、数据存储、技术决策、Mac 接口草案 | [系统架构](docs/ARCHITECTURE.md) |
| 组件、排版与实机检查 | [UI 指南](docs/UI_GUIDELINES.md) |
| 模型选择与 M1 Pro 实验 | [TTS 评估](docs/TTS_EVALUATION.md) |

## 构建与测试

在 macOS 上准备 Xcode（工程配置为 27.2）、XcodeGen、Python 3 和可用的 iPhone 模拟器。首次解析 Swift Package 依赖需要网络或本地缓存。在仓库根目录执行

```sh
./scripts/verify.sh
```

[验证脚本](scripts/verify.sh) 会按 [project.yml](project.yml) 生成工程、构建通用模拟器目标，再运行单元测试。只需打开工程时可执行 `xcodegen generate`，再打开 `AIReader.xcodeproj`。生成前后检查 `git status -sb`，避免把意外生成的差异带入提交。

应用最低部署版本为 iOS 26.1。[模拟器选择脚本](scripts/select_simulator.py) 目前只接受 iOS 27+ 的 iPhone，也可用 `SIMULATOR_UDID` 指定符合条件的设备。低版本兼容性、听感和后台行为需要另测。
