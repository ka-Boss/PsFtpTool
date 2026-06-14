#Requires -Version 5.1

# PsFtpTool command script interpreter.
# Command files: .ftp / .ftps / .sftp

function Test-IsFtpScriptFile {
    param([string]$Path)

    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    return $extension -in @('.ftp', '.ftps', '.sftp')
}

function Get-FtpScriptProtocolFromExtension {
    param([string]$Path)

    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    return $extension.TrimStart('.')
}

function Test-FtpScriptLocalPath {
    param([string]$Path)

    if ($Path -match '^[A-Za-z]:') { return $true }
    if ($Path -match '^\.?\.?[/\\]') { return $true }
    if ($Path -notmatch '^/') { return $true }
    return $false
}

function Resolve-FtpScriptRemotePath {
    param(
        [FtpClient]$Client,
        [string]$Path
    )

    if ($Path.StartsWith('/')) {
        return $Path.TrimEnd('/')
    }

    $base = $Client.CurrentDirectory.TrimEnd('/')
    if ($base -eq '') { $base = '/' }
    $leaf = $Path.TrimStart('./').TrimStart('.\')
    if ($base -eq '/') {
        return "/$leaf"
    }
    return "$base/$leaf"
}

function Set-FtpScriptFileCount {
    param([int]$Count)

    $script:FtpScriptLastFileCount = $Count
}

function Split-FtpScriptOnEmptySuffix {
    param([string]$Line)

    if ($Line -match '^(.+?)\s+onempty\s+(skip|error|continue)\s*$') {
        return @{
            Command = $Matches[1].Trim()
            OnEmpty = $Matches[2]
        }
    }

    return @{
        Command = $Line
        OnEmpty = $null
    }
}

function Invoke-FtpScriptOnEmptyAction {
    param([string]$Action)

    if ([string]::IsNullOrWhiteSpace($Action)) {
        return
    }

    if ($script:FtpScriptLastFileCount -gt 0) {
        return
    }

    switch ($Action) {
        'skip' {
            $script:FtpScriptSkipRemaining = $true
            Set-FtpLogNoWork
            Write-FtpLog -Level INFO -Message 'onempty skip: no files found, skipping remaining commands.'
        }
        'error' {
            Write-FtpLog -Level ERROR -Message 'onempty error: no files found.'
            throw 'onempty error: no files found.'
        }
        'continue' {
            Write-FtpLog -Level INFO -Message 'onempty continue: no files found, continuing.'
        }
    }
}

function Set-FtpScriptLocalDirectory {
    param([string]$Path)

    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $resolved)) {
        New-Item -ItemType Directory -Path $resolved -Force | Out-Null
    }
    Set-Location -LiteralPath $resolved
    Write-FtpLog -Level INFO -Message "Local directory changed to '$resolved'"
}

function Set-FtpScriptRemoteDirectory {
    param(
        [FtpClient]$Client,
        [string]$Path
    )

    if ($Path.StartsWith('/')) {
        $Client.SetWorkingDirectory($Path)
    }
    else {
        $resolved = Resolve-FtpScriptRemotePath -Client $Client -Path $Path
        $Client.SetWorkingDirectory($resolved)
    }

    Write-FtpLog -Level INFO -Message "Remote directory changed to '$($Client.CurrentDirectory)'"
}

function Get-FtpScriptRemoteFiles {
    param(
        [FtpClient]$Client,
        [string]$Pattern = '*'
    )

    $items = $Client.ListDirectory($Client.CurrentDirectory)
    return @($items | Where-Object { -not $_.IsDirectory -and ($_.Name -like $Pattern) })
}

function Get-FtpScriptLocalFiles {
    param([string]$Pattern)

    return @(
        Get-ChildItem -File | Where-Object { $_.Name -like $Pattern }
    )
}

function Invoke-FtpScriptLocalLine {
    param([string]$Line)

    if ($Line -match '^cd\s+(.+)$') {
        Set-FtpScriptLocalDirectory -Path $Matches[1].Trim()
        return
    }

    throw "Unknown local command: $Line"
}

function Invoke-FtpScriptRemoteLine {
    param(
        [FtpClient]$Client,
        [string]$SessionName,
        [string]$Line
    )

    if ($Line -match '^cd\s+(.+)$') {
        Set-FtpScriptRemoteDirectory -Client $Client -Path $Matches[1].Trim()
        return
    }

    if ($Line -match '^ls(?:\s+(.+))?$') {
        $path = if ($Matches[1]) { $Matches[1].Trim() } else { $Client.CurrentDirectory }
        $items = $Client.ListDirectory($path)
        $fileCount = @($items | Where-Object { -not $_.IsDirectory }).Count
        Set-FtpScriptFileCount -Count $fileCount
        Write-FtpLog -Level INFO -Message "Listed '$path' ($fileCount file(s))"
        $items | Format-Table Name, IsDirectory, Size, LastModified -AutoSize
        return
    }

    if ($Line -match '^get\s+(.+)$') {
        $pattern = $Matches[1].Trim()
        $files = Get-FtpScriptRemoteFiles -Client $Client -Pattern $pattern
        Set-FtpScriptFileCount -Count $files.Count

        if (-not $files) {
            Write-FtpLog -Level WARN -Message "get: no files matching '$pattern' in $($Client.CurrentDirectory)"
            return
        }

        Write-FtpLog -Level INFO -Message "get: $($files.Count) file(s) matching '$pattern'"
        foreach ($file in $files) {
            $remotePath = Resolve-FtpScriptRemotePath -Client $Client -Path $file.Name
            Write-FtpLog -Level INFO -Message "get start: $remotePath (remote size=$($file.Size))"
            Get-FtpFile -SessionName $SessionName -RemotePath $remotePath -LocalPath $file.Name -Force
        }
        return
    }

    if ($Line -match '^put\s+(.+)$') {
        $pattern = $Matches[1].Trim()
        $files = Get-FtpScriptLocalFiles -Pattern $pattern
        Set-FtpScriptFileCount -Count $files.Count

        if (-not $files) {
            Write-FtpLog -Level WARN -Message "put: no local files matching '$pattern'"
            return
        }

        Write-FtpLog -Level INFO -Message "put: $($files.Count) file(s) matching '$pattern'"
        foreach ($file in $files) {
            $remotePath = Resolve-FtpScriptRemotePath -Client $Client -Path $file.Name
            Write-FtpLog -Level INFO -Message "put start: $($file.FullName) -> $remotePath"
            Send-FtpFile -SessionName $SessionName -LocalPath $file.FullName -RemotePath $remotePath
        }
        return
    }

    if ($Line -match '^(?:mv|move)\s+(\S+)\s+(.+)$') {
        $pattern = $Matches[1].Trim()
        $dest = $Matches[2].Trim()
        $files = Get-FtpScriptRemoteFiles -Client $Client -Pattern $pattern
        Set-FtpScriptFileCount -Count $files.Count

        if (-not $files) {
            Write-FtpLog -Level WARN -Message "move: no files matching '$pattern' in $($Client.CurrentDirectory)"
            return
        }

        Write-FtpLog -Level INFO -Message "move: $($files.Count) file(s) matching '$pattern' -> '$dest'"
        $destDir = Resolve-FtpScriptRemotePath -Client $Client -Path $dest
        foreach ($file in $files) {
            $sourcePath = Resolve-FtpScriptRemotePath -Client $Client -Path $file.Name
            $destPath = "$destDir/$($file.Name)"
            Write-FtpLog -Level INFO -Message "move start: $sourcePath -> $destPath"
            Move-FtpItem -SessionName $SessionName -Path $sourcePath -Destination $destPath
        }
        return
    }

    if ($Line -match '^(?:rm|del)\s+(.+)$') {
        $pattern = $Matches[1].Trim()
        $files = Get-FtpScriptRemoteFiles -Client $Client -Pattern $pattern
        Set-FtpScriptFileCount -Count $files.Count

        if (-not $files) {
            Write-FtpLog -Level WARN -Message "rm: no files matching '$pattern' in $($Client.CurrentDirectory)"
            return
        }

        Write-FtpLog -Level INFO -Message "rm: $($files.Count) file(s) matching '$pattern'"
        foreach ($file in $files) {
            $remotePath = Resolve-FtpScriptRemotePath -Client $Client -Path $file.Name
            Write-FtpLog -Level INFO -Message "rm start: $remotePath"
            Remove-FtpItem -SessionName $SessionName -Path $remotePath
        }
        return
    }

    throw "Unknown remote command: $Line"
}

function Invoke-FtpScriptLegacyLine {
    param(
        [FtpClient]$Client,
        [string]$SessionName,
        [string]$Line
    )

    if ($Line -match '^lcd\s+(.+)$') {
        Set-FtpScriptLocalDirectory -Path $Matches[1].Trim()
        return
    }

    if ($Line -match '^cd\s+(.+)$') {
        $path = $Matches[1].Trim()
        if (Test-FtpScriptLocalPath $path) {
            Set-FtpScriptLocalDirectory -Path $path
        }
        else {
            Set-FtpScriptRemoteDirectory -Client $Client -Path $path
        }
        return
    }

    if ($Line -match '^(?:remote|rcd)\s+(.+)$') {
        Set-FtpScriptRemoteDirectory -Client $Client -Path $Matches[1].Trim()
        return
    }

    Invoke-FtpScriptRemoteLine -Client $Client -SessionName $SessionName -Line $Line
}

function Invoke-FtpScriptParsedLine {
    param(
        [FtpClient]$Client,
        [string]$SessionName,
        [string]$Context,
        [string]$Line
    )

    $parsed = Split-FtpScriptOnEmptySuffix -Line $line

    if ($Context -eq 'local') {
        Invoke-FtpScriptLocalLine -Line $parsed.Command
    }
    elseif ($Context -eq 'remote') {
        Invoke-FtpScriptRemoteLine -Client $client -SessionName $SessionName -Line $parsed.Command
    }
    else {
        Invoke-FtpScriptLegacyLine -Client $client -SessionName $SessionName -Line $parsed.Command
    }

    Invoke-FtpScriptOnEmptyAction -Action $parsed.OnEmpty
}

function Invoke-FtpScriptFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$SessionName
    )

    $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $resolvedPath)) {
        throw "FTP command file not found: $resolvedPath"
    }

    $originalLocation = Get-Location
    $context = $null
    $script:FtpScriptLastFileCount = 0
    $script:FtpScriptSkipRemaining = $false

    Write-FtpLog -Level INFO -Message "Executing script: $resolvedPath"

    try {
        $lines = Get-Content -LiteralPath $resolvedPath -Encoding UTF8
        $lineNumber = 0

        foreach ($rawLine in $lines) {
            $lineNumber++
            $line = $rawLine.Trim()
            if (-not $line -or $line.StartsWith('#')) {
                continue
            }

            if ($script:FtpScriptSkipRemaining) {
                Write-FtpLog -Level INFO -Message "Skipped line ${lineNumber}: $line"
                continue
            }

            Write-FtpLog -Level INFO -Message "Script line ${lineNumber}: $line"

            try {
                if ($line -match '^local\s*$') {
                    $context = 'local'
                    Write-FtpLog -Level INFO -Message 'Context switched to local'
                    continue
                }

                if ($line -match '^remote\s*$') {
                    $context = 'remote'
                    Write-FtpLog -Level INFO -Message 'Context switched to remote'
                    continue
                }

                if ($line -match '^remote\s+(.+)$') {
                    $context = 'remote'
                    $client = Get-FtpClient -SessionName $SessionName
                    Set-FtpScriptRemoteDirectory -Client $client -Path $Matches[1].Trim()
                    continue
                }

                if ($line -match '^onempty\s+(skip|error|continue)$') {
                    Invoke-FtpScriptOnEmptyAction -Action $Matches[1]
                    continue
                }

                $client = Get-FtpClient -SessionName $SessionName
                Invoke-FtpScriptParsedLine -Client $client -SessionName $SessionName -Context $context -Line $line
            }
            catch {
                Write-FtpLog -Level ERROR -Message "Script line ${lineNumber} failed: $line - $($_.Exception.Message)"
                throw "FTP command failed at line ${lineNumber}: $line`n$($_.Exception.Message)"
            }
        }
    }
    finally {
        Set-Location -Path $originalLocation
    }
}
