# 业务内核占位：真搬加速模块时，只替换 Start-Feature / Stop-Feature 两个函数，
# 不要把配置、日志、托盘、自启、状态快照的逻辑改到这一层来（那四样各在各的文件里）。

function Test-Feature([string]$DataDir) {
    return (Test-Path -LiteralPath (Join-Path $DataDir 'feature.on'))
}

function Start-Feature([string]$DataDir) {
    if (Test-Feature $DataDir) { return $true }
    Set-Content -LiteralPath (Join-Path $DataDir 'feature.on') -Value ((Get-Date).ToString('o')) -Encoding UTF8
    return $true
}

function Stop-Feature([string]$DataDir) {
    Remove-Item -LiteralPath (Join-Path $DataDir 'feature.on') -Force -ErrorAction SilentlyContinue
}
