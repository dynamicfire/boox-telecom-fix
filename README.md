# boox-telecom-fix

> 解除文石 P6 Pro 小彩马的电话和短信封锁
>
> Unlock calling and SMS on Boox P6 Pro

[![Firmware](https://img.shields.io/badge/Firmware-4.1.1%20%7C%204.3.1-orange)](#)
[![Magisk Module](https://img.shields.io/badge/Magisk_Module-v30.6-brightgreen)](#)
[![SoC](https://img.shields.io/badge/SoC-SM7225-red)](#)

**[中文](#中文) | [English](#english)**

---

# 中文

## 问题

文石 P6 Pro 小彩马配备了完整的电话功能硬件和 SIM 卡槽，但在软件层面禁用了电话和短信功能。插入 SIM 卡后可以使用蜂窝数据，但无法拨打/接听电话或收发短信。

值得一提的是，文石在 2025 年 12 月 22 日发布的固件中曾短暂解禁了电话和短信功能，但很快在后续版本的固件更新中重新封堵。本模块的目的就是绕过这一限制，在新固件版本（2025-12-27）上恢复电话和短信功能。

具体表现：

- **拨出电话**：拨号界面正常，点击拨打后静默失败，无任何提示
- **来电接听**：来电时设备无任何响铃或通知，来电被静默丢弃
- **短信**：短信应用正常打开，点击发送按钮无反应；也无法接收短信

## v1.4：支持固件 4.3 及以后

固件 4.3.1 里，文石把电话、短信两个开关存进了系统设置（`Settings.Global` 里的 `onyx_telephony_calling_enabled`、`onyx_telephony_sms_enabled`），短信开关也开放成了 binder 接口（`ISms.enableTelephonySmsFeature`）。所以在这类固件上，本模块**不再替换任何系统文件**，每次开机做三件事：

1. 把这两个设置写成 `1`；
2. 用模块里的小程序 `booxtel.dex`，按方法名调用 `ITelecomService.enableTelephonyCallingFeature(true)` 和 `ISms.enableTelephonySmsFeature(true)`，不再写死事务码（换了固件，写死的事务码可能调到别的接口上）；
3. 默认拨号器还是文石自带的 `org.codeaurora.dialer` 时，改成 `com.google.android.dialer`，放行来电；你自己选的拨号器不动。

4.1.1 的 `telephony-common.jar` 补丁在 4.3.1 上不起作用（4.3.1 的调用方改走 `isSmsEnabled(Context)`），挂上去反而有开不了机的风险。v1.4 安装时自动判断用哪种做法：

| 固件 | 做法 |
|------|------|
| 有上述两个设置的固件（4.3.1 实测） | 写设置 + 调用开关，不替换系统文件 |
| P6 Pro 4.1.1（`2025-12-27_10-26_4.1.1-rel_1227_da97faa71`） | 同 v1.3：替换 `telephony-common.jar` |
| 其他 | 拒绝安装，不改任何东西 |

在 4.1.1 上装着本模块升级系统时，新系统第一次开机，模块会在 Magisk 挂载之前停止挂载旧的 jar，然后按新固件的方式处理。4.2 固件没有测试过。

下面「原因分析」「修复方式」两节写的是 4.1.1 的情况。

## 原因分析

通过逆向分析 Boox 固件中的 `Telecom.apk` 和 `telephony-common.jar` 的 DEX 字节码，发现了三处独立的拦截机制：

### 拨出电话拦截

位于 `/system/priv-app/Telecom/Telecom.apk` 中的 `TelecomServiceImpl`：

- 初始化时将 `mEnableCallingFeature`（AtomicBoolean）硬编码为 `false`
- 拨号时 `placeCall()` 调用 `isCallsEnabled()` 检查该标志，为 `false` 则静默丢弃呼叫
- 日志输出：`placeCall Disable , callsEnabled false`
- 但同时暴露了 binder 方法 `enableTelephonyCallingFeature(boolean)`（事务码 60），可以远程设置该标志

### 来电拦截

同样位于 `TelecomServiceImpl` 中，`addNewIncomingCall()` 方法包含**双重拦截**：

1. 首先检查 `isCallsEnabled()`（与拨出电话相同的标志）
2. 即使 `callsEnabled` 为 `true`，还会检查 `isDefaultDialerPackage()`——如果当前默认拨号器是 Boox 内置的 `org.codeaurora.dialer`，则**静默丢弃来电**

这意味着即使通过 `service call telecom 60 i32 1` 启用了电话功能，来电仍然会被第二道检查拦截。日志输出：

```
addNewIncomingCall Disable , callsEnabled true
```

注意 `callsEnabled true` 已经为真，但来电仍被拦截。逆向分析确认了拦截逻辑（DEX 偏移 `0x5ee04`）：

```
0007: if-eqz v0, +194      // callsEnabled == false → 拦截
000f: if-eqz v2, +4        // isDefaultDialerPackage == false → 放行
0011: goto/16 +184          // isDefaultDialerPackage == true → 拦截！
```

### 短信拦截

位于 `/system/framework/telephony-common.jar` 中的 `SmsController` 和 `SmsFeatureController`：

- `SmsFeatureController` 维护 `mEnableSmsFeature`（AtomicBoolean），默认为 `false`
- `SmsController.isSmsEnabled()` 委托给 `SmsFeatureController.getInstance().isSmsEnabled()`
- 发送短信时 `sendTextForSubscriberWithOptions()` 检查 `isSmsEnabled()`，为 `false` 则拦截
- 接收短信时 `onSmsReceived()` 同样检查该标志，导致**收发都被拦截**
- 日志输出：`sendTextForSubscriberWithOptions() Sms Disable, smsEnabled false`
- 与电话不同，`enableTelephonySmsFeature()` 方法**未暴露**在任何 binder 接口上，无法通过 `service call` 启用

## 修复方式

本模块采用三种策略分别解决拨出电话、来电接听和短信问题：

### 拨出电话修复（运行时）

通过 `service.sh` 在每次开机时执行：

```bash
service call telecom 60 i32 1
```

这会调用 `enableTelephonyCallingFeature(true)`，将 `mEnableCallingFeature` 设为 `true`，解除拨出电话拦截。

### 来电接听修复（运行时）

通过 `service.sh` 在每次开机时执行：

```bash
telecom set-default-dialer com.google.android.dialer
```

将默认拨号器从 Boox 内置的 `org.codeaurora.dialer` 切换为 `com.google.android.dialer`，绕过 `addNewIncomingCall` 中的第二道拦截。

> **注意**：`com.google.android.dialer` 不需要实际安装在设备上。该命令只是改变系统的默认拨号器设置值——`isDefaultDialerPackage()` 检查的是当前默认拨号器是否为 `org.codeaurora.dialer`，切换后该检查返回 `false`，来电即被放行。

### 短信修复（DEX 补丁）

由于启用方法未暴露在 binder 接口上，采用 DEX 字节码补丁方式修改 `telephony-common.jar`：

将 `SmsFeatureController.isSmsEnabled()` 方法修改为永远返回 `true`：

```
偏移:    0x115154
修补前:  54 00 ba 0f 6e 10 85 57 00 00 0a 00 0f 00
         (iget-object + invoke-virtual AtomicBoolean.get() + move-result + return)
修补后:  12 10 0f 00 00 00 00 00 00 00 00 00 00 00
         (const/4 v0, 1 + return v0 + nop 填充)
```

修补后重新计算了 DEX 的 SHA-1 签名和 Adler32 校验和。

| 场景 | 修补前 | 修补后 |
|------|--------|--------|
| 普通短信收发 | 被拦截 ❌ | 正常工作 ✅ |
| AtomicBoolean 状态 | 被绕过，不再检查 | 被绕过，不再检查 |

## 前置条件

- Boox P6 Pro 已 Root（Magisk）
- Root 教程参考 [boox-p6pro-root](https://github.com/dynamicfire/boox-p6pro-root)

## 安装

从 [Releases](https://github.com/dynamicfire/boox-telecom-fix/releases) 下载 `boox-telecom-fix-v1.4.zip`。从旧版本升级直接安装即可，不用先卸载。

**方式一**：通过 Magisk App

1. 打开 Magisk → 模块 → 从本地安装
2. 选择 zip 文件
3. 重启

**方式二**：通过命令行

```bash
adb push boox-telecom-fix-v1.4.zip /sdcard/
adb shell su -c 'magisk --install-module /sdcard/boox-telecom-fix-v1.4.zip'
adb reboot
```

## 安装拨号器和短信应用

解锁后，你需要有可用的拨号器和短信应用才能正常使用电话和短信功能。

**选项 1：使用系统内置应用**

系统自带拨号器（`org.codeaurora.dialer`）和短信（`com.android.mms`）功能完整，只是被 Onyx Launcher 隐藏了。可以安装 [boox-shortcuts-fix](https://github.com/dynamicfire/boox-shortcuts-fix) 提供的快捷方式 APK 来访问它们——无需 Root，无需安装第三方应用。

**选项 2：安装第三方应用**

也可以安装第三方拨号器和短信应用：

- **拨号器**：[Google Phone](https://play.google.com/store/apps/details?id=com.google.android.dialer)、[Fossify Phone](https://f-droid.org/packages/org.fossify.phone/)
- **短信**：[Google Messages](https://play.google.com/store/apps/details?id=com.google.android.apps.messaging)、[Fossify SMS Messenger](https://f-droid.org/packages/org.fossify.messages/)

安装后需要在系统设置中将其设为默认应用。

## 验证

重启后检查日志：

```bash
adb shell su -c 'cat /data/local/tmp/telecom-fix.log'
```

测试电话：

```bash
adb shell am start -a android.intent.action.CALL -d tel:10010
```

测试短信：打开短信应用，向 10010 发送任意内容，确认发送成功并能收到回复。

## 手动使用（不安装模块）

**固件 4.3 及以后**：

```bash
# 两个开关（写进系统设置）
adb shell su -c 'settings put global onyx_telephony_calling_enabled 1'
adb shell su -c 'settings put global onyx_telephony_sms_enabled 1'
# 立即生效：4.3.1 上 telecom 的事务码是 60，isms 是 33；其他固件请先核对
adb shell su -c 'service call telecom 60 i32 1'
adb shell su -c 'service call isms 33 i32 1'
# 启用来电接听
adb shell su -c 'telecom set-default-dialer com.google.android.dialer'
```

**固件 4.1.1**：电话功能可以临时启用（重启后失效）：

```bash
# 启用拨出电话
adb shell su -c 'service call telecom 60 i32 1'
# 启用来电接听
adb shell su -c 'telecom set-default-dialer com.google.android.dialer'
```

4.1.1 的短信功能无法通过命令行临时启用，必须使用本模块的 JAR 补丁。

## 卸载

通过 Magisk App 删除模块，或命令行：

```bash
adb shell su -c 'rm -rf /data/adb/modules/boox-telecom-fix'
adb reboot
```

## 兼容性

| 设备 | 固件 | 拨出电话 | 来电接听 | 短信 |
|------|------|----------|----------|------|
| Boox P6 Pro 小彩马 | 4.1.1 (SM7225) | ✅ | ✅ | ✅ |
| Boox P6 Pro 小彩马 | 4.3.1 (SM7225) | ✅ | ✅ | ✅ |

4.1.1 上短信的 DEX 补丁只对应上面那一个固件版本。其他设备或固件请先看[故障排除](#故障排除)部分。

## 故障排除

### 电话仍然无法拨打

检查日志。如果显示 `telecom service not found`，可能需要更多启动时间。编辑模块目录下的 `service.sh`（`/data/adb/modules/boox-telecom-fix/service.sh`），增加等待时间。

### 在其他设备上查找正确的事务码

v1.4 已经按方法名调用，不需要事务码。下面的办法只在你想不装模块、手动用 `service call` 时才用得上。如果事务码 60 在你的设备上无效：

```bash
adb shell su

logcat -s TelecomFramework 2>/dev/null | grep -i "enableTelephony\|callsEnabled" &

for i in $(seq 55 80); do
    echo "--- code $i ---"
    service call telecom $i i32 1
done

# 测试拨号
am start -a android.intent.action.CALL -d tel:10010
```

### 短信仍然无法收发

确认模块已正确安装并且 `telephony-common.jar` 被替换：

```bash
adb shell su -c 'ls -la /data/adb/modules/boox-telecom-fix/system/framework/'
```

如果文件存在但仍不工作，可能存在 oat 预编译缓存：

```bash
adb shell su -c 'ls /system/framework/oat/*/telephony-common.*'
```

若存在 oat 文件，需要在模块中添加对应的空文件覆盖。

## 与其他模块的兼容性

本模块与 [boox-ams-fix](https://github.com/dynamicfire/boox-ams-fix) 完全兼容，可以同时安装：

- **boox-ams-fix**：修补本机的 `services.jar`（修复 Magisk App 卡在启动画面）
- **boox-telecom-fix**：4.3 及以后只改设置、调用开关，不替换文件；4.1.1 上替换 `telephony-common.jar`（解除短信拦截）。两种情况都由 `service.sh` 解除电话拦截和来电拦截

## 注意事项

- 本模块的 JAR 补丁只对应 P6 Pro 固件 4.1.1 的 `telephony-common.jar`，安装程序只在这个固件上使用它
- 系统更新后不用重装：模块会自动停止挂载旧 jar，改用新固件自己的开关（新固件没有这两个开关时，电话仍会打开，短信不会）
- 卸载后，两个设置仍保持为 `1`。想恢复默认：`settings delete global onyx_telephony_calling_enabled` 和 `settings delete global onyx_telephony_sms_enabled`，然后重启
- 如果文石后续更新固件修复了此问题，应卸载本模块

## 相关项目

- [boox-p6pro-root](https://github.com/dynamicfire/boox-p6pro-root) — P6 Pro 小彩马完整 Root 指南（包含 EDL 解锁 Bootloader、OTA 升级保留 Root）
- [boox-ams-fix](https://github.com/dynamicfire/boox-ams-fix) — 修复 Boox 4.1 及以后固件上 Magisk App 卡在启动画面

---

# English

## Problem

The Boox P6 Pro has full telephony hardware and a SIM card slot, but calling and SMS are disabled at the software level. The SIM card works for cellular data, but you cannot make/receive calls or send/receive text messages.

Notably, Boox briefly enabled calling and SMS in the firmware released on December 22, 2025, but quickly re-disabled these features in subsequent firmware updates. This module bypasses that restriction and restores calling and SMS on newer firmware version.

Symptoms:

- **Outgoing calls**: Dialer UI works, but pressing call silently fails with no feedback
- **Incoming calls**: Device shows no ringing or notification when called; incoming calls are silently dropped
- **SMS**: Messaging app opens normally, but the send button does nothing; incoming SMS is also blocked

## v1.4: firmware 4.3 and later

In firmware 4.3.1, Boox keeps both the calling and SMS switches in system settings (`onyx_telephony_calling_enabled` and `onyx_telephony_sms_enabled` in `Settings.Global`), and the SMS switch is now exposed on binder too (`ISms.enableTelephonySmsFeature`). On such firmware the module **no longer replaces any system file**. On every boot it:

1. sets both settings to `1`;
2. calls `ITelecomService.enableTelephonyCallingFeature(true)` and `ISms.enableTelephonySmsFeature(true)` by method name through a small helper, `booxtel.dex`, instead of hard-coded transaction codes (on another firmware a hard-coded code may hit a different method);
3. switches the default dialer to `com.google.android.dialer` only while it is still Boox's own `org.codeaurora.dialer`, so incoming calls get through; a dialer you picked is left alone.

The 4.1.1 `telephony-common.jar` patch has no effect on 4.3.1 (callers there use `isSmsEnabled(Context)`), and mounting it risks a boot failure. v1.4 decides at install time:

| Firmware | What the module does |
|----------|----------------------|
| Has the two settings above (tested on 4.3.1) | Settings + switch calls, no system file replaced |
| P6 Pro 4.1.1 (`2025-12-27_10-26_4.1.1-rel_1227_da97faa71`) | As in v1.3: replaces `telephony-common.jar` |
| Anything else | Refuses to install, changes nothing |

If you update the system while the module is installed in 4.1.1 mode, the first boot of the new system stops mounting the old jar before Magisk mounts modules, then handles the new firmware as above. Firmware 4.2 is untested.

The "Root Cause" and "The Fix" sections below describe firmware 4.1.1.

## Root Cause

Reverse engineering of the DEX bytecode in `Telecom.apk` and `telephony-common.jar` revealed three independent blocking mechanisms:

### Outgoing Call Blocking

In `TelecomServiceImpl` inside `/system/priv-app/Telecom/Telecom.apk`:

- `mEnableCallingFeature` (AtomicBoolean) is hardcoded to `false` on initialization
- `placeCall()` checks `isCallsEnabled()` and silently drops the call if the flag is false
- Log: `placeCall Disable , callsEnabled false`
- A binder method `enableTelephonyCallingFeature(boolean)` (transaction code 60) is exposed but never called with `true`

### Incoming Call Blocking

Also in `TelecomServiceImpl`, the `addNewIncomingCall()` method has a **dual gate**:

1. First checks `isCallsEnabled()` (same flag as outgoing calls)
2. Even if `callsEnabled` is `true`, it also checks `isDefaultDialerPackage()` — if the current default dialer is Boox's built-in `org.codeaurora.dialer`, incoming calls are **silently dropped**

This means even after enabling calling via `service call telecom 60 i32 1`, incoming calls are still blocked by the second check. Log output:

```
addNewIncomingCall Disable , callsEnabled true
```

Note that `callsEnabled true` is already set, but incoming calls are still blocked. Reverse engineering confirmed the blocking logic (DEX offset `0x5ee04`):

```
0007: if-eqz v0, +194      // callsEnabled == false → block
000f: if-eqz v2, +4        // isDefaultDialerPackage == false → allow
0011: goto/16 +184          // isDefaultDialerPackage == true → block!
```

### SMS Blocking

In `SmsController` and `SmsFeatureController` inside `/system/framework/telephony-common.jar`:

- `SmsFeatureController` maintains `mEnableSmsFeature` (AtomicBoolean), defaults to `false`
- `SmsController.isSmsEnabled()` delegates to `SmsFeatureController.getInstance().isSmsEnabled()`
- `sendTextForSubscriberWithOptions()` checks `isSmsEnabled()` — blocked if false
- `onSmsReceived()` also checks the same flag — **both sending and receiving are blocked**
- Log: `sendTextForSubscriberWithOptions() Sms Disable, smsEnabled false`
- Unlike calling, `enableTelephonySmsFeature()` is **not exposed** on any binder interface, so `service call` cannot enable it

## The Fix

This module uses three different strategies:

### Outgoing Call Fix (Runtime)

`service.sh` runs on every boot:

```bash
service call telecom 60 i32 1
```

This invokes `enableTelephonyCallingFeature(true)`, setting `mEnableCallingFeature` to `true`.

### Incoming Call Fix (Runtime)

`service.sh` also runs on every boot:

```bash
telecom set-default-dialer com.google.android.dialer
```

This switches the default dialer from Boox's built-in `org.codeaurora.dialer` to `com.google.android.dialer`, bypassing the second gate in `addNewIncomingCall`.

> **Note**: `com.google.android.dialer` does not need to be actually installed on the device. The command only changes the system's default dialer setting — `isDefaultDialerPackage()` checks whether the current default dialer is `org.codeaurora.dialer`, and after the switch it returns `false`, allowing incoming calls through.

### SMS Fix (DEX Patch)

Since the enable method is not exposed via binder, the module patches `telephony-common.jar` directly:

`SmsFeatureController.isSmsEnabled()` is modified to always return `true`:

```
Offset:  0x115154
Before:  54 00 ba 0f 6e 10 85 57 00 00 0a 00 0f 00
         (iget-object + invoke-virtual AtomicBoolean.get() + move-result + return)
After:   12 10 0f 00 00 00 00 00 00 00 00 00 00 00
         (const/4 v0, 1 + return v0 + nop padding)
```

DEX SHA-1 signature and Adler32 checksum were recalculated after patching.

| Scenario | Before Patch | After Patch |
|----------|-------------|-------------|
| SMS send/receive | Blocked ❌ | Works ✅ |
| AtomicBoolean state | Bypassed, no longer checked | Bypassed, no longer checked |

## Prerequisites

- Boox P6 Pro with root access (Magisk)
- For rooting instructions, see [boox-p6pro-root](https://github.com/dynamicfire/boox-p6pro-root)

## Installation

Download `boox-telecom-fix-v1.4.zip` from the [Releases](https://github.com/dynamicfire/boox-telecom-fix/releases) page. To upgrade from an older version, just install it; no need to remove the old one first.

**Option 1**: Via Magisk App

1. Open Magisk → Modules → Install from storage
2. Select the zip file
3. Reboot

**Option 2**: Via command line

```bash
adb push boox-telecom-fix-v1.4.zip /sdcard/
adb shell su -c 'magisk --install-module /sdcard/boox-telecom-fix-v1.4.zip'
adb reboot
```

## Install Dialer and SMS Apps

After unlocking, you need a working dialer and SMS app to actually use calling and messaging.

**Option 1: Use Built-in System Apps**

The system dialer (`org.codeaurora.dialer`) and messaging app (`com.android.mms`) are fully functional — they're just hidden from Onyx Launcher. You can install the shortcut APKs from [boox-shortcuts-fix](https://github.com/dynamicfire/boox-shortcuts-fix) to access them — no root required, no third-party apps needed.

**Option 2: Install Third-Party Apps**

Alternatively, install third-party dialer and SMS apps:

- **Dialer**: [Google Phone](https://play.google.com/store/apps/details?id=com.google.android.dialer), [Fossify Phone](https://f-droid.org/packages/org.fossify.phone/)
- **SMS**: [Google Messages](https://play.google.com/store/apps/details?id=com.google.android.apps.messaging), [Fossify SMS Messenger](https://f-droid.org/packages/org.fossify.messages/)

After installation, set them as default apps in system settings.

## Verification

After reboot, check the log:

```bash
adb shell su -c 'cat /data/local/tmp/telecom-fix.log'
```

Test calling:

```bash
adb shell am start -a android.intent.action.CALL -d tel:10010
```

Test SMS: Open the messaging app, send any text to 10010, and confirm you can both send and receive.

## Manual Usage (Without Module)

**Firmware 4.3 and later**:

```bash
# Both switches (stored in system settings)
adb shell su -c 'settings put global onyx_telephony_calling_enabled 1'
adb shell su -c 'settings put global onyx_telephony_sms_enabled 1'
# Take effect now: on 4.3.1 the telecom code is 60 and the isms code is 33; check them on other firmware
adb shell su -c 'service call telecom 60 i32 1'
adb shell su -c 'service call isms 33 i32 1'
# Enable incoming calls
adb shell su -c 'telecom set-default-dialer com.google.android.dialer'
```

**Firmware 4.1.1**: calling can be temporarily enabled (resets on reboot):

```bash
# Enable outgoing calls
adb shell su -c 'service call telecom 60 i32 1'
# Enable incoming calls
adb shell su -c 'telecom set-default-dialer com.google.android.dialer'
```

On 4.1.1, SMS cannot be temporarily enabled via command line — the JAR patch in this module is required.

## Uninstall

Remove through Magisk App, or via command line:

```bash
adb shell su -c 'rm -rf /data/adb/modules/boox-telecom-fix'
adb reboot
```

## Compatibility

| Device | Firmware | Outgoing Calls | Incoming Calls | SMS |
|--------|----------|----------------|----------------|-----|
| Boox P6 Pro | 4.1.1 (SM7225) | ✅ | ✅ | ✅ |
| Boox P6 Pro | 4.3.1 (SM7225) | ✅ | ✅ | ✅ |

On 4.1.1 the SMS DEX patch matches only the firmware build named above. For other devices or firmware, see [Troubleshooting](#troubleshooting).

## Troubleshooting

### Calling still doesn't work

Check the log. If it shows `telecom service not found`, the service may need more startup time. Edit `service.sh` in the module directory (`/data/adb/modules/boox-telecom-fix/service.sh`) and increase the wait delay.

### Finding the correct transaction code on other devices

v1.4 calls the switches by method name and needs no transaction code. This is only useful if you want to use `service call` by hand without the module.

If code 60 doesn't work on your device:

```bash
adb shell su

logcat -s TelecomFramework 2>/dev/null | grep -i "enableTelephony\|callsEnabled" &

for i in $(seq 55 80); do
    echo "--- code $i ---"
    service call telecom $i i32 1
done

# Test calling
am start -a android.intent.action.CALL -d tel:10010
```

### SMS still doesn't work

Verify the module is installed and `telephony-common.jar` is replaced:

```bash
adb shell su -c 'ls -la /data/adb/modules/boox-telecom-fix/system/framework/'
```

If the file exists but SMS still fails, check for precompiled oat cache:

```bash
adb shell su -c 'ls /system/framework/oat/*/telephony-common.*'
```

If oat files exist, empty override files need to be added to the module.

## Compatibility with Other Modules

This module is fully compatible with [boox-ams-fix](https://github.com/dynamicfire/boox-ams-fix):

- **boox-ams-fix**: Patches the device's own `services.jar` (fixes the Magisk app stuck at its splash screen)
- **boox-telecom-fix**: On 4.3 and later only sets the switches, no file replaced; on 4.1.1 replaces `telephony-common.jar` (unlocks SMS). In both cases `service.sh` unlocks outgoing and incoming calls

They replace different system files and do not interfere with each other.

## Notes

- The JAR patch matches `telephony-common.jar` from P6 Pro firmware 4.1.1 only; the installer uses it on that firmware only
- No reinstall is needed after a system update: the module stops mounting the old jar and uses the new firmware's own switches (if the new firmware lacks them, calling is still enabled but SMS is not)
- After uninstalling, both settings stay at `1`. To restore the defaults: `settings delete global onyx_telephony_calling_enabled` and `settings delete global onyx_telephony_sms_enabled`, then reboot
- If Boox fixes this in a future firmware update, uninstall this module

## Related Projects

- [boox-p6pro-root](https://github.com/dynamicfire/boox-p6pro-root) — Full root guide for P6 Pro (EDL bootloader unlock, keeping root across OTA updates)
- [boox-ams-fix](https://github.com/dynamicfire/boox-ams-fix) — Fix the Magisk app stuck at its splash screen on Boox firmware 4.1 and later

## Module Info

```
id=boox-telecom-fix
name=Boox P6 Pro Telecom Fix (Call + SMS)
version=v1.4
author=玄昼
```

On 4.1.1 the module uses Magisk's systemless overlay to replace `/system/framework/telephony-common.jar` without modifying the actual system partition. On 4.3 and later it replaces nothing. Safe to uninstall at any time.

## License

MIT
