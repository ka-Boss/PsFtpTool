#Requires -Version 5.1
<#
.SYNOPSIS
    PsFtpTool の実行入口スクリプト。

.DESCRIPTION
    運用者がタスクスケジューラやバッチから呼び出す想定のエントリポイントです。
    Windows PowerShell 5.x 推奨。PowerShell 7.x（pwsh）でも同じ手順で実行できます。
    config（JSON）で指定したコマンド名に対応する .ftp 等を実行し、終了コードを返します。

    終了コード:
      0  … 正常（ファイルあり）
      1  … 対象ファイルなし（onempty skip）
     -1  … エラー

    メイン処理（取り込みなど）はこのスクリプトの外で行い、
    $LASTEXITCODE で後続の実行可否を制御してください。

.PARAMETER CommandName
    config の commands セクションに登録した名前。
    省略時は defaultCommand を使用します。

.PARAMETER ConfigPath
    設定ファイルのパス。省略時は config\psftptool-config.json を使用します。

.EXAMPLE
    .\PsFtpTool.ps1

.EXAMPLE
    .\PsFtpTool.ps1 -CommandName sample-ftp
#>
param(
    # config の commands キー（例: "sample-ftp"）
    [string]$CommandName,

    # 既定以外の config を使う場合に指定
    [string]$ConfigPath
)

# このスクリプトと同じフォルダをモジュールルートとする（ポータブル配布の前提）
$moduleRoot = $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'PsFtpTool.psd1') -Force

# 指定された引数だけ Invoke-FtpCommand に渡す
$params = @{}
if ($CommandName) { $params['CommandName'] = $CommandName }
if ($ConfigPath)   { $params['ConfigPath'] = $ConfigPath }

# FTP 実行。戻り値をそのままプロセス終了コードにする
$exitCode = Invoke-FtpCommand @params
exit $exitCode
