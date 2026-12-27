<p align="center">
  <img src="Docs/LidFlow.png" width="108" alt="LidFlow">
</p>
<h1 align="center">LidFlow</h1>
<p align="center"><strong>Close your MacBook. Let the display sleep while your tasks keep running.</strong></p>
<p align="center">Native macOS menu bar app · Apple silicon · No external display required</p>
<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>
<p align="center">
  <a href="https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/LidFlow-0.4.1-arm64.zip"><strong>Download v0.4.1 (ARM64)</strong></a>　·　
  <a href="https://github.com/Eggfin/LidFlow/releases/tag/v0.4.1">Release notes</a>　·　
  <a href="#hardware-tests">Hardware tests</a>
</p>

Keep a download going, leave a script running in Terminal, or open a file on your Mac from an iPhone over SMB. Choose background mode from the menu bar and wait for the ready status before closing the lid. When you're done, select normal sleep to restore the macOS power policy.

| Normal sleep · Light | Background mode · Dark preview |
| :---: | :---: |
| <img src="Docs/LidFlow-Light.png" width="328" alt="Normal sleep with AC-only mode and battery protection enabled"> | <img src="Docs/LidFlow-Dark.png" width="328" alt="Background mode with the moon icon indicating sleep prevention"> |

> [!IMPORTANT]
> **v0.4.1** rechecks unexpected changes to the sleep policy before leaving background mode. If the lid is open and safety checks pass, LidFlow can reapply the setting once per activation.

## Features

- **Display sleep on lid close.** LidFlow listens for lid events through IOKit and asks macOS to put the display to sleep. macOS wakes the display when you reopen the lid. Brightness stays untouched, with no black overlay.
- **Power-aware switching.** By default, unplugging restores normal sleep. Turn off **仅接入电源时生效** (AC power only) to run on battery.
- **Choose a battery cutoff.** Open **设置 → 合盖与供电 → 保护电量** (Settings → Lid & Power → Battery cutoff). Use the slider or stepper to select 5%–95% in one-point increments. The cutoff applies on both AC and battery.
- **Normal sleep on every launch.** You can start LidFlow at login. It remembers your protection settings and waits for you to enable background mode each session.
- **Local operation.** Built with SwiftUI and AppKit, LidFlow lives in the menu bar without a Dock icon. The app and its helper communicate locally. No network requests, telemetry, or ads.

## Download and install

For **Apple silicon MacBooks** using only the built-in display. The deployment target is macOS 13 or later. Hardware testing was on macOS 27.3. The app interface is currently in Simplified Chinese.
**Upgrading from v0.4.0?** Select normal sleep, choose **设置 → 恢复睡眠并卸载保护服务** in the old app, approve the prompt, then quit. Replace the app and authorize the new helper on first use. The helper checks the exact app build.

**Upgrading from v0.3.0?** Select normal sleep and quit before replacing the app. If the old helper remains, use **设置 → 紧急恢复正常睡眠** in v0.3.0 first.

1. [Download LidFlow-0.4.1-arm64.zip](https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/LidFlow-0.4.1-arm64.zip), unzip it, and drag `LidFlow.app` into **Applications**.
2. Open LidFlow and click the laptop icon in the menu bar. To start at login, enable **登录时自动启动** after moving the app to Applications.
3. Connect power, select **合盖熄屏并继续运行** (background mode), and approve the helper installation. **Wait for the moon icon and 后台运行已就绪 (ready) before closing the lid.**

The release uses an ad hoc signature and has not been notarized by Apple. macOS may block the first launch. You can also [build from source](#build-from-source). LidFlow requires neither disabling SIP nor setting up passwordless sudo.

<details>
<summary>Verify the SHA-256 checksum</summary>

Save [SHA256SUMS.txt](https://github.com/Eggfin/LidFlow/releases/download/v0.4.1/SHA256SUMS.txt) next to the ZIP. Run this command in that directory and look for `OK` next to the file name before extracting it.

```sh
shasum -a 256 -c SHA256SUMS.txt
```
</details>

## Safety and recovery

> [!WARNING]
> Background mode also prevents automatic system sleep while the lid is open. Keep your Mac ventilated and switch back to normal sleep before putting it in a bag. Avoid running other tools that change the global sleep policy at the same time.

| Situation | What LidFlow does |
| --- | --- |
| Another tool has already disabled sleep | Leaves the existing setting alone. LidFlow only enables background mode after verifying and recording an original value of `0`. |
| Sleep becomes allowed unexpectedly | The helper cross-checks IOKit and `pmset`. It retries once only with the lid open, an active session, a recovery record and sufficient power. If the conflict repeats, it stops and explains why. |
| Low battery | Restores sleep at or below **20%** by default. Turning protection off leaves a **5%** floor. With the lid open, background mode can resume once the charge rises above the cutoff and other conditions are met. |
| The display stays awake | Four seconds after requesting display sleep, the app requests recovery if the lid is still closed and the screen remains awake. |
| The app quits, crashes, or stops responding | An independent helper watches the process and connection. If the heartbeat stops for over 45 seconds, the helper restores the policy at its next check. |
| The helper restarts | It restores the recorded policy before accepting new connections. If recovery fails, the record stays in place for launchd to retry. |

**Quitting restores sleep but leaves the system helper installed.** The helper checks the user and the app’s code signature hash over a local socket. It never stores your password. Switching builds or removing the helper requires fresh approval.

The [helper](Sources/Guard.swift) requires three consecutive matching readings from `pmset` and IOKit when changing or restoring the policy. macOS decides when to enter sleep. The global switch cannot distinguish simultaneous writes of the same value by different tools. LidFlow relies on the undocumented `pmset disablesleep` option. Retest after macOS updates.

### Hardware tests

**v0.4.1** was tested on AC power with the lid open. After a controlled reset, the helper reapplied the policy once. Selecting normal sleep then left sleep enabled. Long closed-lid sessions, SMB and reboot recovery were not retested in this release.

**v0.4.0** stayed active through two power disconnects with AC-only mode off. During about 109 seconds on battery with the lid closed, the display slept and all 54 heartbeats continued. Setting the cutoff to the current charge restored sleep. Lowering it resumed background mode. Both quitting and force-killing the app restored the sleep policy. Reopening and reactivating required no further approval.

**Test limits.** The SMB, reboot, and resource results below are from v0.3.0. macOS may enter DarkWake after sleep is allowed. Sustained heavy workloads, real low-battery discharge, and sudden power loss remain untested.

[v0.4.1 recovery notes](Docs/0.4.1.md) · [v0.4.0 guide](Docs/0.4.0.md) · [v0.3.0 hardware tests](Phase4/Report.md) · [v0.3.0 restart check](Phase4/Restart.txt) · [Prototype tests](Phase2.md) · Reports in Chinese

## Restore sleep and uninstall

For everyday use, select **正常合盖休眠** (normal sleep). To remove the helper, update the app, or recover from connection errors, choose **设置 → 恢复睡眠并卸载保护服务** (Settings → Restore sleep and uninstall helper) and approve the prompt. This writes `0` only if LidFlow recorded the original setting.

<details>
<summary>Manual recovery if the interface is unavailable</summary>

A manual reset while background mode is active may trigger the one-time retry. Quit LidFlow and run `pmset -g` to inspect `SleepDisabled`. Run the commands below **only if you know the original value was 0 and LidFlow disabled sleep in this session**. If another app changed the setting, restore it through that app.

```sh
sudo /usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -g
```
</details>

**Full uninstall.** Disable **登录时自动启动** (launch at login), select normal sleep, remove the helper as described above, then quit. Confirm that `launchctl print system/local.lidflow.guard` reports no service before moving the app to Trash. Optionally run `defaults delete local.lidflow.app` to remove preferences. Trashing the app alone leaves the helper installed.

## Build from source

On an Apple silicon Mac with Xcode installed, quit any running copy and run the following commands from the repository root. The build needs no third-party dependencies and writes the app to the parent directory.

```sh
./build.sh
codesign --verify --deep --strict ../LidFlow.app
swiftc Sources/Core.swift Tests/PolicyTests.swift -o "$TMPDIR/lidflow-policy"
"$TMPDIR/lidflow-policy"
```

Tested with Xcode 27.3 and Swift 6.4.4. The [policy tests](Tests/PolicyTests.swift) cover 4,716 input combinations. The prototype scripts in the repository root are for experiments only. Avoid running them alongside the app.
