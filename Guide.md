# Gitea Windows Deployment Toolkit --- 開發指南

> 文件用途：作為 GitHub Copilot
> 與開發者共同實作本專案的主要規格文件（Guide）。
>
> 文件狀態：Architecture baseline / 開發前規格。
>
> 目標：以 Windows PowerShell 5.1、`config.psd1`
> 建立可重複部署、可稽核、可備份、可還原、可搬遷的 Gitea Server 與 Gitea
> Actions Runner 管理工具。
>
> 本文件不是可直接執行的安裝程序。所有實際 CLI 參數、版本相容性、Windows
> 權限需求，必須在實作時依選定版本的官方文件與實測確認。

------------------------------------------------------------------------

## 1. 專案目標與範圍

### 1.1 專案目標

開發一套 Windows Gitea Deployment & Lifecycle Management Toolkit，透過
PowerShell 指令與 PSD1 參數檔管理：

-   Gitea Server Binary 下載、安裝與設定。
-   PostgreSQL 或 SQLite 資料庫選擇、初始化及連線設定。
-   Gitea 資料庫初始化與 Gitea 管理員建立。
-   Gitea 必要安全金鑰預先產生與持久保存。
-   透過 WinSW 管理 Gitea Windows Service；WinSW 的下載、版本鎖定、完整性驗證與設定由 Toolkit 統一處理。
-   Gitea Actions Runner 下載、註冊與 Windows Service 管理，並共用 WinSW 管理元件。
-   Runner 專用 Windows Local Group、Local User、密碼及權限管理。
-   Windows Firewall 規則管理。
-   HTTP 初始部署，預留 HTTPS 與自建 CA / Self-signed Server Certificate
    支援。
-   安裝狀態、安裝鎖定、日誌及部署報告。
-   備份、還原，以及從來源 Windows Server 搬遷到另一台 Windows Server。

### 1.2 非目標（第一版不做）

-   不開發 Gitea Web UI。
-   不開發 Gitea 本身的功能。
-   不自行建立或修改 Gitea Database Schema。
-   不在第一版實作完整憑證輪替與自動更新；只保留設定與模組擴充介面。
-   不提供不受信任 Repository 的安全沙箱。Windows Host Runner 不具備 Job
    隔離能力。
-   不將 DB Engine 切換當成一般設定變更。SQLite 與 PostgreSQL
    間的遷移屬獨立 Migration 功能，第一版可先拒絕執行。
-   不將明文密碼、Registration Token 或其他秘密放在 Git
    Repository、一般設定檔或 Log。

### 1.3 主要部署拓撲

支援兩種拓撲：

**A. Single Host**

-   同一台 Windows Server 安裝 Gitea Server、DB Engine、Gitea Runner。
-   SQLite 不需要獨立 DB Service。
-   PostgreSQL 以本機服務執行，預設只監聽 Loopback。
-   Runner 使用獨立低權限 Windows 帳號。

**B. Separate Runner Host**

-   Windows Server A：Gitea Server + SQLite 或 PostgreSQL。
-   Windows Server B：Gitea Runner。
-   Runner 透過 Gitea `ROOT_URL` 連線，不直接連接 Gitea Database。
-   Runner 的安裝、註冊、服務、帳號及更新生命週期獨立管理。

------------------------------------------------------------------------

## 2. 核心架構原則

1.  **Server Binary 與 Data 分離。** 升級 Gitea Binary 不應覆蓋
    Repository、Database、附件或設定。
2.  **設定與秘密分離。** `config.psd1` 放部署參數，不放明文密碼或
    Token。
3.  **狀態機驅動。** 安裝程序必須可辨識目前狀態、已完成步驟及失敗位置。
4.  **冪等性（Idempotency）。**
    同一階段重複執行，不得重複建立資源或破壞既有資料。
5.  **明確操作模式。**
    Install、Configure、Backup、Restore、Upgrade、Uninstall
    不得混成單一模糊流程。
6.  **最小權限。** Gitea、PostgreSQL、Runner 使用不同服務身分。
7.  **備份一致性優先。**
    Database、Repositories、Data、設定與安全金鑰必須視為同一個一致性備份集合。
8.  **異機還原為設計需求。**
    不能依賴來源主機的絕對路徑、SID、使用者設定或本機秘密儲存。
9. **版本固定與可追溯。** 每個安裝套件都要由 Package Manifest
    鎖定版本、來源 URL、檔名、SHA-256、平台及架構；實際取得時間另記錄
    為稽核事件，不回寫或取代權威鎖定檔。
10. **Copilot 不得猜測。** 遇到未確認的 Gitea CLI、Runner CLI、Service
    Wrapper 或 Windows
    權限行為，先查官方文件並建立測試，不可自行臆造參數。

------------------------------------------------------------------------

## 3. 技術基準與版本策略

### 3.1 PowerShell

本專案以 **Windows PowerShell 5.1** 為主要相容目標。Windows PowerShell
正式版本為 5.1；「PowerShell 5.2」不是正式的 Windows PowerShell
版本。PowerShell 7 可列為未來相容目標，但不得成為第一版必要條件。

開發要求：

-   不使用 PowerShell 7 專屬語法或 API。
-   PSD1 使用 `Import-PowerShellDataFile` 載入。
-   使用 `Set-StrictMode`，並設定適當的 `$ErrorActionPreference`。
-   每個外部程序都檢查 Exit Code。
-   對檔案、目錄、服務、帳號、ACL、Firewall 操作提供明確錯誤處理。
-   注意 Windows PowerShell 5.1
    的文字編碼行為；所有輸出檔案應明確指定編碼。
-   不以字串拼接方式組合複雜命令列；使用安全的程序啟動方式並處理
    Argument Quoting。
-   避免把秘密放入命令列參數，因為可能出現在程序清單或診斷資料中。

### 3.2 Gitea 與 Runner 版本

Gitea Server 與 Runner 是獨立發布的產品，版本號不應假設同步。

`config.psd1` 只選擇產品版本；WinSW 可選擇 `ReleaseChannel`（省略時為
`Stable`）。URL、檔名、平台、架構與 SHA-256 僅定義於唯一權威的
Package Manifest，`Download.ManifestPath` 指向該 JSON 檔。不得在 PSD1
重複保存套件來源、檔名或 SHA-256。

-   Gitea Version
-   Runner Version
-   PostgreSQL Version
-   WinSW Version 及 ReleaseChannel（Stable 預設）
-   必要時的官方簽章驗證資訊

Package Manifest 使用 `SchemaVersion = 2`，並為每個套件記錄
`Name`、`Version`、`ReleaseChannel`、`Platform`、`Architecture`、
`Source`、`FileName` 及 `SHA256`。安裝設定中每個啟用產品版本都必須
在 Manifest 中有且只有一筆相符項目。Online 與 Offline 必須載入同一
Manifest、執行同一結構驗證，並對取得的 bytes 驗證同一 SHA-256；
下載器不得改寫這份權威鎖定檔。未鎖定或未驗證的套件不得正式部署。
不可在正式安裝時無條件下載 `latest`。

Manifest 的 `ReleaseChannel` 為 `Stable` 或 `PreRelease`。PreRelease
必須在 PSD1 明確指定版本與 `ReleaseChannel = "PreRelease"`，且該套件
Manifest 項目必須有 `Approval` 記錄，至少包含 `ApprovedBy`、
UTC `ApprovedAtUtc`、相符的 `PackageVersion`、相符的 `SHA256` 及
`Rationale`。Stable 項目不得帶有 Approval。Approval 記錄必須經授權
人員人工審核後才可進入正式 Manifest；`ApprovalReference` 字串本身
不是核准證據。程式會驗證欄位完整性與版本/hash 一致性，但不宣稱能
以此證明核准人的密碼學身分。Rationale 必須經清理，不得包含密碼、
Token、私鑰或其他秘密。SHA-256 無論是否預發布都必須實際比對。

**Runner 命名注意：** 不同 Runner 世代的執行檔與 CLI
名稱可能不同。較新的官方文件使用 `gitea-runner`，舊版常見
`act_runner`。實作必須以所選 Runner release 的官方文件為準，不能把
`gitea-runner.exe` 或 `act_runner.exe` 寫死成跨版本通用名稱。

### 3.3 套件來源

優先使用官方發布來源：

-   Gitea：官方 Gitea Releases。
-   Gitea Runner：官方 Runner Releases。
-   PostgreSQL：官方 PostgreSQL Windows 發行管道或經核准的發行來源。
-   WinSW：官方 WinSW Releases；只允許使用設定檔鎖定且經驗證的 Release。

每個下載套件需驗證 SHA-256。若上游提供簽章或可驗證的發布證明，應一併驗證。SHA-256 若只是從同一個未驗證來源取得，只能偵測下載後損壞，不能單獨證明來源可信。

**WinSW 版本政策：** Toolkit 必須在 Package Manifest 鎖定明確的 WinSW
Release、平台架構、下載 URL 與 SHA-256。PSD1 預設為 Stable，不重複
保存套件欄位。PreRelease 需明確選取版本、人工核准並匹配 Manifest
核准記錄。不可在每次部署時自動追蹤 `latest`。WinSW 2.x 與 3.x 的
命令列、設定 XML 及相容性應以選定 Release 的文件和實測為準，不可混用
不同主版本的範例。

------------------------------------------------------------------------

## 4. 建議 Repository 結構

建議將 Toolkit 原始碼與目標伺服器的執行資料分開。以下是開發 Repository
的建議結構：

``` text
Gitea-Windows-Toolkit/
│
├── Guide.md
├── README.md
├── CHANGELOG.md
├── LICENSE
│
├── config/
│   ├── config.example.psd1
│   └── schema/
│       └── config.schema.md
│
├── scripts/
│   ├── Install.ps1
│   ├── Configure.ps1
│   ├── Backup.ps1
│   ├── Restore.ps1
│   ├── Upgrade.ps1
│   ├── Uninstall.ps1
│   └── Test-Deployment.ps1
│
├── modules/
│   ├── Gitea.Common/
│   ├── Gitea.Config/
│   ├── Gitea.Download/
│   ├── Gitea.Account/
│   ├── Gitea.Database/
│   ├── Gitea.Security/
│   ├── Gitea.Server/
│   ├── Gitea.Runner/
│   ├── Gitea.WinSW/
│   ├── Gitea.Service/
│   ├── Gitea.Firewall/
│   ├── Gitea.State/
│   ├── Gitea.Backup/
│   ├── Gitea.Restore/
│   └── Gitea.Report/
│
├── tests/
│   ├── Unit/
│   ├── Integration/
│   ├── Migration/
│   └── Fixtures/
│
├── docs/
│   ├── Architecture.md
│   ├── Security-Model.md
│   ├── Backup-Restore.md
│   ├── Operations-Runbook.md
│   └── Decisions/
│
├── .github/
│   ├── copilot-instructions.md
│   ├── instructions/
│   │   ├── powershell.instructions.md
│   │   └── tests.instructions.md
│   └── prompts/
│       ├── implement-module.prompt.md
│       ├── review-security.prompt.md
│       └── review-powershell.prompt.md
│
└── .gitignore
```

### 4.1 目標主機的建議目錄

以下是安裝到 Windows Server 後的預設目錄概念，實際路徑由設定檔決定：

``` text
C:\Gitea\
│
├── Installer\
│   ├── config.psd1
│   ├── Modules\
│   └── Packages\
│
├── Server\
│   └── gitea.exe
│
├── Runner\
│   ├── runner executable
│   ├── config.yaml
│   └── .runner
│
├── Data\
│   ├── custom\
│   │   └── conf\
│   │       └── app.ini
│   ├── repositories\
│   ├── attachments\
│   ├── lfs\
│   └── log\
│
├── Database\
│   └── PostgreSQL data 或 SQLite database
│
├── Security\
│   └── Certificates\
│
├── Backup\
│
└── State\
    ├── install-state.json
    ├── install.lock
    └── install.log
```

注意：

-   PostgreSQL 的實際 Data Directory 應由 PostgreSQL
    安裝與初始化設定決定，不要假設只要複製目錄即可完成有效備份。
-   `Backup` 最好指向另一顆磁碟或異機儲存位置。
-   `Installer`、`Server`、`Runner`、`Data`、`Database`、`Security` 的
    ACL 必須分別設計。
-   不可將 `Backup` 放在唯一的來源資料磁碟上，然後把它視為災難復原備份。

------------------------------------------------------------------------

## 5. config.psd1 設計規格

### 5.1 設計原則

`config.psd1` 是部署意圖與非秘密參數的來源，不是秘密資料庫。

應採分區設定，並在載入後執行完整 Validation：

-   必填欄位檢查。
-   型別與允許值檢查。
-   路徑正規化與衝突檢查。
-   Port 範圍及衝突檢查。
-   DB Engine 與相依欄位檢查。
-   Single Host / Separate Runner Host 條件檢查。
-   已安裝環境的不可變設定檢查。

### 5.2 建議設定區段

  區段         主要內容
  ------------ -------------------------------------------------------------
  General      Instance ID、Deployment Mode、環境標籤
  Paths        Toolkit、Server、Runner、Data、Database、Backup、State、WinSW 路徑
  Download     Online / Offline、Manifest 路徑、離線套件目錄
  Gitea        Domain、ROOT_URL、HTTP Port、Run Mode、版本
  Database     Engine、Host、Port、Database、DB User
  PostgreSQL   版本、安裝路徑、Data Path、Service、監聽設定
  Accounts     Gitea、PostgreSQL、Runner 的服務帳號設定
  Security     Secret Provider、金鑰產生與儲存策略
  Admin        Gitea 初始管理員 User、Email、密碼來源
  WinSW        版本及 ReleaseChannel（Stable 預設；套件欄位由 Manifest 提供）
  Service      Wrapper 選擇、服務名稱、啟動類型、復原設定與服務帳號
  Runner       是否安裝、部署位置、版本、名稱、Labels、工作目錄
  Firewall     啟用與否、Port、來源網段
  TLS          HTTP / HTTPS、憑證來源、CA 信任設定
  Backup       備份路徑、保留策略、加密、驗證
  Restore      備份來源、目標路徑、還原策略

### 5.3 範例設定概念

以下只展示結構，不代表最終 Schema，也不應填入真實密碼：

``` powershell
@{
    General = @{
        InstallationId = "GITEA-PROD-001"
        DeploymentMode = "SingleHost" # SingleHost / SeparateRunnerHost
    }

    Paths = @{
        Root       = "C:\Gitea"
        Server     = "C:\Gitea\Server"
        Runner     = "C:\Gitea\Runner"
        Data       = "C:\Gitea\Data"
        Database   = "C:\Gitea\Database"
        Backup     = "D:\GiteaBackup"
        State      = "C:\Gitea\State"
        Packages   = "C:\Gitea\Installer\Packages"
        WinSW      = "C:\Gitea\Tools\WinSW"
    }

    Download = @{
        Mode = "Online" # Online / Offline
        ManifestPath = "C:\Gitea\Installer\packages.manifest.json"
        OfflinePackagePath = $null
        VerifyHash = $true
    }

    Gitea = @{
        Version = "PINNED_VERSION"
        Domain = "git.example.local"
        RootUrl = "http://git.example.local:3000/"
        HttpPort = 3000
    }

    Database = @{
        Engine = "PostgreSQL" # PostgreSQL / SQLite
        Host = "127.0.0.1"
        Port = 5432
        Name = "gitea"
        User = "gitea_db"
    }

    PostgreSQL = @{
        Version = "PINNED_POSTGRESQL_VERSION"
        InstallPath = "C:\Program Files\PostgreSQL"
        DataPath = "C:\Gitea\Database\PostgreSQL"
        ListenAddress = "127.0.0.1"
    }

    Accounts = @{
        GiteaService = @{
            Enabled = $true
            AccountType = "Local"
            GroupName = "GiteaServiceGroup"
            UserName = "svc_gitea"
            PasswordMode = "Generate"
            PasswordNeverExpires = $true
        }

        PostgreSQLService = @{
            Enabled = $true
            AccountType = "Local"
            GroupName = "PostgreSQLServiceGroup"
            UserName = "svc_postgresql"
            PasswordMode = "Generate"
            PasswordNeverExpires = $true
        }

        RunnerService = @{
            Enabled = $true
            AccountType = "Local"
            GroupName = "GiteaRunnerGroup"
            UserName = "svc_gitea_runner"
            PasswordMode = "Generate"
            PasswordNeverExpires = $true
        }
    }

    Admin = @{
        UserName = "gitea_admin"
        Email = "gitea-admin@example.local"
        PasswordMode = "Prompt" # Prompt / SecretProvider
    }

    Runner = @{
        Enabled = $true
        Version = "PINNED_RUNNER_VERSION"
        DeploymentMode = "Local" # Local / Remote
        Name = "windows-runner-01"
        Labels = @("windows-host")
        WorkDirectory = "C:\Gitea\Runner\Work"
    }

    WinSW = @{
        Version = "PINNED_WINSW_VERSION"
        ReleaseChannel = "Stable" # Stable / PreRelease；PreRelease 必須有 Manifest 核准記錄
    }

    Service = @{
        Wrapper = "WinSW"
        Gitea = @{
            Enabled = $true
            ServiceName = "Gitea"
            DisplayName = "Gitea Server"
            StartupType = "Automatic"
            WorkingDirectory = "C:\Gitea\Server"
        }
        Runner = @{
            Enabled = $true
            ServiceName = "GiteaRunner"
            DisplayName = "Gitea Actions Runner"
            StartupType = "Automatic"
            WorkingDirectory = "C:\Gitea\Runner"
        }
    }

    Firewall = @{
        Enabled = $true
        AllowedRemoteAddresses = @("192.168.11.0/24")
        HttpPort = 3000
        HttpsEnabled = $false
    }

    TLS = @{
        Mode = "HTTP" # HTTP / HTTPS
        CertificatePath = $null
        PrivateKeyPath = $null
        TrustedCaPath = $null
    }

    Backup = @{
        Enabled = $true
        RetentionCount = 14
        Encrypt = $true
    }
}
```

### 5.4 設定值與秘密值分離

不得把以下內容寫入版控中的 PSD1：

-   PostgreSQL superuser password。
-   Gitea DB user password。
-   Gitea Admin password。
-   Windows Service Account password。
-   Gitea Runner Registration Token。
-   Runner `.runner` 身分憑證。
-   Gitea `SECRET_KEY`。
-   Gitea `INTERNAL_TOKEN`。
-   TLS Private Key。

建議使用以下秘密取得模式：

1.  `Prompt`：管理者在執行時以安全輸入提供。
2.  `Generate`：由 Toolkit 使用密碼學安全亂數產生。
3.  `SecretProvider`：由未來 Vault 或已核准的秘密管理服務提供。
4.  `ProtectedFile`：僅作為受控離線部署選項，檔案需加密且 ACL 嚴格限制。

不要把 `SecureString`
當成跨主機、跨帳號、跨版本的通用秘密保存格式。DPAPI
加密內容通常與使用者或機器範圍有關，搬遷時必須另有秘密轉移或重新提供機制。

### 5.5 PasswordNeverExpires

`PasswordNeverExpires = $true`
可作為服務帳號的可選設定，但不能不經政策評估就視為安全預設。

若組織要求定期輪替，必須實作密碼更新流程，並同步更新 Windows Service
Logon Credential。不得因密碼過期導致服務停機。

------------------------------------------------------------------------

## 6. Windows 帳號、群組與服務權限

### 6.1 服務身分分離

至少建立三組獨立身分：

  -------------------------------------------------------------------------------
  服務              Group                    User               用途
  ----------------- ------------------------ ------------------ -----------------
  Gitea             GiteaServiceGroup        svc_gitea          執行 Gitea Server

  PostgreSQL        PostgreSQLServiceGroup   svc_postgresql     執行 PostgreSQL

  Runner            GiteaRunnerGroup         svc_gitea_runner   執行 Runner 及
                                                                Workflow
  -------------------------------------------------------------------------------

如果 SQLite 模式，不需要建立 PostgreSQL Service Account。

`AccountType` 第一版可先實作 `Local`；`Domain`
留待確認網域服務帳號、gMSA、服務登入及遠端部署需求後再加入。不要假設
Local User 與 Domain User 的建立流程相同。

### 6.2 Runner Account 建立

依 `config.psd1` 自動執行：

1.  檢查指定 Local Group 是否存在。
2.  不存在時建立 Group。
3.  檢查指定 Local User 是否存在。
4.  不存在時建立 User。
5.  以安全密碼建立帳號。
6.  將 User 加入 Runner Group。
7.  指派必要的 Log on as a service 權限。
8.  設定 Runner Service 使用該帳號。
9.  設定目錄 ACL。
10. 驗證 Runner Service 實際執行身分。

若帳號已存在，不可未經明確授權就重設密碼或覆蓋既有帳號。

### 6.3 Runner 權限原則

  資源                     Runner 權限
  ------------------------ ------------------------------------
  Runner Binary            Read & Execute
  Runner Configuration     Read
  Runner `.runner`         Read；僅 Runner 身分及管理者可存取
  Runner Workspace         Modify
  Runner Log               Modify
  Gitea Data               不授權
  Gitea Database           不授權
  PostgreSQL Data          不授權
  Gitea Security Secrets   不授權
  其他使用者資料           不授權
  Windows 系統目錄         不授予額外寫入權限

不建議用大量 NTFS Deny ACL 代替最小權限 Allow ACL。預設不授權即可。

### 6.4 Runner Host Mode 安全警告

Runner Host Mode 的 Workflow 直接以 Runner 服務帳號執行，Job
之間沒有隔離。低權限帳號可以限制作業系統權限，但不能防止同一帳號下的不同
Workflow 互相影響，也不能阻止惡意 Workflow 讀取該帳號可讀取的檔案。

因此：

-   僅允許可信任 Repository 使用此 Runner。
-   Runner 不得加入 Local Administrators。
-   不得將 Gitea Server、DB 或 Vault 的管理憑證提供給 Runner。
-   Runner Workspace 不可與 Gitea Data 共用。
-   限制 Runner 的網路出站範圍。
-   對工作目錄設容量、清理與保留策略。
-   需要執行不受信任程式碼時，改用獨立 VM 或容器隔離的 Runner。
-   使用明確的 Windows Host Label，例如 `windows-host`，避免不小心接受
    `ubuntu-latest` 等不相符的 Workflow。

------------------------------------------------------------------------

## 7. Gitea Server 安裝與初始化流程

### 7.1 安裝前檢查（Preflight）

檢查項目：

-   Windows 版本及架構。
-   PowerShell 5.1 可用。
-   是否以足夠權限執行。
-   磁碟空間與目錄可用性。
-   設定檔 Schema 正確。
-   Gitea、DB、HTTPS Port 是否被占用。
-   是否已存在 Gitea Service。
-   是否存在既有安裝狀態。
-   目標目錄是否包含非本工具建立的資料。
-   網路下載是否可用；若 Offline 模式則檢查套件齊全。
-   套件 Hash 與版本是否符合鎖定資訊。
-   防火牆管理模組是否可用。

Preflight 不得修改既有服務、資料庫或目錄。

### 7.2 套件取得

-   依指定版本取得 Gitea Binary。
-   若 Runner Enabled，取得指定 Runner Binary。
-   若 DB Engine 為 PostgreSQL，取得指定 PostgreSQL 安裝套件。
-   Online 模式使用官方來源下載。
-   Offline 模式使用指定 Package Path。
-   驗證 Hash、版本、架構與檔案格式。
-   依 Package Manifest 選取唯一版本／通道／平台／架構項目；Manifest 是唯讀的權威鎖定檔，不由下載流程更新。
-   下載失敗不得留下半成品並誤標為成功。

### 7.3 Database 初始化

**SQLite**

-   使用 Gitea 支援的 SQLite 設定。
-   SQLite 檔案放在專用 Data / Database 位置。
-   確認 Gitea Service Account 對 DB 檔案及其目錄有必要權限。
-   備份必須採一致性安全方法，不可在資料庫寫入時任意複製檔案。

**PostgreSQL**

-   安裝指定版本。
-   初始化 PostgreSQL Cluster。
-   設定 Service Account 與 Data Directory。
-   單機預設只監聽 `127.0.0.1`。
-   設定 `password_encryption = scram-sha-256`（依選定版本驗證）。
-   建立 Gitea 專用 Role 與 Database。
-   Gitea DB Role 不得使用 `postgres` superuser。
-   DB Role 只授予 Gitea 所需 Database 權限。
-   透過 `pg_hba.conf` 限制來源與驗證方式。
-   驗證 DB 連線後才進入 Gitea 初始化。
-   DB 管理者與 Gitea DB Role 密碼分開管理。

Gitea 官方 Database Preparation 文件指出 PostgreSQL
支援版本與資料庫準備方式；實作時應再次確認所選 Gitea 版本的相容矩陣。

### 7.4 Gitea 設定檔

由 Toolkit 產生或更新 `app.ini`，但必須遵守：

-   以正式設定檔 Schema 為準。
-   不可使用未經版本驗證的設定 Key。
-   保留非本工具管理的設定，或明確拒絕不支援的手動修改。
-   `ROOT_URL` 必須與實際對外 URL 一致。
-   `HTTP_PORT` 是 Gitea 實際監聽 Port；`ROOT_URL` 是對外宣告
    URL，兩者不可混為一談。
-   `RUN_USER`、資料路徑、Log 路徑與服務帳號需一致。
-   Database 設定與選定 DB Engine 一致。
-   Gitea `SECRET_KEY`、`INTERNAL_TOKEN`
    等重要秘密必須預先產生並持久保存。
-   不得在每次重跑安裝時重新產生已存在的金鑰。
-   設定檔及秘密檔需設定嚴格 ACL。

**重要：** Gitea 的安全金鑰名稱、生成命令、支援的 URI
設定方式與版本行為，必須依鎖定的 Gitea
版本官方文件驗證。不得只憑本文件或 Copilot 推測。

### 7.5 Gitea Database Schema 初始化與 Admin 建立

-   不自行建立 Gitea Schema。
-   由 Gitea Binary 的正式啟動 / CLI 初始化流程建立或更新 Schema。
-   優先採非互動方式建立初始 Admin。
-   Gitea Admin 的 Username、Email、密碼來源由設定控制。
-   密碼不得出現在 Log、命令列歷史或 Process Listing。
-   建立後驗證帳號存在與登入功能。
-   不應透過瀏覽器 Setup Wizard 作為自動化必要步驟。
-   不可假設不同 Gitea 版本的 Admin CLI 參數完全相同；先執行該版本
    `gitea admin user create --help` 或對應 Help 並建立整合測試。

### 7.6 啟動順序

建議順序：

1.  建立目錄與 ACL。
2.  建立服務帳號。
3.  安裝與初始化 DB。
4.  產生並保存安全金鑰。
5.  建立 `app.ini`。
6.  以前景方式啟動 Gitea，執行 Schema 初始化。
7.  建立 Gitea Admin。
8.  停止初始化程序。
9.  建立正式 Gitea Windows Service。
10. 啟動 Service 並做健康檢查。
11. 確認 Gitea 可登入與資料庫正常。
12. 若啟用 Runner，進入 Runner 安裝註冊流程。

------------------------------------------------------------------------

## 8. Windows Service 管理

### 8.1 Service Wrapper 與 WinSW 整合策略

**架構決策：採用 WinSW 作為本專案第一版的標準 Windows Service Wrapper。** WinSW 不應被視為 Gitea 或 Runner 專屬安裝步驟，而是由 Toolkit 共用的相依元件；Gitea 與 Runner 各自擁有獨立的 WinSW 設定檔、服務名稱、工作目錄、日誌及服務身分。

WinSW 的責任範圍：

- 將指定的前景執行檔包裝成 Windows Service。
- 依個別服務的 XML 設定啟動程序、工作目錄、參數、輸出日誌及停止行為。
- 提供服務安裝、移除、啟動、停止、重新啟動及狀態操作（實際命令以鎖定版本的 CLI Help 為準）。

Toolkit 的責任範圍：

- 下載 WinSW 官方 Release，支援 Online / Offline 套件來源。
- 鎖定版本、架構、來源 URL，驗證 SHA-256；記錄套件版本及驗證結果。
- 將 WinSW 放在獨立工具目錄，不與 Gitea Binary、Runner Binary 或資料目錄混放。
- 依版本規則產生或部署 Wrapper 執行檔與對應 XML，並先驗證 XML 設定。
- 建立及設定服務帳號、Service Logon Right、NTFS ACL、啟動類型、復原策略及防火牆（如適用）。
- 安裝或更新服務前備份現有 XML 與狀態；失敗時停止後續步驟並留下可復原資訊。
- 以 Service Control Manager 狀態及應用程式健康檢查雙重驗證服務。

**WinSW 版本與檔名注意：** WinSW 的 Release 版本、執行檔命名慣例、XML Schema 及 CLI 行為可能隨主版本改變。實作時必須依鎖定 Release 的官方文件驗證；不可把網路上不同主版本的範例拼接使用。正式部署預設只採穩定 Release，預發布版必須經人工核准及整合測試。

**服務設定與秘密：** WinSW XML 可以包含服務執行設定，但不得把密碼、Runner Registration Token、Gitea Secret 或其他秘密寫入 XML、命令列、一般 Log 或 Repository。服務帳號應由 Toolkit 透過受控的 Windows Service Control Manager 設定流程配置；若特定 WinSW 版本的帳號設定方式必須將密碼寫入 XML，則不得採用該方式。密碼只能透過核准的 Secret Provider 取得，並避免出現在程序命令列及診斷輸出。

**第一版範圍：** Phase 1 先完成 WinSW 下載與驗證、Gitea XML 產生、Gitea Service 安裝／啟停／狀態檢查。Runner 在 Phase 4 再重用同一個 WinSW 模組。第一版不需要另外導入 NSSM；若未來更換 Wrapper，必須提出 ADR，說明功能、授權、版本、遷移與維護理由。

Gitea Runner 官方 Windows 文件指出 Runner 本身沒有 Service Installer 子命令，可透過 Service Wrapper 或開機排程執行；本專案選擇共用 WinSW 方式管理 Runner Service。

### 8.2 WinSW 套件與目錄管理

建議 WinSW 套件目錄與服務執行目錄分離，例如：

```text
C:\Gitea\Tools\WinSW\<version>\
C:\Gitea\Services\Gitea\GiteaService.exe
C:\Gitea\Services\Gitea\GiteaService.xml
C:\Gitea\Services\Runner\GiteaRunner.exe
C:\Gitea\Services\Runner\GiteaRunner.xml
```

以上是目錄示意；實際 Wrapper 執行檔是否需依 XML 檔名重新命名，必須依鎖定 WinSW 版本確認。不要直接覆蓋正在使用的 Wrapper Binary；升級時先停止服務、備份設定、部署新版本並執行驗證，失敗則回復舊版。

離線部署時，離線套件目錄必須包含 Manifest 指定的檔名及套件 bytes；`Download.ManifestPath` 仍指向同一份已驗證權威 Manifest，SHA-256 從不改由離線目錄提供或覆蓋。Toolkit 不得因找不到離線套件而靜默改成連網下載。

`Gitea.WinSW` 的目前基礎切片只將已由 Manifest 驗證的套件 bytes 複製到 `<DestinationRoot>\<Version>\`，並保留 Manifest 的原始 `FileName`；它不改名、不執行 Wrapper、不產生 XML，也不註冊或操作服務。上述版本特定行為須待選定 WinSW Release 並查核官方文件後才可實作。

### 8.3 Service 設定

每個 Service 必須明確定義：

-   Service Name。
-   Display Name。
-   Executable Path。
-   Arguments。
-   Working Directory。
-   Service Account。
-   Startup Type。
-   Standard Output / Error Log。
-   Recovery Actions。
-   Stop Timeout。
-   Environment Variables（不得放秘密）。
-   服務依賴關係。

Gitea Service、PostgreSQL Service、Runner Service 的帳號必須分開。

### 8.4 服務啟動與失敗復原

-   設定合理的 Automatic / Delayed Start。
-   設定失敗復原策略。
-   不應在 DB 尚未可用時讓 Gitea 無限快速重啟。
-   啟動後進行健康檢查，而不只看 Service 狀態為 Running。
-   停止服務時需等待程序確實結束。
-   服務升級或設定變更需先備份現有設定。

------------------------------------------------------------------------

## 9. Gitea Actions Runner

### 9.1 Runner 安裝

-   依鎖定版本下載 Windows amd64 Binary。
-   確認所選版本支援目標 Windows Server。
-   產生 Runner `config.yaml`。
-   明確設定 Runner 工作目錄及 `.runner` 位置。
-   註冊與執行必須使用相同 Runner Service Account、Working Directory
    與設定檔。
-   不可將多個 Runner 共用同一份 `.runner` 身分檔。
-   `.runner` 是敏感身分資料，必須設定 ACL 並納入受保護備份。

### 9.2 Global Registration Token

-   Gitea Server 初始化與 Admin 建立成功後才取得 Token。
-   由該版本 Gitea 官方 CLI 或管理 API 取得 Instance-level Registration
    Token。
-   Token 僅用於 Runner 註冊，不作為 Runner 長期身分憑證。
-   Token 不得寫入 PSD1、Git、Log 或一般報告。
-   優先使用 Token File 或環境變數等官方支援方式，避免 Token
    出現在命令列參數。
-   暫存 Token 檔案應限制 ACL，註冊完成後安全清理。
-   Registration Token 可註冊多個 Runner，直到被重設；應視為高敏感秘密。
-   Runner 註冊成功後，保護 `.runner`，並記錄 Runner
    Name、ID（若可取得）、Scope、Labels 與註冊日期，不記錄 Token。

### 9.3 Runner Labels

-   Host Mode 使用明確的 Windows 專用 Label，例如 `windows-host`。
-   不要把 `ubuntu-latest` 等標籤映射到 Windows Host，避免 Workflow
    誤派。
-   Labels 應由設定檔管理。
-   Label 變更後依 Runner 版本文件決定是否需要更新設定、重新註冊或重啟。

### 9.4 Runner 分開部署

Separate Runner Host 的安裝程序應支援：

-   指定 Gitea `ROOT_URL`。
-   指定 Runner 名稱與 Labels。
-   由管理者安全提供 Registration Token，或透過受控的短期授權流程取得。
-   在 Runner 主機建立 Local Group / Local User。
-   設定 Runner Service。
-   不需要也不應取得 PostgreSQL 或 Gitea DB 密碼。
-   Gitea Server 不必對 Runner 開放 DB Port。

------------------------------------------------------------------------

## 10. HTTP、HTTPS、憑證與 Firewall

### 10.1 第一階段 HTTP

預設 Gitea HTTP Port 為 3000，但仍允許設定檔指定其他 Port。

範例：

-   `HTTP_PORT = 3000`
-   `ROOT_URL = http://git.example.local:3000/`

HTTP 適用於初始 PoC 或受控內部網路測試；若涉及帳密、Token
或正式工作資料，應盡快導入 HTTPS。不得將 HTTP
視為可在不可信網路安全使用的傳輸方式。

### 10.2 第二階段 HTTPS

預留：

-   HTTPS Port（通常 443）。
-   Certificate Path。
-   Private Key Path。
-   Certificate Thumbprint。
-   Subject / SAN。
-   Expiration。
-   Trusted CA Path。
-   Runner 信任鏈安裝與驗證。

建議使用自建 Root CA 簽發 Gitea Server Certificate，而非把 Server Leaf
Certificate 當作所有用戶端的信任根。Runner
必須正常驗證憑證鏈與名稱，不應以跳過 TLS 驗證作為正式方案。

第一版可建立 HTTPS
設定與測試，但憑證自動更新、輪替、到期告警留待後續階段。

### 10.3 Firewall

  Port       用途          原則
  ---------- ------------- -------------------------------------
  TCP 3000   Gitea HTTP    僅允許指定來源網段
  TCP 443    Gitea HTTPS   HTTPS 啟用後開放
  TCP 22     Git SSH       選用，預設不開
  TCP 5432   PostgreSQL    單機僅 Loopback；不對使用者網段開放

-   Firewall Rule
    必須有明確名稱、描述、Profile、Direction、Protocol、Local
    Port、Remote Address。
-   僅建立必要規則。
-   不可為了 Runner 而開放 PostgreSQL Port。
-   防火牆變更需記錄前後狀態。
-   Uninstall 不可刪除非本 Toolkit 建立的規則。

------------------------------------------------------------------------

## 11. Installation State、Lock 與冪等性

### 11.1 State Machine

建議狀態：

``` text
NOT_INSTALLED
PREFLIGHT_COMPLETED
PACKAGES_READY
ACCOUNTS_READY
DATABASE_READY
GITEA_CONFIGURED
GITEA_INITIALIZED
GITEA_SERVICE_READY
RUNNER_READY
FIREWALL_READY
VALIDATION_PASSED
COMPLETED
FAILED
RESTORING
UPGRADING
```

每個階段應保存：

-   狀態名稱。
-   開始與完成時間。
-   執行 Toolkit 版本。
-   Gitea / Runner / DB 版本。
-   成功或失敗。
-   錯誤摘要（不得包含秘密）。
-   可安全重試與否。
-   下一步建議。

### 11.2 Lock

`install.lock`
表示部署已完成或處於受保護狀態，不應只用檔案存在與否判斷一切。

Lock / State 應包含：

-   Installation ID。
-   Gitea Version。
-   Runner Version。
-   Database Engine。
-   Installation Path。
-   Data Path。
-   ROOT_URL。
-   HTTP Port。
-   安裝日期。
-   Toolkit Version。
-   Config Hash（排除秘密欄位）。
-   狀態完整性資訊。

Lock 應有 ACL 保護。若需要防止有權限者偽造狀態，可加入簽章或
HMAC；金鑰必須獨立保護，不能與 Lock 放在同一個可任意修改的位置。

### 11.3 不可變設定

安裝完成後，下列項目不得由一般 Install 直接變更：

-   Database Engine。
-   Database Name / DB identity。
-   Installation ID。
-   Gitea Data Path。
-   Repository Path。
-   ROOT_URL（需走明確 Reconfigure 流程）。
-   Gitea 安全金鑰。
-   Service 身分（需走明確 Account Migration 流程）。

再次執行 Install 時：

-   已完成：拒絕重新初始化。
-   中斷：依 State 判斷可安全續跑的階段。
-   設定差異：顯示差異並要求明確操作。
-   需要升級：導向 Upgrade。
-   需要還原：導向 Restore。
-   需要移除：導向 Uninstall。

------------------------------------------------------------------------

## 12. Backup、Restore 與 Windows Server Migration

### 12.1 備份範圍

至少納入：

  項目                            備份
  ------------------------------- ----------------------------
  Database                        必要
  Git Repositories                必要
  Gitea `app.ini`                 必要
  `custom/`                       必要
  Gitea Data                      必要
  Attachments                     必要
  LFS                             必要
  Avatars                         視實際儲存位置
  SECRET_KEY / INTERNAL_TOKEN     必要且加密
  TLS Certificate / Private Key   若由本機提供 HTTPS
  Runner `config.yaml`            建議
  Runner `.runner`                視 Runner 是否要原身分復原
  Installation State / Manifest   必要
  Service Wrapper 設定            必要
  Firewall 規則定義               建議

Runner `.runner` 是敏感憑證，不能當一般設定檔處理。若 Runner
搬到另一台主機，需決定是受控復原原身分，還是先註銷舊 Runner
再重新註冊。不得把同一份 `.runner` 同時放在兩個正在執行的 Runner。

### 12.2 備份一致性

Gitea 包含 Database、檔案與 Git Repositories，備份時必須確保一致性。

第一版建議採取簡單、可靠的離線備份：

1.  設定維護窗口。
2.  停止 Runner 接受新工作，等待執行中的 Workflow 完成。
3.  停止 Gitea Service。
4.  確認 Gitea 程序已結束。
5.  備份 Database。
6.  備份 Repositories、Data、Custom、`app.ini` 與安全金鑰。
7.  備份需要保留的 Runner 設定。
8.  產生 Manifest 與 SHA-256。
9.  驗證壓縮檔與必要元件。
10. 重新啟動 Gitea。
11. 驗證 Gitea 健康狀態。
12. 恢復 Runner 接受工作。

**SQLite：** 停止 Gitea 後可採檔案一致性備份，或使用 SQLite Backup
API。不可在活躍寫入時直接複製 DB 檔案。

**PostgreSQL：** 優先使用 `pg_dump` / `pg_restore` 或經驗證的 PostgreSQL
備份策略。若要做實體備份，必須使用 PostgreSQL
支援的正確流程，不可將正在運作的 Data Directory 當普通檔案任意複製。

可評估 Gitea `dump` 命令，但需先確認該版本對外部
PostgreSQL、Windows、資料目錄與權限的支援情況。官方文件指出一致性備份時應停止
Gitea。

### 12.3 Backup Manifest

每次備份產生 Manifest，至少包含：

-   Backup ID。
-   Backup Date / Time（含時區）。
-   Source Installation ID。
-   Windows Version。
-   Toolkit Version。
-   Gitea Version。
-   Runner Version。
-   Database Engine / Version。
-   ROOT_URL。
-   元件清單。
-   每個檔案大小與 SHA-256。
-   備份成功狀態。
-   加密方式與 Key Identifier（不得寫入解密秘密）。
-   備份前後 Service 狀態。
-   備份工具版本。

Manifest 不得包含密碼、Registration Token、Private Key 內容或其他秘密。

### 12.4 Restore 流程

Restore 必須是獨立操作模式：

1.  讀取 Backup Manifest。
2.  驗證檔案 Hash 與必要元件。
3.  檢查來源與目標 Gitea 版本。
4.  檢查 DB Engine 與版本相容性。
5.  檢查目標 Windows、磁碟空間、Port 與路徑。
6.  建立目標服務帳號與 Group。
7.  安裝或準備相容 DB Engine。
8.  還原 DB。
9.  還原 Repository、Data、Custom、`app.ini` 與安全金鑰。
10. 重新設定目標主機 ACL。
11. 更新 Service Wrapper 路徑與執行身分。
12. 檢查 Gitea Hook 是否需要重新產生。
13. 啟動 Gitea 並執行驗證。
14. 決定 Runner 原身分復原或重新註冊。
15. 完成切換前驗證。
16. 經人工核准後才切換 DNS / IP / 使用者流量。

### 12.5 搬遷注意事項

-   首次還原優先使用相同 Gitea 版本。
-   搬遷與升級應分開執行。
-   必須保留原有 `SECRET_KEY`、`INTERNAL_TOKEN` 等必要秘密。
-   目標路徑不同時，檢查 Gitea 設定、Git Hooks 與 Service Wrapper 路徑。
-   必要時執行該版本支援的 `gitea admin regenerate hooks`。
-   若 ROOT_URL 或 FQDN 變更，檢查 Clone URL、Webhook、OAuth
    Callback、Runner 連線與 TLS SAN。
-   若主機名稱或 IP 改變，檢查 DNS、防火牆、憑證及外部整合。
-   還原後驗證 Repository、使用者、Issue、附件、LFS、Git
    Push/Pull、Actions 與 Runner。
-   來源主機應保持停止或隔離，避免兩台主機同時使用相同 Instance
    Identity、Runner 身分或對外 URL。

### 12.6 還原驗收

至少測試：

-   Gitea Web 可登入。
-   原有使用者與組織存在。
-   Repository 數量及內容符合預期。
-   Git Clone / Fetch / Push 正常。
-   Issue / Pull Request / Release 正常。
-   Attachments / LFS 可讀取。
-   Webhook / OAuth（若有使用）正常。
-   Actions 可排程與執行。
-   Runner 正常連線。
-   Gitea Service 與 DB Service 可重新啟動。
-   重要秘密與 TLS 信任正常。
-   無指向來源主機舊路徑的 Git Hook。

------------------------------------------------------------------------

## 13. Logging、Audit 與報告

### 13.1 Logging

建議結構化 Log，包含：

-   Timestamp。
-   Severity。
-   Operation ID。
-   Installation ID。
-   Module。
-   Action。
-   Target Resource。
-   Result。
-   Error Code / Error Summary。

禁止記錄：

-   明文密碼。
-   SecureString 解密結果。
-   Runner Registration Token。
-   `.runner` 內容。
-   `SECRET_KEY` / `INTERNAL_TOKEN`。
-   TLS Private Key。
-   完整 DB Connection String（若含密碼）。

### 13.2 Audit Event

至少記錄：

-   安裝開始 / 完成 / 失敗。
-   套件下載與 Hash 驗證。
-   建立或修改服務帳號。
-   Group Membership 變更。
-   Service 建立、啟動、停止、修改。
-   DB 初始化。
-   Gitea Admin 建立。
-   Runner 註冊、註銷、重新註冊。
-   Firewall Rule 建立或移除。
-   安全金鑰產生或輪替（只記錄事件，不記錄值）。
-   Backup / Restore / Upgrade / Uninstall。
-   設定變更與 Lock 狀態變更。

### 13.3 Deployment Report

每次安裝、升級、還原完成後，輸出不含秘密的 Markdown 或 JSON 報告。

例如：

``` text
Gitea Deployment Report

Installation Status: Completed
Installation ID: GITEA-PROD-001

Gitea Version: <pinned-version>
Runner Version: <pinned-version>
Database Engine: PostgreSQL

ROOT_URL: http://git.example.local:3000/
HTTP_PORT: 3000

Gitea Service: Running
Runner Service: Running
Firewall: Configured

Security Keys: Initialized
Installation Lock: Enabled
Backup: Not Yet Created
```

------------------------------------------------------------------------

## 14. Module 職責

  ----------------------------------------------------------------------------
  Module                              職責
  ----------------------------------- ----------------------------------------
  Gitea.Common                        共用錯誤處理、程序執行、檔案與路徑工具

  Gitea.Config                        載入 PSD1、Schema Validation、Config
                                      Diff

  Gitea.Download                      Online / Offline 套件取得、Hash
                                      與簽章驗證

  Gitea.Account                       Local Group / User
                                      建立、密碼管理、Service Logon Right

  Gitea.Database                      SQLite / PostgreSQL
                                      安裝、初始化、連線測試

  Gitea.Security                      安全金鑰、秘密來源、ACL、憑證信任

  Gitea.Server                        Gitea Binary、app.ini、Admin、健康檢查

  Gitea.Runner                        Runner Binary、設定、Token、註冊、驗證

  Gitea.WinSW                         依 Manifest 驗證 WinSW 套件並按版本落地原始檔名；不執行 Wrapper 或管理 Service

  Gitea.Service                       Gitea / Runner 的 WinSW XML 產生、服務安裝、帳號設定、啟停、狀態與復原

  Gitea.Firewall                      Windows Firewall 規則管理

  Gitea.State                         State Machine、Lock、Config Hash

  Gitea.Backup                        一致性備份、Manifest、Hash、加密

  Gitea.Restore                       備份驗證、DB 與檔案還原、ACL 修復

  Gitea.Report                        安裝報告、操作報告、稽核摘要
  ----------------------------------------------------------------------------

每個 Module 應有清楚的 Public Functions 與 Private Functions。不得讓不同
Module 直接修改其他 Module 的內部狀態。

------------------------------------------------------------------------

## 15. 命令列介面設計

建議入口腳本：

  Script                  用途
  ----------------------- ------------------------------
  `Install.ps1`           首次安裝
  `Configure.ps1`         明確允許的設定變更
  `Backup.ps1`            一致性備份
  `Restore.ps1`           異機或同機還原
  `Upgrade.ps1`           Gitea / Runner / DB 升級管理
  `Uninstall.ps1`         解除安裝
  `Test-Deployment.ps1`   健康檢查與設定驗證

每個入口應支援：

-   `-ConfigPath`
-   `-WhatIf` / `-Confirm`（適用於支援 ShouldProcess 的變更操作）
-   `-Verbose`
-   `-LogPath`
-   明確的 Operation Mode

破壞性操作（移除資料、重設密碼、註銷
Runner、覆蓋還原）必須要求明確確認，並提供 Dry Run / WhatIf 能力。

------------------------------------------------------------------------

## 16. GitHub Copilot 開發工作方式

### 16.1 Repository Instructions

在 Repository 建立：

-   `.github/copilot-instructions.md`：專案整體規則。
-   `.github/instructions/powershell.instructions.md`：PowerShell
    實作規範。
-   `.github/instructions/tests.instructions.md`：測試規範。
-   `.github/prompts/`：可重複使用的任務 Prompt。

Copilot Instructions
應保持精簡，包含架構、不可違反的安全要求、版本限制、測試方式及文件位置。詳細架構仍以
`Guide.md` 與 `docs/` 為準。

### 16.2 建議的 Copilot 開發循環

每一個工作項目採用：

1.  **Plan**：要求 Copilot 先閱讀 Guide、相關 Module
    與測試，提出實作計畫。
2.  **Review Plan**：人工檢查依賴、權限、破壞性操作及版本假設。
3.  **Implement**：一次只實作一個 Module 或一個可驗收功能。
4.  **Test**：執行 Pester Unit Tests；需要時在 Disposable VM 執行
    Integration Tests。
5.  **Review**：檢查程式碼、ACL、秘密處理、錯誤處理、Log。
6.  **Document**：更新 README、Runbook、設定 Schema 與測試結果。
7.  **Commit**：一個 Commit 聚焦一項功能或修正。

不要要求 Copilot
一次產生整套安裝工具。先完成架構與測試骨架，再逐模組實作。

### 16.3 Copilot 不得自行決定的事項

-   不可自行更改已核准的架構決策。
-   不可自行選擇未核准的 Gitea / Runner / PostgreSQL 版本。
-   不可猜測 CLI 參數。
-   不可把明文秘密放入 PSD1、Log、測試輸出或 Git。
-   不可預設使用 LocalSystem / Administrator 執行服務。
-   不可讓 Runner 存取 Gitea Data 或 DB。
-   不可把 Host Runner 描述成有安全隔離。
-   不可在未確認備份完整性前覆蓋目標資料。
-   不可在一般 Install 流程中執行 DB Engine 切換、Upgrade 或 Restore。
-   不可為了讓測試通過而刪除安全檢查。
-   不可修改真實主機或外部服務；整合測試必須在明確指定的測試環境執行。

### 16.4 可提供 Copilot 的初始任務 Prompt

``` text
請先閱讀 Repository 根目錄的 Guide.md、.github/copilot-instructions.md
以及相關 docs/ 文件。

目前只進行需求分析與實作計畫，不要修改任何檔案。

請列出：
1. 本次工作涉及的 Module 與檔案。
2. 依賴的 Windows / PowerShell / Gitea / Runner 功能。
3. 所有尚未確認的 CLI 參數、版本相容性與權限需求。
4. 安全風險及錯誤處理方式。
5. Unit Test 與 Integration Test 計畫。
6. 可能影響既有安裝資料的操作。

不得猜測官方 CLI 參數。若有不確定事項，列為待查證項目。
等待人工核准計畫後再開始實作。
```

### 16.5 Code Review Prompt

``` text
請依照 Guide.md 與 Repository Instructions 審查本次變更。

優先檢查：
1. PowerShell 5.1 相容性。
2. Idempotency 與錯誤復原。
3. 密碼、Token、Private Key 是否洩漏。
4. Windows Service Account 與 NTFS ACL 是否符合最小權限。
5. Runner Host Mode 是否被錯誤描述為具備隔離。
6. 是否可能覆蓋或刪除既有資料。
7. 外部程序 Exit Code 與參數處理。
8. Log 是否可能包含秘密。
9. Backup / Restore 一致性。
10. 測試是否真的驗證預期行為。

請先列出問題與嚴重度，不要直接修改程式碼。
```

------------------------------------------------------------------------

## 17. 開發階段與優先順序

### Phase 0 --- Specification & Repository Foundation

-   建立 Repository。
-   建立 `Guide.md`、README、Copilot Instructions。
-   確定支援 Windows Server 版本。
-   確定 Gitea / Runner / PostgreSQL 版本策略。
-   定義 PSD1 Schema。
-   定義 State Machine。
-   定義目錄與 ACL。
-   建立 Pester 測試骨架。

**完成條件：** 所有重大架構決策有文件，尚未確定項目有明確 Owner
與驗證方式。

### Phase 1 --- Core Toolkit & SQLite

-   Config Loader / Validator。
-   Logging。
-   State / Lock。
-   Download / Offline Package。
-   Account Module。
-   SQLite Gitea 安裝。
-   Gitea Admin 建立。
-   WinSW 套件取得（透過 Gitea.Download）、版本化落地與 SHA-256 驗證。
-   Gitea WinSW XML 產生及設定驗證。
-   Gitea Windows Service 安裝、啟停、狀態與健康檢查。

**完成條件：** 在乾淨測試 VM
可重複安裝；重跑不會破壞資料；服務重開機可正常啟動。

### Phase 2 --- PostgreSQL

-   PostgreSQL 套件安裝。
-   Service Account。
-   DB Cluster 初始化。
-   SCRAM-SHA-256。
-   Gitea 專用 Role / Database。
-   Gitea 連線與 Schema 初始化。
-   PostgreSQL 備份與還原測試。

**完成條件：** PostgreSQL 部署與 SQLite 部署都可獨立完成，DB
權限分離正確。

### Phase 3 --- Security & Firewall

-   金鑰產生與持久保存。
-   Secret Provider Abstraction。
-   NTFS ACL。
-   Service Logon Right。
-   Firewall Rule。
-   安裝鎖定與 Config Diff。
-   安全檢查報告。

**完成條件：** 不存在明文秘密；服務身分最小權限；一般 Install
無法重設或覆蓋既有環境。

### Phase 4 --- Runner

-   Runner Binary 取得。
-   Runner Config。
-   Local Group / User。
-   Runner Registration Token。
-   Runner 註冊。
-   Runner Windows Service（重用 WinSW 模組）。
-   Host Label。
-   Runner 健康檢查。
-   Separate Runner Host 部署。

**完成條件：** Runner 以低權限帳號執行，能完成可信任 Repository 的
Workflow，且無權存取 Gitea Data / DB。

### Phase 5 --- Backup / Restore / Migration

-   停止服務與一致性流程。
-   SQLite Backup。
-   PostgreSQL Backup。
-   Repository / Data Backup。
-   Manifest / Hash。
-   備份加密。
-   Restore。
-   ACL 修復。
-   Hook Regeneration。
-   異機 Windows Server 搬遷測試。
-   Runner 復原或重新註冊。

**完成條件：** 在另一台乾淨 Windows Server 還原成功，通過
Git、Web、DB、附件及 Runner 驗收。

### Phase 6 --- HTTPS & Lifecycle Enhancements

-   自建 CA / Server Certificate。
-   HTTPS 設定。
-   Runner Trust Store。
-   憑證到期檢查。
-   Gitea / Runner Upgrade。
-   憑證更新與輪替。
-   更完整的監控與稽核。

**完成條件：** HTTPS 正常驗證憑證，升級與憑證更新有可回復流程。

------------------------------------------------------------------------

## 18. 測試策略與驗收標準

### 18.1 Unit Tests

使用 Pester。至少涵蓋：

-   PSD1 載入與錯誤 Schema。
-   必填欄位、型別、允許值。
-   路徑衝突。
-   Port 衝突檢查邏輯。
-   Config Hash。
-   State Transition。
-   Lock 保護。
-   密碼產生與秘密遮蔽。
-   Log Redaction。
-   Package Hash 驗證。
-   Backup Manifest 驗證。

Unit Test 不應要求真實安裝 PostgreSQL 或修改正式 Windows Service。

### 18.2 Integration Tests

在可丟棄的 Windows Server VM 測試：

-   SQLite 安裝。
-   PostgreSQL 安裝。
-   Gitea Service。
-   Runner Service。
-   Local Group / User。
-   NTFS ACL。
-   Firewall。
-   HTTP / HTTPS。
-   Runner Workflow。
-   Offline Install。

### 18.3 Migration Tests

至少保留下列完整測試情境：

1.  Server A 安裝 Gitea + SQLite，建立 Repository、使用者、Issue、附件。
2.  建立一致性備份。
3.  Server B 使用相同版本及相容 DB 還原。
4.  驗證 Web、Git Clone / Push / Pull、Issue、附件。
5.  Runner 依規劃復原或重新註冊。
6.  確認 Server B 可獨立運作。
7.  確認 Server A 已停止或隔離，不會形成雙主機衝突。

另以 PostgreSQL 執行相同測試。

### 18.4 第一版驗收清單

-   [ ] SQLite 單機安裝成功。
-   [ ] PostgreSQL 單機安裝成功。
-   [ ] Online Download 成功。
-   [ ] Offline Package 安裝成功。
-   [ ] Hash 驗證失敗時安裝中止。
-   [ ] 指定不同安裝路徑成功。
-   [ ] 指定不同 ROOT_URL 成功。
-   [ ] 指定不同 HTTP Port 成功。
-   [ ] Gitea Admin 自動建立成功。
-   [ ] Gitea 安全金鑰持久保存。
-   [ ] Windows Service 重開機後自動啟動。
-   [ ] Runner Local Group / User 建立成功。
-   [ ] Runner 以低權限帳號執行。
-   [ ] Runner 不可讀取 Gitea Data / DB。
-   [ ] Runner Host Workflow 正常執行。
-   [ ] Runner Separate Host 註冊成功。
-   [ ] Registration Token 不出現在 Log / PSD1。
-   [ ] Installation Lock 阻止重複初始化。
-   [ ] 安裝中斷後可安全恢復。
-   [ ] Backup Manifest 與 Hash 正確。
-   [ ] SQLite 還原成功。
-   [ ] PostgreSQL 還原成功。
-   [ ] 異機 Windows Server 搬遷成功。
-   [ ] Git Clone / Fetch / Push 正常。
-   [ ] 使用者、Repository、Issue、附件完整。
-   [ ] Runner 正常重新連線。
-   [ ] HTTP 防火牆來源限制正確。
-   [ ] HTTPS 憑證驗證成功（Phase 6）。

------------------------------------------------------------------------

## 19. 開發前待確認事項

以下項目在進入正式實作前必須明確決定：

  項目                 待確認內容
  -------------------- ------------------------------------------
  Windows Server       支援的最低版本與版本清單
  Gitea                第一版鎖定版本
  Runner               第一版鎖定版本及 CLI 名稱
  PostgreSQL           第一版鎖定版本與安裝方式
  Package Manifest     首批正式版本、來源 URL、檔名及 SHA-256；需在人工審核後納入唯一權威 Manifest
  WinSW                第一版鎖定 Release、主版本、授權及 XML Schema 相容性
  PreRelease 核准      授權核准人名單與受保護 Manifest 變更流程；欄位驗證不提供核准人身分的密碼學證明
  Gitea Admin          選定版本的非互動建立帳號 CLI
  Runner Token         選定版本的 Instance-level Token 取得方式
  Runner Host Labels   最終命名與允許的 Repository
  Secret Store         Prompt、受保護檔案或既有 Vault
  Service Account      Local Account 或未來 gMSA
  密碼政策             永不過期或輪替機制
  Backup Storage       異機儲存位置、加密與保留策略
  HTTPS                自建 CA 的管理方式
  DNS                  搬遷時是否維持相同 FQDN
  Git SSH              是否需要啟用 TCP 22

------------------------------------------------------------------------

## 20. 官方參考文件

開發時應優先查閱與鎖定版本相符的官方文件；若文件版本與實際 Binary
不一致，必須以該版本 Release Notes、CLI Help 與整合測試確認。

### Gitea Server

-   [Gitea Documentation](https://docs.gitea.com/)
-   [Database
    Preparation](https://docs.gitea.com/installation/database-prep/)
-   [Backup and
    Restore](https://docs.gitea.com/administration/backup-and-restore/)
-   [Gitea
    app.example.ini](https://github.com/go-gitea/gitea/blob/main/custom/conf/app.example.ini)

### Gitea Runner

-   [Gitea Runner Documentation](https://docs.gitea.com/runner/)
-   [Runner Binary
    Installation](https://docs.gitea.com/runner/2/installation/binary/)
-   [Runner Registration](https://docs.gitea.com/runner/2/registration/)
-   [Runner
    Configuration](https://docs.gitea.com/runner/2/configuration/)
-   [Runner Execution Modes](https://docs.gitea.com/runner/2/)

### GitHub Copilot

-   [GitHub Copilot Custom
    Instructions](https://docs.github.com/en/copilot/concepts/prompting-and-context/custom-instructions)
-   [Adding Repository
    Instructions](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/add-custom-instructions/add-repository-instructions)
-   [VS Code: Configure AI for Your
    Codebase](https://code.visualstudio.com/docs/agents/guides/customize-copilot-guide)

### Windows / PowerShell

-   [PowerShell Documentation](https://learn.microsoft.com/powershell/)
-   [Windows Service
    Documentation](https://learn.microsoft.com/windows/win32/services/services)
-   [Windows Security Policy
    Settings](https://learn.microsoft.com/windows/security/threat-protection/security-policy-settings/)

### WinSW

-   [WinSW GitHub Repository](https://github.com/winsw/winsw)
-   [WinSW Releases](https://github.com/winsw/winsw/releases)
-   [WinSW 2.x Documentation](https://winsw.github.io/v2/)
-   [WinSW 3.x Documentation](https://winsw.github.io/v3/)

WinSW 文件連結可能隨版本調整。實作時應以實際鎖定 Release 所附文件、設定範例及 `--help` 輸出為準。

------------------------------------------------------------------------

## 21. 最終設計結論

本專案應以 **PowerShell 5.1 + PSD1 + Modular Architecture + State
Machine + WinSW** 為基礎。WinSW 是共用的 Windows Service Wrapper；第一階段先整合 Gitea Service，Runner 階段再重用。

最重要的設計優先順序：

1.  安全的服務身分與權限管理；WinSW 僅負責包裝程序，不取代 Windows 權限控管。
2.  Gitea 與 DB 可重複、可預測地安裝。
3.  安全金鑰與秘密的持久保存。
4.  Runner Host Mode 的最小權限及信任邊界。
5.  Installation State / Lock。
6.  一致性備份與異機還原。
7.  HTTPS、升級與憑證輪替。

**最重要的第一版成功標準不是「能自動安裝 Gitea」，而是「能在乾淨 Windows
Server 安裝，並能將完整環境可靠地還原到另一台 Windows Server」。**

GitHub Copilot
是實作協作者，不是架構決策者或安全審核者。所有涉及權限、秘密、資料覆蓋、資料庫初始化、服務帳號及還原的變更，都必須經人工審查與測試後才能合併。
