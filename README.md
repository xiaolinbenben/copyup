<div align="center">
  <img src="./Resources/copyup_logo.png" width="400">
</div>

<br>

# CopyUp

CopyUp is a clipboard manager for macOS.

## Requirements

- Apple Silicon Mac
- macOS 13 Ventura or later
- Xcode 26.5 or later

## Build

macOS checks Accessibility permission by the app's code signature. If CopyUp is
built without a stable signing certificate, macOS may ask for Accessibility
permission again for every build.

1. Open `CopyUp.xcodeproj` in Xcode.
2. Select the `CopyUp` scheme.
3. Build and run on `My Mac`.

## Distribution

| Scheme | Release Bundle ID | Debug Bundle ID |
| --- | --- | --- |
| `CopyUp` (website) | `tech.beisi.copyup.free` | `tech.beisi.copyup.free.debug` |
| `CopyUpStore` (Mac App Store and TestFlight) | `tech.beisi.copyup` | `tech.beisi.copyup.debug` |

Website update feed: `https://copyup.beisi.tech/appcast.xml`

For direct distribution outside the Mac App Store, use Developer ID signing and
Apple notarization.

From `web/`, `npm run deploy` publishes the website only. It leaves the current
download, Sparkle feed, and previous releases in place. To replace the website
download as well, explicitly select the notarized DMG.

```bash
npm run deploy -- --dmg /path/to/CopyUp.dmg
```

The script verifies the Developer ID team, notarization, Gatekeeper acceptance,
app identity, arm64 architecture, and both version fields against the website
edition before uploading. It then compares the download's SHA-256 digest with
the verified file. Publish the Sparkle feed separately.

## Privacy

Please see [PRIVACY.md](./PRIVACY.md) for information about local data storage
and update checks.

## Attribution

CopyUp is derived from the open-source Clipy project and follows the MIT license.
See [LICENSE](./LICENSE) for the original copyright notice.
