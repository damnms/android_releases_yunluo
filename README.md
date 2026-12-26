# android_releases_yunluo

Downloads of the unofficial LineageOS 24.0 (Android 17) build for the
Xiaomi Redmi Pad (yunluo). The builds are on the
[releases page](https://github.com/damnms/android_releases_yunluo/releases),
each with release notes, changelog and checksums.

## OTA updates

`yunluo.json` is the update list for the LineageOS Updater (Settings →
System → Updates). Builds from 20261117 on read it through
`lineage.updater.uri`; it points to the zip of the latest GitHub release.
Older builds have to be updated once by sideload or with "Install local
update".

`yunluo-mainline.json` is the list for the test builds with the mainline
kernel ([sources](https://github.com/damnms/linux-mainline-yunluo)). The
two systems never see the updates of each other.

## WebView updates

The workflow `webview` signs every new LineageOS WebView (arm64) again
with the key of the system WebView in yunluo builds and publishes it as a
release `webview-<version>`. The APK installs as an update over the system
WebView, by tapping it in a file manager or with `adb install -r`.
[Obtainium](https://github.com/ImranR98/Obtainium) can follow these
releases (filter on tags starting with `webview-`). `webview.json` names
the latest one.

Only builds that contain the yunluo WebView key accept these APKs; on
builds up to 20261117-2 the install fails with a signature error.

The script `scripts/webview-sign.sh` checks size, sha256, package name,
version and the upstream signer (the public Chromium debug key) before
signing. Repository secrets: `WEBVIEW_KEY_PK8_B64` (the PKCS#8 key,
base64) and `WEBVIEW_CERT_PEM` (the certificate).

Sources: [device tree](https://github.com/damnms/android_device_xiaomi_yunluo),
[local manifest](https://github.com/damnms/android_local_manifests_yunluo).
