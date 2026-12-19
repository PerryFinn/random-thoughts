# 开发指南

用 Xcode 打开 `random-thoughts.xcodeproj` 进行开发、预览和交互式调试。应用、单元测试、UI 测试和隔离测试包的最低系统版本均为 macOS 27.0。

菜单栏面板通过 `NSStatusItemExpandedInterfaceDelegate` 跟随系统选中状态。用户点击其他应用时，系统可能仍保持选中。面板展开期间保留外部点击监听，收起时移除监听并结束菜单栏会话。

## 项目结构

`random-thoughts/` 包含 SwiftUI 菜单栏应用。新增功能时，按[架构与性能](architecture.md)确定进程分工和资源生命周期。

| 目录 | 职责 |
| --- | --- |
| `App/` | 应用入口和进程管理 |
| `Models/` | 数据模型与解码 |
| `Services/` | 网络访问与系统服务 |
| `Stores/` | 可观察状态与状态转换 |
| `Views/` | 界面组件 |
| `Support/` | AppKit 桥接和遥测支持 |
| `Assets.xcassets/` | 图片与颜色 |

应用元数据位于仓库根目录下的 `Config/Info.plist`。提交时排除生成目录 `.build/` 和 `DerivedData/`。

## Swift 与 SwiftUI

- 遵循标准 Swift 和 SwiftUI 规范，使用四空格缩进。类型和文件名用 `UpperCamelCase`，属性和函数用 `lowerCamelCase`。名称应清楚表达行为，例如 `fetch()` 和 `comparisonWithNextLowerEffort`。
- 保持视图职责单一。将网络请求放入服务，将状态转换放入 Store。
- 涉及 UI 的测试与 API 使用 `@MainActor`。并发代码保留明确的 `Sendable` 边界。
- 项目未配置格式化器或 Linter。使用 Xcode 格式化并保持编译无警告。

## 鼠标反馈

启用的 `Button`、`Toggle` 等可点击控件使用 `.pointerStyle(.link)`，悬停时显示小手。禁用时使用 `.pointerStyle(.default)`。将指针样式加到具体控件上，确保普通文本和容器空白区域仍显示默认指针。

## 提交与拉取请求

提交信息遵循 Conventional Commits。使用标准英文类型，后接简短的简体中文描述。描述以动词开头，聚焦本次改动，例如 `fix: 修复模型选择上限` 或 `test: 补充过期缓存解码测试`。

提交评审前至少运行相关的[隔离测试](testing.md)。拉取请求应说明用户可见的变化、列出测试结果、关联相关 Issue。菜单栏面板或设置窗口有变化时提供截图。远程数据协议、`Info.plist` 或最低系统版本的改动必须明确标注。
