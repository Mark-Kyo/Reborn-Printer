<p align="center">
  <img src="docs/Icon.png" width="94" alt="">
</p>

<h1 align="center">Reborn Printer · 老打印机助手</h1>

<p align="center">让单面打印机也能印双面。用 Mac 共享，手机扫码就能印。</p>

<p align="center">
  <a href="README.md"><strong>English</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/tag/v2.2">v2.2</a> &nbsp;·&nbsp; macOS 13+ &nbsp;·&nbsp;
  <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-universal-v2.2.zip"><img src="docs/download-universal-zh.svg" alt="下载 通用版" width="196"></a>
  &nbsp;
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-arm64-v2.2.zip"><img src="docs/download-arm64-zh.svg" alt="下载 Apple 芯片版" width="196"></a>
</p>

<p align="center"><sub>两版功能相同。通用版支持 Intel 和 Apple 芯片，Apple 芯片版体积更小。</sub></p>

<p align="center">
  <img src="docs/overview-zh.jpg" width="100%" alt="Mac 与手机网页并排显示同一份试印任务">
</p>

<p align="center">
  <a href="docs/copies-zh.png">Mac 打印设置</a> &nbsp;·&nbsp;
  <a href="docs/mobile-zh.png">手机网页</a> &nbsp;·&nbsp;
  <a href="docs/desktop-zh.png">电脑网页</a> &nbsp;·&nbsp;
  <a href="macOS/使用说明.md">完整使用说明</a>
</p>

## 先试一份，再印剩下的

拿[五页示例 PDF](macOS/源代码/Tests/Acceptance-5-pages.pdf) 试试图中的设置。排除第 2、4 页，选 **3 份**，勾选「先试印一份」。每份用两张纸，第 1、3 页印在同一张纸的正反面，第 5 页另起一张。

| 先试印 1 份 | 检查试印件，再印 2 份 |
| :--- | :--- |
| [![已选 3 份，显示试印 1 份按钮](docs/copies-zh.png)](docs/copies-zh.png) | [![试印任务已提交，显示继续打印剩余 2 份按钮](docs/proof-zh.png)](docs/proof-zh.png) |
| 点「试印 1 份」。等正面全部出纸，整叠放回后再印背面。[查看回纸示意](docs/reload-zh.png)。 | 取走试印件，检查页序、方向和颜色，确认后再点「继续打印剩余 2 份」。试印用 2 张，剩下两份用 4 张，合计 **6 张纸**。 |

每次可印 **1–99 份**。开启「逐份打印」时，每一份都从新纸正面开始。关闭后，同一张纸的副本会排在一起。拖入多个文件时，[试卷和答案可以一起排印](docs/stack-zh.png)，每个文件另起一张。

## 从哪里打印？

| 入口 | 适合的场景 | 操作 |
| :--- | :--- | :--- |
| **Mac** | 指定页码、批量打印、导出分轮 PDF | 拖入 PDF 或 Word 文档，用 <kbd>⌘</kbd> + <kbd>P</kbd> 打印当前一轮。 |
| **网页打印** | 手机、平板、电脑临时印一份 PDF | 在 Mac 开启「无线打印 → 网页打印」，同一局域网内扫码即可。每个 PDF 最多 32 MiB、300 页。 |
| **AirPrint** | 从 iPhone、iPad 或 Mac 的系统菜单打印 | 在 Mac 开启隔空打印，再选共享队列。支持 1–9 份。单面机需要手动双面时请用网页。 |

## 第一次使用

1. 确认 Mac 已能正常打印。下载[通用版](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-universal-v2.2.zip)或 [Apple 芯片版](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-arm64-v2.2.zip)，退出旧版后解压，把 **Reborn Printer 2.2.app** 放入「应用程序」。发布包使用临时签名，未经 Apple 公证。
2. 选好打印机。手动双面先用两张 A4 纸校准，每台打印机单独记忆。支持自动双面或彩色的设备会显示相应选项。
3. 直接打印使用 A4。单面或手动双面需要更换纸型、纸盒时，可从调节按钮打开系统打印窗口。助手已经排好份数，系统窗口请保持 **1 份、所有页、单面**。打开 DOC 或 DOCX 需要安装 Microsoft Word。

> [!IMPORTANT]
> 仅在可信局域网开启共享，并保持 Mac 唤醒。传输未加密，持有完整网页链接的人可以提交打印，AirPrint 无需配对。请勿公开二维码或链接。

<details>
<summary><strong>升级、暂存与回退</strong></summary>

2.2 首次运行会尝试复制 2.1 最近的校准和常用偏好，之后分别保存。旧版可以保留，切换前先退出当前版本。共享和登录启动需在新版重新打开。

网页选文件时会上传到 Mac 核对页数，试印和续打复用这次上传。Mac 内存最多暂存两个上传或续打项目，最长 30 分钟。待回纸的背面单独保留。关闭共享会清理会话。

</details>

<details>
<summary><strong>从源码构建与测试</strong></summary>

安装 Xcode Command Line Tools，在项目根目录运行以下命令。

```sh
cd macOS/源代码
./build.sh --test
./build.sh --universal
```

通用应用生成在 `macOS/Reborn Printer.app`。使用 Node.js 18 及以上版本可运行网页交互测试。另可运行 `./build.sh --layout` 和 `./build.sh --loopback` 检查 WebKit 布局和本机模拟队列。

[构建说明](docs/Development.md) · [验证记录](docs/验证记录.md) · [参与贡献](CONTRIBUTING.md)

</details>

---

[更新记录](CHANGELOG.md) · [源码包](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-Source-v2.2.zip) · [SHA-256 校验](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/SHA256SUMS.txt) · [第三方声明](THIRD_PARTY_NOTICES.md) · [MIT 许可](LICENSE)
