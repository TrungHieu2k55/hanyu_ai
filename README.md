# Hanyu AI — Ứng dụng học tiếng Trung tích hợp AI nhận diện chữ Hán viết tay

Hanyu AI giúp người Việt học tiếng Trung theo cấp HSK 1–6. Khi gặp một chữ chưa biết cách đọc, người học có thể viết lại chữ đó, chọn gợi ý phù hợp, tra nghĩa tiếng Việt rồi lưu vào bộ ôn. Ứng dụng Flutter và trang quản trị dùng chung FastAPI, PostgreSQL và Supabase Auth.

**Đồ án chuyên ngành 2 · Nhóm 6**

[Chạy thử](#chay-thu) · [Cấu hình backend](#cau-hinh) · [Khởi động](#khoi-dong) · [Tài liệu API](#api) · [Hướng dẫn sử dụng](#su-dung) · [Kiểm thử](#kiem-thu)

## 1. Chức năng

### Người học

- Đăng ký, đăng nhập bằng email hoặc Google, khôi phục mật khẩu, đổi ảnh đại diện và chọn mục tiêu học.
- Chọn cấp HSK, tiếp tục bài đang học, tra Hán tự, pinyin hoặc nghĩa tiếng Việt.
- Luyện bằng thẻ lật, nghe chọn chữ, đoán nghĩa, nhập Hán tự, nhập pinyin, điền từ và ghép cặp. Ôn theo lịch SM-2 điều chỉnh và luyện lại câu sai trong sổ lỗi.
- Luyện thứ tự nét, viết tay để tra một chữ bằng CNN hoặc chụp ảnh để đọc văn bản bằng OCR.
- Hội thoại theo tình huống bằng chữ hoặc giọng nói. Khi luyện phát âm, ứng dụng đối chiếu bản chép lời với mẫu, chưa chấm từng thanh điệu.
- Làm đề nghe – đọc, luyện nhanh hoặc thi mô phỏng HSK 3.0. Theo dõi tiến độ, đặt lịch nhắc, tải bài để học ngoại tuyến.

### Quản trị viên

- Soạn từ vựng, bài HSK, bài luyện kỹ năng, câu hỏi, đề thi và kịch bản hội thoại.
- Nhập tệp mẫu Excel, nhập từ vựng bằng CSV, gắn ảnh và nghe thử âm thanh.
- Xem trước, duyệt, công bố, thu hồi và quản lý phiên bản theo loại học liệu.
- Xử lý báo lỗi, theo dõi tỷ lệ quay lại, kết quả ôn từ và điểm thi tổng hợp.

## 2. Công nghệ và mã nguồn

| Thành phần | Công nghệ | Thư mục |
|---|---|---|
| Ứng dụng và web quản trị | Flutter, Dart, Riverpod, GoRouter, Drift, Supabase Flutter | [apps/hanyu_app](apps/hanyu_app) |
| Ảnh và giọng nói | image_picker, record, just_audio, flutter_tts | [Các tính năng](apps/hanyu_app/lib/features) |
| API và tác vụ nền | Python, FastAPI, Uvicorn, Psycopg, HTTPX, Pillow | [services/api](services/api) |
| Dữ liệu và xác thực | PostgreSQL, Supabase Auth, Supabase Storage | [SQL](supabase/migrations) |
| Nhận diện chữ viết | PyTorch để huấn luyện, ONNX Runtime để suy luận trên CPU | [ai/handwriting](ai/handwriting) |
| Dịch vụ AI | Gemini, PaddleOCR và OpenRouter dự phòng cho câu trả lời văn bản | [Xử lý nghiệp vụ](services/api/app/features) |

Ứng dụng trực tuyến đăng nhập qua Supabase Auth, sau đó gửi mã phiên đến FastAPI. Máy chủ kiểm tra quyền và truy cập dữ liệu. Các tác vụ OCR và hội thoại được xử lý qua hàng đợi.

<a id="chay-thu"></a>
## 3. Chạy thử trên thiết bị

Cần Git, Flutter với Dart 3.13.1 trở lên và thiết bị phù hợp. Các lệnh dưới đây dùng **Git Bash trên Windows**, trừ phần dành cho macOS. Nếu đã có mã nguồn, mở terminal tại thư mục gốc và bỏ qua bước clone.

```bash
git clone https://github.com/TrungHieu2k55/hanyu_ai.git
cd hanyu_ai
# Nếu đang thử nhánh dev trước khi hợp nhất, chạy thêm: git switch dev
flutter doctor
(cd apps/hanyu_app && flutter pub get)
flutter devices
```

### Android và web

Mở máy ảo trong Android Studio hoặc kết nối điện thoại đã bật USB debugging. Chọn một trong hai lệnh dưới đây để thử chế độ cục bộ. Thay `emulator-5554` bằng mã thiết bị do `flutter devices` trả về.

```bash
(cd apps/hanyu_app && flutter run -d emulator-5554)
# Hoặc chạy trên Chrome
(cd apps/hanyu_app && flutter run -d chrome)
```

Bản cục bộ lưu dữ liệu trên thiết bị, có thể thử bài học và ôn tập mà không cần tài khoản. Để thử đăng nhập, quản trị, đồng bộ và các dịch vụ AI, chạy bản trực tuyến ở mục 4–5.

### iPhone và iOS Simulator

Trên macOS có Xcode, mở Simulator hoặc kết nối iPhone đã cấu hình ký ứng dụng. Chạy `flutter devices` rồi dùng `flutter run -d <DEVICE_ID>` trong `apps/hanyu_app` với mã thiết bị tương ứng.

Trên Windows có thể chạy thủ công [Hanyu AI iOS Dev Build](.github/workflows/ios-dev-build.yml) trong GitHub Actions. Workflow hiện tạo **IPA cục bộ chưa ký**. Cần ký trước khi cài lên iPhone. Để thử bản trực tuyến trên iPhone thật, dùng máy chủ HTTPS mà điện thoại truy cập được. Trên macOS, đặt ba biến công khai bên dưới trong shell rồi chạy từ thư mục gốc.

```bash
(cd apps/hanyu_app && flutter run -t lib/main_online.dart \
  --dart-define=APP_MODE=online \
  --dart-define=HANYU_API_ORIGIN="$HANYU_API_ORIGIN" \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY")
```

<a id="cau-hinh"></a>
## 4. Cấu hình backend

### Cài thư viện

Dự án phát triển với Python 3.14. Dùng môi trường ảo tại thư mục gốc để script chạy đúng Python.

```bash
python -m venv .venv
.venv/Scripts/python.exe -m pip install -r services/api/requirements-dev.txt
# Cài thêm nếu dùng CNN
.venv/Scripts/python.exe -m pip install -r services/api/requirements-cnn.txt -e ./ai/handwriting
# Chỉ tạo khi chưa có cấu hình
test -f services/api/.env || cp services/api/.env.example services/api/.env
```

### Thiết lập Supabase

1. Tạo dự án Supabase riêng. Với cơ sở dữ liệu mới, chạy các tệp trong [supabase/migrations](supabase/migrations) theo thứ tự tên tăng dần. Với dự án đã có dữ liệu, chỉ áp dụng những bản còn thiếu.
2. Tạo các tài khoản PostgreSQL riêng, cấp vai trò `app_api` cho API, `app_worker` cho xử lý nền, `app_cleanup` cho dọn dữ liệu. Điền chuỗi kết nối tương ứng vào cấu hình. Không chạy ứng dụng bằng tài khoản quản trị PostgreSQL.
3. Cấu hình Supabase Auth, bật nhà cung cấp đăng nhập cần dùng và cho phép địa chỉ chuyển hướng phù hợp với ứng dụng. Đăng nhập lần đầu để tạo hồ sơ. Người quản lý cơ sở dữ liệu cấp vai trò `admin` cho đúng hồ sơ trong `app.profiles` nếu cần quản trị.
4. Để thử kho đề HSK 3.0, xem [hướng dẫn đồng bộ](docs/HSK3_SUPABASE.md) và [12 đề mẫu](supabase/seed/hsk3_samples.sql). Chỉ nạp dữ liệu mẫu khi cần.

Các chức năng tải tệp sử dụng các bucket riêng tư `hanyu-ocr-private`, `hanyu-learning-private` và `hanyu-learning-images-private`. Kiểm tra các bucket trong Supabase Storage trước khi thử OCR, âm thanh và ảnh học liệu.

### Biến môi trường

Mở `services/api/.env` vừa sao chép từ [mẫu cấu hình](services/api/.env.example) và điền các giá trị của dự án. Trong các biến kết nối, Flutter chỉ cần địa chỉ API, URL Supabase và khóa công khai. Khóa dịch vụ, mật khẩu PostgreSQL và khóa ký chỉ dùng ở máy chủ. Giữ `.env` ngoài Git.

| Biến | Ý nghĩa |
|---|---|
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | Địa chỉ và khóa công khai của dự án |
| `SUPABASE_JWT_ALGORITHM` | Thuật toán ký phiên đăng nhập, mặc định `ES256` |
| `SUPABASE_STORAGE_KEY` | Khóa bí mật để API đọc và ghi file |
| `HANYU_DATABASE_URL` | Kết nối PostgreSQL của API |
| `HANYU_WORKER_DATABASE_URL` | Kết nối PostgreSQL của tiến trình nền |
| `HANYU_CLEANUP_DATABASE_URL`, `HANYU_DELETION_DATABASE_URL` | Kết nối PostgreSQL của tài khoản có vai trò `app_cleanup`; hai biến dùng chung được |
| `HANYU_DELETION_ENABLED` | Đặt `1` để người học xóa được tài khoản |
| `HANYU_SIGNING_KEY` | Chuỗi bí mật ngẫu nhiên, ít nhất 32 byte |
| `HANYU_TERMS_VERSION`, `HANYU_POLICY_BUNDLE_FILE` | Phiên bản điều khoản và file chính sách, ví dụ `config/dev-policy.json`; hai bên phải cùng phiên bản |
| `HANYU_API_ORIGIN` | Địa chỉ API, ví dụ `http://127.0.0.1:8000` |
| `HANYU_CORS_ORIGINS` | Địa chỉ web được phép gọi API, ví dụ `http://localhost:5173` |
| `GEMINI_API_KEY`, `OPENROUTER_API_KEY` | Khóa dịch vụ AI |
| `OCR_GEMINI_MODEL`, `HANYU_ROLEPLAY_MODEL`, `HANYU_STT_MODEL`, `HANYU_TTS_MODEL`, `HANYU_TTS_VOICE` | Mô hình cho OCR, hội thoại và giọng nói |
| `HANYU_CNN_VERSION`, `HANYU_CNN_ONNX`, `HANYU_CNN_SHA256` | Phiên bản, đường dẫn và mã SHA-256 của mô hình chữ viết tay. Điền đủ cả ba hoặc bỏ trống cả ba; file mô hình không nằm trong Git |
| `OCR_PADDLE_URL`, `OCR_PADDLE_MODEL`, `OCR_PADDLE_TOKEN` | Cấu hình PaddleOCR nếu dùng nhà cung cấp này |
| `HANYU_FFMPEG` | Đường dẫn FFmpeg dùng khi xử lý âm thanh |
| `HANYU_OPENROUTER_MODEL` | Mô hình dự phòng khi tạo phản hồi hội thoại |

Để dùng CNN, cần có tệp ONNX và danh sách nhãn khớp với phiên bản đăng ký trong cơ sở dữ liệu. Xem [công cụ đăng ký](services/api/app/cli/register_cnn.py). Trọng số và tập huấn luyện không được phân phối trong kho mã nguồn.

<a id="khoi-dong"></a>
## 5. Khởi động backend và frontend trực tuyến

Mỗi terminal Git Bash bắt đầu ở thư mục gốc của dự án.

**Terminal 1 — Kiểm tra Supabase và chạy máy chủ**

```bash
powershell.exe -NoProfile -File ./services/api/run-dev.ps1 -Target check
powershell.exe -NoProfile -File ./services/api/run-dev.ps1 -Target backend
```

`backend` chạy API cùng các tiến trình nền. Cấu hình worker và Gemini trước khi dùng. Nếu chỉ cần HTTP, dùng `-Target api` thay cho `-Target backend`. Hai lệnh dùng chung cổng 8000.

**Terminal 2 — Web người học và quản trị**

```bash
curl -sS http://127.0.0.1:8000/health
powershell.exe -NoProfile -File ./services/api/run-dev.ps1 -Target web-server -Fast
```

Mở [trang người học](http://localhost:5173/) hoặc [trang quản trị](http://localhost:5173/?view=admin). Muốn chạy debug và mở Chrome tự động, dùng `-Target web` thay cho `-Target web-server -Fast`.

**Terminal 3 — Android trực tuyến**

```bash
flutter devices
powershell.exe -NoProfile -File ./services/api/run-dev.ps1 -Target android -DeviceId emulator-5554
```

Script dùng `adb reverse` để chuyển cổng 8000 của Android về máy phát triển. Giữ kết nối ADB trong lúc thử. Trên iPhone thật, `localhost` là chính điện thoại.

| Hiện tượng | Cách kiểm tra |
|---|---|
| Lỗi 10048 khi chạy lại | Kiểm tra cổng 8000 hoặc 5173. Dùng phiên đang chạy hoặc dừng phiên cũ bằng Ctrl+C trước khi chạy lại. |
| HTTP 200 nhưng trạng thái `degraded` | API vẫn phản hồi. Kiểm tra chi tiết `/health`, cấu hình và nhật ký tiến trình nền trước khi thử AI. |
| Báo thiếu cấu hình trực tuyến | Kiểm tra ba biến công khai trong `services/api/.env`, chạy lại đúng target và thêm `-Rebuild` nếu cần dựng lại. |
| Đăng nhập được nhưng không vào quản trị | Kiểm tra đường dẫn `?view=admin` và vai trò hồ sơ đang đăng nhập. |

<a id="api"></a>
## 6. Tài liệu API và Postman

Khi backend đang chạy, mở [Swagger UI](http://127.0.0.1:8000/docs) hoặc nhập URL [OpenAPI JSON](http://127.0.0.1:8000/openapi.json) vào **Postman → Import**. Đặc tả đang chạy kết hợp [OpenAPI gốc](services/api/app/openapi.json) với [các thao tác HSK 3.0](services/api/app/features/exams/hsk_contract.py).

Đặt `baseUrl` thành `http://127.0.0.1:8000` trong môi trường Postman. Gọi `GET {{baseUrl}}/health` trước. Với `GET {{baseUrl}}/v1/me`, chọn Bearer Token và dùng access token của phiên đăng nhập thử. Không lưu token trong collection chia sẻ.

<a id="su-dung"></a>
## 7. Hướng dẫn sử dụng

### Người học

1. Chọn cấp học ngay trên Trang chủ, mở một bài, nghe phát âm rồi chạm thẻ để xem nghĩa và ví dụ.
2. Lưu một từ vào bộ ôn. Vào **Ôn tập**, mở đáp án và chọn Quên, Khó, Nhớ hoặc Dễ để cập nhật lịch.
3. Vào **Luyện tập → Viết chữ** để luyện nét hoặc viết tay tra chữ. Dùng **Chụp chữ trên giấy** khi cần nhận văn bản trong ảnh.
4. Chọn **Hội thoại**, mở một tình huống, cho phép dùng mic và nói một câu. Có thể dùng bàn phím khi không tiện nói.
5. Mở **Thi thử**. Với đề nghe – đọc, nhấn **Lưu đáp án** trước khi chuyển câu. Với HSK 3.0, chọn luyện nhanh hoặc mô phỏng theo cấp. Xem lại kết quả sau khi nộp.

### Quản trị viên

1. Mở **Từ vựng**, tạo mục từ kèm nghĩa và ví dụ, lưu nháp, gửi duyệt rồi kiểm tra trước khi công bố.
2. Trong **Bài học HSK**, chọn các từ đã công bố cùng cấp. Soạn trực tiếp cần 4–15 từ với ít nhất 4 nghĩa khác nhau để gửi duyệt. Nhập bài qua **gói học liệu** cần 10–15 từ có ví dụ và ít nhất 5 nghĩa khác nhau.
3. Với đề nghe – đọc, kiểm tra đủ 10 câu nghe, 10 câu đọc và âm thanh. Với kho HSK 3.0, chọn đúng cấp và chế độ trước khi nhập đề.
4. Kiểm tra nội dung bằng tài khoản người học. Khi cần sửa, tạo bản nháp hoặc thu hồi theo loại học liệu. Xem mục báo lỗi và hiệu quả học tập để theo dõi phản hồi.

<a id="kiem-thu"></a>
## 8. Kiểm thử

```bash
(cd apps/hanyu_app && flutter analyze && flutter test)
(cd services/api && PYTHONPATH='.;tests' ../../.venv/Scripts/python.exe -m unittest test_vocabulary_assessment test_hsk_review)
```

Để chạy bộ kiểm thử PostgreSQL tạm trên Windows, cài Node.js rồi chạy trong Git Bash. Các biến bên dưới chỉ áp dụng trong nhóm lệnh kiểm thử.

```bash
npm install --prefix C:/hanyu-pg @electric-sql/pglite@0.6.4 @electric-sql/pglite-socket@0.3.5
(
  export PYTHONUTF8=1 HANYU_PG_TEST_DIR=C:/hanyu-pg
  export HANYU_TEST_PY="$(cygpath -m "$PWD/.venv/Scripts/python.exe")"
  cd services/api && node tests/run_ocr_pg_fixture.mjs
)
```

## 9. Cấu trúc thư mục

Bên trong `apps/hanyu_app/lib`:

| Thư mục | Nội dung |
|---|---|
| `app` | Khởi động, điều hướng và khung màn hình |
| `core` | Mạng, lưu trữ trên máy, giao diện chung |
| `features` | Mỗi chức năng một thư mục: `exam`, `review`, `roleplay`… |
| `shared` | Widget dùng ở nhiều chức năng |

Bên trong `services/api/app`:

| Thư mục, file | Nội dung |
|---|---|
| `openapi.json` | Đặc tả nền trước khi đăng ký thêm API HSK 3.0 |
| `backend.py` | Nối từng API với hàm xử lý |
| `features` | Nghiệp vụ, chia theo chức năng |
| `infrastructure` | Cơ sở dữ liệu và kho file |

### Mã nguồn quản trị

Mã nguồn ở `apps/hanyu_app/lib/features/admin/online`:

| File | Nội dung |
|---|---|
| `online_admin.dart` | Khung trang và menu |
| `online_admin_overview.dart` | Trang tổng quan |
| `online_admin_catalog.dart` | Danh sách từ vựng, đề thi, kịch bản; lưu trữ, thu hồi |
| `online_admin_batch.dart` | Xử lý nhiều mục cùng lúc |
| `online_admin_revision_form.dart` | Form soạn, lưu và duyệt phiên bản |
| `online_admin_history.dart` | Lịch sử phiên bản |
| `online_admin_reports.dart` | Câu hỏi và báo lỗi của người học |
| `online_admin_import.dart`, `exam_sheet_import.dart` | Nhập từ vựng và đề thi bằng Excel |
| `online_admin_path_lessons.dart` | Bài học HSK |
| `learning_report.dart` | Báo cáo hiệu quả học tập |
| `hsk_manager.dart`, `hsk_sheet.dart` | Kho đề HSK 3.0 và tệp nhập đề |
