# 构建与隔离测试

## 命令

在仓库根目录运行以下命令。

```bash
./script/build.sh --configuration Debug
./script/build.sh --configuration Release
./script/test-isolated.sh --configuration Debug
./script/test-isolated.sh --configuration Release
./script/test-isolated.sh --filter IntelligenceIsolationTests
```

`build.sh` 调用 Xcode 纯构建，产物位于 `.build/DerivedData`。`test-isolated.sh` 使用 SwiftPM 的 `swiftbuild` 构建系统编译测试，再通过 `swiftpm-testing-helper` 在 macOS 沙盒内加载 `IsolatedTests.xctest`。隔离测试默认使用 Debug，接受 Swift Testing 的 `--filter` 参数。隔离构建使用 `-enable-testing` 支持 `@testable`，Release 保持优化。

如需检查旧宿主和 UI 测试能否编译，使用以下命令。

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project random-thoughts.xcodeproj -scheme random-thoughts \
  -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
```

执行旧宿主或 UI 测试会启动应用，需要单独授权。实际窗口聚焦、Dock 切换、快捷键和蓝牙交互在启动应用后验收。从菜单栏面板点击「设置」或「打开设置」时，确认面板关闭并显示设置窗口。再次点击菜单栏图标，应能立即打开面板。

验收菜单栏入口时，用 Xcode 调试启动，确认图标出现，点击能打开和关闭面板。反复进入模型详情再返回，确认控制台没有 `layoutSubtreeIfNeeded` 或 `NSHostingView is being laid out reentrantly` 布局重入警告。

面板复用一个 AppKit 窗口，收起时移除内容视图。展开面板、进入详情再返回时，检查顶边保持在图标下方。缩小屏幕可用高度后，确认模型卡片可以滚动，底部操作保持可见。

在其他应用位于前台时打开「随想」面板。分别点击桌面和该应用的窗口，确认第一次点击就能收起面板，再次点击菜单栏图标可以重新打开。点击面板内的模型卡片，确认面板保持打开并进入详情。

在 macOS 27 及以上版本，另行测试切换到其他菜单栏项目、按 ⌘Tab 切换应用和按 Esc。确认系统取消选中「随想」图标时面板随即收起。

首次获取模型数据失败且没有缓存时，在菜单栏面板点击「重试」。确认面板保持打开，未打开设置窗口。加载期间「重试」和失败提示消失，底栏显示「正在更新…」。再次失败后可以继续重试，悬停在错误提示上可查看详情。恢复连接后重试，确认面板展示已选模型。

在设置窗口中，依次切换「模型监控」「Codex Reset 提醒」「蓝牙解锁」，再切回来，确认标题始终与侧边栏选中的页面一致。确认侧边栏按钮位于侧边栏右上角。收起再展开侧边栏，确认模型对照表左边缘随侧边栏平滑移动，右边距保持稳定。

「Codex Reset 提醒」默认每 15 分钟检查一次公开重置公告，也可选择 30 分钟或 1 小时。旧版的 1 分钟和 5 分钟会自动改为 15 分钟，其他设置保持不变。

在菜单栏面板的「随想」标题行右侧，优先显示重置预告，预告到点后等待网站确认。没有预告时，显示保留期内的最近一次常规重置或备用额度发放，默认保留 24 小时。仅在两者都没有显示且已开启 AI 预测时，才显示未过期的预测。

将指针移到重置提示上，确认指针保持箭头，点击文字或两侧内边距都不会打开网页。确认「Codex Reset 提醒」设置中没有「数据来源」一行。

在设置窗口更改刷新间隔和显示时长，重开应用后确认设置保留。刷新失败时，「刷新间隔」下方显示「更新失败」，面板隐藏预告和预测，已确认的重置仍按原时间到期。关闭提醒后，确认提示消失、标题行高度不变，应用停止查询重置公告。

设置窗口默认打开为 860 × 620 点。分别拖动侧边和底边，确认宽、高可以独立调整，标题栏下方的内容区最小为 720 × 480 点。在最小尺寸下检查模型搜索框和蓝牙设备操作按钮，再放大窗口，确认模型对照表随窗口扩展。

在「模型监控」页的「模型配置」表头，找到「搜索模型」，输入模型名称或 ID 的部分字符。例如，`g62a` 可以匹配 `GPT-6.2 Astra`。勾选匹配模型的一个档位，清空搜索后确认完整列表和勾选状态。

每个模型占一行。同一档位有多个渠道时，可以在同一格分别勾选。连续点击一个档位的列名，确认模型依次按该档最高综合分降序、升序，再恢复默认顺序。切换到另一列从降序开始。两种排序中，缺少该档分数的模型都排在最后，同分模型保持默认的先后顺序。

将长表滚到末尾，横向滚动到目标档位。切换排序后，确认首行完整可见，横向位置不变。输入或清除搜索内容，确认匹配结果变化时也能看到首行。勾选模型或收到新批次时，确认列表不会自动跳回顶部。

验收模型详情时，打开辅助功能检查器，从菜单栏面板点击一张模型卡片。确认检查器能读到「发布批次」和完整批次号，双击批次号能选中文字，点击「返回」后能再次看到原卡片。开启系统的「减弱动态效果」后，确认进入详情和返回都直接切换。关闭该选项时，两个方向都保留原有的淡入淡出和轻微缩放。

## Xcode Canvas

在 Xcode 打开 `IntelligenceSettingsView.swift`、`CodexResetSettingsView.swift` 或 `ProximitySettingsView.swift`，显示 Canvas 并选择 Live。三个预览都可以切换设置页。在「模型监控」搜索 `g62a`，可看到 GPT-6.2 Astra 一行，其中 high 列有渠道 A 和 B。清空搜索并点击 high 列，确认降序为 Astra、Sol、Opus，升序为 Sol、Astra、Opus，第三次恢复 Astra、Opus、Sol。「蓝牙解锁」可在示例 iPhone 和 Apple Watch 之间切换。

打开 `MenuBarPanel.swift` 可以预览菜单栏面板。点击卡片查看五轴分数。点击「设置」调整已选模型，再点「返回面板」可查看更新后的卡片。在「Codex Reset 提醒」中关闭「显示重置预告」，返回面板后，标题行应从备用额度预告切换到「Codex 已重置于」及对应的日期和时间。每个预览使用独立的示例数据，刷新模型列表会重新载入这些数据。蓝牙、锁屏和钥匙串操作均使用模拟实现。

## 隔离边界

- SwiftPM 的 `random_thoughts` 库直接编译清单列出的生产 Swift 文件。缩放测试调用 `AppWindowCoordinator.showSettings()`，在窗口显示前验证初始尺寸、最小尺寸和宽高调整。设置通信测试用同一进程内的一对管道验证消息分段、顺序与断开。生产入口、应用 Delegate、菜单栏状态项、蓝牙和系统操作适配器由 Xcode 应用目标编译。
- 模型监控在生产环境用 URLSession 下载文件，再尝试映射文件以解码。隔离测试把合成响应写入各自的临时目录，验证成功、304 和失败时的文件清理。测试使用独立的 UserDefaults，通过调度屏障推进固定时钟。
- 只有缓存可解码且有 ETag 时，模型刷新请求才发送 `If-None-Match`。验证 304 保留原评分和选择、更新刷新时间并清除失败提示。旧缓存缺少 ETag 时仍可显示，下一次刷新会请求完整数据。
- 蓝牙信号、设备信息读取、解锁确认和密码更新使用合成读数、通知时间和钥匙串返回码测试。设备名称和按钮通过隐藏窗口验证。系统确认解锁后才执行对应的事件脚本和恢复播放。
- 每次运行创建临时根目录，各测试使用独立目录和随机 UserDefaults suite。测试结束清理各自的目录和 suite，脚本退出清理整次运行目录。
- 沙盒只允许测试加载器执行，阻止网络和蓝牙服务访问。用户主目录中的读取限于仓库，测试写入限于临时根目录。
- 菜单测试检查原生菜单动作和快捷键，布局测试通过 `NSHostingView.fittingSize` 测量内容。两类测试均在无生产应用宿主的环境中执行。
