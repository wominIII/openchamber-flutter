<p align="center">
  <strong>简体中文</strong>　·　<a href="README.en.md">English</a>　·　<a href="https://github.com/openchamber/openchamber">上游 OpenChamber</a>
</p>

<img src="docs/media/openchamber.png" width="100%" alt="OpenChamber Flutter · Android ARM64">

<p align="center">
  <strong>电脑上跑智能体，手机上接着聊、批复请求、审查代码。</strong>
</p>
<p align="center">
  <a href="https://github.com/wominIII/openchamber-flutter/releases/download/v2.12.0-flutter.20/OpenChamber-2.12.0-flutter-arm64-v8a.apk"><strong>下载 Android APK</strong></a>　·　<a href="https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20">版本说明与校验值</a>　·　<a href="docs/guide.zh-CN.md">使用与开发指南</a>　·　<a href="CONTRIBUTING.md">参与开发</a>
</p>
<p align="center">
  <a href="https://github.com/wominIII/openchamber-flutter/actions/workflows/android.yml"><img alt="Android CI" src="https://github.com/wominIII/openchamber-flutter/actions/workflows/android.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20"><img alt="Android 7.0+ · arm64-v8a" src="https://img.shields.io/badge/Android_7.0%2B-arm64--v8a-57895a?labelColor=282423"></a>
  <a href="pubspec.yaml"><img alt="Flutter 3.41.6" src="https://img.shields.io/badge/Flutter-3.41.6-3276a6?labelColor=282423"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-c4723f?labelColor=282423"></a>
</p>

**OpenChamber Flutter** 是基于 [OpenChamber v2.12.0](https://github.com/openchamber/openchamber/tree/v2.12.0) 的独立社区移植版。手机界面使用 Flutter，启动与连接动画由 Kotlin 和 Android Canvas 绘制。项目文件、模型配置和智能体仍在你的电脑上，手机通过正在运行的 OpenChamber 访问它们。

<img src="docs/media/preview-zh.png" width="100%" alt="同一个搜索修复任务的三个界面，依次为对话中的 Dart 代码、浅色模型选择器和 Git 行级差异">

## 第一次连接

1. **在电脑上打开 OpenChamber**，进入「设置 → 机器 → 连接设备 → 手机（二维码）」。同一局域网选择「仅家庭网络」，需要跨网络时选择「任何地方」并按提示开启私有中继。
2. **在 Android 手机上安装 [ARM64 预览版](https://github.com/wominIII/openchamber-flutter/releases/tag/v2.12.0-flutter.20)**，选择「扫描二维码」。也可以通过手机能访问的服务器地址连接。手机上的 `localhost` 指向手机自身。
3. **选一个已有会话**，即可查看电脑上的进度。下次启动会尝试重连最近的机器并恢复会话。

> [!NOTE]
> 当前开发预览为 `2.12.0+20`，要求 Android 7.0 及以上和 `arm64-v8a`。安装包使用独立包名 `dev.openchamber.openchamber_flutter`，可与官方版共存。Release 构建使用本项目开发者的本地调试证书签名，可覆盖安装本仓库的第 17 版和第 19 版。下载后可核对 [SHA-256](https://github.com/wominIII/openchamber-flutter/releases/download/v2.12.0-flutter.20/SHA256SUMS.txt)。

## 在手机上工作

| 位置 | 可以做什么 |
| --- | --- |
| 左侧会话 | 文件夹沿用电脑端项目色，未设颜色时按路径自动配色。支持搜索、折叠、置顶、重命名、归档和切换机器。 |
| 任务胶囊 | Android 16 及以上可在「设置 → 通知」开启[任务胶囊 · 流体云](docs/guide.zh-CN.md#任务胶囊与-oppo-流体云)。只显示本机发起的任务阶段，聊天内容保持私密。 |
| 聊天与输入栏 | 切换模型、智能体和思考档位，发送附件，审批请求。回复生成时可以继续输入，轻点小钟查看或撤回待发消息。 |
| 右侧工作区 | 查看 Git 差异、浏览文件、使用终端、查阅共享页面和项目笔记。长代码支持换行、复制和全屏阅读。 |
| 手势与显示 | 支持中英文、深浅色和减少动效。支持预测性返回的设备可滑到一半预览下层页面。平板可同时显示会话和工作区。 |

<details>
<summary><strong>第 20 版</strong> · 回复还在生成时，往上翻也能稳稳读完</summary>

往上翻阅时，新文字会留在下方，拖动和松手后的惯性滑动也能继续。滑回底部或点左下角的向下箭头，即可重新跟随回复。

<p align="center"><img src="docs/media/scroll.webp" width="730" alt="同一段回复持续生成时，左侧第 19 版文字上下跳动，右侧第 20 版保留阅读位置并跟随手指滚动"></p>

动图使用两版 Flutter 界面，模拟相同的中文回复和滑动手势。可以观察「午后的街巷」这一行的位置。

</details>

<details>
<summary><strong>看设置</strong> · 项目配色与任务胶囊</summary>

<p align="center">
  <img src="docs/media/folders.png" width="64%" alt="深浅色主题下，会话侧栏用不同颜色区分项目">
  <img src="docs/media/capsule.png" width="32%" alt="通知设置中的任务胶囊开关和测试按钮">
</p>

截图使用示例项目。任务胶囊默认关闭，开启后可点「测试 8 秒」。系统决定顶部胶囊或普通通知的展示方式，无需悬浮窗权限。

</details>

<details>
<summary><strong>看动图</strong> · 原生连接动画、模型切换与手势返回</summary>

<p align="center">
  <img src="docs/media/startup.webp" width="63%" alt="Android 原生伸缩盒盖动画的深色和浅色版本">
  <img src="docs/media/sessions.webp" width="31%" alt="切换模型与思考档位、展开文件夹、预览并取消返回">
</p>

演示使用真实 Android 和 Flutter 组件及模拟数据。连接时长随网络变化，动图不代表真机帧率。

</details>

<details>
<summary><strong>看细节</strong> · 目标模式、待发消息、代码高亮与平板布局</summary>

<p align="center"><img src="docs/media/goal.webp" width="53%" alt="开关目标模式并保留草稿"> <img src="docs/media/queue.png" width="43%" alt="输入栏内的待发计数"></p>
<p align="center"><img src="docs/media/code.png" width="31%" alt="Dart 语法高亮和补丁"> <img src="docs/media/tablet.png" width="66%" alt="平板上并排显示的会话、聊天与工作区"></p>

</details>

## 连接与边界

支持二维码配对、地址直连和私有中继。混合配对优先探测直连，必要时尝试中继。令牌存入 Android 安全存储，断线后不会自动重放写请求。只在可信局域网使用明文 HTTP，跨网络请使用 HTTPS 或私有中继。**不要公开配对二维码、令牌或终端记录。**

当前版本尚未接入独立云登录、后台推送和语音听写。浏览器入口使用系统浏览器，插件自定义界面、共享页面交互和部分高级 Git 操作仍有限制。详见[功能范围](docs/guide.zh-CN.md#功能范围)和[安全说明](SECURITY.md)。

## 开发者快速开始

使用 Flutter 3.41.6、Dart 3.11.4、JDK 17、Android SDK 36 和 NDK 28.2.13676358。只想构建当前客户端时，浅克隆即可跳过上游的大量历史对象。

```sh
git clone --depth 1 https://github.com/wominIII/openchamber-flutter.git
cd openchamber-flutter
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform android-arm64 --no-pub
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`。自行构建默认使用本机调试证书，与此处下载的 APK 签名可能不同。[原生测试、预览导出和上游联测](docs/guide.zh-CN.md#开发和构建) · [代码导览](CONTRIBUTING.md) · [提交问题](https://github.com/wominIII/openchamber-flutter/issues/new/choose)

## 上游与许可

本项目是 [openchamber/openchamber](https://github.com/openchamber/openchamber) 的社区代码分叉，保留了原版 `v2.12.0` 的[基准提交](https://github.com/openchamber/openchamber/commit/8b3079b45478bfd76d7d370b6588a8dcf0f2aa54)及其完整 Git 历史。该提交是[首个 Flutter 移植提交](https://github.com/wominIII/openchamber-flutter/commit/e5e820ded6ab621f895d44adff55adc2b51c1180)的直接父提交。本仓库在 GitHub 独立托管，由社区维护、构建和签名。上游的[桌面端和服务端源码](https://github.com/openchamber/openchamber/tree/v2.12.0/packages)仍可从原项目获取。

感谢 Bohdan Triapitsyn 和所有 OpenChamber 贡献者。移植代码采用 [MIT 许可](LICENSE)。图标、品牌标识与第三方资源见[来源及许可声明](THIRD_PARTY_NOTICES.md)。
