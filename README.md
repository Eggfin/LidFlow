<p align="center">
  <img src="Docs/LidFlow.png" width="108" alt="LidFlow">
</p>
<h1 align="center">LidFlow</h1>
<p align="center"><strong>合上 MacBook，熄灭内屏，让后台任务继续运行。</strong></p>
<p align="center">原生 macOS 菜单栏工具 · Apple Silicon · 无需外接显示器</p>
<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
</p>
<p align="center">
  <a href="https://github.com/Eggfin/LidFlow/releases/download/v0.3.0/LidFlow-0.3.0-arm64.zip"><strong>下载 v0.3.0（ARM64）</strong></a>　·　
  <a href="https://github.com/Eggfin/LidFlow/releases/tag/v0.3.0">发布说明</a>　·　
  <a href="Phase4/Report.md">真机测试</a>
</p>

下载还没结束，终端里的脚本还在跑，或者你想从 iPhone 访问 Mac 上的 SMB 共享？在菜单栏切换到后台模式，等状态显示「后台运行已就绪」再合盖。任务结束后，点「正常合盖休眠」即可恢复系统策略。

| 正常合盖休眠 · 浅色 | 后台运行已就绪 · 深色预览 |
| :---: | :---: |
| <img src="Docs/LidFlow-Light.png" width="328" alt="正常模式菜单，仅接电和低电量保护已开启"> | <img src="Docs/LidFlow-Dark.png" width="328" alt="后台模式菜单，月亮图标表示已启用禁睡"> |

## 功能一览

- **合盖自动熄屏**　通过 IOKit 监听开合事件，调用系统显示器睡眠命令。开盖后由 macOS 恢复显示。无需调低亮度或覆盖黑色窗口。
- **按电源切换**　默认仅接电时生效，拔电后恢复正常睡眠。需要使用电池时，可关闭「仅接入电源时生效」。
- **每次启动都从正常模式开始**　可选登录时自动启动。保护选项会保留，后台模式需要手动开启。
- **本地运行**　SwiftUI 和 AppKit 原生界面，常驻菜单栏，隐藏 Dock 图标。应用与守护进程仅在本机通信，无联网请求、遥测或广告。

## 下载与安装

适用于 **Apple Silicon MacBook**，仅支持单个内置显示器。构建目标为 macOS 13 及以上，真机验证环境为 macOS 27.3。当前应用界面为简体中文。

1. [下载 LidFlow-0.3.0-arm64.zip](https://github.com/Eggfin/LidFlow/releases/download/v0.3.0/LidFlow-0.3.0-arm64.zip)，解压后将 `LidFlow.app` 拖入「应用程序」。
2. 打开应用，点击菜单栏的笔记本图标。若要登录时自动启动，请在移入「应用程序」后开启该选项。
3. 接上电源，选择「合盖熄屏并继续运行」。每次启动后首次启用需要管理员授权。**看到月亮图标和「后台运行已就绪」再合盖。**

发布包采用本地临时签名，未经 Apple 公证。macOS 可能阻止首次打开。也可以[从源码构建](#从源码构建)，无需关闭 SIP 或配置免密码 sudo。

<details>
<summary>校验下载文件的 SHA-256</summary>

将 [SHA256SUMS.txt](https://github.com/Eggfin/LidFlow/releases/download/v0.3.0/SHA256SUMS.txt) 与 ZIP 放在同一目录，在该目录运行以下命令。确认文件名后显示 `OK` 再解压。

```sh
shasum -a 256 -c SHA256SUMS.txt
```
</details>

## 安全机制

> [!WARNING]
> 后台模式也会阻止开盖时的系统自动睡眠。请保持通风，装包前切回正常模式。避免同时运行其他修改全局睡眠策略的工具。

| 场景 | LidFlow 的处理 |
| --- | --- |
| 已有其他工具禁用系统睡眠 | 保留已有设置，拒绝接管。确认原值为 `0` 并写入恢复记录后才会启用禁睡。 |
| 电量不足 | 默认低于 **20%** 时恢复睡眠。关闭低电量保护后，仍保留 **5%** 的下限。 |
| 合盖后无法确认内屏休眠 | 发出熄屏请求 4 秒后，若仍合盖且内屏处于唤醒状态，应用请求恢复睡眠。 |
| 应用退出、崩溃或失联 | 独立守护进程监听退出和连接。连续超过 45 秒未收到心跳时，在下一次检查中恢复策略。 |
| 守护进程异常重启 | 一次性启动许可已消耗，重新启动后只执行恢复和清理。恢复失败会保留记录，交由 launchd 重试。 |

[守护进程](Sources/Guard.swift) 在启用和恢复时均要求 `pmset` 与 IOKit 连续三次确认状态。恢复系统策略后，实际入睡时机由 macOS 决定。全局禁睡开关无法区分其他程序在同一期间写入的相同值。`pmset disablesleep` 是未公开参数，升级系统后建议重新验证。

### 实测结果

接电和电池两轮合盖测试中，内屏均进入休眠，后台心跳连续，iPhone 可通过 SMB 打开文件，开盖后自动亮屏。强杀应用、强杀守护进程、正常退出和整机正常重启后均确认系统允许休眠。

接电且 SMB 活跃时，强杀应用后曾出现 56 秒 DarkWake，期间后台心跳仍在继续。低电量阈值使用模拟输入验证，尚未实测突然断电或长期满载运行。

[真机测试与资源占用](Phase4/Report.md) · [重启检查](Phase4/Restart.txt) · [原型验证](Phase2.md)

## 恢复与卸载

先切回「正常合盖休眠」。如状态异常，打开「设置 → 紧急恢复正常睡眠」，按提示授权。该操作会停止守护进程，仅在存在 LidFlow 原值记录时回写 `0`。

<details>
<summary>界面无法使用时的手动恢复</summary>

先退出 LidFlow，运行 `pmset -g` 查看 `SleepDisabled`。**仅当确认原值为 0，且本次禁睡由 LidFlow 开启时**，才执行以下命令。若禁睡来自其他工具，请在对应工具中处理。

```sh
sudo /usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -g
```
</details>

卸载时，关闭「登录时自动启动」，切回正常模式并退出。用 `launchctl print system/local.lidflow.guard` 确认服务已不存在。如有残留，重新打开应用执行紧急恢复并退出。将应用移入废纸篓。若要清除偏好，运行 `defaults delete local.lidflow.app`。

## 从源码构建

在安装了 Xcode 的 Apple Silicon Mac 上退出旧版，然后在仓库根目录运行以下命令。无需下载第三方依赖，应用生成在仓库的上一级目录。

```sh
./build.sh
codesign --verify --deep --strict ../LidFlow.app
swiftc Sources/Core.swift Tests/PolicyTests.swift -o "$TMPDIR/lidflow-policy"
"$TMPDIR/lidflow-policy"
```

构建环境为 Xcode 27.3、Swift 6.4.4。[策略测试](Tests/PolicyTests.swift) 覆盖 252 组输入。根目录的原型脚本仅供实验，请勿与应用并行运行。
