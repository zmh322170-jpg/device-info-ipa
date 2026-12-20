# 设备信息

一个简单的 iOS 设备信息 App，SwiftUI 编写，中文界面，一页看全：

- 设备名称、型号、型号标识、系统版本、朝向
- 电池电量（顶部电量环）、充电状态、低电量模式
- 网络：连接类型、Wi-Fi/蜂窝 IP、运营商、蜂窝制式（4G/5G）
- 总存储 / 可用 / 已用空间与使用率进度条
- 屏幕分辨率、逻辑尺寸、缩放倍率、最高刷新率、亮度、深浅色模式
- 内存总量与可用内存估算、CPU 核心数、热状态
- 运行时长、语言/地区、时区、辅助功能状态
- 一键复制全部信息

支持下拉刷新和按钮刷新，网络状态变化会自动更新。最低 iOS 17，Bundle ID 为 `com.muse.deviceinfo`。当前版本 1.1。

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
