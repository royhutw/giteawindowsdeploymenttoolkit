@{
    General = @{
        InstallationId = "GITEA-PROD-001"
        DeploymentMode = "SingleHost"
        Environment = "Production"
    }

    Paths = @{
        Root = "C:\Gitea"
        Server = "C:\Gitea\Server"
        Runner = "C:\Gitea\Runner"
        Data = "C:\Gitea\Data"
        Database = "C:\Gitea\Database"
        Backup = "D:\GiteaBackup"
        State = "C:\Gitea\State"
        Packages = "C:\Gitea\Installer\Packages"
        WinSW = "C:\Gitea\Tools\WinSW"
    }

    Download = @{
        Mode = "Online"
        ManifestPath = "C:\Gitea\Installer\packages.manifest.json"
        OfflinePackagePath = $null
        VerifyHash = $true
    }

    Gitea = @{
        Version = "PINNED_VERSION"
        Domain = "git.example.local"
        RootUrl = "http://git.example.local:3000/"
        HttpPort = 3000
        RunMode = "prod"
    }

    Database = @{
        Engine = "PostgreSQL"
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
        ServiceName = "postgresql"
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

    Security = @{
        SecretProvider = "Generate"
    }

    Admin = @{
        UserName = "gitea_admin"
        Email = "gitea-admin@example.local"
        PasswordMode = "Prompt"
    }

    Runner = @{
        Enabled = $true
        Version = "PINNED_RUNNER_VERSION"
        DeploymentMode = "Local"
        Name = "windows-runner-01"
        Labels = @("windows-host")
        WorkDirectory = "C:\Gitea\Runner\Work"
    }

    WinSW = @{
        Version = "PINNED_WINSW_VERSION"
        ReleaseChannel = "Stable"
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
        Mode = "HTTP"
        CertificatePath = $null
        PrivateKeyPath = $null
        TrustedCaPath = $null
        HttpsPort = 443
    }

    Backup = @{
        Enabled = $true
        RetentionCount = 14
        Encrypt = $true
    }

    Restore = @{
        BackupSource = $null
        RequireApproval = $true
    }
}
