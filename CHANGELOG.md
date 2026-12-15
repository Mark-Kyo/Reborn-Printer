# Reborn Printer 2.2

2026-12-15 · macOS · Build 27

- Mac 和网页新增 1–99 份、逐份或按张重复、先试印一份及剩余份数确认。按纸张配对，奇数页和跨文件边界另起新纸。
- Mac 本地可直接选打印机、单面、手动双面、自动双面、颜色与翻边方式。保留单面及手动双面的系统打印窗口选项。
- 增加奇数页、偶数页、单页、指定页到末页和排除页码。按队列保存手动双面校准。退出前检查未完成的任务。
- 网页上传一次后复用临时文件引用。自动双面不再显示手动走纸占位点提示。试印确认后只提交剩余份数。
- 应用独立存储设置。首次运行复制兼容偏好，保留旧版。AirPrint 继续使用系统打印选项。Windows 不在本次构建内。

## English

- Choose 1–99 copies, collate by set or repeat each sheet, and check a test copy before submitting the balance.
- Select a printer, ink mode and one-sided, manual or automatic duplex on Mac. Use quick page filters on Mac and Web Print.
- Store calibration per queue, protect pending work on exit and reuse a single PDF upload for Web Print.
- Keep preferences separate from earlier versions. This build covers macOS and its bundled Web Print page.

# Reborn Printer 2.1

2026-12-14 · macOS · Build 26

- Simplify single-page printing and hide binding controls when no back pass is needed.
- Show a replayable reload guide on Mac and Web Print, with a static view for Reduce Motion.
- Show color and duplex support for each connected queue in Devices & Network.
- Add ⌘P for the current print pass and Esc to return home. Confirm before discarding pending work.

- Detect native long-edge and short-edge duplex for both wireless paths. Web Print still guides manual reloading on calibrated single-sided printers.
- Check local network and printer availability separately from saved queues and calibration profiles.
- Added appearance, language, startup page and About in Settings. The browser layout adapts to phones and desktops.
- Provide a universal Mac build, MIT license, third-party notices, synthetic screenshots and an English test fixture.

- Redrew the app icon and added a matching printer illustration to the Mac and phone interfaces.
- Updated Smart Duplex Printing and Wireless Printing. The pairing code appears beside the sharing controls when Web Print is ready.
- Added a runtime path for native Liquid Glass on macOS 26 and later, with a frosted material on earlier systems.
- Refined press feedback, dark mode, reduced motion, contrast, and touch targets.
- Smart Duplex Printing now separates Return Home from Print Again. Finishing a job clears the document and page range when you return home.
- Drop or select multiple documents. Each file starts on a new sheet. Review filenames and preview the sheet side before printing each stack.
- AirPrint and Web Print detect color support on the selected Mac queue. Web Print shows a color selector only when available and keeps both passes in the same mode.
- Retained calibration and sharing preferences from 2.0.

## 中文

- 单页任务显示「打印」，隐藏不需要的翻页设置。
- Mac 和网页手动回纸增加可重播的方向演示，支持「减少动态效果」。
- 在「设备与网络」查看每台已连接打印机的颜色与双面能力。
- 新增 ⌘P 打印当前一轮、Esc 返回首页。若有待印背面或后续文件，会先询问再结束。

- 隔空打印和网页打印按驱动能力提供自动双面。已校准的单面机仍可使用网页手动回纸。
- 增加设备和局域网自检，区分已连接设备、已安装队列和历史校准。
- 新增设置与关于，可调整外观、语言和启动页。网页适配手机和电脑。
- 提供通用版、MIT 许可和第三方声明，说明截图使用匿名示例，测试文档统一为英文。

- 重绘应用图标，Mac 和手机端使用统一的打印机插画。
- 调整智能双面打印和无线打印布局，网页共享就绪后在开关旁显示二维码。
- macOS 26 及以上系统在运行时检测原生液态玻璃，早期系统使用传统毛玻璃。
- 优化按压反馈、深色模式、减少动态效果、对比度及手机界面的触控区域。
- 修复完成后无法返回拖拽首页的问题。返回首页会清空文件和页码，重印则保留选择。
- 智能双面打印支持多文件拖入和多选，按文件名排序，每份另起一张纸。可检查文件顺序、页码及纸张正反面。
- 隔空打印和手机网页打印自动识别所选队列的彩色能力。彩色机可选黑白或彩色，手机双面打印两轮保持一致。
- 沿用 2.0 的校准数据及无线共享设置。
