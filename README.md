# PsFtpTool — PowerShell FTP Tool

ポータブルな **PowerShell FTP ツール** です。  
**Version 0.9.0** / **Kaboss**

| 項目 | 内容 |
|------|------|
| 推奨 | **Windows PowerShell 5.x**（タスクスケジューラ・既存サーバー向け） |
| 対応 | **PowerShell 7.x** でも動作（`pwsh` から同じように実行可） |
| 要件 | PowerShell 5.1 以上 |

- **config（JSON）** … 接続先などの環境設定・どのコマンドを実行するか
- **commands** … プロトコル別拡張子（`.ftp` / `.ftps` / `.sftp`）でコマンドを書く

## クイックスタート

```powershell
# config\psftptool-config.json の host / username を編集
$env:PSFTPTOOL_FTP_PASSWORD = 'your-password'
.\PsFtpTool.ps1 -CommandName sample-ftp
```

| 場所 | 用途 |
|------|------|
| `config\psftptool-config.json` | **現場で編集する本番用**（PsFtpTool が読み込む） |
| `config\example\` | 設定の書き方の参考（読み込まれない） |
| `commands\` | 本番のコマンドファイル（`.ftp` 等） |
| `commands\example\` | コマンドの書き方の参考（読み込まれない） |

コピー作業は不要です。`psftptool-config.json` を直接編集し、本番コマンドは `commands\` 直下に置きます。

## コマンドファイルの書き方

拡張子でプロトコルがわかります。`local` / `remote` ブロックで **ローカルとサーバーを分けて** 書きます。

| 拡張子 | プロトコル | 例 |
|--------|------------|-----|
| `.ftp` | FTP（平文） | `commands/example/sample-ftp.ftp` |
| `.ftps` | FTPS（TLS） | `commands/example/sample-ftps.ftps` |
| `.sftp` | SFTP | `commands/example/sample-sftp-password.sftp` |

```
# コメント行（# で始まる）

local
cd ./local          # ローカル（自分の PC）のフォルダへ

remote
cd /inbox           # リモート（サーバー）のフォルダへ
get *.txt           # ダウンロード
move *.txt ./bk     # リモート上で移動（mv でも可）
rm *.txt            # リモート上で削除
ls                  # 一覧表示
put *.csv           # アップロード
```

`local` または `remote` だけの行は **モード切替** です。  
その下の `cd` / `get` / `ls` などは、そのモードの操作として解釈されます。

### 運用例

```
local
cd ./get

remote
cd /inbox
get *.txt onempty skip
move *.txt /BK
```

`commands\my-job.ftp` として保存し、config に登録して使います。

```powershell
.\PsFtpTool.ps1 -CommandName my-job
```

### コマンド一覧

| ブロック | コマンド | 説明 | 例 |
|----------|----------|------|-----|
| `local` | `cd <path>` | ローカルフォルダへ移動 | `cd ./files` |
| `remote` | `cd <path>` | リモートフォルダへ移動 | `cd /inbox` |
| `remote` | `ls [path]` | 一覧 | `ls` |
| `remote` | `get <pattern>` | ダウンロード | `get *.txt` |
| `remote` | `put <pattern>` | アップロード | `put *.csv` |
| `remote` | `move` / `mv` | リモート上で移動 | `move *.txt ./bk` |
| `remote` | `rm` | リモート上で削除 | `rm *.txt` |

### ファイルが無いときの制御（`onempty`）

`ls` / `get` / `move` / `rm` で **ファイルが0件** のとき、後続をどうするか指定できます。

| 指定 | 動作 |
|------|------|
| `onempty skip` | 後続 FTP コマンドをスキップし、終了コード `1` |
| `onempty error` | エラーで停止 |
| 省略 | これまで通り続行（メッセージのみ） |

**同じ行に付ける（推奨）**

```
remote
cd /inbox
ls onempty skip
get *.txt
move *.txt /BK
```

`ls` でファイルが0件なら `get` / `move` は実行されません。

**パターン指定で判定（`*.txt` だけ見たい場合）**

```
remote
cd /inbox
get *.txt onempty skip
move *.txt /BK
```

**前のコマンドのあとに別行で書く**

```
remote
cd /inbox
ls
onempty skip
get *.txt
```

`*.txt` のようなワイルドカードが使えます。

### WinSCP との対応

| WinSCP | PsFtpTool |
|--------|------|
| `lcd C:\work\get` | `local` → `cd ./get` |
| `cd /inbox` | `remote` → `cd /inbox` |
| `get *.txt` | `get *.txt`（`remote` ブロック内） |
| `mv *.txt /BK` | `move *.txt /BK` |

旧形式（`remote /inbox` を1行で書く等）も引き続き動きます。

## ログと終了コード

### ログレベル

| レベル | 用途 | 例 |
|--------|------|-----|
| `INFO` | 通常処理 | 接続、ファイル取得、スキップ |
| `WARN` | 警告 | マッチなし、プロトコル不一致 |
| `ERROR` | エラー | 接続失敗、コマンド失敗 |

ログは **画面** と **ファイル** の両方に出力されます。

```json
"logging": {
  "directory": "logs",
  "pattern": "day",
  "prefix": "psftptool"
}
```

| 項目 | 説明 |
|------|------|
| `directory` | ログフォルダ。相対（パッケージルート基準）または **絶対パス**（例: `D:/logs/PsFtpTool`） |
| `pattern` | ファイル名の付け方（下表） |
| `prefix` | ファイル名の接頭辞（既定 `psftptool`） |

| pattern | 出力ファイル例 |
|---------|----------------|
| `none`（`non` も可） | `psftptool.log`（固定・追記） |
| `day` | `psftptool_20260614.log`（日次） |
| `daytime` | `psftptool_20260614103000123.log`（実行ごと） |

旧形式 `"path": "logs/psftptool.log"` も引き続き利用できます（`none` 相当）。

config 内の `_comment` キーは説明用です。PsFtpTool は読み込みません。

### ログ出力例

```
[2026-06-14 10:00:01.123] [INFO] Connected session 'Default' to ftp.example.com:21 (passive=True)
[2026-06-14 10:00:01.456] [INFO] Script line 3: cd /inbox
[2026-06-14 10:00:01.789] [INFO] get: 2 file(s) matching '*.txt'
[2026-06-14 10:00:02.012] [INFO] Downloaded '/inbox/a.txt' -> '.\a.txt' (1024 bytes)
[2026-06-14 10:00:02.100] [INFO] onempty skip: no files found, skipping remaining commands.
[2026-06-14 10:00:02.200] [WARN] get: no files matching '*.txt' in /inbox
[2026-06-14 10:00:02.300] [ERROR] FTP command failed at line 5: ...
```

### 終了コード

| コード | 意味 | 取り込み処理など後続 |
|--------|------|----------------------|
| `0` | 正常（ファイルあり） | 実行する |
| `1` | 対象ファイルなし（`onempty skip`） | **スキップする** |
| `-1` | 異常（ERROR） | 停止する |

```powershell
.\PsFtpTool.ps1 -CommandName my-job
switch ($LASTEXITCODE) {
    0 { .\import.ps1 }      # 取得あり → 取り込み
    1 { }                  # 0件 → 取り込みスキップ
    default { exit $LASTEXITCODE }
}
```

`onempty skip` を使うと、FTP スクリプト内の後続コマンドに加え、**終了コード 1** でバッチ側の取り込みも止められます。

### 複数コマンドファイルを順に実行

`commands` には **`scripts` 配列** で記載します。**1件でも配列**にしておくと、あとからファイルを足すとき分かりやすいです。

```json
"commands": {
  "my-job": {
    "profile": "ftp-stg",
    "scripts": [
      "commands/fetch.ftp"
    ]
  },
  "daily": {
    "profile": "ftp-stg",
    "scripts": [
      "commands/fetch.ftp",
      "commands/archive.ftp"
    ]
  }
}
```

```powershell
.\PsFtpTool.ps1 -CommandName daily
```

| 方法 | 用途 |
|------|------|
| `scripts` 配列 | 実行順の制御（1件でも推奨） |
| `script`（単数） | 旧形式。動作するが非推奨 |
| `PsFtpTool.ps1` を2回 | 接続ごと分けたいとき |
| 1つの `.ftp` にまとめる | 単純な連続処理 |

## プロトコル別サンプル

| コマンド名 | ファイル | プロトコル | 状態 |
|------------|----------|------------|------|
| `sample-ftp` | `commands/example/sample-ftp.ftp` | FTP | **動作可** |
| `sample-ftps` | `commands/example/sample-ftps.ftps` | FTPS | 設定サンプルのみ |
| `sample-sftp-password` | `commands/example/sample-sftp-password.sftp` | SFTP | 設定サンプルのみ |
| `sample-sftp-key` | `commands/example/sample-sftp-key.sftp` | SFTP | 設定サンプルのみ |

```powershell
.\PsFtpTool.ps1 -CommandName sample-ftp
```

### プロファイル名の付け方

| 種類 | 命名例 | どこに書くか |
|------|--------|--------------|
| 同梱サンプル | `ftp-sample`, `ftps-sample` | `psftptool-config.json`（初期状態） |
| 現場の環境 | `ftp-dev`, `ftp-stg`, `ftp-prod` | `psftptool-config.json`（現場で追加） |

サンプルは **用途名（`*-sample`）**、本番運用は **環境名（`*-dev` / `*-stg` / `*-prod`）** で揃えます。  
環境別の書き方は `config\example\psftptool-config.reference.json` を参照してください。

### プロファイル設定の対応表（同梱サンプル）

| プロファイル名 | protocol | 主な設定 |
|----------------|----------|----------|
| `ftp-sample` | `ftp` | `passwordEnv` |
| `ftps-sample` | `ftps` | `passwordEnv` + `tls.mode` |
| `sftp-password-sample` | `sftp` | `passwordEnv` + `auth.type: password` |
| `sftp-key-sample` | `sftp` | `auth.keyPath` + `auth.passphraseEnv` |

詳細は `config\example\` と `commands\example\` を参照してください。

## コマンドの外出し（設計）

| 役割 | 場所 | 編集する内容 |
|------|------|--------------|
| 環境設定 | `config/psftptool-config.json` | 接続先・認証・どの .ftp を実行するか |
| 処理の定義 | `commands/*.{ftp,ftps,sftp}` | コマンドを1行ずつ |
| 実行入口 | `PsFtpTool.ps1` | 編集不要 |

```
config/psftptool-config.json          commands/my-job.ftp
  profiles  ... 接続先            local / remote ブロック
  commands  ... どの .ftp         get / move / ls ...

        \                            /
         PsFtpTool.ps1 / Invoke-FtpCommand
```

## JSON プロファイルの項目

| 項目 | 必須 | 説明 |
|------|------|------|
| `protocol` | 推奨 | `ftp` / `ftps` / `sftp` |
| `host` | ○ | サーバーホスト名 |
| `username` | ○ | ログインユーザー名 |
| `port` | — | 省略時: ftp=21, ftps=21 or 990, sftp=22 |
| `passive` | — | FTP/FTPS のパッシブモード |
| `passwordEnv` | 推奨 | パスワードの環境変数名 |
| `auth.type` | SFTP | `password` または `privateKey` |
| `auth.keyPath` | SFTP鍵 | 秘密鍵ファイルのパス |
| `auth.passphraseEnv` | — | 鍵のパスフレーズ（環境変数） |
| `tls.mode` | FTPS | `explicit` または `implicit` |

## 新しいコマンドの追加

1. `commands/my-job.ftp`（または `.ftps` / `.sftp`）を作成
2. `config/psftptool-config.json` に登録
3. `defaultCommand` を変更（必要なら）

```json
"commands": {
  "my-job": {
    "scripts": [
      "commands/my-job.ftp"
    ],
    "profile": "ftp-dev"
  }
}
```

```
# commands/my-job.ftp
local
cd ./files

remote
cd /inbox
get *.txt
move *.txt ./bk
```

接続・切断は `Invoke-FtpCommand` が自動で行います。

## PowerShell コマンドリファレンス

対話的に操作するとき、または `.ps1` から直接使うときの参照です。  
通常の運用は `.ftp` ファイルだけで足ります。

```powershell
Import-Module .\PsFtpTool.psd1 -Force
```

### 接続・切断

#### `Connect-FtpProfile`

JSON プロファイルで接続します。通常はこちらを使います。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-ProfileName` | — | `defaultProfile` | 接続プロファイル名 |
| `-ConfigPath` | — | `config\psftptool-config.json` | 設定ファイルのパス |
| `-Password` | — | — | パスワード上書き（環境変数より優先） |

```powershell
Connect-FtpProfile
Connect-FtpProfile -ProfileName ftp-sample
```

戻り値: `SessionName`, `HostName`, `Port`, `Passive` を含むオブジェクト。

#### `Connect-FtpSession`

ホスト名・ユーザー名などを直接指定して接続します（JSON を使わない場合）。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-HostName` | ○ | — | サーバーホスト名 |
| `-UserName` | ○ | — | ユーザー名 |
| `-Password` | ○ | — | パスワード（SecureString） |
| `-Port` | — | `21` | ポート番号 |
| `-Passive` | — | `false` | パッシブモード |
| `-SessionName` | — | `Default` | セッション識別名 |

```powershell
$pw = Read-Host 'Password' -AsSecureString
Connect-FtpSession -HostName ftp.example.com -UserName user -Password $pw -Passive
```

#### `Disconnect-FtpSession`

接続を切断します。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-SessionName` | — | `Default` | 切断するセッション名 |

```powershell
Disconnect-FtpSession
Disconnect-FtpSession -SessionName Staging
```

---

### ファイル・ディレクトリ操作

いずれも **接続後** に使用します。`-SessionName` で複数接続を区別できます。

#### `Get-FtpChildItem`

リモートディレクトリの一覧を取得します。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-SessionName` | — | `Default` | セッション名 |
| `-Path` | — | `/` | リモートフォルダパス |

```powershell
Get-FtpChildItem -Path '/inbox'
Get-FtpChildItem -Path '/inbox' | Where-Object { $_.Name -like '*.txt' }
```

戻り値の各項目:

| プロパティ | 説明 |
|------------|------|
| `Name` | ファイル / フォルダ名 |
| `IsDirectory` | ディレクトリなら `$true` |
| `Size` | ファイルサイズ（バイト） |
| `LastModified` | 更新日時（サーバー表記） |
| `Raw` | LIST コマンドの生テキスト |

#### `Get-FtpFile`

リモートファイルをローカルへダウンロードします。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-RemotePath` | ○ | — | リモートファイルパス |
| `-LocalPath` | ○ | — | ローカル保存先 |
| `-Force` | — | `false` | 既存ファイルを上書き |
| `-SessionName` | — | `Default` | セッション名 |

```powershell
Get-FtpFile -RemotePath '/inbox/data.txt' -LocalPath '.\data.txt'
Get-FtpFile -RemotePath '/inbox/data.txt' -LocalPath '.\data.txt' -Force
```

ローカルの親フォルダがなければ自動作成されます。

#### `Send-FtpFile`

ローカルファイルをリモートへアップロードします。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-LocalPath` | ○ | — | ローカルファイルパス |
| `-RemotePath` | ○ | — | リモート保存先パス |
| `-SessionName` | — | `Default` | セッション名 |

```powershell
Send-FtpFile -LocalPath '.\report.csv' -RemotePath '/upload/report.csv'
```

#### `Remove-FtpItem`

リモートのファイルまたはディレクトリを削除します。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-Path` | ○ | — | 削除対象のリモートパス |
| `-Recurse` | — | `false` | ディレクトリを中身ごと削除 |
| `-SessionName` | — | `Default` | セッション名 |

```powershell
Remove-FtpItem -Path '/inbox/old.txt'
Remove-FtpItem -Path '/temp' -Recurse
```

#### `Test-FtpPath`

リモートパスが存在するか確認します（`$true` / `$false`）。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-Path` | — | `/` | 確認するリモートパス |
| `-SessionName` | — | `Default` | セッション名 |

```powershell
if (Test-FtpPath -Path '/BK') { 'backup folder exists' }
```

---

### 設定・コマンド実行

#### `Get-FtpConfig`

JSON 設定ファイルの内容を読み込みます。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-Path` | — | `config\psftptool-config.json` | 設定ファイルのパス |

```powershell
$config = Get-FtpConfig
$config.Profiles.Keys          # プロファイル名一覧
$config.Commands.Keys          # コマンド名一覧
$config.DefaultCommand         # 既定コマンド
```

#### `Invoke-FtpCommand`

config で定義した `commands\*.ftp` を実行します。接続と切断を自動で行います。

| パラメータ | 必須 | 既定値 | 説明 |
|------------|------|--------|------|
| `-CommandName` | — | `defaultCommand` | 実行するコマンド名 |
| `-ConfigPath` | — | `config\psftptool-config.json` | 設定ファイルのパス |
| `-Password` | — | — | パスワード上書き |

```powershell
Invoke-FtpCommand
Invoke-FtpCommand -CommandName sample-ftp
```

#### `PsFtpTool.ps1`（スクリプト入口）

`Invoke-FtpCommand` のラッパーです。編集不要でそのまま実行できます。

```powershell
.\PsFtpTool.ps1
.\PsFtpTool.ps1 -CommandName sample-ftp
.\PsFtpTool.ps1 -CommandName sample-ftp -ConfigPath .\config\psftptool-config.json
```

---

### 典型的な使い方

**JSON 経由（推奨）**

```powershell
.\PsFtpTool.ps1 -CommandName sample-ftp
```

**対話的に操作**

```powershell
Import-Module .\PsFtpTool.psd1 -Force
Connect-FtpProfile -ProfileName ftp-sample

Get-FtpChildItem -Path '/'
Get-FtpFile -RemotePath '/inbox/a.txt' -LocalPath '.\a.txt'
Send-FtpFile -LocalPath '.\b.txt' -RemotePath '/upload/b.txt'

Disconnect-FtpSession
```

**コマンドファイル**

```
# commands/my-job.ftp
local
cd ./files

remote
cd /inbox
get *.txt
move *.txt ./bk
```

---

### 標準 FTP コマンドとの対応

| .ftp コマンド | FTP プロトコル |
|---------------|----------------|
| `remote` / `cd /path` | `CWD` |
| `ls` | `LIST` |
| `get` | `RETR` |
| `put` | `STOR` |
| `mv` | `RNFR` / `RNTO` |
| `rm` | `DELE` |

| PowerShell コマンド | FTP プロトコル |
|---------------------|----------------|
| `Connect-FtpSession` | `USER` / `PASS` |
| `Get-FtpChildItem` | `CWD` + `LIST` |
| `Get-FtpFile` | `RETR` |
| `Send-FtpFile` | `STOR` |
| `Move-FtpItem` | `RNFR` / `RNTO` |
| `Remove-FtpItem`（ファイル） | `DELE` |
| `Disconnect-FtpSession` | `QUIT` |

## ファイル構成

```
PsFtpTool/
  PsFtpTool.ps1
  config/
    psftptool-config.json          # 本番用（編集する）
    example/
      psftptool-config.reference.json
  commands/
    my-job.ftp                # 本番コマンド（ここに置く）
    example/
      sample-ftp.ftp          # 参考サンプル
      sample-ftps.ftps
      sample-sftp-password.sftp
      sample-sftp-key.sftp
  Private/
    FtpClient.ps1
    ConfigLoader.ps1
    FtpScript.ps1
    Logger.ps1
  logs/
    psftptool.log
  PsFtpTool.psm1
  PsFtpTool.psd1
  .gitignore
  .github/
    workflows/
      ci.yml
```

## GitHub

リポジトリ: **https://github.com/ka-Boss/PsFtpTool**

リポジトリは GitHub 連携を想定しています。push 時に **Windows PowerShell 5.1 / PowerShell 7** でモジュール読込を検証する CI を同梱しています（`.github/workflows/ci.yml`）。

### 初回セットアップ

```powershell
cd D:\DEV\Code\sample\PsFtpTool
git add .
git commit -m "Initial commit: PsFtpTool v0.9.0"
```

GitHub で空リポジトリを作成したあと:

```powershell
git branch -M main
git remote add origin https://github.com/ka-Boss/PsFtpTool.git
git push -u origin main
```

### リリース

バージョンは `PsFtpTool.psd1` の `ModuleVersion` と README 冒頭で揃えます。公開時は Git タグを付けます。

```powershell
git tag v0.9.0
git push origin v0.9.0
```

GitHub の **Releases** から `v0.9.0` タグでリリースを作成し、フォルダを zip で添付すると配布しやすいです。

## 制限事項

- **接続が動くのは FTP（平文）のみ** です
- FTPS / SFTP は設定とコマンドのサンプルを同梱（接続実装は今後）
- `mv` はサーバー内移動（RNFR/RNTO）です
- 現場運用は **PowerShell 5.x 推奨**。PowerShell 7.x でも同じ手順で実行できます
