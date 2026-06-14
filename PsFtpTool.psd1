# =============================================================================
# PsFtpTool モジュールマニフェスト（Module Manifest）
# =============================================================================
# PowerShell がモジュールを読み込むときの「名簿」です。
# - RootModule … 実体となる .psm1 ファイル（このファイルと同じフォルダに置く）
# - FunctionsToExport … 外部スクリプトから使える関数の一覧
#
# 運用者が通常触るのは config と commands です。
# このファイルと PsFtpTool.psm1 はパッケージ配布時にそのまま同梱してください。
# =============================================================================

@{
    # モジュール本体（PsFtpTool.psm1 はこの psd1 と同じ階層に配置）
    RootModule        = 'PsFtpTool.psm1'
    ModuleVersion     = '0.9.0'
    GUID              = 'a3f8c2e1-9b4d-4f6a-8c7e-1d2e3f4a5b6c'
    Author            = 'Kaboss'
    Description       = 'PowerShell FTP tool (config + command files). Recommended: Windows PowerShell 5.x. Also runs on PowerShell 7.x.'
    PowerShellVersion = '5.1'   # 最低要件（5.1 以上。7.x も可）

    # 外部に公開する関数（Private\ 配下の関数は含めない）
    FunctionsToExport = @(
        # --- 接続・セッション ---
        'Connect-FtpSession'    # ホスト名・認証を直接指定して接続
        'Connect-FtpProfile'    # JSON プロファイルから接続
        'Disconnect-FtpSession' # 接続を閉じる
        'Get-FtpSessionName'    # コマンドファイル実行中のアクティブセッション名

        # --- 設定 ---
        'Get-FtpConfig'         # JSON 設定の読み込み

        # --- FTP 操作（コマンドファイルや独自スクリプトから利用可）---
        'Get-FtpChildItem'      # リモート一覧
        'Get-FtpFile'           # ダウンロード
        'Send-FtpFile'          # アップロード
        'Move-FtpItem'          # リモート移動
        'Remove-FtpItem'        # リモート削除
        'Test-FtpPath'          # パス存在確認

        # --- 実行オーケストレーション ---
        'Invoke-FtpCommand'     # config + コマンドファイルを一括実行（PsFtpTool.ps1 から呼ばれる）
        'Get-FtpExitCode'       # 終了コード取得（0 / 1 / -1）
    )

    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
