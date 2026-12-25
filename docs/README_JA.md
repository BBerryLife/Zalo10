# Zalo10

**[English](../README.md)** · **[Tiếng Việt](README_VI.md)** · **[한국어](README_KO.md)** · **[日本語](README_JA.md)** · **[简体中文](README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.3.0-blue)
![License](https://img.shields.io/badge/license-GPL%20v3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**BlackBerry 10 向けネイティブ Zalo クライアント**

Zalo10 は Cascades（ネイティブ C++/QML）だけで作られた Zalo メッセージングクライアントで、BlackBerry 10 で最も滑らかな操作感を目指しています。

> **注意:** Android 4.3 向けの Zalo アプリは 2024 年 10〜11 月から動作しなくなりました。Zalo10 は BB10 ユーザーのための代替アプリです。

> [!CAUTION]
> **免責事項:** Zalo10 は、旧型ハードウェアでの学習およびプロトコル互換性研究を目的とした独立のオープンソースプロジェクトで、**完全非営利**です（課金・広告なし）。**VNG Corporation および Zalo とは提携・後援・承認の関係にありません。** 72時間以内の対応方針は、下記「法的事項と謝辞」をご覧ください。

<p align="center">
  <img src="../splash1280x720.png" alt="Zalo10 スプラッシュ画面">
</p>

---

## 機能

- 別のスマートフォンの公式 Zalo アプリで QR コードを読み取ってログイン。
- 1対1とグループのチャット、連絡先、友達リクエスト、グループ管理。
- 写真、動画、ファイル、GIF、絵文字、スタンプに対応。
- メッセージ検索、リアクション、転送、投票、クイックメッセージ、画面キャプチャ。
- スマートフォンからのメッセージ同期と BlackBerry Hub 連携。
- BBM 風の吹き出し（結合または分割）、Compact Mode、Slim Chat View、Live Active Frame。
- ショートカットキー（**T** 先頭、**B** 末尾、**S** 一覧の検索）と物理キーボードでのスクロール。
- 新着メッセージの赤色 LED 通知、応答時にスピーカーをオンにする設定。
- ベトナム語、簡体字中国語、韓国語、日本語に対応。
- 1対1の音声・ビデオ通話。**通話は試験的な機能で、グループ通話には未対応です。**

---

## 動作要件

- **OS:** BlackBerry 10.3.x 以上（10.3.3 推奨）
- **端末:** ルート化が必須

---

## インストール手順

最新版のダウンロード: [Zalo10-1_7_3_0.bar](https://github.com/BBerryLife/Zalo10/releases/download/1.7.3.0/Zalo10-1_7_3_0.bar)

1. BB10 端末で **Development Mode**（開発モード）を有効にします
2. `.bar` ファイルをパソコンにダウンロードします
3. **Sachesi**、**DBBT**、または **Bar Installer** で `.bar` ファイルを端末にサイドロードします
4. アプリを開き、メインのスマートフォンの Zalo で QR コードを読み取れば完了です

---

## 補足

- **ログイン:** 現在は Web API 方式で、別のスマートフォンの公式 Zalo アプリから QR コードを読み取ります
- **メニュー:** 情報 / フィードバック / 設定は、**画面上端から指 1 本で下にスワイプ**して開きます
- Zalo10 は **非公式** アプリであり、Zalo とは無関係です

---

## セキュリティとプライバシー

> [!CAUTION]
> - **ログインセッションは認証情報です。** QR コードを読み取ると、Zalo10 はログイン状態を保つためにセッション鍵を端末に保存します。これを入手した人は、パスワードなしでアカウントにアクセスできます。アプリのデータフォルダ、ローカルのメッセージデータベース、生のログを Issue・掲示板・チャットに**絶対に共有・投稿・添付しないでください。** ログを共有する前に機密情報を伏せてください。漏洩が疑われる場合は、メインのスマートフォンの Zalo アプリからただちにこの端末をログアウトしてください。
> - **通信先は公式サーバーのみです。** Zalo10 は Zalo Web と同じ Web プロトコルで Zalo のサーバーとだけ通信し、メッセージ内容をほかへ送信しません。[`PRIVACY.md`](../PRIVACY.md) と [`TERMS.md`](../TERMS.md) もご覧ください。
> - **自己責任でご利用ください。** 非公式クライアントを使うアカウントは Zalo により制限される可能性があります。作者は本ソフトウェアを無保証で提供し（GPL v3.0 参照）、アカウントの制限やデータ損失について責任を負いません。

---

## 法的事項と謝辞

数百万人が利用するプラットフォームを築いた **VNG Corporation** と **Zalo** チームに感謝いたします。

- **独自実装と商標について:** Zalo10 は、BlackBerry 10 での互換性を目的に、公開的に観察できる Zalo Web プロトコルを調査したうえで、C++/Qt/QML でゼロから書かれています。公式 Zalo アプリやそのソースコードは含まず、再配布もしていません。`Zalo` 名称およびロゴは各権利者に帰属し、本プロジェクトは権利を主張せず、互換対象を示す記述的用途にのみ使用します。
- **第三者の構成要素と素材:** ライブラリは下表にライセンスとともに記載しています（通話エンジンのライセンス全文は [`licenses/`](../licenses/)）。本リポジトリ内の第三者素材は各権利者に帰属し、要請があり次第**直ちに削除**します。
- **72時間以内の対応方針:** VNG Corporation、Zalo の代表者、または権利者からの正当な要請は、**GitHub Issues** または **berrylife2025@gmail.com** 宛てに届いた場合、**72時間以内**に回答・対応します。
- **ライセンス:** Zalo10 は、学習およびエンジニアリング研究の目的で **GNU GPL v3.0**（[`LICENSE.txt`](../LICENSE.txt)）の下で配布されます。

---

## サードパーティライブラリとクレジット

Zalo10 は次のプロジェクトの上に成り立っています。

| プロジェクト | 用途 | ライセンス |
|---|---|---|
| Oleksandr 氏の [BB10 root](https://bb10.root.sx/) | 未署名アプリのインストールと開発を再び可能にするルート化手段 | - |
| RFS-ADRENO 氏の [zca-js](https://github.com/RFS-ADRENO/zca-js) | Zalo Web プロトコル（API、リクエスト署名・暗号化、WebSocket フレーム）の参照資料。同梱はせず、ロジックを C++/Qt で再実装 | MIT |
| [XZ Embedded](https://tukaani.org/xz/embedded.html) | スマートフォンからのメッセージ同期における XZ ストリームの展開（`src/third_party/xz` に同梱） | 0BSD |
| [libwebp](https://github.com/webmproject/libwebp) | WebP スタンプのデコード（`src/third_party/webp` のデコーダのみの静的ビルド） | BSD-3-Clause |
| [OpenSSL](https://www.openssl.org/) | AES/RSA/MD5 および TLS 1.2/1.3 接続（API、WebSocket、端末同期）。`src/third_party/prebuilt` の OpenSSL 1.1.1w を静的リンク | OpenSSL License |
| [SQLite](https://www.sqlite.org/) | ローカルのメッセージ・連絡先データベース（BB10 NDK 付属） | Public domain |
| [zlib](https://zlib.net/) | 圧縮された WebSocket フレームと HTTP 応答の展開 | zlib License |
| [Qt 4.8](https://doc.qt.io/archives/qt-4.8/) と BlackBerry 10 Cascades フレームワーク | UI、ネットワーク、JSON 解析 | LGPL / BlackBerry SDK 規約 |
| 通話エンジンの構成要素（`voice/`）: Opus、SpeexDSP、FFmpeg、MPL-2.0 の構成要素、doandat943 氏と Việt Nam Linux Family の [zalo-for-linux](https://github.com/doandat943) | 音声／ビデオ通話 | Opus、SpeexDSP、FFmpeg（LGPL-2.1）、MPL-2.0、BSD-3-Clause: 全文は `licenses/` |

すべてのプロジェクトの作者の皆さまに感謝します。

---

## 開発支援

もしご支援いただけるなら、シミュレーターではなく実機でテストできるよう、テスト端末の購入にご協力ください。私たちの報酬は信頼と希望です ;-;

（詳細はアプリの「情報」画面をご覧ください）
