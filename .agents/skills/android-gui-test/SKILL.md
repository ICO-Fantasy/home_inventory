---
name: android-gui-test
description: 在 home_inventory 项目中使用 OPPO Find X8 Ultra 屏幕配置的 Android 模拟器运行 Flutter、检查 GUI、截图和调试。适用于用户要求预览或测试 Android 界面；不用于 NFC 或蓝牙真机验收。
---

# Android GUI 测试

在仓库根目录执行命令。优先使用已有 AVD `OPPO_Find_X8_Ultra`，不要使用平板替代手机界面验收，也不要因启动失败而删除或重建已有设备。

## 已建立的测试设备

以下为 2026-12-02 建立的本机配置，使用前重新检查可用性：

| 项目 | 配置 |
|---|---|
| AVD ID | `OPPO_Find_X8_Ultra` |
| 显示名称 | OPPO Find X8 Ultra |
| 系统镜像 | `system-images;android-35;google_apis;x86_64`，Android 15 / API 35 |
| 屏幕 | 竖屏，1440 × 3168，模拟器 density 510 |
| 运行资源 | 4 GB RAM，4 个虚拟 CPU 核心 |
| AVD 配置 | `$env:USERPROFILE\.android\avd\OPPO_Find_X8_Ultra.avd\config.ini` |

这是标准 Android 模拟器，按 OPPO 屏幕参数配置，不包含 ColorOS、真实芯片和真实 NFC/蓝牙硬件。510 是本机模拟密度设置，不代表已验证真实手机的逻辑密度、字体缩放或系统边距。

## 启动与运行

先检查，不重复启动正在运行的同一个 AVD：

```powershell
flutter emulators
flutter devices
```

从 `ANDROID_HOME`、`ANDROID_SDK_ROOT` 或 Android Studio 配置中确定 SDK；本机已验证路径为 `$env:LOCALAPPDATA\Android\sdk`。例如：

```powershell
$taskSdk = "$env:LOCALAPPDATA\Android\sdk"
$taskAdb = Join-Path $taskSdk 'platform-tools\adb.exe'
& $taskAdb devices -l
```

未启动时执行：

```powershell
flutter emulators --launch OPPO_Find_X8_Ultra
```

等待系统启动，再通过 `flutter devices` 或 `adb devices -l` 读取实际设备 ID。不要固定使用 `emulator-5554`，多模拟器运行时编号可能变化。对候选编号执行以下命令确认 AVD 名称与启动状态：

```powershell
$taskDevice = '<实际设备ID>'
& $taskAdb -s $taskDevice emu avd name
& $taskAdb -s $taskDevice shell getprop sys.boot_completed
& $taskAdb -s $taskDevice shell wm size
& $taskAdb -s $taskDevice shell wm density
```

启动完成应返回 `1`；出现 `offline` 时继续短时等待。首次启动可以较慢；约 3 分钟仍未完成时检查模拟器日志及 `emulator -accel-check`，不要无限重试或自动清除数据。

开发时使用：

```powershell
flutter pub get
flutter run -d $taskDevice
```

保留运行终端，`r` 热重载、`R` 热重启、`q` 退出。若代理工具后台启动模拟器，`Start-Process` 使用 `-WindowStyle Hidden` 隐藏辅助终端并将日志写入临时目录；模拟器本身需可供用户交互。

## 检查页面与截图

按实际修改范围验证：四个菜单“家、仓库、物品、设置”切换，家庭名称与累计出入库次数显示，仓库和物品表单，键盘弹出、滚动及文字裁切。具体已实现能力以当前源码为准，不以旧截图判断。

截图先保存到设备，再拉取文件，避免 Windows PowerShell 文本重定向损坏 PNG：

```powershell
$taskScreenshot = Join-Path $env:TEMP 'home_inventory_android_preview.png'
& $taskAdb -s $taskDevice shell screencap -p /sdcard/home_inventory_preview.png
& $taskAdb -s $taskDevice pull /sdcard/home_inventory_preview.png $taskScreenshot
& $taskAdb -s $taskDevice shell rm /sdcard/home_inventory_preview.png
```

使用图像查看工具打开 `$taskScreenshot`，检查页面实际呈现。截图和模拟器日志保存在临时目录，不写入仓库。

若仅需安装构建产物，不需要热重载，可执行：

```powershell
flutter build apk --debug
& $taskAdb -s $taskDevice install -r build/app/outputs/flutter-apk/app-debug.apk
```

安装成功不等于画面验证通过；还需打开应用。启动组件的 application ID / Activity 从当前 Android 配置确认，不把模板包名当成永久设置。

## 环境问题与验证边界

- AVD 不存在时，先报告实际设备清单；按任务需要恢复设备。系统镜像和 AVD 存放在用户 SDK/AVD 目录，不纳入 Git。
- SDK 命令找不到 Java 时，本机可为当前进程设置 `$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'`；先检查路径存在，不修改全局环境变量。
- SDK CLI 曾未正确使用系统代理；需要安装镜像且下载停滞时，确认当前代理后传入 SDK CLI 的代理参数，不将某个端口当成通用配置。手动下载时必须使用官方地址并核对官方元数据的校验值。
- `flutter doctor` 若提示 SDK 许可缺失，将具体提示告知用户，交由用户处理许可，不自动批量接受。
- 代码修改后按范围运行 `flutter analyze`、`flutter test`；需要验证 Android 构建时再运行 `flutter build apk --debug`。
- 分别报告静态检查、Widget 测试、APK 构建、模拟器画面和真机验证结果；NFC、蓝牙互传和 ColorOS 行为仍需真实 Android 设备验证。
