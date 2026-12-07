# Zalo10

**[English](README.md)** · **[Tiếng Việt](docs/README_VI.md)** · **[한국어](docs/README_KO.md)** · **[日本語](docs/README_JA.md)** · **[简体中文](docs/README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.0.0-blue)
![License](https://img.shields.io/badge/license-GPL%20v3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**Native Zalo Client for BlackBerry 10**

Zalo10 is a Zalo messaging client built entirely with Cascades (Native C++/QML), delivering the smoothest experience for BlackBerry 10.

> **Note:** The Zalo app for Android 4.3 has been dead since October-November 2024. Zalo10 is the replacement for BB10 users.

> [!CAUTION]
> **Disclaimer:** Zalo10 is an independent, **100% non-commercial** open-source project (no fees, no ads), made for education and protocol-interoperability research on legacy hardware. It is **not affiliated with, endorsed by, or sponsored by VNG Corporation or Zalo**. See [Legal & Acknowledgements](#legal--acknowledgements) for the 72-hour takedown commitment.

<p align="center">
  <img src="splash1280x720.png" alt="Zalo10 splash screen">
</p>

---

## Requirements

- **OS:** BlackBerry 10.3.x or higher (10.3.3 recommended)
- **Device:** Must be rooted

---

## Installation Guide

1. Enable **Development Mode** on your BB10 device
2. Download the `.bar` file to your computer
3. Use **Sachesi**, **DBBT**, or **Bar Installer** to sideload the `.bar` file to your phone
4. Open the app, scan the QR code from Zalo on your main phone, and enjoy!

---

## Notes

- **Login:** Currently uses web API / QR code scanning from the official Zalo app on another phone
- **Menu:** To access Info / Feedback / Settings, swipe down with **1 finger from the top edge of the screen**
- Zalo10 is an **unofficial** app, not affiliated with Zalo Official.

---

## Security & Privacy

> [!CAUTION]
> - **Your login session is a credential.** After you scan the QR code, Zalo10 keeps the session keys on the device so you stay signed in. Anyone who obtains them can access your account without a password. **Never share, post, or attach** the app's data folder, its local message database, or raw logs in an Issue, forum, or chat. Review and redact logs before sharing them. If you think they leaked, sign the device out immediately from the Zalo app on your main phone.
> - **Official servers only.** Zalo10 talks to Zalo's own servers using the same web protocol as Zalo Web. Message content is not sent anywhere else by the app. See [`PRIVACY.md`](docs/PRIVACY.md) and [`TERMS.md`](docs/TERMS.md).
> - **Use at your own risk.** Zalo may restrict accounts that use unofficial clients. The author provides this software without warranty (see the GPL v3.0) and is not responsible for any account restriction or data loss.

---

## Legal & Acknowledgements

We thank **VNG Corporation** and the **Zalo** team for building the platform used by millions of people.

- **Independent reimplementation & trademarks:** Zalo10 is written from scratch in C++/Qt/QML from a study of the publicly observable Zalo Web protocol, for interoperability on BlackBerry 10. It does not bundle or redistribute the official Zalo app or its source code. `Zalo` and its logos belong to their owners, are not claimed by this project, and are used only to describe what the app is compatible with.
- **Third-party components & assets:** Libraries are listed below with their licenses (call-engine license texts are in [`licenses-voice/`](docs/licenses-voice/)). Any third-party material in this repository belongs to its respective owners and will be **removed immediately** upon request.
- **72-hour takedown commitment:** Any legitimate request from VNG Corporation, Zalo representatives, or a rights holder, sent through **GitHub Issues** or to **berrylife2025@gmail.com**, will receive a response and action within **72 hours**.
- **License:** Zalo10 is distributed under the **GNU GPL v3.0** (see [`LICENSE`](LICENSE)), for educational and engineering research purposes.

---

## Third-Party Libraries & Credits

Zalo10 stands on the shoulders of these projects:

| Project | Used for | License |
|---|---|---|
| [BB10 root](https://bb10.root.sx/) by Oleksandr | Providing the rooting solution that enables the installation and development of unsigned applications once again. | - |
| [zca-js](https://github.com/RFS-ADRENO/zca-js) by RFS-ADRENO | Reference for the Zalo Web protocol (API endpoints, request signing and encryption, WebSocket frames). Not bundled: its logic is reimplemented in C++/Qt. | MIT |
| [XZ Embedded](https://tukaani.org/xz/embedded.html) | Decompressing the XZ stream in phone message sync (bundled in `src/third_party/xz`) | 0BSD |
| [libwebp](https://github.com/webmproject/libwebp) | Decoding WebP stickers (decoder-only static build in `src/third_party/webp`) | BSD-3-Clause |
| [OpenSSL](https://www.openssl.org/) | AES/RSA/MD5 and the TLS 1.2/1.3 connections (API, WebSocket, phone sync); OpenSSL 1.1.1w linked statically from `src/third_party/prebuilt` | OpenSSL License |
| [SQLite](https://www.sqlite.org/) | Local message and contact database, from the BB10 NDK | Public domain |
| [zlib](https://zlib.net/) | Inflating compressed WebSocket frames and HTTP responses | zlib License |
| [Qt 4.8](https://doc.qt.io/archives/qt-4.8/) and the BlackBerry 10 Cascades framework | UI, networking, JSON parsing | LGPL / BlackBerry SDK terms |
| Call engine components (`voice/`): Opus, SpeexDSP, FFmpeg, an MPL-2.0 component, and [zalo-for-linux](https://github.com/doandat943) by doandat943 and Việt Nam Linux Family | Voice/video calling | Opus, SpeexDSP, FFmpeg (LGPL-2.1), MPL-2.0, BSD-3-Clause: texts in `docs/licenses-voice/` |

Thanks to the authors of all these projects.

---

## Support Development

If you're feeling generous, you can donate to help us afford test devices instead of relying on the simulator. We're paid with trust and hope ;-;

(See the About section in the app for more details)
