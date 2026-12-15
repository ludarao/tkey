# Tkey

Tkey là bộ gõ Telex và VNI cho macOS 13 trở lên, dùng lõi UniKey. **Tkey IMK** là bản ưu tiên phát triển và có trình tự cập nhật. Khi chọn **Tkey IMK**, bộ gõ tự thoát bản Tkey chạy nền cũ nếu đang mở để chỉ hiện một chỉ báo VI/EN và tránh trùng phím tắt.

## Tkey.app chạy nền (bản cũ, 0.4.0)

Bản dùng Event Tap được giữ để tương thích, không có tự cập nhật. Để thử, build bằng `bash build-tkey.sh`, mở `build/Tkey.app`, cấp quyền Trợ năng và chọn nguồn nhập **ABC**. Dùng **Option + Z** để chuyển VI/EN. Có thể bật mở lúc đăng nhập ở **EN/VI → Cài đặt…**.

Nếu ứng dụng đích phản hồi chậm hoặc chưa xác nhận lần đổi dấu trước, bản chạy nền để phím hiện tại và phần còn lại của từ đi qua, không thử thay chữ theo vị trí chưa xác nhận. Nếu macOS dừng Event Tap, chọn **Bật lại nhận phím**. Nên dùng Tkey IMK nếu thường gặp tình trạng này.

## Tkey IMK

Tkey IMK là nguồn nhập macOS dùng lõi UniKey và bắt đầu ở tiếng Việt. Bấm **Option + Z** theo mặc định để chuyển Việt/Anh khi đang chọn **Tkey IMK**. Trong menu **VI / EN**, chọn **Kiểu gõ → Telex** hoặc **VNI Windows**. Với VNI Windows, gõ `tie6ng1 Vie6t5` để ra **tiếng Việt**.

Trong **VI / EN → Phím tắt chuyển Việt/Anh**, chọn **Đổi phím tắt…**. Giữ Option hoặc Control rồi bấm một chữ cái, số hoặc Space và chọn **Lưu**. Có thể dùng thêm Shift hoặc Command và khôi phục **⌥Z** từ cùng menu. Tkey ghi nhớ kiểu gõ và phím tắt khi mở lại.

Thanh menu hiện **VI** khi bật bộ gõ tiếng Việt và **EN** khi gõ tiếng Anh. Chỉ báo ẩn khi chuyển sang nguồn nhập khác. Trong menu nguồn nhập, nhận ra Tkey bằng biểu tượng **T** và chữ **u** nhỏ.

Dùng mục đầu tiên trong menu **VI / EN** để chuyển Việt/Anh bằng chuột. Chọn **VI / EN → Thoát Tkey** để trở về bố cục bàn phím thường và đóng bộ gõ. Để dùng lại, chọn **Tkey IMK** trong menu nguồn nhập của macOS.

### Cập nhật

Trong menu **VI / EN**, chọn **Kiểm tra cập nhật…**. Tkey kiểm tra trực tiếp bản phát hành công khai tại `ludarao/tkey`. Từ 0.4.6, tính năng này hoạt động ngay khi có mạng, không cần GitHub CLI hay tài khoản GitHub. Tkey chỉ đọc bản ổn định được GitHub đánh dấu là mới nhất, một yêu cầu mỗi lần. Sau lần kiểm tra thành công, Tkey đợi sáu giờ; nếu lỗi mạng, Tkey thử lại sau khoảng 15–18 phút. Nếu bấm kiểm tra khi đang có lần kiểm tra nền, menu hiện trạng thái chờ và sẽ báo kết quả của cùng lần kiểm tra.

Nếu có bản mới, chọn **Tải và cài**. Từ 0.4.8, Tkey xác thực chữ ký phát hành bằng khóa công khai nhúng trong app và đối chiếu SHA-256 trước khi giải nén. Trình cập nhật nhận tối đa 16 MiB tải về và 64 MiB dữ liệu giải nén. Sau khi kiểm tra bundle, Tkey thay app trong `~/Library/Input Methods` và mở lại bộ gõ. Cài 0.4.8 thủ công một lần từ [GitHub Releases](https://github.com/ludarao/tkey/releases/tag/v0.4.8) để có trình cập nhật mới.

Khi phát hành bản tiếp theo, tăng phiên bản trong `Info.plist` rồi chạy `bash scripts/package-release.sh`. Script tạo gói `Tkey-IMK-<phiên-bản>-macOS.zip` và chữ ký `.zip.sig` trong thư mục `build`. Đính kèm cả hai vào GitHub Release có tag `v<phiên-bản>` trước khi công bố. Giữ khóa riêng ở ngoài repo và GitHub. Script đọc khóa ở `~/Library/Application Support/Tkey Release Signing/release-p256.pem` hoặc đường dẫn do `TKEY_RELEASE_KEY` chỉ định.

Tkey ưu tiên nhập chữ trực tiếp. Khi ô nhập không cung cấp con trỏ hay vùng chữ có thể kiểm tra, Tkey chuyển sang chế độ chữ đang soạn để giữ hỗ trợ Telex. Trong Safari, Chrome và Spotlight, Tkey chuyển tiếp phím gốc nếu chưa xác minh được vị trí cần sửa.

Tkey IMK chỉ xử lý các sự kiện macOS gửi tới nguồn nhập qua InputMethodKit. IMK không tự ngừng chỉ vì một app khác bật Secure Event Input và không thay đổi cơ chế bảo vệ ô mật khẩu của macOS. Bản Tkey chạy nền vẫn phụ thuộc vào Event Tap: nếu macOS không chuyển phím cho Event Tap, chuyển app không tự khôi phục bộ gõ. Khi đó hãy rời ô nhập được bảo vệ hoặc thoát app đang giữ Secure Input.

Trong Spotlight, Tkey áp dụng Telex trực tiếp vào truy vấn để giữ gợi ý tên ứng dụng ngay trong ô tìm kiếm. Chữ `w` đầu từ được giữ nguyên để tìm tên như Word. Gõ `uw` để nhập **ư** trong Spotlight.

### Trình cài Tkey Installer

Chạy `bash build-installer.sh` để tạo `build/Tkey-Installer-<phiên-bản>-macOS.zip` cho Apple Silicon và Intel.
Giải nén, mở **Tkey Installer** và bấm **Cài Tkey**. Trình cài đặt **Tkey.app** vào **Ứng dụng** (`/Applications`). Nếu không có quyền ghi hoặc đã có app khác cùng tên, trình cài dùng thư mục **Ứng dụng** của tài khoản (`~/Applications`). Bộ gõ được cài vào `~/Library/Input Methods`. Trình cài tự bật bộ gõ và báo kết quả ngay trong cửa sổ. Bấm **Hiện Tkey trong Ứng dụng** để tìm app quản lý Tkey.

Mở **Tkey** từ **Ứng dụng** để tự chọn và bật bộ gõ. Chọn **Bật Tkey khi đăng nhập vào Mac** nếu muốn tự mở ở những lần đăng nhập sau. Nếu macOS yêu cầu duyệt mục đăng nhập, dùng nút **Mở Mục đăng nhập…** trong Tkey. Nếu macOS chưa chọn được nguồn nhập, bấm **Cài đặt Bàn phím** để thêm và chọn Tkey IMK.

Khi mở, **Tkey** kiểm tra bản ổn định mới nhất. Chọn **Cập nhật lên…** để tải, xác thực và cài bộ gõ ngay trong cửa sổ. Tkey sẽ bật bộ gõ sau khi cài hoặc cập nhật.

Gói build mặc định dùng chữ ký ad-hoc để thử trên máy phát triển. Để phân phối cho người dùng, đặt `GTV_DEVELOPER_ID` và `GTV_NOTARY_PROFILE` trước khi chạy `build-installer.sh`. Script ký và notarize bộ gõ trước khi đóng gói, rồi ký và notarize trình cài.

### Build và cài trên Mac

1. Nên chuyển nguồn nhập sang ABC trước khi cài. Chạy `bash install.sh` trên Mac có Xcode Command Line Tools. Script build, xác minh chữ ký ở thư mục tạm rồi thay nguyên bundle `Tkey IMK.app` trong `~/Library/Input Methods`; không chép đè vào bundle đang chạy. Nếu IMK vẫn giữ tiến trình cũ, chuyển sang ABC rồi chọn lại Tkey IMK hoặc đăng xuất/đăng nhập. Nếu đã có gói phát hành, có thể giải nén và tự chép app vào cùng thư mục.
2. Trong **Cài đặt hệ thống → Bàn phím → Nguồn đầu vào → Sửa → +**, tìm **Tkey IMK** trong nhóm **Tiếng Việt**. Thêm và chọn nguồn nhập này trên thanh menu nếu macOS hiển thị.
3. `bash install.sh --check` kiểm tra chữ ký và đăng ký của bản đã cài. Kết quả tìm thấy nguồn qua API chỉ xác nhận macOS liệt kê bundle. Khả năng bật và chọn nguồn cần kiểm tra trong Cài đặt hệ thống.

## Ký Developer ID và notarize

Nếu macOS không liệt kê bản ký ad-hoc, thử bản ký bằng chứng chỉ **Developer ID Application** và có vé notarization của Apple. Cần có chứng chỉ cùng khóa riêng trong Keychain và một hồ sơ `notarytool` đã lưu trong Keychain. Khi truyền cả hai biến dưới đây, lệnh sẽ gửi gói app tới dịch vụ notarization của Apple, gắn vé vào app rồi mới cài.

```sh
GTV_DEVELOPER_ID='Developer ID Application: tên trên chứng chỉ (TEAM_ID)' \
GTV_NOTARY_PROFILE='tên hồ sơ notarytool trong Keychain' \
bash install.sh
```

`bash install.sh --check` in phiên bản và chữ ký của bản đang cài, rồi kiểm tra macOS có liệt kê nguồn nhập hay chưa.

## Kiểm tra trên Mac

Giữ nguyên gợi ý của Spotlight và trình duyệt. Trong mỗi phép thử, bắt đầu với ô nhập trống và chế độ Việt.

| Nơi thử | Thao tác | Kết quả cần thấy |
|---|---|---|
| Spotlight | Mở bằng Command + Space. Gõ `t e r`, rồi thêm đúng một `r`. | Thấy `tẻ` rồi `ter`. Terminal xuất hiện trong kết quả mà không cần gõ dấu cách hay Enter. Với Terminal được chọn, Enter mở ứng dụng. |
| Thanh địa chỉ Safari và Chrome | Gõ `t e r` rồi thêm một `r` khi đang có gợi ý. Sau đó gõ tiếp `m i n a l`. | Thấy `ter` rồi `terminal`, không có chữ bị lặp hoặc dính vào phần gợi ý. Các phím mũi tên và Enter vẫn chọn được gợi ý. |
| Spotlight, Safari và Chrome | Bấm Control + Shift + Space, gõ `t e r`. Xóa ô, chuyển lại tiếng Việt và gõ lại. | Tiếng Anh ra `ter`. Tiếng Việt ra `tẻ`. |
| TextEdit (bản InputMethodKit) | Gõ `tieengs Vieetj`, dùng Backspace khi đang gõ và chuyển sang ô nhập khác. | Thấy `tiếng Việt`. Backspace sửa từ đang soạn. Phím tiếp theo trong ô mới không sửa chữ của ô cũ. |

Chạy `bash test.sh` để kiểm tra lõi soạn chữ trên Linux hoặc macOS. Trên macOS, lệnh kiểm tra thêm InputMethodKit, phím tắt của bản chạy nền và trình cập nhật. Cần thử thực tế trên Mac: gõ nhanh khi ô nhập đang hiện gợi ý, chuyển giữa ô thường và ô bảo mật, bấm kiểm tra cập nhật khi mất mạng, và nâng cấp khi đã có bản cũ. Gói cập nhật không được chứa symlink; nếu sau này thêm framework có symlink, cần phương án tương thích trước khi phát hành. Trên macOS 27.0.1, lần cài đầu có thể cần đăng xuất rồi đăng nhập lại để **Tkey IMK** xuất hiện trong nhóm **Tiếng Việt**. Bản 0.4.3 đã được thử trực tiếp với TextEdit, ô Prompt của Claude, ô soạn My Documents của Zalo và Spotlight. Trong Spotlight, `wo` hiện gợi ý **Microsoft Word** trong cùng ô, `ter` ra `tẻ`, còn `terr` đưa chữ về `ter` và giữ gợi ý **Terminal**.

## Mã nguồn UniKey

`Vendor/UniKey` chứa các tệp cần thiết của x-unikey từ [bản sao mã nguồn](https://github.com/xmirror/unikey/tree/3521426b626facd78a12cf355e2353170cd62679). Giữ nguyên thông tin tác giả và giấy phép trong các tệp. Các bản giấy phép được kèm trong thư mục này. Thay đổi để build là bổ sung header chuỗi trong `usrkeymap.cpp` và loại hàm chuyển đổi tệp độc lập khỏi bản bộ gõ.
