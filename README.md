# 家庭库存 Home Inventory

面向 Android 的 Flutter 家庭库存应用，一个 NFC 标签代表一件独立物品，仓库可选绑定 NFC 标签。

支持规划中的两种登记流程：

- 扫描物品 → 选择出库或入库 → 选择已有仓库 → 确认登记。
- 扫描仓库 → 选择出库或入库 → 扫描物品 → 确认登记。

本地优先，规划支持远端、局域网、手机之间的网络及蓝牙同步。双方 `homeID` 一致即可交换数据，最后更新时间较新的版本默认生效，并保存更新历史和冲突。

## 当前状态

已初始化 Android 工程、中文说明首页、静态检查和 Widget 测试。数据库、NFC、同步和蓝牙尚未实现。详细任务与验收标准见 [开发计划](docs/development-plan.md)，环境检查结果见 [初始化验证](docs/initial-validation.md)。

## 开发

初始化环境：Flutter 3.44.8 stable / Dart 3.12.2。安装 Android SDK，并按提示手动接受所需许可：

```sh
flutter doctor -v
flutter doctor --android-licenses
flutter pub get
flutter analyze
flutter test
flutter run -d <android-device-id>
flutter build apk --debug
```

使用 `flutter devices` 查看设备 ID。NFC 和蓝牙必须在真实 Android 设备上验收。

## 代码组织

```text
lib/
  main.dart                         # 启动入口
  app.dart                          # 应用与主题
  features/inventory/presentation/  # 库存首页
test/                               # 自动化测试
docs/                               # 开发计划与验证记录
android/                            # Android 宿主
```

数据库、同步协议、设备接入按阶段引入；不在初始化阶段创建空实现。Android application ID 暂为 Flutter 模板值 `com.example.home_inventory`，正式分发前需确定应用标识及签名。
