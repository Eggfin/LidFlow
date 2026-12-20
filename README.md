# LidFlow 0.3.0 · 阶段三

面向个人 Apple Silicon Mac 的中文菜单栏工具。已在 Apple Silicon、macOS 27.3 上构建。使用 SwiftUI、AppKit、ServiceManagement、IOKit 和系统 pmset。应用与守护进程只使用本机 Unix 域套接字通信，不访问网络、不上传数据、不集成广告或遥测。

[下载 v0.3.0](https://github.com/Eggfin/LidFlow/releases/tag/v0.3.0) · [真机测试](Phase4/Report.md) · [重启验证](Phase4/Restart.txt)

| 正常模式 · 浅色 | 后台运行 · 深色预览 |
|---|---|
| ![浅色菜单](Docs/LidFlow-Light.png) | ![深色菜单](Docs/LidFlow-Dark.png) |

## 使用

1. 解压 Release 中的应用压缩包或运行下方构建脚本，双击 LidFlow.app，点击菜单栏中的笔记本图标。已运行时直接点图标。应用不显示 Dock 图标。建议先退出再移到「应用程序」后开启登录项，避免注册临时路径。登录时不会自动禁用睡眠。
2. 默认正常合盖、仅接电、20% 保护。选择「合盖熄屏并继续运行」后，在系统弹窗中授权，等菜单显示「后台运行已就绪」再合盖。每次启动后的首次启用需要授权，正常模式启动无需授权。菜单栏的月亮表示本应用已启用禁睡。要在电池上使用，请关闭「仅接入电源时生效」。
3. 后台模式也会阻止开盖状态下的系统自动睡眠。只在通风环境使用，装包前切回正常。不要同时使用其他修改全局禁睡的工具。只支持单个内置屏幕。若接入外屏或电源信息异常，应用会请求恢复。
4. 低于 20% 时默认恢复系统睡眠。关闭保护时仍保留 5% 底线。切回正常模式会恢复本次修改，守护进程保持待命至退出。设置保留在本机，后台运行选择不跨启动保留。
5. 登录项由 SMAppService 管理，macOS 可能要求在系统设置的登录项中批准。当前构建使用本地临时签名，没有开发者公证。重新构建或移动后可能需要重新注册。

## 恢复与卸载

优先切到正常模式。如果状态异常，打开「设置 → 紧急恢复正常睡眠」，按提示授权。该功能会停止本应用守护进程，仅在存在原值记录时回写 0。检查命令为 `pmset -g`，关注 SleepDisabled。若本来就有其他软件禁睡，应用会拒绝接管。

如果界面不可用，先退出 LidFlow。仅当确认原值为 0 且禁睡由本次 LidFlow 会话造成时，在终端执行以下应急操作。不要对其他软件设置的禁睡执行此命令。

```sh
sudo /usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -g
```

卸载前关闭「登录时自动启动」，切回正常模式并退出。检查 `launchctl print system/local.lidflow.guard` 应显示找不到服务。若仍有会话残留，重新打开应用执行紧急恢复后再退出。将应用移入废纸篓。可选执行 `defaults delete local.lidflow.app` 清除本机偏好。源代码和实验记录可单独删除。

## 架构与安全边界

- Sources/LidFlow.swift 管理菜单与设置。Model.swift 监听 IOKit、供电与屏幕事件，合盖后复查内屏再执行 displaysleepnow，4 秒后未确认内屏睡眠则请求恢复。无亮度改写或黑窗。
- Sources/Core.swift 提供策略、传感器和本机连接。Sources/Authorization.swift 通过 macOS 管理员授权安装单次会话服务，复制后核对构建时嵌入的 SHA-256。无 sudoers 修改、无需关闭 SIP。服务端校验连接者的 UID 和 PID，客户端只连接 root 对端。守护进程只接受模式与保护位，不接受外部命令或可执行文件路径。
- Sources/Guard.swift 在 /private/var/db/local.lidflow.guard 中保存受保护的 original-0 记录，先验证原值再落盘，确认后才改全局策略。启用和恢复均要求 pmset 与 IOKit 连续三次确认。在仍合盖且单内屏时，恢复后再请求 sleepnow。实际入睡时机取决于 macOS。
- launchd 使用 /Library/LaunchDaemons/local.lidflow.guard.plist。守护进程监视退出、连接和电源事件。应用每 15 秒发一次状态，守护进程每 10 秒复核，失联超过 45 秒后在下一次检查恢复。进程退出通常会立即触发。会话许可在首次启动时消耗，异常重拉只恢复，不重新禁睡。回写失败时保留标记并以非零状态退出供 launchd 重试。退出后正常清除服务及文件。
- 系统全局禁睡没有多方所有权仲裁。无法辨认在本工具启用期间另一个工具写入相同值的情形。pmset disablesleep 未载入本机手册，AppleSmartBattery 属性和显示器识别也有版本兼容风险。系统更新后需重新确认。第四阶段结果见[真机报告](Phase4/Report.md)。

## 构建与检查

使用 Xcode 27.3、Swift 6.4.4，在源码目录运行。无需下载依赖。构建前退出旧版，默认目标为上级目录的 LidFlow.app。

```sh
./build.sh
swiftc Sources/Core.swift Tests/PolicyTests.swift -o "$TMPDIR/lidflow-policy"
"$TMPDIR/lidflow-policy"
codesign --verify --deep --strict ../LidFlow.app
```

## 第三阶段验证范围

- 252 组策略检查通过。实际打开菜单与设置窗口，验证保护开关默认值、接电选项跨启动持久化和菜单退出。已恢复仅接电选项。常驻空闲时单次 ps 抽样 0.0% CPU，不代表长期功耗。
- 首版真机测试发现快速回读旧值时可能提前清理，已手动恢复原值并修改。修订版真机授权后，在开盖接电下执行 0 → 1 → 0 → 1，强杀应用，2 秒后测得 0，服务与记录均已清理。之后补充图标、菜单状态显示与正常退出等待逻辑，完成最终构建、签名检查及无权限界面复测。最终包未再执行带权限全流程。
- App 本体未验证合盖、低电量、真实重启、守护进程强杀、登录项开机启动、授权状态下的正常退出、紧急按钮及长期负载。此前的原型测试见 [Phase2.md](Phase2.md)。原型脚本不属于应用运行依赖，请勿与应用并行运行。Tests/Preview.swift 为开发时渲染菜单使用，深色预览中的启用状态为模拟。

第四阶段实际结果请见 [真机报告](Phase4/Report.md) 和 [重启后记录](Phase4/Restart.txt)，以上第三阶段记录保留作版本历史。
