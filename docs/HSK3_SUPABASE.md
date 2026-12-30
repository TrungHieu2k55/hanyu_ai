# Kho đề và tiến độ HSK 3.0

Dự án dùng PostgreSQL trên Supabase qua API Hanyu. Flutter chỉ cần phiên Supabase của người dùng và địa chỉ API hiện hành. Bốn bảng nằm trong schema `app`. Trong Table Editor, cần chọn schema này để xem.

| Bảng | Nội dung |
|---|---|
| hsk3_papers | Đề theo cấp, chế độ, phiên bản, trạng thái và nội dung. Chỉ quản trị viên được tạo và chuyển trạng thái. |
| hsk3_runs | Lượt bắt đầu và nộp đề công bố, gắn với người học và mã đề. |
| hsk3_progress | Bài đang làm, kết quả, câu trả lời, vị trí, thời gian, nhận xét và trạng thái bỏ bài theo owner_id và attempt_id. |
| hsk3_requests | Biên nhận để gửi lại yêu cầu tạo, công bố, bắt đầu hoặc nộp mà không nhân đôi thao tác. |

## Cài đặt trên cơ sở dữ liệu mới

Áp dụng migration của dự án theo thứ tự. Sau `supabase/migrations/202612300001_hsk3.sql`, chạy `supabase/seed/hsk3_samples.sql` nếu cần 12 đề mẫu. Tệp seed giữ nguyên ID và không thay thế đề trùng ID. Trên dự án Hanyu đã chuyển dữ liệu, không chạy lại phần tạo bảng.

## Đồng bộ theo tài khoản

- Đăng nhập cùng tài khoản trên Android và web. Mở Luyện tập → Thi thử → Thi thử HSK 3.0. Mỗi lần vào phòng thi, ứng dụng nạp kho đề và tiến độ. Nút Đồng bộ lại dùng khi đổi thiết bị hoặc vừa có mạng trở lại.
- Bản cũ lưu lịch sử trên thiết bị. Mở phòng thi một lần bằng từng tài khoản trên đúng thiết bị hoặc đúng hồ sơ trình duyệt và địa chỉ web đã dùng. Giữ dữ liệu ứng dụng đến khi hiện Đã đồng bộ theo tài khoản. Bài của khách không tự nhập vào tài khoản.
- Thời gian vẫn chạy khi thoát. Khi đổi thiết bị, chờ thiết bị thứ nhất báo đã đồng bộ rồi mới tiếp tục ở thiết bị thứ hai. Tránh cùng làm một lượt trên hai máy. Với hai bản đang làm, máy chủ ưu tiên mốc sửa gần nhất của thiết bị. Bài đã kết thúc không trở lại trạng thái đang làm.
- Lịch sử hiển thị 20 kết quả gần nhất. API đọc tối đa 100 bản ghi tiến độ mới nhất. Không xóa bản sao SQLite cũ khi triển khai. API mới không đọc hoặc ghi SQLite.
- Điểm của các bài luyện là điểm tham khảo. Để thử phân quyền, dùng PostgreSQL tạm và `tests/test_hsk_papers.py`, không tạo tài khoản thử trên dự án thật.
