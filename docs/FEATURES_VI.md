# Tính năng của Zalo10

[← Quay lại README](README_VI.md)

Danh sách dựa trên mã nguồn hiện tại ở nhánh `main`, nên một số mục có thể chưa có trong bản BAR đã phát hành. Tính năng còn phụ thuộc vào dịch vụ Zalo và thiết bị.

## Đã có

### Tài khoản và đăng nhập

- Đăng nhập bằng mã QR từ ứng dụng Zalo chính thức trên điện thoại khác; phiên được lưu trên máy.
- Hồ sơ cá nhân: xem, đổi ảnh đại diện, sửa tiểu sử (trạng thái).
- Hồ sơ liên hệ: tiểu sử, giới tính, sinh nhật, hoạt động gần nhất, ngày tham gia, thông tin doanh nghiệp.
- Trạng thái trực tuyến và lần truy cập cuối.
- Đăng xuất.

### Trò chuyện và tin nhắn

- Chat 1-1 và nhóm; hội thoại ghim nằm trên đầu; lọc theo Tất cả, Chat, Nhóm, Chưa đọc.
- Gửi văn bản, trả lời trích dẫn, chuyển tiếp, sao chép, chia sẻ sang ứng dụng khác, thả cảm xúc.
- Thu hồi tin của mình; xoá phía mình; gửi lại tin lỗi.
- Trạng thái tin: đang gửi, đã gửi, đã nhận, đã xem, lỗi.
- Đồng bộ đã đọc/chưa đọc với Zalo, đánh dấu đọc tất cả, xoá hội thoại, xoá lịch sử, tắt thông báo.
- Tìm trong cuộc trò chuyện; tải tin cũ hơn.
- Tin nhắn nhanh (gồm cả mẫu tải từ tài khoản).
- Tuỳ chọn vẫn hiện tin đã thu hồi kèm nhãn "đã thu hồi".

### Phương tiện và đính kèm

- Gửi ảnh, video, file, nhạc, GIF và tin nhắn thoại.
- Gửi vị trí dưới dạng liên kết Google Maps, gửi danh thiếp trên máy dưới dạng file vCard.
- Nhận ảnh, video, file, thẻ liên kết, sticker và nhật ký cuộc gọi; xem và lưu ảnh.
- Sticker Zalo có tìm kiếm, gói thêm từ Sticker Shop, bảng emoji có biểu tượng BBM.
- Capture Screen kèm công cụ vẽ và chèn chữ.
- Chia sẻ ảnh, video, âm thanh từ ứng dụng khác vào Zalo10.

### Danh bạ và nhóm

- Danh bạ, tìm người bằng số điện thoại, gửi hoặc huỷ lời mời kết bạn.
- Lời mời: chấp nhận, từ chối, chấp nhận tất cả.
- Chặn và bỏ chặn.
- Tạo nhóm, thêm thành viên, đổi tên, đổi ảnh nhóm, rời nhóm, sao chép link nhóm.
- Xem thành viên và cài đặt nhóm.
- Bảng tin nhóm: ghim tin nhắn, tạo ghi chú và bình chọn, bỏ phiếu, xem người bầu.

### Cuộc gọi (thử nghiệm)

- Gọi thoại và video 1-1, có tắt mic và loa ngoài.
- Nhận cuộc gọi khi ứng dụng thu nhỏ, đã đóng hoặc màn hình khoá; tuỳ chọn tự bật loa ngoài khi nghe.

### Tích hợp BlackBerry 10

- Dịch vụ chạy nền nhận tin và cuộc gọi khi ứng dụng đã đóng.
- BlackBerry Hub: thông báo, thẻ Trả lời, đánh dấu đọc/chưa đọc, xoá.
- Đèn LED đỏ, Active Frame hiện tin mới nhất, tạo sự kiện lịch từ cuộc trò chuyện.
- Phím tắt: **T** lên đầu, **B** xuống cuối, **S** tìm trong danh sách; cuộn tin bằng bàn phím vật lý.
- Vuốt từ cạnh trên màn hình xuống để mở Cài đặt, Thông tin và Phản hồi.

### Feeds, đồng bộ và dữ liệu

- Tab Feeds: thay đổi ảnh đại diện, ảnh bìa, tiểu sử, sinh nhật của liên hệ, có thể báo qua Hub.
- Đồng bộ tin nhắn từ điện thoại, ghép thủ công các hội thoại chưa khớp.
- Xuất và nhập lịch sử tin (JSON, chỉ văn bản), xoá bộ nhớ đệm, xuất log.

### Giao diện và ngôn ngữ

- Giao diện tối, bong bóng kiểu BBM gộp hoặc tách, Compact Mode, Slim Chat View, tin của mình nằm bên phải.
- Xem dạng lưới hoặc danh sách và chỉnh cỡ lưới cho Danh bạ, Nhóm; có thể tắt Feeds và Pinboard.
- Tiếng Anh, Việt, Trung giản thể, Hàn, Nhật.

## Chưa hoàn thiện hoặc còn hạn chế

- Cuộc gọi còn thử nghiệm; chất lượng phụ thuộc thiết bị. Cần máy đã root và có Python 3.2.
- Tin thoại nhận được hiện dưới dạng file đính kèm, chưa có trình phát ngay trong khung chat.
- Vị trí gửi dạng liên kết, không phải vị trí gốc của Zalo; danh thiếp gửi dạng file, không phải thẻ liên hệ Zalo.
- Cài đặt nhóm chỉ xem được.
- Hội thoại ghim được lấy từ Zalo nhưng chưa thể ghim hay bỏ ghim trong Zalo10.
- Lịch sử cũ bị giới hạn bởi dịch vụ web của Zalo; dùng đồng bộ từ điện thoại để lấy thêm. Một số nội dung chỉ thành nhãn chữ ngắn.
- Tin nhắn nhanh tạo trong Zalo10 không nên coi là sẽ đồng bộ ngược lên tài khoản.
- Kết nối WebSocket chưa kiểm tra chuỗi chứng chỉ của máy chủ.

## Chưa có

- Gọi thoại và video nhóm.
- Hiển thị đang nhập và nhắc tên (@mention).
- Xoá bạn bè và đặt biệt danh.
- Quản trị nhóm: xoá thành viên, phó nhóm, chuyển quyền trưởng nhóm, duyệt thành viên, chặn thành viên, giải tán, xoá tin của người khác.
- Tham gia nhóm bằng link mời.
- Sửa ghi chú, khoá bình chọn, nhắc hẹn Zalo.
- Sửa tên, ngày sinh, giới tính.
- Hội thoại lưu trữ hoặc ẩn, nhãn hội thoại, tự xoá tin và tự trả lời.
- Nhật ký và tin (story) Zalo (tab Feeds chỉ theo dõi thay đổi hồ sơ).
- Danh mục sản phẩm doanh nghiệp và thẻ ngân hàng.
- Nhiều tài khoản cùng lúc.

> "Chưa có" nghĩa là hiện Zalo10 chưa hỗ trợ, không phải lời hứa hay lịch phát hành.
