# 階段 1：環境盤點與技術選型（2026-10-28 實測）

## 實測結果

| 項目 | 結果 |
| --- | --- |
| OS | Windows 11 Home 10.0.26300 |
| 硬體 | i5-13450HX、31.6 GB RAM、RTX 5050 Laptop + Intel UHD、C: 剩 101.9 GB |
| 專案資料夾 | 空（非 Git repo） |
| Godot | 未安裝（PATH 與常見目錄皆無） |
| Unity / Unity Hub | 未安裝 |
| Android SDK / adb / emulator / sdkmanager | 未安裝（無 ANDROID_HOME） |
| Java | JDK 25（`C:\Program Files\Java\jdk-25`）；Godot 4.x Android 匯出需 JDK 17，JDK 25 不保證相容 |
| 其他 | git、node、python、dotnet 6/8/9、winget 1.29 可用 |
| 虛擬化 | HypervisorPresent = True（Hyper-V 平台啟用，Android emulator 理論上可用 WHPX；尚未實測） |

## 推薦：Godot 4.x + GDScript

- 單一約 60–100 MB 的免安裝 exe；Unity 需 Hub + Editor + Android 模組，數 GB 且需登入授權，無法無人值守。
- 場景 `.tscn`、腳本、`project.godot`、`export_presets.cfg` 皆為純文字，可由 AI 直接編輯與 diff。
- `godot --headless` 可跑 GDScript 單元測試與模擬時間循環，不需 GUI。
- 風險：需下載匯出範本（約 1 GB）、JDK 17、Android SDK（platform-tools、build-tools、platform、cmdline-tools），APK 簽署需 debug keystore。

## 需下載（等使用者同意後才執行）

1. Godot 4.x stable（Windows 免安裝 zip）→ `C:\Users\Jamie\Desktop\project\2317\tools\godot\`
2. Godot Android 匯出範本（約 1 GB）→ Godot 預設的 templates 目錄
3. JDK 17（Temurin，zip 版，不改系統 JAVA_HOME）→ `tools\jdk17\`
4. Android SDK cmdline-tools + platform-tools + build-tools + platform + emulator + system image（數 GB）→ `tools\android-sdk\`

全部放進專案 `tools\` 內，不修改系統 PATH 與全域設定，可整個刪除還原。
