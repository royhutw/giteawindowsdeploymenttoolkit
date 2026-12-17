# 開發交接紀錄

**紀錄日期：**2026-12-17

**依據：**目前 repository、專案規格文件與交談中的開發／測試結果。

**狀態：**開發已依使用者要求暫停；本交接紀錄不代表端到端部署已完成。

> 狀態用語：**已完成**表示模組範圍內已實作；**已驗證**表示有測試或檢查證據；**尚未測試**表示未在所述環境執行；**待確認**表示仍需決策或上游證據。

## 1. 專案目的及整體架構

本專案目標是以 Windows PowerShell 5.1 和 PSD1 設定檔，建置可重複、可稽核的 Gitea Server 與 Gitea Actions Runner 部署及生命週期管理工具。規格涵蓋安裝、設定、備份、還原、升級、解除安裝，以及 Windows Server 間搬遷；完整目標和限制見 [Guide.md](../Guide.md)。

主要架構原則：

- Server Binary 與資料分離；設定與秘密分離；操作需冪等、可續跑。
- Install、Configure、Backup、Restore、Upgrade、Uninstall 必須是清楚分離的操作模式。
- Gitea、PostgreSQL、Runner 使用不同服務身分；Runner 不應有 Gitea Data 或資料庫存取權。
- 支援 Single Host 與 Separate Runner Host；Windows Host Runner **沒有 Job 隔離**。
- 套件版本固定並記錄來源、SHA-256、平台、架構和日期；不得把同一來源的 hash 當成發布者身份證明。

預定入口腳本包括 `Install.ps1`、`Configure.ps1`、`Backup.ps1`、`Restore.ps1`、`Upgrade.ps1`、`Uninstall.ps1` 及 `Test-Deployment.ps1`，目前尚未實作。[README.md](../README.md) 所述「尚未加入實作模組」已落後於實際狀態，後續應更新。

## 2. 已完成的模組與功能

下列模組已有實作及單元測試涵蓋；這不代表已完成主機整合或正式部署驗收。

| 模組 | 目前功能 | 狀態 |
|---|---|---|
| [Gitea.Common](../modules/Gitea.Common/Gitea.Common.psm1) | 路徑正規化與詞法路徑包含檢查；冪等建目錄；不經 Shell 啟動外部程序、處理參數引用、逾時及結構化退出碼結果。 | **已實作、已單元測試。**輸出擷取需明確啟用，文件限制每個 stream 為 1 MiB。 |
| [Gitea.Config](../modules/Gitea.Config/Gitea.Config.psm1) | 以 `Import-PowerShellDataFile` 載入 PSD1；檢查欄位、型別、版本、路徑、連接埠及跨欄位規則；正規化設定路徑；產生遮蔽敏感值的設定差異。 | **已實作、已單元測試。**不負責主機預檢或變更服務。 |
| [Gitea.State](../modules/Gitea.State/Gitea.State.psm1) | 設定 hash、安裝狀態讀寫與轉移、retry-safe 續跑、install lock；JSON 使用同目錄暫存檔及原子替換。 | **已實作、已單元測試。**雜湊不是防竄改簽章；ACL 和操作級互斥尚未完成。詳見 [Gitea.State README](../modules/Gitea.State/README.md)。 |
| [Gitea.Download](../modules/Gitea.Download/Gitea.Download.psm1) | Manifest 驗證、SHA-256 比對、線上／離線取得、暫存後驗證、拒絕覆寫既有不同檔案、`-WhatIf`、套件清單更新。 | **已實作、已單元測試；僅限此模組範圍。**工作區新增檔案尚未追蹤，詳見第 10 節。 |

其他實作細節見 [Gitea.Common README](../modules/Gitea.Common/README.md)、[Gitea.Config README](../modules/Gitea.Config/README.md)、[Gitea.State README](../modules/Gitea.State/README.md)、[Gitea.Download README](../modules/Gitea.Download/README.md) 與 [Unit Tests README](../tests/Unit/README.md)。

## 3. 目前正在開發的模組及進度

本次交談原本正在開發 **Gitea.Download**：

- **模組程式：**核心流程已完成；最新全套單元測試在 PowerShell 5.1 和 PowerShell 7 均通過。
- **尚未完成：**此模組不代表完整下載規格已達成；它不選擇官方發布 URL、不驗證發布者簽章，也不檢查二進位檔本身的版本、架構或格式。
- **目前狀態：**依使用者要求，開發已暫停。
- **交接風險：**Download 的 PSM1、PSD1 和測試檔目前是未追蹤檔案，不能只複製已提交的 Git 歷史就假設它們會在另一台電腦出現。

## 4. 尚未完成的功能

依 [Guide.md](../Guide.md) 的模組規劃和現有檔案盤點：

- **Phase 1 未完成：**Logging／Audit、Account、SQLite Gitea 安裝、Admin 建立、Windows Service、基本健康檢查及流程入口。
- **尚無實作檔的模組：**Gitea.Account、Gitea.Database、Gitea.Security、Gitea.Server、Gitea.Runner、Gitea.Service、Gitea.Firewall、Gitea.Backup、Gitea.Restore、Gitea.Report。這些目錄目前主要有 README／規格，而非 PowerShell 模組實作。
- **無安裝／操作入口腳本：**[scripts/](../scripts/) 尚未提供上述生命週期入口。
- **未完成階段：**PostgreSQL 安裝與隔離、秘密管理和 ACL、Runner 註冊與服務、備份／還原／跨機遷移、HTTPS、升級與解除安裝。
- **整合與遷移驗收未建立：**[Integration 測試說明](../tests/Integration/README.md) 和 [Migration 測試說明](../tests/Migration/README.md) 目前是測試用途說明，不是已完成的 VM 測試案例。

目前規格顯示 Phase 1 的 Logging 尚未做，而 State 和 Download 已有實作。因此依指南順序，下一個較合理的工作是補 Logging／Audit，並確認 Account 模組與安裝流程之間的介面。

## 5. 已確認的重要設計決策

- 目標相容環境是 **Windows PowerShell 5.1**；PowerShell 7 可作額外相容性測試，不可成為第一版必要條件。
- PSD1 設定須用 `Import-PowerShellDataFile`；未知欄位和未釘選的版本應拒絕。`latest` 禁止用於正式安裝。
- 一般設定檔不能放密碼、Token、私鑰、Gitea `SECRET_KEY` 或 `INTERNAL_TOKEN`。
- 已完成、既有或失敗的安裝狀態不可在一般 Install 流程中被重設；Resume 必須根據狀態及 retry-safe 資訊判定。
- 不可在一般 Install 中切換 SQLite／PostgreSQL，也不可把 Restore、Upgrade 或 Uninstall 混成一般安裝動作。
- 變更或破壞操作要有明確確認與 `WhatIf`／dry-run 路徑，不可無授權覆寫現有資料。
- Runner 和 Gitea／DB／安全秘密須維持隔離；Host Runner 只適合可信任 repository，不得描述為有 Job 隔離。
- 上游 CLI、Gitea／Runner 相容性、PostgreSQL、WinSW 與 Windows 權限行為都不能猜，必須以選定版本的官方文件和 disposable VM 整合測試確認。這些約束見 [Guide.md](../Guide.md) 和 [Copilot repository instructions](../.github/copilot-instructions.md)。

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

## 7. 已知問題、Bug 與尚未解決的議題

### 已知文件不一致

- [README.md](../README.md) 說明目前處於規格與 foundation 階段，並稱模組和入口腳本尚未實作；這和目前已有 Common、Config、State、Download 程式碼不符。
- [Guide.md](../Guide.md) 的 Download 職責包含 hash 與簽章驗證；目前模組只完成 SHA-256，README 已揭露簽章尚未實作。要達成 Guide 的原始範圍，仍需先核准驗證方法與信任政策。

### 已知限制／未完成驗證（不等同已確認 Bug）

- Download 只檢查 HTTPS、host 存在，並拒絕 URL credentials、query 和 fragment；它**不確認 host 是官方或真正公開來源**。來源 URL 仍須人工審核，尤其 path 不應包含秘密。
- Download 不驗證實際二進位版本、架構、檔案格式或簽章。Manifest 欄位只是預期值，不能代替內容驗證。
- 若套件已成功驗 hash，但 manifest 寫入失敗，已驗證檔案可能留在快取而未登記；後續重跑可檢查並補登。
- 同一快取目錄的 manifest 更新沒有跨程序互斥，呼叫端需序列化操作。
- State 的 ACL、HMAC／簽章、操作級互斥和詳細安全日誌尚未實作。
- 根據 [config.schema.md](../config/schema/config.schema.md)，Config 模組只做結構與跨欄位檢查；檔案存在、Port、服務、帳號、ACL、套件內容等主機檢查仍待 Preflight 實作。
- [config.example.psd1](../config/config.example.psd1) 含 `PINNED_VERSION` 之類文件佔位值，**不是可直接部署的有效設定**。

### 尚待確認

支援的 Windows Server 版本、第一版 Gitea／Runner／PostgreSQL／WinSW 版本、Runner CLI 與 token 取得方式、Admin 建立命令、Secret Provider、服務帳號與密碼政策、備份位置／加密／保留策略、HTTPS CA、DNS 搬遷及是否需要 Git SSH，詳見 [Guide.md 的待確認事項](../Guide.md)。

## 8. 下一步建議執行的工作

1. **先確保把目前 Download 工作區變更一併帶到新電腦。**目前有未追蹤的新程式和測試；只傳 Git commit 不足以保留它們。
2. **依 Phase 1 順序補上 Logging／Audit。**先定義結構化事件、錯誤代碼、秘密遮蔽和測試，再將 logger 介面提供其他模組使用。
3. **接續 Account 模組。**優先做 Pester mock 和冪等／no-clobber 測試；不重設既有密碼，不在一般單元測試建立真實帳號。
4. **再做 SQLite 安裝所需的 Server／Service／Preflight 協作與入口流程。**維持操作模式分離，採一個 acceptance-sized 功能逐步交付。
5. **確認產品版本與正式來源後，補 Download 的來源信任、簽章或二進位內容驗證策略。**不要自行猜發布 URL 或 CLI 參數。
6. **建立 disposable VM 整合驗收。**在 VM 確認真實服務、ACL、重開機、自動啟動與安裝中斷續跑；不要用本機正式服務代替。
7. **更新根目錄 README 與模組／操作文件**，使文件狀態反映已實作範圍和已知限制。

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

最新完整單元測試在 PowerShell 5.1 和 PowerShell 7 各為 **57 passed、0 failed**；`git diff --check` 通過。線上下載測試用 mock，沒有實際網路下載。

**尚未安裝或驗證：**Gitea、Runner、PostgreSQL、WinSW 的正式版本與安裝設定。專案目前沒有可執行的端到端部署流程，也沒有可據以確認這些產品相容性的整合測試。

## 10. 接手開發時需要特別注意的事項

目前工作區狀態為：

- 修改：`modules/Gitea.Download/README.md`
- 未追蹤：`modules/Gitea.Download/Gitea.Download.psd1`
- 未追蹤：`modules/Gitea.Download/Gitea.Download.psm1`
- 未追蹤：`tests/Unit/Gitea.Download.Tests.ps1`

最後已確認的 Git commit 是 `2d872e4`（State 管理與鎖定）；Download 變更不在該 commit 中。**轉移時務必一併保留上述四項工作區變更**；本交接紀錄未替使用者提交、暫存或複製任何檔案。

換機後建議先確認 `git status --short`，確認這些檔案都存在，再執行兩種 PowerShell 的 Pester 測試。開發下一項功能前，先閱讀 [Guide.md](../Guide.md)、[設定 Schema](../config/schema/config.schema.md) 和對應模組文件；尤其不可把 README 的限制略過，也不要將 `PINNED_VERSION` 佔位設定當成實際部署參數。
