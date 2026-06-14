# PsFtpTool — PowerShell FTP Tool

config とコマンドファイルでファイル転送を自動化する、PowerShell 製の FTP ツールです。  
FTP / FTPS / SFTP（パスワード・鍵認証）に対応しています。

**Version 0.9.0** · **Kaboss** · [MIT License](LICENSE)

| 項目 | 内容 |
|------|------|
| 推奨 | Windows PowerShell 5.x |
| 対応 | PowerShell 7.x |
| 要件 | PowerShell 5.1 以上 |

## 特徴

- **インストール不要** — フォルダコピーで動作。`PSModulePath` 不要
- **config + commands** — 接続先は JSON、処理は `.ftp` 等で定義
- **コマンド DSL** — `local` / `remote` ブロックでローカルとサーバーを分離
- **`onempty skip`** — 0 件時に同一スクリプト内の後続行をスキップし、終了コード `1` を返す
- **`scripts` 配列** — 複数コマンドファイルを 1 接続で順実行
- **ログ** — 画面 + ファイル。日次 / 実行ごとのファイル名に対応
- **パスワードは環境変数** — config に平文で書かない

## 入手方法

```powershell
git clone https://github.com/ka-Boss/PsFtpTool.git
cd PsFtpTool
```

[Releases](https://github.com/ka-Boss/PsFtpTool/releases) から zip を取得しても利用できます。

## 事前準備

初回実行前に、使うプロトコルに応じて以下を用意してください。

### 共通（すべてのプロトコル）

| 項目 | 内容 |
|------|------|
| 実行環境 | Windows PowerShell 5.1 以上（5.x 推奨、7.x 可） |
| 配布物 | フォルダ一式をそのまま配置（`PsFtpTool.ps1` から相対パスで参照） |
| config | `config\psftptool-config.json` の `host` / `username` / 実行コマンド登録を編集 |
| 認証情報 | パスワードは **環境変数** で渡す（`passwordEnv` / `passphraseEnv`）。config に平文で書かない |
| ローカルフォルダ | コマンドファイルの `local` ブロックで使う取得先・送信元フォルダを作成 |
| ネットワーク | 接続先ホスト・ポートへ到達できること（FW / プロキシの許可） |

タスクスケジューラやバッチから実行する場合も、**実行前に環境変数を設定**してください。

```powershell
# 例: 実行前に環境変数を設定
$env:PSFTPTOOL_FTP_PASSWORD = 'your-password'
.\PsFtpTool.ps1 -CommandName my-job
```

### プロトコル別

| プロトコル | 標準機能のみで動作 | 追加の事前準備 |
|-----------|-------------------|----------------|
| **FTP** | はい | 特になし（追加 DLL 不要） |
| **FTPS** | はい | 特になし（追加 DLL 不要）。TLS 設定と証明書の確認（下記） |
| **SFTP** | **いいえ** | `Private\lib\` の DLL が必須。認証方式に応じた準備（下記） |

#### FTP

- `passwordEnv` で指定した環境変数にパスワードを設定
- パッシブモード（`passive: true`）の場合、データ用ポートの FW 開放が必要なことがある

#### FTPS

- `passwordEnv` で指定した環境変数にパスワードを設定
- `tls.mode` をサーバー仕様に合わせる（`explicit` = ポート 21、`implicit` = ポート 990）
- 自己署名証明書などで接続エラーになる場合は `tls.validateCertificate: false` を検討

#### SFTP

PowerShell / .NET 標準だけでは SFTP に接続できないため、**同梱 DLL が必要**です。  
`Private\lib\` を削除・欠落させないでください（zip / git から取得した一式をそのまま使う）。

```
Private/lib/
  Renci.SshNet.dll
  BouncyCastle.Cryptography.dll
  Microsoft.Bcl.AsyncInterfaces.dll
  System.Formats.Asn1.dll
```

再配布する場合は [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) も同梱してください（MIT ライセンスの著作権表示義務）。

**パスワード認証**（`auth.type: password`）

- `passwordEnv` で指定した環境変数にパスワードを設定

**秘密鍵認証**（`auth.type: privateKey`）

- `keyPath` に OpenSSH 形式の秘密鍵（`.pem` 等）を配置し、実行ユーザーから読み取れるパスを指定
- 鍵にパスフレーズがある場合は `passphraseEnv` で環境変数を設定（不要なら省略可）

```powershell
# SFTP パスワード認証の例
$env:PSFTPTOOL_SFTP_PASSWORD = 'your-password'
.\PsFtpTool.ps1 -CommandName sample-sftp-password

# SFTP 秘密鍵認証の例
$env:PSFTPTOOL_KEY_PASSPHRASE = 'key-passphrase'   # パスフレーズなしの鍵なら不要
.\PsFtpTool.ps1 -CommandName sample-sftp-key
```

## クイックスタート

```powershell
# 1. config\psftptool-config.json の host / username を編集
# 2. パスワードを環境変数で設定
$env:PSFTPTOOL_FTP_PASSWORD = 'your-password'

# 3. 実行
.\PsFtpTool.ps1 -CommandName sample-ftp
```

## フォルダ構成

```
PsFtpTool/
  PsFtpTool.ps1              # 実行入口
  PsFtpTool.psd1 / .psm1     # モジュール本体（編集不要）
  Private/
    lib/                     # SFTP 用 DLL（削除しない）
  config/
    psftptool-config.json    # 本番用設定（編集する）
    example/                 # 設定の参考
  commands/
    *.ftp                    # 本番コマンド（ここに置く）
    example/                 # コマンドの参考
  logs/                      # 実行時ログ（自動生成）
```

| 編集する | 編集しない |
|----------|--------------|
| `config\psftptool-config.json` | `PsFtpTool.ps1` / `.psm1` / `Private\` |
| `commands\*.ftp` 等 | `config\example\` / `commands\example\` |

## 設計

| 役割 | 場所 |
|------|------|
| 接続先・実行コマンド登録 | `config\psftptool-config.json` |
| FTP 操作の定義 | `commands\*.ftp`（`.ftps` / `.sftp`） |
| 実行 | `.\PsFtpTool.ps1 -CommandName <名前>` |

現場で直すのは **config と commands** だけです。

## コマンドファイル

拡張子でプロトコルを表します（FTP / FTPS / SFTP 対応）。

| 拡張子 | プロトコル |
|--------|------------|
| `.ftp` | FTP（平文） |
| `.ftps` | FTPS（TLS） |
| `.sftp` | SFTP（SSH） |

```
local
cd ./get

remote
cd /inbox
get *.txt onempty skip
move *.txt /BK
```

| コマンド | 説明 |
|----------|------|
| `cd` | フォルダ移動（`local` / `remote` ブロック内） |
| `ls` | 一覧 |
| `get` / `put` | ダウンロード / アップロード |
| `move` / `mv` | リモート移動 |
| `rm` | リモート削除 |

`*.txt` などのワイルドカードが使えます。`onempty` はコマンド行の末尾、または単独行で指定します。

| 指定 | 0 件時の動作 | 終了コード |
|------|-------------|-----------|
| `onempty skip` | 同一スクリプト内の残り行をスキップ | `1` |
| `onempty error` | エラー終了 | `-1` |
| `onempty continue` | ログを出して続行 | `0` |

例: `get *.txt onempty skip`

## config

### profiles（接続先）

プロファイル名は環境ごとに分けます（例: `ftp-dev` / `ftp-stg` / `ftp-prod`）。  
同梱サンプルは `*-sample` です。書き方の参考は `config\example\` を見てください。

パスワードは `passwordEnv` で環境変数を指定します。

```json
"ftp-dev": {
  "protocol": "ftp",
  "host": "ftp.example.com",
  "username": "myuser",
  "passive": true,
  "passwordEnv": "PSFTPTOOL_FTP_PASSWORD"
}
```

```json
"ftps-dev": {
  "protocol": "ftps",
  "host": "ftps.example.com",
  "username": "ftpsuser",
  "passive": true,
  "passwordEnv": "PSFTPTOOL_FTPS_PASSWORD",
  "tls": {
    "mode": "explicit",
    "validateCertificate": true
  }
}
```

```json
"sftp-password-dev": {
  "protocol": "sftp",
  "host": "sftp.example.com",
  "username": "sftpuser",
  "passwordEnv": "PSFTPTOOL_SFTP_PASSWORD",
  "auth": {
    "type": "password"
  }
}
```

```json
"sftp-key-dev": {
  "protocol": "sftp",
  "host": "sftp.example.com",
  "username": "deploy",
  "auth": {
    "type": "privateKey",
    "keyPath": "C:/keys/deploy.pem",
    "passphraseEnv": "PSFTPTOOL_KEY_PASSPHRASE"
  }
}
```

FTPS の `tls.mode` は `explicit`（既定）または `implicit`（ポート 990）。  
SFTP の `auth.type` は `password` または `privateKey` です。

### commands（実行コマンド）

**1 件でも `scripts` 配列**で書くことを推奨します。

```json
"my-job": {
  "profile": "ftp-dev",
  "scripts": [
    "commands/fetch.ftp",
    "commands/archive.ftp"
  ]
}
```

### logging（ログ）

```json
"logging": {
  "directory": "logs",
  "pattern": "day",
  "prefix": "psftptool"
}
```

| pattern | ファイル例 |
|---------|------------|
| `none` | `psftptool.log` |
| `day` | `psftptool_20260614.log` |
| `daytime` | `psftptool_20260614103000123.log` |

`directory` は相対パスまたは絶対パス（例: `D:/logs/PsFtpTool`）です。

## 戻り値（終了コード）

`PsFtpTool.ps1` は処理結果を **整数の終了コード** で返します。バッチやタスクスケジューラからは `$LASTEXITCODE` で参照します。

```powershell
.\PsFtpTool.ps1 -CommandName my-job
Write-Host "exit code = $LASTEXITCODE"
```

モジュールから直接呼ぶ場合は、`Invoke-FtpCommand` の戻り値（または `Get-FtpExitCode`）が同じ意味です。

```powershell
Import-Module .\PsFtpTool.psd1 -Force
$code = Invoke-FtpCommand -CommandName my-job
# $code と Get-FtpExitCode は同じ
```

### 終了コード一覧

| コード | 意味 | 典型例 |
|--------|------|--------|
| `0` | 正常終了 | ファイル取得・送信成功、または `onempty continue` で 0 件 |
| `1` | 対象なし（正常系の空振り） | `get *.txt onempty skip` でマッチ 0 件 |
| `-1` | エラー | 接続失敗、認証失敗、コマンド失敗、`onempty error` |

エラー（`-1`）がある場合は、対象なし（`1`）より **`-1` が優先**されます。

### `scripts` 配列との関係

| 終了コード | 同一実行コマンド内の後続 `.ftp` 等 | 呼び出し元での想定 |
|-----------|-------------------------------|-------------------|
| `0` | 次のスクリプトを実行 | 後続処理（取り込みなど）を実行 |
| `1` | **次のスクリプトを実行**（`1` では打ち切らない） | 後続処理をスキップ |
| `-1` | **次のスクリプトは実行しない** | 異常終了として扱う |

`onempty skip` が同一ファイル内で発動した場合は、そのファイルの **残り行だけ** がスキップされます。

### バッチ連携の例

| コード | 後続処理（取り込みなど） |
|--------|--------------------------|
| `0` | 実行する |
| `1` | スキップ |
| `-1` | 停止 |

```powershell
.\PsFtpTool.ps1 -CommandName my-job

switch ($LASTEXITCODE) {
    0 { .\import.ps1 }
    1 { }   # 0 件 → 取り込みしない
    default { exit $LASTEXITCODE }
}
```

FTP 処理と取り込みは別スクリプトに分け、呼び出し元で `$LASTEXITCODE` を見て制御します。

## 制限事項

- `move` / `mv` はリモート上の移動（FTP/FTPS は RNFR/RNTO、SFTP は rename）
- FTPS の暗黙 TLS（implicit）は `tls.mode: implicit` とポート 990 で指定
- SFTP 秘密鍵は OpenSSH 形式（`.pem` 等）を想定

## 利用ライブラリ

SFTP 接続に [SSH.NET](https://github.com/sshnet/SSH.NET) および依存ライブラリを使用しています。  
事前準備のとおり `Private\lib\` に DLL を同梱しています（インストール不要で使うため）。FTP / FTPS は追加ライブラリ不要です。

同梱ライブラリの著作権・ライセンスは [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) を参照してください。

## ライセンス

PsFtpTool 本体は [MIT License](LICENSE) です（商用・改変・再配布可。著作権表示とライセンス文の保持が条件）。  
利用ライブラリのライセンスは上記 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) に記載しています。
