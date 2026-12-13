# LSP骨架 构建脚本（Modern Xposed API 102）
#   产物：dist\lsp-baseline.apk
#   依赖：D:\AndroidToolchain（aapt2 / d8 / zipalign / apksigner + JDK17 + android-34 android.jar）
#   唯一外部依赖 io.github.libxposed:api 的 aar 首次构建自动下载到 deps\（deps 不入库）
#
# 用法：
#   .\build.ps1                 完整重建
#   .\build.ps1 -Clean          先清 build\
#   .\build.ps1 -Run            构建后直接安装到手机
#   .\build.ps1 -Bump           构建前递增版本（versionName 进位、versionCode +1 并写回清单）
#   .\build.ps1 -NoBump         显式关闭递增（批量脚本里覆盖）
#
# 默认不递增：这是骨架母版，每打一次包就改版本号，下次 new-module 建出来的
# 模块一出生版本就是脏的。要发版时显式 -Bump。
param(
    [switch]$Clean,
    [switch]$Run,
    [switch]$Bump,
    [switch]$NoBump,
    [string]$Toolchain = 'D:\AndroidToolchain',
    [string]$Adb       = '',
    [string]$Device    = '',
    [string]$KsPass    = 'lspbaseline'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$API_VER   = '102.0.0'
$PKG       = 'com.baseline.lsp'
$ENTRY     = 'com.baseline.lsp.MainHook'
$ALIAS     = 'lspbaseline'
$OUT_NAME  = 'lsp-baseline.apk'

$BT   = Join-Path $Toolchain 'android-14'
$JDK  = Join-Path $Toolchain "jdk-17.0.21.1+2\bin"
$PLAT = Join-Path $Toolchain 'android-34\android.jar'
$AAR  = Join-Path $PSScriptRoot "deps\api-$API_VER.aar"
$LIB  = Join-Path $PSScriptRoot 'deps\api-classes.jar'

# d8.bat 依赖 JAVA_HOME，必须在本进程内设好
$env:JAVA_HOME = Join-Path $Toolchain 'jdk-17.0.21.1+2'
$env:PATH = "$JDK;$env:PATH"

# ---------- 0. 环境校验 ----------
foreach ($p in @(
    (Join-Path $BT 'aapt2.exe'), (Join-Path $BT 'd8.bat'),
    (Join-Path $BT 'zipalign.exe'), (Join-Path $BT 'apksigner.bat'),
    (Join-Path $JDK 'javac.exe'), (Join-Path $JDK 'jar.exe'),
    (Join-Path $JDK 'keytool.exe'), $PLAT)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "缺少构建依赖: $p" }
}

# 末位加 1，段值超过 9 就归零向高位进。最高位没有上限：9.9.9 -> 10.0.0，
# 段数不变——不额外加一段（1.0.0.0 这种版本没人认得，也排不进正常版本序列）。
function Bump-Version([string]$v) {
    $parts = New-Object System.Collections.Generic.List[int]
    foreach ($p in ($v -split '\.')) { $parts.Add([int]$p) }
    for ($i = $parts.Count - 1; $i -ge 0; $i--) {
        $n = $parts[$i] + 1
        if ($n -le 9 -or $i -eq 0) { $parts[$i] = $n; return ($parts -join '.') }
        $parts[$i] = 0
    }
}

# ---------- 0. 版本递增（可选） ----------
$maniFile = Join-Path $PSScriptRoot 'AndroidManifest.xml'
if ($Bump -and -not $NoBump) {
    $mtxt = Get-Content -LiteralPath $maniFile -Raw -Encoding UTF8
    if ($mtxt -notmatch 'android:versionName="([^"]+)"') { throw 'AndroidManifest.xml 里没有 versionName，无法递增' }
    $oldVn = $Matches[1]
    if ($mtxt -notmatch 'android:versionCode="(\d+)"') { throw 'AndroidManifest.xml 里没有 versionCode，无法递增' }
    $oldVc = $Matches[1]

    $bare = $oldVn -replace '^v', ''
    if ($bare -notmatch '^\d+(\.\d+)*$') { throw "versionName 不是点分数字：$oldVn（先手动改成 1.0.0 这种）" }
    $newBare = Bump-Version $bare
    $newVc = [int64]$oldVc + 1
    $newVn = if ($oldVn -match '^v') { "v$newBare" } else { $newBare }

    $mtxt = $mtxt -replace ('android:versionName="' + [regex]::Escape($oldVn) + '"'), "android:versionName=`"$newVn`""
    $mtxt = $mtxt -replace ('android:versionCode="' + $oldVc + '"'), "android:versionCode=`"$newVc`""
    # 无 BOM 写回：带 BOM 会让整个文件的字节都变，diff 里看不出真正改了哪两行
    [IO.File]::WriteAllText($maniFile, $mtxt, (New-Object Text.UTF8Encoding($false)))
    Write-Output "[版本] $oldVn ($oldVc) -> $newVn ($newVc)"
}

# ---------- 0. 静态一致性检查 ----------
# 用子进程跑：check.ps1 里的 exit 会终止调用方脚本，直接 & 调用会把构建一起退出
$check = Join-Path $PSScriptRoot 'tools\check.ps1'
if (Test-Path -LiteralPath $check) {
    $psExe = (Get-Process -Id $PID).Path
    & $psExe -NoProfile -File $check -Root $PSScriptRoot
    if ($LASTEXITCODE -ne 0) { throw '静态检查未通过，停止构建' }
} else {
    Write-Output '[0/6] 未找到 tools\check.ps1，跳过静态检查'
}

# ---------- 1. 准备 api 依赖（仅编译期，不进 APK） ----------
if (-not (Test-Path -LiteralPath $AAR)) {
    Write-Output "[1/6] 下载 libxposed api $API_VER"
    New-Item -ItemType Directory -Force -Path (Split-Path $AAR) | Out-Null
    $url = "https://repo1.maven.org/maven2/io/github/libxposed/api/$API_VER/api-$API_VER.aar"
    Invoke-WebRequest -Uri $url -OutFile $AAR -TimeoutSec 90
} else {
    Write-Output "[1/6] 依赖已存在"
}
if (-not (Test-Path -LiteralPath $LIB)) {
    $tmp = Join-Path $PSScriptRoot 'build\_aar'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    Expand-Archive -LiteralPath $AAR -DestinationPath $tmp -Force
    Copy-Item (Join-Path $tmp 'classes.jar') $LIB -Force
}
if (-not (Test-Path -LiteralPath $LIB)) { throw "无法从 aar 解出 classes.jar" }

Set-Location $PSScriptRoot
if ($Clean) {
    if (Test-Path 'build') { Remove-Item 'build' -Recurse -Force }
    # dist 也一起清，否则旧的 .idsig / 旧版本包会残留在产物目录里
    if (Test-Path 'dist') { Get-ChildItem 'dist' -File | Remove-Item -Force }
}
foreach ($d in @('build\res', 'build\classes', 'build\dex', 'build\apk', 'dist')) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# ---------- 2. 编译资源 ----------
Write-Output '[2/6] aapt2 compile + link'
& (Join-Path $BT 'aapt2.exe') compile --dir res -o build\res.zip
if ($LASTEXITCODE -ne 0) { throw 'aapt2 compile 失败' }

& (Join-Path $BT 'aapt2.exe') link -o build\base.apk -I $PLAT `
    --manifest AndroidManifest.xml `
    --min-sdk-version 26 --target-sdk-version 34 `
    build\res.zip
if ($LASTEXITCODE -ne 0) { throw 'aapt2 link 失败' }

# ---------- 3. 编译 Java -> dex ----------
Write-Output '[3/6] javac + d8'
$javaFiles = Get-ChildItem java -Recurse -Filter *.java |
    ForEach-Object { $_.FullName.Substring($PWD.Path.Length + 1) }
if (-not $javaFiles) { throw 'java\ 下没有源文件' }

$javacArgs = @(
    '-encoding', 'UTF-8', '-source', '8', '-target', '8',
    '-bootclasspath', $PLAT, '-classpath', $LIB,
    '-d', 'build\classes'
) + $javaFiles
& (Join-Path $JDK 'javac.exe') @javacArgs
if ($LASTEXITCODE -ne 0) { throw 'javac 失败' }

& (Join-Path $JDK 'jar.exe') cf build\classes.jar -C build\classes .
if ($LASTEXITCODE -ne 0) { throw 'jar 打包失败' }

& (Join-Path $BT 'd8.bat') --release --min-api 26 --lib $PLAT --output build\dex build\classes.jar
if (-not (Test-Path 'build\dex\classes.dex')) { throw 'd8 未产出 classes.dex' }

# ---------- 4. 组装 APK ----------
Write-Output '[4/6] 组装 APK（dex + META-INF/xposed）'
Copy-Item build\base.apk build\apk\unsigned.apk -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open((Join-Path $PWD 'build\apk\unsigned.apk'), 'Update')
try {
    $dex = $zip.CreateEntry('classes.dex', 'Optimal')
    $dst = $dex.Open()
    $src = [System.IO.File]::OpenRead((Join-Path $PWD 'build\dex\classes.dex'))
    $src.CopyTo($dst); $src.Close(); $dst.Close()

    # Modern API 靠这三个文件识别模块，必须在签名之前写进去
    foreach ($f in @('java_init.list', 'module.prop', 'scope.list')) {
        $srcPath = Join-Path $PWD "META-INF\xposed\$f"
        if (-not (Test-Path -LiteralPath $srcPath)) { throw "缺少 META-INF\xposed\$f" }
        $entry = $zip.CreateEntry("META-INF/xposed/$f", 'Optimal')
        $es = $entry.Open()
        $bytes = [System.IO.File]::ReadAllBytes($srcPath)
        $es.Write($bytes, 0, $bytes.Length)
        $es.Close()
    }
} finally {
    $zip.Dispose()
}

# ---------- 5. 对齐 ----------
Write-Output '[5/6] zipalign'
& (Join-Path $BT 'zipalign.exe') -f -p 4 build\apk\unsigned.apk build\apk\aligned.apk
if ($LASTEXITCODE -ne 0) { throw 'zipalign 失败' }

# ---------- 6. 签名 ----------
Write-Output '[6/6] 签名'
$ks = Join-Path $PSScriptRoot "$ALIAS.jks"
if (-not (Test-Path -LiteralPath $ks)) {
    & (Join-Path $JDK 'keytool.exe') -genkeypair -keystore $ks -alias $ALIAS `
        -keyalg RSA -keysize 2048 -validity 10950 `
        -storepass $KsPass -keypass $KsPass `
        -dname "CN=$ALIAS, OU=lsp, O=baseline, L=NA, ST=NA, C=CN" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'keytool 生成密钥失败' }
}
$out = Join-Path $PWD "dist\$OUT_NAME"
& (Join-Path $BT 'apksigner.bat') sign --ks $ks --ks-key-alias $ALIAS `
    --ks-pass "pass:$KsPass" --key-pass "pass:$KsPass" `
    --v4-signing-enabled false `
    --out $out build\apk\aligned.apk
if ($LASTEXITCODE -ne 0) { throw 'apksigner 签名失败' }

& (Join-Path $BT 'apksigner.bat') verify $out | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'apksigner 校验失败' }

$kb = [math]::Round((Get-Item $out).Length / 1KB, 1)
Write-Output "构建完成: $out ($kb KB)"

if ($Run) {
    # 骨架不绑定某台机器：adb 与设备都在运行时解析，多设备必须显式 -Device，避免装错目标
    if ([string]::IsNullOrWhiteSpace($Adb)) {
        $cands = @(
            (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'),
            'C:\Users\83845\platform-tools\adb.exe'
        )
        $Adb = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $Adb) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $Adb = $c.Source } }
    }
    if (-not $Adb -or -not (Test-Path -LiteralPath $Adb)) { throw '找不到 adb.exe，用 -Adb 指定路径' }
    $online = @(& $Adb devices 2>&1 | ForEach-Object { if ("$_" -match '^(\S+)\s+device\s*$') { $Matches[1] } })
    if ([string]::IsNullOrWhiteSpace($Device)) {
        if ($online.Count -eq 1) { $Device = $online[0] }
        elseif ($online.Count -eq 0) { throw '没有在线设备，先 adb connect' }
        else { throw ("有多台设备，用 -Device 指定：" + ($online -join ', ')) }
    } elseif ($online -notcontains $Device) { throw "设备 $Device 不在线：$($online -join ', ')" }
    & $Adb -s $Device install -r $out
}
