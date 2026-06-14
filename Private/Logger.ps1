#Requires -Version 5.1

$script:FtpLogPath = $null
$script:FtpLogHasError = $false
$script:FtpLogNoWork = $false
$script:FtpLogInitialized = $false

function Initialize-FtpLogger {
    [CmdletBinding()]
    param(
        [string]$LogPath
    )

    $script:FtpLogHasError = $false
    $script:FtpLogNoWork = $false
    $script:FtpLogInitialized = $true

    if (-not $LogPath) {
        $moduleRoot = Split-Path $PSScriptRoot -Parent
        $LogPath = Join-Path $moduleRoot 'logs\psftptool.log'
    }

    $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LogPath)
    $logDirectory = Split-Path -Parent $resolvedPath
    if ($logDirectory -and -not (Test-Path -LiteralPath $logDirectory)) {
        New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    }

    $script:FtpLogPath = $resolvedPath
    Write-FtpLog -Level INFO -Message "Logger initialized. Log file: $resolvedPath"
}

function Write-FtpLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message
    )

    if ($Level -eq 'ERROR') {
        $script:FtpLogHasError = $true
    }

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'
    $line = "[$timestamp] [$Level] $Message"

    switch ($Level) {
        'INFO'  { $color = 'Cyan' }
        'WARN'  { $color = 'Yellow' }
        'ERROR' { $color = 'Red' }
    }

    Write-Host $line -ForegroundColor $color

    if ($script:FtpLogPath) {
        Add-Content -LiteralPath $script:FtpLogPath -Value $line -Encoding UTF8
    }
}

function Set-FtpLogNoWork {
    $script:FtpLogNoWork = $true
}

function Get-FtpExitCode {
    if ($script:FtpLogHasError) {
        return -1
    }
    if ($script:FtpLogNoWork) {
        return 1
    }
    return 0
}

function Resolve-FtpLogDirectory {
    param(
        [PSCustomObject]$Logging,
        [string]$ModuleRoot
    )

    $directory = $null

    if ($Logging.directory) {
        $directory = [string]$Logging.directory
    }
    elseif ($Logging.path) {
        # 旧形式 path（ファイルパスまたはフォルダ）
        $configured = [string]$Logging.path -replace '/', '\'
        if ($configured -match '\.log$') {
            $directory = Split-Path -Parent $configured
            if ([string]::IsNullOrWhiteSpace($directory)) {
                $directory = '.'
            }
        }
        else {
            $directory = $configured
        }
    }

    if ([string]::IsNullOrWhiteSpace($directory)) {
        return Join-Path $ModuleRoot 'logs'
    }

    if ([System.IO.Path]::IsPathRooted($directory)) {
        return $directory
    }

    return Join-Path $ModuleRoot $directory
}

function Get-FtpLogPatternFromConfig {
    param([PSCustomObject]$Logging)

    if (-not $Logging -or -not $Logging.pattern) {
        return 'none'
    }

    $pattern = [string]$Logging.pattern
    if ($pattern.StartsWith('_')) {
        return 'none'
    }

    $pattern = $pattern.ToLowerInvariant()
    if ($pattern -eq 'non') {
        return 'none'
    }

    if ($pattern -in @('none', 'day', 'daytime')) {
        return $pattern
    }

    Write-Warning "Unknown logging.pattern '$pattern'. Using 'none' (psftptool.log)."
    return 'none'
}

function Get-FtpLogPrefixFromConfig {
    param([PSCustomObject]$Logging)

    if ($Logging -and $Logging.prefix -and -not [string]$Logging.prefix.StartsWith('_')) {
        return [string]$Logging.prefix
    }

    # 旧形式 path から接頭辞を推測（logs/psftptool.log -> psftptool）
    if ($Logging -and $Logging.path) {
        $fileName = Split-Path -Leaf ([string]$Logging.path -replace '/', '\')
        if ($fileName -match '^(.+)\.log$') {
            return $Matches[1]
        }
    }

    return 'psftptool'
}

function New-FtpLogFileName {
    param(
        [string]$Pattern,
        [string]$Prefix
    )

    switch ($Pattern) {
        'day' {
            return "${Prefix}_$(Get-Date -Format 'yyyyMMdd').log"
        }
        'daytime' {
            return "${Prefix}_$(Get-Date -Format 'yyyyMMddHHmmssfff').log"
        }
        default {
            return "${Prefix}.log"
        }
    }
}

function Resolve-FtpLogPathFromConfig {
    param(
        [PSCustomObject]$Config,
        [string]$ModuleRoot
    )

    $logging = $Config.Logging
    $pattern = Get-FtpLogPatternFromConfig -Logging $logging
    $prefix = Get-FtpLogPrefixFromConfig -Logging $logging
    $directory = Resolve-FtpLogDirectory -Logging $logging -ModuleRoot $ModuleRoot
    $fileName = New-FtpLogFileName -Pattern $pattern -Prefix $prefix

    return Join-Path $directory $fileName
}
