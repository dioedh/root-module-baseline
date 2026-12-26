# 托盘：PC 线唯一的交互面。四项固定顺序：状态行（只读）→ 开机自启 → 启动后自动启动 <功能名> → 手动关闭。
# 不许主窗口、不许 ShowDialog、不许弹气泡通知。

function Get-TrayStatus([hashtable]$Context) {
    if (Test-Feature -DataDir $Context.DataDir) { return ('运行中 · ' + $Context.Feature) }
    return ('已停止 · ' + $Context.Feature)
}

function New-AutostartCommand([string]$AppPath) {
    $ps = (Get-Process -Id $PID).Path
    return ('"' + $ps + '" -NoProfile -WindowStyle Hidden -File "' + $AppPath + '"')
}

function Start-Tray([hashtable]$Context) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $dataDir = $Context.DataDir
    $cmd = New-AutostartCommand $Context.AppPath

    $ni = New-Object System.Windows.Forms.NotifyIcon
    $ni.Icon = [System.Drawing.SystemIcons]::Application
    $ni.Text = $Context.Title
    $ni.Visible = $true

    $menu = New-Object System.Windows.Forms.ContextMenuStrip

    $miStatus = New-Object System.Windows.Forms.ToolStripMenuItem
    $miStatus.Enabled = $false
    $menu.Items.Add($miStatus) | Out-Null

    $miAutostart = New-Object System.Windows.Forms.ToolStripMenuItem
    $miAutostart.Text = '开机自启'
    $menu.Items.Add($miAutostart) | Out-Null

    $miFeature = New-Object System.Windows.Forms.ToolStripMenuItem
    $miFeature.Text = ('启动后自动启动 ' + $Context.Feature)
    $menu.Items.Add($miFeature) | Out-Null

    $miClose = New-Object System.Windows.Forms.ToolStripMenuItem
    $miClose.Text = '手动关闭'
    $menu.Items.Add($miClose) | Out-Null

    # 菜单每次拉开都按「注册表实际值 + 配置文件」重算，不缓存开关状态
    $refresh = {
        $miStatus.Text = (Get-TrayStatus $Context)
        $miAutostart.Checked = (Get-Autostart -Id $Context.Id)
        $miFeature.Checked = [bool](Read-Config -DataDir $dataDir).autoStartFeature
    }
    & $refresh
    $menu.add_Opening($refresh)

    $miAutostart.add_Click({
        $on = -not (Get-Autostart -Id $Context.Id)
        [void](Set-Autostart -Id $Context.Id -CommandLine $cmd -On $on)
        Write-Log -DataDir $dataDir -Level 'info' -Msg ('开机自启 -> ' + $on)
        & $refresh
    })

    $miFeature.add_Click({
        $c = Read-Config -DataDir $dataDir
        $c.autoStartFeature = -not [bool]$c.autoStartFeature
        Save-Config -DataDir $dataDir -Config $c
        Write-Log -DataDir $dataDir -Level 'info' -Msg ('启动后自动启动 -> ' + [bool]$c.autoStartFeature)
        & $refresh
    })

    # 手动关闭 = 停功能 → 还原系统状态 → 撤图标 → 放句柄 → 退进程，一条链走完
    $miClose.add_Click({
        try { Stop-Feature -DataDir $dataDir } catch { Write-Log -DataDir $dataDir -Level 'error' -Msg ('停功能失败：' + $_.Exception.Message) }
        try { [void](Restore-Snapshot -DataDir $dataDir -Name 'proxy') } catch { Write-Log -DataDir $dataDir -Level 'error' -Msg ('还原状态失败：' + $_.Exception.Message) }
        Write-Log -DataDir $dataDir -Level 'info' -Msg '手动关闭：已停功能并退出'
        $ni.Visible = $false
        $ni.Dispose()
        if ($Context.Gate) { $Context.Gate.Dispose() }
        [System.Windows.Forms.Application]::Exit()
    })

    $ni.ContextMenuStrip = $menu
    [System.Windows.Forms.Application]::Run()
}
