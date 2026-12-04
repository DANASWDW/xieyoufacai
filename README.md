# Annan 雪夜桌面 / Annan WinterDesk 0.2.0

原生 Swift + AppKit 菜单栏应用。雪花只在屏幕顶部、应用已有的小方格内落下。不创建桌面覆盖层，不画到其他应用窗口，不遮挡时钟、电量、Wi-Fi 等系统图标，也不会让原有项目为动画腾出额外空间。

## 功能

- 点击菜单栏雪花区域可暂停或恢复飘雪、切换三种雪量。macOS 自动处理浅色和深色菜单栏。
- 三张原创雪夜壁纸，手动设置。若后来手动换过壁纸，应用不会覆盖；系统动态壁纸的全部状态不一定可恢复。
- 圣诞日历、倒数和原创循环音乐依然从菜单打开，不会自行播放。
- 不读取窗口内容、键盘输入或文件，不联网，不需要屏幕录制权限。不自动改变壁纸。

现有离线 HTML 是旧版桌面氛围演示，只在浏览器里运行，不代表当前原生菜单栏的雪花位置。

## 构建 Mac 应用

使用装有 Xcode Command Line Tools 的 macOS 13+（Apple Silicon 或 Intel）。在 Finder 双击「构建Mac应用.command」，或在本项目目录运行 `./build-mac.sh`。编译结果是 `dist/AnnanWinterDesk.app`，双击即可启动，功能从右上角雪花菜单进入。构建脚本不覆盖已有 .app、不安装系统软件、不打开终端之外的网络连接，也不关闭 Gatekeeper。

脚本做的是本机临时签名，不是开发者签名和苹果公证。若要公开发布给他人直接安装，建议在真正的 Mac 上完成实测，然后以发布者的 Developer ID 签名、公证再上架。不要要求下载者关闭系统安全保护。仓库包含 macOS GitHub Actions 构建与下载产物流程。发行版如标注“未公证”，表示其他 Mac 的系统安全检查可能拒绝首次启动。也可以在自己的 Mac 上免费从源码构建，无须关闭系统安全保护。

## 署名与免费使用

`Copyright (c) 2026 Annan`。代码、构建脚本、说明及本包原创画作和合成音频按 MIT 提供，允许免费下载、使用、修改和再分发，保留版权与许可声明。属于独立实现，未复制 SnowTale 或 Deck the Desktop 的代码、图像或音乐，也不代表二者的官方版本。

## 目录

- `App/` 原生 Swift 源码。
- `Art/` 原创 SVG/JPG、音频及生成脚本。
- `Preview/` 离线页面模板、构建器、浏览器逻辑。
- `Tests/` 浏览器模型单测及可在 macOS 构建环境运行的原生日期测试。

本包的浏览器逻辑可用 `node --test Tests/core.test.cjs` 验证。预览用 `python3 Preview/build.py` 从仓库内 JPEG 重新生成。

在已登录 macOS 图形桌面的环境，可运行
`dist/AnnanWinterDesk.app/Contents/MacOS/AnnanWinterDesk --desktop-smoke-test`。
此测试验证菜单栏图标会更新、暂停与恢复有效、没有创建桌面覆盖层，并检查壁纸和音频资源。不修改系统壁纸和首选项。
