<div align="center">

<img src="docs/images/logo.png" width="128" alt="Clasp 图标">

# Clasp

**剪贴板历史、截图、贴图和录屏，收进 Mac 菜单栏里的一枚回形针。**

[![Release](https://img.shields.io/github/v/release/winbeau/clasp?color=2F7BF6&label=release)](https://github.com/winbeau/clasp/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/winbeau/clasp/total?color=30B0C7)](https://github.com/winbeau/clasp/releases)
[![macOS](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white)](#安装)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](Package.swift)
[![License: MIT](https://img.shields.io/github/license/winbeau/clasp?color=A78BFA)](LICENSE)

**[官网与可交互演示](https://winbeau.github.io/clasp/)** · [English](README.md) · 简体中文

<img src="docs/images/demo-shot.zh-CN.png" width="880" alt="Clasp 演示：框选一块区域，识别出其中每一行文字，工具条上可以贴图、保存、复制">

<sub>这里的图来自<a href="https://winbeau.github.io/clasp/">可交互演示页</a>，是用 HTML 按应用的交互复刻的，内容全是编的，不是真实桌面的截图。</sub>

</div>

## 能做什么

| | |
|---|---|
| **剪贴板历史** | 文本和图片，可搜索，存在本机磁盘上。复制的文件不记录；密码管理器标记为隐藏或临时的内容会跳过。 |
| **智能框选截图** | <kbd>⌘</kbd><kbd>1</kbd> 先冻结所有屏幕。选区自动吸附鼠标下的窗口或界面元素，滚轮切换层级，也可以自己拖一个矩形。 |
| **贴到桌面** | <kbd>⌘</kbd><kbd>T</kbd> 把选区原地浮在所有窗口之上，并立刻识别其中的文字：鼠标移到字上就能像普通文本一样拖选。拖其他位置是移动贴图，滚轮或双指缩放，可调不透明度，双击关闭。 |
| **本机文字识别** | 系统 Vision 框架，离线，中英文。贴图上自动识别；框选时按 <kbd>⌘</kbd><kbd>E</kbd> 把识别出的每一行标出来。按字符选择，<kbd>⌘</kbd><kbd>C</kbd> 复制。 |
| **框选录屏** | <kbd>⌘</kbd><kbd>2</kbd> 把选中的区域录成 H.264 MP4，30 或 60 帧，可选录系统声音。 |
| **设置** | <kbd>⌘</kbd><kbd>,</kbd>：全局快捷键都能改，还有保存位置、图片格式、帧率和历史条数。 |

<table>
<tr>
<td><img src="docs/images/demo-history.zh-CN.png" alt="剪贴板历史面板，里面有文本和图片记录"></td>
<td><img src="docs/images/demo-record.zh-CN.png" alt="选中一个窗口准备录屏"></td>
</tr>
</table>

## 安装

从 [最新 Release](https://github.com/winbeau/clasp/releases/latest) 下载 **Clasp-<版本>.dmg**，打开后把 **Clasp** 拖进「应用程序」，然后执行一次下面的命令。应用只做了 ad-hoc 签名，不清掉隔离标记的话，首次打开会被 macOS 拦下：

```bash
xattr -dr com.apple.quarantine "/Applications/Clasp.app"
```

不执行命令的话首次打开会被拦下，到「系统设置 › 隐私与安全性」里点「仍要打开」也可以。每个 Release 还附带同一个应用的 `.zip` 和 `SHA256SUMS`。需要 macOS 26 或更高版本，通用二进制（Apple 芯片和 Intel）。

Clasp 需要两项权限，都在「系统设置 › 隐私与安全性」里：

| 权限 | 用途 |
|---|---|
| **录屏与系统录音** | 截图和录屏 |
| **辅助功能** | 把选中的历史记录粘贴到当前应用；让选区吸附界面元素 |

只用剪贴板历史的话两项都不需要。`open "clasp://permissions"` 会向系统申请还没拿到的那几项，之后在列表里打开开关即可。截图和录屏默认存进「下载」，第一次保存时系统会问一次是否允许访问这个文件夹。

如果已经有别的剪贴板或截图工具占着 <kbd>⌘</kbd><kbd>1</kbd> / <kbd>⌘</kbd><kbd>2</kbd>，先退出它，或者在设置里改键；注册失败的快捷键，设置里会标出来。

## 快捷键

**全局**（都可以改）

| 按键 | 作用 |
|---|---|
| <kbd>⌘</kbd><kbd>1</kbd> | 框选截图 |
| <kbd>⌘</kbd><kbd>2</kbd> | 框选录屏；再按一次停止 |
| <kbd>⇧</kbd><kbd>⌘</kbd><kbd>V</kbd> | 剪贴板历史（左键点菜单栏的回形针也一样） |
| 未设置 | 把剪贴板里的内容贴到桌面 |

**框选之后**

| 按键 | 作用 |
|---|---|
| <kbd>↩</kbd> 或 <kbd>⌘</kbd><kbd>C</kbd> | 复制图片（录屏模式下 <kbd>↩</kbd> 是开始录制） |
| <kbd>⌘</kbd><kbd>T</kbd> | 贴到桌面 |
| <kbd>⌘</kbd><kbd>E</kbd> | 识别文字 |
| <kbd>⌘</kbd><kbd>S</kbd> | 保存到设置里指定的文件夹（默认 `~/Downloads`） |
| <kbd>⌘</kbd><kbd>A</kbd> | 选中整块屏幕；已识别文字时是全选文字 |
| 方向键、<kbd>⇧</kbd> + 方向键 | 把选区挪 1 点或 10 点 |
| 滚轮 | 切到更大或更小的元素 |
| <kbd>Esc</kbd> | 取消 |

**历史面板里**

| 按键 | 作用 |
|---|---|
| 直接打字 | 搜索 |
| <kbd>↑</kbd> <kbd>↓</kbd>、<kbd>Tab</kbd> | 上下移动 |
| <kbd>↩</kbd> | 粘贴到当前应用 |
| <kbd>⌘</kbd><kbd>T</kbd> | 把这条记录贴到桌面 |
| <kbd>⌘</kbd><kbd>P</kbd> | 置顶这条记录 |
| <kbd>⌘</kbd><kbd>⌫</kbd> | 删除 |

**贴图上**：在文字上拖动是选字，拖其他位置是移动；滚轮或双指缩放，<kbd>⌘</kbd><kbd>0</kbd> 恢复原大小；<kbd>⌘</kbd><kbd>C</kbd> 复制选中的文字（没选中时复制图片），<kbd>⌘</kbd><kbd>A</kbd> 全选文字，<kbd>⌘</kbd><kbd>E</kbd> 显示识别出文字的位置，<kbd>⌘</kbd><kbd>S</kbd> 保存；右键出菜单，双击或 <kbd>Esc</kbd> 关闭。

Clasp 还响应一组 URL，方便脚本和启动器调用：`clasp://screenshot`、`clasp://record`、`clasp://history`、`clasp://pin`、`clasp://settings`、`clasp://permissions`。

前两个带上 `rect`（单位是点，原点在主屏左上角，和 `screencapture -R` 一样）就跳过框选这一步：

```bash
open "clasp://screenshot?rect=100,100,800,500&do=save"   # do：save（默认）、copy 或 pin
open "clasp://record?rect=100,100,800,500&seconds=5"     # 不给 seconds 就一直录到手动停止
```

## 实现

Swift、AppKit 和 SwiftUI，界面用系统的液态玻璃材质。只用系统框架：没有第三方包，不用账号，不联网。

| 部分 | 依靠什么 |
|---|---|
| 剪贴板历史 | 轮询 `NSPasteboard.changeCount`；遵守 [nspasteboard.org](http://nspasteboard.org) 的隐藏、临时、自动生成标记；一个 JSON 索引加 PNG 文件，放在 `~/Library/Application Support/Clasp`。搜索是在缓存的小写字节上找子串 |
| 全局快捷键 | Carbon `RegisterEventHotKey`，不需要辅助功能权限 |
| 冻结屏幕 | ScreenCaptureKit 的 `SCScreenshotManager`，每块显示器一个无边框遮罩窗口 |
| 智能框选 | 先用 `CGWindowListCopyWindowInfo` 取窗口，再向该应用查询鼠标下的辅助功能元素 |
| 文字识别 | Vision 的 `VNRecognizeTextRequest`，精确级别，简体、繁体中文和英文。启动时在后台预热一次，因为新装的应用第一次用它时，系统要花 15 秒左右准备模型 |
| 录屏 | `SCStream` 裁到选区，由 `SCRecordingOutput` 写文件 |
| 贴图和面板 | 不激活应用的 `NSPanel`，原来的应用不会丢焦点 |
| 不卡界面 | 图片的编码、转码、哈希和写盘都在后台线程。复制截图时只向剪贴板登记格式，PNG 在后台编码，TIFF 等有程序来要才生成；历史索引的改动合并后再写盘 |

## 构建与运行

需要 macOS 26 和 Xcode 26 或更高版本（Swift 6.2 工具链）。

```bash
swift build && swift test        # 编译并跑单元测试
./scripts/install.sh             # 生成 Clasp.app，装进「应用程序」并打开
./scripts/install.sh --uninstall
./scripts/release.sh             # 生成 dist/Clasp-<版本>.dmg、.zip 和 SHA256SUMS
```

| 开关 | 作用 |
|---|---|
| `CONFIG=debug ./scripts/build-app.sh` | 只为本机架构做 debug 构建，不做通用 release 构建 |
| `CLASP_SIGN_ID="<签名身份>"` | 用固定的签名身份，不用 ad-hoc 签名 |
| `VERSION=0.2.0` | 覆盖 `VERSION` 文件里的版本号 |

ad-hoc 签名的应用每次重新构建后，macOS 都把它当成新程序，两项权限要重新勾选。用固定的签名身份可以避免。

## 目录

```
Sources/
  ClipboardKit/    历史存储和剪贴板监听，不含界面，有单元测试
  HotkeyKit/       全局快捷键，有单元测试
  Clasp/
    App/           入口、应用代理、偏好设置
    Clipboard/     历史面板和自动粘贴
    Capture/       冻结屏幕、遮罩、智能框选、工具条
    OCR/           文字识别和可选中的文字层
    Pin/           贴图
    Record/        框选录屏和它的控制条
    Settings/      ⌘, 设置窗口
    Support/       坐标换算、提示条、调试入口
Tests/             ClipboardKitTests、HotkeyKitTests
Resources/         Info.plist、AppIcon.icns
scripts/           build-app.sh · install.sh · release.sh · make-logo.swift
site/              落地页和可交互演示（由 .github/workflows/pages.yml 部署）
docs/images/       README 用到的图
```

## 路线图

还没做的：

- 截图标注（箭头、方框、马赛克）
- 滚动长截图
- 录屏导出 GIF、录麦克风
- Developer ID 签名和公证，省掉清隔离标记那一步

## 致谢与许可

Clasp 把作者菜单栏上的两个工具合成了一个：CopyClip 那样的回形针剪贴板管理器，以及 PixPin、Snipaste 的「框选 → 贴图 → 识字」流程。它没有使用这些软件的任何代码，和它们也没有关联。剪贴板的处理约定参考了 [Maccy](https://github.com/p0deje/Maccy)。

[MIT](LICENSE)
