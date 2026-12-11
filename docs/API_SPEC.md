# Mac AI Server API 草案

API 仅在 Phase 4 实施。路径和字段是初步约定，需在真实数据流明确后冻结。

## 基础
- `GET /api/v1/health`
- `GET /api/v1/capabilities`

## 书籍与任务
- `POST /api/v1/books`：按需上传待分析内容；默认不上传整本书。
- `POST /api/v1/books/{book_id}/chapters/{chapter_id}/translate`
- `POST /api/v1/books/{book_id}/chapters/{chapter_id}/analyze-characters`
- `GET /api/v1/tasks/{task_id}`
- `POST /api/v1/tasks/{task_id}/cancel`

## 人物
- `GET /api/v1/books/{book_id}/characters`
- `PATCH /api/v1/characters/{character_id}`

## TTS
- `POST /api/v1/tts/jobs`
- `GET /api/v1/audio/{audio_id}`
- `GET /api/v1/voices`

## 任务响应
任务响应包含 task_id、status（queued/running/succeeded/failed/cancelled）、progress、created_at、updated_at 和失败时的 error。

## 安全
- 所有非健康检查端点都需认证。
- 请求体大小、并发和超时受限。
- 禁止客户端传入任意文件系统路径。
- 使用短期音频下载 URL 或认证下载端点。
- 不记录完整书籍文本、翻译全文或音频数据到普通日志。
- API 版本化，避免破坏旧客户端。
