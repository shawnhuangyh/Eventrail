<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · 繁體中文</p>

<p align="center">
  <img src="Design/AppIcon.png" alt="Eventrail App 圖示：藍色背景上一張象牙白的門票，缺口沿 E 字形穿過三個活動站點" width="128">
</p>

<h1 align="center">Eventrail</h1>

<p align="center"><a href="https://www.eventernote.com/">Eventernote</a> 的原生 iOS 配套 App——瀏覽活動、關注藝人，記下你去的每一場活動，從抽選到票根。</p>

<p align="center"><a href="docs/overview.md">功能概覽（英文）</a></p>

<!-- TODO: add a 📸 Screenshots section here once screenshots exist -->

## 📱 取得方式

Eventrail 正透過 TestFlight 進行 **Beta 測試**，支援 iPhone、iPad 和 Apple Watch，尚未在 App Store 上架。

<!-- TODO: add the public TestFlight invite link here -->

> Eventrail 是一個獨立專案，與 Eventernote 沒有關聯，也未獲其認可。

## ✨ 功能

- **🔍 原生瀏覽** — 搜尋 Eventernote 公開的活動和藝人，可依日期和地區篩選、依時間正序或倒序排列，也可以從網站自己的「今天」和「最新新增」清單開始；每個活動、藝人和場館都有自己的頁面
- **🎫 你自己的紀錄** — 把活動加入行程，記下參加過的每一輪抽選、座位、以任何幣別記錄的票價和備註；有沒有票，由中籤的那一輪決定
- **🎰 抽選** — 所有還在等結果的抽選集中在一份清單裡，依公布日排列，結果可以直接在清單中記錄，公布日當晚 8 點還會提醒
- **⏰ 提醒與整理券** — 記下場販開始、隨機整理券截止、付款截止等時間，提前多久通知由你決定；拿到整理券後掃描 QR Code，輕點一下就能查看排隊狀況；演出結束後掃描歌單的 QR Code，把歌單留在活動裡，也可以貼上 Apple Music 播放列表的連結，直接查看每一首歌
- **⭐ 收藏與關注** — 收藏活動、關注藝人，查看他們之後的所有出演日程；新增和有變動的日程會一直標示，直到你看過為止；也可以選擇在有新場次時收到通知
- **🗺️ 活動護照** — 一張標出你去過的場館的地圖，以及活動背後的數字：在活動上度過的時間、依席種統計的門票花費，還有抽選戰績
- **🎟️ 票根** — 把門票做成一張紀念圖片儲存或分享，座位可以遮住
- **⏱️ 即時動態** — 有票的活動當天，在鎖定畫面、動態島和 Apple Watch 的智慧型堆疊中，從入場一路跟到結束
- **🧩 小工具** — 在主畫面和鎖定畫面上：倒數到下一場活動的入場、等結果的抽選（結果公布後可直接在小工具上記錄當選或落選），以及往年這幾天去過的活動
- **⌚ Apple Watch App** — 把即將到來的活動戴在手腕上：倒數計時、座位和時間
- **📅 日曆同步** — 把行程寫入 App 自己的日曆，並在入場時間提醒
- **📥 匯入個人頁面** — 匯入 Eventernote 公開個人頁面的參加紀錄和收藏（唯讀，不需要密碼），再勾選你有票的活動
- **☁️ iCloud 同步** — 透過你的 iCloud 私人儲存空間在 iPhone 和 iPad 之間同步紀錄，App 沒有自己的伺服器
- **📲 接力** — 在 iPhone 上開啟的活動，可以在 iPad 上接著看，直接開啟同一場活動；在 Mac 或沒有安裝 Eventrail 的裝置上，則會在瀏覽器中開啟該活動的 Eventernote 頁面
- **💾 備份與恢復** — 把行程匯出為 `.eventrail` 檔案，隨時恢復
- **🌍 多語言** — 英文、日文、簡體中文和繁體中文；活動概要可在裝置上翻譯，時間可依場館當地或你所在的時區顯示

各項功能如何運作、你的資料如何處理，請參閱[功能概覽](docs/overview.md)（英文）。

## 🔧 開發

### 📋 環境需求

- iOS / iPadOS 26.0 以上；手錶 App 需要 watchOS 26.0 以上
- Xcode 26.0 以上（專案以 Xcode 27 開發）
- 不使用套件管理器，沒有任何第三方相依套件

### 🚀 快速開始

1. **複製儲存庫**

   ```bash
   git clone https://github.com/shawnhuangyh/Eventrail.git
   cd Eventrail
   ```

2. **在 Xcode 中開啟**

   ```bash
   open Eventrail.xcodeproj
   ```

3. **建置並執行** — 選擇模擬器或裝置，按 `⌘R`。`Eventrail` scheme 會一併建置小工具延伸功能和手錶 App，並將兩者嵌入。

   模擬器建置不需額外設定。實機建置需要在開發者帳號中為 App ID 啟用 iCloud（含 `iCloud.moe.shawn.Eventrail` CloudKit 容器）和推播通知，因為同步以 CloudKit 運作；還需要為 App 和小工具延伸功能都加上 App Group `group.moe.shawn.Eventrail`，即時動態的海報經由它傳遞。首次從 Xcode 進行實機建置時，自動簽署會註冊這個 App Group 以及延伸功能和手錶 App 的 App ID；無法自動註冊的簽署方式（例如 Xcode Cloud）需要它們事先存在。TestFlight 建置要能同步，須先在 CloudKit Console 把 CloudKit schema 部署到正式環境（Production）；之後每當模型新增類型或欄位，都要再部署一次——先用開啟了 iCloud 同步的開發建置執行一遍，讓開發環境（Development）的 schema 有這些內容可供部署。

   即時動態需要用實體 iPhone 檢查：模擬器的截圖不包含動態島，手錶模擬器也收不到即時動態。接力需要兩台登入同一 Apple 帳號的實體裝置才能檢查：模擬器無法接力。

### 常用指令

```bash
# 列出目前的 Xcode 可以建置的目標裝置
xcodebuild -scheme Eventrail -showdestinations

# 為模擬器建置
xcodebuild -scheme Eventrail -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# 執行單元測試
xcodebuild test -scheme Eventrail -destination 'platform=iOS Simulator,name=iPhone 18 Pro'

# 執行單一測試（Swift Testing 的測試名稱要加上 "()"，否則一個測試也不會執行）
xcodebuild test -scheme Eventrail -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  '-only-testing:EventrailTests/TrackingTests/twoDevicesEditingDifferentAnswersKeepBoth()'
```

Xcode 27 不再附帶 `Simulator.app`，模擬器視窗改為 `DeviceHub.app`（`open -b com.apple.dt.Devices`）。`xcrun simctl` 的用法不變。

## 🤝 參與貢獻

歡迎貢獻——可以提出 issue，或向 `main` 送出 pull request。

所有工作都提交到 `main`。`release` 是 TestFlight 測試者使用的版本：Xcode Cloud 從它建置，只有在某個版本準備好發布時，才透過從 `main` 發起的 pull request 推進。

### 提交訊息規範

本專案遵循 Conventional Commits 格式：

- 以類型開頭：`feat`、`fix`、`docs`、`test`、`refactor` 或 `chore`
- 主旨簡潔，使用祈使語氣
- 提交訊息和 pull request 都用英文撰寫
- pull request 的分支依類型命名（`feat/…`、`fix/…`）

```text
feat: remind on a lottery's results day at 8 PM
fix: stop the calendar mirror crashing on a new untimed event
docs: describe sync as SwiftData settles it
```

## 📝 授權條款

本專案採用 [MIT 授權條款](LICENSE)。此授權只涵蓋本 App 自身的原始碼，不涉及 Eventernote 的內容，那些內容仍歸該網站所有。

## 🙏 致謝

- [Eventernote](https://www.eventernote.com/)，提供 App 讀取的活動、藝人和場館資訊
- [日本國土地理院](https://www.gsi.go.jp/)，提供地址搜尋
- [OpenStreetMap](https://www.openstreetmap.org/copyright) 貢獻者，提供精確到建築物的場館位置
- [Apple 天氣](https://weatherkit.apple.com/legal-attribution.html)，提供活動場館的天氣預報
- [Frankfurter](https://frankfurter.dev/)，提供各國央行的參考匯率

---

**用 Swift 和 SwiftUI 以 ❤️ 打造**
