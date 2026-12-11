# 数据模型草案

以下为领域模型草案，具体字段和持久化方案需在实现前通过小型原型验证。

## 核心实体
- **Book**：id、标题、作者、语言、格式、源文件引用、封面引用、导入时间。
- **Chapter**：id、bookID、顺序、标题、源定位（EPUB CFI、PDF 页码/范围或 TXT 范围）。
- **Paragraph**：id、chapterID、顺序、原始文本、源定位。
- **Sentence**：id、paragraphID、顺序、原始文本、语言、切分版本、源定位。
- **Translation**：id、sentenceID、目标语言、译文、Provider/模型、状态、是否人工编辑。
- **Character**：id、bookID、规范名称、别名、描述、voiceProfileID、voiceLocked、置信度。
- **DialogueAssignment**：id、sentenceID、speakerCharacterID（允许为空）、情绪、置信度、来源、是否审核。
- **VoiceProfile**：id、providerID、voiceID、名称、语言、描述、参数、试听音频引用。
- **AudioAsset**：id、sentenceID、文本哈希、模型/版本、声音、语言、参数、格式、文件引用、时长。
- **ReadingProgress**：bookID、chapterID、sourceLocator、sentenceID、更新时间。
- **ProcessingTask**：id、bookID/chapterID、任务类型、状态、进度、重试次数、错误信息。

## 关键约束
- 原文不可被翻译或清洗结果覆盖。
- 每个句子有稳定 ID；重新切句时需有迁移/映射策略。
- 人物声音锁定优先于自动分配。
- 人工修改必须可追踪。
- 音频是可再生成的缓存，不是唯一内容来源。
- 大型文件存文件系统，数据库只存引用和元数据。
