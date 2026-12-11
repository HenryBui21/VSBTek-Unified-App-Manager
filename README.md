# 🚀 VSBTek Unified App Manager (Modularized)

Công cụ PowerShell **"All-in-One"** giúp bạn tự động hóa việc cài đặt, quản lý ứng dụng Windows cực nhanh chóng và chuyên nghiệp.

✨ **Tính năng nổi bật:**
*   **Hybrid Engine:** Kết hợp sức mạnh của **Winget** (Microsoft) và **Chocolatey**.
*   **Thông minh:** Tự động phát hiện ứng dụng đã cài, tránh cài đè.
*   **Giao diện trực quan:** Menu chọn ứng dụng dạng Checkbox hoặc Text dễ dùng.
*   **Linh hoạt:** Hỗ trợ cài theo Preset (Gói) hoặc chọn lẻ (Custom).
*   **An toàn:** Tự động check hash SHA256 bảo vệ toàn vẹn file.

---

## ⚡ Cài đặt nhanh (Quick Start)

Mở **PowerShell (Run as Administrator)** và chạy lệnh sau để bắt đầu ngay:

### 🌐 1. Online (Khuyên dùng)
Không cần tải file, chạy trực tiếp từ đám mây:

```powershell
irm https://raw.githubusercontent.com/HenryBui21/VSBTek-Unified-App-Manager/main/quick-install.ps1 | iex
```

### 📂 2. Offline (Tải về máy)
Nếu bạn muốn lưu script lại để dùng nhiều lần:

```powershell
git clone https://github.com/HenryBui21/VSBTek-Unified-App-Manager.git
cd VSBTek-Unified-App-Manager
.\install-apps.ps1
```

---

## 📦 Các gói ứng dụng (Presets)

Chúng tôi đã chuẩn bị sẵn các bộ phần mềm chuẩn cho từng nhu cầu:

| Preset | Mô tả | Bao gồm (Ví dụ) |
| :--- | :--- | :--- |
| **🔧 Basic** | Cơ bản cho mọi máy | Chrome, Edge, 7-Zip, Unikey, PDF Reader, VLC, Driver Booster... |
| **💻 Dev** | Dành cho Lập trình viên | VS Code, Git, Node.js, Python, Docker, Windows Terminal... |
| **🎮 Gaming** | Dành cho Game thủ | Steam, Epic Games, Discord, MSI Afterburner, OBS Studio... |
| **💬 Community** | Ứng dụng văn phòng | Zoom, Slack, Telegram, Zalo, WhatsApp, Microsoft Teams... |
| **🎯 Custom** | **Tự chọn (MỚI)** | Hiển thị bảng chọn để bạn tích chọn từng app theo ý thích! |

---

## 🛠 Hướng dẫn sử dụng chi tiết

### 1. Chế độ tương tác (Interactive Menu)
Đơn giản nhất, chỉ cần chạy script và chọn số từ Menu:
```powershell
.\install-apps.ps1
```

### 2. Cài đặt tự động (Command Line)
Dành cho việc viết script automation hoặc deployment:

```powershell
# Cài gói Basic
.\install-apps.ps1 -Preset basic

# Cài gói Dev và tự động chấp nhận (Force)
.\install-apps.ps1 -Preset dev -Force

# Chỉ liệt kê các ứng dụng đã cài
.\install-apps.ps1 -Action List -Preset gaming
```

### 3. Cập nhật & Gỡ bỏ
```powershell
# Cập nhật tất cả ứng dụng trong gói Dev
.\install-apps.ps1 -Action Update -Preset dev

# Gỡ bỏ toàn bộ gói Gaming
.\install-apps.ps1 -Action Uninstall -Preset gaming
```

---

## 📂 Cấu trúc dự án

Dự án được tổ chức gọn gàng theo mô hình Modular:

```text
VSBTek-Unified-App-Manager/
├── config/                 # Chứa các file cấu hình JSON (*.json)
├── docs/                   # Tài liệu hướng dẫn
├── scripts/
│   └── modules/            # Mã nguồn lõi (Core, UI, Network...)
├── install-apps.ps1        # Script chính (Controller)
├── quick-install.ps1       # Script cài đặt nhanh (Bootstrapper)
└── README.md               # Tài liệu này
```

---

## ❓ Xử lý lỗi thường gặp

**1. Lỗi "Execution Policy"**
> *File cannot be loaded because running scripts is disabled on this system.*
👉 **Sửa:** Chạy lệnh `Set-ExecutionPolicy Bypass -Scope Process -Force` trước.

**2. Lỗi Font chữ / Ký tự lạ**
👉 **Sửa:** Script hỗ trợ tốt nhất trên **Windows Terminal**.

**3. Winget không tìm thấy**
👉 **Sửa:** Script sẽ tự động thử cài Winget hoặc chuyển sang dùng Chocolatey thay thế.

**4. Lỗi "Attempted to divide by zero" khi chọn ứng dụng**
> *Xảy ra khi chọn **đúng 1 ứng dụng** trong cửa sổ Custom Selection (hoặc khi module cache trong `%TEMP%` còn là bản cũ).*
👉 **Sửa:** Đã được khắc phục ở phiên bản 2.1.0. Nếu vẫn gặp, script sẽ tự động phát hiện module cache cũ và tải lại (module version gate). Có thể xóa thủ công thư mục `%TEMP%\scripts` rồi chạy lại.

**5. Không mở được cửa sổ chọn ứng dụng (GUI)**
👉 **Sửa:** Trên phiên RDP bị ngắt, Server Core hoặc SSH, script tự động chuyển sang menu dạng văn bản. Set biến môi trường `$env:VSBTEK_NO_GUI=1` để luôn dùng menu văn bản.

**6. Báo lỗi "Winget install failed ... No available upgrade found" hoặc "another version of this product is already installed"**
> *Trước đây script vẫn gọi Winget/Choco cho ứng dụng **đã cài sẵn** (ví dụ PowerToys), nên Winget trả mã `0x8A15002B` và Chocolatey lỗi MSI `1638` — cả hai bị hiển thị như lỗi cài đặt.*
👉 **Sửa:** Từ phiên bản 2.2.0, ứng dụng đã có trong máy được bỏ qua (`[OK] ... already installed - skipped`) và các kết quả "đã cài rồi / không có bản mới" của Winget (`0x8A15002B`, `0x8A150061`) cùng MSI `1638` của Choco không còn bị coi là thất bại. Thêm `-Force` nếu muốn cài đè.

---

## 🤝 Đóng góp (Contribute)

Mọi đóng góp đều được hoan nghênh! Hãy tạo **Issue** hoặc **Pull Request** nếu bạn muốn thêm tính năng mới.

**License:** MIT
**Author:** VSBTek