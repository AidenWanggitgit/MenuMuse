# 应用源码

MenuMuse 使用 SwiftUI 和 AppKit。请在仓库根目录运行 `bash build.sh`，所有 Swift 文件会一起编译。

| 要查看的功能 | 入口 |
| --- | --- |
| 菜单栏与编辑窗口 | [MenuMuse.swift](MenuMuse.swift)、[Editor.swift](Editor.swift) |
| 表盘、读数和专注钟 | [Model.swift](Model.swift)、[Face.swift](Face.swift)、[Gauges.swift](Gauges.swift)、[SystemMetrics.swift](SystemMetrics.swift) |
| 心情图案 | [Moods.swift](Moods.swift) |
| 工具夹和弹出面板 | [Panel.swift](Panel.swift)、[ToolTray.swift](ToolTray.swift)、[TrayCatalog.swift](TrayCatalog.swift) |
| 可选的菜单栏开关管理 | [IconManagerView.swift](IconManagerView.swift)、[IconManager.swift](IconManager.swift)、[MenuIconAccess.swift](MenuIconAccess.swift) |
| 内置自测 | [Checks.swift](Checks.swift)、[MenuIconTests.swift](MenuIconTests.swift) |
