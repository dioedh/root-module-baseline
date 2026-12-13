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
$url = "https://dioedh:$tok@github.com/dioedh/root-module-baseline.git"

# 自动选出口：代理端口通就走代理，不通就直连。
# git 全局配置里可能写着 http.proxy=127.0.0.1:8080，代理软件一关就会
# 报 "Could not connect to server"，这里用 -c 显式覆盖，不依赖全局状态。
$proxyOk = $false
try {
    $proxyOk = (Test-NetConnection -ComputerName 127.0.0.1 -Port 8080 -WarningAction SilentlyContinue).TcpTestSucceeded
} catch { $proxyOk = $false }
if ($proxyOk) {
    $net = @('-c', 'http.proxy=http://127.0.0.1:8080', '-c', 'https.proxy=http://127.0.0.1:8080')
    Write-Output '[出口] 代理 127.0.0.1:8080'
} else {
    $net = @('-c', 'http.proxy=', '-c', 'https.proxy=')
    Write-Output '[出口] 直连（代理未运行）'
}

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
git @net pull --rebase --autostash $url main 2>&1 | Select-Object -Last 3
if ($LASTEXITCODE -ne 0) { throw "[失败] 拉取/rebase 未成功（退出码 $LASTEXITCODE），已停在推送之前" }

# 3) 推送
git @net push $url main 2>&1 | Select-Object -Last 3
if ($LASTEXITCODE -ne 0) { throw "[失败] 推送未成功（退出码 $LASTEXITCODE），远端没有更新" }
Write-Output "[同步完成] $(git log -1 --format='%h %s')"
