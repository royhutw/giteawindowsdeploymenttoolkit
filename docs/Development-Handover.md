# 開發交接紀錄

**紀錄日期：**2026-12-17

**依據：**目前 repository、專案規格文件與交談中的開發／測試結果。

**狀態：**Logging／Audit、Account、WinSW manifest-verified binary staging、Service 唯讀狀態查詢、Report 固定欄位產生器、Firewall 非變更規則計畫、Security 私鑰路徑檢查、Runner 目標路徑 preflight、Backup 目的地路徑 preflight 與 Restore 目標路徑 preflight 已完成目前切片；端到端部署及 VM 整合驗收尚未完成。

> 狀態用語：**已完成**表示模組範圍內已實作；**已驗證**表示有測試或檢查證據；**尚未測試**表示未在所述環境執行；**待確認**表示仍需決策或上游證據。

## 1. 專案目的及整體架構

本專案目標是以 Windows PowerShell 5.1 和 PSD1 設定檔，建置可重複、可稽核的 Gitea Server 與 Gitea Actions Runner 部署及生命週期管理工具。規格涵蓋安裝、設定、備份、還原、升級、解除安裝，以及 Windows Server 間搬遷；完整目標和限制見 [Guide.md](../Guide.md)。

主要架構原則：

- Server Binary 與資料分離；設定與秘密分離；操作需冪等、可續跑。
- Install、Configure、Backup、Restore、Upgrade、Uninstall 必須是清楚分離的操作模式。
- Gitea、PostgreSQL、Runner 使用不同服務身分；Runner 不應有 Gitea Data 或資料庫存取權。
- 支援 Single Host 與 Separate Runner Host；Windows Host Runner **沒有 Job 隔離**。
- 套件版本、來源、檔名、SHA-256、平台及架構由唯一 Package Manifest 鎖定；取得時間應另記錄為稽核事件，不回寫鎖定檔。不得把同一來源的 hash 當成發布者身份證明。

預定入口腳本包括 `Install.ps1`、`Configure.ps1`、`Backup.ps1`、`Restore.ps1`、`Upgrade.ps1`、`Uninstall.ps1` 及 `Test-Deployment.ps1`，目前尚未實作。根目錄 [README.md](../README.md) 已更新為目前的 foundation 狀態。

## 2. 已完成的模組與功能

下列模組已有實作及單元測試涵蓋；這不代表已完成主機整合或正式部署驗收。

| 模組 | 目前功能 | 狀態 |
|---|---|---|
| [Gitea.Common](../modules/Gitea.Common/Gitea.Common.psm1) | 路徑正規化與詞法路徑包含檢查；冪等建目錄；不經 Shell 啟動外部程序、處理參數引用、逾時及結構化退出碼結果。 | **已實作、已單元測試。**輸出擷取需明確啟用，文件限制每個 stream 為 1 MiB。 |
| [Gitea.Config](../modules/Gitea.Config/Gitea.Config.psm1) | 以 `Import-PowerShellDataFile` 載入 PSD1；檢查欄位、型別、版本、路徑、連接埠及跨欄位規則；載入權威 Package Manifest 並比對選定產品版本／通道；正規化設定路徑；產生遮蔽敏感值的設定差異。 | **已實作、已單元測試。**Manifest 跨比對只接受目前 Windows amd64 選擇；不負責主機預檢或變更服務。 |
| [Gitea.State](../modules/Gitea.State/Gitea.State.psm1) | 設定 hash、安裝狀態讀寫與轉移、retry-safe 續跑、install lock；JSON 使用同目錄暫存檔及原子替換。 | **已實作、已單元測試。**雜湊不是防竄改簽章；ACL 和操作級互斥尚未完成。詳見 [Gitea.State README](../modules/Gitea.State/README.md)。 |
| [Gitea.Download](../modules/Gitea.Download/Gitea.Download.psm1) | Package Manifest schema v2 驗證及載入；依名稱、精確版本、通道、平台、架構選取項目；Online／Offline 共用同一 Manifest 與 SHA-256 驗證；暫存後驗證、拒絕覆寫不同檔案、`-WhatIf`。 | **已實作、已單元測試；僅限此模組範圍。**唯讀 Manifest 不含實際取得日期；不驗證發布者簽章或二進位檔真實版本／架構／格式。正式 release lock entries 尚未決定。 |
| [Gitea.Backup](../modules/Gitea.Backup/Gitea.Backup.psm1) | 唯讀檢查明確指定的備份目的地與來源路徑；拒絕詞法路徑重疊，回報目的地 absent／empty／non-empty，拒絕目標路徑鏈上的 reparse point。 | **僅完成目的地路徑 preflight 切片並已單元測試。**不建立備份、不驗證來源清單完整性、磁碟／空間、ACL、服務或資料庫一致性，也不產生 Manifest／Hash 或加密。 |
| [Gitea.Restore](../modules/Gitea.Restore/Gitea.Restore.psm1) | 唯讀檢查多個獨立 Restore target，拒絕 target 彼此重疊或與 caller-supplied protected paths 重疊，回報 target 狀態並拒絕 target path chain 上的 reparse point。 | **僅完成目標路徑 preflight 切片並已單元測試。**不驗證 Backup Manifest／Hash、版本或 DB 相容性，不申請核准、不修改資料或 ACL。 |
| [Gitea.Database](../modules/Gitea.Database/Gitea.Database.psm1) | SQLite 資料庫路徑的唯讀前置檢查；驗證目錄存在、檔案路徑位於資料庫目錄內，回報目標是否已存在。 | **僅完成 SQLite path-preflight 切片並已單元測試。**不建立／開啟資料庫、不驗證 SQLite 格式或完整性，也不初始化 Gitea schema。 |
| [Gitea.Server](../modules/Gitea.Server/Gitea.Server.psm1) | 唯讀檢查 Server／Data target 路徑，並回報 TCP port 是否出現在系統 active listener 清單。 | **僅完成 path／port preflight 切片並已單元測試。**不保留 port、不檢查服務、ACL、Gitea Binary 或版本相容性。 |
| [Gitea.Logging](../modules/Gitea.Logging/Gitea.Logging.psm1) | 固定欄位的 JSON Lines Operational／Audit event、輸入 allowlist、固定錯誤摘要、`-WhatIf`。 | **已實作、已單元測試。**不建立日誌目錄、不設 ACL、不輪替；呼叫端負責路徑、保護、保留與同檔寫入序列化。 |
| [Gitea.Account](../modules/Gitea.Account/Gitea.Account.psm1) | 冪等建立本機群組／帳號、確保 membership、以 SID 字串指定成員、Audit 整合、`-WhatIf`／`-Confirm`。 | **已實作、已單元測試。**不重設既有密碼；僅建立新帳號時接受呼叫端提供的 `SecureString`。 |
| [Gitea.WinSW](../modules/Gitea.WinSW/Gitea.WinSW.psm1) | 從已驗證的 schema v2 Package Manifest 精確選取 WinSW Windows amd64 版本／通道，重驗 SHA-256，將原始檔名落地至版本目錄；冪等、no-clobber、`-WhatIf`。 | **僅完成 manifest-verified binary staging 切片並已單元測試。**不下載、不改名、不檢查二進位內容／簽章、不執行 WinSW、不產生 XML、不修改服務或 ACL。 |
| [Gitea.Service](../modules/Gitea.Service/Gitea.Service.psm1) | 唯讀列舉本機 Windows Services，按名稱不分大小寫精確匹配，回傳服務存在狀態、目前狀態及是否可停止。 | **僅完成唯讀狀態查詢切片並已單元測試。**不讀取執行檔路徑或服務帳號，不控制／修改服務，不產生 XML 或呼叫 WinSW。 |
| [Gitea.Runner](../modules/Gitea.Runner/Gitea.Runner.psm1) | 唯讀檢查 Runner 安裝目錄及 WorkDirectory 的絕對路徑、包含／重疊關係、檔案系統狀態與 reparse point。 | **僅完成目標路徑 preflight 切片並已單元測試。**不安裝、設定、註冊或啟動 Runner，不管理服務身分／ACL，也不讀取 `.runner`。 |
| [Gitea.Report](../modules/Gitea.Report/Gitea.Report.psm1) | 依封閉欄位與狀態 allowlist 產生 Markdown 或 JSON Deployment Report 內容；限制 ID、版本和 ROOT_URL，拒絕自由文字。 | **僅完成固定 schema 的部署摘要格式化切片並已單元測試。**不寫檔、不管理 ACL／保留、不產生 operation／audit reports，呼叫端仍須提供可信狀態。 |
| [Gitea.Firewall](../modules/Gitea.Firewall/Gitea.Firewall.psm1) | 驗證 Gitea configuration，產生僅含 Gitea HTTP／可選 HTTPS 的 inbound TCP rule plan；來源、Profile、Port、名稱與描述明確。 | **僅完成非變更規則計畫並已單元測試。**不列舉、建立、修改或移除實際防火牆規則；Profile 尚未納入 PSD1 schema。 |
| [Gitea.Security](../modules/Gitea.Security/Gitea.Security.psm1) | 唯讀確認私鑰檔存在、位於明確指定的 repository root 之外，且 key／repository path chain 不含 reparse point；不讀取 key 內容。 | **僅完成私鑰路徑檢查切片並已單元測試。**不檢查 ACL、金鑰格式／內容或憑證信任，不產生／輪替金鑰，也不實作 Secret Provider。 |

其他實作細節見 [Gitea.Common README](../modules/Gitea.Common/README.md)、[Gitea.Config README](../modules/Gitea.Config/README.md)、[Gitea.State README](../modules/Gitea.State/README.md)、[Gitea.Download README](../modules/Gitea.Download/README.md)、[Gitea.Backup README](../modules/Gitea.Backup/README.md)、[Gitea.Restore README](../modules/Gitea.Restore/README.md)、[Gitea.Logging README](../modules/Gitea.Logging/README.md)、[Gitea.Account README](../modules/Gitea.Account/README.md)、[Gitea.WinSW README](../modules/Gitea.WinSW/README.md)、[Gitea.Service README](../modules/Gitea.Service/README.md)、[Gitea.Report README](../modules/Gitea.Report/README.md)、[Gitea.Firewall README](../modules/Gitea.Firewall/README.md)、[Gitea.Security README](../modules/Gitea.Security/README.md) 與 [Unit Tests README](../tests/Unit/README.md)。

## 3. 最近完成的模組及進度

最近完成的工作依序包括 **Gitea.Restore target-path preflight、Gitea.Backup destination-path preflight、Gitea.Runner target-path preflight、Gitea.Security 私鑰路徑檢查、Gitea.Firewall rule plan、Gitea.Report deployment summary、Gitea.Service 唯讀狀態查詢、Gitea.WinSW binary staging、Gitea.Download、Gitea.Logging、Gitea.Account、Gitea.Database SQLite path-preflight、Gitea.Server target-path preflight**：

- **Logging：**JSON Lines，呼叫端明確提供路徑；模組不建立目錄、不管理 ACL 或輪替。欄位採固定 schema／allowlist，不接受自由文字、例外訊息、程序輸出或命令列。
- **Account：**只負責本機 group/user 建立與 membership；先寫 Audit 開始事件，logger 失敗時不開始修改。操作失敗不自動回滾已建立資源，安全重跑可續做。
- **Database：**`Test-GiteaSQLiteDatabasePath` 僅檢查明確提供的絕對路徑、資料庫目錄／父目錄存在性、字面路徑包含關係及目標存在狀態；不碰資料庫內容，不代表目標已證實為 SQLite。
- **Server：**`Test-GiteaServerTargetPaths` 僅觀察 Server／Data 兩個 target 的 absent／empty／non-empty 狀態；`Test-GiteaServerTcpPort` 僅查詢 active TCP listeners。非空路徑要求人工檢視；檔案衝突、路徑重疊及目標本身為 reparse point 會拒絕。Port 結果只是快照，不保證後續 bind 成功；這些都不是完整部署 Preflight。
- **Download／Package Manifest：**Manifest schema v2 是只讀鎖定檔；Config 和 Download 共用其驗證，Online／Offline 都從同一份 Manifest 取得 URL、檔名及 hash。沒有寫入快取側的第二份權威清單。來源真偽、簽章及二進位內容仍未驗證。
- **WinSW staging／Service Config：**PSD1 只選擇 WinSW Version 與 ReleaseChannel（預設 Stable）；服務設定採 Guide 定義的巢狀 `Service.Gitea`／`Service.Runner` 結構。`Gitea.WinSW` 僅重驗 manifest hash 並將原始檔名複製至版本目錄，no-clobber、冪等且支援 `-WhatIf`；不下載、改名、執行 Wrapper、產生 XML 或管理 Service。
- **Service：**`Get-GiteaServiceStatus` 只讀取本機 Service 清單，回傳精簡狀態快照；錯誤摘要固定且不回傳原生服務物件。服務控制、設定和 WinSW 整合仍待特定 Release 查核。
- **Report：**`New-GiteaDeploymentReport` 僅接受明確 scalar fields 和固定狀態值，輸出 Markdown 或 JSON 字串；拒絕 URL credentials、path、query、fragment 及敏感樣式字串。報告寫入、ACL 與操作／Audit 摘要尚未實作。
- **Firewall：**`New-GiteaFirewallRulePlan` 只依有效設定產生 HTTP 與可選 HTTPS 的固定 allow-rule plan；不執行 NetSecurity cmdlet、不包含 PostgreSQL／SSH Port。呼叫端必須明確提供 Profile，因目前 schema 尚無 Profile 欄位。
- **Security：**`Test-GiteaPrivateKeyLocation` 僅檢查私鑰檔案存在、在 repository root 外，並拒絕 key 或 repository path chain 上的 reparse point；不讀 key bytes。ACL、格式檢查、Secret Provider 和 key lifecycle 未實作。
- **Runner：**`Test-GiteaRunnerTargetPaths` 僅檢查 Runner／WorkDirectory 是否為絕對路徑、工作目錄是否在 Runner 路徑內、是否與 Data／Database 重疊、目標狀態及 path chain 上的 reparse point；不建立或修改目錄。Runner CLI、設定格式、註冊 Token 傳遞及服務仍待 pinned release 文件與安全流程確認。
- **Backup：**`Test-GiteaBackupTargetPaths` 僅對呼叫端提供的來源路徑執行詞法重疊檢查，並唯讀回報目的地狀態；它不會確認來源清單完整，也不確認目的地位於另一個 volume。實際一致性備份、Manifest／Hash、加密及保留策略仍未實作。
- **Restore：**`Test-GiteaRestoreTargetPaths` 檢查提供的 target roots 互不重疊，且不與 caller-supplied protected paths 重疊；唯讀回報 absent／empty／non-empty，拒絕目標路徑鏈 reparse point。非空目標只標示需審查，不執行任何覆寫；Manifest、Hash、相容性及核准流程尚未實作。
- **驗證：**最新完整 Unit suite 在 Windows PowerShell 5.1 與 PowerShell 7 各為 **162 passed、0 failed**。Backup／Restore 測試僅使用 Pester 暫存目錄；沒有建立備份或還原資料、讀取正式資料或操作服務。

## 4. 尚未完成的功能

依 [Guide.md](../Guide.md) 的模組規劃和現有檔案盤點：

- **Phase 1 部分完成：**Config、Logging／Audit、State／Lock、Download、Account、WinSW manifest-verified binary staging、Service 唯讀狀態查詢，以及 Database／Server／Runner 的唯讀 preflight 已有實作；SQLite 初始化、Gitea Admin 建立、Windows Service 管理、基本健康檢查及流程入口尚未完成。
- **Restore 後續工作：**目前只有 target-path preflight；Backup Manifest／必要元件與 Hash 驗證、來源／目標版本及資料庫相容性、磁碟／Port 檢查、核准／Audit、ACL 修復與實際還原均未實作。
- **Backup 後續工作：**目前只有目的地路徑 preflight；維護窗口、服務停止／恢復流程、SQLite／PostgreSQL 一致性策略、備份封裝與必要元件驗證、Manifest／Hash、加密、Volume／空間檢查及保留政策都未完成。
- **Runner 後續工作：**目前只有唯讀目標路徑 preflight；binary/config、註冊、Token 安全傳遞、服務、ACL、健康檢查和 Host Runner 資源限制尚未實作。
- **Security 後續工作：**目前只有私鑰路徑檢查；Secret Provider、金鑰產生／持久化／輪替、ACL 和憑證信任仍待政策與驗證。
- **Report 後續工作：**目前只有 deployment summary 字串產生；Lifecycle integration、操作／Audit 報告、受保護輸出檔、ACL 與 retention 尚未完成。
- **Firewall 後續工作：**目前只有規則計畫；Profile 設定欄位需決策並納入 schema，實際規則盤點、建立／移除、ownership 驗證及 before/after Audit 尚未完成。
- **無安裝／操作入口腳本：**[scripts/](../scripts/) 尚未提供上述生命週期入口。
- **未完成階段：**PostgreSQL 安裝與隔離、秘密管理和 ACL、Runner 註冊與服務、備份／還原／跨機遷移、HTTPS、升級與解除安裝。
- **整合與遷移驗收未建立：**[Integration 測試說明](../tests/Integration/README.md) 和 [Migration 測試說明](../tests/Migration/README.md) 目前是測試用途說明，不是已完成的 VM 測試案例。

## 5. 已確認的重要設計決策

- 目標相容環境是 **Windows PowerShell 5.1**；PowerShell 7 可作額外相容性測試，不可成為第一版必要條件。
- PSD1 設定須用 `Import-PowerShellDataFile`；未知欄位和未釘選的版本應拒絕。`latest` 禁止用於正式安裝。
- `Download.ManifestPath` 指向唯一 Package Manifest（schema v2）；PSD1 不重複存放來源 URL、檔名或 SHA-256。正式設定載入必須通過 `Import-GiteaConfiguration` 的全 Manifest 驗證與已選產品比對。
- WinSW `ReleaseChannel` 預設 Stable。PreRelease 必須明確選取版本並匹配 Manifest Approval（核准人、UTC 時間、套件版本、SHA-256、依據）；未知欄位及單獨的 `ApprovalReference` 不接受。程式驗證欄位與相符性，不會密碼學驗證核准人身分。
- `Gitea.WinSW` 目前只接受 Windows amd64 的精確 manifest 項目，拒絕不安全的版本目錄名稱、來源／目標 reparse point 及 hash 不符；既有不同內容絕不覆寫。父目錄 ACL 與 race-proof filesystem isolation 尚未實作。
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
- Service 目前只以 `Get-Service` 進行本機唯讀狀態快照；不代表服務可啟動或應用程式健康，也不執行啟停、安裝或設定。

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
- [Gitea.WinSW README](../modules/Gitea.WinSW/README.md) 說明目前只完成版本化 binary staging；WinSW release、簽章、CLI、XML、服務整合、ACL 及 upgrade／rollback 尚未驗證或實作。
- [Gitea.Service README](../modules/Gitea.Service/README.md) 說明 Service 模組目前只提供唯讀本機狀態查詢；服務生命週期、WinSW XML／CLI、復原策略與 ACL 尚未實作。
- [Gitea.Report README](../modules/Gitea.Report/README.md) 說明目前只產生固定 schema 的 deployment summary 字串；報告持久化、ACL、operation／audit report 及 lifecycle integration 尚未實作。
- [Gitea.Firewall README](../modules/Gitea.Firewall/README.md) 說明目前只建立非變更規則計畫；主機防火牆操作與規則 ownership 驗證尚未實作，Profile 仍由呼叫端提供。
- [Gitea.Security README](../modules/Gitea.Security/README.md) 說明目前只檢查私鑰檔路徑；不讀取內容，也不驗 ACL、key/certificate 格式、憑證信任或 Secret Provider。

## 7. 已知問題、Bug 與尚未解決的議題

### 已知規格／實作差距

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

1. **選定並查核 WinSW Release 後再做版本特定整合。**先確認官方文件、CLI、檔名／XML 行為、授權及核准的 manifest hash，再於 disposable VM 驗證；在此之前不得加入 Wrapper 執行、改名、XML 或任何服務變更操作。
2. **在明確指定的 disposable VM 驗證 Account。**先確認 Windows Server 2012 R2／Windows 10 64-bit 上的 LocalAccounts cmdlet、SID membership 與中途失敗續跑；不要在開發主機建立真實帳號。
3. **決定並驗證 Service Logon Right 的實作方式與復原政策。**再將帳號 provision 與服務模組串接；維持模組職責和操作模式分離。
4. **選定並驗證第一版 Gitea 版本及 SQLite 設定契約。**再實作 Gitea Server Binary、app.ini、schema 初始化、Admin 建立與健康檢查；不可猜測 Gitea CLI 或資料庫路徑行為。
5. **建立 disposable VM 整合驗收。**驗證真實服務、ACL、重開機、自動啟動與安裝中斷續跑；不要用本機正式服務代替。
6. **確認產品版本與正式來源後，建立並人工核准 Package Manifest entries。**不要猜 Release URL 或 SHA-256；之後再決定來源信任、簽章或二進位內容驗證策略。
7. **選定 Runner release 並查核該版本官方文件。**確認執行檔名稱、Windows 支援、設定格式、註冊及 Token 傳遞方式後，再實作 Runner binary/config/registration；不得推定 `gitea-runner.exe` 或 `act_runner.exe` 跨版本通用。
8. **制定 Backup 操作政策後再實作真正備份。**先確定停止／恢復服務的失敗復原、SQLite／PostgreSQL 備份方法、Manifest schema、加密金鑰來源、目的地 Volume／保留策略，再於 disposable VM 驗證一致性；不要把本次路徑 preflight 當作可用備份。
9. **先定義並驗證 Backup Manifest 契約，再開始 Restore。**Restore 必須驗證必要元件與 hash、版本／資料庫相容性，並為每個破壞操作實作明確核准及 dry-run；實際還原只可在 disposable VM 驗證。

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

最新完整單元測試在 Windows PowerShell 5.1 和 PowerShell 7 各為 **162 passed、0 failed**；線上下載測試用 mock，沒有實際網路下載；Account 測試 mock 所有 LocalAccounts cmdlet，未修改主機帳號或群組；Service 測試 mock `Get-Service`，未修改服務；Security、Runner、Backup 與 Restore 測試僅使用 Pester 暫存目錄；Firewall 測試僅建立記憶體中的規則計畫，Report 測試只產生記憶體字串；WinSW 測試只使用暫存檔案，未連接服務。

**尚未安裝或驗證：**Gitea、Runner、PostgreSQL、WinSW 的正式版本與安裝設定。專案目前沒有可執行的端到端部署流程，也沒有可據以確認這些產品相容性的整合測試。

## 10. 接手開發時需要特別注意的事項

Gitea.Restore 目標路徑 preflight、單元測試與模組文件已包含於提交 `023fd0d`。本次交接紀錄更新尚未提交；開始下一項工作前執行 `git status --short --branch` 確認實際工作樹，並保留任何未提交變更。

換機或開始新工作時仍應先確認 `git status --short --branch`，再閱讀 [Guide.md](../Guide.md)、[設定 Schema](../config/schema/config.schema.md) 和對應模組文件；尤其不可把 README 的限制略過，也不要將 `PINNED_VERSION` 佔位設定當成實際部署參數。
