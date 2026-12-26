# Proposal

## Why
Hanyu AI có flashcard, nghe chọn chữ, đoán nghĩa, SM-2, bài từ vựng HSK 1–6 và sổ lỗi, nhưng trải nghiệm học chưa thống nhất giữa cấp độ. Admin online có nhập CSV từ vựng, biểu mẫu câu hỏi/kịch bản và vòng đời phiên bản. Việc biên soạn bài theo chủ đề, câu ví dụ, bài tập và media vẫn cần nhiều thao tác riêng.

## What Changes
- Admin: quản lý từ vựng, bài học, câu hỏi, kịch bản, bộ thủ và nhóm từ theo một catalog; nhập hàng loạt có mẫu CSV/XLSX hoặc gói JSON/media, xem trước, chỉnh lưới, kiểm tra lỗi, trùng lặp, commit bản nháp, duyệt và công bố; giữ lịch sử phiên bản, thu hồi/lưu trữ, khôi phục và đối chiếu dữ liệu.
- Học: thống nhất lộ trình HSK 1–6 với chọn cấp linh hoạt, mục tiêu ngày, từ đã biết, flashcard, nghe chữ, đoán nghĩa, nhập Hán tự/Pinyin, ghép cặp, ảnh, từ dễ nhầm/đồng nghĩa/trái nghĩa, bộ thủ, ghép câu và điền từ.
- Phát âm: nghe từ/câu, nói lại, phản hồi có giới hạn minh bạch; AI giải thích nghĩa/cách dùng, so sánh từ, tạo ví dụ, sửa câu, đề xuất bài luyện từ hay sai.
- Kiểm tra cuối bài: câu hỏi đa dạng, xáo trộn hợp lệ, giải thích từng câu sai, luyện lại, lưu kết quả và đồng bộ sổ lỗi, lưu phiên luyện và tiếp tục sau gián đoạn; điều chỉnh ôn ngắt quãng và mục tiêu.
- Kiểm tra đầu vào tự chọn; học offline với gói học liệu đã công bố, đồng bộ an toàn khi có mạng; theo dõi mức ghi nhớ từ bằng dữ liệu thực.
- Dùng thiết kế vector nguồn làm tham chiếu theo quyết định bỏ bước cập nhật Figma; kiểm tra mobile 360/390, tablet 768 và desktop 1366, light/dark; triển khai Flutter learner, Web Admin, FastAPI, migration Supabase và kiểm thử theo đặc tả hình ảnh.

## Capabilities
### New Capabilities
- `learning-content-management`: nhập, biên soạn, kiểm duyệt, media, phiên bản, công bố và quản lý hàng loạt học liệu.
- `vocabulary-learning`: lộ trình từ, hoạt động luyện, tiến độ, sổ lỗi, ôn và offline.
- `vocabulary-ai-coach`: hỗ trợ phát âm và ngôn ngữ có phản hồi, lỗi và bảo vệ dữ liệu.

### Modified Capabilities
Không có main spec đang tồn tại trong OpenSpec; các tài liệu dự án và API hiện hành là baseline tương thích.

## Impact
Figma Hanyu AI, Flutter vocabulary_path/guided_greeting/review/study và admin, FastAPI modules vocabulary/study/admin/speech, OpenAPI, PostgreSQL/Storage, gói dữ liệu HSK, kiểm thử. Giữ logo HA, teal #006F79, năm tab, Auth hiện hành, D1–D3. Client không truy cập trực tiếp dữ liệu Supabase. Giữ dữ liệu và quyền hiện tại; mọi nội dung AI hoặc import mới ở trạng thái nháp tới khi duyệt.
