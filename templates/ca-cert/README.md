# CA 证书模板（生成 + 装进系统信任库）

给需要「自己签一张 CA、让设备信任它」的模块准备的起手式。八个脚本各自独立，按 Android 版本和浏览器取用，不要全拷。

**先确认该不该用。** 这张 CA 只解决「设备信任」，不解决证书固定（SSL Pinning）。目标 App 自己钉了公钥或走 QUIC/HTTP3 的，装上 CA 一样连不上——那是应用侧校验，系统库管不到。

## 文件清单

| 文件 | 跑在哪 | 干什么 |
|---|---|---|
| `ca-gen.sh` | 电脑或 Termux | 生成自签根 CA，一次产出 `ca.crt`(PEM) / `ca.der` / `ca.key` / `<hash>.0` |
| `ca-install.sh` | 电脑或设备 | 把一张或多张证书规范化、算出系统库文件名、落到目标目录 |
| `certs-to-system.sh` | 模块 `post-fs-data.sh` 阶段 | Android 7–13：系统原库 + 用户证书合并进模块 overlay |
| `certs-to-apex.sh` | 模块 `service.sh` 阶段 | Android 14+：把合并后的库 bind 进 conscrypt APEX 和已运行进程 |
| `chrome-win.ps1` | Windows | 让 Chrome / Edge / Chromium 信任该 CA：默认写 `CACertificates` 策略，不弹窗、不动系统库 |
| `chrome-nss.sh` | Linux | 让 Chrome / Chromium 信任该 CA：写 NSS 共享库（`certutil`） |
| `firefox-policy.ps1` | Windows | 让桌面 Firefox 信任该 CA：写 `policies.json` 的 `Certificates.Install`，不弹窗、不动系统库 |
| `firefox-nss.sh` | Linux / Android | 让 Firefox 信任该 CA：直接写 profile 里的 `cert9.db`（`certutil`），Android 版唯一可行路径 |

## 适用版本

| Android | 证书库真实位置 | 用哪个 |
|---|---|---|
| 7–9 | `/system/etc/security/cacerts` | `certs-to-system.sh` |
| 10–13 | 同上，`/system` 只读，靠面具 magic mount 覆盖 | `certs-to-system.sh` |
| 14+ | `/apex/com.android.conscrypt/cacerts`（APEX 内，magic mount 盖不到） | `certs-to-apex.sh` |
| 16+ | 同上，证书可能走 mainline 模块更新 | 先跑 `certs-to-apex.sh`，再验证清单 |

判断依据不是版本号，是目录存不存在：脚本里一律用 `[ -d /apex/com.android.conscrypt/cacerts ]` 探测，别写死 `ro.build.version.sdk`。

## 三条硬规矩

1. **文件名必须是 `<subject_hash_old>.0`。** 系统不是按内容扫目录，是按哈希文件名找。名字不对，证书放进去了也等于没放。
2. **PEM 不是 DER。** 系统库认 PEM（`-----BEGIN CERTIFICATE-----`）。用户目录 `/data/misc/user/*/cacerts-added/` 里是 DER，必须先转，否则静默失效。
3. **多用户要遍历。** 只拷 `/data/misc/user/0` 的话，分身/工作资料里照样不生效。

## 怎么用

生成（电脑侧，需要 openssl 1.1.1+）：

```sh
sh ca-gen.sh ./out 3650 "My Local CA"
# 输出 out/ca.crt  out/ca.der  out/ca.key  out/<hash>.0
```

装进模块（把 `<hash>.0` 和合并逻辑带进模块）：

1. 模块根建 `system/etc/security/cacerts/`，把 `ca-gen.sh` 产出的 `<hash>.0` 放进去（这一步就够让系统信这张 CA）
2. Android 7–13：`certs-to-system.sh` 拷成模块 `post-fs-data.sh`（或在该文件里 `.` 引入），它会把系统原库和用户证书一起并进 overlay
3. Android 14+：`certs-to-apex.sh` 拷成模块 `service.sh`，它等 `sys.boot_completed` 再注入
4. 装完重启，再验证：

```sh
# 名字与内容是否一致
openssl x509 -in /system/etc/security/cacerts/<hash>.0 -noout -subject
# 14+ 还要看 APEX 侧有没有注入成功
ls -l /apex/com.android.conscrypt/cacerts | head
```

## Chrome / Chromium 这条线

Chrome 基于 Chromium，证书验证用的是 Chromium 的 Chrome Certificate Verifier；但**本地根从哪读，各平台不同**，这是最容易搞错的一处：

| 平台 | Chrome 读的本地根 | 怎么用本模板 |
|---|---|---|
| Android | Android 系统信任库（Chromium 的 `X509Util` 走平台 `TrustManagerImpl`） | `certs-to-system.sh` / `certs-to-apex.sh`，装完强杀 Chrome 再开 |
| Windows | 系统证书库的「受信任的根」；也可用策略 `CACertificates` | `chrome-win.ps1`，默认写策略、不弹窗 |
| Linux | NSS 共享库，不是系统 `ca-certificates` | `chrome-nss.sh` |

四个必须知道的点：

- **QUIC 不吃本地 CA。** 官方 FAQ 写明：对 QUIC 连接，只采纳「取消信任」，不采纳「新增信任」。也就是说走 HTTP/3 时，本地装的 CA 不生效。要它生效得让连接回落 TCP（策略 `QuicAllowed=false`，或关掉 QUIC）。
- **Chrome 105 之后的 Root Store 不影响本地根。** Chrome 用自己的根库管的是公开 CA；本地/企业根仍从系统证书库读（官方 FAQ 列出 Windows 两个库的具体位置）。所以装系统证书对 Chrome 依然有效。
- **策略有版本门槛。** `CACertificates` 在 Edge 是稳定策略，Chrome 侧支持较新。写完打开 `chrome://policy` 看是否显示 `CACertificates = OK`；没显示就是该版本不认，退回 `-Method SystemStore`。
- **别把系统库当默认。** 往 Windows 受信任根写，系统必然弹一次安全确认窗口，脚本绕不过。脚本默认走策略就是为了不弹窗；`-Method SystemStore` 必须显式指定。

Linux 侧路径也在变：M146 起默认 `$HOME/.local/share/pki/nssdb`，但老库 `$HOME/.pki/nssdb` 存在时 Chromium 会优先用老库。`chrome-nss.sh` 按「存在哪个用哪个」选，不写死。

## Firefox 这条线

Firefox 谁都不听，只用自带 NSS 库（profile 里的 `cert9.db`）。系统证书库装了也没用，Windows 上还得单独说一遍。两条官方通道，一条桌面一条通吃：

| 平台 | 可行做法 | 用哪个脚本 |
|---|---|---|
| Windows 桌面 | `policies.json` → `Certificates.Install` 列证书文件 | `firefox-policy.ps1` |
| Linux 桌面 | 同上（`policies.json` 放 `/etc/firefox/policies/` 或安装目录 `distribution/`），或直接写 `cert9.db` | `firefox-policy.ps1` 不适用 Windows 之外；Linux 上手工放 `policies.json` 或 `firefox-nss.sh` |
| Android | `policies.json` 在 APK 内 `distribution/`，改它等于改安装包；实用做法是直接写 `cert9.db` | `firefox-nss.sh` |

官方文档核准的键位（`mozilla/policy-templates`）：

- `Certificates → Install`：字符串数组，填证书文件路径。Firefox 64 起可用，DER 和 PEM 都收，装进去的信任串固定是 `CT,CT,`（可当 CA 签发、不限用途）。只写文件名时 Firefox 会去 `%USERPROFILE%\AppData\Local\Mozilla\Certificates`、`~/.mozilla/certificates`、`/usr/lib/mozilla/certificates` 这些目录找；Firefox 65 起可以用绝对路径，`policies.json` 里写 Windows 路径要把反斜杠转义成 `\\`。
- `Certificates → ImportEnterpriseRoots`：布尔值，对应 `security.enterprise_roots.enabled`，让 Firefox 读**系统**证书库。**只在 Windows / macOS 有效**，Linux 不支持（Mozilla bug 1600509）。它不新增信任，只是把系统库里已有的搬过来——所以那条路必须先往系统库写，那一步必弹一次系统确认窗。

Windows 用法（`%LOCALAPPDATA%` 装的 Firefox 不用管理员，`Program Files` 里的要）：

```powershell
# 装：证书落地到 %LOCALAPPDATA%\Mozilla\Certificates，策略里写裸文件名，避开路径转义坑
powershell -ExecutionPolicy Bypass -File .\firefox-policy.ps1 -Cert .\out\ca.crt
# 撤销：只删自己那条，别人的策略键不动
powershell -ExecutionPolicy Bypass -File .\firefox-policy.ps1 -Cert .\out\ca.crt -Remove
```

脚本行为：读现有 `policies.json` 摊平成有序字典再改（不覆盖别人的键）→ 只在 `Certificates.Install` 里追加指纹命名的 `.cer` → 回读确认 → 写前留 `.bak`。重复跑不会重复追加。验证开 `about:policies`，看 `Certificates` 是否是正常状态。

Linux 与 Android 用法：

```sh
sh firefox-nss.sh list                       # 列出所有 profile 及库内证书
sh firefox-nss.sh add ./out/ca.crt local-ca  # 装（先删同名再装，幂等）
sh firefox-nss.sh del local-ca               # 删
```

三个必须知道的点：

- **桌面 `policies.json` 在 Android 上不可行。** Android 版只认 APK 内 `distribution/policies.json`，改了要重签安装包；给模块用就直接写 `cert9.db`。
- **写 `cert9.db` 必须先退出 Firefox。** 库被占用时 `certutil` 会失败或写坏；Android 上还得先 `am force-stop org.mozilla.firefox`。
- **Android 的 profile 在 `/data/data/org.mozilla.firefox/files/mozilla/*.default/`**，`cert9.db` 在里面，脚本会自动扫这个路径，但要有 root 权限，且 `certutil` 得存在（Termux 装 `nss`）。

## 常见失败

- **装上没生效**：90% 是文件名不是 `<hash_old>.0`，或塞的是 DER。
- **14+ 完全无效**：证书库在 APEX，`/system` 覆盖不到。只做 magic mount 的模块在 14 上是哑的。
- **SELinux 拦挂载**：overlay 目录要 `u:object_r:system_file:s0`。脚本里 `chcon` 失败就直接判定注入不成功，别只看 `mount` 有没有返回 0。
- **注入后老进程仍不认**：bind mount 只影响新起的进程。已在跑的进程要逐个 `nsenter` 进它的 mount namespace 补挂，脚本里的 `ps -o PID -P` 就是干这个。
- **Firefox 不受系统库影响**：Firefox 用自带 NSS 库（`cert9.db`），根本不读系统库。桌面走 `policies.json` 的 `Certificates.Install`（`firefox-policy.ps1`），Linux / Android 走 `cert9.db`（`firefox-nss.sh`）。
- **Firefox 策略写了没生效**：先看 `about:policies` 有没有报错，多数是 JSON 语法错（尾逗号、反斜杠没转义）或文件没放在正确的 `distribution\` 下；`ImportEnterpriseRoots` 在 Linux 上本来就不支持，别把它当通用开关。
- **Chrome 装完没反应**：Android 上装系统库后要强杀 Chrome 再开；Windows 策略模式下先看 `chrome://policy`，策略没被识别就换 `-Method SystemStore`；另外确认目标域名没走 HTTP/3。
- **一装证书就弹窗关不掉**：那是 Windows 往「受信任的根」写入时的系统确认，属于系统行为。用策略模式可完全避开；弹窗本身点「否」即取消，不会残留证书。
- **改了证书不刷新**：删掉旧 `<hash>.0` 再重启。先清后拷的顺序写在脚本里了，别反过来。

## 来源与许可

技术思路来自两个公开实现，本目录代码按其公开做法**重写**，未复制原码：

- `https://github.com/NVISOsecurity/MagiskTrustUserCerts` —— 用户证书并入系统库（≤ Android 13）
- `https://github.com/nccgroup/ConscryptTrustUserCerts` —— Android 14 APEX 注入

两个仓库在 `LICENSE` / `LICENSE.md` 路径下都取不到许可文件，许可状态未标注。因此这里不放原样存档；若后续确认是 MIT/Apache 一类宽松许可，再考虑原样收进 `_上游参考\`。