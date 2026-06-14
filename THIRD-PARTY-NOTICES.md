# Third-Party Notices

PsFtpTool は SFTP 接続のために、以下のサードパーティ製ライブラリを `Private\lib\` に同梱しています。  
FTP / FTPS は .NET 標準 API のみを使用し、追加ライブラリは不要です。

配布・再配布する場合は、本ファイルと各著作権表示を同梱してください。

## 同梱コンポーネント

| ファイル | パッケージ | バージョン | ライセンス |
|----------|-----------|-----------|-----------|
| `Renci.SshNet.dll` | [SSH.NET](https://www.nuget.org/packages/SSH.NET) | 2024.2.0 | MIT |
| `BouncyCastle.Cryptography.dll` | [BouncyCastle.Cryptography](https://www.nuget.org/packages/BouncyCastle.Cryptography) | 2.4.0 | MIT |
| `Microsoft.Bcl.AsyncInterfaces.dll` | [Microsoft.Bcl.AsyncInterfaces](https://www.nuget.org/packages/Microsoft.Bcl.AsyncInterfaces) | 1.0.0 | MIT |
| `System.Formats.Asn1.dll` | [System.Formats.Asn1](https://www.nuget.org/packages/System.Formats.Asn1) | 8.0.1 | MIT |

## 著作権表示

### SSH.NET

Copyright © Renci 2010-2024  
https://github.com/sshnet/SSH.NET

### BouncyCastle.Cryptography

Copyright (c) 2000-2024 The Legion of the Bouncy Castle Inc.  
https://www.bouncycastle.org/

### Microsoft.Bcl.AsyncInterfaces

Copyright (c) .NET Foundation and Contributors  
https://github.com/dotnet/corefx

### System.Formats.Asn1

Copyright (c) .NET Foundation and Contributors  
https://github.com/dotnet/runtime

---

## MIT License

上記コンポーネントは、いずれも MIT License の下で提供されています。

```
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
