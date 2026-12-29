# 参与开发 · Contributing

[简体中文首页](README.md) · [English overview](README.en.md) · [Security](SECURITY.md)

欢迎用中文或英文提交问题和改动。本仓库维护 Android 客户端。涉及桌面端、服务端或上游通用行为时，请先确认问题是否也能在[原版](https://github.com/openchamber/openchamber)复现。

Issues and pull requests in Chinese or English are welcome. For a bug in this client, include the Android version, the app build, the connection type and a small reproduction with fictional data. For a security concern, use [private reporting](SECURITY.md).

## 代码导览 · Source map

| Area | Entry points |
| --- | --- |
| Application and routing | [App lifecycle](lib/main.dart) · [Mobile shell](lib/home.dart) · [Back gestures](lib/back_navigation.dart) |
| Host connections | [Pairing](lib/connection.dart) · [HTTP and streams](lib/api.dart) · [Private Relay](lib/relay/) |
| Sessions and chat | [State](lib/chat_state.dart) · [Session list](lib/sessions.dart) · [Composer and messages](lib/conversation/) |
| Workspace | [Panels](lib/workspace/) · [Code viewer](lib/code_view.dart) · [Highlighting](lib/code_syntax.dart) |
| Launch and motion | [Flutter state bridge](lib/startup.dart) · [Kotlin rendering](android/app/src/main/kotlin/dev/openchamber/openchamber_flutter/) · [Interaction motion](lib/motion.dart) |
| Live Updates | [Task stages and settings](lib/task_capsule.dart) · [Android notification bridge](android/app/src/main/kotlin/dev/openchamber/openchamber_flutter/TaskCapsule.kt) |
| Verification | [Flutter tests](test/) · [Native tests](android/app/src/test/kotlin/dev/openchamber/openchamber_flutter/) · [CI](.github/workflows/android.yml) |

## 本地验证 · Local checks

Use the [Android build environment](README.en.md#build-from-source) and run from the repository root. For the final Gradle command, set `JAVA_HOME` to JDK 21 so Robolectric can run the Android 16+ notification tests. On Windows, use `android\gradlew.bat` in place of `./android/gradlew`.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
./android/gradlew -p android :app:testReleaseUnitTest -Ptarget-platform=android-arm64
```

默认测试使用合成数据。请勿在测试、日志和截图中放入真实二维码、用户目录、认证头或会话记录。开发机可使用[上游回环联测指南](docs/guide.zh-CN.md#可选的上游中继联测)检查私有中继兼容性。

The standard suite runs without a real account. To run the optional Private Relay integration tests, use Node.js 24 and an external fixture directory with `tsx@4`, `ws@8` and `zod@4`. From the [upstream v2.12.0 source](https://github.com/openchamber/openchamber/tree/v2.12.0), copy `packages/web/package.json` and `packages/web/server/lib` to `fixture/package.json` and `fixture/server/lib` inside that directory. Copy `connectionPayload.ts`, `p256Point.ts` and `pairingHeaders.ts` from `packages/ui/src/lib` into `fixture/ui`. Then run `flutter test --no-pub --dart-define=OC_RELAY_FIXTURE_DIR=/absolute/path/to/fixture-root test/relay_integration_test.dart` with the directory containing `fixture` and `node_modules`.

## 提交改动 · Pull requests

1. Fork this repository, create a branch from `main` and keep unrelated changes separate. Target `wominIII/openchamber-flutter:main` for client contributions.
2. Describe the user-visible change and the tests you ran. Include a regression test for behavior changes. Use simulated projects for screenshots.
3. For UI changes, check compact phones, both themes, text scaling, keyboard insets and reduced motion. For a protocol change, link the upstream revision you tested.
4. Keep the Android target at `arm64-v8a`. Leave signing keys, `local.properties`, build products and private recordings outside Git.

The code is distributed under the [MIT License](LICENSE). Please include the original notices when adding third-party resources.
