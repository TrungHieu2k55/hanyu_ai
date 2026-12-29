# Spec Delta

## Purpose
Trợ giảng hỗ trợ tiếng Trung theo cấp độ, phản hồi đúng giới hạn AI và có khả năng hoạt động khi provider lỗi.

## ADDED Requirements

### Requirement: Contextual vocabulary coach
Learner SHALL request contextual explanations, differences between similar words, level-appropriate examples and sentence corrections with Hanzi, Pinyin and Vietnamese explanation, clearly marking generated output.

#### Scenario: Compare terms
- **WHEN** người học chọn hai từ gần nghĩa
- **THEN** trả phân biệt ngữ cảnh, ví dụ hai từ và gợi ý dùng theo HSK

#### Scenario: Explain own sentence
- **WHEN** gửi câu tự đặt
- **THEN** trả bản câu gốc, câu gợi ý và lý do sửa; lưu vào sổ luyện nếu người học chọn

### Requirement: Speaking practice
Learners SHALL hear word and sentence pronunciation and record their own, receive transcript and feedback supported by available evidence; transcript match SHALL be distinguished from phonetic or tone accuracy.

#### Scenario: Speak a new word
- **WHEN** người học bấm mic và nói
- **THEN** trả chữ nghe được và đối chiếu mẫu, cho nghe lại/thử lại

#### Scenario: Provider unavailable
- **WHEN** mic bị từ chối, STT/TTS lỗi hoặc quota hết
- **THEN** cho retry, nghe mẫu đã có hoặc luyện bằng văn bản; không tạo điểm phát âm giả

### Requirement: Adaptive AI exercises
Coach SHALL suggest exercises for recurring mistakes using the learner level and approved word IDs. Generated prompts and answers SHALL validate before use and be identified as AI-generated; official content needs editorial approval.

#### Scenario: Practice errors
- **WHEN** người học yêu cầu luyện từ hay sai
- **THEN** có dạng bài phù hợp, đáp án kiểm tra được, fallback về bài có sẵn khi AI lỗi

### Requirement: Privacy and bounded providers
AI calls SHALL use authenticated backend, owner isolation, minimized inputs, timeouts, quota and idempotency; generated speech and text are stored only according to consent and retention rules.

#### Scenario: Provider timeout
- **WHEN** provider chính trả 429 hoặc timeout
- **THEN** dùng fallback được cấu hình trong deadline, hoặc báo lỗi rõ ràng, bảo toàn tiến độ và không lặp charge
