<#
.SYNOPSIS
    把骨架里的共享文件同步到某个模块，禁止手工 Copy-Item。

.DESCRIPTION
    手工 `Copy-Item -Path X -Destination <已存在的目录>` 会把 X 整个塞进目标目录里，
    结果是 `目标\X`；连做两次就是 `common\common`、`META-INF\META-INF` 那种套娃，打包会原样带上手机。
    本工具的三条硬约束就是为了让这件事不可能发生：
      1. 只按白名单逐个文件拷（源文件 → 目标文件），目标路径永远是完整文件名，不是目录；
      2. 目标路径若已是目录，直接报错退出，不猜意图；
      3. 拷完立刻扫目标模块有没有同名目录套同名目录，有就报 FAIL 并退出非零。

    只同步共享脚本，不碰模块私有内容：`check.local.ps1`、`module.prop`、`verify.sh`、
    `common\`、`webroot\`、`bin\` 一律不在白名单里。

    两条骨架线共用本工具（R24 只认这一个入口，不许再抄第二个同步脚本）：
      zip 线 → 骨架 `模块基线`，目标是 Magisk/KSU 模块（必须有 `module.prop`）；
      LSP 线 → 骨架 `LSP骨架`，目标是 LSPosed 模块（没有 `module.prop`，按 Xposed 工程认）。
    线别默认自动判：看目标模块 `tools\check.ps1` 首行是不是 `# LSP骨架`。

    编码按扩展名归一：`.ps1` → UTF-8 BOM + CRLF；`.md` → UTF-8 无 BOM + LF。

.PARAMETER Module
    目标模块目录，例如 `modules\autoegress`。

.PARAMETER From
    骨架目录，默认自动向上找到仓库里的 `模块基线`。

.PARAMETER Files
    要同步的相对路径，默认只同步 tools\check.ps1 与 tools\verify.ps1。
    仓库根级文件用 `..\` 前缀表示（`-Files '..\发布规范.md'`）：源取骨架仓库根、目标取模块仓库根。
    这条专给规范文档用——模块里的规范副本没有更新机制，不跟着同步就会静默落后（实测模块停 R31、骨架已 R34，
    于是 R32~R34 在模块侧"写着却拦不住"）。
    `build.ps1` 故意不在默认里：模块常在它上面加私有阶段（例如先跑 src\build-src.ps1 重建二进制），
    整体覆盖会把私有阶段抹掉，打出来的包带着旧二进制。要同步 build.ps1 必须用 -Files 显式点名。

.PARAMETER Line
    骨架线：`auto`（默认，看目标模块 check.ps1 首行）/ `zip` / `lsp`。

.PARAMETER DryRun
    只打印计划，不写文件。

.EXAMPLE
    .\tools\sync-to-module.ps1 -Module ..\modules\autoegress -DryRun
.EXAMPLE
    .\tools\sync-to-module.ps1 -Module ..\modules\dns-filter
#>
param(
    [Parameter(Mandatory = $true)][string]$Module,
    [string]$From = '',
    [string[]]$Files = @('tools\check.ps1', 'tools\verify.ps1'),
    [ValidateSet('auto', 'zip', 'lsp')][string]$Line = 'auto',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$script:fail = 0
$script:warn = 0

function Say([string]$level, [string]$msg) {
    switch ($level) {
        'FAIL' { $script:fail++; Write-Output "[FAIL] $msg" }
        'WARN' { $script:warn++; Write-Output "[WARN] $msg" }
        default { Write-Output "[ OK ] $msg" }
    }
}

# ---- 1. 定位骨架与目标 ----
# 线别判定：显式给 -Line 就用它；auto 时看目标模块 check.ps1 首行（LSP 线套件首行是 `# LSP骨架`）。
$script:line = $Line
if ($script:line -eq 'auto') {
    $script:line = 'zip'
    $probe = Join-Path $Module 'tools\check.ps1'
    if (Test-Path -LiteralPath $probe -PathType Leaf) {
        $first = Get-Content -LiteralPath $probe -TotalCount 1 -ErrorAction SilentlyContinue
        if ($first -match 'LSP') { $script:line = 'lsp' }
    }
}
$skelName = if ($script:line -eq 'lsp') { 'LSP骨架' } else { '模块基线' }

if ([string]::IsNullOrWhiteSpace($From)) {
    $d = Get-Item -LiteralPath $PSScriptRoot
    for ($i = 0; $i -lt 4 -and $null -ne $d; $i++) {
        $cand = Join-Path $d.FullName $skelName
        if (Test-Path -LiteralPath (Join-Path $cand 'tools\check.ps1')) { $From = $cand; break }
        $d = $d.Parent
    }
}
if (-not $From -or -not (Test-Path -LiteralPath $From)) { throw "找不到 $skelName 骨架目录，用 -From 指定（应包含 tools\check.ps1）" }
$skel = (Resolve-Path -LiteralPath $From).Path
if ((Split-Path $skel -Leaf) -match 'LSP') { $script:line = 'lsp' }

if (-not (Test-Path -LiteralPath $Module)) { throw "目标模块不存在：$Module" }
$mod = (Resolve-Path -LiteralPath $Module).Path
if ($mod.TrimEnd('\') -eq $skel.TrimEnd('\')) { throw '目标和骨架是同一个目录，拒绝执行' }
if ($script:line -eq 'lsp') {
    # LSP 模块没有 module.prop，按 Xposed 工程特征认
    $isXposed = (Test-Path -LiteralPath (Join-Path $mod 'AndroidManifest.xml')) -or
                (Test-Path -LiteralPath (Join-Path $mod 'xposed_init')) -or
                (Test-Path -LiteralPath (Join-Path $mod 'tools'))
    if (-not $isXposed) { throw "目标不像 LSP 模块（没有 AndroidManifest.xml / xposed_init / tools）：$mod" }
} else {
    if (-not (Test-Path -LiteralPath (Join-Path $mod 'module.prop'))) { throw "目标不像模块（没有 module.prop）：$mod" }
}

Write-Output ("线别 " + $(if ($script:line -eq 'lsp') { 'LSP（LSPosed）' } else { 'zip（Magisk/KSU）' }))
Write-Output "骨架 $skel"
Write-Output "模块 $mod"
if ($DryRun) { Write-Output '--- DryRun：只打印，不写文件 ---' }

# ---- 2. 逐个文件同步（源文件 → 目标文件，绝不指向目录） ----
function Convert-Encoding([string]$path) {
    $ext = [IO.Path]::GetExtension($path).ToLower()
    $t = [IO.File]::ReadAllText($path)
    $t = $t -replace "`r`n", "`n"
    if ($ext -eq '.ps1') {
        [IO.File]::WriteAllText($path, ($t -replace "`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
    } elseif ($ext -eq '.md') {
        [IO.File]::WriteAllText($path, $t, (New-Object Text.UTF8Encoding($false)))
    }
}

function Get-Suite([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    $m = Select-String -LiteralPath $path -Pattern '^# suite:\s*(\d+)' | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value } else { return '' }
}

$rows = @()
foreach ($rel in $Files) {
    # 规范化成绝对路径：`..\` 前缀表示仓库根级文件（源=骨架仓库根，目标=模块仓库根）。
    # 不规范化时 Join-Path 会留下 `模块\..\x` 这种中间形态，后面比哈希、判目录都能对，但日志里读不出来实际位置。
    $src = [IO.Path]::GetFullPath((Join-Path $skel $rel))
    $dst = [IO.Path]::GetFullPath((Join-Path $mod $rel))
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        Say 'WARN' "骨架里没有 $rel，跳过"
        $rows += [pscustomobject]@{ 文件 = $rel; 状态 = '骨架缺失'; 套件 = ''; 字节 = '' }
        continue
    }
    if (Test-Path -LiteralPath $dst -PathType Container) {
        Say 'FAIL' "目标 $rel 是个目录，不是文件——拒绝往里拷（这正是套娃的来源）"
        $rows += [pscustomobject]@{ 文件 = $rel; 状态 = '目标是目录'; 套件 = ''; 字节 = '' }
        continue
    }
    $before = Get-Suite $dst
    $srcSuite = Get-Suite $src
    $srcLen = (Get-Item -LiteralPath $src).Length
    if (-not $DryRun) {
        $dstDir = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Convert-Encoding $dst
    }
    $after = Get-Suite $dst
    $target = if ($srcSuite) { $srcSuite } else { $after }
    $suiteTxt = if ($before -and $target -and $before -ne $target) { "$before→$target" } elseif ($target) { $target } else { '' }
    # 目标不存在是合法状态：DryRun 从不写文件，模块也可能本来就没这份套件。
    # 直接 Get-FileHash 不存在的路径会抛异常，把整个同步流程打断。
    $same = $false
    if (Test-Path -LiteralPath $dst -PathType Leaf) {
        $same = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
    }
    Say 'OK' ("$rel  套件 $suiteTxt  字节 $srcLen  与骨架一致=$same" + $(if ($DryRun) { '（未写入）' } else { '' }))
    $state = if ($DryRun) { '待同步' } else { '已同步' }
    $rows += [pscustomobject]@{ 文件 = $rel; 状态 = $state; 套件 = $suiteTxt; 字节 = $srcLen }
}

# ---- 2.5 build.ps1 只比对、不覆盖 ----
# 模块常在 build.ps1 里加私有阶段（先编译 src\ 再打包），整体覆盖等于把这段删掉，
# 而删掉不会报错，只会在下次打包时把旧二进制打进去。所以这里只判"骨架关键逻辑还在不在"，
# 不判哈希相等——模块多一段私有阶段是对的，不该被当成差异报警。
$sb = Join-Path $skel 'build.ps1'
$mb = Join-Path $mod 'build.ps1'
if ($script:line -eq 'zip' -and (Test-Path -LiteralPath $sb -PathType Leaf) -and (Test-Path -LiteralPath $mb -PathType Leaf) -and ($Files -notcontains 'build.ps1')) {
    $mbText = [IO.File]::ReadAllText($mb)
    $markers = @('-Bump', '$inModule', '$doBump', 'build-info.txt', 'versionCode=$code')
    $missing = @($markers | Where-Object { -not $mbText.Contains($_) })
    if ($missing.Count -eq 0) {
        $extra = if ($mbText -match 'build-src\.ps1') { '（另有私有编译阶段）' } else { '' }
        Say 'OK' "build.ps1 含骨架全部关键逻辑$extra"
    } else {
        Say 'WARN' ('build.ps1 缺骨架逻辑：' + ($missing -join '、') + '；不要整体覆盖，人工把缺的部分补进去')
    }
}

# ---- 3. 拷完立刻体检：套层 + 语法 ----
$nest = @()
foreach ($dir in (Get-ChildItem -LiteralPath $mod -Recurse -Directory -Force -ErrorAction SilentlyContinue)) {
    if ($dir.FullName -match '\\\.git\\|\\dist\\|\\deps\\|\\node_modules\\|\\\.tmp_') { continue }
    if (Test-Path -LiteralPath (Join-Path $dir.FullName $dir.Name) -PathType Container) {
        $nest += $dir.FullName.Substring($mod.Length + 1)
    }
}
if ($nest.Count -gt 0) {
    Say 'FAIL' ('同步后出现同名目录套层: ' + ($nest -join '、'))
} else {
    Say 'OK' '同步后没有同名目录套层'
}

$badSyntax = @()
foreach ($pf in (Get-ChildItem -LiteralPath $mod -Recurse -File -Filter *.ps1 -ErrorAction SilentlyContinue)) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($pf.FullName, [ref]$null, [ref]$errs)
    if ($errs.Count -gt 0) { $badSyntax += ($pf.Name + '：' + $errs[0].Message) }
}
if ($badSyntax.Count -gt 0) {
    Say 'FAIL' ('同步后语法有问题: ' + ($badSyntax -join '；'))
} else {
    Say 'OK' '同步后全部 .ps1 语法解析通过'
}

Write-Output ''
$rows | Format-Table -AutoSize | Out-String | Write-Output
Write-Output ("--- 同步结束: {0} 项失败, {1} 项警告 ---" -f $script:fail, $script:warn)
if ($script:fail -gt 0) { exit 1 } else { exit 0 }