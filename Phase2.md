# LidFlow · 硬件验证阶段

本目录目前是验证工具，不含常驻应用。只读探针不使用网络、不修改电源设置，不创建任何防睡眠断言。用当前登录用户在本目录运行

```sh
swiftc Probe.swift -o probe
./probe | tee baseline.log
```

按 Control-C 停止，或在启动 30 分钟后第一个心跳自动结束。删除生成的二进制和日志即可卸载只读探针。

## 本机基线

Apple Silicon，macOS 27.3，单内屏。初始 SleepDisabled=0，未检测到系统级防睡眠断言。

## 实验顺序

1. 保持通风、保存工作、不接外屏。在接电和电池下分别正常合盖 20 秒。核对 IOPMrootDomain 的 AppleClamshellState、NSWorkspace 通知、心跳、pmset -g log 中的 Clamshell Sleep 和开盖亮屏。
2. 先测试独立恢复进程的超时、崩溃和重启处理。仅在可验证原值为 0、无其他全局禁睡、无外屏、电量充足时才允许短时尝试 pmset disablesleep 1。修改前持久保存原值并先启动恢复服务。若原值为 1 或未知则退出，避免接管其他工具。禁止并行修改全局策略。紧急恢复仅限本实验确认从 0 改为 1 时执行 `sudo /usr/bin/pmset -a disablesleep 0`，再用 `pmset -g` 确认 SleepDisabled 为 0。
3. 分别在接电及电池下测试短时合盖。检查 closed、CGDisplayIsAsleep、屏幕休眠通知、背光及时间序列。需要时尝试 pmset displaysleepnow；该命令影响所有显示器。开盖后验证系统自动恢复。iPhone 在同一局域网打开共享中新生成的文件来排除缓存，并检查 SMB 连接。每轮恢复后再验正常合盖。
4. 心跳每 2 秒一次，仅用于实验。前两列分别是 Unix 时间和系统运行时间。系统睡眠时用户态回调可能延迟或丢失，不能把开盖时读到的值当成合盖期间的值。mNits 仅为驱动参数，可能保留开机亮度。开盖时 CurrentNits 已为 0，因此不能用它证明关灯。必要时从侧面观察漏光或用独立光学测量佐证，勿在屏幕与键盘间夹物。
5. 通过硬件验证后才实施 SwiftUI 菜单及登录项。还需覆盖低电量、插拔、断言冲突、退出、强杀、重启恢复和长期资源测试。

## 接口依据

- [Apple IOPMLib.h](https://github.com/apple-oss-distributions/IOKitUser/blob/main/pwr_mgt.subproj/IOPMLib.h) 说明防空闲休眠仍允许合盖休眠。
- [Apple PMAssertions.c](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmconfigd/PMAssertions.c) 对 AppliesOnLidClose 检查专用 entitlement。公开源码与本机版本可能不同。
- 本机 man pmset 记录 displaysleepnow。disablesleep 在本机命令二进制中存在，未写入手册，属于兼容性风险。AppleARMBacklight 属性也可能随系统升级变化。

## 首轮实测记录

- 接电正常模式捕获合盖，系统报告 Display is turned off，进入 Clamshell Sleep，因开盖唤醒。用户确认自动亮屏。
- 临时系统任务 local.lidflow.actrial 在写入原值标记后、修改策略前被故意强杀，launchd 运行次数为 2，清理成功。这仅验证了进程重拉，不代表已验证写入后崩溃或整机重启。
- 接电试验捕获合盖，SleepDisabled=1 时内屏仍为 active。手动执行 pmset displaysleepnow，系统日志报告 Display is turned off，CGDisplayIsAsleep=1，active=0。此后约 85 秒心跳持续，未检测到睡眠。无独立背光电流测量。前 100 秒的抽样未看到已建立的 TCP 445 连接。
- 已读到 SleepDisabled=0，确认临时任务、plist、状态目录都已清除。合盖状态下恢复开关后心跳仍继续，恢复策略不会保证立即重新触发合盖睡眠。后续安全设计需要在确认仍合盖且无外屏时验证主动请求睡眠。
- 首轮日志由默认只读模式生成。之后增加了可选的 --sleep-on-close，合盖后延时 300 毫秒复查单内屏、合盖状态及全局禁睡，再调用 displaysleepnow。自动路径结果见下文。仅应在自己的受控试验中使用。

Trial.py 为本机接电实验脚本，非安装器。使用 Python 3，在另一个终端运行 python3 Trial.py 探针进程号 --run，系统会请求管理员授权。脚本仅接受原始 SleepDisabled=0，使用 root 所有的临时 LaunchDaemon、启动会话标识、一次性许可和恢复标记，开盖、探针消失、失去交流供电、读数异常、电量不足或约 115 秒后恢复。启动会话改变时只走清理流程。正常完成会自动卸载。若系统阻止任务启动或恢复，请检查 pmset -g 并按上文紧急恢复，勿直接删除未完成的恢复任务。实验脚本使用短时 2 秒检查，不能用于无人值守或日常常驻。系统命令卡死、权限被撤销或其他工具同时写入可能导致恢复延迟或冲突。

捕获开盖，系统记录 Display is turned on。合盖约 140 秒，共 70 次心跳，最大间隔 2.01 秒。最后约 45 秒策略已恢复，不能据此推断禁睡仍开启时开盖也会自动恢复。已停止探针。
用户确认首轮接电开盖自动亮屏，未测试 SMB。

## 接电自动测试通过的部分

IOKit 捕获合盖，探针自动调用 displaysleepnow，退出码 0。约 0.43 秒后已读到 asleep=1、active=0。捕获开盖，已读到 asleep=0、active=1，当时 SleepDisabled 仍为 1。用户确认自动亮屏。已恢复为 0。pmset 日志在 和 分别记录显示关闭与开启，中间无系统休眠。合盖 63.19 秒，32 次心跳，最大间隔 2.009 秒。再次核实任务、plist、状态目录均已清理。未测试 iPhone SMB、电池、低电量、插拔、实际禁睡期间强杀和重启。此阶段仅证明本机接电短时可行，不能作为长期可靠性保证。

## 第二阶段续测 · 电池与故障恢复

实测，不接外屏。以下更新取代上文对应的待测项。

| 场景 | 观察结果 |
|---|---|
| 禁睡生效后恢复进程遭 SIGKILL | 接电开盖时强杀，launchd 启动次数为 2。新进程复原并校验 SleepDisabled=0，未重复启用 |
| 仅接电模式拔电 | 检测拔电，接电任务退出并校验原值 0。随后按测试计划另启电池任务，切换很快，2 秒心跳未采到中间的 0，以独立控制端记录为准 |
| 电池合盖 | 持续 61.17 秒。31 次心跳，最大间距 2.009 秒。CG 报告内屏休眠，pmset 记录显示关闭、开启。用户确认开盖自动亮屏 |
| SMB | 合盖期间采到 445 已建立连接，用户确认 iPhone 访问正常。仅记录连接数，不保存地址与文件名 |
| 模拟低电量 | 在保护判断中注入 19%，观察到禁睡由 1 恢复为 0。另测 56 组电源与电量输入，含 19%、20%、异常值。没有真实深放电 |
| 合盖强杀 Swift 主进程 | 强杀，独立探针约 2 秒内读到 0。守护进程确认仍合盖、仅内屏后请求 sleepnow。系统记录 Software Sleep，开盖从 Deep Idle 唤醒，用户确认正常。日志标记的区间为 46 秒，其中前段仍有心跳，最大心跳间距约 18 秒，不能当作连续深睡 46 秒 |
| 重启分支 | 4 组模拟启动会话变化通过，覆盖本工具已改、已恢复、无归属标志、恢复失败保留标志。未重启整机，无法验证实际开机加载与时序 |

BatteryTrial.py 是限时实验控制脚本。transition 依次测试守护进程强杀、拔电、电池合盖。safety 依次测试模拟低电量、客户端退出。由外部测试者强杀指定的 Swift 测试进程，脚本本身不杀用户进程。只有 client 场景带合盖主动睡眠。仅供受控测试，不作为常驻工具。实验以 PID 检查客户端，存在 PID 重用及未识别卡死风险，限时退出可兜底。正式应用需改用进程连接失效通知，统一处理合盖时各种恢复原因，并避免其他工具同时写入。未独立测量物理背光，未测试长期负载或所有网络任务。

在本目录内执行以下命令可复测无权限的逻辑检查，勿添加 --run。

```sh
python3 BatteryTrial.py $$ safety --check
python3 CheckRecovery.py
```

恢复后电池正常模式复测通过。进入 Clamshell Sleep，开盖唤醒。重新接电后 SleepDisabled=0，pmset -g custom 与测试前完全相同。临时服务、plist、状态目录已清理，记录进程已停止。删除项目目录即可移除本阶段源码和记录。
