# OpenChamber Flutter 使用与开发指南

[项目首页](../README.md) · [English](../README.en.md) · [上游与开源许可](../THIRD_PARTY_NOTICES.md)

独立的 Android 客户端，界面参考 [OpenChamber v2.12.0](https://github.com/openchamber/openchamber/tree/v2.12.0) 的手机端。应用界面使用 Flutter，启动、连接和进入主界面的转场由 Android 原生绘制。客户端需要一台正在运行 OpenChamber 的电脑。项目不内置服务端、模型、用户数据或凭证。

## 安装和连接

支持 Android 7.0 及以上的 `arm64-v8a` 设备。应用 ID 为 `dev.openchamber.openchamber_flutter`，可与原版共存。当前 APK 为 Release 模式，使用本地 Android 调试证书签名，适合本地试装。它无法覆盖安装原版。若需持续发布，请配置自己的正式签名并保留密钥。

1. 在电脑的 OpenChamber 中打开「设置 → 机器 → 连接设备 → 手机（二维码）」。跨网络连接时选「任何地方」，按桌面端提示启用私有中继。只在同一个局域网使用时可选「仅家庭网络」。
2. 在 Flutter 版点「扫描二维码」，扫描电脑生成的新码。之前仅保存了直连地址的设备，需要重新扫描含中继的码来获取主机公钥和中继地址。也可以点「通过地址连接」填写手机能访问的直连地址。手机上的 `localhost` 和 `127.0.0.1` 指向手机自身。
3. 按服务器要求提供客户端令牌或密码。应用通过 Android 安全存储保存服务器信息和令牌，不保存一次性配对密钥。再次打开会尝试连接最近的服务器并恢复上次会话。

支持上游 v2 标准码和 v3 紧凑码。纯中继码直接连接私有中继。混合码优先探测直连，若 1.5 秒仍未成功，或直连地址均已失败，就启动中继探测。只有通过主机身份检查的连接才能兑换配对码。带中继的连接在直连断开后可将后续读取切换到中继，不自动重放写请求。聊天、流式事件和终端可复用同一条加密隧道。

允许可信局域网使用 HTTP。HTTP 会明文传输数据，跨网络连接应使用 HTTPS 或私有中继。连接过程禁止跟随 HTTP 重定向。仅在扫描二维码时需要相机权限。

## 任务胶囊与 OPPO 流体云

Android 16 及以上支持[系统实时活动](https://developer.android.com/develop/ui/views/notifications/live-update)。打开「设置 → 通知 → 任务胶囊 · 流体云」，允许应用通知。该开关默认关闭，只保存在当前手机上，与下面的服务器通知选项相互独立。无需授予悬浮窗权限。

空闲时点「测试 8 秒」，然后回到桌面查看屏幕顶部。测试不调用模型，真实任务会立即替换测试通知。如果只出现普通通知，点「系统设置」检查应用通知、实时活动及 ColorOS 的流体云设置。系统会根据设备、版本和用户设置决定展示位置，应用无法强制显示在摄像头旁。

在本机发起任务后，胶囊显示思考、执行、生成、待确认、待回答或重连等状态。通知里不包含会话标题、聊天内容或工具参数。点通知可回到应用。「隐藏本次」只收起当前任务的通知，电脑会继续执行。切换会话、停止任务、任务结束或持续断线 60 秒后会收起。排队消息不会单独弹出胶囊。

开启后，应用在任务期间使用 Android 的数据同步前台服务维持现有的事件连接。系统限制后台运行、强行停止应用或从最近任务移除应用都可能中断同步。

## 布局和动画

模型选择器、输入栏和回复信息会优先按模型 ID 与显示名称匹配本地单色图标，同一网关下的 GPT、Claude、Gemini 等可以分别识别。轻点智能体或思考档位可轮换，长按可打开列表。后台任务默认折叠为状态行，点击可查看命令和输出。会话、工作区和输入栏的切换支持系统的减少动画设置。

按下按钮会轻微缩小，松开后回弹，触摸范围保持不变。模型、思考档位和智能体名称翻转切换，选项和侧栏会话分批入场。切换设置页时内容沿导航方向滑动。聊天停留在底部时，发送的气泡从右下方弹入，流式回复只在首次出现时入场。

会话侧栏的文件夹沿用电脑端设置的项目色，未设置颜色的目录会按路径自动配色。展开、折叠或搜索时颜色保持一致，深浅主题下会按需调整对比度。自动配色只在手机上显示，不会改动电脑端的项目设置。

文件夹前盖与列表同步开合，收起时显示会话数。在同一连接内重新打开侧栏会保留折叠状态。搜索结果有独立的折叠状态，清空搜索后恢复原来的分组。

在支持预测性返回的 Android 设备上，开启手势导航后可从任一侧边缘滑动。会话菜单始终向左收回，工作区始终向右收回。停住手指可预览下层页面，撤回或确认都从当前位置继续。设置、全屏代码页、底部面板和工作区详情也支持返回预览，确认时只退一层。系统没有接管手势时，侧栏仍支持从边缘向内拖动。系统或输入法优先处理的手势以设备实际行为为准。

展开大型会话文件夹时，列表按需分批创建行。上下滚动会取消按钮的按压反馈。聊天记录按视口加载，流式更新会复用未变化的消息内容，向上翻阅时会尽量保留当前阅读位置。

聊天中的思考内容在原位置展开，跟随服务器返回的文本更新。完成耗时显示在标题右侧。仅有计时数据时不提供空的展开入口。

- 手机主屏保留顶部会话栏、中央聊天区、底部输入框，左侧为会话和设置，右侧为工作区。可点顶栏按钮或从屏幕边缘滑动。较宽屏幕使用停靠面板。
- 对照原版 390 × 844 逻辑像素视口，顶栏高 56，收起的输入框为 366 × 84，左上角位于 (12, 728)。底部为系统安全区和输入框留白。键盘弹出时只计算一次键盘高度。
- Android 12 及以上使用系统 `SplashScreen`，由 `oc_launch_intro` 动态矢量图绘制盒盖最初 360 毫秒的收缩。`MainActivity` 按系统提供的动画开始时间、图标位置和大小，在同一个窗口交给 `LaunchView` 继续绘制。系统和厂商启动器决定闪屏的展示时长，部分启动方式会跳过系统动画。Android 7–11 使用同一图案的静态首帧，随后由原生视图接手。
- `lib/startup.dart` 只在状态、文案或显示设置变化时通知 Android。`LaunchMotion.kt` 控制节奏，`LaunchArt.kt` 和 `LaunchShutter.kt` 在 Android Canvas 上绘制。四块盖板贴着盒口向四边滑动，每块盖板上的三段滑轨逐层收拢，中央的菱形开口逐渐扩大。等待连接时开口保持畅通，19 款单色矢量图标沿六条弧线入盒并被盒口前沿遮住，ChatGPT 标志在首批从右上方飞入。
- `LaunchCaption.kt` 在 OpenChamber 字标下保留设备名。主机验证通过后，右侧的「连接中」上移换成「已连接」，七颗小菱形从双环收成对勾。恢复会话超过约 10 秒时另显示等待提示。连接失败、取消和需要密码时不会显示成功。空间不足时优先显示连接状态。
- 收到就绪信号后停止加入新图标。最后一个图标落入盒内后，盖板从四边同时向中心滑动，合拢时轻轻回弹，状态和字标随之上移淡出。菱形轮廓向外扩展，露出实际的 Flutter 页面。收尾约 1.03 至 1.24 秒，快速启动会加快开盖并略去字标。系统停用动效时显示静态标志并直接进入页面。
- 预览视频使用 Android 原生画布测试逐帧绘制，按系统矢量轨迹演示开场，底图来自 Flutter 组件测试。深浅色预览各 6 秒，快速启动预览 1.8 秒，均以 60 fps 导出。设备、模型和连接时序为测试数据，预览不反映厂商启动器的表现、真机帧率或启动耗时。截图采用测试机字体，手机使用系统字体。

## 发送与待发消息

展开输入框后可点盾牌旁的靶心。检查期间再次点按可取消，切换会话会丢弃上个会话的检查结果。已有目标时打开管理面板。没有目标时，检查通过后输入框亮起橙色边框，输入内容并发送才会启动目标。再次点靶心退出时，靶心收回线框，标签、字数和橙色边框一起淡出，草稿与输入焦点保留。回复生成期间需等当前回复结束再启动目标。

检查超时后，可直接点靶心或旁边的「重试」。目标需要服务器启用该功能且有可用的 Small Model。如果显示「需设置小模型」，请先在电脑端登录模型提供商或选择小模型，再回到当前草稿重试。

生成期间发送的新消息由服务器排队。输入栏内的小钟显示待发条数，点击可查看内容或撤回仍在队列里的消息。排队成功不会弹出通知，也不会强制滚动到底部。送达后消息进入对话，阅读历史时保留滚动位置。发送失败仍显示错误，未成功提交的草稿会保留。

## 代码阅读

聊天代码块和工具详情默认保留缩进，左右滑动查看长行。右上角可切换换行、复制完整内容或全屏阅读。超过 10 行的内容默认折叠，原地最多展开 80 行，完整内容在全屏按需加载。工具命令、输入、输出、错误和补丁各自显示。

工作区文件与聊天共用明暗主题语法高亮，优先读取代码围栏语言或文件扩展名。没有语言标注时根据片段猜测，无法识别时保留原文。Git 差异使用红绿底色和加减号。为避免长文件滚动卡顿，按 48 行分批着色，跨批次的多行注释或字符串可能显示不完整的颜色，超长压缩行所在批次使用纯文本。

## 功能范围

支持地址直连、二维码配对、私有中继、密码解锁、多台机器切换、项目与会话列表、搜索、重命名、归档、置顶、历史消息和实时更新。输入区支持模型、智能体和推理档位选择、附件、发送、停止、审批和问题回复。工作区包括工作状态、共享页面、Git 变更、文件、终端、浏览器入口和项目知识。提供中文和英文、深色和浅色主题。

以下能力仍有差异，不能视为上游完整功能等价。

- 未接入独立的手机云账户登录和后台推送。中继配对使用桌面端生成的二维码。
- 共享页面支持查看服务器收发列表、消息、摘要和计划，未实现完整的交互式 HTML、PIN 解锁和作答。浏览器入口调用系统浏览器。文件预览以文本为主。
- 部分高级设置只提供列表或只读信息。插件自定义界面、部分高级 Git 和目标操作、GitHub 仓库选择、语音听写及自定义工具交互尚未完整移植。
- Flutter 组件测试覆盖横屏、窄屏、平板、键盘、安全区和启动状态传递。Android 测试检查系统启动图、原生画布和动画时序。已对本机服务器做只读对接测试，并使用上游的配对码编码器和中继测试主机做回环联测。未用真实账号验证公网中继、相机扫码、消息发送、终端启动或设备帧率。

## 开发和构建

本次使用 Flutter 3.41.6、Dart 3.11.4、JDK 17、Android SDK 36 和 NDK 28.2.13676358。最后一条原生测试命令需要 JDK 21 才能运行 Android 16 及以上的 Robolectric 测试。请在执行该命令前将当前终端的 `JAVA_HOME` 指向 JDK 21。

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
./android/gradlew -p android :app:testReleaseUnitTest -Ptarget-platform=android-arm64
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`。`android/gradle.properties` 关闭 Flutter 插件默认附加的 ABI 列表，`android/app/build.gradle.kts` 显式限制 `arm64-v8a`。构建后可用 Android Build Tools 校验。

```sh
aapt dump badging build/app/outputs/flutter-apk/app-release.apk
apksigner verify --verbose build/app/outputs/flutter-apk/app-release.apk
zipalign -c -P 16 4 build/app/outputs/flutter-apk/app-release.apk
```

默认测试使用内存数据和本地模拟服务。可选 `--dart-define=OC_READONLY_SERVER=...` 对无需身份认证的本机 OpenChamber 服务执行只读测试。Windows 使用 `android\gradlew.bat` 运行上面的 Gradle 命令。源码包不含本机 SDK 路径、签名密钥或预览字体。

交互动效预览使用真实 Flutter 组件和模拟数据。给 `flutter test test/mobile_shell_test.dart test/conversation_test.dart` 传入 `PREVIEW_DIR`、`PREVIEW_FONT` 两个编译参数和 `--dart-define=RECORD_MOTION=true --dart-define=RECORD_GOAL=true` 即可导出逐帧图片。测试通过 `flutter/backgesture` 通道注入 Android 的开始、更新、取消和确认事件，覆盖双侧滑动、嵌套返回和手势撤回，不包含设备厂商绘制的系统提示。

预览时为 `flutter test test/mobile_shell_test.dart` 传入 `--dart-define=PREVIEW_DIR=输出目录绝对路径`、`--dart-define=PREVIEW_FONT=字体文件绝对路径` 和 `--dart-define=RECORD_STARTUP=true`，得到 `ready.png` 和 `ready-light.png`。将环境变量 `OC_PREVIEW_DIR` 设为同一目录，`OC_PREVIEW_FONT` 设为支持中文的字体文件路径。执行 Android 测试并在 `:app:testReleaseUnitTest` 后加 `--rerun`，即可导出原生动画关键帧。另设 `OC_PREVIEW_VIDEO=1` 和 `OC_PREVIEW_LIGHT=1`，可输出深浅色各 360 帧和快速启动的 108 帧。

### 可选的上游中继联测

使用 Node.js 24 和 OpenChamber v2.12.0 源码。在工程外建临时目录，安装 `tsx@4`、`ws@8` 和 `zod@4`，并将以下上游文件复制到该目录。

- `packages/web/package.json` 放到 `fixture/package.json`，`packages/web/server/lib/` 放到 `fixture/server/lib/`。
- `packages/ui/src/lib/` 中的 `connectionPayload.ts`、`p256Point.ts` 和 `pairingHeaders.ts` 放到 `fixture/ui/`。

在 Flutter 工程根目录执行 `flutter test --no-pub --dart-define=OC_RELAY_FIXTURE_DIR=临时目录绝对路径 test/relay_integration_test.dart`。测试在回环地址启动上游主机，使用一次性测试数据覆盖纯中继、混合配对、连接恢复、并发请求、SSE、WebSocket 和断线切换。

## 许可

移植代码使用 [MIT 许可](../LICENSE)。原版图标、启动标志、提供商标识和相关移植代码的许可见 [OpenChamber MIT 许可](../assets/OpenChamber-LICENSE)。启动动画的 AI 图标来自 [LobeHub Icons](https://github.com/lobehub/lobe-icons) 的 `@lobehub/icons-static-svg` 1.107.0，见 [LobeHub MIT 许可](../assets/LobeHub-LICENSE)。界面还包含上游图标集中使用的 [Remix Icon](../assets/RemixIcon-LICENSE)。各品牌标识归相应权利人所有。这是独立移植版，未由原项目签名发布。
