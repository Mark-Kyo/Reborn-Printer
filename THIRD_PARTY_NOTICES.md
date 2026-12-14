# Acknowledgements · 第三方声明

Reborn Printer is distributed under the [MIT License](LICENSE). The following components and references retain their own terms.

## System components · 系统组件

- [CUPS](https://github.com/apple/cups) provides queue discovery, IPP, raster decoding and print submission through macOS. Copyright © 2007–2020 Apple Inc. and © 1997–2007 Easy Software Products. [Apache License 2.0](Notices/CUPS.txt).
- [Bonjour / DNS Service Discovery](https://github.com/apple-oss-distributions/mDNSResponder) provides the system DNS-SD registration API. Copyright © Apple Inc. See the [DNS-SD header notice](Notices/DNS-SD.txt) for its three-clause BSD terms.

macOS supplies these libraries. This repository contains no bundled CUPS server, DNS-SD daemon, printer driver or Microsoft Word distribution. Word conversion uses a separately installed copy of Microsoft Word.

## References · 设计与技术参考

- [Emil Kowalski’s skills](https://github.com/emilkowalski/skills) informed the interface design. The skills are not included in the app.
- [Printer Working Group](https://www.pwg.org/ipp/ippguide.html) and [RFC 8011](https://www.rfc-editor.org/rfc/rfc8011.html) document the IPP attributes used by the bridge.

AirPrint, Bonjour and macOS are trademarks of Apple Inc. Reborn Printer is an independent project. No certification or endorsement is claimed.

本项目以 MIT 许可发布。打印队列、光栅处理和局域网发现由 macOS 的 CUPS 与 DNS-SD 接口提供。第三方组件各自保留原有许可。设计参考与协议文档列于上方。应用不附带打印驱动或 Microsoft Word，也未宣称获得 Apple 认证。
