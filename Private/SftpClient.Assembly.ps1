#Requires -Version 5.1

function Initialize-SshNetAssembly {
    if ($script:SshNetAssemblyLoaded) {
        return
    }

    $libDir = Join-Path $PSScriptRoot 'lib'
    if (-not (Test-Path -LiteralPath $libDir)) {
        throw "SSH.NET library folder not found: $libDir"
    }

    foreach ($dllName in @(
            'BouncyCastle.Cryptography.dll',
            'Microsoft.Bcl.AsyncInterfaces.dll',
            'System.Formats.Asn1.dll',
            'Renci.SshNet.dll'
        )) {
        $dllPath = Join-Path $libDir $dllName
        if (-not (Test-Path -LiteralPath $dllPath)) {
            throw "SSH.NET dependency not found: $dllPath"
        }
        [void][System.Reflection.Assembly]::LoadFrom($dllPath)
    }

    $script:SshNetAssemblyLoaded = $true
}
