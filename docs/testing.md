# 构建与测试

## 测试约定

- 在 `IsolatedTests/` 编写隔离单元、集成与布局测试。使用 Swift Testing 的 `@Test`、`#expect` 和 `#require`。测试名应描述具体行为，例如 `limitsTrackedPointsToConfiguredMaximum`。
- 持久化测试使用独立的 `UserDefaults` suite，并在 `defer` 中清理。修改数据解码、Store 逻辑或固定布局尺寸时，补充回归测试。
- 旧生产宿主测试位于 `random-thoughtsTests/`。启动与交互测试位于 `random-thoughtsUITests/`，使用 XCTest。

## 构建与隔离测试

应用、两个 Xcode 测试目标和 Swift Package 均要求 macOS 27.0 或更高版本。

在仓库根目录运行以下命令。`./script/build.sh` 默认只构建 Debug 应用，不会启动或终止应用。`./script/test-isolated.sh` 默认运行 Debug 隔离测试，无需生产应用宿主。

```bash
./script/build.sh --configuration Debug
./script/build.sh --configuration Release
./script/test-isolated.sh --configuration Debug
./script/test-isolated.sh --configuration Release
./script/test-isolated.sh --filter IntelligenceIsolationTests
./script/test-isolated.sh --filter ProximityMonitoringTests
```

`build.sh` 将 Xcode 构建产物放在 `.build/DerivedData`。`test-isolated.sh` 使用 SwiftPM 的 `swiftbuild` 构建系统编译测试，再通过 `swiftpm-testing-helper` 在 macOS 沙盒内加载 `IsolatedTests.xctest`。可用 Swift Testing 的 `--filter` 参数筛选测试。隔离构建使用 `-enable-testing` 支持 `@testable`，Release 保持优化。

如需检查旧宿主和 UI 测试能否编译，使用以下命令。

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project random-thoughts.xcodeproj -scheme random-thoughts \
  -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
```

### 核对最低系统版本

在 Debug 和 Release 构建后，分别检查应用声明的 `LSMinimumSystemVersion` 和可执行文件的 `minos`。两项都应为 `27.0`。

```bash
for configuration in Debug Release; do
  app=".build/DerivedData/Build/Products/$configuration/random-thoughts.app/Contents"
  echo "$configuration"
  plutil -extract LSMinimumSystemVersion raw "$app/Info.plist"
  xcrun vtool -show-build "$app/MacOS/random-thoughts" | grep minos
done
```

用 `xcodebuild -project random-thoughts.xcodeproj -alltargets -sdk macosx -configuration Debug -showBuildSettings` 检查三个目标的 `MACOSX_DEPLOYMENT_TARGET`。将 `Debug` 换成 `Release` 再检查一次。用 `swift package dump-package` 核对 `platforms` 中的 macOS 版本。

如需检查测试产物，对各 `.xctest` 包内的 `Info.plist` 和可执行文件做同样的检查。编译 Release 宿主测试时，在上面的 `build-for-testing` 命令中加上 `ENABLE_TESTABILITY=YES`，以支持 `@testable import`。

## 启动与调试

用户通过 Xcode 运行和调试应用。以下命令会启动应用，仅在用户明确要求时执行。UI 测试还需要活跃的 macOS 图形会话。

`./script/build_and_run.sh` 会先尝试终止从 `.build/DerivedData` 运行的同一应用，再构建 Debug 版本。各模式的行为如下。

| 命令 | 行为 |
| --- | --- |
| `./script/build_and_run.sh run` | 启动应用 |
| `./script/build_and_run.sh verify` | 启动后确认进程仍在运行 |
| `./script/build_and_run.sh logs` | 启动并输出应用日志 |
| `./script/build_and_run.sh telemetry` | 启动并筛选应用遥测 |
| `./script/build_and_run.sh debug` | 在 LLDB 下启动 |

以下命令执行旧生产宿主测试和 UI 测试。

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project random-thoughts.xcodeproj -scheme random-thoughts \
  -destination 'platform=macOS' test
```

## 交互验收

实际窗口聚焦、Dock 切换、快捷键和蓝牙交互在启动应用后验收。从菜单栏面板点击「设置」或「打开设置」时，确认面板关闭并显示设置窗口。再次点击菜单栏图标，应能立即打开面板。

验收菜单栏入口时，用 Xcode 调试启动，确认图标出现，点击能打开和关闭面板。反复进入模型详情再返回，确认控制台没有 `layoutSubtreeIfNeeded` 或 `NSHostingView is being laid out reentrantly` 布局重入警告。

面板复用一个 AppKit 窗口，收起时移除内容视图。展开面板、进入详情再返回时，检查顶边保持在图标下方。缩小屏幕可用高度后，确认模型卡片可以滚动，底部操作保持可见。

首次打开设置时，确认只有一个带 `--settings` 参数的子进程，设置窗口获得键盘焦点。再次打开应激活同一个窗口。在设置中更改模型选择和提醒，确认菜单栏面板同步更新。按 ⌘W 后子进程应退出，主进程继续运行。再次打开应恢复上次栏目。按 ⌘Q 应退出整个应用。

在其他应用位于前台时打开「随想」面板。分别点击桌面和该应用的窗口，确认第一次点击就能收起面板，再次点击菜单栏图标可以重新打开。点击面板内的模型卡片，确认面板保持打开并进入详情。

连续点击「随想」图标，至少完成两轮展开和收起。再分别测试切换到其他菜单栏项目、按 ⌘Tab 切换应用和按 Esc。每次系统取消选中图标时，确认面板随即收起。再点一次图标应能重新打开。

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

### 蓝牙解锁的首次启用和设备切换

首次选择监控设备后，确认自动锁定和播放控制已开启，靠近动作、被动模式、锁定后立即关闭显示器已关闭。此时不应弹出密码框。锁定和靠近阈值默认为 −80 和 −60 dBm，手动调整至少相差 5 dB。延迟锁定和无信号超时默认为 5 秒和 60 秒。

启动、换设备或切回原设备后，在蓝牙正常时查看「等待设备」。超过无信号超时仍未确认设备在附近时，不应锁屏或输入密码。换设备会恢复默认阈值并关闭自动解锁。确认已存密码、延迟锁定、无信号超时和手动关闭的播放控制仍保留。

### 锁屏确认与重试

在「蓝牙解锁」中确认已移除「使用屏幕保护程序锁定」。分别从菜单栏面板和设置窗口手动锁屏，再用设备远离和失联触发自动锁定。四种情况都应直接锁屏。

在同一入口分别关闭和开启「锁定后立即关闭显示器」各测一次。锁屏后先不要操作键盘或触控板。用系统锁定通知和显示器休眠时间核对间隔。开启时，随想应在系统确认锁定后立即关屏。关闭时，显示器按系统策略休眠。保持开关开启，再用系统快捷键锁屏，确认随想没有提前关屏。隔离测试只能验证是否请求关屏，实际休眠时间需要真机核对。

自动锁定成功后只应收到一次对应通知。核对日志时，用 `Screen lock requested` 标记请求返回，用 `Screen lock confirmed` 标记系统确认。分开记录两个时间。

### 一次锁屏中的自动输入

设备一直在附近时，分别用随想手动锁屏和等待 macOS 自行锁屏。反复灭屏、亮屏、睡眠和唤醒，不应自动输入密码。仅因失联触发自动锁定后，恢复信号也不应唤醒显示器或输入密码。

分别在亮屏和灭屏时让已确认远离的设备返回。以下结果以屏幕已锁定、密码和辅助功能权限可用为前提。设备在锁屏前已经返回时，这次返回不能用于之后的锁屏。

| 靠近时 | 返回时已亮屏 | 返回时已灭屏 |
| --- | --- | --- |
| 禁用 | 保持原状 | 保持原状 |
| 仅唤醒显示器 | 保持原状 | 只唤醒，不输入密码 |
| 仅在显示器已亮时自动解锁 | 输入一次密码 | 保持原状，之后手动亮屏也不输入 |
| 唤醒显示器并自动解锁 | 输入一次密码 | 唤醒后再输入一次密码 |

在没有密码和辅助功能权限时，单独验证仅唤醒仍然有效。选择自动解锁后，分别移除密码、撤销辅助功能权限。设置窗口应显示「自动解锁已暂停」和缺失项旁的修复按钮。自动锁定与已选的唤醒继续工作。设备返回时不应弹出密码框或权限提示。补齐条件后，要等下一次远离再返回才自动输入。

在设备仍远离或失联时手动解锁，确认状态回到「等待设备」。失联时也要测无信号超时前一秒解锁。超过 10 秒未收到新读数时，沿用设备选择器的「暂时无信号」判断。等满一次无信号超时，不应再次锁屏。重新确认设备在附近后，下一次远离应能触发自动锁定。

## 性能验证

蓝牙解锁的空闲、主动监控、被动监控和离开返回场景见[优化前的性能基线](research/bluetooth-baseline.md)。复测时沿用同一台 Mac、监控设备和采样方法。

使用相同的构建配置、数据和交互步骤比较版本。分别记录冷启动、空闲、面板展开、切换详情、设置打开和全部收起后的 CPU 与物理内存占用。

设置窗口打开期间同时采样主进程和设置子进程。先将同一时刻的占用相加，再从合计值中取峰值。关闭窗口后确认子进程退出，并观察主进程的空闲占用。

检查设置进程的 CPU 时，使用超过一屏的模型数据。分别记录打开窗口、辅助功能读取屏幕外单元格和读取结束后的占用。确认读取不改变滚动位置，屏幕外的模型名称、档位和勾选状态与滚动到对应行后的一致。

## Xcode Canvas

在 Xcode 打开 `IntelligenceSettingsView.swift`、`CodexResetSettingsView.swift` 或 `ProximitySettingsView.swift`，显示 Canvas 并选择 Live。三个预览都可以切换设置页。在「模型监控」搜索 `g62a`，可看到 GPT-6.2 Astra 一行，其中 high 列有渠道 A 和 B。清空搜索并点击 high 列，确认降序为 Astra、Sol、Opus，升序为 Sol、Astra、Opus，第三次恢复 Astra、Opus、Sol。「蓝牙解锁」可在示例 iPhone 和 Apple Watch 之间切换。

打开 `MenuBarPanel.swift` 可以预览菜单栏面板。点击卡片查看五轴分数。点击「设置」调整已选模型，再点「返回面板」可查看更新后的卡片。在「Codex Reset 提醒」中关闭「显示重置预告」，返回面板后，标题行应从备用额度预告切换到「Codex 已重置于」及对应的日期和时间。每个预览使用独立的示例数据，刷新模型列表会重新载入这些数据。蓝牙、锁屏和钥匙串操作均使用模拟实现。

## 隔离边界

- SwiftPM 的 `random_thoughts` 库直接编译清单列出的生产 Swift 文件。缩放测试调用 `AppWindowCoordinator.showSettings()`，在窗口显示前验证初始尺寸、最小尺寸和宽高调整。设置通信测试用同一进程内的一对管道验证消息分段、顺序与断开。生产入口、两个应用 Delegate、设置进程启动、菜单栏状态项、蓝牙和系统操作适配器由 Xcode 应用目标编译。
- 模型监控在生产环境用 URLSession 下载文件，再尝试映射文件以解码。隔离测试把合成响应写入各自的临时目录，验证成功、304 和失败时的文件清理。测试使用独立的 UserDefaults，通过调度屏障推进固定时钟。
- 只有缓存可解码且有 ETag 时，模型刷新请求才发送 `If-None-Match`。验证 304 保留原评分和选择、更新刷新时间并清除失败提示。旧缓存缺少 ETag 时仍可显示，下一次刷新会请求完整数据。
- 蓝牙隔离测试直接编译 `ProximityLockStore` 和设置通信代码。通过蓝牙和系统替身回放带时间戳的读数、超时和亮屏通知，验证首次选择、重启、切换设备以及自动锁定与靠近动作的四种组合。测试不连接真实设备，不操作真实钥匙串或锁屏。
- `ProximityMonitoringTests` 用可控时钟模拟系统拒绝、延迟确认、重复通知和漏发通知。自动锁定每隔 1 秒复查，最多请求 3 次。设备返回、停止监控或锁定条件失效后停止重试。等待重试时手动锁屏，立即改为手动请求。手动锁屏只请求 1 次。
- 系统明确拒绝最后一次请求时立即提示。最后一次请求正常返回但 1 秒后仍未确认时也要提示。若本轮请求全部被拒绝，macOS 自行锁屏时，随想不发成功通知、不运行锁屏脚本，也不关屏。
- `ProximityMonitoringTests` 统计系统替身收到的密码输入请求。模拟输入后仍锁定，再重复发送锁屏通知、灭屏、亮屏和离开返回信号。确认解锁前最多输入一次。等待输入时更换设备、关闭模式、删除密码或撤销辅助功能权限，待执行的输入应取消。
- 用可控时钟模拟显示器没有响应。首次唤醒后每隔 1 秒重试，最多再试 2 次。最后一次请求后 1 秒内仍未亮屏，取消本次自动输入。亮屏、设备远离或失联、系统睡眠、禁用唤醒、切换设备或停止监控都应停止重试。
- 用钥匙串替身返回空密码。即使钥匙串条目仍在，刷新设置也应保留「自动解锁已暂停」。通过设置保存有效密码后，提示应消失。
- 设备信息读取、解锁确认和密码更新使用合成读数、通知时间和钥匙串返回码测试。设备名称和按钮通过隐藏窗口验证。系统确认解锁后才执行对应的事件脚本和恢复播放。
- 每次运行创建临时根目录，各测试使用独立目录和随机 UserDefaults suite。测试结束清理各自的目录和 suite，脚本退出清理整次运行目录。
- 沙盒只允许测试加载器执行，阻止网络和蓝牙服务访问。用户主目录中的读取限于仓库，测试写入限于临时根目录。
- 菜单测试检查原生菜单动作和快捷键，布局测试通过 `NSHostingView.fittingSize` 测量内容。两类测试均在无生产应用宿主的环境中执行。
