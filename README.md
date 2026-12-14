<p align="center"><img src="docs/Icon.png" width="108" alt=""></p>
<h1 align="center">Reborn Printer</h1>
<p align="center">New life for old printers.</p>
<p align="center"><a href="README.zh-CN.md">简体中文</a> · macOS 13+ · Apple silicon & Intel · <a href="LICENSE">MIT</a> · v2.1</p>

| Smart Duplex Printing | Wireless Printing |
| --- | --- |
| ![Smart Duplex Printing in light mode](docs/home.png) | ![Wireless Printing in dark mode](docs/wireless.png) |

Reborn Printer uses an existing Mac print queue. Print both sides on a single-sided printer with guided paper reloading, or share a printer with phones and computers on your local network.

## Get started

1. Confirm that macOS can print to your device. Install its driver first if needed.
2. Unzip the universal Mac build and move Reborn Printer to Applications. Quit earlier copies before starting the app. Local builds use an ad hoc signature and are not notarized by Apple.
3. Click the status indicator at the top left to check the local network and see the color and duplex capabilities of each connected printer. Use the gear or ⌘, to choose appearance, language and the initial page.

The Mac acts as the print host. Android, iOS, Windows and macOS clients can use Web Print in a modern browser without installing this app.

## Choose a print path

| Path | How it works |
| --- | --- |
| Smart Duplex Printing | Drop PDFs or Word documents into the Mac window. Calibrate a single-sided printer with two sheets, then follow the reload instructions. DOC and DOCX conversion requires Microsoft Word for Mac. |
| AirPrint | Select the shared destination in the Apple print dialog. Automatic duplex and color are offered when the queue supports them. Single-sided devices only advertise single-sided printing. |
| Web Print | Scan the QR code on a phone or open the full pairing link on a computer. Select one PDF up to 32 MiB and 300 pages. Drag and drop also works on desktop. |

On automatic duplex printers, Web Print sends one job without manual calibration. Choose a supported binding edge. On a single-sided device, calibrate on the Mac to enable manual duplex in Web Print. Wait for the fronts, reload the paper and confirm the back pass in the original browser tab. Both wireless paths use A4 and the selected queue's color capabilities.

[Mobile preview](docs/mobile.png) · [Desktop preview](docs/desktop.png) · [Devices](docs/devices.png) · [Reload guide](docs/reload.png) · [Settings](docs/preferences.png) · [Offline state](docs/offline.png)

## Printing and reloading

Select a single page to hide binding options on the Mac and in Web Print. On the Mac, press ⌘P to open the print dialog. For two passes, press ⌘P again after reloading and confirm that the paper is ready.

Wait for all the fronts to come out. Before lifting the stack, note the end nearest the output slot. The blue line represents this end. Follow the diagram for the printed face and leading edge, keeping the stack in order. Replay the guide if needed. Reduce Motion shows the final position immediately.

In Smart Duplex Printing, press Esc to return home. The app asks before discarding a pending back pass or clearing queued files.

## Print several files together

Drop several documents on Smart Duplex Printing or press ⌘O to select files. Review **File order**. Each document starts on a new sheet. A tiny dot keeps the stack aligned on unused backs. A stack of one-page documents needs only the front pass.

Stacks normally hold up to 50 sheets. Longer files stay intact. Different first-page orientations start separate stacks. Keep originals accessible until the last stack. Open a single document for a custom range.

Collect each stack before choosing **Prepare Next Stack**. Choose **Return Home** for a new job or **Print Again** to reuse the selection.

## Sharing and privacy

Enable only the services you need on a trusted local network. Keep the host awake. Closing the window keeps sharing active. Quitting the app stops it. If the selected device disappears, reconnect it or explicitly select a different queue. Rescan after a switch.

HTTP and IPP are unencrypted. AirPrint accepts jobs without pairing. Anyone with the Web Print link on the network can use it. Keep the QR code and full link private. Turn Web Print off and on to rotate the key. Do not expose the ports to the internet.

## Build from source

With Xcode Command Line Tools installed, run these commands from the repository root.

```sh
cd macOS/源代码
./build.sh --test
./build.sh --universal
```

The app is built at `macOS/Reborn Printer.app`. Run `./build.sh` for a host-only build. No third-party package manager is required.

## License and credits

[MIT](LICENSE) © 2026 [Mark-Kyo](https://github.com/Mark-Kyo). You may use, modify and distribute the project, including commercially, with the required copyright and license notice. The app uses macOS CUPS and Bonjour / DNS-SD. See [third-party notices](THIRD_PARTY_NOTICES.md) or **Settings → About → MIT & Credits**.

[Batch preview](docs/stack.png) · [Release notes](CHANGELOG.md) · [Development](docs/Development.md) · [Contributing](CONTRIBUTING.md)
