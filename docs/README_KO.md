# Zalo10

**[English](../README.md)** · **[Tiếng Việt](README_VI.md)** · **[한국어](README_KO.md)** · **[日本語](README_JA.md)** · **[简体中文](README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.3.0-blue)
![License](https://img.shields.io/badge/license-GPL%20v3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**BlackBerry 10용 네이티브 Zalo 클라이언트**

Zalo10은 Cascades(네이티브 C++/QML)로 처음부터 끝까지 만든 Zalo 메신저 클라이언트로, BlackBerry 10에서 가장 부드러운 사용 경험을 제공합니다.

> **참고:** Android 4.3용 Zalo 앱은 2024년 10~11월부터 작동하지 않습니다. Zalo10은 BB10 사용자를 위한 대체 앱입니다.

> [!CAUTION]
> **면책 조항:** Zalo10은 구형 하드웨어에서의 교육 및 프로토콜 상호운용성 연구를 위한 독립 오픈소스 프로젝트로, **100% 비상업적**입니다(요금·광고 없음). **VNG Corporation 및 Zalo와 제휴, 후원, 승인 관계가 없습니다.** 72시간 내 조치 약속은 아래 "법적 고지 및 감사의 말"을 참고하십시오.

<p align="center">
  <img src="../splash1280x720.png" alt="Zalo10 스플래시 화면">
</p>

---

## 기능

- 다른 휴대폰의 공식 Zalo 앱으로 QR 코드 로그인.
- 1:1 및 그룹 대화, 연락처, 친구 요청, 그룹 관리.
- 사진, 동영상, 파일, GIF, 이모지, 스티커 지원.
- 메시지 검색, 반응, 전달, 투표, 빠른 메시지, 화면 캡처.
- 휴대폰 메시지 동기화 및 BlackBerry Hub 연동.
- BBM 스타일 말풍선(병합 또는 분리), Compact Mode, Slim Chat View, Live Active Frame.
- 단축키(**T** 맨 위, **B** 맨 아래, **S** 목록 검색)와 물리 키보드로 메시지 스크롤.
- 새 메시지 빨간색 LED 알림, 전화 받을 때 스피커 켜기 옵션.
- 베트남어, 중국어 간체, 한국어, 일본어 번역.
- 1:1 음성 및 영상 통화. **통화는 실험 기능이며 그룹 통화는 지원하지 않습니다.**

---

## 요구 사항

- **OS:** BlackBerry 10.3.x 이상 (10.3.3 권장)
- **기기:** 루팅 필수

---

## 설치 방법

최신 버전 다운로드: [Zalo10-1_7_3_0.bar](https://github.com/BBerryLife/Zalo10/releases/download/1.7.3.0/Zalo10-1_7_3_0.bar)

1. BB10 기기에서 **개발자 모드(Development Mode)**를 켭니다
2. `.bar` 파일을 컴퓨터에 내려받습니다
3. **Sachesi**, **DBBT** 또는 **Bar Installer**로 `.bar` 파일을 휴대폰에 설치합니다
4. 앱을 열고 메인 휴대폰의 Zalo에서 QR 코드를 스캔하면 끝!

---

## 참고 사항

- **로그인:** 현재 웹 API 방식이며, 다른 휴대폰의 공식 Zalo 앱에서 QR 코드를 스캔합니다
- **메뉴:** 정보 / 피드백 / 설정은 **화면 위쪽 가장자리에서 손가락 1개로 아래로 쓸어** 엽니다
- Zalo10은 **비공식** 앱이며 Zalo와 무관합니다

---

## 보안 및 개인정보 보호

> [!CAUTION]
> - **로그인 세션은 인증 정보입니다.** QR 스캔 후 Zalo10은 로그인 유지를 위해 세션 키를 기기에 저장합니다. 이를 입수한 사람은 비밀번호 없이 계정에 접근할 수 있습니다. 앱 데이터 폴더, 로컬 메시지 데이터베이스, 원본 로그를 Issue·포럼·채팅에 **절대 공유하거나 게시·첨부하지 마십시오.** 로그를 공유하기 전에는 민감한 정보를 지우십시오. 유출이 의심되면 메인 휴대폰의 Zalo 앱에서 즉시 해당 기기를 로그아웃하십시오.
> - **공식 서버만 사용합니다.** Zalo10은 Zalo Web과 동일한 웹 프로토콜로 Zalo 서버와만 통신하며, 메시지 내용을 다른 곳으로 보내지 않습니다. [`PRIVACY.md`](../PRIVACY.md)와 [`TERMS.md`](../TERMS.md)를 참고하십시오.
> - **사용에 따른 위험은 사용자 본인에게 있습니다.** 비공식 클라이언트를 사용하는 계정은 Zalo에 의해 제한될 수 있습니다. 작성자는 이 소프트웨어를 무보증으로 제공하며(GPL v3.0 참조), 계정 제한이나 데이터 손실에 대해 책임지지 않습니다.

---

## 법적 고지 및 감사의 말

수백만 명이 사용하는 플랫폼을 만든 **VNG Corporation**과 **Zalo** 팀에 감사드립니다.

- **독자 구현 및 상표권 안내:** Zalo10은 BlackBerry 10에서의 상호운용을 위해 공개적으로 관찰 가능한 Zalo Web 프로토콜을 연구하여 C++/Qt/QML로 처음부터 작성했습니다. 공식 Zalo 앱이나 그 소스 코드를 포함하거나 재배포하지 않습니다. `Zalo` 및 로고의 권리는 각 소유자에게 있으며, 본 프로젝트는 권리를 주장하지 않고 호환 대상을 설명하는 용도로만 사용합니다.
- **제3자 구성 요소 및 자산:** 라이브러리는 아래에 라이선스와 함께 나열되어 있습니다(통화 엔진 라이선스 전문은 [`licenses/`](../licenses/)). 이 저장소의 모든 제3자 자료는 각 권리자에게 귀속되며, 요청 시 **즉시 삭제**합니다.
- **72시간 내 조치 약속:** VNG Corporation, Zalo 대리인 또는 권리자의 모든 정당한 요청은 **GitHub Issues** 또는 **berrylife2025@gmail.com**으로 접수되면 **72시간 이내**에 회신하고 조치합니다.
- **라이선스:** Zalo10은 교육 및 엔지니어링 연구 목적으로 **GNU GPL v3.0**([`LICENSE.txt`](../LICENSE.txt))에 따라 배포됩니다.

---

## 서드파티 라이브러리 및 크레딧

Zalo10은 다음 프로젝트들 위에 만들어졌습니다.

| 프로젝트 | 용도 | 라이선스 |
|---|---|---|
| Oleksandr의 [BB10 root](https://bb10.root.sx/) | 서명되지 않은 앱을 다시 설치·개발할 수 있게 해 주는 루팅 솔루션 | - |
| RFS-ADRENO의 [zca-js](https://github.com/RFS-ADRENO/zca-js) | Zalo Web 프로토콜(API, 요청 서명·암호화, WebSocket 프레임) 참고 자료. 포함하지 않으며 로직을 C++/Qt로 재구현 | MIT |
| [XZ Embedded](https://tukaani.org/xz/embedded.html) | 휴대폰 메시지 동기화의 XZ 스트림 압축 해제 (`src/third_party/xz`에 포함) | 0BSD |
| [libwebp](https://github.com/webmproject/libwebp) | WebP 스티커 디코딩 (`src/third_party/webp`의 디코더 전용 정적 빌드) | BSD-3-Clause |
| [OpenSSL](https://www.openssl.org/) | AES/RSA/MD5 및 TLS 1.2/1.3 연결 (API, WebSocket, 휴대폰 동기화). `src/third_party/prebuilt`의 OpenSSL 1.1.1w 정적 링크 | OpenSSL License |
| [SQLite](https://www.sqlite.org/) | 로컬 메시지·연락처 데이터베이스 (BB10 NDK 제공) | Public domain |
| [zlib](https://zlib.net/) | 압축된 WebSocket 프레임 및 HTTP 응답 해제 | zlib License |
| [Qt 4.8](https://doc.qt.io/archives/qt-4.8/) 및 BlackBerry 10 Cascades 프레임워크 | UI, 네트워크, JSON 파싱 | LGPL / BlackBerry SDK 약관 |
| 통화 엔진 구성 요소(`voice/`): Opus, SpeexDSP, FFmpeg, MPL-2.0 구성 요소, doandat943 및 Việt Nam Linux Family의 [zalo-for-linux](https://github.com/doandat943) | 음성/영상 통화 | Opus, SpeexDSP, FFmpeg(LGPL-2.1), MPL-2.0, BSD-3-Clause: 전문은 `licenses/` |

모든 프로젝트의 저자분들께 감사드립니다.

---

## 개발 후원

여유가 되신다면 시뮬레이터 대신 실제 테스트 기기를 마련할 수 있도록 후원해 주세요. 저희는 신뢰와 희망으로 보수를 받습니다 ;-;

(자세한 내용은 앱의 정보 화면을 참고하십시오)
