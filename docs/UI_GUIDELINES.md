# UI 指南

## 设计目标
简洁、安静、阅读内容优先。使用原生 iOS 导航与交互模式，保持各页面组件一致。

## Liquid Glass
- 以目标 iOS 版本的 Apple Human Interface Guidelines 和 SDK 文档为准。
- 优先用于导航栏、Tab Bar、工具栏、浮动播放控件等功能层。
- 阅读正文、长列表和主要内容区域使用稳定背景与足够对比度。
- 不要把每个卡片、按钮和列表行都变成玻璃。
- 不用自定义视觉效果模拟系统材质，除非系统 API 无法满足需求。

## 页面
1. 书架：最近阅读、全部书籍、导入、搜索、分类。
2. 阅读器：正文、目录、进度、书签、排版、句子播放。
3. 播放器：封面/书名、当前句子、进度、播放控制、双语开关、语速。
4. 人物：角色列表、音色试听、锁定状态、待审核对白。
5. 设置：TTS 模型、Mac 连接、双语、缓存、隐私。

## 组件规范
建立统一 tokens：Color、Typography、Spacing、CornerRadius、ControlSize、Material、Motion。
组件至少包含 Button、IconButton、ListRow、Slider、PlaybackControl、BookCover、EmptyState、ErrorState。

## 无障碍
支持 Dynamic Type、VoiceOver、Reduce Motion；不单靠颜色表达状态；浅色和深色模式均需检查。
