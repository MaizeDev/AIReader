# AIReader

AIReader 当前功能：

- 书架：读取设备本地书籍列表，添加 EPUB、PDF、TXT 文件并显示封面、标题和作者。支持网格/列表切换、排序、多选、拖拽排序和确认移除单本或批量书籍。
- 阅读：EPUB、TXT 采用横向翻页；PDF 以页面宽度连续纵向滚动，显示悬浮工具栏和页码，可浏览页面缩略图及内置章节目录、搜索 PDF 文字层、收藏页面，并用 PencilKit 系统笔盒手写标注。EPUB 阅读器内提供内置目录；重新打开一本书时回到上次阅读位置（PDF 页码 / TXT 偏移 / EPUB 全书进度）。TXT 可点左右边缘翻页；阅读器底栏可调节字号。
- 朗读：EPUB/TXT 可整本朗读、PDF 可朗读当前页，接入 Fish Audio TTS，支持分段续播、断点恢复、语速与语音 ID 设置。确认后返回书架或切换标签仍会继续朗读；仅打开另一本书不会切换朗读内容。换书或换 PDF 页朗读需重新确认。
- 迷你播放器：阅读页及底部标签栏可查看朗读状态、取消等待、暂停、继续或快进 30 秒。超过当前段时只跳到下一段开头，最后一段则结束。失败后点重试，重新确认发送范围后按断点续读。
- 展开播放器：点迷你条封面或标题，查看章节或页码，按当前音频时间拖动、快退 15 秒（最多到段首）或快进 30 秒。可切换上/下一段、拖动全书或本页分段滑块，或点段号直接输入目标；未生成的段可能需要等待，不估算全书时长。可调语速、查看音色、设置 5–60 分钟后暂停、停止或重新确认从头重读。收起不会停止，暂停时跳段不会自动播放。
- 笔记：列出有 PDF 手写或收藏页的书籍与页数摘要，可直接进入阅读；独立笔记功能待后续设计。
- 设置：配置 Fish Audio API Key（钥匙串）、语速与语音 ID；保存前先测试连接。
- 搜索：搜索书架中的书名和作者，可点击结果直接进入阅读；PDF 阅读器内另有文档文字搜索。

PDF 页面收藏和手写笔迹保存在 AIReader 的本机书籍数据中。笔迹通过 PencilKit 绘制并按页保存，不会写回或修改原始 PDF，也不会直接创建 Apple「备忘录」中的笔记。PDF 搜索依赖文件已有的可选文字层，扫描图片页无法通过该搜索检索。章节列表依赖 PDF 内置目录。

## 开发

工程由 `project.yml` 通过 XcodeGen 生成，当前要求 iOS 26.1+、Swift 6、Xcode 27.2，以 Readium 3.11.1 作为唯一外部 Package 依赖：

```sh
xcodegen generate
./scripts/verify.sh
```

`./scripts/verify.sh` 会复用现有兼容模拟器（可用 `SIMULATOR_UDID` 指定）构建并运行单元测试。向模拟器批量导入本地样书可使用 `scripts/import_simulator_books.sh`（默认读取 `/Users/Shared/books`，支持 `AI_READER_BOOKS_DIR` 与 `SIMULATOR_UDID`）。

本机调试可在**不共享**的 Xcode Scheme 的 Run → Arguments → Environment Variables 中设置 `AIREADER_FISH_API_KEY`。只在 Debug 启动且钥匙串明确缺项时使用，不自动保存；从桌面直接启动需先在设置中「保存并测试」。清除成功后本次安装不再回填。Scheme 会在 Mac 上明文存放该值，请勿共享、提交或让 Test / Profile 继承。Release 不读取这个变量。

书籍和封面默认保存在设备本地的 Application Support/Books 目录，该目录已标记不参与 iCloud 备份。

## 开发文档

- [开发规则](AGENTS.md)：开工顺序、交付与实现约束。
- [当前产品范围与文档索引](docs/README.md)：范围边界与文档维护约定。
- [当前进度](docs/workflow/PROGRESS.md)：已实现状态、验证结果与待验收项。
- [工作日志](docs/workflow/LOG.md)：按日期记录的改动与验证证据。
