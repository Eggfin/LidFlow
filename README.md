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
  <a href="https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/LidFlow-0.4.1-arm64.zip"><strong>下载 v0.4.1（ARM64）</strong></a>　·　
  <a href="https://github.com/Eggfin/LidFlow/releases/tag/v0.4.1">发布说明</a>　·　
  <a href="Docs/0.4.1.md">新版指南与测试</a>
</p>

下载还没结束，终端里的脚本还在跑，或者你想从 iPhone 访问 Mac 上的 SMB 共享？在菜单栏切换到后台模式，等状态显示「后台运行已就绪」再合盖。任务结束后，点「正常合盖休眠」即可恢复系统策略。

| 正常合盖休眠 · 浅色 | 后台运行已就绪 · 深色预览 |
| :---: | :---: |
| <img src="Docs/LidFlow-Light.png" width="328" alt="正常模式菜单，仅接电和低电量保护已开启"> | <img src="Docs/LidFlow-Dark.png" width="328" alt="后台模式菜单，月亮图标表示已启用禁睡"> |

> [!IMPORTANT]
> **v0.4.1** 修复了睡眠策略意外变化时后台模式容易退出的问题。LidFlow 会先复核，开盖且安全条件满足时，每次手动启用最多自动恢复一次。

## 功能一览

- **合盖自动熄屏**　通过 IOKit 监听开合事件，调用系统显示器睡眠命令。开盖后由 macOS 恢复显示。无需调低亮度或覆盖黑色窗口。
- **按电源切换**　默认仅接电时生效，拔电后恢复正常睡眠。需要使用电池时，可关闭「仅接入电源时生效」。
- **自定义保护电量**　在「设置 → 合盖与供电 → 保护电量」用滑块或步进按钮按 1% 调整，范围为 5%–95%。达到或低于阈值时恢复系统睡眠，接电和电池模式均适用。
- **每次启动都从正常模式开始**　可选登录时自动启动。保护选项会保留，后台模式需要手动开启。
- **本地运行**　SwiftUI 和 AppKit 原生界面，常驻菜单栏，隐藏 Dock 图标。应用与守护进程仅在本机通信，无联网请求、遥测或广告。

## 下载与安装

适用于 **Apple Silicon MacBook**，仅支持单个内置显示器。构建目标为 macOS 13 及以上，真机验证环境为 macOS 27.3。当前应用界面为简体中文。
**从 v0.4.0 升级**　先在旧版切回「正常合盖休眠」，选择「设置 → 恢复睡眠并卸载保护服务」，授权完成后退出旧版。替换应用后，首次启用后台模式时需重新授权，因为保护服务会核对应用签名哈希。

**从 v0.3.0 升级**　先切回正常模式并退出旧版，再替换应用。如果旧服务未清理，请先在旧版「设置」中执行「紧急恢复正常睡眠」。

1. [下载 LidFlow-0.4.1-arm64.zip](https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/LidFlow-0.4.1-arm64.zip)，解压后将 `LidFlow.app` 拖入「应用程序」。
2. 打开应用，点击菜单栏的笔记本图标。若要登录时自动启动，请在移入「应用程序」后开启该选项。
3. 接上电源，选择「合盖熄屏并继续运行」，按系统提示授权安装保护服务。**看到月亮图标和「后台运行已就绪」再合盖。**

发布包采用本地临时签名，未经 Apple 公证。macOS 可能阻止首次打开。也可以[从源码构建](#从源码构建)，无需关闭 SIP 或配置免密码 sudo。

<details>
<summary>校验下载文件的 SHA-256</summary>

将 [SHA256SUMS.txt](https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/SHA256SUMS.txt) 与 ZIP 放在同一目录，在该目录运行以下命令。确认文件名后显示 `OK` 再解压。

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
| 后台运行期间系统意外恢复睡眠权限 | 保护服务交叉核对 IOKit 和 `pmset`。仅在开盖、连接有效、有恢复记录且供电与电量符合设置时尝试补回一次。再次冲突时停止并提示原因。 |
| 电量不足 | 默认电量 **≤ 20%** 时恢复睡眠。关闭保护后仍有 **5%** 下限。电量回升且条件满足时，开盖状态下可自动恢复已选择的后台模式。 |
| 合盖后无法确认内屏休眠 | 发出熄屏请求 4 秒后，若仍合盖且内屏处于唤醒状态，应用请求恢复睡眠。 |
| 应用退出、崩溃或失联 | 独立守护进程监听退出和连接。连续超过 45 秒未收到心跳时，在下一次检查中恢复策略。 |
| 守护进程异常重启 | 服务先恢复上次记录的原值，再等待新连接。恢复失败会保留标记供 launchd 重试。 |

**退出与授权是分开的。** 应用退出会恢复睡眠，系统级服务继续待命。服务通过本地套接字核对用户和应用签名哈希，不保存管理员密码。更换构建或卸载服务后需重新授权。

[守护进程](Sources/Guard.swift) 在启用和恢复时均要求 `pmset` 与 IOKit 连续三次确认状态。恢复系统策略后，实际入睡时机由 macOS 决定。全局禁睡开关无法区分其他程序在同一期间写入的相同值。`pmset disablesleep` 是未公开参数，升级系统后建议重新验证。

### 实测结果

**v0.4.1** 在接电、开盖状态下实测。模拟一次外部重置后，保护服务自动补回禁睡设置。手动切回正常模式后，系统保持允许睡眠。本版未复测长时间合盖、SMB 和整机重启。

**v0.4.0** 在关闭仅接电限制后连续两次插拔电源，后台模式保持有效。电池合盖约 109 秒，内屏进入休眠，54 次心跳连续。阈值调到当前电量时恢复睡眠，调低后重新生效。正常退出和强杀主程序后均恢复睡眠策略，重新打开并启用无需再次授权。

**验证范围**　以下 SMB、整机重启和资源数据来自 v0.3.0，尚未在新版复测。开启睡眠权限后，macOS 仍可能进入 DarkWake。新版未测试长时间满载、真实低电量放电或突然断电。

[v0.4.1 策略复核与测试](Docs/0.4.1.md) · [v0.4.0 使用说明与测试](Docs/0.4.0.md) · [v0.3.0 真机报告](Phase4/Report.md) · [v0.3.0 重启检查](Phase4/Restart.txt) · [原型验证](Phase2.md)

## 恢复与卸载

日常使用只需选择「正常合盖休眠」。若要彻底移除服务、更新应用或处理连接异常，选择「设置 → 恢复睡眠并卸载保护服务」，按提示授权。仅当存在 LidFlow 原值记录时才回写 `0`。

<details>
<summary>界面无法使用时的手动恢复</summary>

后台模式运行期间直接重置禁睡可能触发一次自动恢复。先退出 LidFlow，运行 `pmset -g` 查看 `SleepDisabled`。**仅当确认原值为 0，且本次禁睡由 LidFlow 开启时**，才执行以下命令。若禁睡来自其他工具，请在对应工具中处理。

```sh
sudo /usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -g
```
</details>

**完整卸载**　关闭「登录时自动启动」，切回正常模式，按上面的步骤卸载保护服务，再退出。运行 `launchctl print system/local.lidflow.guard` 确认找不到服务后，将应用移入废纸篓。可选用 `defaults delete local.lidflow.app` 清除偏好。仅删除应用会留下服务。

## 从源码构建

在安装了 Xcode 的 Apple Silicon Mac 上退出旧版，然后在仓库根目录运行以下命令。无需下载第三方依赖，应用生成在仓库的上一级目录。

```sh
./build.sh
codesign --verify --deep --strict ../LidFlow.app
swiftc Sources/Core.swift Tests/PolicyTests.swift -o "$TMPDIR/lidflow-policy"
"$TMPDIR/lidflow-policy"
```

构建环境为 Xcode 27.3、Swift 6.4.4。[策略测试](Tests/PolicyTests.swift) 覆盖 4,716 组输入。根目录的原型脚本仅供实验，请勿与应用并行运行。
