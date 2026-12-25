# AIReader

AIReader 当前功能：

- 书架：读取设备本地书籍列表，添加 EPUB、PDF、TXT 文件并显示封面、标题和作者。长按可选择或确认移除单本书。
- 阅读：EPUB、TXT 采用横向翻页。PDF 以页面宽度连续纵向滚动，显示悬浮工具栏和页码，可浏览页面缩略图及内置章节目录、搜索 PDF 文字层、收藏页面，并用 PencilKit 系统笔盒手写标注。
- 笔记：保留底部导航入口。PDF 手写笔迹可按页查看，独立笔记功能待后续设计。
- 设置：保留底部导航入口，功能待后续单独设计。
- 搜索：搜索书架中的书名和作者，只展示结果，不进入正文。PDF 阅读器内另有文档文字搜索。

PDF 页面收藏和手写笔迹保存在 AIReader 的本机书籍数据中。笔迹通过 PencilKit 绘制并按页保存，不会写回或修改原始 PDF，也不会直接创建 Apple「备忘录」中的笔记。PDF 搜索依赖文件已有的可选文字层，扫描图片页无法通过该搜索检索。章节列表依赖 PDF 内置目录。

## 开发

工程由 `project.yml` 通过 XcodeGen 生成：

```sh
xcodegen generate
./scripts/verify.sh
```

书籍和封面默认保存在设备本地的 Application Support/Books 目录。
