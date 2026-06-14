#Requires -Version 5.1

function New-FtpsCertificateValidator {
    param([bool]$ValidateCertificate)

    return [System.Net.Security.RemoteCertificateValidationCallback] {
        param($sender, $certificate, $chain, $sslPolicyErrors)

        if (-not $ValidateCertificate) {
            return $true
        }

        return ($sslPolicyErrors -eq [System.Net.Security.SslPolicyErrors]::None)
    }
}

class FtpsClient {
    [string]   $HostName
    [int]      $Port
    [string]   $UserName
    [string]   $Password
    [bool]     $Passive
    [string]   $TlsMode
    [bool]     $ValidateCertificate
    [bool]     $ProtectDataChannel
    [string]   $CurrentDirectory = '/'
    [System.Net.Sockets.TcpClient] $ControlClient
    [System.IO.Stream]             $ControlStream
    [System.Net.Security.SslStream] $ControlSslStream
    [System.IO.StreamReader]       $Reader
    [System.IO.StreamWriter]       $Writer

    FtpsClient(
        [string]$HostName,
        [int]$Port,
        [string]$UserName,
        [string]$Password,
        [bool]$Passive,
        [string]$TlsMode,
        [bool]$ValidateCertificate
    ) {
        $this.HostName = $HostName
        $this.Port = $Port
        $this.UserName = $UserName
        $this.Password = $Password
        $this.Passive = $Passive
        $this.TlsMode = $TlsMode.ToLowerInvariant()
        $this.ValidateCertificate = $ValidateCertificate
        $this.ProtectDataChannel = $false
    }

    [void] Connect() {
        $this.ControlClient = [System.Net.Sockets.TcpClient]::new($this.HostName, $this.Port)
        $this.ControlStream = $this.ControlClient.GetStream()

        if ($this.TlsMode -eq 'implicit') {
            $this.EnableSslOnStream($this.ControlStream, $true)
            $this.ReadResponse() | Out-Null
        }
        else {
            $this.InitializePlainReaders()
            $this.ReadResponse() | Out-Null
            $this.SendCommand('AUTH', 'TLS') | Out-Null
            $this.EnableSslOnStream($this.ControlStream, $true)
        }

        $this.SendCommand('USER', $this.UserName) | Out-Null
        $this.SendCommand('PASS', $this.Password) | Out-Null
        $this.SendCommand('PBSZ', '0') | Out-Null
        $this.SendCommand('PROT', 'P') | Out-Null
        $this.ProtectDataChannel = $true
        $this.SendCommand('TYPE', 'I') | Out-Null
    }

    [void] InitializePlainReaders() {
        $encoding = [System.Text.Encoding]::ASCII
        $this.Reader = [System.IO.StreamReader]::new($this.ControlStream, $encoding)
        $this.Writer = [System.IO.StreamWriter]::new($this.ControlStream, $encoding)
        $this.Writer.AutoFlush = $true
    }

    [void] EnableSslOnStream([System.IO.Stream]$Stream, [bool]$LeaveInnerOpen) {
        if ($this.Reader) { $this.Reader.Dispose(); $this.Reader = $null }
        if ($this.Writer) { $this.Writer.Dispose(); $this.Writer = $null }
        if ($this.ControlSslStream) { $this.ControlSslStream.Dispose(); $this.ControlSslStream = $null }

        $validator = New-FtpsCertificateValidator -ValidateCertificate $this.ValidateCertificate
        $this.ControlSslStream = [System.Net.Security.SslStream]::new($Stream, $LeaveInnerOpen, $validator)
        $this.ControlSslStream.AuthenticateAsClient($this.HostName)

        $encoding = [System.Text.Encoding]::ASCII
        $this.Reader = [System.IO.StreamReader]::new($this.ControlSslStream, $encoding)
        $this.Writer = [System.IO.StreamWriter]::new($this.ControlSslStream, $encoding)
        $this.Writer.AutoFlush = $true
    }

    [void] Disconnect() {
        if ($this.Writer) {
            try { $this.SendCommand('QUIT') | Out-Null } catch {}
        }

        if ($this.Reader) { $this.Reader.Dispose() }
        if ($this.Writer) { $this.Writer.Dispose() }
        if ($this.ControlSslStream) { $this.ControlSslStream.Dispose() }
        if ($this.ControlStream) { $this.ControlStream.Dispose() }
        if ($this.ControlClient) { $this.ControlClient.Close() }

        $this.Reader = $null
        $this.Writer = $null
        $this.ControlSslStream = $null
        $this.ControlStream = $null
        $this.ControlClient = $null
    }

    [string] ReadResponse() {
        $lines = [System.Collections.Generic.List[string]]::new()

        do {
            $line = $this.Reader.ReadLine()
            if ($null -eq $line) {
                throw 'FTPS connection closed unexpectedly.'
            }
            $lines.Add($line)
        } while ($line.Length -ge 4 -and $line[3] -eq '-')

        $last = $lines[$lines.Count - 1]
        if ($last.Length -lt 3 -or [int]$last.Substring(0, 3) -ge 400) {
            throw "FTPS error: $($lines -join ' | ')"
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

    [System.IO.Stream] OpenSslDataStream([System.Net.Sockets.TcpClient]$DataClient) {
        $stream = $DataClient.GetStream()
        if (-not $this.ProtectDataChannel) {
            return $stream
        }

        $validator = New-FtpsCertificateValidator -ValidateCertificate $this.ValidateCertificate
        $sslStream = [System.Net.Security.SslStream]::new($stream, $false, $validator)
        $sslStream.AuthenticateAsClient($this.HostName)
        return $sslStream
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
            $this.SendCommand($Command, $Argument) | Out-Null
            return $dataClient
        }

        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
        $listener.Start()
        $endpoint = $listener.LocalEndpoint

        $hostAddress = ($this.ControlClient.Client.LocalEndPoint.Address.GetAddressBytes() -join ',')
        $listenerPort = $endpoint.Port
        $portHigh = [math]::Floor($listenerPort / 256)
        $portLow = $listenerPort % 256
        $this.SendCommand('PORT', "$hostAddress,$portHigh,$portLow") | Out-Null
        $this.SendCommand($Command, $Argument) | Out-Null
        $dataClient = $listener.AcceptTcpClient()
        $listener.Stop()
        return $dataClient
    }

    [string[]] GetLines([string]$Command, [string]$Argument) {
        $dataClient = $this.OpenDataConnection($Command, $Argument)
        $responseText = ''

        try {
            $dataStream = $this.OpenSslDataStream($dataClient)
            $dataReader = [System.IO.StreamReader]::new($dataStream, [System.Text.Encoding]::ASCII)
            $responseText = $dataReader.ReadToEnd()
            $dataReader.Close()
        }
        finally {
            $dataClient.Close()
        }

        return $responseText -split "`r?`n" | Where-Object { $_ -ne '' }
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
            $input = $this.OpenSslDataStream($dataClient)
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
            $output = $this.OpenSslDataStream($dataClient)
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
