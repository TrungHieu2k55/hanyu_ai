# Spec Delta

## Purpose
Quản trị học liệu tập trung, có thể nhập và duyệt nhiều bản ghi có liên quan trong cùng bộ HSK.

## ADDED Requirements

### Requirement: Catalog and reusable editor
Admin SHALL manage words, senses, examples, radicals, relationships, lessons, exercise types, exam questions and scenarios with typed forms, media links, filters, pagination and row/bulk actions.

#### Scenario: Edit lesson
- **WHEN** admin chọn bài ở HSK 4
- **THEN** mở danh sách từ, bài tập, audio và ảnh liên kết; chỉnh thứ tự và xem trước như người học

#### Scenario: Maintain content
- **WHEN** admin sửa hoặc lưu trữ nội dung
- **THEN** bản công bố giữ hiệu lực cho tới khi thu hồi hoặc công bố revision mới, có lịch sử và khôi phục

### Requirement: Bulk authoring and import
Admin SHALL import CSV/XLSX templates or a versioned JSON/media package for the managed entities, map columns, preview rows, edit invalid values and deduplicate by stable external key plus revision.

#### Scenario: Preview package
- **WHEN** admin tải gói từ, bài, câu hỏi và kịch bản
- **THEN** hiện số hàng hợp lệ, trùng, thiếu liên kết, lỗi media và các dòng có thể sửa trước commit

#### Scenario: Retry commit
- **WHEN** admin gửi lại cùng batch và idempotency key
- **THEN** không tạo trùng; trả kết quả từng loại nội dung cùng lỗi có vị trí

#### Scenario: Invalid package
- **WHEN** gói có tham chiếu sai hoặc phiên bản xung đột
- **THEN** không ghi dữ liệu sai; giữ staging để sửa và validate lại

### Requirement: Editorial controls
Only authorized editors/reviewers SHALL manage content; published revisions SHALL have validated dependencies, provenance, licenses and required media. Bulk actions preserve version checks and individual results.

#### Scenario: Publish review
- **WHEN** người duyệt công bố bộ đã kiểm tra
- **THEN** chỉ revision hợp lệ xuất hiện trong app; report ghi audit actor và thời điểm

#### Scenario: Media lifecycle
- **WHEN** thay ảnh hoặc audio đã dùng
- **THEN** revision cũ sử dụng được theo chính sách retention; live chỉ đổi sau công bố

### Requirement: Authoring assistance
Admin SHALL support reusable word selection, bulk assignment of words to lessons, AI-generated draft examples and exercise suggestions with editable fields and human approval.

#### Scenario: Generate draft
- **WHEN** admin chọn nhóm từ và yêu cầu AI tạo ví dụ
- **THEN** nội dung hiển thị nguồn tạo, lỗi từng dòng, cho sửa hoặc bỏ, không tự công bố
