# 从骨架新建一个独立模块
# 用法:
#   .\new-module.ps1 -Id mymodule
#   .\new-module.ps1 -Id mymodule -Name "我的模块" -Desc "模块说明" -Author "dioedh"
#
# 做的事：校验 id → 查重 → 复制骨架 → 改 module.prop → 重置版本与 changelog
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Id,
    [string]$Name = '',
    [string]$Desc = '',
    [string]$Author = '作者'
)

$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
$tpl = Join-Path $repo '模块基线'
$mods = Join-Path $repo 'modules'

if (-not (Test-Path -LiteralPath $tpl)) { throw "找不到骨架目录：$tpl" }

# ---- 1. id 合法性 ----
# Magisk 用 id 作为模块目录名，非法字符会导致安装期就失败或目录错乱。
# 必须用 -cnotmatch（区分大小写）：-notmatch 默认忽略大小写，
# 会让 "Bad_Id" 这种带大写的 id 蒙混过关。
if ($Id -cnotmatch '^[a-z][a-z0-9._-]*$') {
    throw "id 不合法：$Id`n要求：小写字母开头，只允许 a-z 0-9 . _ -"
}
if ($Id.Length -gt 32) { throw "id 过长（上限 32 字符）：$Id" }
if ($Id -match '\.\.') { throw "id 不能包含 ..：$Id" }

# ---- 2. 目标不能已存在（绝不覆盖）----
if (-not (Test-Path -LiteralPath $mods)) { New-Item -ItemType Directory -Path $mods | Out-Null }
$dest = Join-Path $mods $Id
if (Test-Path -LiteralPath $dest) {
    throw "模块已存在，拒绝覆盖：$dest`n要重建请先自行删除该目录"
}

# ---- 3. 全仓 id 唯一性（这是最关键的一步）----
# 两个模块同 id 会装到同一个 /data/adb/modules/<id>，后装的直接覆盖前一个
$props = @()
$tplProp = Join-Path $tpl 'module.prop'
if (Test-Path -LiteralPath $tplProp) { $props += $tplProp }
Get-ChildItem -LiteralPath $mods -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $p = Join-Path $_.FullName 'module.prop'
    if (Test-Path -LiteralPath $p) { $props += $p }
}

$taken = @{}
foreach ($pf in $props) {
    foreach ($l in (Get-Content -LiteralPath $pf -Encoding UTF8)) {
        if ($l -match '^\s*id\s*=\s*(.+?)\s*$') {
            $v = $Matches[1]
            if (-not $taken.ContainsKey($v)) { $taken[$v] = $pf }
        }
    }
}
if ($taken.ContainsKey($Id)) {
    throw "id 已被占用：$Id（来自 $($taken[$Id])）`n换一个 id，否则两个模块会互相覆盖"
}

# ---- 4. 默认文案 ----
if ([string]::IsNullOrWhiteSpace($Name)) { $Name = $Id }
if ([string]::IsNullOrWhiteSpace($Desc)) { $Desc = "$Name 模块" }

# ---- 5. 复制骨架（排除打包产物）----
Copy-Item -LiteralPath $tpl -Destination $dest -Recurse -Force
$oldDist = Join-Path $dest 'dist'
if (Test-Path -LiteralPath $oldDist) { Remove-Item -LiteralPath $oldDist -Recurse -Force }

# ---- 6. 重写 module.prop ----
$propPath = Join-Path $dest 'module.prop'
if (-not (Test-Path -LiteralPath $propPath)) { throw "骨架里缺少 module.prop" }

$lines = Get-Content -LiteralPath $propPath -Encoding UTF8
$newLines = New-Object System.Collections.Generic.List[string]
foreach ($l in $lines) {
    if ($l -match '^\s*id\s*=')           { $newLines.Add("id=$Id") }
    elseif ($l -match '^\s*name\s*=')      { $newLines.Add("name=$Name") }
    elseif ($l -match '^\s*description\s*=') { $newLines.Add("description=$Desc") }
    elseif ($l -match '^\s*author\s*=')    { $newLines.Add("author=$Author") }
    elseif ($l -match '^\s*version\s*=')   { $newLines.Add('version=1.0.0') }
    elseif ($l -match '^\s*versionCode\s*=') { $newLines.Add('versionCode=1') }
    elseif ($l.Trim() -ne '')             { $newLines.Add($l) }
}
# module.prop 必须 LF 且无 BOM，否则 Magisk 解析失败
$text = ($newLines -join "`n") + "`n"
[IO.File]::WriteAllText($propPath, $text, (New-Object System.Text.UTF8Encoding($false)))

# ---- 7. 重置 changelog ----
$cl = Join-Path $dest 'changelog.md'
$clText = "# $Name`n`n## 1.0.0`n- 初始版本`n"
[IO.File]::WriteAllText($cl, $clText, (New-Object System.Text.UTF8Encoding($false)))

# ---- 8. 自检：新建的模块必须能通过自己的检查 ----
$check = Join-Path $dest 'tools\check.ps1'
if (-not (Test-Path -LiteralPath $check)) {
    Write-Output "[警告] 新模块里没有 tools\check.ps1，打包时会失败"
} else {
    # 必须用子进程跑：check.ps1 结尾有 exit，直接 & 调用会把本脚本一起退出，
    # 后面的报错信息根本执行不到，用户只看到退出码没有原因。
    $psExe = (Get-Process -Id $PID).Path
    & $psExe -NoProfile -File $check -Root $dest
    if ($LASTEXITCODE -ne 0) {
        throw "新模块未通过自检，见上面的失败项（目录已保留：$dest）"
    }
}

Write-Output ''
Write-Output "[完成] 新模块：$dest"
Write-Output "  id=$Id  name=$Name  version=1.0.0 (versionCode 1)"
Write-Output "  下一步：写业务逻辑 → .\build.ps1 打包"
