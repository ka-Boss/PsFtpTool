#Requires -Version 5.1

function ConvertFrom-FtpSecureStringToPlain {
    param([securestring]$SecureString)

    if (-not $SecureString) {
        return $null
    }

    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureString)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Resolve-SftpPrivateKeyPath {
    param([string]$PrivateKeyPath)

    if ([string]::IsNullOrWhiteSpace($PrivateKeyPath)) {
        return $null
    }

    $resolvedKeyPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PrivateKeyPath)
    if (-not (Test-Path -LiteralPath $resolvedKeyPath)) {
        throw "Private key file not found: $resolvedKeyPath"
    }

    return $resolvedKeyPath
}

class SftpClientWrapper {
    [string] $HostName
    [int]    $Port
    [string] $UserName
    [string] $CurrentDirectory = '/'
    [object] $Inner

    SftpClientWrapper(
        [string]$HostName,
        [int]$Port,
        [string]$UserName,
        [string]$Password,
        [string]$PrivateKeyPath,
        [securestring]$PrivateKeyPassphrase
    ) {
        $this.HostName = $HostName
        $this.Port = $Port
        $this.UserName = $UserName

        $authMethods = [System.Collections.Generic.List[object]]::new()

        if ($PrivateKeyPath) {
            $passphrase = ConvertFrom-FtpSecureStringToPlain -SecureString $PrivateKeyPassphrase
            if ($passphrase) {
                $keyFile = [Renci.SshNet.PrivateKeyFile]::new($PrivateKeyPath, $passphrase)
            }
            else {
                $keyFile = [Renci.SshNet.PrivateKeyFile]::new($PrivateKeyPath)
            }

            $keyAuth = [Renci.SshNet.PrivateKeyAuthenticationMethod]::new($UserName, $keyFile)
            $authMethods.Add($keyAuth) | Out-Null
        }
        elseif ($Password) {
            $passwordAuth = [Renci.SshNet.PasswordAuthenticationMethod]::new($UserName, $Password)
            $authMethods.Add($passwordAuth) | Out-Null
        }
        else {
            throw 'SFTP requires password or private key authentication.'
        }

        $connectionInfo = [Renci.SshNet.ConnectionInfo]::new(
            $HostName,
            $Port,
            $UserName,
            $authMethods.ToArray()
        )

        $this.Inner = [Renci.SshNet.SftpClient]::new($connectionInfo)
    }

    [void] Connect() {
        $this.Inner.Connect()
        if ($this.Inner.IsConnected) {
            $this.CurrentDirectory = '/'
        }
    }

    [void] Disconnect() {
        if ($this.Inner -and $this.Inner.IsConnected) {
            $this.Inner.Disconnect()
        }
    }

    [string] NormalizeRemotePath([string]$Path) {
        if ([string]::IsNullOrWhiteSpace($Path) -or $Path -eq '/') {
            return $this.CurrentDirectory
        }

        if ($Path.StartsWith('/')) {
            return $Path.Replace('\', '/')
        }

        $base = $this.CurrentDirectory.TrimEnd('/')
        if ($base -eq '') { $base = '/' }
        $leaf = $Path.TrimStart('./').TrimStart('.\').Replace('\', '/')
        if ($base -eq '/') {
            return "/$leaf"
        }
        return "$base/$leaf"
    }

    [string] GetParentPath([string]$Path) {
        $normalized = $Path.TrimEnd('/').Replace('\', '/')
        $index = $normalized.LastIndexOf('/')
        if ($index -le 0) { return '/' }
        return $normalized.Substring(0, $index)
    }

    [string] GetLeafName([string]$Path) {
        return (Split-Path -Leaf $Path.TrimEnd('/').Replace('\', '/'))
    }

    [void] SetWorkingDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        if (-not $this.Inner.Exists($remotePath)) {
            throw "SFTP path not found: $remotePath"
        }
        $this.CurrentDirectory = $remotePath
    }

    [object[]] ListDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $items = $this.Inner.ListDirectory($remotePath)

        return @(
            foreach ($item in $items) {
                if ($item.Name -eq '.' -or $item.Name -eq '..') { continue }

                [PSCustomObject]@{
                    Name         = $item.Name
                    IsDirectory  = $item.IsDirectory
                    Size         = if ($item.IsDirectory) { 0 } else { [long]$item.Length }
                    LastModified = $item.LastWriteTime
                    Raw          = $item.FullName
                }
            }
        )
    }

    [void] DownloadFile([string]$RemotePath, [string]$LocalPath) {
        $remotePath = $this.NormalizeRemotePath($RemotePath)
        $stream = [System.IO.File]::Open($LocalPath, [System.IO.FileMode]::Create)
        try {
            $this.Inner.DownloadFile($remotePath, $stream)
        }
        finally {
            $stream.Close()
        }
    }

    [void] UploadFile([string]$LocalPath, [string]$RemotePath) {
        $remotePath = $this.NormalizeRemotePath($RemotePath)
        $stream = [System.IO.File]::OpenRead($LocalPath)
        try {
            $this.Inner.UploadFile($stream, $remotePath, $true)
        }
        finally {
            $stream.Close()
        }
    }

    [void] DeleteFile([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $this.Inner.DeleteFile($remotePath)
    }

    [void] RemoveDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $this.Inner.DeleteDirectory($remotePath)
    }

    [void] MoveFile([string]$SourcePath, [string]$DestPath) {
        $sourcePath = $this.NormalizeRemotePath($SourcePath)
        $destPath = $this.NormalizeRemotePath($DestPath)
        $this.Inner.RenameFile($sourcePath, $destPath)
    }

    [bool] TestPath([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        return $this.Inner.Exists($remotePath)
    }
}
