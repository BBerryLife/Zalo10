# Zalo10

**[English](../README.md)** · **[Tiếng Việt](README_VI.md)** · **[한국어](README_KO.md)** · **[日本語](README_JA.md)** · **[简体中文](README_ZH.md)**

![Version](https://img.shields.io/badge/version-1.7.3.0-blue)
![License](https://img.shields.io/badge/license-GPL%20v3.0-green)
![Platform](https://img.shields.io/badge/platform-BlackBerry%2010-orange)

**Ứng dụng Zalo native cho BlackBerry 10**

Zalo10 là ứng dụng nhắn tin Zalo được viết hoàn toàn bằng Cascades (C++/QML native), mang lại trải nghiệm mượt mà nhất cho BlackBerry 10.

> **Lưu ý:** Ứng dụng Zalo cho Android 4.3 đã ngừng hoạt động từ tháng 10-11/2024. Zalo10 là giải pháp thay thế dành cho người dùng BB10.

> [!CAUTION]
> **Miễn trừ trách nhiệm:** Zalo10 là dự án mã nguồn mở độc lập, **hoàn toàn phi thương mại** (không thu phí, không quảng cáo), phục vụ mục đích học tập và nghiên cứu khả năng tương tác giao thức trên phần cứng đời cũ. Dự án **không liên kết, không được bảo trợ hay chứng thực bởi VNG Corporation hoặc Zalo**. Xem mục "Pháp lý và ghi công" bên dưới để biết cam kết xử lý trong 72 giờ.

<p align="center">
  <img src="../splash1280x720.png" alt="Màn hình khởi động Zalo10">
</p>

---

## Tính năng

- Đăng nhập bằng mã QR từ ứng dụng Zalo chính thức trên điện thoại khác.
- Chat 1-1 và nhóm, danh bạ, lời mời kết bạn, quản lý nhóm.
- Gửi nhận ảnh, video, file, GIF, emoji và sticker.
- Tìm tin nhắn, thả cảm xúc, chuyển tiếp, bình chọn, tin nhắn nhanh, chụp màn hình.
- Đồng bộ tin nhắn từ điện thoại và tích hợp BlackBerry Hub.
- Bong bóng chat kiểu BBM (gộp hoặc tách), Compact Mode, Slim Chat View, Live Active Frame.
- Phím tắt (**T** lên đầu, **B** xuống cuối, **S** tìm kiếm trong danh sách) và cuộn tin nhắn bằng bàn phím vật lý.
- Đèn LED đỏ báo tin mới, tuỳ chọn tự bật loa ngoài khi nghe máy.
- Giao diện tiếng Việt, Trung giản thể, Hàn, Nhật.
- Gọi thoại và video 1:1. **Tính năng gọi còn thử nghiệm; chưa hỗ trợ gọi nhóm.**

---

## Yêu cầu

- **Hệ điều hành:** BlackBerry 10.3.x trở lên (khuyến nghị 10.3.3)
- **Thiết bị:** Phải được root

---

## Hướng dẫn cài đặt

Tải về bản mới nhất: [Zalo10-1_7_3_0.bar](https://github.com/BBerryLife/Zalo10/releases/download/1.7.3.0/Zalo10-1_7_3_0.bar)

1. Bật **Development Mode** trên thiết bị BB10
2. Tải tệp `.bar` về máy tính
3. Dùng **Sachesi**, **DBBT** hoặc **Bar Installer** để cài tệp `.bar` vào điện thoại
4. Mở ứng dụng, quét mã QR từ Zalo trên điện thoại chính của bạn và sử dụng!

---

## Ghi chú

- **Đăng nhập:** Hiện dùng web API / quét mã QR từ ứng dụng Zalo chính thức trên điện thoại khác
- **Menu:** Để mở Thông tin / Phản hồi / Cài đặt, vuốt xuống bằng **1 ngón tay từ cạnh trên màn hình**
- Zalo10 là ứng dụng **không chính thức**, không liên kết với Zalo

---

## Bảo mật và quyền riêng tư

> [!CAUTION]
> - **Phiên đăng nhập là thông tin xác thực.** Sau khi quét QR, Zalo10 lưu khóa phiên trên máy để bạn không phải đăng nhập lại. Ai có được chúng đều truy cập được tài khoản của bạn mà không cần mật khẩu. **Tuyệt đối không chia sẻ, đăng hay đính kèm** thư mục dữ liệu của ứng dụng, cơ sở dữ liệu tin nhắn cục bộ hoặc log thô lên Issue, diễn đàn hay nhóm chat. Hãy kiểm tra và che thông tin nhạy cảm trong log trước khi gửi. Nếu nghi ngờ bị lộ, hãy đăng xuất thiết bị ngay từ ứng dụng Zalo trên điện thoại chính.
> - **Chỉ kết nối máy chủ chính thức.** Zalo10 giao tiếp với máy chủ của Zalo bằng cùng giao thức web như Zalo Web. Ứng dụng không gửi nội dung tin nhắn đi nơi nào khác. Xem [`PRIVACY.md`](../PRIVACY.md) và [`TERMS.md`](../TERMS.md).
> - **Tự chịu rủi ro.** Zalo có thể hạn chế tài khoản dùng ứng dụng không chính thức. Tác giả cung cấp phần mềm không kèm bảo hành (xem GPL v3.0) và không chịu trách nhiệm về việc tài khoản bị hạn chế hay mất dữ liệu.

---

## Pháp lý và ghi công

Chân thành cảm ơn **VNG Corporation** và đội ngũ **Zalo** đã xây dựng nền tảng phục vụ hàng triệu người dùng.

- **Viết lại độc lập và nhãn hiệu:** Zalo10 được viết lại từ đầu bằng C++/Qt/QML dựa trên việc nghiên cứu giao thức Zalo Web có thể quan sát công khai, nhằm tương tác trên BlackBerry 10. Dự án không đóng gói hay phát hành lại ứng dụng Zalo chính thức hoặc mã nguồn của nó. `Zalo` và các logo thuộc về chủ sở hữu, dự án không tuyên bố quyền với chúng và chỉ dùng tên này để mô tả khả năng tương thích.
- **Thành phần và tài nguyên bên thứ ba:** Các thư viện được liệt kê bên dưới kèm giấy phép (văn bản giấy phép của bộ máy cuộc gọi nằm trong [`licenses/`](../licenses/)). Mọi tài liệu của bên thứ ba trong kho mã này thuộc về chủ sở hữu tương ứng và sẽ được **gỡ ngay lập tức** khi có yêu cầu.
- **Cam kết xử lý trong 72 giờ:** Mọi yêu cầu hợp lệ từ VNG Corporation, đại diện Zalo hoặc chủ sở hữu quyền, gửi qua **GitHub Issues** hoặc **berrylife2025@gmail.com**, sẽ được phản hồi và xử lý trong vòng **72 giờ**.
- **Giấy phép:** Zalo10 được phân phối theo **GNU GPL v3.0** (xem [`LICENSE.txt`](../LICENSE.txt)), phục vụ mục đích học tập và nghiên cứu kỹ thuật.

---

## Thư viện bên thứ ba và ghi công

Zalo10 được xây dựng trên nền tảng của các dự án sau:

| Dự án | Dùng cho | Giấy phép |
|---|---|---|
| [BB10 root](https://bb10.root.sx/) của Oleksandr | Giải pháp root giúp cài đặt và phát triển ứng dụng chưa ký trở lại. | - |
| [zca-js](https://github.com/RFS-ADRENO/zca-js) của RFS-ADRENO | Tài liệu tham khảo giao thức Zalo Web (API, ký và mã hóa yêu cầu, khung WebSocket). Không đóng gói: logic được viết lại bằng C++/Qt. | MIT |
| [XZ Embedded](https://tukaani.org/xz/embedded.html) | Giải nén luồng XZ khi đồng bộ tin nhắn từ điện thoại (đóng gói trong `src/third_party/xz`) | 0BSD |
| [libwebp](https://github.com/webmproject/libwebp) | Giải mã sticker WebP (bản tĩnh chỉ có bộ giải mã trong `src/third_party/webp`) | BSD-3-Clause |
| [OpenSSL](https://www.openssl.org/) | AES/RSA/MD5 và kết nối TLS 1.2/1.3 (API, WebSocket, đồng bộ điện thoại); OpenSSL 1.1.1w liên kết tĩnh từ `src/third_party/prebuilt` | OpenSSL License |
| [SQLite](https://www.sqlite.org/) | Cơ sở dữ liệu tin nhắn và danh bạ cục bộ, từ BB10 NDK | Public domain |
| [zlib](https://zlib.net/) | Giải nén khung WebSocket và phản hồi HTTP | zlib License |
| [Qt 4.8](https://doc.qt.io/archives/qt-4.8/) và framework BlackBerry 10 Cascades | Giao diện, mạng, phân tích JSON | LGPL / điều khoản BlackBerry SDK |
| Thành phần bộ máy cuộc gọi (`voice/`): Opus, SpeexDSP, FFmpeg, một thành phần MPL-2.0 và [zalo-for-linux](https://github.com/doandat943) của doandat943 và Việt Nam Linux Family | Gọi thoại/video | Opus, SpeexDSP, FFmpeg (LGPL-2.1), MPL-2.0, BSD-3-Clause: văn bản trong `licenses/` |

Cảm ơn tác giả của tất cả các dự án trên.

---

## Ủng hộ phát triển

Nếu bạn rộng lòng, hãy quyên góp để chúng tôi có tiền mua máy thật thay vì chỉ dùng trình giả lập. Chúng tôi được trả công bằng niềm tin và hy vọng ;-;

(Xem mục Giới thiệu trong ứng dụng để biết thêm chi tiết)
