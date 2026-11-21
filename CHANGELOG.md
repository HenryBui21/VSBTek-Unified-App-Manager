# Changelog

## [Unreleased]

### Added
- **Package Manager Preflight**: Kiểm tra phiên bản Chocolatey và Winget (`choco --version`, `winget --version`) trước khi thực hiện bất kỳ thao tác Install/Update/Uninstall/Upgrade nào. Nếu Choco không phản hồi → hủy thao tác; nếu Winget không phản hồi → tự động fallback về Chocolatey.
- **Stale Module Self-heal**: Nếu module cache trong `%TEMP%` cũ hơn script (thiếu function mới), script tự động tải lại module từ GitHub thay vì crash với `CommandNotFoundException`.
- **Module Version Gate**: `Core.psm1` xuất `Get-VSBTekModuleVersion`; `install-apps.ps1` yêu cầu phiên bản module `2.2.0` và tự tải lại khi cache cũ nhưng vẫn "đầy đủ" function.
- **GUI fallback an toàn**: `Out-GridView` lỗi (RDP bị ngắt, Server Core, SSH) sẽ tự chuyển sang menu văn bản thay vì kết thúc script. Biến `VSBTEK_NO_GUI=1` buộc dùng menu văn bản.
- **Test hồi quy**: `scripts/tests/test-custom-selection.ps1` thêm Test 5 (chọn 1 ứng dụng phải trả về array) và Test 6 (`Get-ProgressPercent` không chia cho 0).
- **Bỏ qua ứng dụng đã cài (Install)**: `install-apps.ps1` gọi `Test-PackageInstalled` trước khi giao gói cho Winget/Choco và bỏ qua ứng dụng đã có sẵn (`[OK] ... already installed - skipped`), trừ khi dùng `-Force` hoặc chỉ định version. Giúp luồng cài nhanh hơn và không còn gọi installer vô ích.
- **`Test-InstallAlreadySatisfied`**: helper trong `PackageManager.psm1` nhận diện mã thoát "already installed / không có bản mới" của Winget và Choco.
- **Test hồi quy (already installed)**: `scripts/tests/test-already-installed.ps1` kiểm tra ma trận mã lỗi/kết quả "đã cài rồi" và mô phỏng cả Winget lẫn Choco, kèm test đồng bộ module version.

### Fixed
- **"Attempted to divide by zero" khi chọn đúng 1 ứng dụng**: `Out-GridView -OutputMode Multiple` trả về một `PSCustomObject` đơn lẻ, và trên Windows PowerShell 5.1 `.Count` của object đơn là `$null` → `$total = $null` → `([int](($i - 1) * 100 / $total))` ném lỗi chia cho 0 và script thoát với exit code 1 ngay sau khi chọn ứng dụng. Nay `Show-CustomSelectionMenu` luôn trả về array (`return ,@(...)`), `Invoke-MainWorkflow` chuẩn hóa `$applications = @($applications)`, và phép tính phần trăm được đưa vào `Get-ProgressPercent` có guard `$Total -le 0`.
- **Thông báo sai "completed successfully"**: Wrapper (`VSBTek-Shell-Scripts`) không còn in thông báo thành công khi script con trả về exit code khác 0.
- **Báo lỗi giả khi ứng dụng đã được cài sẵn**: Với ứng dụng đã cài (ví dụ PowerToys), Winget trả `-1978335189` (`0x8A15002B` — *No available upgrade found*) và Chocolatey lỗi MSI `1638` (*another version of this product is already installed*); script cũ vẫn hiển thị `[ERROR] Winget install failed ...` rồi `[ERROR] powertoys installation failed`. Nay `PackageManager.psm1` dùng `Test-InstallAlreadySatisfied` để coi các kết quả này là thành công (`[OK] ... already installed`), và luồng Install bỏ qua ứng dụng đã cài trước khi gọi installer.

## [v2.0.0] - 2025-02-01 - Hybrid Engine & Smart GUI

### Added
- **Hybrid Package Manager Engine**: Tích hợp toàn diện với **Winget** bên cạnh Chocolatey. Script giờ đây có thể tự động chọn nguồn tốt nhất (phiên bản mới nhất) hoặc tự động chuyển sang nguồn khác nếu một nguồn thất bại.
- **Smart GUI cho Custom Selection**:
  - Giao diện **Checkbox Form** mới, trực quan và thân thiện, được đặt làm mặc định khi chọn ứng dụng tùy chỉnh.
  - Tự động chuyển sang `Out-GridView` hoặc menu dạng văn bản trên các môi trường không hỗ trợ Windows Forms (ví dụ: Windows Server Core, SSH).
- **Tự động cài đặt Winget**: Nếu không tìm thấy Winget trên hệ điều hành được hỗ trợ, script sẽ đề nghị tải và cài đặt tự động.
- **Chính sách Nguồn Gói (Package Source Policy)**:
  - Thêm file `package-policy.json` cho phép người dùng "ghim" (pin) phiên bản hoặc ưu tiên sử dụng Chocolatey/Winget cho các gói cụ thể.
  - Thêm mục "Manage Package Policies" trong menu chính để quản lý file này.
- **Ánh xạ Winget ID**: Sử dụng file `winget-map.json` để ánh xạ tên gói Chocolatey sang Winget ID tương ứng, giúp hoạt động liền mạch.
- **Tham số `-UseWinget`**: Cho phép bật/tắt tích hợp Winget một cách tường minh.

### Changed
- **Nâng cấp toàn diện**: Chức năng `Upgrade` giờ là `Upgrade (Hybrid)`, thực hiện cả `choco upgrade all` và `winget upgrade --all` để cập nhật toàn bộ hệ thống.
- **Cải tiến các chức năng cốt lõi**: Các chế độ `Install`, `Update`, `Uninstall` giờ đây tận dụng engine hybrid, giúp thực thi mạnh mẽ và đáng tin cậy hơn.
- **Cải tiến chế độ `List`**: Nay hiển thị rõ nguồn cài đặt của ứng dụng: `[Choco]`, `[Winget]`, hoặc `[Manual]` (phát hiện qua registry).
- **Hành vi mặc định**: Tích hợp Winget được tự động kích hoạt nếu lệnh `winget.exe` được tìm thấy.

### Fixed
- Tăng tỷ lệ cài đặt thành công nhờ cơ chế tự động dự phòng (fallback) giữa Chocolatey và Winget.

## [Latest] - 2025-01-18

### Added
- **Return to Main Menu feature**: After completing any action (Install/Update/Uninstall/List/Upgrade), users can now choose to:
  - Return to Main Menu to perform another action
  - Exit the program
- **Interactive loop mode**: Script now runs continuously until user chooses to exit
- **New `Show-ContinuePrompt()` function**: Displays menu after each operation

### Optimizations Applied
- **Global cache system** for Chocolatey packages (5-minute cache)
  - `$script:ChocoPackagesCache` - caches package list
  - `$script:CacheTimestamp` - tracks cache time
  - Significantly improves performance when checking multiple packages

- **Extracted nested functions** to module level:
  - `Get-FriendlyName()` - converts package names to display names
  - `Get-SearchNames()` - generates search patterns for registry detection
  - Eliminates function redefinition overhead

- **New helper functions**:
  - `Get-ChocoPackagesCache()` - centralized cache management
  - `Get-ConfigApplications()` - consolidated config loading logic
  - `Invoke-MainWorkflow()` - main execution workflow

- **Code deduplication**:
  - Removed ~120 lines of duplicate config loading code
  - Consolidated preset config map to single global variable
  - Reduced config file references from 10+ to 4-5

### Performance Improvements
- **Before**: Each package check = 2-5 seconds (runs `choco list` every time)
- **After**: Multiple checks = 1 `choco list` call, cached for 5 minutes
- **Improved** registry detection with ghost entry filtering
- **Faster** installation status checking

### Changed
- Main execution now wrapped in `Invoke-MainWorkflow()` function
- Script supports both single-run (with parameters) and interactive loop modes
- When using command-line parameters, script shows continue prompt if `-KeepWindowOpen` is specified

### Fixed
- Removed nested function definitions causing performance overhead
- Eliminated duplicate code blocks in preset/config handling

## Usage Examples

### Interactive Mode (Default)
```powershell
.\install-apps.ps1
```
User will see menu → perform action → choose to continue or exit → repeat

### Command-Line Mode with Continue Option
```powershell
.\install-apps.ps1 -Preset basic -KeepWindowOpen
```
Install basic preset → show "Return to Menu or Exit" prompt

### Command-Line Mode (Run Once)
```powershell
.\install-apps.ps1 -Preset basic
```
Install basic preset → exit immediately (no prompt)
