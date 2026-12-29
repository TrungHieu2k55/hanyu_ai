# Spec Delta

## Purpose
Học từ theo lộ trình HSK linh hoạt, luyện chủ động và lưu kết quả ở cấp từ, bài và tài khoản.

## ADDED Requirements

### Requirement: Unified curriculum
Learners SHALL select HSK 1–6, start directly at any level, take an optional placement test, choose topic lessons and skip known words or return to previous levels; a daily recommendation uses actual progress.

#### Scenario: Start at HSK 4
- **WHEN** người học đã biết HSK 1–3 chọn HSK 4
- **THEN** hiện các bài đã công bố đúng cấp, tiến độ cũ giữ nguyên

#### Scenario: Placement
- **WHEN** người học chọn kiểm tra đầu vào
- **THEN** hiện kết quả và đề xuất cấp, cho tự chọn cấp khác

### Requirement: Word learning modes
Each lesson SHALL support flashcard, listen-select, meaning-select, Hanzi input, Pinyin input, matching, image guessing, fill-in and sentence ordering with reviewed prompts and unambiguous valid answers; unavailable media skips only affected mode.

#### Scenario: Study a word
- **WHEN** mở thẻ từ
- **THEN** Hán tự, Pinyin, nghĩa, từ loại khi có, ảnh, ví dụ, phát âm từ/câu, bộ thủ, từ liên quan và từ dễ nhầm lấy từ học liệu duyệt

#### Scenario: Practice choice
- **WHEN** luyện dạng chọn đáp án
- **THEN** đáp án xáo trộn khi bắt đầu, cố định khi resume, phản hồi và giải thích đúng/sai

#### Scenario: Missing media
- **WHEN** bài không có ảnh hoặc âm thanh
- **THEN** chỉ ẩn/đánh dấu dạng không dùng được và cho học tiếp

### Requirement: Session persistence
Learning and practice SHALL save per-account per-revision progress, answers, mode and stable operation IDs; start, resume, retry, quit, restart and completion SHALL retain accurate results across devices.

#### Scenario: Resume
- **WHEN** thoát app trong bài rồi đăng nhập lại
- **THEN** tiếp tục đúng câu và lựa chọn đã lưu

#### Scenario: Retry mutation
- **WHEN** nhấn lưu hai lần hoặc mạng gián đoạn
- **THEN** không nhân đôi lượt học, có trạng thái chờ và retry

### Requirement: Assessment and mistakes
Final assessment SHALL use varied question types and explain each tested error. Mistakes SHALL persist by owner and word/question revision across sessions/devices, allow separate practice, and track resolved/recurring states.

#### Scenario: Submit weak score
- **WHEN** người học nộp bài với câu sai
- **THEN** hiển thị đúng/sai, giải thích, từ cần ôn, luyện riêng và đường học tiếp; không tuyên bố thành thạo chỉ vì hoàn thành

#### Scenario: Return after days
- **WHEN** mở sổ lỗi lại
- **THEN** thấy lỗi đã lưu, trạng thái luyện lại và lịch sử phù hợp

### Requirement: Adaptive spaced repetition
Word progress SHALL record encounter, successful recall, incorrect recall, review due date, self-rating and last attempt; recommendations use existing SM-2 for due reviews and configurable daily new-word target.

#### Scenario: Known word
- **WHEN** người học chọn đã biết
- **THEN** cho bỏ qua trong bài đang học và xác nhận trước khi thay đổi bộ ôn

#### Scenario: Daily plan
- **WHEN** mở Home sau ngày mới
- **THEN** hiển thị số từ đến hạn, từ mới theo mục tiêu và các từ cần củng cố

### Requirement: Offline learning
Users SHALL download published versioned lessons and required media, practice offline, view pending sync, and resume synchronization idempotently on reconnect.

#### Scenario: Reconnect
- **WHEN** người học làm bài offline rồi có mạng
- **THEN** đồng bộ đúng account và revision, giữ bản nháp khi xung đột, không trừ quota hoặc tạo lượt trùng
