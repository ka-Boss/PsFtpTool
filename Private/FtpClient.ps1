#Requires -Version 5.1

class FtpClient {
    [string]   $HostName
    [int]      $Port
    [string]   $UserName
    [string]   $Password
    [bool]     $Passive
    [string]   $CurrentDirectory = '/'
    [System.Net.Sockets.TcpClient] $ControlClient
    [System.IO.StreamReader]       $Reader
    [System.IO.StreamWriter]       $Writer

    FtpClient([string]$HostName, [int]$Port, [string]$UserName, [string]$Password, [bool]$Passive) {
        $this.HostName = $HostName
        $this.Port     = $Port
        $this.UserName = $UserName
        $this.Password = $Password
        $this.Passive  = $Passive
    }

    [void] Connect() {
        $this.ControlClient = [System.Net.Sockets.TcpClient]::new($this.HostName, $this.Port)
        $stream = $this.ControlClient.GetStream()
        $encoding = [System.Text.Encoding]::ASCII

        $this.Reader = [System.IO.StreamReader]::new($stream, $encoding)
        $this.Writer = [System.IO.StreamWriter]::new($stream, $encoding) 
        $this.Writer.AutoFlush = $true

        $this.ReadResponse() | Out-Null
        $this.SendCommand('USER', $this.UserName) | Out-Null
        $this.SendCommand('PASS', $this.Password) | Out-Null
        $this.SendCommand('TYPE', 'I') | Out-Null
    }

    [void] Disconnect() {
        if ($this.Writer) {
            try { $this.SendCommand('QUIT') | Out-Null } catch {}
        }

        if ($this.Reader) { $this.Reader.Dispose() }
        if ($this.Writer) { $this.Writer.Dispose() }
        if ($this.ControlClient) { $this.ControlClient.Close() }

        $this.Reader = $null
        $this.Writer = $null
        $this.ControlClient = $null
    }

    [string] ReadResponse() {
        $lines = [System.Collections.Generic.List[string]]::new()

        do {
            $line = $this.Reader.ReadLine()
            if ($null -eq $line) {
                throw 'FTP connection closed unexpectedly.'
            }
            $lines.Add($line)
        } while ($line.Length -ge 4 -and $line[3] -eq '-')

        $last = $lines[$lines.Count - 1]
        if ($last.Length -lt 3 -or [int]$last.Substring(0, 3) -ge 400) {
            throw "FTP error: $($lines -join ' | ')"
        }

        return ($lines -join "`n")
    }

    [string] SendCommand([string]$Command, [string]$Argument) {
        if ($Argument) {
            $this.Writer.WriteLine("$Command $Argument")
        }
        else {
            $this.Writer.WriteLine($Command)
        }

        return $this.ReadResponse()
    }

    [string] NormalizeRemotePath([string]$Path) {
        if ([string]::IsNullOrWhiteSpace($Path) -or $Path -eq '/') {
            return $this.CurrentDirectory
        }

        if ($Path.StartsWith('/')) {
            return $Path
        }

        $base = $this.CurrentDirectory.TrimEnd('/')
        return "$base/$Path"
    }

    [string] GetParentPath([string]$Path) {
        $normalized = $Path.TrimEnd('/')
        $index = $normalized.LastIndexOf('/')
        if ($index -le 0) { return '/' }
        return $normalized.Substring(0, $index)
    }

    [string] GetLeafName([string]$Path) {
        return (Split-Path -Leaf $Path.TrimEnd('/'))
    }

    [System.Net.Sockets.TcpClient] OpenDataConnection([string]$Command, [string]$Argument) {
        if ($this.Passive) {
            $response = $this.SendCommand('PASV')
            if ($response -notmatch '\((?<Host>\d+,\d+,\d+,\d+),(?<PortHigh>\d+),(?<PortLow>\d+)\)') {
                throw "Failed to parse PASV response: $response"
            }

            $dataHost = ($Matches.Host -replace ',', '.')
            $dataPort = ([int]$Matches.PortHigh * 256) + [int]$Matches.PortLow
            $dataClient = [System.Net.Sockets.TcpClient]::new($dataHost, $dataPort)
        }
        else {
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
            $listener.Start()
            $endpoint = $listener.LocalEndpoint

            $hostAddress = ($this.ControlClient.Client.LocalEndPoint.Address.GetAddressBytes() -join ',')
            $listenerPort = $endpoint.Port
            $portHigh = [math]::Floor($listenerPort / 256)
            $portLow  = $listenerPort % 256
            $this.SendCommand('PORT', "$hostAddress,$portHigh,$portLow") | Out-Null

            $this.SendCommand($Command, $Argument) | Out-Null
            $dataClient = $listener.AcceptTcpClient()
            $listener.Stop()
            return $dataClient
        }

        $this.SendCommand($Command, $Argument) | Out-Null
        return $dataClient
    }

    [string[]] GetLines([string]$Command, [string]$Argument) {
        $dataClient = $this.OpenDataConnection($Command, $Argument)
        $responseText = ''

        try {
            $dataReader = [System.IO.StreamReader]::new(
                $dataClient.GetStream(),
                [System.Text.Encoding]::ASCII
            )
            $responseText = $dataReader.ReadToEnd()
            $dataReader.Close()
        }
        finally {
            $dataClient.Close()
        }

        return $responseText -split "`r?`n" | Where-Object { $_ -ne '' }
    }

    [string] GetWorkingDirectory() {
        $response = $this.SendCommand('PWD')
        if ($response -match '"(?<Path>.*?)"') {
            $this.CurrentDirectory = $Matches.Path
        }
        return $this.CurrentDirectory
    }

    [void] SetWorkingDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $this.SendCommand('CWD', $remotePath) | Out-Null
        $this.CurrentDirectory = $remotePath
    }

    [object[]] ListDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $original = $this.CurrentDirectory
        $dirLines = @()

        try {
            $this.SetWorkingDirectory($remotePath)
            $dirLines = $this.GetLines('LIST')
        }
        finally {
            if ($original -ne $this.CurrentDirectory) {
                $this.SetWorkingDirectory($original)
            }
        }

        $dirItems = foreach ($entry in $dirLines) {
            ConvertFrom-FtpListLine -Line $entry
        }

        return @($dirItems | Where-Object { $_ })
    }

    [void] DownloadFile([string]$RemotePath, [string]$LocalPath) {
        $remotePath = $this.NormalizeRemotePath($RemotePath)
        $dataClient = $this.OpenDataConnection('RETR', $remotePath)

        try {
            $input = $dataClient.GetStream()
            $output = [System.IO.File]::Open($LocalPath, [System.IO.FileMode]::Create)
            try {
                $input.CopyTo($output)
            }
            finally {
                $output.Close()
                $input.Close()
            }
        }
        finally {
            $dataClient.Close()
        }
    }

    [void] UploadFile([string]$LocalPath, [string]$RemotePath) {
        $remotePath = $this.NormalizeRemotePath($RemotePath)
        $dataClient = $this.OpenDataConnection('STOR', $remotePath)

        try {
            $output = $dataClient.GetStream()
            $input = [System.IO.File]::OpenRead($LocalPath)
            try {
                $input.CopyTo($output)
            }
            finally {
                $input.Close()
                $output.Close()
            }
        }
        finally {
            $dataClient.Close()
        }
    }

    [void] DeleteFile([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $this.SendCommand('DELE', $remotePath) | Out-Null
    }

    [void] RemoveDirectory([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $this.SendCommand('RMD', $remotePath) | Out-Null
    }

    [void] MoveFile([string]$SourcePath, [string]$DestPath) {
        $sourcePath = $this.NormalizeRemotePath($SourcePath)
        $destPath = $this.NormalizeRemotePath($DestPath)
        $this.SendCommand('RNFR', $sourcePath) | Out-Null
        $this.SendCommand('RNTO', $destPath) | Out-Null
    }

    [bool] TestPath([string]$Path) {
        $remotePath = $this.NormalizeRemotePath($Path)
        $parent = $this.GetParentPath($remotePath)
        $leaf = $this.GetLeafName($remotePath)

        try {
            $foundItems = $this.ListDirectory($parent)
            return [bool]($foundItems | Where-Object { $_.Name -eq $leaf })
        }
        catch {
            return $false
        }
    }
}

function ConvertFrom-FtpListLine {
    param([string]$Line)

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return $null
    }

    if ($Line -match '^(?<Type>[d-])(?<Perm>\S+)\s+\d+\s+\S+\s+\S+\s+(?<Size>\d+)\s+(?<Date>\S+\s+\S+\s+\S+)\s+(?<Name>.+)$') {
        return [PSCustomObject]@{
            Name         = $Matches.Name.Trim()
            IsDirectory  = $Matches.Type -eq 'd'
            Size         = [long]$Matches.Size
            LastModified = $Matches.Date
            Raw          = $Line
        }
    }

    if ($Line -match '^(?<Date>\d{2}-\d{2}-\d{2}\s+\d{2}:\d{2}(?:AM|PM)?)\s+(?<Size><DIR>|\d+)\s+(?<Name>.+)$') {
        return [PSCustomObject]@{
            Name         = $Matches.Name.Trim()
            IsDirectory  = $Matches.Size -eq '<DIR>'
            Size         = if ($Matches.Size -eq '<DIR>') { 0 } else { [long]$Matches.Size }
            LastModified = $Matches.Date
            Raw          = $Line
        }
    }

    return [PSCustomObject]@{
        Name         = $Line.Trim()
        IsDirectory  = $false
        Size         = $null
        LastModified = $null
        Raw          = $Line
    }
}
