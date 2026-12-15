<p align="center">
  <img src="docs/Icon.png" width="94" alt="">
</p>

<h1 align="center">Reborn Printer</h1>

<p align="center">Print on both sides with a single-sided printer. Share it from your Mac with AirPrint or a browser.</p>

<p align="center">
  <a href="README.zh-CN.md"><strong>简体中文</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/tag/v2.2">v2.2</a> &nbsp;·&nbsp; macOS 13+ &nbsp;·&nbsp;
  <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-universal-v2.2.zip"><img src="docs/download-universal.svg" alt="Download for Mac · Universal" width="196"></a>
  &nbsp;
  <a href="https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-arm64-v2.2.zip"><img src="docs/download-arm64.svg" alt="Download for Mac · Apple silicon" width="196"></a>
</p>

<p align="center"><sub>Same features in both builds. Universal runs on Intel and Apple silicon. The Apple silicon build is smaller.</sub></p>

<p align="center">
  <img src="docs/overview.jpg" width="100%" alt="The same test print on Mac and in a phone browser">
</p>

<p align="center">
  <a href="docs/copies.png">Mac controls</a> &nbsp;·&nbsp;
  <a href="docs/mobile.png">Mobile browser</a> &nbsp;·&nbsp;
  <a href="docs/desktop.png">Desktop browser</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">What's new</a>
</p>

## Try one copy first

Open the [five-page sample](macOS/源代码/Tests/Acceptance-5-pages.pdf) to try the settings shown above. Exclude pages 2 and 4, choose **3 copies**, and select **Test one first**. Pages 1 and 3 share the first sheet. Page 5 starts a new one.

| Print one copy | Check it, then print the other two |
| :--- | :--- |
| [![Three copies selected, with the Test one copy button ready](docs/copies.png)](docs/copies.png) | [![Test copy submitted, with the Print remaining 2 button ready](docs/proof.png)](docs/proof.png) |
| Click **Test one copy**. Wait for the fronts, reload the stack, and print the backs. [See the reload guide](docs/reload.png). | Check the order, orientation and color. Click **Print remaining 2** when ready. The test copy takes two sheets and the remaining copies take four, for **six sheets total**. |

Choose **1–99 copies**. Keep **Collate** on for complete sets, or turn it off to group identical sheets. Drop in [several documents at once](docs/stack.png) and each file starts on a fresh sheet.

## Three ways to print

| From | Best for | How it works |
| :--- | :--- | :--- |
| **Mac** | Page filters, multiple files and exporting separate front and back PDFs | Drop in PDF or Word files. Press <kbd>⌘</kbd> + <kbd>P</kbd> to print the current pass. |
| **Web Print** | A PDF on a phone, tablet or computer | Turn on Web Print on the Mac and scan the code on the same network. One PDF per job, up to 32 MiB and 300 pages. |
| **AirPrint** | The system print menu on iPhone, iPad or Mac | Enable AirPrint on the Mac, then select the shared printer. Choose 1–9 copies. For guided manual duplex, use Web Print. |

## Get started

1. Check that the printer already works with your Mac. Download the [Universal build](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-universal-v2.2.zip) or the [Apple silicon build](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-macOS-arm64-v2.2.zip). Quit the older app, unzip the archive and move **Reborn Printer 2.2.app** into Applications. The builds are ad hoc signed and have not been notarized by Apple.
2. Select the printer. For manual duplex, calibrate once with two A4 sheets. The app remembers each queue separately. Automatic duplex and color controls appear when the driver supports them.
3. Direct printing uses A4. To choose a different tray or paper size for manual duplex or one-sided jobs, open the system print dialog from the sliders button. Keep **1 copy, all pages, single-sided** there. The app has already arranged the copies. DOC and DOCX files require Microsoft Word.

> [!IMPORTANT]
> Share only on a trusted local network and keep the Mac awake. Traffic is unencrypted. Anyone with the full Web Print link can print, and AirPrint requires no pairing. Keep the QR code and link private.

<details>
<summary><strong>Upgrading, temporary files and rollback</strong></summary>

On first launch, 2.2 can import the last calibration and common preferences from 2.1. Each version keeps separate settings after that. Quit one version before opening the other. Re-enable sharing and login startup in the new app if needed.

Web Print uploads the PDF to the Mac to count pages and reuses it for the test copy and the remaining copies. The Mac holds up to two uploads or continuations in memory for up to 30 minutes. Pending backs stay separate while you reload. Turning off sharing clears the session.

</details>

<details>
<summary><strong>Build from source and run tests</strong></summary>

Install Xcode Command Line Tools and run these commands from the repository root.

```sh
cd macOS/源代码
./build.sh --test
./build.sh --universal
```

The app is written to `macOS/Reborn Printer.app`. Node.js 18+ enables the browser interaction tests. Use `./build.sh --layout` for WebKit layout checks and `./build.sh --loopback` for local mock printers.

[Developer guide](docs/Development.md) · [Test report in Chinese](docs/验证记录.md) · [Contributing](CONTRIBUTING.md)

</details>

---

[Release notes](CHANGELOG.md) · [Source archive](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/Reborn-Printer-Source-v2.2.zip) · [SHA-256 checksums](https://github.com/Mark-Kyo/Reborn-Printer/releases/download/v2.2/SHA256SUMS.txt) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [MIT license](LICENSE)
