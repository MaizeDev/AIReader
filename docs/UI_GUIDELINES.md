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

建立统一 tokens：Color、Typography、Spacing、CornerRadius、ControlSize、Material、Motion。 组件至少包含 Button、IconButton、ListRow、Slider、PlaybackControl、BookCover、EmptyState、ErrorState。

## 无障碍

支持 Dynamic Type、VoiceOver、Reduce Motion；不单靠颜色表达状态；浅色和深色模式均需检查。

------

## 补充规则（2026-12-11 审查后新增）

以下规则是对上文的具体化，所有 UI 改动必须遵守。若与 Apple 当前 SDK 文档冲突，以 SDK 文档为准，并在 `docs/DECISION_LOG.md` 记录。

### A. 先核对 SDK，再写代码

- 目标 SDK 为 Xcode 当前版本（iOS 26+，含 iOS 27）。使用任何 Liquid Glass API 前，必须在 Xcode 文档中核对其签名和可用版本，不得凭记忆写。
- 已知 iOS 26 起可用的接口：`glassEffect(_:in:)`、`GlassEffectContainer`、`buttonStyle(.glass)`、`buttonStyle(.glassProminent)`、`ToolbarSpacer`、`scrollEdgeEffectStyle`、`backgroundExtensionEffect`、`tabBarMinimizeBehavior`。iOS 27 新增或变更的接口须另行核对，未核对的不得写进文档当作事实。
- 构建验证只能证明能编译，不能证明视觉合规；视觉合规必须在 iPhone 14 Pro 实机上检查。

### B. 哪里用玻璃，哪里不用

- 用：导航栏、工具栏按钮、Tab Bar、悬浮播放控件、浮动操作按钮、弹出菜单。
- 不用：阅读正文、书架卡片、封面、列表行、设置分组、目录和书签列表内容。
- 禁止用 `.regularMaterial` / `.ultraThinMaterial` 等旧材质充当玻璃。需要玻璃效果时一律用系统 `glassEffect`。
- 玻璃上不再叠玻璃；多个相邻玻璃控件必须放进同一个 `GlassEffectContainer`。
- 一屏内玻璃元素保持少量，主要内容必须保持实色背景和足够对比度。

### C. 播放控件

- 播放条是悬浮的玻璃胶囊：四周留出安全区和边距，不得贴满屏幕宽度和底边，不得铺成整块矩形。
- 默认收起为一行（播放/暂停、上一句、下一句、当前倍速）；速度滑块等次要控件点开后再展开。
- 主按钮（播放/暂停）用 `.glassProminent`，次要按钮用 `.glass`；不得手绘圆形底色。
- 播放条必须跟随阅读主题与系统外观，不得固定浅灰色。
- 播放条出现时，正文必须通过 safe area 或 inset 留出等高的底部空间，最后一行不得被遮挡。
- 速度用倍速显示（如 1.0x），滑块两端都要有图标（慢/快）。

### D. 工具栏与导航

- 使用系统 `NavigationStack` 和 `toolbar`，不自绘导航栏。
- 功能不同的按钮必须用不同图标，并用 `ToolbarSpacer` 或分组拆成独立玻璃按钮。
  - 添加书签：`bookmark`，已添加后用 `bookmark.fill`。
  - 书签列表：使用有区别的图标（如 `list.bullet` 或 `bookmark.circle`），不得与添加按钮同形。
- 阅读页工具栏不超过 3 个常驻图标，其余收进菜单。
- 阅读页顶部和底部使用 `scrollEdgeEffectStyle`，让内容滚到玻璃控件下方时平滑过渡；正文不得被导航栏和播放条留出大片无意义空白。

### E. 颜色、字体、间距 tokens（必须建立并使用）

- 在 `Sources/Presentation/DesignSystem/` 下分文件建立：`Palette.swift`、`Spacing.swift`、`Typography.swift`、`Radius.swift`。每个文件保持小而单一。
- 源码中禁止新增 `Color(red:green:blue:)` 硬编码，现有硬编码须逐步迁移到 tokens。
- 强调色统一用 `.tint` 和一个主色 token，不逐控件手写。
- 阅读底色（纸白、暖黄、夜间）只作用于正文区域，不得影响导航和控件。
- 字体使用系统动态字体样式；正文字号由阅读设置控制，其余文字不得写死字号。

### F. 书架与封面

- 有封面图时，卡片只显示封面和右下角小格式角标，不叠加标题和渐变（标题显示在卡片下方，只出现一次）。
- 没有封面图时才使用占位封面，并在占位封面上显示标题；PDF 优先渲染第一页作为封面。
- 网格使用统一的左右边距、固定封面宽高比和统一卡片宽度，不得出现卡片贴边或宽度不一致。
- 书名清理：显示时去掉末尾括号内的丛书名；作者显示第一作者，过长时截断为单行。原始元数据保持不变，只在展示层处理。
- 已有阅读进度的书，详情页主按钮显示“继续阅读”及位置（如“第 X 页”），否则显示“开始阅读”。

### G. 阅读页

- EPUB 与 PDF 页面顶部紧贴导航栏，不得留出大片灰色或空白区域；PDF 页面左右保留适度边距。
- PDF 朗读时翻页跟随当前句，并高亮当前句（若 PDFKit 无法精确高亮，至少跟随页码并在界面说明）。
- 正文设置（字号、行距、底色）使用同一套菜单，EPUB、TXT 保持一致。

### H. 验收清单（每次 UI 改动后逐项检查，不得假装已检查）

1. 浅色、深色、暖黄、夜间四种外观下，播放条、工具栏和正文对比度正常。
2. 最大和最小动态字体下无截断重叠。
3. 开启“减少动态效果”和“降低透明度”后界面仍可用。
4. VoiceOver 能读出所有图标按钮的名称和状态。
5. iPhone 14 Pro 实机上无大片空白、无控件遮挡正文最后一行。
6. 源码中没有新增的 `Color(red:` 和 `Material` 用法（可用 `grep` 检查）。
