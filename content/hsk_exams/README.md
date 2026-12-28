# Đề luyện HSK 1–6

Mỗi cấp có 20 câu: 10 nghe, 10 đọc, làm trong 20 phút. Đây là **đề rút gọn theo
dạng câu HSK 6 cấp (2.0)**, không phải đề chính thức và không đủ số câu của đề thật.
Câu hỏi do dự án tự soạn, chưa được giáo viên tiếng Trung duyệt.

- `de_thi/hskN/de-hskN.xlsx`: đề và đáp án, đúng mẫu nhập của trang admin.
- `de_thi/hskN/cau-1.mp3` … `cau-10.mp3`: phần nghe.

## Đưa đề lên app

1. Trang admin → đề thi của cấp cần thay → tạo bản nháp mới.
2. **Nhập từ Excel** → chọn `de-hskN.xlsx`.
3. **Gắn nhiều audio** → chọn cả 10 file `cau-*.mp3` của đúng cấp đó.
4. Nghe thử, xem lại, lưu rồi duyệt và công bố.

Nguồn: `Hanyu AI tự soạn`. Giấy phép: `Dùng nội bộ dự án`. Giọng đọc do máy tạo
bằng Kokoro-82M-v1.1-zh (Apache 2.0).

## Sửa đề

Sửa trong `source/hskN.txt` rồi chạy lại:

    python content/hsk_exams/build_workbooks.py
    python content/hsk_exams/build_audio.py THU_MUC_MODEL N

Chữ mới ở HSK 1–2 cần thêm pinyin vào `pinyin.txt`.
