# 安全报告 · Security

请通过 [GitHub 私密漏洞报告](https://github.com/wominIII/openchamber-flutter/security/advisories/new) 提交 Android 客户端的安全问题。公开 Issue 只用于一般错误和功能建议。请提供版本号、触发条件、影响范围和可使用测试数据复现的步骤。

Report suspected security issues in this port through [GitHub private vulnerability reporting](https://github.com/wominIII/openchamber-flutter/security/advisories/new). Include the app build, Android version, connection mode, impact and a reproduction using disposable test data. For a server issue, follow the [upstream security policy](https://github.com/openchamber/openchamber/security/policy).

## 保护设备与凭据 · Protect your device and credentials

- 二维码可以授予设备访问权限。只扫描自己信任的电脑生成的配对码。凭据意外泄露时，请在主机上撤销相应授权，重新配对。
- Redact QR images, passwords, bearer tokens, cookies, proxy headers, private URLs, project paths, terminal history and chat content from all reports. Revoke exposed credentials on the host.
- Use HTTPS or Private Relay over untrusted networks. Plain HTTP exposes traffic to the network. Keep direct HTTP access on a trusted LAN.
- 本项目的包名是 `dev.openchamber.openchamber_flutter`。请从本仓库的 [Releases](https://github.com/wominIII/openchamber-flutter/releases) 下载并对照 SHA-256。预览包使用本地 Android 调试证书，开发者自行构建时应保管自己的签名密钥。
- Published previews use a local Android debug certificate. The SHA-256 file checks download integrity. Signing keys and device credentials are never distributed with the source.
