# 统一编译入口：人机共用，`-Json` 给 AI / 脚本调用
#
# 为什么要有它：两条线的 build.ps1 各写各的，输出是给人看的中文日志，失败时只抛一句
# throw。AI 调一次得自己去猜"成没成、包在哪、工具链缺不缺"。这里把三件事变成契约：
#   1. 先 preflight 查工具链，缺什么直接列出来，不进入编译；
#   2. 编译过程 stdout/stderr 全量落盘，失败行、警告行单独提取；
#   3. 产物给绝对路径 + 字节数 + SHA256，成败由退出码表达（0 通过 / 1 编译失败 / 2 缺工具链）。
# `-Json` 时 stdout 只有一个 JSON 对象，进度一律走 stderr，方便直接管道给 jq 或解析。
#
# 用法：
#   .\tools\build.ps1                          两条骨架线都编
#   .\tools\build.ps1 -Line 模块基线            只编 zip 线
#   .\tools\build.ps1 -Line LSP骨架 -Clean      只编 LSP 线，先清 build\
#   .\tools\build.ps1 -Root .\modules\autoegress   编指定模块目录（按结构自动判线）
#   .\tools\build.ps1 -PreflightOnly            只查工具链，不落包（相当于 dry-run）
#   .\tools\build.ps1 -Json | ConvertFrom-Json  给 AI 的形态
#
# 只说编译与落包，不装机、不上传：装机走 deploy.ps1，上传一律人工确认。

param(
    [ValidateSet('all', '模块基线', 'LSP骨架')]
    [string]$Line = 'all',
    [string]$Root = '',
    [switch]$NoBump,
    [switch]$Clean,
    [switch]$Json,
    [switch]$PreflightOnly,
    [int]$TimeoutSec = 1800
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$repo = Split-Path -Parent $PSScriptRoot
$psExe = (Get-Process -Id $PID).Path
$ts = Get-Date

# ---------- 输出：JSON 模式进度走 stderr，stdout 留给单个 JSON 对象 ----------
function Say([string]$msg) {
    if ($Json) { [Console]::Error.WriteLine($msg) } else { Write-Output $msg }
}

# ---------- 认线：有 module.prop 是 zip 线，有 xposed 结构是 LSP 线 ----------
function Get-Kind([string]$dir) {
    if (Test-Path -LiteralPath (Join-Path $dir 'module.prop')) { return 'zip' }
    if (Test-Path -LiteralPath (Join-Path $dir 'AndroidManifest.xml')) { return 'lsp' }
    $sh = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.java' -File -ErrorAction SilentlyContinue)
    if ($sh.Count -gt 0) { return 'lsp' }
    return 'unknown'
}

# ---------- 工具链探测：按线给不同的清单，缺项一律列出来 ----------
function Get-Required([string]$kind) {
    $tc = 'D:\AndroidToolchain'
    if ($env:ANDROID_TOOLCHAIN) { $tc = $env:ANDROID_TOOLCHAIN }
    if ($kind -eq 'zip') {
        # zip 线只用 PowerShell 自带的 Compress-Archive，没有外部依赖
        return @()
    }
    if ($kind -eq 'lsp') {
        $bt = Join-Path $tc 'android-14'
        $plat = Join-Path $tc 'android-34\android.jar'
        $jdkBin = $null
        $jdkRoot = Get-ChildItem -LiteralPath $tc -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like 'jdk-17*' } | Select-Object -First 1
        if ($jdkRoot) { $jdkBin = Join-Path $jdkRoot.FullName 'bin' }
        $list = New-Object System.Collections.Generic.List[string]
        foreach ($f in @('aapt2.exe', 'd8.bat', 'zipalign.exe', 'apksigner.bat')) {
            $p = Join-Path $bt $f
            if (-not (Test-Path -LiteralPath $p)) { $list.Add($p) }
        }
        if ($jdkBin) {
            foreach ($f in @('javac.exe', 'jar.exe', 'keytool.exe')) {
                $p = Join-Path $jdkBin $f
                if (-not (Test-Path -LiteralPath $p)) { $list.Add($p) }
            }
        } else {
            $list.Add((Join-Path $tc 'jdk-17*'))
        }
        if (-not (Test-Path -LiteralPath $plat)) { $list.Add($plat) }
        return $list.ToArray()
    }
    return @('无法判断这条线属于 zip 还是 lsp：目录里既没有 module.prop，也没有 AndroidManifest.xml / *.java')
}

# ---------- 目标列表 ----------
$targets = New-Object System.Collections.Generic.List[object]
if ($Root) {
    if (-not (Test-Path -LiteralPath $Root)) { throw "目录不存在: $Root" }
    $full = (Resolve-Path -LiteralPath $Root).Path
    $targets.Add([pscustomobject]@{ Name = (Split-Path -Leaf $full); Dir = $full; Kind = (Get-Kind $full) })
} else {
    $lines = @()
    if ($Line -eq 'all') { $lines = @('模块基线', 'LSP骨架') } else { $lines = @($Line) }
    foreach ($l in $lines) {
        $d = Join-Path $repo $l
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $targets.Add([pscustomobject]@{ Name = $l; Dir = $d; Kind = (Get-Kind $d) })
    }
}

if ($targets.Count -eq 0) { throw "没有找到可编译的目标（仓库根: $repo）" }

$results = New-Object System.Collections.Generic.List[object]
$overallExit = 0

foreach ($t in $targets) {
    $b = Join-Path $t.Dir 'build.ps1'
    $entry = [ordered]@{
        name      = $t.Name
        dir       = $t.Dir
        kind      = $t.Kind
        preflight = $null
        build     = $null
        artifacts = @()
        verdict   = 'skip'
    }

    $missing = @(Get-Required $t.Kind)
    $entry.preflight = [ordered]@{ ok = ($missing.Count -eq 0); missing = $missing }

    if (-not (Test-Path -LiteralPath $b)) {
        Say "[跳过] $($t.Name)：没有 build.ps1"
        $entry.verdict = 'skip'
        $results.Add([pscustomobject]$entry)
        continue
    }

    if ($missing.Count -gt 0) {
        Say "[缺工具链] $($t.Name)：$($missing.Count) 项"
        foreach ($m in $missing) { Say "    $m" }
        $entry.verdict = 'no-toolchain'
        if ($overallExit -lt 2) { $overallExit = 2 }
        $results.Add([pscustomobject]$entry)
        continue
    }

    if ($PreflightOnly) {
        Say "[预检通过] $($t.Name)（$($t.Kind)）"
        $entry.verdict = 'preflight-ok'
        $results.Add([pscustomobject]$entry)
        continue
    }

    # ---------- 执行：子进程 + 超时，输出全量落临时文件 ----------
    $buildArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $b)
    if ($NoBump) { $buildArgs += '-NoBump' }
    # 模块基线 的 build.ps1 没有 -Clean，只有 LSP 线有；乱传会被参数绑定拒掉
    if ($Clean -and $t.Kind -eq 'lsp') { $buildArgs += '-Clean' }

    $outFile = Join-Path ([IO.Path]::GetTempPath()) ("build_" + [guid]::NewGuid().ToString('N') + ".out")
    $errFile = Join-Path ([IO.Path]::GetTempPath()) ("build_" + [guid]::NewGuid().ToString('N') + ".err")
    $t0 = Get-Date
    $exit = 1
    $timeoutHit = $false

    Say "[编译] $($t.Name)（$($t.Kind)）"
    try {
        $proc = Start-Process -FilePath $psExe -ArgumentList $buildArgs -WorkingDirectory $t.Dir `
            -RedirectStandardOutput $outFile -RedirectStandardError $errFile -PassThru -NoNewWindow
        if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
            $timeoutHit = $true
            try { $proc.Kill() } catch { }
            Say "[超时] $($t.Name)：超过 $TimeoutSec 秒，已终止"
        } else {
            $exit = $proc.ExitCode
        }
    } catch {
        [Console]::Error.WriteLine("启动失败: " + $_.Exception.Message)
        $exit = 1
    }

    $secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    $outLines = @()
    if (Test-Path -LiteralPath $outFile) { $outLines = @(Get-Content -LiteralPath $outFile) }
    $errLines = @()
    if (Test-Path -LiteralPath $errFile) { $errLines = @(Get-Content -LiteralPath $errFile) }
    $allLines = @($outLines) + @($errLines)

    $failLines = @($allLines | Where-Object { $_ -match '\[\s*FAIL\s*\]|\[失败\]|\[错误\]|throw|异常|缺少|未通过' } | Select-Object -First 20)
    $warnLines = @($allLines | Where-Object { $_ -match '\[WARN\]|\[警告\]' } | Select-Object -First 20)
    # 失败原因在 check.ps1 的 stdout 里，异常栈在 stderr 里；两段分开留，别让栈把原因挤掉
    $tail = @($outLines | Where-Object { "$_" -match '\S' } | Select-Object -Last 20)
    $errTail = @($errLines | Where-Object { "$_" -match '\S' } | Select-Object -Last 10)

    # ---------- 产物：本次运行期间写出来的包 ----------
    $artifacts = @()
    $dist = Join-Path $t.Dir 'dist'
    if (Test-Path -LiteralPath $dist) {
        $artifacts = @(Get-ChildItem -LiteralPath $dist -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $t0.AddSeconds(-1) -and $_.Extension -in @('.zip', '.apk') } |
            ForEach-Object {
                [pscustomobject]@{
                    path      = $_.FullName
                    sizeBytes = $_.Length
                    sha256    = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower()
                }
            })
    }

    $entry.build = [ordered]@{
        exit       = $exit
        seconds    = $secs
        timeout    = $timeoutHit
        failLines  = $failLines
        warnLines  = $warnLines
        tail       = $tail
        errTail    = $errTail
    }
    $entry.artifacts = $artifacts

    if ($exit -eq 0 -and -not $timeoutHit) {
        $entry.verdict = 'pass'
        Say "[通过] $($t.Name)  用时 ${secs}s  产物 $($artifacts.Count) 个"
        foreach ($a in $artifacts) { Say ("     " + $a.path + "  " + $a.sizeBytes + "B") }
    } else {
        $entry.verdict = 'fail'
        if ($overallExit -lt 1) { $overallExit = 1 }
        Say "[失败] $($t.Name)  exit=$exit  用时 ${secs}s"
        foreach ($f in $failLines) { Say "     $f" }
    }

    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $errFile) { Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue }

    $results.Add([pscustomobject]$entry)
}

$modeName = 'build'
if ($PreflightOnly) { $modeName = 'preflight' }

$doc = [ordered]@{
    tool       = 'tools/build.ps1'
    schema     = 1
    ts         = $ts.ToString('yyyy-MM-ddTHH:mm:ss')
    repo       = $repo
    mode       = $modeName
    exitCode   = $overallExit
    targets    = $results
}

if ($Json) {
    $doc | ConvertTo-Json -Depth 8 -Compress
} else {
    Say ''
    Say ("== 汇总：{0} 个目标，退出码 {1}" -f $results.Count, $overallExit)
    foreach ($r in $results) { Say ("   {0,-8} {1,-12} {2}" -f $r.name, $r.verdict, $r.kind) }
}

exit $overallExit