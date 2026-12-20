# 设备信息

一个简单的 iOS 设备信息 App，SwiftUI 编写，中文界面，一页看全：

- 设备名称、型号、型号标识、系统版本
- 电池电量与充电状态
- 总存储 / 可用 / 已用空间
- 屏幕分辨率、逻辑尺寸、缩放倍率、最高刷新率
- 内存总量、CPU 核心数
- 设备运行时长

支持下拉刷新和右上角按钮刷新。最低 iOS 17，Bundle ID 为 `com.muse.deviceinfo`。

## 编译（GitHub Actions）

推送到 GitHub 后，`.github/workflows/build.yml` 会在云端 Mac 上自动编译：

1. 安装 XcodeGen 并根据 `project.yml` 生成 Xcode 工程
2. `xcodebuild` 以 Release 配置编译（不签名）
3. 把 `.app` 打包成 `DeviceInfo.ipa` 并上传为构建产物（Artifacts）

在仓库的 Actions 页面下载 `DeviceInfo-IPA` 产物，解压得到未签名 IPA，用自己的证书签名后即可安装。

## 本地编译

需要 Mac + Xcode：

```bash
brew install xcodegen
xcodegen generate
open DeviceInfo.xcodeproj
```
