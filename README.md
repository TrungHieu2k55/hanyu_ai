# Hanyu AI

Ứng dụng học tiếng Trung cho người Việt, gồm Flutter, FastAPI và Supabase.

## Cài đặt bản dev

Từ thư mục gốc, tạo môi trường Python và sao chép [mẫu cấu hình backend](services/api/.env.example).

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r services/api/requirements.txt
if (!(Test-Path services/api/.env)) {
    Copy-Item services/api/.env.example services/api/.env
}
```

Điền `services/api/.env` bằng cấu hình dev của bạn. Với Supabase mới, chạy SQL trong [supabase/migrations](supabase/migrations) theo thứ tự tên tệp và cấp login PostgreSQL theo vai trò ghi trong mẫu. Đặt `SUPABASE_JWT_ALGORITHM` theo signing key của dự án Supabase. Tạo `HANYU_SIGNING_KEY` ngẫu nhiên, dài ít nhất 32 byte. Ứng dụng Flutter chỉ nhận URL API, URL Supabase và publishable key khi build.

```powershell
.\services\api\run-dev.ps1 -Target check
.\services\api\run-dev.ps1 -Target api
```

Dùng `-Target backend` khi đã cấu hình worker OCR, hội thoại và Gemini. Nếu thử CNN qua ONNX, cài thêm `services/api/requirements-cnn.txt` và điền nhóm biến CNN.

Trong cửa sổ PowerShell khác, chạy một trong hai lệnh dưới đây. Với Android, bật máy ảo trước.

```powershell
.\services\api\run-dev.ps1 -Target web
.\services\api\run-dev.ps1 -Target android
```

Để xem giao diện với dữ liệu trên thiết bị, chạy `flutter run` từ `apps/hanyu_app`. Khi build iPhone online, đặt `HANYU_API_ORIGIN` là URL HTTPS mà iPhone truy cập được.
