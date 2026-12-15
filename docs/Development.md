# Building and verifying Reborn Printer

The desktop interface uses SwiftUI and AppKit. The bundled HTML page is self-contained. The existing macOS queue does the printing. Use the build script in `macOS/源代码` so the Objective-C material factory, Swift sources and localized resources are bundled together.

## Materials

The floating controls request [NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview) on macOS 26 and later, including macOS 27. The Objective-C factory checks availability at runtime to allow builds with an older SDK. Earlier systems use [NSVisualEffectView](https://developer.apple.com/documentation/appkit/nsvisualeffectview). Reduce Transparency and Increase Contrast select a solid control surface. Reduce Motion removes the tab spring and press scaling and shows the final reload position immediately.

The two-tab layout, press feedback and restrained motion follow the design guidance in [Emil Kowalski’s skills](https://github.com/emilkowalski/skills). These skills are design references only. App artwork is drawn in Core Graphics in `Tools/Icon.swift`.

## Print controls and reload guide

The print command follows the focused Mac window. Verify that a single selected page and a stack of one-page files both finish in one pass. Test Esc in a preview, a page-range field, a pending stack and a finished job. Confirm that ⌘P cannot bypass the manual reload confirmation or submit again from the completion screen.

The animation starts from a reference view of the printed face. Check all four combinations of printed face and leading edge. The blue line marks the edge originally closest to the output slot. The binding setting rotates the PDF independently. Both the Mac and the browser should keep the final illustration still until the user replays it.

### Copies and test prints

Both printing paths pair pages into sheets before applying the copy order. Collation repeats the set, while uncollated printing repeats each physical sheet. Only the manual back pass reverses the stack. Automatic duplex uses unmarked blank pages between copies when needed. The final print queue receives one copy of the prepared stream.

The browser uses a temporary file reference after inspection. A test print returns a continuation only once the last pass has been submitted. The continuation stores the remaining count and original settings on the Mac. Check that a duplicate request cannot print a second batch.

## Wireless color

The device popover reads each connected queue on demand, including when sharing is off. The print worker queries the selected Mac queue for its supported color modes, default and color flag using [CUPS](https://openprinting.github.io/cups/doc/cupspm.html). Explicit monochrome restrictions take precedence. The CUPS printer type and recognized color controls in `lpoptions -l` help with older drivers. Unidentified queues default to monochrome. The bridge publishes matching Bonjour, Apple Raster and [IPP attributes](https://www.pwg.org/ipp/ippguide.html) and submits the selected mode to CUPS. Drivers with a recognized pair of choices also receive their native color option.

After switching queues, select the new AirPrint destination or scan the new QR code. For hardware verification, print the same small color sample in both modes via AirPrint and Web Print, then try Web Print duplex. Check the actual sheets. A driver can expose additional controls only through its own print panel.

## Duplex and device status

The bridge reads `sides-supported` from the selected CUPS queue. Where this field is missing it can use known PPD binding choices or the CUPS duplex flag. A single-sided restriction overrides fallback hints. The bridge advertises matching DNS-SD, URF and IPP attributes and preserves binding across Create-Job and Send-Document. Automatic duplex is a single submission. Manual Web Print holds its reservation across the two passes.

A saved queue or a calibration profile alone cannot establish a connection. USB discovery compares the backend device URI and, where present, the serial number in memory. Network checking attempts the configured printer service with a short timeout and sends no print data. A reachable endpoint does not establish that paper or toner is available. Unsupported transports are unverified. A disconnected target is never replaced automatically.

## Test scope

- Compile with `./build.sh` and verify the bundle with `codesign --verify --deep --strict "../Reborn Printer.app"`.
- Run `./build.sh --test` for page selection, 1,020 single-document selections, 432 multi-document layouts, 1,524 multi-copy layouts, PDF generation, reservation handling, HTTP framing and Apple Raster conversion.
- Smart Duplex Printing tests feed file URL providers through the desktop model, then use a simulated print sink and Word converter. The tests cover cancellation, reload lockout, return home, re-drop, missing files, 123 single-page files and 101 five-page files. The latter test round-trips the PDF for each pass and checks its page text. No system print operation runs.
- When Node.js 18 or newer is available, the test script also runs `Tests/WebColor.mjs` with an in-memory DOM in English and Chinese.
- Run `./build.sh --loopback` for isolated monochrome and color mock queues bound to IPv4 localhost and the local-only Bonjour interface. It checks CUPS capability queries, IPP job attributes, job creation followed by document submission and the web API. The system IPP test suite skips unsupported capabilities. A passing run does not establish AirPrint certification.
- Use `./build.sh --layout` on a Mac with a graphical session to check the real web page in WebKit at 320, 390, 768 and 1280 pixels in both languages. The test uses an isolated mock API. Verify on real Android, iOS, Windows and macOS devices before claiming platform certification.
- Use `./build.sh --universal` to compile and sign a combined arm64 and x86_64 app. Local builds are ad hoc signed. Verify Gatekeeper, notarization, the Intel slice and older macOS versions separately before distribution.
- Use `./build.sh --samples` to regenerate the English five-page fixture and social card. The screenshots use sample names and contain no pairing code.
- For a hardware check, try a one-page AirPrint job, then three pages via Web Print. Check pairing, paper orientation, power changes and window closing. Never publish a real QR code, printer URI, document name or network log.
