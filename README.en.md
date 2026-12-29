<p align="center">
  <a href="README.md">简体中文</a>　·　<strong>English</strong>　·　<a href="https://github.com/openchamber/openchamber">Upstream OpenChamber</a>
</p>

<img src="docs/media/openchamber.png" width="100%" alt="OpenChamber Flutter · Android ARM64">

<p align="center"><strong>Run your agents on your computer. Continue a session, approve a request or review a diff from your phone.</strong></p>
<p align="center">
  <a href="https://github.com/wominIII/openchamber-flutter/releases/download/v2.12.0-flutter.20/OpenChamber-2.12.0-flutter-arm64-v8a.apk"><strong>Download APK</strong></a>　·　<a href="https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20">Release notes &amp; checksum</a>　·　<a href="CONTRIBUTING.md">Developer guide</a>　·　<a href="SECURITY.md">Security</a>
</p>
<p align="center">
  <a href="https://github.com/wominIII/openchamber-flutter/actions/workflows/android.yml"><img alt="Android CI" src="https://github.com/wominIII/openchamber-flutter/actions/workflows/android.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20"><img alt="Android 7.0+ · arm64-v8a" src="https://img.shields.io/badge/Android_7.0%2B-arm64--v8a-57895a?labelColor=282423"></a>
  <a href="pubspec.yaml"><img alt="Flutter 3.41.6" src="https://img.shields.io/badge/Flutter-3.41.6-3276a6?labelColor=282423"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-c4723f?labelColor=282423"></a>
</p>

**OpenChamber Flutter** is a community port of the [OpenChamber v2.12.0 mobile client](https://github.com/openchamber/openchamber/tree/v2.12.0/packages/mobile). Flutter renders the interface. Kotlin and Android Canvas handle the launch and connection animation. Your projects, model configuration and agents stay on your computer, which must be running OpenChamber.

<img src="docs/media/preview-en.png" width="100%" alt="A live conversation about empty search results, the model picker in light mode, and the matching Git diff">

## Pair your first device

1. On your computer, open **Settings → Machines → Connect device** and choose the phone QR code. Use the home network option for a trusted LAN or enable Private Relay to connect from another network.
2. Install the [ARM64 developer preview](https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20) and scan the new QR code. You can also enter an address your phone can reach. On Android, `localhost` refers to the phone itself.
3. Pick an existing session. The next time you open the app it will try to reconnect to the last machine and restore your session.

> [!NOTE]
> Build `2.12.0+20` requires Android 7.0 or later on `arm64-v8a`. Its package ID, `dev.openchamber.openchamber_flutter`, allows installation alongside the official app. This release-mode preview uses the same local Android debug certificate as builds 17 and 19, so you can upgrade in place. Check the [SHA-256 digest](https://github.com/wominIII/openchamber-flutter/releases/download/v2.12.0-flutter.20/SHA256SUMS.txt) before installing.

## Work on the go

| Area | What you can do |
| --- | --- |
| Sessions | Folders use your desktop project colors or a stable color based on the directory. Search, collapse, pin, rename or archive conversations and switch machines. |
| Task capsule | On Android 16 or later, enable **Settings → Notifications → Task capsule · Live Updates** to follow tasks started on this phone. Updates show the task stage and keep chat text private. |
| Chat | Change model, agent or reasoning effort. Attach files, answer questions and approve requests. Tap the clock to review or withdraw queued messages. |
| Workspace | Review Git changes, open files, use a terminal, or read shared pages and project notes. Copy, wrap or expand highlighted code. |
| Navigation | Preview a page before committing a back gesture on supported Android devices. Dock panels on wider displays. Use English or Chinese, light or dark mode and reduced motion. |

<details>
<summary><strong>Build 20</strong> · Keep your place while a reply streams</summary>

Scroll up to read earlier text. New paragraphs no longer shift the line you're reading or interrupt a drag or fling. Scroll back to the bottom or tap the down arrow at the lower left to follow the reply again.

<p align="center"><img src="docs/media/scroll.webp" width="730" alt="Build 19 on the left shifts the text during a reply. Build 20 on the right keeps the heading in place until you scroll."></p>

Both Flutter builds use the same simulated stream and gestures. Watch the bold heading in build 19 on the left and build 20 on the right.

</details>

<details>
<summary><strong>Settings</strong> · Project colors and Live Updates</summary>

<p align="center">
  <img src="docs/media/folders.png" width="64%" alt="Project folders in light and dark themes">
  <img src="docs/media/capsule.png" width="32%" alt="Live Updates toggle and test button in notification settings">
</p>

The screenshots use sample projects. Live Updates are off by default. Enable them and tap **Test for 8s**. Android decides whether to show a status chip or a regular notification. No overlay permission is required.

</details>

<details>
<summary><strong>Watch</strong> · Native launch, model switching and predictive back</summary>

<p align="center">
  <img src="docs/media/startup.webp" width="63%" alt="The retractable lid on Android in both themes">
  <img src="docs/media/sessions.webp" width="31%" alt="Changing models, folding a session group and cancelling a back gesture">
</p>

These previews use the actual Android and Flutter components with sample data and simulated timings. They do not measure device frame rates or network latency.

</details>

<details>
<summary><strong>Explore</strong> · Goals, queued messages, syntax highlighting and tablet layout</summary>

<p align="center"><img src="docs/media/goal.webp" width="53%" alt="Toggling goal mode"> <img src="docs/media/queue.png" width="43%" alt="Queued message count"></p>
<p align="center"><img src="docs/media/code.png" width="31%" alt="Highlighted Dart and diff blocks"> <img src="docs/media/tablet.png" width="66%" alt="A tablet showing three panes"></p>

</details>

## Connectivity and limits

Pair by QR code, direct URL or Private Relay. Mixed pairing tries direct connections first. Credentials use Android secure storage. The client never automatically replays writes after a disconnect. Use HTTP only on a trusted LAN and prefer HTTPS or Private Relay over untrusted networks. Keep pairing codes, tokens and terminal output private.

Standalone cloud sign-in, background push notifications and voice dictation are still pending. Browser links open externally. Interactive shared pages, custom plugin interfaces and advanced Git operations have partial support. The [Chinese guide](docs/guide.zh-CN.md) documents additional behavior and limitations.

## Build from source

Use Flutter 3.41.6 with Dart 3.11.4, JDK 17, Android SDK 36 and NDK 28.2.13676358. A shallow clone skips the large upstream history.

```sh
git clone --depth 1 https://github.com/wominIII/openchamber-flutter.git
cd openchamber-flutter
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
```

The output is `build/app/outputs/flutter-apk/app-release.apk`. Local builds use your debug key by default, which will usually differ from the published preview. See [development and testing](CONTRIBUTING.md) or [open an issue](https://github.com/wominIII/openchamber-flutter/issues/new/choose).

## Lineage and licensing

This independently hosted source fork retains the Git history of [openchamber/openchamber](https://github.com/openchamber/openchamber) through [v2.12.0](https://github.com/openchamber/openchamber/commit/8b3079b45478bfd76d7d370b6588a8dcf0f2aa54), the direct parent of the [first Flutter commit](https://github.com/wominIII/openchamber-flutter/commit/e5e820ded6ab621f895d44adff55adc2b51c1180). The community maintains and signs this Android port. For the original desktop app and server, see the [upstream source](https://github.com/openchamber/openchamber/tree/v2.12.0/packages).

Thanks to Bohdan Triapitsyn and the OpenChamber contributors. The port uses the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for the icon licenses and trademarks.
