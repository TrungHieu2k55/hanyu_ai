# Gói thử biên soạn Hanyu AI

Các tệp đều ở trạng thái chờ biên tập. Cần người duyệt đối chiếu Hán tự, Pinyin, cấp độ và nghĩa trước khi công bố.

| Cấp | Tệp | Từ | Ví dụ | Bài kiểm tra tạo trong QA | Câu | Ảnh | Audio đính kèm |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| HSK 1 | [CSV](hsk-1-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |
| HSK 2 | [CSV](hsk-2-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |
| HSK 3 | [CSV](hsk-3-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |
| HSK 4 | [CSV](hsk-4-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |
| HSK 5 | [CSV](hsk-5-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |
| HSK 6 | [CSV](hsk-6-draft.csv) | 10 | 10 | 1 | 5 | 0 | 0 |

Số bài và câu ở trên là kết quả dựng bài trên cơ sở dữ liệu kiểm thử độc lập. Các tệp CSV chỉ tạo bản nháp từ vựng. Phát âm trên thiết bị dùng TTS khi có giọng tiếng Trung. Audio nghe mẫu và ảnh được quản lý riêng trong kho học liệu.

## Thử trong Admin

1. Vào Nhập từ vựng, tải CSV theo cấp. Có thể lưu các dòng dưới dạng XLSX một trang tính. Kiểm tra ánh xạ, xem lỗi từng dòng, xác nhận nhập nháp. Dùng nguồn, mã nguồn và phiên bản để đối chiếu khi nhập lại.
2. Chọn [mục từ mẫu](word-draft.json) **hoặc** CSV HSK 1 cho cùng nguồn. Có thể gắn ảnh từ kho ở bước chỉnh hoặc nhập đủ ba cột `image_media_id`, `image_alt`, `image_source`. Khi đổi nội dung cùng nguồn, tăng `source_version`.
3. Mở [đề đọc và hội thoại](exam-scenario-draft.json). Mẫu đề chỉ chứa một câu đọc. Để thử phần nghe, thêm câu nghe và chọn audio trong trình sửa đề. Dùng file có quyền sử dụng và điền nguồn.
4. Sau khi 10–15 từ cùng cấp được duyệt và công bố, mở [mẫu bài HSK](lesson-draft.json). Điền `entry_ids` bằng các mã từ thực trong dự án. Thứ tự mảng là thứ tự từ. Với bài mới, `expected_revision` bằng 0. Khi sửa bài đã có, lấy đúng revision hiện tại và tăng version gói. Kiểm tra preview 5 câu trước khi gửi duyệt.
5. Nếu thu hồi bài đã công bố, lưu thành revision mới, gửi duyệt và công bố lại sau khi được phê duyệt. Khôi phục bản lưu trữ chỉ đưa về nháp.
