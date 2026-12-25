# Zalo10

**[English](README.md)** · **[Tiếng Việt](docs/README_VI.md)** · **[한국어](docs/README_KO.md)** · **[日本語](docs/README_JA.md)** · **[简体中文](docs/README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.3.0-blue)
![License](https://img.shields.io/badge/license-GPL--3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**An unofficial native Zalo client for BlackBerry 10**

Zalo10 is an independent BlackBerry 10 client built with C++, Qt/QML, and the Cascades framework. It implements Zalo-compatible web services for legacy BlackBerry devices and is not an official Zalo application.

> **Compatibility notice:** Zalo10 depends on services and protocols controlled by Zalo. Changes on the service side may affect sign-in or individual features. Use it with that limitation in mind.

> [!CAUTION]
> Zalo10 is not affiliated with, endorsed by, or sponsored by VNG Corporation or Zalo. Zalo and related marks belong to their respective owners.

<p align="center">
  <img src="splash1280x720.png" alt="Zalo10 splash screen">
</p>

---

## Features

- QR-code sign-in using the official Zalo app on another phone.
- One-to-one and group conversations, contacts, friend requests, and group management.
- Photo, video, file, GIF, emoji, and sticker support.
- Message search, reactions, forwarding, polls, quick messages, and screen capture.
- Phone message synchronization and BlackBerry Hub integration.
- BBM-style chat bubbles (merged or separate), Compact Mode, Slim Chat View, and Live Active Frame.
- Keyboard shortcuts (**T** top, **B** bottom, **S** search in lists) and message scrolling with physical keyboards.
- Red LED alert for new messages, and an optional Speaker on Answer for calls.
- Vietnamese, Simplified Chinese, Korean, and Japanese translations.
- One-to-one voice and video calling. **Calling is experimental; group calls are not supported.**

Feature availability may depend on the Zalo service and the BlackBerry device.

## Requirements

- **OS:** BlackBerry 10.3.x or later; 10.3.3 is recommended.
- **Device:** A rooted BlackBerry 10 device is required.
- **Network:** An active internet connection.
- **Sign-in:** Access to the official Zalo app on another phone to scan the QR code.

## Download and install

The latest published release is **[1.7.3.0](https://github.com/BBerryLife/Zalo10/releases/tag/1.7.3.0)**.

[Download Zalo10-1_7_3_0.bar](https://github.com/BBerryLife/Zalo10/releases/download/1.7.3.0/Zalo10-1_7_3_0.bar)

1. Enable **Development Mode** on your BlackBerry 10 device.
2. Download the BAR package from the release link above.
3. Sideload the package using a compatible tool such as **Sachesi**, **DBBT**, or **Bar Installer**.
4. Open Zalo10 and scan the QR code with the official Zalo app on your other phone.

Installation and sideloading can vary by device and OS build. Make sure the device meets the requirements above before installing.

## Build from source

Zalo10 is a legacy BlackBerry 10 native project. Building it requires the BlackBerry 10 Native SDK / QNX Momentics toolchain with the Cascades and Qt 4.8 development components.

1. Clone the repository:

   ~~~bash
   git clone https://github.com/BBerryLife/Zalo10.git
   cd Zalo10
   ~~~

2. Import the Zalo10 project into the BlackBerry 10 Native SDK / QNX Momentics IDE.
3. Select a device build configuration, such as **Device-Release** or **Device-Debug**.
4. Build and package the application as a BAR file.

The repository also contains the **Zalo10Headless** companion service. The project build rules include this service for device configurations; keep it in the build and package flow rather than building only the UI executable.

## Usage notes

- To open **Info**, **Feedback**, or **Settings**, swipe down from the top edge of the screen with one finger.
- QR sign-in uses a session from Zalo. Treat session data as a password.
- Voice and video calls are experimental and currently limited to one-to-one calls.

## Security and privacy

> [!CAUTION]
> Your login session is sensitive. Zalo10 stores session information on the device so that you can stay signed in. Do not share the application's data directory, local message database, session files, or unredacted diagnostic logs. Anyone who obtains valid session data may be able to access your account.

Review the project policies before use:

- [Privacy Policy](PRIVACY.md)
- [Terms and Conditions](TERMS.md)

Zalo10 is an unofficial client. Zalo may change its services or restrict access by unofficial clients. Use the application at your own risk.

## Legal and acknowledgements

Zalo10 is an independent implementation for BlackBerry 10. It does not include or redistribute the official Zalo application. The Zalo name and logos are the property of their respective owners and are used only to identify service compatibility.

The project is distributed under the **GNU General Public License v3.0**. See [LICENSE.txt](LICENSE.txt) for the full license text.

Third-party components and their license notices are documented in the [licenses](licenses/) directory.

## Support development

For bug reports and feature requests, please use [GitHub Issues](https://github.com/BBerryLife/Zalo10/issues). Do not include passwords, QR login sessions, private databases, or unredacted logs in reports.
