# Hanyu AI

Ứng dụng học tiếng Trung cho người Việt, theo cấp HSK 1–6. Đồ án chuyên ngành 2.

## Chức năng chính

**Người học**

- Học từ vựng theo lộ trình HSK, tra từ, lưu từ và ôn lại theo lịch lặp lại ngắt quãng.
- Luyện viết chữ Hán theo thứ tự nét; mô hình CNN nhận dạng chữ viết tay.
- Quét ảnh để nhận chữ Hán (OCR).
- Hội thoại nhập vai với AI, bằng chữ hoặc giọng nói.
- Thi thử phần nghe và đọc, xem lại câu sai, theo dõi tiến độ.

**Quản trị**

- Soạn từ vựng, bài học, đề thi và kịch bản hội thoại; nhập từ vựng và đề thi bằng Excel.
- Duyệt, công bố, xem và lấy lại phiên bản cũ.
- Báo cáo hiệu quả học tập và xử lý báo lỗi của người học.

## Cách hệ thống hoạt động

```text
Flutter (Android, web) ──► FastAPI ──► PostgreSQL và Storage (Supabase)
        │                     │
        └─► Supabase Auth     ├─► Gemini, OpenRouter (AI, giọng nói, OCR)
                              └─► CNN chạy bằng ONNX (chữ viết tay)
```

Ứng dụng chỉ đăng nhập trực tiếp với Supabase. Mọi dữ liệu học đều đi qua FastAPI,
nơi kiểm tra phiên đăng nhập và quyền trước khi đọc hoặc ghi.

## Cấu trúc thư mục

| Thư mục | Nội dung |
|---|---|
| `apps/hanyu_app` | Ứng dụng Flutter cho người học và trang quản trị |
| `services/api` | API FastAPI và các tiến trình xử lý nền |
| `supabase/migrations` | Các file SQL tạo cơ sở dữ liệu |
| `ai/handwriting` | Mã huấn luyện mô hình nhận dạng chữ viết tay |
| `openspec`, `specs` | Tài liệu yêu cầu và kế hoạch |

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
| `openapi.json` | Định nghĩa mọi API; máy chủ kiểm tra dữ liệu vào và ra theo file này |
| `backend.py` | Nối từng API với hàm xử lý |
| `features` | Nghiệp vụ, chia theo chức năng |
| `infrastructure` | Cơ sở dữ liệu và kho file |

## Hai chế độ của ứng dụng

| | `online` | `local` |
|---|---|---|
| Dữ liệu | Supabase, qua FastAPI | Lưu trên máy |
| Đăng nhập | Có | Không |
| Dùng để | Chạy thật, demo | Xem nhanh giao diện, không cần máy chủ |
| Mã nguồn | `lib/app/online`, `features/*/online` | `lib/app/local`, `features/*/presentation` |

**Khi sửa ứng dụng thật, hãy tìm trong thư mục `online` trước.** Một số màn hình trong
`presentation` được cả hai chế độ dùng chung, ví dụ `vocabulary_path`.

`flutter run` không kèm tham số sẽ mở chế độ `local`.

## Chạy dự án

Cần có Flutter (Dart 3.13.1 trở lên), Python (nhóm đang dùng 3.14) và một dự án Supabase.
Các lệnh dưới đây dành cho PowerShell trên Windows, chạy từ thư mục gốc.

### 1. Xem nhanh, không cần máy chủ

```powershell
cd apps/hanyu_app
flutter pub get
flutter run
```

### 2. Chuẩn bị cho chế độ online

Cài thư viện Python:

```powershell
python -m venv .venv
.venv/Scripts/python.exe -m pip install -r services/api/requirements-dev.txt -r services/api/requirements-cnn.txt
```

Trên Supabase:

1. Chạy lần lượt các file trong `supabase/migrations`, theo thứ tự tên.
2. Tạo tài khoản PostgreSQL riêng cho API và cho tiến trình nền, rồi cấp cho chúng vai trò
   `app_api` và `app_worker`. Không dùng tài khoản `postgres`.
3. Tạo thêm một tài khoản có vai trò `app_cleanup` để dọn file hết hạn và xóa tài khoản
   người học đã yêu cầu. `run-dev.ps1` tự chạy hai việc này cùng API.

Tạo file `services/api/.env`:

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

File `.env` chứa khóa bí mật và đã được Git bỏ qua. Không gửi file này cho người khác.

### 3. Chạy chế độ online

Mở hai cửa sổ PowerShell:

```powershell
# Cửa sổ 1: API ở cổng 8000, kèm tiến trình OCR và hội thoại
services/api/run-dev.ps1 -Target backend

# Cửa sổ 2: web ở cổng 5173
services/api/run-dev.ps1 -Target web
```

Lệnh khác: `-Target android -DeviceId <mã thiết bị>` cài lên máy Android,
`-Target check` kiểm tra cấu hình và kết nối Supabase.

Người có quyền quản trị mở trang quản trị trên web tại `http://localhost:5173/?view=admin`. App điện thoại không có mục này.

## Kiểm thử

```powershell
# Ứng dụng
cd apps/hanyu_app
flutter analyze
flutter test
```

Test của API dùng cơ sở dữ liệu tạm trong bộ nhớ, không đụng tới Supabase. Cần Node.js và
hai gói npm cài ở một thư mục bên ngoài dự án:

```powershell
npm install --prefix C:/hanyu-pg @electric-sql/pglite@0.6.4 @electric-sql/pglite-socket@0.3.5

cd services/api
$env:PYTHONUTF8 = '1'
$env:HANYU_PG_TEST_DIR = 'C:/hanyu-pg'
$env:HANYU_TEST_PY = (Resolve-Path ../../.venv/Scripts/python.exe)
node tests/run_ocr_pg_fixture.mjs
```

## Trang quản trị nằm ở đâu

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
