# Root 模块基础仓库 · 发布前检查
# 用法:
#   .\tools\release-check.ps1 -Module .\modules\<模块名>
#   .\tools\release-check.ps1              # 在当前目录（需含 module.prop）执行
#
# 只检查，不上传。上传涉及网络、令牌和 Release 资产（不可逆），一律人工确认后执行。
# 检查口径见仓库根的「发布规范.md」。

param([string]$Module = '')

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Module)) { $Module = (Get-Location).Path }
$Module = (Resolve-Path -LiteralPath $Module).Path

# 两种目录形态都要认：
#   ① 多模块仓库：modules\<名>\ 里同时有 module.prop、README.md、dist\
#   ② 独立模块仓库：源码在 build\、README.md 与 dist\ 在仓库根
# 以前只认 ①，对 ② 会把 README 与 dist 全判成"没有"，等于三条警告凭空冒出来。
$script:RepoRoot = $Module
# Magisk zip 模块身份只认 module.prop（根 / build\）。
$propPath = $null
foreach ($rel in @('module.prop', (Join-Path 'build' 'module.prop'))) {
    $p = Join-Path $Module $rel
    if (Test-Path -LiteralPath $p) { $propPath = $p; break }
}
if (-not $propPath) {
    $srcDir = Join-Path $Module 'build'
    if (Test-Path -LiteralPath (Join-Path $srcDir 'module.prop')) { $Module = $srcDir; $propPath = Join-Path $srcDir 'module.prop' }
}
if (-not (Test-Path -LiteralPath (Join-Path $script:RepoRoot 'README.md'))) {
    $script:RepoRoot = $Module
}

$script:fail = 0
$script:warn = 0
$out = New-Object System.Collections.Generic.List[string]

# git 不一定在 PATH 上（Windows 上常见：Git 装在自定义目录，只有 GUI 补了 PATH）。
# 这里一次性解析出来，后续都走 $script:gitExe；解析不到就是 null，相关段按「本机无 git」降级，
# 而不是让裸 `git` 变成未识别命令、把整份检查在第 431 行打断（实测就是这么断的）。
$script:gitExe = $null
foreach ($gc in @(
    $env:GIT_EXE,
    (Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source),
    "$env:ProgramFiles\Git\bin\git.exe",
    "${env:ProgramFiles(x86)}\Git\bin\git.exe",
    "$env:LOCALAPPDATA\Programs\Git\bin\git.exe",
    'D:\实用软件\Git\bin\git.exe'
)) {
    if ($gc -and (Test-Path -LiteralPath $gc)) { $script:gitExe = $gc; break }
}

function Add-Result([string]$level, [string]$msg) {
    switch ($level) {
        'FAIL' { $script:fail++; $out.Add("[FAIL] $msg") }
        'WARN' { $script:warn++; $out.Add("[WARN] $msg") }
        'SKIP' { $out.Add("[SKIP] $msg") }
        default { $out.Add("[ OK ] $msg") }
    }
}

# git 输出的是 UTF-8 字节。直接 `& git ...` 会由 PowerShell 按当前控制台编码解码，
# 在 Job、CI 或控制台是 GBK 的宿主里，中文提交信息就会变成乱码。
# 这里落盘取原始字节再按 UTF-8 读，保证任何调用方式下文案一致。
function Get-GitUtf8Line {
    param([string]$Repo, [string[]]$GitArgs)
    if (-not $script:gitExe) { return $null }
    $tmp = [IO.Path]::Combine([IO.Path]::GetTempPath(), [IO.Path]::GetRandomFileName())
    try {
        $argList = @('-C', ('"' + $Repo + '"')) + $GitArgs
        $p = Start-Process -FilePath $script:gitExe -ArgumentList $argList -RedirectStandardOutput $tmp -NoNewWindow -Wait -PassThru
        if ($p.ExitCode -ne 0) { return $null }
        return ([IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8)).Trim()
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

# ---- 1. 身份 ----
if (-not $propPath) {
    # LSP / APK 模块：身份在 AndroidManifest.xml，不走 Magisk zip 发布检查，不在这里判失败。
    if (Test-Path -LiteralPath (Join-Path $Module 'AndroidManifest.xml')) {
        Write-Output '[SKIP] 非 Magisk zip 模块（LSP/APK，身份在 AndroidManifest.xml），跳过 Magisk 发布检查'
        Write-Output '--- 检查结束: 0 项失败, 0 项警告 ---'
        exit 0
    }
    Write-Output "[FAIL] 找不到 module.prop（根 / build\ 都没有）：$Module"
    Write-Output '--- 检查结束: 1 项失败, 0 项警告 ---'
    exit 1
}

$prop = @{}
foreach ($l in (Get-Content -LiteralPath $propPath -Encoding UTF8)) {
    if ($l -match '^\s*([A-Za-z0-9_.-]+)\s*=(.*)$') { $prop[$Matches[1]] = $Matches[2].Trim() }
}

$modId  = $prop['id']
$modVer = $prop['version']
$modCode = $prop['versionCode']
# 版本号后的 (N) 是历史版本数（= versionCode）的展示后缀，版本比较一律取裸版本：
# update.json、README、build-info、包名都以裸版本为准，剥离逻辑只写在这里一处。
$bareVer = if ($modVer) { ($modVer -replace '^v', '') -replace '\s*\(\d+\)\s*$', '' } else { '' }

if ([string]::IsNullOrWhiteSpace($modId) -or [string]::IsNullOrWhiteSpace($bareVer) -or [string]::IsNullOrWhiteSpace($modCode)) {
    Write-Output '[FAIL] module.prop 缺 id / version / versionCode，无法发布'
    Write-Output '--- 检查结束: 1 项失败, 0 项警告 ---'
    exit 1
}
Add-Result 'OK' "身份: $modId  $modVer  versionCode $modCode"

# ---- 2. update.json 与 module.prop 一致性 ----
# 历史上这里漂移过：包升了版本，update.json 没跟，用户端永远收不到更新。
# 这里只比 version/versionCode/zipUrl；sha256 与包大小要等包定位后再核，见第 5 段。
$ujPath = Join-Path $Module 'update.json'
$uj = $null
if (Test-Path -LiteralPath $ujPath) {
    try {
        $uj = Get-Content -LiteralPath $ujPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $ujVer = "$($uj.version)" -replace '^v', ''
        $ujCode = "$($uj.versionCode)"
        $issues = @()
        if ($ujVer -ne $bareVer) { $issues += "version 不一致（update.json=$ujVer / module.prop=$bareVer）" }
        if ($ujCode -ne "$modCode") { $issues += "versionCode 不一致（update.json=$ujCode / module.prop=$modCode）" }
        if ($uj.PSObject.Properties.Name -contains 'zipUrl' -and $uj.zipUrl) {
            if ($uj.zipUrl -notmatch [regex]::Escape($bareVer)) { $issues += "zipUrl 里不含当前版本 $bareVer" }
        }
        if ($issues.Count -eq 0) {
            Add-Result 'OK' 'update.json 与 module.prop 版本一致'
        } else {
            foreach ($i in $issues) { Add-Result 'FAIL' "update.json: $i" }
        }
    } catch {
        Add-Result 'FAIL' "update.json 解析失败: $($_.Exception.Message)"
        $uj = $null
    }
} else {
    Add-Result 'OK' '无 update.json（不走在线更新，跳过一致性检查）'
}

# ---- 3. 主页文案不含版本号 + 首屏长度 ----
$readmePath = Join-Path $Module 'README.md'
if (-not (Test-Path -LiteralPath $readmePath) -and $script:RepoRoot -ne $Module) {
    # 独立模块仓库：README 在仓库根，源码在 build\
    $readmePath = Join-Path $script:RepoRoot 'README.md'
}
if (Test-Path -LiteralPath $readmePath) {
    $readmeTxt = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
    # 单段版本（v3）在正文里和普通数字分不开，"支持 3 个入口"会被判成写了版本号，
    # 所以只有多段版本才比对。
    if ($bareVer -match '\.') {
        $verPattern = '(?<![\d.])' + [regex]::Escape($bareVer) + '(?![\d.])'
        if ($readmeTxt -match $verPattern) {
            $lineNo = 0; $i = 0
            foreach ($line in ($readmeTxt -split "`n")) { $i++; if ($line -match $verPattern) { $lineNo = $i; break } }
            Add-Result 'FAIL' "README 出现版本号 $bareVer（第 $lineNo 行），主页只写功能不写版本"
        } else {
            Add-Result 'OK' 'README 未含版本号'
        }
    }

    # 首屏 = 第一个二级标题之前的正文。模块管理器卡片只显示开头几行，
    # 首屏写长了后面全被截断，等于没写。阈值放宽到 8 行，只提示不判死。
    $headLines = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($readmeTxt -split "`n")) {
        if ($line -match '^\s*##\s') { break }
        if ($line -match '^\s*#\s') { continue }
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $headLines.Add($line.Trim())
    }
    if ($headLines.Count -gt 8) {
        Add-Result 'WARN' ("README 首屏 " + $headLines.Count + " 行，规范是 4–5 行，长内容收进折叠区")
    } else {
        Add-Result 'OK' "README 首屏 $($headLines.Count) 行"
    }
} else {
    Add-Result 'WARN' '没有 README.md，发布页没有主页内容'
}

# ---- 3.5 主页介绍与功能清单对账 ----
#     只查一个方向：features.md 里登记的功能，README 有没有提到。
#     反方向（README 提到但清单里没有）误报太多——安装步骤、下载说明都会被误判成"没实现的功能"，
#     那种情况只能人看，机器不掺和。
$featPath = Join-Path $Module 'features.md'
if (-not (Test-Path -LiteralPath $featPath)) {
    Add-Result 'WARN' '没有 features.md，无法核对主页介绍是否覆盖了全部功能'
} else {
    $ftxt = Get-Content -LiteralPath $featPath -Raw -Encoding UTF8
    $feats = @()
    foreach ($ln in ($ftxt -split "`n")) {
        if ($ln -match '^\|\s*([^|]+?)\s*\|\s*(verify|log|lifecycle)\s*\|') { $feats += $Matches[1].Trim() }
    }
    if ($feats.Count -eq 0) {
        Add-Result 'WARN' 'features.md 里没有可核对的功能行'
    } elseif (-not (Test-Path -LiteralPath $readmePath)) {
        Add-Result 'WARN' '没有 README.md，无法核对功能介绍'
    } else {
        $missing = @($feats | Where-Object { $readmeTxt.IndexOf($_) -lt 0 })
        if ($missing.Count -gt 0) {
            Add-Result 'WARN' ('主页没提到这些已登记的功能: ' + ($missing -join '、'))
        } else {
            Add-Result 'OK' "主页覆盖了 features.md 的 $($feats.Count) 项功能"
        }
    }
}

# ---- 4. 发布用的包 ----
# build.ps1 统一产出 <id>-v<版本>.zip，与 check.ps1 第 27 段一致。
# 不再认不带 v 的旧名字：旧名字现在会被 check 判 FAIL，这里再认它等于两套口径并存。
$distDir = Join-Path $Module 'dist'
if (-not (Test-Path -LiteralPath $distDir) -and $script:RepoRoot -ne $Module) {
    # 独立模块仓库：dist 在仓库根
    $distDir = Join-Path $script:RepoRoot 'dist'
}
$expectNames = @("$modId-v$bareVer ($modCode).zip", "$modId-v$bareVer.zip")
# 但包名不能死认 id 拼法：模块一直出的是 Printx_Rubbish-v<版本>.zip（id 是 printx_rubbish，
# 大小写/下划线都不同），而发布规范只要求"资产名与包文件名对得上"，历史资产也一直是这个名字。
# 死认 id 拼法会把这种合规包判成"没有匹配版本"。这里按 <任意前缀>-v<本版>.zip 认。
$expectPat = '(?:-v' + [regex]::Escape($bareVer) + '(\s*\(\d+\))?(?:-' + [regex]::Escape("$modCode") + ')?|-(' + [regex]::Escape($bareVer) + ')(\s*\(\d+\))?-' + [regex]::Escape("$modCode") + ')\.zip$'
# 上面同时认两种合规包名：发布资产名 <前缀>-v<本版>.zip，以及 build.ps1 实际的构建产物
# <前缀>-<本版>-<versionCode>.zip。后者是 check.ps1 唯一接受的名字（无 versionCode 的 zip 会被它判 FAIL），
# 只认前者会让"刚出完包"的仓库必然报 FAIL，与 check 口径打架。
$zips = @()
if (Test-Path -LiteralPath $distDir) {
    $zips = @(Get-ChildItem -LiteralPath $distDir -Filter *.zip -File | Where-Object { $_.Name -notlike '*.sha256' })
}

$targetZip = $null
if ($zips.Count -eq 0) {
    Add-Result 'WARN' ("dist 下没有安装包，先跑 build.ps1（期望产物 " + ($expectNames -join ' 或 ') + '）')
} else {
    $hit = @($zips | Where-Object { $_.Name -match $expectPat })
    if ($hit.Count -eq 1) {
        $targetZip = $hit[0]
        $kb = [math]::Round($targetZip.Length / 1KB, 1)
        Add-Result 'OK' "安装包: $($targetZip.Name)  $kb KB"
    } elseif ($hit.Count -gt 1) {
        Add-Result 'FAIL' ("dist 里同时存在 " + (($hit | ForEach-Object { $_.Name }) -join '、') + '，版本口径混乱')
    } else {
        Add-Result 'FAIL' ("dist 里没有与当前版本匹配的 " + ($expectNames -join ' 或 ') + "（现有: " + (($zips | ForEach-Object { $_.Name }) -join ', ') + '）')
    }
}

# ---- 5. 完整性：.sha256 与 update.json 的 sha256 / 包大小 ----
# 用户端装包前会按 .sha256 校验，本地若与包不匹配，等于发一个必然校验失败的包。
# update.json 里的 sha256/zipSize 是模块管理器判断"要不要更新"的依据，错了就不推更新。
if ($targetZip) {
    $localSha = (Get-FileHash -LiteralPath $targetZip.FullName -Algorithm SHA256).Hash.ToLower()

    $shaFile = "$($targetZip.FullName).sha256"
    if (-not (Test-Path -LiteralPath $shaFile)) {
        Add-Result 'FAIL' "缺少完整性文件 $([IO.Path]::GetFileName($shaFile))，build.ps1 应一并产出"
    } else {
        $shaTxt = (Get-Content -LiteralPath $shaFile -Raw).Trim()
        $shaVal = ($shaTxt -split '\s+')[0].ToLower()
        if ($shaVal -notmatch '^[0-9a-f]{64}$') {
            Add-Result 'FAIL' "$([IO.Path]::GetFileName($shaFile)) 内容不是合法 SHA256：$shaTxt"
        } elseif ($shaVal -ne $localSha) {
            Add-Result 'FAIL' "$([IO.Path]::GetFileName($shaFile)) 与包不匹配（文件=$($shaVal.Substring(0,12))… / 实际=$($localSha.Substring(0,12))…）"
        } else {
            Add-Result 'OK' ".sha256 与包一致"
        }
    }

    if ($uj) {
        $hasSha = $uj.PSObject.Properties.Name -contains 'sha256'
        $hasSize = $uj.PSObject.Properties.Name -contains 'zipSize'
        if (-not $hasSha -and -not $hasSize) {
            Add-Result 'OK' 'update.json 未带 sha256/zipSize 字段'
        } else {
            if ($hasSha) {
                if ("$($uj.sha256)".ToLower() -ne $localSha) {
                    Add-Result 'FAIL' "update.json 的 sha256 与本地包不一致（update.json=$("$($uj.sha256)".Substring(0,[Math]::Min(12,"$($uj.sha256)".Length)))… / 实际=$($localSha.Substring(0,12))…）"
                } else {
                    Add-Result 'OK' 'update.json 的 sha256 与包一致'
                }
            }
            if ($hasSize) {
                if ("$($uj.zipSize)" -ne "$($targetZip.Length)") {
                    Add-Result 'FAIL' "update.json 的 zipSize 与包不一致（update.json=$($uj.zipSize) / 实际=$($targetZip.Length)）"
                } else {
                    Add-Result 'OK' 'update.json 的 zipSize 与包一致'
                }
            }
        }
    }
}

# ---- 6. 包体检查 ----
# 包内每个 .sh 都会落到手机上执行；运行数据与凭证一旦随包发出去，等于公开自己的线路。
if ($targetZip) {
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
        $zipObj = [System.IO.Compression.ZipFile]::OpenRead($targetZip.FullName)
        try {
            $names = @($zipObj.Entries | ForEach-Object { $_.FullName })
            # 权限位只在 Unix 侧打出来的包里有值；Windows 打的包这块通常是 0，
            # 所以下面只在"有值且不对"时提示，避免满屏误报。
            $permMap = @{}
            foreach ($e in $zipObj.Entries) {
                if ($e.Name -eq '') { continue }
                $permMap[$e.FullName] = ($e.ExternalAttributes -shr 16) -band 0x1FF
            }
        } finally {
            $zipObj.Dispose()
        }

        # 6.1 运行数据 / 凭证
        $sensitive = @($names | Where-Object {
            $_ -match '(?i)(^|/)(subs|pools|health|store|subs\.bak)\.json$' -or
            $_ -match '(?i)^snap/' -or
            # 证书文件默认一律算凭证；ca/roots 与 roots 只有公开根证书（用来校验上游站点），
            # 不含任何私钥，随包发布是正常形态，不能判 FAIL。私钥走 .key 后缀，仍会命中下面这条。
            ($_ -match '(?i)\.(pem|p12|pfx)$' -and $_ -notmatch '(?i)(^|/)(ca/roots|roots)/') -or
            $_ -match '(?i)\.key$' -or
            $_ -match '(?i)(^|/)id_rsa' -or
            # 只认"整个文件名就是凭证"的形态（credentials.json / token.txt）。
            # 早先按子串匹配 credential|token|secret，tokenizer.sh 这种正常文件会被判 FAIL。
            $_ -match '(?i)(^|/)(credentials?|tokens?|secrets?)\.(json|ya?ml|txt|conf|ini|properties)$' -or
            $_ -match '(?i)(^|/)(config\.local|\.env)'
        })
        if ($sensitive.Count -gt 0) {
            Add-Result 'FAIL' ('包内含疑似运行数据/凭据: ' + ($sensitive -join ', '))
        } else {
            Add-Result 'OK' '包内无订阅/节点/令牌类文件'
        }

        # 6.2 测试 / 热更脚本
        $testScripts = @($names | Where-Object {
            $_ -match '(?i)(^|/)(test|tests|debug|hotload|pack)[-_.]?[^/]*\.(sh|ps1|py)$'
        })
        if ($testScripts.Count -gt 0) {
            Add-Result 'FAIL' ('包内含测试/热更脚本: ' + ($testScripts -join ', '))
        } else {
            Add-Result 'OK' '包内无测试/热更脚本'
        }

        # 6.3 非本体文件（发布规范一.1 的"留/不留"清单）
        #    只拦明确不该进包的目录与脚本：tools/、dist/、.git、任意 .ps1、任意 .md。
        #    这些留在包里不报错，但会把检查脚本、构建脚本、文档一起发出去。
        $forbidden = @()
        foreach ($n in $names) {
            if ($n -match '(?i)(^|/)tools/') { $forbidden += "$n（tools/ 目录）" }
            elseif ($n -match '(?i)(^|/)dist/') { $forbidden += "$n（dist/ 目录）" }
            elseif ($n -match '(?i)(^|/)\.git') { $forbidden += "$n（.git 残留）" }
            elseif ($n -match '(?i)\.ps1$') { $forbidden += "$n（PowerShell 脚本）" }
            elseif ($n -match '(?i)\.md$') { $forbidden += "$n（Markdown 文档）" }
            elseif ($n -match '(?i)(^|/)src/') { $forbidden += "$n（源码目录）" }
        }
        if ($forbidden.Count -gt 0) {
            Add-Result 'FAIL' ('包内含非本体文件: ' + (($forbidden | Select-Object -First 8) -join ', ') + $(if ($forbidden.Count -gt 8) { " 等 $($forbidden.Count) 项" } else { '' }))
        } else {
            Add-Result 'OK' '包内只有本体文件'
        }

        # 6.4 build-info.txt：排错时靠它定位是哪个 commit、哪台机器打的包
        $biName = @($names | Where-Object { $_ -match '(?i)^build-info\.txt$' })
        if ($biName.Count -eq 0) {
            Add-Result 'FAIL' '包内缺 build-info.txt（id / 版本 / 打包时间 / 机器名 / commit）'
        } else {
            $biTxt = ''
            try {
                $zip2 = [System.IO.Compression.ZipFile]::OpenRead($targetZip.FullName)
                try {
                    $ent = $zip2.GetEntry($biName[0])
                    $sr = New-Object System.IO.StreamReader($ent.Open())
                    $biTxt = $sr.ReadToEnd()
                    $sr.Dispose()
                } finally { $zip2.Dispose() }
            } catch {
                Add-Result 'WARN' "读不到 build-info.txt 内容: $($_.Exception.Message)"
            }
            if ($biTxt) {
                $biId = if ($biTxt -match '(?im)^\s*id\s*[:=]\s*(\S+)') { $Matches[1] } else { '' }
                $biVer = if ($biTxt -match '(?im)^\s*(version|版本)\s*[:=]\s*(.+?)\s*$') { $Matches[2] } else { '' }
                $bad = @()
                if ($biId -and $biId -ne $modId) { $bad += "id=$biId（应为 $modId）" }
                if ($biVer -and ($biVer -replace '^v','') -ne $bareVer) { $bad += "version=$biVer（应为 $modVer）" }
                if ($bad.Count -gt 0) {
                    Add-Result 'FAIL' ('build-info.txt 与 module.prop 不一致: ' + ($bad -join '; '))
                } else {
                    Add-Result 'OK' 'build-info.txt 与 module.prop 一致'
                }
            }
        }
    # 6.5 包内 .sh 权限：Magisk 会按包内权限落盘，不是 755 时脚本调不起来
        #     Windows 打的包通常没有权限位（值为 0），那种情况跳过不报。
        $permBad = @()
        foreach ($n in $names) {
            if ($n -notmatch '(?i)\.sh$') { continue }
            if (-not $permMap.ContainsKey($n)) { continue }
            $mode = $permMap[$n]
            if ($mode -eq 0) { continue }
            if ($mode -ne 0x1ED) { $permBad += ("{0}({1:x3})" -f $n, $mode) }
        }
        if ($permBad.Count -gt 0) {
            Add-Result 'WARN' ('包内 .sh 权限不是 755: ' + (($permBad | Select-Object -First 6) -join ', '))
        } else {
            Add-Result 'OK' '包内 .sh 权限未发现异常'
        }
    # 6.6 整块内容没进包
        #    这是最贵的一类错：包能装、检查全绿，但模块跑不起来——因为 bin\ 或 system\ 整个目录
        #    在打包时被排掉了，体积还小得"看起来正常"。判断依据用模块自己的 build.ps1 排除表：
        #    它声明排除的不算问题，它没声明却又不在包里的，说明打包漏了。
        # run/ 是骨架约定的运行期打点目录，本来就不入包
        $declared = @('dist', 'tools', '.git', 'src', 'run')
        $buildScript = Join-Path $Module 'build.ps1'
        if (Test-Path -LiteralPath $buildScript) {
            $bt = Get-Content -LiteralPath $buildScript -Raw -Encoding UTF8
            if ($bt -match '\$excludeDirs\s*=\s*@\(([^)]*)\)') {
                $declared = @([regex]::Matches($Matches[1], "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
            }
        }
        $missingDirs = @()
        foreach ($d in (Get-ChildItem -LiteralPath $Module -Directory -ErrorAction SilentlyContinue)) {
            if ($d.Name.StartsWith('.')) { continue }
            if ($declared -contains $d.Name) { continue }
            if (-not ($names | Where-Object { $_ -like "$($d.Name)/*" })) { $missingDirs += $d.Name }
        }
        if ($missingDirs.Count -gt 0) {
            Add-Result 'WARN' ('这些目录在模块里存在但包里没有: ' + ($missingDirs -join ', ') + '（确认是打包漏了还是有意排除）')
        } else {
            Add-Result 'OK' '模块顶层目录都已进包'
        }
    } catch {
        Add-Result 'WARN' "无法读取包内容，跳过包体检查: $($_.Exception.Message)"
    }
}

# ---- 7. 源码凭证扫描 ----
# 令牌不进任何入库文件。这里扫的是"待发布源码里有没有写死凭证"，
# 命中即说明这个文件一旦提交就泄露，必须在打包前清掉。
$credPatterns = @(
    @{ Pat = 'ghp_[A-Za-z0-9]{20,}'; Desc = 'GitHub PAT' },
    @{ Pat = 'github_pat_[A-Za-z0-9_]{20,}'; Desc = 'GitHub fine-grained PAT' },
    @{ Pat = 'sk-[A-Za-z0-9]{20,}'; Desc = 'API Key' },
    @{ Pat = '-----BEGIN [A-Z ]*PRIVATE KEY-----'; Desc = '私钥' },
    @{ Pat = '(?i)(token|password|passwd|secret)\s*[:=]\s*["''][A-Za-z0-9_\-\.]{20,}["'']'; Desc = '疑似硬编码口令' }
)
$scanFiles = @(Get-ChildItem -LiteralPath $Module -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object {
        $_.FullName -notlike '*\dist\*' -and
        $_.FullName -notlike '*\.git\*' -and
        $_.Extension -in @('.ps1', '.sh', '.json', '.yaml', '.yml', '.md', '.prop', '.txt', '.js', '.py', '.bat', '.cmd')
    })
$credHits = @()
foreach ($f in $scanFiles) {
    try { $txt = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction Stop } catch { continue }
    if ([string]::IsNullOrEmpty($txt)) { continue }
    foreach ($rule in $credPatterns) {
        if ($txt -match $rule.Pat) {
            $credHits += ("{0}（{1}）" -f $f.FullName.Substring($Module.Length + 1), $rule.Desc)
        }
    }
}
if ($credHits.Count -gt 0) {
    Add-Result 'FAIL' ('源码里发现疑似凭证: ' + (($credHits | Select-Object -First 6) -join '; '))
} else {
    Add-Result 'OK' '源码未发现硬编码凭证'
}

# .git/config 的 remote URL 带账号密码是最隐蔽的一种泄露：文件本身不入库，但历史里可能有
$gitCfg = Join-Path $Module '.git\config'
if (-not (Test-Path -LiteralPath $gitCfg)) { $gitCfg = Join-Path (Split-Path -Path $Module -Parent) '.git\config' }
if (Test-Path -LiteralPath $gitCfg) {
    $cfgTxt = Get-Content -LiteralPath $gitCfg -Raw
    $badUrls = @()
    foreach ($line in ($cfgTxt -split "`n")) {
        if ($line -match '^\s*url\s*=\s*(.+)$') {
            $u = $Matches[1].Trim()
            if ($u -match '^https?://[^/@\s]+:[^/@\s]+@') { $badUrls += $u }
        }
    }
    if ($badUrls.Count -gt 0) {
        Add-Result 'FAIL' ('remote URL 内嵌凭据: ' + ($badUrls -join ', '))
    } else {
        Add-Result 'OK' 'remote URL 未内嵌凭据'
    }
}

# ---- 8. 提交信息格式 ----
# 统一成 `<模块名>: 说明`，翻历史时能一眼看出改动属于哪个模块。
# 仓库里多人多模块并行，格式乱了以后查改动成本会很高；只提示，不拦发布。
# 三态判定：模块目录不在任何 git 仓库里时，"查不到提交"是常态而不是缺陷——独立目录
# 开发的模块（打完包就交付、不挂仓库）每次都报 WARN 属于恒定噪声，会掩盖真正的警告。
# 所以先判断有没有仓库：没有就跳过并说明；在仓库里却取不到提交，才仍然报 WARN。
$gitRoot = ''
if (-not $script:gitExe) {
    Add-Result 'SKIP' '提交信息检查已跳过：本机找不到 git（不在 PATH，常见安装路径也没有）'
} elseif (Test-Path -LiteralPath (Join-Path $Module '.git')) {
    $gitRoot = $Module
} else {
    $top = (& $script:gitExe -C $Module rev-parse --show-toplevel 2>$null)
    if ($top) { $gitRoot = ([string]$top).Trim() }
}

# 提交信息要取「属于这个模块的提交」。在别人的仓库里直接 git log -1 拿到的是仓库 HEAD，
# 和这个模块毫无关系：骨架母版、以及 modules\ 下不入库的活模块，都会因此每次恒定报一条 WARN，
# 把真警告淹掉。所以先排掉两种情况，其余按模块路径过滤历史。
$leaf = Split-Path $Module -Leaf
# (1) 骨架母版：它的历史是骨架史，前缀天然是 套件/规范/文档 这类词，永远不等于模块 id。
# git rev-parse 返回正斜杠路径，Split-Path 给的是反斜杠，两边都过一遍 GetFullPath 再比。
$isMaster = [bool]($gitRoot -and ($leaf -eq '模块基线' -or $leaf -eq 'LSP骨架') -and ([IO.Path]::GetFullPath((Split-Path $Module -Parent)) -eq [IO.Path]::GetFullPath($gitRoot)))
# (2) 模块在仓库内但没入库（modules\* 属于本地活模块）：过滤后没有属于它的提交。
$rel = ''
if ($gitRoot -and $gitRoot -ne $Module) {
    $rel = ($Module.Substring($gitRoot.Length).TrimStart('\', '/') -replace '\\', '/')
}
if (-not $gitRoot) {
    if ($script:gitExe) {
        Add-Result 'SKIP' '提交信息检查已跳过：模块目录不在任何 git 仓库内（独立目录开发，无提交可溯源）'
    }
} elseif ($isMaster) {
    Add-Result 'SKIP' "提交信息检查已跳过：$leaf 是骨架母版，仓库历史属于骨架改动，不是模块提交"
} else {
    try {
        $gitArgs = @('log', '-1', '--pretty=%s')
        if ($rel) { $gitArgs += @('--', ('"' + $rel + '"')) }
        $msg = Get-GitUtf8Line -Repo $gitRoot -GitArgs $gitArgs
        if ([string]::IsNullOrWhiteSpace($msg)) {
            $where = if ($rel) { "（路径 $rel 在仓库内没有提交）" } else { '' }
            Add-Result 'SKIP' "提交信息检查已跳过：还没有属于这个模块的提交$where"
        } elseif ($msg -match '^[A-Za-z0-9._-]+[:：]\s*\S') {
            Add-Result 'OK' "提交信息格式: $msg"
        } else {
            Add-Result 'WARN' "提交信息不是 `<模块名>: 说明` 格式: $msg"
        }
    } catch {
        Add-Result 'WARN' "取不到 git 提交信息: $($_.Exception.Message)"
    }
}

# ---- 8.5 骨架目录没有被顺手改掉 ----
# 模块基线\ 是所有新模块的母版。在里面直接改代码跑起来方便，但会污染母版：
# 下次 new-module.ps1 建出来的模块带着上一次的临时改动。母版的问题要在母版外复现、修完再回收。
try {
    $repoRoot = ''
    if (-not $script:gitExe) { $repoRoot = '' }
    elseif (Test-Path -LiteralPath (Join-Path $Module '.git')) { $repoRoot = $Module }
    else {
        $top = (& $script:gitExe -C $Module rev-parse --show-toplevel 2>$null)
        if ($LASTEXITCODE -eq 0 -and $top) { $repoRoot = $top.Trim() }
    }
    if ($repoRoot) {
        $skeleton = Join-Path $repoRoot '模块基线'
        if (Test-Path -LiteralPath $skeleton) {
            $dirty = @(& $script:gitExe -C $repoRoot status --porcelain -- '模块基线' 2>$null)
            if ($dirty.Count -gt 0) {
                Add-Result 'WARN' ("骨架目录有未提交改动（{0} 处），确认不是临时调试留下的" -f $dirty.Count)
            } else {
                Add-Result 'OK' '骨架目录无未提交改动'
            }
        }
    }
} catch {
    Add-Result 'WARN' "无法判断骨架目录状态: $($_.Exception.Message)"
}

# ---- 9. 输出 ----
$out | ForEach-Object { Write-Output $_ }
Write-Output ("--- 检查结束: {0} 项失败, {1} 项警告 ---" -f $script:fail, $script:warn)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }
