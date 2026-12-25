# Zalo10

**[English](../README.md)** · **[Tiếng Việt](README_VI.md)** · **[한국어](README_KO.md)** · **[日本語](README_JA.md)** · **[简体中文](README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.3.0-blue)
![License](https://img.shields.io/badge/license-GPL%20v3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**适用于 BlackBerry 10 的原生 Zalo 客户端**

Zalo10 是完全使用 Cascades（原生 C++/QML）构建的 Zalo 即时通讯客户端，为 BlackBerry 10 带来最流畅的使用体验。

> **说明：** 适用于 Android 4.3 的 Zalo 应用自 2024 年 10–11 月起已无法使用。Zalo10 是面向 BB10 用户的替代方案。

> [!CAUTION]
> **免责声明：** Zalo10 是一个独立的开源项目，仅用于旧款硬件上的技术学习与协议互操作性研究，**100% 非商业**（无收费、无广告）。本项目**与 VNG Corporation 或 Zalo 无任何关联，也未获其认可或赞助**。72 小时响应承诺详见下文“法律声明与致谢”。

<p align="center">
  <img src="../splash1280x720.png" alt="Zalo10 启动画面">
</p>

---

## 功能

- 使用另一部手机上的官方 Zalo 应用扫描二维码登录。
- 单聊与群聊、联系人、好友请求、群组管理。
- 支持照片、视频、文件、GIF、表情和贴纸。
- 消息搜索、表情回应、转发、投票、快捷消息、屏幕截图。
- 从手机同步消息，集成 BlackBerry Hub。
- BBM 风格气泡（合并或分开）、Compact Mode、Slim Chat View、Live Active Frame。
- 快捷键（**T** 顶部，**B** 底部，**S** 在列表中搜索），支持用实体键盘滚动消息。
- 新消息红色 LED 提醒，可选接听时自动打开扬声器。
- 支持越南语、简体中文、韩语、日语界面。
- 单人语音和视频通话。**通话为实验功能，暂不支持群通话。**

---

## 系统要求

- **系统：** BlackBerry 10.3.x 或更高版本（推荐 10.3.3）
- **设备：** 必须已 Root

---

## 安装指南

下载最新版本: [Zalo10-1_7_3_0.bar](https://github.com/BBerryLife/Zalo10/releases/download/1.7.3.0/Zalo10-1_7_3_0.bar)

1. 在 BB10 设备上开启 **Development Mode（开发模式）**
2. 将 `.bar` 文件下载到电脑
3. 使用 **Sachesi**、**DBBT** 或 **Bar Installer** 将 `.bar` 文件侧载到手机
4. 打开应用，用主手机上的 Zalo 扫描二维码即可使用

---

## 说明

- **登录：** 目前使用 Web API，通过另一部手机上的官方 Zalo 应用扫描二维码登录
- **菜单：** 打开 信息 / 反馈 / 设置，请用**一根手指从屏幕顶部边缘向下滑动**
- Zalo10 是**非官方**应用，与 Zalo 官方无关

---

## 安全与隐私

> [!CAUTION]
> - **登录会话就是凭证。** 扫码后，Zalo10 会把会话密钥保存在设备上以保持登录。任何人获得它们，都可以不用密码访问您的账号。**切勿分享、发布或附带**应用数据文件夹、本地消息数据库或原始日志到 Issue、论坛或聊天群。分享日志前请先检查并遮盖敏感信息。如怀疑泄露，请立即在主手机的 Zalo 应用中退出该设备的登录。
> - **仅连接官方服务器。** Zalo10 使用与 Zalo Web 相同的网页协议，只与 Zalo 自己的服务器通信，不会把消息内容发送到其他地方。详见 [`PRIVACY.md`](../PRIVACY.md) 与 [`TERMS.md`](../TERMS.md)。
> - **风险自负。** 使用非官方客户端的账号可能被 Zalo 限制。作者按“现状”提供本软件，不提供任何担保（见 GPL v3.0），对账号受限或数据丢失不承担责任。

---

## 法律声明与致谢

衷心感谢 **VNG Corporation** 与 **Zalo** 团队打造了服务数百万用户的平台。

- **独立重写与商标声明：** Zalo10 基于对公开可观察的 Zalo Web 协议的研究，使用 C++/Qt/QML 从零编写，目的是在 BlackBerry 10 上实现互操作。本项目不包含也不再分发官方 Zalo 应用或其源代码。`Zalo` 名称及标识归其权利人所有，本项目不主张任何权利，仅作兼容性的描述性说明。
- **第三方组件与素材：** 所用库及其许可证见下表（通话引擎的许可证全文位于 [`licenses/`](../licenses/)）。本仓库中的任何第三方素材均归各自权利人所有，一经要求将**立即移除**。
- **72 小时响应承诺：** VNG Corporation、Zalo 代表或权利人通过 **GitHub Issues** 或 **berrylife2025@gmail.com** 提出的合法请求，将在 **72 小时内**答复并处理。
- **许可证：** Zalo10 基于 **GNU GPL v3.0**（见 [`LICENSE.txt`](../LICENSE.txt)）分发，用于学习与工程研究。

---

## 第三方库与致谢

Zalo10 建立在以下项目之上：

| 项目 | 用途 | 许可证 |
|---|---|---|
| Oleksandr 的 [BB10 root](https://bb10.root.sx/) | 提供 Root 方案，使未签名应用得以再次安装与开发 | - |
| RFS-ADRENO 的 [zca-js](https://github.com/RFS-ADRENO/zca-js) | Zalo Web 协议（API、请求签名与加密、WebSocket 帧）的参考资料。未打包：其逻辑已用 C++/Qt 重新实现 | MIT |
| [XZ Embedded](https://tukaani.org/xz/embedded.html) | 手机消息同步中解压 XZ 数据流（打包于 `src/third_party/xz`） | 0BSD |
| [libwebp](https://github.com/webmproject/libwebp) | 解码 WebP 贴纸（`src/third_party/webp` 中仅含解码器的静态构建） | BSD-3-Clause |
| [OpenSSL](https://www.openssl.org/) | AES/RSA/MD5 与 TLS 1.2/1.3 连接（API、WebSocket、手机同步）；静态链接 `src/third_party/prebuilt` 中的 OpenSSL 1.1.1w | OpenSSL License |
| [SQLite](https://www.sqlite.org/) | 本地消息与联系人数据库（来自 BB10 NDK） | Public domain |
| [zlib](https://zlib.net/) | 解压压缩的 WebSocket 帧与 HTTP 响应 | zlib License |
| [Qt 4.8](https://doc.qt.io/archives/qt-4.8/) 与 BlackBerry 10 Cascades 框架 | 界面、网络、JSON 解析 | LGPL / BlackBerry SDK 条款 |
| 通话引擎组件（`voice/`）：Opus、SpeexDSP、FFmpeg、一个 MPL-2.0 组件，以及 doandat943 与 Việt Nam Linux Family 的 [zalo-for-linux](https://github.com/doandat943) | 语音/视频通话 | Opus、SpeexDSP、FFmpeg（LGPL-2.1）、MPL-2.0、BSD-3-Clause：全文见 `licenses/` |

感谢以上所有项目的作者。

---

## 支持开发

如果您愿意，欢迎捐助，帮助我们购买真机用于测试，而不是只依赖模拟器。我们的报酬是信任与希望 ;-;

（更多详情请查看应用内的“关于”页面）
