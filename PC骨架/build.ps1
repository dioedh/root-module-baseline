# PC 线出包：产物只进 dist\，命名 pc-<id>-<version>.zip，历史包全留（不删旧包）。
# 只出包，不启动、不装、不上传。
# suite: 1
param(
    [switch]$NoBump,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

function Say([string]$m) {
    if ($Json) { [Console]::Error.WriteLine($m) } else { [Console]::Out.WriteLine($m) }
}

$root = $PSScriptRoot
$mfPath = Join-Path $root 'pc.json'
if (-not (Test-Path -LiteralPath $mfPath)) { throw "缺 pc.json: $mfPath" }
$mf = Get-Content -LiteralPath $mfPath -Raw -Encoding UTF8 | ConvertFrom-Json

$entry = Join-Path $root ([string]$mf.entry)
if (-not (Test-Path -LiteralPath $entry)) { throw "缺入口文件: $entry" }

# 出包前先过语法：一个 .ps1 解析不过就别出包
$bad = @()
foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1' -File)) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
    if ($errs -and $errs.Count -gt 0) { $bad += ($f.Name + ': ' + $errs[0].Message) }
}
if ($bad.Count -gt 0) {
    foreach ($b in $bad) { Say ("[语法错] " + $b) }
    exit 1
}

$dist = Join-Path $root 'dist'
if (-not (Test-Path -LiteralPath $dist)) { New-Item -ItemType Directory -Path $dist -Force | Out-Null }
$zip = Join-Path $dist ('pc-' + $mf.id + '-' + $mf.version + '.zip')

$stage = Join-Path ([IO.Path]::GetTempPath()) ('pcstage_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage -Force | Out-Null
try {
    Copy-Item -LiteralPath $mfPath -Destination $stage
    Copy-Item -LiteralPath (Join-Path $root 'src') -Destination $stage -Recurse
    foreach ($extra in @('Start.cmd', 'README.md')) {
        $p = Join-Path $root $extra
        if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $stage }
    }
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
}

$len = (Get-Item -LiteralPath $zip).Length
$sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()

if ($Json) {
    [pscustomobject]@{
        id       = [string]$mf.id
        version  = [string]$mf.version
        path     = $zip
        bytes    = $len
        sha256   = $sha
    } | ConvertTo-Json -Depth 4 -Compress
} else {
    Say ("[出包] " + $zip)
    Say ("[大小] " + $len + " 字节")
    Say ("[SHA256] " + $sha)
}
exit 0
