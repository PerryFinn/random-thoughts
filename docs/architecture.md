# 架构与性能

「随想」常驻菜单栏。新增功能时优先复用现有架构。先确定面板和设置窗口都关闭后仍需继续的工作，由主进程负责。仅供界面使用的资源随界面按需创建和释放。

## 常驻任务

主进程的 Store 管理共享状态，服务负责网络和系统操作。多个界面需要同一份数据时，复用已有的刷新任务、缓存和订阅。按功能的启用状态启停监控，避免每个界面各自轮询。

例如，已选设备需要持续监控。没有选择设备时，蓝牙扫描只在设备选择器打开期间运行。具体行为见[术语表](../GLOSSARY.md)。

## 菜单栏面板

复用同一个 AppKit 窗口 [`MenuBarWindow`](../random-thoughts/Support/MenuBarWindow.swift)。展开时创建 SwiftUI 内容，收起时释放视图并停止仅供面板使用的任务。

内容尺寸变化时，等当前布局结束后再调整窗口大小。调整前确认窗口仍可见、内容视图未被替换且尺寸确实有变化，避免重复布局。

## 设置窗口

新增设置项时，复用 [`SettingsProcessController`](../random-thoughts/App/SettingsProcessController.swift) 按需启动的 `--settings` 子进程。重复打开时激活现有窗口。

主进程负责保存配置、刷新数据和操作钥匙串。通过 [`SettingsChannel`](../random-thoughts/Support/SettingsChannel.swift) 向设置进程发送界面需要的状态快照。设置进程将用户操作作为请求发回主进程。关闭设置窗口后，子进程退出，主进程取消仅供设置使用的订阅。

## 列表和表格

按需创建和复用控件。辅助功能读取屏幕外的单元格时，只准备所需内容，避免为每次查询重建整行或把整张表常驻内存。可参考 [`ModelEffortTable.swift`](../random-thoughts/Views/ModelEffortTable.swift) 中的 `ScoreTable`。

优化后检查读屏、键盘操作、勾选状态和滚动位置。对比 CPU 和内存时，按[性能验证](testing.md#性能验证)记录结果。
