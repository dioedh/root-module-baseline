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

$script:fail = 0
$script:warn = 0
$out = New-Object System.Collections.Generic.List[string]

function Add-Result([string]$level, [string]$msg) {
    switch ($level) {
        'FAIL' { $script:fail++; $out.Add("[FAIL] $msg") }
        'WARN' { $script:warn++; $out.Add("[WARN] $msg") }
        default { $out.Add("[ OK ] $msg") }
    }
}

# ---- 1. 身份 ----
$propPath = Join-Path $Module 'module.prop'
if (-not (Test-Path -LiteralPath $propPath)) {
    Write-Output "[FAIL] 找不到 module.prop：$propPath"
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
$bareVer = if ($modVer) { $modVer -replace '^v', '' } else { '' }

if ([string]::IsNullOrWhiteSpace($modId) -or [string]::IsNullOrWhiteSpace($bareVer) -or [string]::IsNullOrWhiteSpace($modCode)) {
    Write-Output '[FAIL] module.prop 缺 id / version / versionCode，无法发布'
    Write-Output '--- 检查结束: 1 项失败, 0 项警告 ---'
    exit 1
}
Add-Result 'OK' "身份: $modId  $modVer  versionCode $modCode"

# ---- 2. update.json 与 module.prop 一致性 ----
# 历史上这里漂移过：包升了版本，update.json 没跟，用户端永远收不到更新。
$ujPath = Join-Path $Module 'update.json'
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
    }
} else {
    Add-Result 'OK' '无 update.json（不走在线更新，跳过一致性检查）'
}

# ---- 3. 主页文案不含版本号 ----
$readmePath = Join-Path $Module 'README.md'
if (Test-Path -LiteralPath $readmePath) {
    $readmeTxt = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
    $verPattern = '(?<![\d.])' + [regex]::Escape($bareVer) + '(?![\d.])'
    if ($readmeTxt -match $verPattern) {
        $lineNo = 0; $i = 0
        foreach ($line in ($readmeTxt -split "`n")) { $i++; if ($line -match $verPattern) { $lineNo = $i; break } }
        Add-Result 'FAIL' "README 出现版本号 $bareVer（第 $lineNo 行），主页只写功能不写版本"
    } else {
        Add-Result 'OK' 'README 未含版本号'
    }
} else {
    Add-Result 'WARN' '没有 README.md，发布页没有主页内容'
}

# ---- 4. 发布用的包 ----
# build.ps1 用 module.prop 里 version 的原值拼包名，带 v 的模块产物就是 <id>-v1.2.3.zip。
# 所以两种形式都要认，否则带 v 的模块会被误判成"没有对应的包"。
$distDir = Join-Path $Module 'dist'
$expectNames = @("$modId-$modVer.zip", "$modId-$bareVer.zip") | Select-Object -Unique
$zips = @()
if (Test-Path -LiteralPath $distDir) {
    $zips = @(Get-ChildItem -LiteralPath $distDir -Filter *.zip -File)
}

$targetZip = $null
if ($zips.Count -eq 0) {
    Add-Result 'WARN' ("dist 下没有安装包，先跑 build.ps1（期望产物 " + ($expectNames -join ' 或 ') + '）')
} else {
    $hit = @($zips | Where-Object { $expectNames -contains $_.Name })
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

# ---- 5. 包内不许有运行数据与测试脚本 ----
# 订阅、节点、健康快照、令牌一旦随包发出去，等于公开自己的线路。
if ($targetZip) {
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
        $zipObj = [System.IO.Compression.ZipFile]::OpenRead($targetZip.FullName)
        try {
            $names = @($zipObj.Entries | ForEach-Object { $_.FullName })
        } finally {
            $zipObj.Dispose()
        }

        $sensitive = @($names | Where-Object {
            $_ -match '(?i)(^|/)(subs|pools|health|store|subs\.bak)\.json$' -or
            $_ -match '(?i)^snap/' -or
            $_ -match '(?i)\.(pem|key|p12|pfx)$' -or
            $_ -match '(?i)(^|/)id_rsa' -or
            $_ -match '(?i)(credential|token|secret)' -or
            $_ -match '(?i)(^|/)(config\.local|\.env)'
        })
        if ($sensitive.Count -gt 0) {
            Add-Result 'FAIL' ('包内含疑似运行数据/凭据: ' + ($sensitive -join ', '))
        } else {
            Add-Result 'OK' '包内无订阅/节点/令牌类文件'
        }

        $testScripts = @($names | Where-Object {
            $_ -match '(?i)(^|/)(test|tests|debug|hotload|pack)[-_.]?[^/]*\.(sh|ps1|py)$'
        })
        if ($testScripts.Count -gt 0) {
            Add-Result 'FAIL' ('包内含测试/热更脚本: ' + ($testScripts -join ', '))
        } else {
            Add-Result 'OK' '包内无测试/热更脚本'
        }
    } catch {
        Add-Result 'WARN' "无法读取包内容，跳过包体检查: $($_.Exception.Message)"
    }
}

# ---- 6. 输出 ----
$out | ForEach-Object { Write-Output $_ }
Write-Output ("--- 检查结束: {0} 项失败, {1} 项警告 ---" -f $script:fail, $script:warn)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }