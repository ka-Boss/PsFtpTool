#Requires -Version 5.1

# JSON config loading and profile resolution.
# Edit config/*.json only; no script changes needed to switch environments.

function ConvertTo-FtpSecureString {
    param([string]$PlainText)

    return ConvertTo-SecureString -String $PlainText -AsPlainText -Force
}

function Read-FtpConfigFile {
    <#
    .SYNOPSIS
        Loads and validates a JSON configuration file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not (Test-Path -LiteralPath $resolvedPath)) {
        throw "Config file not found: $resolvedPath"
    }

    try {
        $rawJson = Get-Content -LiteralPath $resolvedPath -Raw -Encoding UTF8
        $config = $rawJson | ConvertFrom-Json
    }
    catch {
        throw "Failed to parse JSON config: $resolvedPath`n$($_.Exception.Message)"
    }

    if (-not $config.profiles) {
        throw "Config file is missing 'profiles' section: $resolvedPath"
    }

    $profileTable = @{}
    foreach ($property in $config.profiles.PSObject.Properties) {
        if ($property.Name.StartsWith('_')) { continue }
        $profileTable[$property.Name] = $property.Value
    }

    if ($profileTable.Count -eq 0) {
        throw "Config file defines no profiles: $resolvedPath"
    }

    $commandTable = @{}
    if ($config.commands) {
        foreach ($property in $config.commands.PSObject.Properties) {
            if ($property.Name.StartsWith('_')) { continue }
            $commandTable[$property.Name] = $property.Value
        }
    }

    return [PSCustomObject]@{
        Path           = $resolvedPath
        DefaultProfile = $config.defaultProfile
        DefaultCommand = $config.defaultCommand
        Profiles       = $profileTable
        Commands       = $commandTable
        Logging        = $config.logging
    }
}

function Resolve-FtpProfile {
    <#
    .SYNOPSIS
        Resolves connection parameters from a profile name.
    .DESCRIPTION
        Password resolution order:
        1. -Password parameter
        2. profile.password field in JSON
        3. environment variable named by profile.passwordEnv
        4. interactive prompt
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Config,

        [Parameter(Mandatory)]
        [string]$ProfileName,

        [securestring]$Password
    )

    if (-not $Config.Profiles.ContainsKey($ProfileName)) {
        $available = ($Config.Profiles.Keys | Sort-Object) -join ', '
        throw "Profile '$ProfileName' not found. Available: $available"
    }

    $profile = $Config.Profiles[$ProfileName]

    $protocol = if ($profile.protocol) { $profile.protocol.ToLowerInvariant() } else { 'ftp' }
    $supportedProtocols = @('ftp', 'ftps', 'sftp')
    if ($protocol -notin $supportedProtocols) {
        throw "Profile '$ProfileName' uses unknown protocol '$protocol'. Supported: $($supportedProtocols -join ', ')"
    }

    if ([string]::IsNullOrWhiteSpace($profile.host)) {
        throw "Profile '$ProfileName' is missing 'host'."
    }

    if ([string]::IsNullOrWhiteSpace($profile.username)) {
        throw "Profile '$ProfileName' is missing 'username'."
    }

    $defaultPort = switch ($protocol) {
        'ftp'  { 21 }
        'ftps' { if ($profile.tls -and $profile.tls.mode -eq 'implicit') { 990 } else { 21 } }
        'sftp' { 22 }
    }
    $port = if ($null -ne $profile.port) { [int]$profile.port } else { $defaultPort }
    $passive = if ($null -ne $profile.passive) { [bool]$profile.passive } else { $false }
    $sessionName = if ($profile.sessionName) { $profile.sessionName } else { $ProfileName }

    $authType = 'password'
    $privateKeyPath = $null
    $passphraseEnv = $null
    $tlsMode = 'explicit'
    $validateCertificate = $true

    if ($profile.auth) {
        $authType = if ($profile.auth.type) { $profile.auth.type.ToLowerInvariant() } else { 'password' }
        $privateKeyPath = $profile.auth.keyPath
        $passphraseEnv = $profile.auth.passphraseEnv
    }

    if ($profile.tls) {
        $tlsMode = if ($profile.tls.mode) { $profile.tls.mode.ToLowerInvariant() } else { 'explicit' }
        if ($null -ne $profile.tls.validateCertificate) {
            $validateCertificate = [bool]$profile.tls.validateCertificate
        }
    }

    $needsPassword = ($protocol -in @('ftp', 'ftps')) -or ($protocol -eq 'sftp' -and $authType -eq 'password')

    $resolvedPassword = $Password
    if ($needsPassword -and -not $resolvedPassword) {
        if ($profile.password) {
            $resolvedPassword = ConvertTo-FtpSecureString -PlainText ([string]$profile.password)
            Write-Verbose "Profile '$ProfileName': using password from JSON. Prefer passwordEnv in production."
        }
        elseif ($profile.passwordEnv) {
            $envValue = [Environment]::GetEnvironmentVariable($profile.passwordEnv)
            if ([string]::IsNullOrEmpty($envValue)) {
                throw "Environment variable '$($profile.passwordEnv)' is not set for profile '$ProfileName'."
            }
            $resolvedPassword = ConvertTo-FtpSecureString -PlainText $envValue
        }
        else {
            $resolvedPassword = Read-Host "Password ($ProfileName)" -AsSecureString
        }
    }

    $resolvedPassphrase = $null
    if ($protocol -eq 'sftp' -and $authType -eq 'privatekey') {
        if ([string]::IsNullOrWhiteSpace($privateKeyPath)) {
            throw "Profile '$ProfileName' uses privateKey auth but auth.keyPath is not set."
        }

        if ($passphraseEnv) {
            $passphraseValue = [Environment]::GetEnvironmentVariable($passphraseEnv)
            if (-not [string]::IsNullOrEmpty($passphraseValue)) {
                $resolvedPassphrase = ConvertTo-FtpSecureString -PlainText $passphraseValue
            }
        }
    }

    return [PSCustomObject]@{
        ProfileName           = $ProfileName
        Protocol              = $protocol
        HostName              = [string]$profile.host
        Port                  = $port
        UserName              = [string]$profile.username
        Password              = $resolvedPassword
        Passive               = $passive
        SessionName           = $sessionName
        AuthType              = $authType
        PrivateKeyPath        = $privateKeyPath
        PrivateKeyPassphrase  = $resolvedPassphrase
        TlsMode               = $tlsMode
        ValidateCertificate   = $validateCertificate
    }
}

function Get-DefaultFtpConfigPath {
    $moduleRoot = Split-Path $PSScriptRoot -Parent
    return Join-Path $moduleRoot 'config\psftptool-config.json'
}

function Get-FtpModuleRoot {
    return Split-Path $PSScriptRoot -Parent
}

function Resolve-FtpCommand {
    <#
    .SYNOPSIS
        Resolves a command name to script path, profile, and parameters.
    .DESCRIPTION
        commands entries support:
          "my-cmd": "commands/my-cmd.ftp"
          "my-cmd": { "script": "commands/a.ftp", "profile": "dev" }
          "my-cmd": { "scripts": ["commands/a.ftp", "commands/b.ftp"], "profile": "dev" }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Config,

        [string]$CommandName,

        [string]$ModuleRoot = (Get-FtpModuleRoot)
    )

    if ([string]::IsNullOrWhiteSpace($CommandName)) {
        $CommandName = $Config.DefaultCommand
    }

    if ([string]::IsNullOrWhiteSpace($CommandName)) {
        throw 'CommandName is not specified and defaultCommand is not defined in the config file.'
    }

    if ($Config.Commands.Count -eq 0) {
        throw "No commands are defined in the config file. Add a 'commands' section."
    }

    if (-not $Config.Commands.ContainsKey($CommandName)) {
        $available = ($Config.Commands.Keys | Sort-Object) -join ', '
        throw "Command '$CommandName' not found. Available: $available"
    }

    $command = $Config.Commands[$CommandName]
    $profileName = $null
    $params = @{}
    $scriptRelatives = @()

    if ($command -is [string]) {
        $scriptRelatives = @($command)
    }
    else {
        $profileName = $command.profile

        if ($command.scripts) {
            $scriptRelatives = @($command.scripts | ForEach-Object { [string]$_ })
        }
        elseif ($command.script) {
            $scriptRelatives = @([string]$command.script)
        }

        if ($command.params) {
            foreach ($property in $command.params.PSObject.Properties) {
                $params[$property.Name] = $property.Value
            }
        }
    }

    if ($scriptRelatives.Count -eq 0) {
        throw "Command '$CommandName' is missing 'script' or 'scripts' path."
    }

    $scriptPaths = foreach ($scriptRelative in $scriptRelatives) {
        if ([string]::IsNullOrWhiteSpace($scriptRelative)) {
            throw "Command '$CommandName' contains an empty script path."
        }

        $scriptPath = Join-Path $ModuleRoot ($scriptRelative -replace '/', '\')
        if (-not (Test-Path -LiteralPath $scriptPath)) {
            throw "Command script not found: $scriptPath"
        }
        $scriptPath
    }

    if ([string]::IsNullOrWhiteSpace($profileName)) {
        $profileName = $Config.DefaultProfile
    }

    if ([string]::IsNullOrWhiteSpace($profileName)) {
        throw "Command '$CommandName' has no profile and defaultProfile is not defined."
    }

    return [PSCustomObject]@{
        CommandName = $CommandName
        ScriptPaths = @($scriptPaths)
        ProfileName = $profileName
        Params      = $params
    }
}
