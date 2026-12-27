# ImagoBook App Store releases

Keep reusable instructions and synthetic demo materials here. See the
[example screenshot set](1.0.0/Screenshots/) and the [submission checklist](Release.md).
Keep reviewed sets unchanged and reference them when the UI is unchanged.
The app targets do not include this directory.

## Before publishing files

Store correspondence, actual review notes, submission identifiers and links,
staging addresses, recordings and video URLs only under the ignored
`AppStore/Private/<version>/` directory. Keep credentials and private contact
details exclusively in App Store Connect. Never force-add ignored files.

Keep local demo inputs and generated work under `.build/appstore/`. Check the
staged file list and review every image at full size, including names,
notifications and status bars. Check embedded metadata for location, device
identifiers, comments and thumbnails. For example, with ExifTool installed,
run these checks from the repository root before committing.

```sh
git diff --cached --stat -- AppStore
git diff --cached -- AppStore ':(exclude)*.jpg' ':(exclude)*.png'
git check-ignore -v AppStore/Private/example/review.txt
exiftool -r -G1 -a -s -ext jpg -ext png AppStore/1.0.0/Screenshots
```

Verify the archived upload files from the repository root.

```sh
(cd AppStore/1.0.0 && shasum -a 256 -c SHA256SUMS)
```

## Capture a future version

Use macOS, Xcode, Python 3 and two dedicated, booted simulators in portrait.
Use default text size, light appearance and no keyboard overlay. The script
expects an iPhone at 1206 × 2622 and a 13-inch iPad at 2064 × 2752. It sets
and clears status bar overrides and removes its own demo installation on exit.
It refuses to overwrite an existing demo installation.

Supply five publishable JPEGs in a local directory. The first release used
Simulator sample photos. Do not point the script at a personal photo library.

| File | Scene |
| --- | --- |
| IMG_0001.JPG | Composer and comment avatar |
| IMG_0002.JPG | Author avatar |
| IMG_0003.JPG | First photo of the waterfall carousel |
| IMG_0004.JPG | Second post and last carousel photo |
| IMG_0005.JPG | Middle carousel photo |

```sh
xcrun simctl list devices booted
build=$(AppStore/Scripts/build-demo.sh)
AppStore/Scripts/capture.sh IPHONE_UDID IPAD_UDID .build/appstore/assets "$build"
```

Replace the two device identifiers. The build script copies the project into
a fresh ignored directory, isolates the demo bundle, OAuth callback
and Keychain service, and injects a simulator-only session and scene selection. It fails if the source
anchors change. Never archive this copy. The capture script starts a temporary
loopback server with synthetic responses based on test fixtures. It needs no
account or remote instance.

The capture directory printed at startup contains intermediate PNGs and
ordered JPEGs under `Screenshots/`. Check for loading indicators, language,
correct scenes, framing and photo rights before copying the JPEGs into a new
version directory. Regenerated images can differ with the runtime, assets,
time zone and encoder. For each new release create a checksum list inside
its directory with `shasum -a 256 Screenshots/*/*/*.jpg > SHA256SUMS`.
