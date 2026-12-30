# 检测套件自检（反向探针）
# 用法: .\tools\selftest-check.ps1 [-Keep] [-Only <探针名>]
# 原理：把骨架复制到临时目录，逐个埋一个已知缺陷，跑 check.ps1，看它有没有点名。
# 判据改了却没跟上，这里会红；探针没红，说明判据已经失效。
param(
    [string]$Check = '',
    [switch]$Keep,
    [string]$Only = ''
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($Check)) { $Check = Join-Path $repo '模块基线\tools\check.ps1' }
if (-not (Test-Path -LiteralPath $Check)) { throw "找不到 check.ps1：$Check" }

$psExe = (Get-Process -Id $PID).Path
$skel = Join-Path $repo '模块基线'
$specs = @('大纲.md', '发布规范.md', 'CHANGELOG.md', 'README.md', 'AGENTS.md', '执行者约束.md')

# 每个探针：名字（必须含判据关键词，第 26 段按这些词查覆盖）、埋法、期望被点名的文本
$probes = @(
    @{ Name = '零引用文件'; Expect = '零引用文件'; Setup = {
            param($mod)
            New-Item -ItemType Directory -Force -Path (Join-Path $mod 'tools') > $null
            Set-Content -LiteralPath (Join-Path $mod 'tools\orphan_probe.sh') -Value '#!/system/bin/sh' -Encoding utf8
        } },
    @{ Name = 'shell 语法'; Expect = 'shell 语法错误'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'if [ 1 -eq 1 ; then' -Encoding utf8
        } },
    @{ Name = '单实例与 IPv6'; Expect = '双实例'; Setup = {
            param($mod)
            # 骨架 service.sh 现在自带目录锁（等开机完成那段），探针要先去掉它，
            # 否则"没有锁就必须报双实例"这条前提不成立，探针永远不触发
            Set-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'nohup sleep 60 >/dev/null 2>&1 &' -Encoding utf8
        } },
    @{ Name = 'IPv4 单栈未声明 v6'; Expect = '对 IPv6 没有任何处置'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'iptables -t nat -A OUTPUT -p udp --dport 53 -j REDIRECT --to-ports 5353' -Encoding utf8
        } },
    @{ Name = '声明仅 IPv4 不误判'; ExpectNot = '对 IPv6 没有任何处置'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'iptables -t nat -A OUTPUT -p udp --dport 53 -j REDIRECT --to-ports 5353' -Encoding utf8
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value '# 上游工具仅 IPv4，无 v6 出口' -Encoding utf8
        } },
    @{ Name = '卸载残留'; Expect = '缺少 uninstall.sh'; Setup = {
            param($mod)
            Remove-Item -LiteralPath (Join-Path $mod 'uninstall.sh') -Force
        } },
    @{ Name = '套层目录'; Expect = '同名目录套'; Setup = {
            param($mod)
            New-Item -ItemType Directory -Force -Path (Join-Path $mod 'common\common') > $null
            Set-Content -LiteralPath (Join-Path $mod 'common\common\placeholder') -Value '' -Encoding utf8
        } },
    @{ Name = '.tmp_ 临时产物'; Expect = '不属于仓库'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod '.tmp_probe') -Value 'x' -Encoding utf8
        } },
    @{ Name = '逆序变更记录'; Expect = '倒序'; Setup = {
            param($mod, $repoDir)
            $cl = Join-Path $repoDir 'CHANGELOG.md'
            if (Test-Path -LiteralPath $cl) {
                $cur = [IO.File]::ReadAllText($cl)
                [IO.File]::WriteAllText($cl, "## 2020-01-01`n`n- 探针塞进来的旧条目`n`n" + $cur, (New-Object Text.UTF8Encoding($false)))
            }
        } },
    @{ Name = 'Start-Sleep 空等'; Expect = '空等'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod 'tools\probe_sleep.ps1') -Value 'Start-Sleep -Seconds 8' -Encoding utf8
        } },
    @{ Name = '学习表机制'; Expect = '学习表'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value '# 学习表：把跑通的 IP 记下来，下次直接用' -Encoding utf8
        } },
    @{ Name = '两套并存实现'; Expect = '两套并存'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod 'service_old.sh') -Value '#!/system/bin/sh' -Encoding utf8
        } },    @{ Name = '跨模块写别人数据目录'; Expect = '碰到别的模块的数据目录'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'echo x > /data/adb/othermod/run/x.log' -Encoding utf8
        } },
    @{ Name = '自检链没被开机拉起'; Expect = '自检链不合规'; Setup = {
            param($mod)
            # 把开机钩子里的自检拉起整行删掉：模拟「检测只靠人在外面敲」
            $bp = Join-Path $mod 'boot-completed.sh'
            $txt = [IO.File]::ReadAllText($bp)
            $txt = [regex]::Replace($txt, '(?m)^\s*sh .*selfcheck\.sh.*\r?\n', '')
            [IO.File]::WriteAllText($bp, $txt, (New-Object Text.UTF8Encoding($false)))
        } },
    @{ Name = '真重启只归验收流程'; Expect = '真重启写进了非验收入口'; Setup = {
            param($mod)
            New-Item -ItemType Directory -Force -Path (Join-Path $mod 'tools') > $null
            Set-Content -LiteralPath (Join-Path $mod 'tools\probe_reboot.ps1') -Value '& $Adb -s $dev reboot' -Encoding utf8
        } },
    @{ Name = '铁律表制表符'; Expect = '制表符'; Setup = {
            param($mod, $repoDir)
            $sp = Join-Path $repoDir '发布规范.md'
            $txt = [IO.File]::ReadAllText($sp)
            $txt = [regex]::Replace($txt, '(?m)^\| R01 \|', ('| R01 |' + [char]9))
            [IO.File]::WriteAllText($sp, $txt, (New-Object Text.UTF8Encoding($false)))
        } },
    @{ Name = 'Start-Sleep 位置参数'; Expect = '空等'; Setup = {
            param($mod)
            New-Item -ItemType Directory -Force -Path (Join-Path $mod 'tools') > $null
            Set-Content -LiteralPath (Join-Path $mod 'tools\probe_sleep_pos.ps1') -Value 'Start-Sleep 8' -Encoding utf8
        } },
    @{ Name = '后台派生单实例'; Expect = '双实例'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'sleep 30 &' -Encoding utf8
        } },
    @{ Name = '常驻无内存看护'; Expect = '内存看护'; Setup = {
            param($mod)
            # 有锁（单实例过关）+ 无界常驻（没有次数上限）+ 没有 VmRSS：② 必须照样报 WARN，
            # 证明"一次性等待豁免内存看护"没把真常驻一起放过
            Set-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'mkdir lock.d 2>/dev/null' -Encoding utf8
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value '( while true; do sleep 5; done ) &' -Encoding utf8
        } },
    @{ Name = '设备命令传递'; Expect = '设备命令传递'; Setup = {
            param($mod)
            New-Item -ItemType Directory -Force -Path (Join-Path $mod 'tools') > $null
            Set-Content -LiteralPath (Join-Path $mod 'tools\probe_adb.ps1') -Value '& $adb shell "su -c ''id -u''"' -Encoding utf8
        } },
    @{ Name = '卸载不清数据'; Expect = '没清'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod 'uninstall.sh') -Value '#!/system/bin/sh\necho bye' -Encoding utf8
        } },
    @{ Name = 'service.d 脚本未回收'; Expect = 'service.d 脚本'; Setup = {
            param($mod)
            Set-Content -LiteralPath (Join-Path $mod 'uninstall.sh') -Value '#!/system/bin/sh\nrm -rf /data/adb/probe' -Encoding utf8
        } },
    @{ Name = 'tmp 释放未清'; Expect = '/data/local/tmp'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'echo x > /data/local/tmp/probe.tmp' -Encoding utf8
        } },
    @{ Name = '独立模块上传提醒'; Expect = '未上传仓库'; Setup = {
            param($mod, $top)
            $env:MODULE_SKELETON = $repo
            if (Test-Path -LiteralPath (Join-Path $top '大纲.md')) { Remove-Item -LiteralPath (Join-Path $top '大纲.md') -Force }
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=v9.9', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
            Set-Content -LiteralPath (Join-Path $mod '.upload-baseline') -Value '990' -Encoding ascii
        } },
    @{ Name = '有缺陷时上传提醒被压下'; Expect = '上传提醒压下'; Setup = {
            param($mod, $top)
            $env:MODULE_SKELETON = $repo
            if (Test-Path -LiteralPath (Join-Path $top '大纲.md')) { Remove-Item -LiteralPath (Join-Path $top '大纲.md') -Force }
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=v9.9', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
            Set-Content -LiteralPath (Join-Path $mod '.upload-baseline') -Value '990' -Encoding ascii
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'chmod 777 "$X" 2>/dev/null' -Encoding utf8
        } },
    @{ Name = '有缺陷不误报满版本催上传'; ExpectNot = '该把模块推上去了'; Setup = {
            param($mod, $top)
            $env:MODULE_SKELETON = $repo
            if (Test-Path -LiteralPath (Join-Path $top '大纲.md')) { Remove-Item -LiteralPath (Join-Path $top '大纲.md') -Force }
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=v9.9', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
            Set-Content -LiteralPath (Join-Path $mod '.upload-baseline') -Value '990' -Encoding ascii
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'chmod 777 "$X" 2>/dev/null' -Encoding utf8
        } },
    @{ Name = '编译入口手工打包'; Expect = '绕过统一入口手工打包'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            # 统一入口按契约装好（不然先被"缺入口"拦下，测不到手写打包这一支）
            $stub = "param([switch]`$Json, [switch]`$PreflightOnly)`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $stub -Encoding utf8
            $bp = "Compress-Archive -Path (Join-Path `$PWD '*') -DestinationPath (Join-Path `$PWD 'x.zip')"
            Set-Content -LiteralPath (Join-Path $top 'tools\bad-pack.ps1') -Value $bp -Encoding utf8
        } },
    @{ Name = 'bashism 相等比较'; Expect = 'shell 方言不兼容'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'if [ "$a" == "b" ]; then' -Encoding utf8
        } },
    @{ Name = 'awk 程序体不误伤'; ExpectNot = 'shell 方言不兼容'; Setup = {
            param($mod)
            $line = '_x=$(awk ''function h(c){return c} $2=="REDIRECT"{print $1}'' /proc/net/tcp 2>/dev/null)'
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value $line -Encoding utf8
        } },
    @{ Name = '世界可写权限位'; Expect = '世界可写'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'chmod 777 "$X" 2>/dev/null' -Encoding utf8
        } },
    @{ Name = '非 0755 权限位'; Expect = '非 0755'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'set_perm "$X" 0 0 0644' -Encoding utf8
        } },
    @{ Name = 'SELinux 上下文格式错'; Expect = 'SELinux 上下文格式错'; Setup = {
            param($mod)
            Add-Content -LiteralPath (Join-Path $mod 'service.sh') -Value 'chcon u:object_r:vendor_file "$X" 2>/dev/null' -Encoding utf8
        } },
    @{ Name = '工具清单镜像域名'; Expect = '域名不在 officialHosts'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            $bf = "param([switch]`$Json, [switch]`$PreflightOnly, [switch]`$FetchMissing)`n`$m = Get-Content (Join-Path `$PSScriptRoot 'toolchain.manifest.json')`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $bf -Encoding utf8
            $mj = '{"schema":1,"officialHosts":["dl.google.com"],"items":[{"id":"x","line":"apk","required":true,"url":"https://mirror.example.com/a.zip","size":1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","target":"t","probes":["t/a"]}]}'
            Set-Content -LiteralPath (Join-Path $top 'tools\toolchain.manifest.json') -Value $mj -Encoding utf8
        } },
    @{ Name = '工具清单校验值残缺'; Expect = 'sha256 不是 64 位'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            $bf = "param([switch]`$Json, [switch]`$PreflightOnly, [switch]`$FetchMissing)`n`$m = Get-Content (Join-Path `$PSScriptRoot 'toolchain.manifest.json')`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $bf -Encoding utf8
            $mj = '{"schema":1,"officialHosts":["dl.google.com"],"items":[{"id":"x","line":"apk","required":true,"url":"https://dl.google.com/a.zip","size":1,"sha256":"abc123","target":"t","probes":["t/a"]}]}'
            Set-Content -LiteralPath (Join-Path $top 'tools\toolchain.manifest.json') -Value $mj -Encoding utf8
        } },
    @{ Name = '缺工具补齐能力'; Expect = '缺工具补齐能力'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            $bf = "param([switch]`$Json, [switch]`$PreflightOnly)`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $bf -Encoding utf8
            $mj = '{"schema":1,"officialHosts":["dl.google.com"],"items":[{"id":"x","line":"apk","required":true,"url":"https://dl.google.com/a.zip","size":1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","target":"t","probes":["t/a"]}]}'
            Set-Content -LiteralPath (Join-Path $top 'tools\toolchain.manifest.json') -Value $mj -Encoding utf8
        } },
    @{ Name = '工具本体入仓'; Expect = '仓库里躺着工具本体'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            $bf = "param([switch]`$Json, [switch]`$PreflightOnly, [switch]`$FetchMissing)`n`$m = Get-Content (Join-Path `$PSScriptRoot 'toolchain.manifest.json')`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $bf -Encoding utf8
            $mj = '{"schema":1,"officialHosts":["dl.google.com"],"items":[{"id":"x","line":"apk","required":true,"url":"https://dl.google.com/a.zip","size":1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","target":"t","probes":["t/a"]}]}'
            Set-Content -LiteralPath (Join-Path $top 'tools\toolchain.manifest.json') -Value $mj -Encoding utf8
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'android-14') > $null
            Set-Content -LiteralPath (Join-Path $top 'android-14\aapt2.exe') -Value 'x' -Encoding utf8
        } },
    @{ Name = '工具清单合规不误伤'; ExpectNot = '工具清单不合规'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            $bf = "param([switch]`$Json, [switch]`$PreflightOnly, [switch]`$FetchMissing)`n`$m = Get-Content (Join-Path `$PSScriptRoot 'toolchain.manifest.json')`n`$overallExit = 0`nexit `$overallExit"
            Set-Content -LiteralPath (Join-Path $top 'tools\build.ps1') -Value $bf -Encoding utf8
            $mj = '{"schema":1,"officialHosts":["dl.google.com"],"items":[{"id":"x","line":"apk","required":true,"url":"https://dl.google.com/a.zip","size":1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","target":"t","probes":["t/a"]}]}'
            Set-Content -LiteralPath (Join-Path $top 'tools\toolchain.manifest.json') -Value $mj -Encoding utf8
        } },
    @{ Name = '转发器按骨架判覆盖面'; Expect = '骨架 selftest-check.ps1 覆盖面关键词齐全'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            Copy-Item -LiteralPath (Join-Path $repo 'tools\selftest-check.ps1') -Destination (Join-Path $top 'tools\selftest-check.ps1') -Force
            $fw = "# 薄包装转发器：探针只在骨架里`n& '$top\tools\selftest-check.ps1' -Check (Join-Path `$PSScriptRoot 'check.ps1')"
            Set-Content -LiteralPath (Join-Path $mod 'tools\selftest-check.ps1') -Value $fw -Encoding utf8
        } },
    @{ Name = '套件落后判失败'; Expect = '检测套件落后于骨架'; Setup = {
            param($mod, $top)
            # 同仓向上解析要求「大纲.md + 模块基线\tools\check.ps1」同目录；
            # 探针里的模块就是这个 模块基线，骨架会解析到模块自己那份，比对被跳过、永远漏检。
            # 所以：拿掉 大纲.md 让解析走 $env:MODULE_SKELETON，再放一份高套件的骨架过去。
            Remove-Item -LiteralPath (Join-Path $top '大纲.md') -Force -ErrorAction SilentlyContinue
            $sk = Join-Path $top 'skel\模块基线'
            New-Item -ItemType Directory -Force -Path (Join-Path $sk 'tools') > $null
            $src = [IO.File]::ReadAllText((Join-Path $mod 'tools\check.ps1'))
            $hi = [regex]::Replace($src, '(?m)^# suite:\s*\d+', '# suite: 99')
            [IO.File]::WriteAllText((Join-Path $sk 'tools\check.ps1'), $hi, (New-Object Text.UTF8Encoding($false)))
            $env:MODULE_SKELETON = Join-Path $top 'skel'
            $c = Join-Path $mod 'tools\check.ps1'
            $lo = [regex]::Replace($src, '(?m)^# suite:\s*\d+', '# suite: 1')
            [IO.File]::WriteAllText($c, $lo, (New-Object Text.UTF8Encoding($false)))
        } },    @{ Name = '权限根因 umask 缺失'; Expect = '权限根因'; Setup = {
            param($mod)
            $f = Join-Path $mod 'service.sh'
            $t = [IO.File]::ReadAllText($f)
            $t = [regex]::Replace($t, '(?m)^\s*umask\s+0[0-7]{2,3}\s*$', '')
            [IO.File]::WriteAllText($f, $t, (New-Object Text.UTF8Encoding($false)))
        } },
    @{ Name = '面板回环无令牌'; Expect = '面板鉴权'; Setup = {
            param($mod)
            $cgi = Join-Path $mod 'panel\cgi-bin'
            New-Item -ItemType Directory -Force -Path $cgi > $null
            [IO.File]::WriteAllText((Join-Path $cgi 'api'), "#!/system/bin/sh`n", (New-Object Text.UTF8Encoding($false)))
            [IO.File]::WriteAllText((Join-Path $mod 'action.sh'), "#!/system/bin/sh`nsetsid /system/bin/httpd -p 127.0.0.1:8099`n", (New-Object Text.UTF8Encoding($false)))
        } },    @{ Name = '行尾不同不算被改过'; ExpectNot = '内容与骨架不同'; Setup = {
            param($mod)
            # sync-to-module 把 .ps1 写成 CRLF+BOM；骨架源是 LF 无 BOM。
            # ⑦ 段按字节比会永远报「内容与骨架不同」——这条探针守的是按文本比。
            $f = Join-Path $mod 'tools\check.ps1'
            $s = [IO.File]::ReadAllText($f)
            $s = ($s.TrimStart([char]0xFEFF) -replace "`r`n", "`n") -replace "`n", "`r`n"
            [IO.File]::WriteAllText($f, $s, (New-Object Text.UTF8Encoding($true)))
        } },    @{ Name = '面板端口是变量也判'; Expect = '面板鉴权'; Setup = {
            param($mod)
            # 端口写成 $PORT 时，只认数字的判据会把整段跳过，等于没这条判据。
            $cgi = Join-Path $mod 'panel\cgi-bin'
            New-Item -ItemType Directory -Force -Path $cgi > $null
            [IO.File]::WriteAllText((Join-Path $cgi 'api'), "#!/system/bin/sh`n", (New-Object Text.UTF8Encoding($false)))
            [IO.File]::WriteAllText((Join-Path $mod 'action.sh'), "#!/system/bin/sh`nPORT=8099`nsetsid /system/bin/httpd -p 127.0.0.1:`$PORT`n", (New-Object Text.UTF8Encoding($false)))
        } },    @{ Name = '面板地址丢令牌'; Expect = '面板地址'; Setup = {
            param($mod)
            # 令牌、CGI 校验都在，只有打开浏览器那条链接丢了 ?t=：面板整页 403。
            $cgi = Join-Path $mod 'panel\cgi-bin'
            New-Item -ItemType Directory -Force -Path $cgi > $null
            [IO.File]::WriteAllText((Join-Path $cgi 'api'), "#!/system/bin/sh`nTK=`$(cat /data/adb/dns-filter/run/httpd.token)`n", (New-Object Text.UTF8Encoding($false)))
            $a = "#!/system/bin/sh`nprintf '%s' x > /data/adb/dns-filter/run/httpd.token`nsetsid /system/bin/httpd -p 127.0.0.1:8099 -h panel`nam start -a android.intent.action.VIEW -d `"http://127.0.0.1:8099/?v=1`"`n"
            [IO.File]::WriteAllText((Join-Path $mod 'action.sh'), $a, (New-Object Text.UTF8Encoding($false)))
        } },    @{ Name = '骨架探针落后要点名'; Expect = '覆盖面不全'; Setup = {
            param($mod, $top)
            New-Item -ItemType Directory -Force -Path (Join-Path $top 'tools') > $null
            Copy-Item -LiteralPath (Join-Path $repo 'tools\selftest-check.ps1') -Destination (Join-Path $top 'tools\selftest-check.ps1') -Force
            $sf = Join-Path $top 'tools\selftest-check.ps1'
            $st = [IO.File]::ReadAllText($sf)
            [IO.File]::WriteAllText($sf, $st.Replace('编译入口', '编译X口'), (New-Object Text.UTF8Encoding($false)))
            $fw = "# 薄包装转发器：探针只在骨架里`n& '$top\tools\selftest-check.ps1' -Check (Join-Path `$PSScriptRoot 'check.ps1')"
            Set-Content -LiteralPath (Join-Path $mod 'tools\selftest-check.ps1') -Value $fw -Encoding utf8
        } },
    @{ Name = '索引手抄套件号'; Expect = '索引里手抄了套件号'; Setup = {
            param($mod, $top)
            # 判据 ① 从 2026-12-28 起扫全仓 .md（不再只读 大纲.md）。往临时骨架的 README 塞一条手抄号，看它点不点名。
            $rd = Join-Path $top 'README.md'
            if (Test-Path -LiteralPath $rd) {
                $cur = [IO.File]::ReadAllText($rd)
                [IO.File]::WriteAllText($rd, $cur + "`n| 探针 | 静态判据 ``# suite: 999`` |`n", (New-Object Text.UTF8Encoding($false)))
            }
        } },
    @{ Name = '版本号写法不再被判红（分段规则已删）'; ExpectNot = '除最高位外'; Setup = {
            param($mod)
            # 2026-12-31 删掉整条版本号判据：分段怎么写、封版名/语义后缀怎么放，只作口头要求，机器必须放行。
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=9.9.9.9.9 内部重构版', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
        } },
    @{ Name = '(N) 与 versionCode 不等不再被判红'; ExpectNot = '历史版本数只能等于'; Setup = {
            param($mod)
            # 括号里的 (N) 只是展示位，判据已删：写成 (998) 而 versionCode=999 也必须放行。
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=v9.9 (998)', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
        } },
    @{ Name = 'dist 包名形状与后缀不再被判红'; ExpectNot = '包名后缀'; Setup = {
            param($mod)
            # 包名/资产名怎么写、后缀对应哪一版，判据已删（GitHub 还会把资产名归一化成 ASCII）：机器必须放行。
            $mp = Join-Path $mod 'module.prop'
            $lines = @('id=probe', 'name=Probe', 'version=v9.9.9 (999)', 'versionCode=999', 'author=probe', 'description=standalone')
            [IO.File]::WriteAllText($mp, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
            $dd = Join-Path $mod 'dist'
            New-Item -ItemType Directory -Force -Path $dd > $null
            Set-Content -LiteralPath (Join-Path $dd 'probe-v9.9.9 (998).zip') -Value 'probe' -Encoding utf8
            Set-Content -LiteralPath (Join-Path $dd '随便起个名字 (997).zip') -Value 'probe' -Encoding utf8
        } }
)

$res = New-Object System.Collections.Generic.List[object]
$n = 0
foreach ($p in $probes) {
    if ($Only -and $p.Name -ne $Only) { continue }
    $n++
    $tmp = Join-Path $env:TEMP ("skel-selftest-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $tmp > $null
    try {
        Copy-Item -LiteralPath $skel -Destination (Join-Path $tmp '模块基线') -Recurse -Force
        # ⑤ 只在真正的 git 仓库里生效：临时目录必须 git init，否则探针永远漏检
        & git -C $tmp init -q 2>$null
        foreach ($s in $specs) {
            $src = Join-Path $repo $s
            if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $tmp $s) -Force }
        }
        $modDir = Join-Path $tmp '模块基线'
        # 有的探针要动仓库级文件（变更记录），有的要动模块目录，两个参数都传
        & $p.Setup $modDir $tmp
        $out = (& $psExe -NoProfile -File $Check -Root $modDir 2>&1) -join "`n"
        if ($p.ContainsKey('ExpectNot')) {
            # 负向探针：期望判据放行这段（如 awk 程序体），若仍被点名即误伤。
            $badHit = $out -match [regex]::Escape($p.ExpectNot)
            $res.Add([pscustomobject]@{ 探针 = $p.Name; 结果 = $(if ($badHit) { '误伤' } else { '放行' }); 期望 = "放行:$($p.ExpectNot)" })
        } else {
            $hit = $out -match [regex]::Escape($p.Expect)
            $res.Add([pscustomobject]@{ 探针 = $p.Name; 结果 = $(if ($hit) { '命中' } else { '漏检' }); 期望 = $p.Expect })
        }
    } finally {
        if (-not $Keep) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$res | ForEach-Object { Write-Output ("  [{0}] {1}  期望命中: {2}" -f $_.结果, $_.探针, $_.期望) }
$miss = @($res | Where-Object { $_.结果 -eq '漏检' -or $_.结果 -eq '误伤' })
Write-Output ("--- 自检结束: {0} 个探针, {1} 个漏检 ---" -f $res.Count, $miss.Count)
if ($miss.Count -gt 0) { exit 1 } else { exit 0 }
