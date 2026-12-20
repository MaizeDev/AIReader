# AIReader

AIReader 当前只保留基础框架：

- 书架：读取本地书籍列表，添加 EPUB、PDF、TXT 文件并显示封面、标题和作者。
- 笔记：保留底部导航入口，功能待后续单独设计。
- 设置：保留底部导航入口，功能待后续单独设计。
- 搜索：搜索书架中的书名和作者，只展示结果，不进入正文。

当前阶段不包含正文阅读、听书、朗读、播放、阅读进度、书签、标注或相关缓存。

## 开发

工程由 `project.yml` 通过 XcodeGen 生成：

```sh
xcodegen generate
./scripts/verify.sh
```

书籍和封面默认保存在设备本地的 Application Support/Books 目录。
