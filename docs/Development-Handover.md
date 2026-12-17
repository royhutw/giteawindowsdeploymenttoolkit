# 開發交接紀錄

**紀錄日期：**2026-12-17

**依據：**目前 repository、專案規格文件與交談中的開發／測試結果。

**狀態：**Logging／Audit 與 Account 基礎模組已完成其目前切片；端到端部署及 VM 整合驗收尚未完成。

> 狀態用語：**已完成**表示模組範圍內已實作；**已驗證**表示有測試或檢查證據；**尚未測試**表示未在所述環境執行；**待確認**表示仍需決策或上游證據。

## 1. 專案目的及整體架構

本專案目標是以 Windows PowerShell 5.1 和 PSD1 設定檔，建置可重複、可稽核的 Gitea Server 與 Gitea Actions Runner 部署及生命週期管理工具。規格涵蓋安裝、設定、備份、還原、升級、解除安裝，以及 Windows Server 間搬遷；完整目標和限制見 [Guide.md](../Guide.md)。

主要架構原則：

- Server Binary 與資料分離；設定與秘密分離；操作需冪等、可續跑。
- Install、Configure、Backup、Restore、Upgrade、Uninstall 必須是清楚分離的操作模式。
- Gitea、PostgreSQL、Runner 使用不同服務身分；Runner 不應有 Gitea Data 或資料庫存取權。
- 支援 Single Host 與 Separate Runner Host；Windows Host Runner **沒有 Job 隔離**。
- 套件版本、來源、檔名、SHA-256、平台及架構由唯一 Package Manifest 鎖定；取得時間應另記錄為稽核事件，不回寫鎖定檔。不得把同一來源的 hash 當成發布者身份證明。

預定入口腳本包括 `Install.ps1`、`Configure.ps1`、`Backup.ps1`、`Restore.ps1`、`Upgrade.ps1`、`Uninstall.ps1` 及 `Test-Deployment.ps1`，目前尚未實作。[README.md](../README.md) 所述「尚未加入實作模組」已落後於實際狀態，後續應更新。

## 2. 已完成的模組與功能

下列模組已有實作及單元測試涵蓋；這不代表已完成主機整合或正式部署驗收。

| 模組 | 目前功能 | 狀態 |
|---|---|---|
| [Gitea.Common](../modules/Gitea.Common/Gitea.Common.psm1) | 路徑正規化與詞法路徑包含檢查；冪等建目錄；不經 Shell 啟動外部程序、處理參數引用、逾時及結構化退出碼結果。 | **已實作、已單元測試。**輸出擷取需明確啟用，文件限制每個 stream 為 1 MiB。 |
| [Gitea.Config](../modules/Gitea.Config/Gitea.Config.psm1) | 以 `Import-PowerShellDataFile` 載入 PSD1；檢查欄位、型別、版本、路徑、連接埠及跨欄位規則；載入權威 Package Manifest 並比對選定產品版本／通道；正規化設定路徑；產生遮蔽敏感值的設定差異。 | **已實作、已單元測試。**Manifest 跨比對只接受目前 Windows amd64 選擇；不負責主機預檢或變更服務。 |
| [Gitea.State](../modules/Gitea.State/Gitea.State.psm1) | 設定 hash、安裝狀態讀寫與轉移、retry-safe 續跑、install lock；JSON 使用同目錄暫存檔及原子替換。 | **已實作、已單元測試。**雜湊不是防竄改簽章；ACL 和操作級互斥尚未完成。詳見 [Gitea.State README](../modules/Gitea.State/README.md)。 |
| [Gitea.Download](../modules/Gitea.Download/Gitea.Download.psm1) | Package Manifest schema v2 驗證及載入；依名稱、精確版本、通道、平台、架構選取項目；Online／Offline 共用同一 Manifest 與 SHA-256 驗證；暫存後驗證、拒絕覆寫不同檔案、`-WhatIf`。 | **已實作、已單元測試；僅限此模組範圍。**唯讀 Manifest 不含實際取得日期；不驗證發布者簽章或二進位檔真實版本／架構／格式。正式 release lock entries 尚未決定。 |
| [Gitea.Database](../modules/Gitea.Database/Gitea.Database.psm1) | SQLite 資料庫路徑的唯讀前置檢查；驗證目錄存在、檔案路徑位於資料庫目錄內，回報目標是否已存在。 | **僅完成 SQLite path-preflight 切片並已單元測試。**不建立／開啟資料庫、不驗證 SQLite 格式或完整性，也不初始化 Gitea schema。 |
| [Gitea.Server](../modules/Gitea.Server/Gitea.Server.psm1) | 唯讀檢查 Server／Data target 路徑，並回報 TCP port 是否出現在系統 active listener 清單。 | **僅完成 path／port preflight 切片並已單元測試。**不保留 port、不檢查服務、ACL、Gitea Binary 或版本相容性。 |
| [Gitea.Logging](../modules/Gitea.Logging/Gitea.Logging.psm1) | 固定欄位的 JSON Lines Operational／Audit event、輸入 allowlist、固定錯誤摘要、`-WhatIf`。 | **已實作、已單元測試。**不建立日誌目錄、不設 ACL、不輪替；呼叫端負責路徑、保護、保留與同檔寫入序列化。 |
| [Gitea.Account](../modules/Gitea.Account/Gitea.Account.psm1) | 冪等建立本機群組／帳號、確保 membership、以 SID 字串指定成員、Audit 整合、`-WhatIf`／`-Confirm`。 | **已實作、已單元測試。**不重設既有密碼；僅建立新帳號時接受呼叫端提供的 `SecureString`。 |

其他實作細節見 [Gitea.Common README](../modules/Gitea.Common/README.md)、[Gitea.Config README](../modules/Gitea.Config/README.md)、[Gitea.State README](../modules/Gitea.State/README.md)、[Gitea.Download README](../modules/Gitea.Download/README.md)、[Gitea.Logging README](../modules/Gitea.Logging/README.md)、[Gitea.Account README](../modules/Gitea.Account/README.md) 與 [Unit Tests README](../tests/Unit/README.md)。

## 3. 最近完成的模組及進度

最近完成的工作依序包括 **Gitea.Download、Gitea.Logging、Gitea.Account、Gitea.Database SQLite path-preflight、Gitea.Server target-path preflight**：

- **Logging：**JSON Lines，呼叫端明確提供路徑；模組不建立目錄、不管理 ACL 或輪替。欄位採固定 schema／allowlist，不接受自由文字、例外訊息、程序輸出或命令列。
- **Account：**只負責本機 group/user 建立與 membership；先寫 Audit 開始事件，logger 失敗時不開始修改。操作失敗不自動回滾已建立資源，安全重跑可續做。
- **Database：**`Test-GiteaSQLiteDatabasePath` 僅檢查明確提供的絕對路徑、資料庫目錄／父目錄存在性、字面路徑包含關係及目標存在狀態；不碰資料庫內容，不代表目標已證實為 SQLite。
- **Server：**`Test-GiteaServerTargetPaths` 僅觀察 Server／Data 兩個 target 的 absent／empty／non-empty 狀態；`Test-GiteaServerTcpPort` 僅查詢 active TCP listeners。非空路徑要求人工檢視；檔案衝突、路徑重疊及目標本身為 reparse point 會拒絕。Port 結果只是快照，不保證後續 bind 成功；這些都不是完整部署 Preflight。
- **Download／Package Manifest：**Manifest schema v2 是只讀鎖定檔；Config 和 Download 共用其驗證，Online／Offline 都從同一份 Manifest 取得 URL、檔名及 hash。沒有寫入快取側的第二份權威清單。來源真偽、簽章及二進位內容仍未驗證。
- **WinSW／Service Config：**PSD1 只選擇 WinSW Version 與 ReleaseChannel（預設 Stable）；服務設定採 Guide 定義的巢狀 `Service.Gitea`／`Service.Runner` 結構。尚未開始 `Gitea.WinSW` 安裝實作。
- **驗證：**最新完整 Unit suite 在 Windows PowerShell 5.1 與 PowerShell 7 各為 **99 passed、0 failed**；下載測試用 mock，沒有實際網路下載；測試未連線正式服務。

## 4. 尚未完成的功能

依 [Guide.md](../Guide.md) 的模組規劃和現有檔案盤點：

- **Phase 1 部分完成：**Config、Logging／Audit、State／Lock、Download、Account，以及 Database／Server 的唯讀 path-preflight 已有實作；SQLite 初始化、Gitea Admin 建立、Windows Service、基本健康檢查及流程入口尚未完成。
- **尚無實作檔的模組：**Gitea.Security、Gitea.Runner、Gitea.Service、Gitea.Firewall、Gitea.Backup、Gitea.Restore、Gitea.Report。這些目錄目前主要有 README／規格，而非 PowerShell 模組實作。
- **無安裝／操作入口腳本：**[scripts/](../scripts/) 尚未提供上述生命週期入口。
- **未完成階段：**PostgreSQL 安裝與隔離、秘密管理和 ACL、Runner 註冊與服務、備份／還原／跨機遷移、HTTPS、升級與解除安裝。
- **整合與遷移驗收未建立：**[Integration 測試說明](../tests/Integration/README.md) 和 [Migration 測試說明](../tests/Migration/README.md) 目前是測試用途說明，不是已完成的 VM 測試案例。

## 5. 已確認的重要設計決策

- 目標相容環境是 **Windows PowerShell 5.1**；PowerShell 7 可作額外相容性測試，不可成為第一版必要條件。
- PSD1 設定須用 `Import-PowerShellDataFile`；未知欄位和未釘選的版本應拒絕。`latest` 禁止用於正式安裝。
- `Download.ManifestPath` 指向唯一 Package Manifest（schema v2）；PSD1 不重複存放來源 URL、檔名或 SHA-256。正式設定載入必須通過 `Import-GiteaConfiguration` 的全 Manifest 驗證與已選產品比對。
- WinSW `ReleaseChannel` 預設 Stable。PreRelease 必須明確選取版本並匹配 Manifest Approval（核准人、UTC 時間、套件版本、SHA-256、依據）；未知欄位及單獨的 `ApprovalReference` 不接受。程式驗證欄位與相符性，不會密碼學驗證核准人身分。
- 目前尚無已核准的正式 package entries；不得把測試用 metadata 或文件佔位值用於部署。
- 一般設定檔不能放密碼、Token、私鑰、Gitea `SECRET_KEY` 或 `INTERNAL_TOKEN`。
- 已完成、既有或失敗的安裝狀態不可在一般 Install 流程中被重設；Resume 必須根據狀態及 retry-safe 資訊判定。
- 不可在一般 Install 中切換 SQLite／PostgreSQL，也不可把 Restore、Upgrade 或 Uninstall 混成一般安裝動作。
- 變更或破壞操作要有明確確認與 `WhatIf`／dry-run 路徑，不可無授權覆寫現有資料。
- Runner 和 Gitea／DB／安全秘密須維持隔離；Host Runner 只適合可信任 repository，不得描述為有 Job 隔離。
- 上游 CLI、Gitea／Runner 相容性、PostgreSQL、WinSW 與 Windows 權限行為都不能猜，必須以選定版本的官方文件和 disposable VM 整合測試確認。這些約束見 [Guide.md](../Guide.md) 和 [Copilot repository instructions](../.github/copilot-instructions.md)。
- Logging 採 JSON Lines、呼叫端提供明確日誌路徑、模組不輪替；日誌 ACL 與保留策略尚由呼叫端負責。
- Account 目前僅建立本機使用者／群組並加入 membership；新帳號密碼由呼叫端以 `SecureString` 提供，不設定 `PasswordNeverExpires`，不處理 Service Logon Right。
- Account 實作目標涵蓋 Windows Server 2012 R2 64-bit 與 Windows 10 64-bit；這不等同已決定整個產品的 Windows 支援矩陣，亦未完成該等環境的 VM 整合驗證。
- SQLite path-preflight 只做字面路徑檢查；資料庫目錄／目標 ACL、reparse point、SQLite 內容及 Gitea 版本相容性需由後續安全／初始化流程驗證。
- Server path／port preflight 是版本無關的唯讀切片；只檢查設定的最終 Server／Data 目錄是否為 reparse point，Port 只比對當下 active TCP listeners；不檢查 ancestor reparse point、ACL、services、installation state 或 package integrity，也不保留 port。

## 6. 安全性要求及限制條件

**必須維持：**

- 不把密碼、Runner registration token、`.runner` 內容、私鑰或 Gitea 安全金鑰寫進 PSD1、Git、日誌、測試輸出或報告。
- 不以 LocalSystem 或 Administrator 作為預設服務身分。
- Runner 不得取得 Gitea Data、資料庫或安全秘密的權限。
- 不得在單元測試中修改真實服務；整合測試僅能對明確指定的 disposable Windows Server VM 執行。
- 外部程序必須安全呼叫並檢查退出碼；避免把秘密放在命令列。
- 服務、資料庫、資料、Runner、備份、狀態和安全邊界需保持分離。

**現有實作限制：**

- [Gitea.Common README](../modules/Gitea.Common/README.md) 說明路徑包含檢查是詞法比較，不解析 junction 或 symbolic link；安全敏感路徑須另驗 reparse point 和 ACL。
- [Gitea.State README](../modules/Gitea.State/README.md) 說明 state／lock 的 integrity hash 未加密簽章，不能防止有權限者蓄意竄改；目前不設定 ACL、不簽章，也沒有操作級 mutex。
- [Gitea.Download README](../modules/Gitea.Download/README.md) 說明 SHA-256 只證明位元組符合提供的 hash；若 hash 與套件來自同一個未驗證來源，不能證明發布者身份。
- [Gitea.Logging README](../modules/Gitea.Logging/README.md) 說明模組不驗證 caller 提供資料的來源、不設定日誌 ACL／保留政策，也不輪替；呼叫端不得透過其他通道傳入秘密。
- [Gitea.Account README](../modules/Gitea.Account/README.md) 說明只檢查目標帳號／群組對內建 Administrators 的直接 membership，不檢查巢狀群組或其他特權群組；Service Logon Right、服務設定與目錄 ACL 尚未實作。
- [Gitea.Database README](../modules/Gitea.Database/README.md) 說明 SQLite 前置檢查不建立或解析資料庫、不驗證 SQLite 完整性、不套用 ACL，也不解析 junction／symbolic link；PostgreSQL 安裝與連線測試未實作。
- [Gitea.Server README](../modules/Gitea.Server/README.md) 說明 Server 模組目前只做 path／active-port preflight；Binary、app.ini、schema、Admin 與健康檢查仍須等鎖定 Gitea 版本及驗證契約後再實作。

## 7. 已知問題、Bug 與尚未解決的議題

### 已知文件不一致

- [README.md](../README.md) 說明目前處於規格與 foundation 階段，並稱模組和入口腳本尚未實作；這和目前已有 Common、Config、State、Download 程式碼不符。
- [Guide.md](../Guide.md) 的 Download 職責包含 hash 與簽章驗證；目前模組只完成 SHA-256，README 已揭露簽章尚未實作。要達成 Guide 的原始範圍，仍需先核准驗證方法與信任政策。

### 已知限制／未完成驗證（不等同已確認 Bug）

- Download 只檢查 HTTPS、host 存在，並拒絕 URL credentials、query 和 fragment；它**不確認 host 是官方或真正公開來源**。來源 URL 仍須人工審核，尤其 path 不應包含秘密。
- Download 不驗證實際二進位版本、架構、檔案格式或簽章。Manifest 欄位只是預期值，不能代替內容驗證。
- Package Manifest 只驗結構、來源 URL 形式及 SHA-256 格式；不認證 Manifest 作者、核准人身分或官方來源。Release URL/hash 需人工審核後才可納入正式 Manifest。
- 取得時間目前不寫回 Package Manifest；尚未串接 Download acquisition event 到 Logging。
- State 的 ACL、HMAC／簽章、操作級互斥和詳細安全日誌尚未實作。
- 根據 [config.schema.md](../config/schema/config.schema.md)，Config 模組只做結構與跨欄位檢查；檔案存在、Port、服務、帳號、ACL、套件內容等主機檢查仍待 Preflight 實作。
- [config.example.psd1](../config/config.example.psd1) 含 `PINNED_VERSION` 之類文件佔位值，**不是可直接部署的有效設定**。

### 尚待確認

整個產品支援的 Windows Server 版本矩陣、第一版 Gitea／Runner／PostgreSQL／WinSW 版本、Runner CLI 與 token 取得方式、Admin 建立命令、Secret Provider、備份位置／加密／保留策略、HTTPS CA、DNS 搬遷及是否需要 Git SSH，詳見 [Guide.md 的待確認事項](../Guide.md)。Account 的目標 OS 切片已選定 Windows Server 2012 R2 64-bit 與 Windows 10 64-bit，但尚未在 disposable VM 驗證。

## 8. 下一步建議執行的工作

1. **在明確指定的 disposable VM 驗證 Account。**先確認 Windows Server 2012 R2／Windows 10 64-bit 上的 LocalAccounts cmdlet、SID membership 與中途失敗續跑；不要在開發主機建立真實帳號。
2. **決定並驗證 Service Logon Right 的實作方式與復原政策。**再將帳號 provision 與服務模組串接；維持模組職責和操作模式分離。
3. **選定並驗證第一版 Gitea 版本及 SQLite 設定契約。**再實作 Gitea Server Binary、app.ini、schema 初始化、Admin 建立與健康檢查；不可猜測 Gitea CLI 或資料庫路徑行為。
4. **建立 disposable VM 整合驗收。**驗證真實服務、ACL、重開機、自動啟動與安裝中斷續跑；不要用本機正式服務代替。
5. **確認產品版本與正式來源後，建立並人工核准 Package Manifest entries。**不要猜 Release URL 或 SHA-256；之後再決定來源信任、簽章或二進位內容驗證策略。
6. **更新根目錄 README 與模組／操作文件**，使文件狀態反映已實作範圍和已知限制。

## 9. 開發環境、相依套件及必要設定

**本次檢視到的環境：**

- Windows 開發主機。
- Windows PowerShell：5.1（環境回報版本 `5.1.26100.10248`）。
- PowerShell 7：`7.6.11`。
- Pester：`3.4.0`，兩個 PowerShell 環境均可使用。
- Repository 分支：`master`。
- 未在專案中看到明確鎖定 Pester 版本的 dependency manifest；換機後需確認 Pester 已安裝，並以 5.1 為主要驗證環境。

**已執行且可複用的測試命令：**

```powershell
Invoke-Pester -Path .\tests\Unit
```

最新完整單元測試在 Windows PowerShell 5.1 和 PowerShell 7 各為 **99 passed、0 failed**；線上下載測試用 mock，沒有實際網路下載；Account 測試 mock 所有 LocalAccounts cmdlet，未修改主機帳號或群組。

**尚未安裝或驗證：**Gitea、Runner、PostgreSQL、WinSW 的正式版本與安裝設定。專案目前沒有可執行的端到端部署流程，也沒有可據以確認這些產品相容性的整合測試。

## 10. 接手開發時需要特別注意的事項

本次規格與 Config／Download manifest foundation 修改尚未提交，涉及 `Guide.md`、`config.example.psd1`、`config.schema.md`、Gitea.Config／Gitea.Download 模組文件與程式碼、兩個對應 Unit 測試檔及本文件。不得只依賴 Git commit 保存這些工作區變更。

換機或開始新工作時仍應先確認 `git status --short --branch`，再閱讀 [Guide.md](../Guide.md)、[設定 Schema](../config/schema/config.schema.md) 和對應模組文件；尤其不可把 README 的限制略過，也不要將 `PINNED_VERSION` 佔位設定當成實際部署參數。
