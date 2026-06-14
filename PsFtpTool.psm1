#Requires -Version 5.1
<#
.SYNOPSIS
    PsFtpTool モジュール本体。

.DESCRIPTION
    ポータブル FTP モジュールの中核です。役割は次のとおりです。

    1. FTP セッションの接続・切断
    2. ファイル操作 API（get / put / move / rm / ls）
    3. JSON 設定（config）とコマンドファイル（commands）の解決・実行
    4. ログ出力と終了コード（0=正常, 1=0件, -1=エラー）

    実装の詳細は Private\ 配下に分離しています。
      FtpClient.ps1    … .NET による FTP 通信
      FtpsClient.ps1   … FTPS（TLS）通信
      SftpClient.ps1   … SFTP（SSH.NET）通信
      ConfigLoader.ps1 … JSON 設定の読み込み
      Logger.ps1      … ログ・終了コード
      FtpScript.ps1   … コマンドファイル（.ftp 等）の DSL 解釈

    運用者が編集するのは通常 config と commands のみです。
    このファイルはパッケージとして配布し、現場では変更しない想定です。
    動作環境: Windows PowerShell 5.x 推奨、PowerShell 7.x でも可（要件は 5.1 以上）。
#>

# -----------------------------------------------------------------------------
# 初期化
# -----------------------------------------------------------------------------
# $PSScriptRoot = この psm1 があるフォルダ（パッケージルート）
$script:ModuleRoot = $PSScriptRoot
# セッション名 → FtpClient インスタンス の辞書（複数接続の拡張用）
$script:FtpSessions = @{}

# Private スクリプトをドットソース（モジュール内部関数として読み込む）
. (Join-Path $script:ModuleRoot 'Private\FtpClient.ps1')
. (Join-Path $script:ModuleRoot 'Private\FtpsClient.ps1')
. (Join-Path $script:ModuleRoot 'Private\SftpClient.Assembly.ps1')
Initialize-SshNetAssembly
. (Join-Path $script:ModuleRoot 'Private\SftpClient.ps1')
. (Join-Path $script:ModuleRoot 'Private\ConfigLoader.ps1')
. (Join-Path $script:ModuleRoot 'Private\Logger.ps1')

# =============================================================================
# セッション管理
# =============================================================================

function Connect-FtpSession {
    <#
    .SYNOPSIS
        ホスト名・ユーザー名・パスワードを直接指定して FTP に接続します。
    .DESCRIPTION
        低レベル API です。通常は Connect-FtpProfile（JSON 経由）か
        Invoke-FtpCommand（config + コマンドファイル）を使います。
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$HostName,

        [Parameter(Mandatory)]
        [string]$UserName,

        [Parameter(Mandatory)]
        [securestring]$Password,

        [int]$Port = 21,

        [switch]$Passive,

        [string]$SessionName = 'Default'
    )

    # SecureString を一時的に平文に変換（接続後は FtpClient 内で使用）
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    try {
        $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }

    $client = [FtpClient]::new($HostName, $Port, $UserName, $plainPassword, [bool]$Passive)
    $client.Connect()

    $script:FtpSessions[$SessionName] = $client
    Write-FtpLog -Level INFO -Message "Connected session '$SessionName' to ${HostName}:${Port} (passive=$([bool]$Passive))"

    return [PSCustomObject]@{
        SessionName = $SessionName
        HostName    = $HostName
        Port        = $Port
        Passive     = [bool]$Passive
    }
}

# モジュール内部用: セッション名から FtpClient を取得
function Get-FtpClient {
    param([string]$SessionName = 'Default')

    if (-not $script:FtpSessions.ContainsKey($SessionName)) {
        throw "FTP session '$SessionName' not found. Run Connect-FtpSession first."
    }

    return $script:FtpSessions[$SessionName]
}

function Connect-FtpsSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$HostName,

        [Parameter(Mandatory)]
        [string]$UserName,

        [Parameter(Mandatory)]
        [securestring]$Password,

        [int]$Port = 21,

        [switch]$Passive,

        [string]$TlsMode = 'explicit',

        [bool]$ValidateCertificate = $true,

        [string]$SessionName = 'Default'
    )

    $plainPassword = ConvertFrom-FtpSecureStringToPlain -SecureString $Password

    $client = [FtpsClient]::new(
        $HostName,
        $Port,
        $UserName,
        $plainPassword,
        [bool]$Passive,
        $TlsMode,
        $ValidateCertificate
    )
    $client.Connect()

    $script:FtpSessions[$SessionName] = $client
    Write-FtpLog -Level INFO -Message "Connected FTPS session '$SessionName' to ${HostName}:${Port} (tls=$TlsMode, passive=$([bool]$Passive))"

    return [PSCustomObject]@{
        SessionName = $SessionName
        HostName    = $HostName
        Port        = $Port
        Passive     = [bool]$Passive
        Protocol    = 'ftps'
    }
}

function Connect-SftpSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$HostName,

        [Parameter(Mandatory)]
        [string]$UserName,

        [securestring]$Password,

        [int]$Port = 22,

        [string]$AuthType = 'password',

        [string]$PrivateKeyPath,

        [securestring]$PrivateKeyPassphrase,

        [string]$SessionName = 'Default'
    )

    $plainPassword = $null
    $resolvedKeyPath = $null
    if ($AuthType -eq 'password') {
        if (-not $Password) {
            throw 'SFTP password authentication requires a password.'
        }
        $plainPassword = ConvertFrom-FtpSecureStringToPlain -SecureString $Password
    }
    elseif ($AuthType -eq 'privatekey') {
        $resolvedKeyPath = Resolve-SftpPrivateKeyPath -PrivateKeyPath $PrivateKeyPath
    }

    $client = [SftpClientWrapper]::new(
        $HostName,
        $Port,
        $UserName,
        $plainPassword,
        $resolvedKeyPath,
        $PrivateKeyPassphrase
    )
    $client.Connect()

    $script:FtpSessions[$SessionName] = $client
    Write-FtpLog -Level INFO -Message "Connected SFTP session '$SessionName' to ${HostName}:${Port} (auth=$AuthType)"

    return [PSCustomObject]@{
        SessionName = $SessionName
        HostName    = $HostName
        Port        = $Port
        Protocol    = 'sftp'
        AuthType    = $AuthType
    }
}

function Get-FtpSessionName {
    <#
    .SYNOPSIS
        コマンドファイル実行中に使うアクティブなセッション名を返します。
    .DESCRIPTION
        Invoke-FtpCommand が接続したセッション名を FtpScript.ps1 から参照するために使います。
    #>
    if ($script:ActiveFtpSessionName) {
        return $script:ActiveFtpSessionName
    }

    return 'Default'
}

function Disconnect-FtpSession {
    <#
    .SYNOPSIS
        指定セッションの FTP 接続を閉じます。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default'
    )

    if ($script:FtpSessions.ContainsKey($SessionName)) {
        $script:FtpSessions[$SessionName].Disconnect()
        $script:FtpSessions.Remove($SessionName)
        Write-FtpLog -Level INFO -Message "Disconnected session '$SessionName'"
    }
}

# =============================================================================
# FTP ファイル操作 API
# （コマンドファイルの get/put/move 等は、最終的にここを呼び出します）
# =============================================================================

function Get-FtpChildItem {
    <#
    .SYNOPSIS
        リモートディレクトリの一覧を取得します（ls コマンドの実体）。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',
        [string]$Path = '/'
    )

    $client = Get-FtpClient -SessionName $SessionName
    return $client.ListDirectory($Path)
}

function Get-FtpFile {
    <#
    .SYNOPSIS
        リモートファイルをローカルへダウンロードします（get コマンドの実体）。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',

        [Parameter(Mandatory)]
        [string]$RemotePath,

        [Parameter(Mandatory)]
        [string]$LocalPath,

        [switch]$Force
    )

    if ((Test-Path -LiteralPath $LocalPath) -and -not $Force) {
        throw "Local file already exists: $LocalPath. Use -Force to overwrite."
    }

    # ローカル保存先フォルダが無ければ自動作成
    $localDirectory = Split-Path -Parent $LocalPath
    if ($localDirectory -and -not (Test-Path -LiteralPath $localDirectory)) {
        New-Item -ItemType Directory -Path $localDirectory -Force | Out-Null
    }

    $client = Get-FtpClient -SessionName $SessionName
    $client.DownloadFile($RemotePath, $LocalPath)

    $localItem = Get-Item -LiteralPath $LocalPath
    Write-FtpLog -Level INFO -Message "Downloaded '$RemotePath' -> '$LocalPath' ($($localItem.Length) bytes)"
    return $localItem
}

function Send-FtpFile {
    <#
    .SYNOPSIS
        ローカルファイルをリモートへアップロードします（put コマンドの実体）。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',

        [Parameter(Mandatory)]
        [string]$LocalPath,

        [Parameter(Mandatory)]
        [string]$RemotePath
    )

    if (-not (Test-Path -LiteralPath $LocalPath)) {
        throw "Local file not found: $LocalPath"
    }

    $client = Get-FtpClient -SessionName $SessionName
    $client.UploadFile($LocalPath, $RemotePath)

    $localItem = Get-Item -LiteralPath $LocalPath
    Write-FtpLog -Level INFO -Message "Uploaded '$LocalPath' -> '$RemotePath' ($($localItem.Length) bytes)"
}

function Remove-FtpItem {
    <#
    .SYNOPSIS
        リモートのファイルまたはディレクトリを削除します（rm コマンドの実体）。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',

        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Recurse
    )

    $client = Get-FtpClient -SessionName $SessionName
    $remotePath = $client.NormalizeRemotePath($Path)
    $parent = $client.GetParentPath($remotePath)
    $leaf = $client.GetLeafName($remotePath)

    $item = $client.ListDirectory($parent) |
        Where-Object { $_.Name -eq $leaf } |
        Select-Object -First 1

    if ($item -and $item.IsDirectory) {
        if ($Recurse) {
            $children = $client.ListDirectory($remotePath)
            foreach ($child in $children) {
                $childPath = "$remotePath/$($child.Name)"
                if ($child.IsDirectory) {
                    Remove-FtpItem -SessionName $SessionName -Path $childPath -Recurse
                }
                else {
                    $client.DeleteFile($childPath)
                }
            }
        }

        $client.RemoveDirectory($remotePath)
    }
    else {
        $client.DeleteFile($remotePath)
    }

    Write-FtpLog -Level INFO -Message "Removed remote item '$Path'"
}

function Move-FtpItem {
    <#
    .SYNOPSIS
        リモート上でファイルを移動・リネームします（move / mv コマンドの実体）。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    $client = Get-FtpClient -SessionName $SessionName
    $client.MoveFile($Path, $Destination)
    Write-FtpLog -Level INFO -Message "Moved remote item '$Path' -> '$Destination'"
}

function Test-FtpPath {
    <#
    .SYNOPSIS
        リモートパスが存在するか確認します。
    #>
    [CmdletBinding()]
    param(
        [string]$SessionName = 'Default',
        [string]$Path = '/'
    )

    $client = Get-FtpClient -SessionName $SessionName
    return $client.TestPath($Path)
}

# =============================================================================
# 設定（config）とプロファイル接続
# =============================================================================

function Get-FtpConfig {
    <#
    .SYNOPSIS
        JSON 設定ファイルを読み込みます。
    .DESCRIPTION
        既定では config\psftptool-config.json を読みます。
        接続先の変更はスクリプトではなく JSON を編集して行います。
    .PARAMETER Path
        設定ファイルのパス。省略時は config\psftptool-config.json。
    #>
    [CmdletBinding()]
    param(
        [string]$Path
    )

    if (-not $Path) {
        $Path = Get-DefaultFtpConfigPath
    }

    return Read-FtpConfigFile -Path $Path
}

function Connect-FtpProfile {
    <#
    .SYNOPSIS
        JSON プロファイルを使って接続します。
    .DESCRIPTION
        config の profiles セクションから host / 認証情報を解決し、
        プロトコルに応じた接続を行います。
        現時点で実装済みなのは ftp のみです（ftps / sftp は将来拡張）。
    .PARAMETER ProfileName
        プロファイル名。省略時は defaultProfile を使用。
    .PARAMETER ConfigPath
        設定ファイルのパス。
    .PARAMETER Password
        パスワードの上書き（JSON や環境変数より優先）。
    #>
    [CmdletBinding()]
    param(
        [string]$ProfileName,

        [string]$ConfigPath,

        [securestring]$Password
    )

    if (-not $ConfigPath) {
        $ConfigPath = Get-DefaultFtpConfigPath
    }

    $config = Read-FtpConfigFile -Path $ConfigPath

    if (-not $ProfileName) {
        if ([string]::IsNullOrWhiteSpace($config.DefaultProfile)) {
            throw "ProfileName is not specified and defaultProfile is not defined in: $ConfigPath"
        }
        $ProfileName = $config.DefaultProfile
    }

    $resolved = Resolve-FtpProfile -Config $config -ProfileName $ProfileName -Password $Password

    Write-Verbose "Connecting with profile '$ProfileName' (${resolved.Protocol}://${resolved.HostName}:${resolved.Port})"
    Write-FtpLog -Level INFO -Message "Connecting profile '$ProfileName' (${resolved.Protocol}://${resolved.HostName}:${resolved.Port})"

    # プロトコル別に接続方法を切り替え
    switch ($resolved.Protocol) {
        'ftp' {
            return Connect-FtpSession `
                -HostName $resolved.HostName `
                -UserName $resolved.UserName `
                -Password $resolved.Password `
                -Port $resolved.Port `
                -Passive:$resolved.Passive `
                -SessionName $resolved.SessionName
        }
        'ftps' {
            return Connect-FtpsSession `
                -HostName $resolved.HostName `
                -UserName $resolved.UserName `
                -Password $resolved.Password `
                -Port $resolved.Port `
                -Passive:$resolved.Passive `
                -TlsMode $resolved.TlsMode `
                -ValidateCertificate $resolved.ValidateCertificate `
                -SessionName $resolved.SessionName
        }
        'sftp' {
            return Connect-SftpSession `
                -HostName $resolved.HostName `
                -UserName $resolved.UserName `
                -Password $resolved.Password `
                -Port $resolved.Port `
                -AuthType $resolved.AuthType `
                -PrivateKeyPath $resolved.PrivateKeyPath `
                -PrivateKeyPassphrase $resolved.PrivateKeyPassphrase `
                -SessionName $resolved.SessionName
        }
        default {
            throw "Unsupported protocol '$($resolved.Protocol)' for profile '$ProfileName'."
        }
    }
}

# =============================================================================
# メイン実行（config + コマンドファイル）
# PsFtpTool.ps1 は基本的にこの関数だけを呼び出します
# =============================================================================

function Invoke-FtpCommand {
    <#
    .SYNOPSIS
        config に登録したコマンドを実行します。
    .DESCRIPTION
        処理の流れ:
          1. config を読み込む
          2. ログを初期化する
          3. コマンド名から script(s) と profile を解決する
          4. 1 回だけ接続する
          5. コマンドファイル（または .ps1）を順に実行する
          6. 切断して終了コードを返す

        scripts 配列を指定すると、同一接続で複数の .ftp を順番に実行できます。
        onempty skip により 0 件時は終了コード 1 となり、呼び出し元で後続処理をスキップできます。
    .PARAMETER CommandName
        config の commands キー。省略時は defaultCommand。
    .PARAMETER ConfigPath
        設定ファイルのパス。
    .PARAMETER Password
        接続パスワードの上書き。
    #>
    [CmdletBinding()]
    param(
        [string]$CommandName,

        [string]$ConfigPath,

        [securestring]$Password
    )

    if (-not $ConfigPath) {
        $ConfigPath = Get-DefaultFtpConfigPath
    }

    $commandLabel = $CommandName
    try {
        # --- 設定読み込み・ログ開始 ---
        $config = Read-FtpConfigFile -Path $ConfigPath
        $logPath = Resolve-FtpLogPathFromConfig -Config $config -ModuleRoot $script:ModuleRoot
        Initialize-FtpLogger -LogPath $logPath

        # commands セクションから script パス・profile を解決
        $resolved = Resolve-FtpCommand -Config $config -CommandName $CommandName -ModuleRoot $script:ModuleRoot
        $commandLabel = $resolved.CommandName

        Write-FtpLog -Level INFO -Message "Command='$($resolved.CommandName)' profile='$($resolved.ProfileName)' scripts='$($resolved.ScriptPaths -join ', ')'"

        # --- 接続（scripts 配列全体で 1 セッションを共有）---
        $session = Connect-FtpProfile -ProfileName $resolved.ProfileName -ConfigPath $ConfigPath -Password $Password
        $script:ActiveFtpSessionName = $session.SessionName

        if (-not $resolved.Params.ContainsKey('SessionName')) {
            $resolved.Params['SessionName'] = $session.SessionName
        }

        # --- コマンドファイルを順次実行 ---
        $scriptIndex = 0
        foreach ($scriptPath in $resolved.ScriptPaths) {
            $scriptIndex++
            Write-FtpLog -Level INFO -Message "Running script $scriptIndex/$($resolved.ScriptPaths.Count): $scriptPath"

            if (Test-IsFtpScriptFile -Path $scriptPath) {
                # .ftp / .ftps / .sftp … DSL として解釈して実行
                $scriptProtocol = Get-FtpScriptProtocolFromExtension -Path $scriptPath
                $profile = $config.Profiles[$resolved.ProfileName]
                $profileProtocol = if ($profile.protocol) { $profile.protocol.ToLowerInvariant() } else { 'ftp' }

                if ($scriptProtocol -ne $profileProtocol) {
                    Write-FtpLog -Level WARN -Message "Script extension '.$scriptProtocol' does not match profile protocol '$profileProtocol' (profile: $($resolved.ProfileName))."
                }

                Invoke-FtpScriptFile -Path $scriptPath -SessionName $session.SessionName
            }
            elseif ($resolved.Params.Count -gt 0) {
                # 従来互換: .ps1 スクリプトをパラメータ付きで呼び出し
                $scriptParams = $resolved.Params
                & $scriptPath @scriptParams
            }
            else {
                & $scriptPath
            }

            # エラー（-1）が出たら残りの script は実行しない
            if ((Get-FtpExitCode) -eq -1) {
                break
            }
        }

        Write-FtpLog -Level INFO -Message "Command '$($resolved.CommandName)' finished with exit code $(Get-FtpExitCode)"
        return (Get-FtpExitCode)
    }
    catch {
        # ログ未初期化の段階で失敗した場合はコンソールに直接出力
        if ($script:FtpLogInitialized) {
            Write-FtpLog -Level ERROR -Message $_.Exception.Message
            Write-FtpLog -Level INFO -Message "Command '$commandLabel' finished with exit code -1"
        }
        else {
            Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
        }
        return -1
    }
    finally {
        # 成功・失敗にかかわらず接続を閉じる
        if ($script:ActiveFtpSessionName) {
            Disconnect-FtpSession -SessionName $script:ActiveFtpSessionName
        }
        $script:ActiveFtpSessionName = $null
    }
}

# FtpScript.ps1 は Invoke-FtpCommand の後に読み込む（上記 API に依存するため）
. (Join-Path $script:ModuleRoot 'Private\FtpScript.ps1')

# psd1 の FunctionsToExport と一致させる
Export-ModuleMember -Function @(
    'Connect-FtpSession'
    'Connect-FtpProfile'
    'Disconnect-FtpSession'
    'Get-FtpConfig'
    'Get-FtpChildItem'
    'Get-FtpFile'
    'Get-FtpExitCode'
    'Get-FtpSessionName'
    'Invoke-FtpCommand'
    'Move-FtpItem'
    'Send-FtpFile'
    'Remove-FtpItem'
    'Test-FtpPath'
)
