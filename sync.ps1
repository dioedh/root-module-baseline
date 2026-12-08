# 一键同步：提交 → 拉取 → 推送
# 用法: .\sync.ps1                     提交信息自动带时间
#       .\sync.ps1 -Msg "xxx: 修复某问题"
param([string]$Msg)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
Set-Location -LiteralPath $root

$credFile = 'D:\工作流目录\.credentials\github.txt'
if (-not (Test-Path -LiteralPath $credFile)) { throw "缺少令牌文件: $credFile" }
$tok = (Get-Content -LiteralPath $credFile -Raw).Trim()
if (-not $tok) { throw "令牌文件为空: $credFile" }
$url = "https://dioedh:$tok@github.com/dioedh/magisk-module-baseline.git"

# 1) 提交
git add -A
$st = git status --porcelain
if (-not $st) {
    Write-Output '[跳过] 没有改动'
} else {
    if (-not $Msg) { $Msg = 'sync ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') }
    git commit -q -m $Msg
    Write-Output "[提交] $Msg"
}

# 2) 拉取（rebase 保持线性，autostash 防冲突丢改动）
git pull --rebase --autostash $url main 2>&1 | Select-Object -Last 3

# 3) 推送
git push $url main 2>&1 | Select-Object -Last 3
Write-Output "[同步完成] $(git log -1 --format='%h %s')"
