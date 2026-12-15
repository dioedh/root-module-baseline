# LSP骨架 静态一致性检查
# suite: 5
#   只查"改包名漏改一处导致框架静默不加载"这类问题，不编译。
#   构建时自动跑，也可以单独跑：.\tools\check.ps1
param([string]$Root = (Split-Path $PSScriptRoot -Parent))

$ErrorActionPreference = 'Stop'
$fail = New-Object System.Collections.Generic.List[string]
$warn = New-Object System.Collections.Generic.List[string]

function Get-AttrText($path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}

# ---------- 1. AndroidManifest 的 package ----------
$mfPath = Join-Path $Root 'AndroidManifest.xml'
$pkg = $null
if (-not (Test-Path -LiteralPath $mfPath)) {
    $fail.Add('缺少 AndroidManifest.xml')
} else {
    try {
        [xml]$mf = Get-Content -LiteralPath $mfPath -Raw -Encoding UTF8
        $pkg = $mf.manifest.package
        if ([string]::IsNullOrWhiteSpace($pkg)) { $fail.Add('AndroidManifest.xml 没有 package 属性') }
    } catch {
        $fail.Add("AndroidManifest.xml 不是合法 XML: $($_.Exception.Message)")
    }
}

# ---------- 2. java_init.list 与源码路径 ----------
$initPath = Join-Path $Root 'META-INF\xposed\java_init.list'
$entries = @()
if (-not (Test-Path -LiteralPath $initPath)) {
    $fail.Add('缺少 META-INF\xposed\java_init.list')
} else {
    $entries = @(Get-Content -LiteralPath $initPath -Encoding UTF8 |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -ne '' -and -not $_.StartsWith('#') })
    if ($entries.Count -eq 0) { $fail.Add('java_init.list 为空，框架不会加载任何入口') }
}

foreach ($e in $entries) {
    $rel = 'java\' + ($e -replace '\.', '\') + '.java'
    $src = Join-Path $Root $rel
    if (-not (Test-Path -LiteralPath $src)) {
        $fail.Add("java_init.list 里的入口 $e 找不到源文件 $rel")
        continue
    }
    $text = Get-AttrText $src
    $simpleName = ($e -split '\.')[-1]

    if ($text -notmatch "class\s+$([regex]::Escape($simpleName))\b") {
        $fail.Add("$rel 里没有声明类 $simpleName")
    }
    if ($text -notmatch 'extends\s+XposedModule\b') {
        $fail.Add("$rel 的 $simpleName 没有 extends XposedModule")
    }
    if ($text -notmatch 'public\s+class') {
        $fail.Add("$rel 的 $simpleName 不是 public，框架无法实例化")
    }
    # 显式构造必须是 public 无参；不写构造则用默认的（与类同权限），视为通过。
    # 包级私有（不写修饰符）同样会让反射实例化失败，必须一起拦。
    $ctorRx = '(?m)^\s*(?:public\s+)?' + [regex]::Escape($simpleName) + '\s*\('
    $ctorPublicRx = '(?m)^\s*public\s+' + [regex]::Escape($simpleName) + '\s*\('
    if ($text -match $ctorRx -and $text -notmatch $ctorPublicRx) {
        $fail.Add("$rel 的构造器不是 public（包级私有/private/protected 都不行），框架反射实例化会失败")
    }
    # lambda 检测：先剔字符串字面量、再剔注释，两者都可能合法地出现 "->"
    # 顺序不能反：字符串里可能有 "/*"，注释里可能有引号
    $noStr = $text -replace '"[^"]*"', '""'
    $noStr = $noStr -replace '(?s)/\*.*?\*/', ''
    $noStr = $noStr -replace '(?m)//.*$', ''
    if ($noStr -match '->') {
        $warn.Add("$rel 出现 lambda 箭头，android.jar 无 LambdaMetafactory，javac 会编译失败")
    }
    # 运行时可观测性 + 效果验收：入口类必须按「名称|OK|说明」输出验收结果，
    # tools/verify.ps1 从 LSPosed 日志里捞这个格式，判定模块到底可不可用。
    # 判失败而不是警告：没有协议输出，装上去只能确认 APK 装了，功能完全无法验收。
    # 协议串本身就在字符串字面量里，不能用剔过字符串的 $noStr；
    # 但必须剔掉注释，否则注释里留个示例就能把"没实现"掩盖过去。
    $noComment = $text -replace '(?s)/\*.*?\*/', '' -replace '(?m)//.*$', ''
    if ($noComment -notmatch '\|(?:OK|FAIL)\|') {
        $fail.Add("$rel 没有按「名称|OK|说明」输出验收结果，装上去无法判定功能是否可用")
    }
    if ($pkg) {
        if ($e -notmatch "^$([regex]::Escape($pkg))\.") {
            $warn.Add("入口 $e 的包名与 AndroidManifest 的 package ($pkg) 不一致")
        }
        $declared = if ($text -match 'package\s+([\w\.]+)\s*;') { $Matches[1] } else { '' }
        if ($declared -and $declared -ne $e.Substring(0, $e.LastIndexOf('.'))) {
            $fail.Add("$rel 里 package 是 $declared，与 java_init.list 的 $e 对不上")
        }
    }
}

# ---------- 3. module.prop ----------
$propPath = Join-Path $Root 'META-INF\xposed\module.prop'
if (-not (Test-Path -LiteralPath $propPath)) {
    $fail.Add('缺少 META-INF\xposed\module.prop')
} else {
    $prop = @{}
    Get-Content -LiteralPath $propPath -Encoding UTF8 | ForEach-Object {
        $line = $_.Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { return }
        $i = $line.IndexOf('=')
        if ($i -gt 0) { $prop[$line.Substring(0, $i).Trim()] = $line.Substring($i + 1).Trim() }
    }
    foreach ($k in @('minApiVersion', 'targetApiVersion')) {
        if (-not $prop.ContainsKey($k)) {
            $fail.Add("module.prop 缺少必填项 $k")
        } elseif ($prop[$k] -notmatch '^\d+$') {
            $fail.Add("module.prop 的 $k 不是整数: $($prop[$k])")
        }
    }
    if ($prop.ContainsKey('minApiVersion') -and $prop.ContainsKey('targetApiVersion') -and
        $prop['minApiVersion'] -match '^\d+$' -and $prop['targetApiVersion'] -match '^\d+$') {
        if ([int]$prop['minApiVersion'] -gt [int]$prop['targetApiVersion']) {
            $fail.Add('module.prop 的 minApiVersion 大于 targetApiVersion')
        }
    }
    if ($prop.ContainsKey('staticScope') -and $prop['staticScope'] -notmatch '^(true|false)$') {
        $fail.Add("module.prop 的 staticScope 只能是 true/false: $($prop['staticScope'])")
    }
}

# ---------- 4. scope.list ----------
$scopePath = Join-Path $Root 'META-INF\xposed\scope.list'
if (-not (Test-Path -LiteralPath $scopePath)) {
    $warn.Add('缺少 scope.list，模块在管理器里没有默认作用域')
} else {
    $lines = @(Get-Content -LiteralPath $scopePath -Encoding UTF8 |
        ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') })
    if ($lines.Count -eq 0) { $warn.Add('scope.list 为空') }
    foreach ($l in $lines) {
        if ($l -notmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$') {
            $fail.Add("scope.list 里有非法包名: $l")
        }
    }
}

# ---------- 5. features.md 与协议输出的对应 ----------
#     features.md 里标记为 log 的功能，必须在入口类里有同名协议串。
#     防"沉默通过"：新功能加了但没打协议行，验证一路全绿却什么都没测。
$featPath = Join-Path $Root 'features.md'
if (-not (Test-Path -LiteralPath $featPath)) {
    $warn.Add('缺少 features.md 功能清单：无从核对新功能有没有对应协议输出')
} else {
    $ftxt = Get-Content -LiteralPath $featPath -Raw -Encoding UTF8
    $need = @()
    foreach ($ln in ($ftxt -split "`n")) {
        if ($ln -match '^\|\s*([^|]+?)\s*\|\s*log\s*\|') { $need += $Matches[1].Trim() }
    }
    if ($need.Count -eq 0) {
        $warn.Add('features.md 里没有标记为 log 的功能行')
    } else {
        $javaDir = Join-Path $Root 'java'
        $jtxt = ''
        if (Test-Path -LiteralPath $javaDir) {
            $jtxt = (Get-ChildItem -LiteralPath $javaDir -Recurse -Filter *.java | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 }) -join "`n"
        }
        $missing = @()
        foreach ($n in $need) {
            if ($jtxt -notmatch [regex]::Escape($n + '|OK|') -and $jtxt -notmatch [regex]::Escape($n + '|FAIL|')) { $missing += $n }
        }
        if ($missing.Count -gt 0) {
            $fail.Add('features.md 里这些功能在入口类里没有对应协议输出：' + ($missing -join '、'))
        }
    }
}

# ---------- 6. 模块描述：字数与版本号 ----------
#     模块管理器里显示的是 AndroidManifest 的 android:description，
#     实际文本在 strings.xml 的 module_desc。
#     判据同 zip 线：超过 120 字符读不全；写了版本号会跟 AndroidManifest 里的值漂移。
$strPath = Join-Path $Root 'res\values\strings.xml'
$descTxt = ''
if (Test-Path -LiteralPath $strPath) {
    $sx = Get-Content -LiteralPath $strPath -Raw -Encoding UTF8
    if ($sx -match '<string\s+name="module_desc"\s*>(.*?)</string>') { $descTxt = $Matches[1].Trim() }
}
if ($descTxt -eq '') {
    $warn.Add('strings.xml 里没有 module_desc，模块管理器里没有描述可显示')
} else {
    if ($descTxt.Length -gt 120) {
        $fail.Add("模块描述 $($descTxt.Length) 字符，超过 120 上限，模块管理器里读不全")
    }
    $maniPath = Join-Path $Root 'AndroidManifest.xml'
    if (Test-Path -LiteralPath $maniPath) {
        $mx = Get-Content -LiteralPath $maniPath -Raw -Encoding UTF8
        if ($mx -match 'android:versionName="([^"]+)"') {
            $vn = $Matches[1] -replace '^v', ''
            if ($vn -ne '' -and $descTxt -match ('(?<![\d.])' + [regex]::Escape($vn) + '(?![\d.])')) {
                $fail.Add("模块描述里出现了版本号 $vn，卡片介绍只写功能")
            }
        }
    }
}

# ---------- 6.5 版本号格式 ----------
#     规范：除最高位外每段只用一位数字，超 9 向高位进 1（1.9.9 -> 2.0.0）。
#     最高位例外（9.9.9 -> 10.0.0）：硬卡一位会把一次正常递增判成违规。
$maniVer = Join-Path $Root 'AndroidManifest.xml'
if (Test-Path -LiteralPath $maniVer) {
    $mv = Get-Content -LiteralPath $maniVer -Raw -Encoding UTF8
    if ($mv -match 'android:versionName="([^"]+)"') {
        $vnRaw = $Matches[1]
        $vn = ($vnRaw -replace '^v', '').Trim()
        $vsegs = $vn -split '\.'
        $badSeg = @()
        if ($vsegs[0] -notmatch '^\d+$') { $badSeg += $vsegs[0] }
        for ($i = 1; $i -lt $vsegs.Count; $i++) { if ($vsegs[$i] -notmatch '^\d$') { $badSeg += $vsegs[$i] } }
        if ($badSeg.Count -gt 0) {
            $fail.Add("versionName 有段超过一位数字: $vnRaw（除最高位外每段一位，超 9 进 1；9.9.9 进位为 10.0.0）")
        }
    } else {
        $warn.Add('AndroidManifest.xml 没有 versionName，模块管理器里显示不出版本')
    }
    if ($mv -match 'android:versionCode="([^"]+)"') {
        $vc = $Matches[1].Trim()
        if ($vc -notmatch '^[1-9]\d*$') {
            $fail.Add("versionCode 必须是从 1 起的整数: $vc")
        }
    } else {
        $fail.Add('AndroidManifest.xml 没有 versionCode，无法判断版本新旧')
    }
}

# ---------- 7. 检测套件不许落后于骨架 ----------
#     模块里那份 check.ps1 是骨架的副本。骨架加了判据而模块没同步，新判据对这个模块
#     就等于不存在，而且检查照样全绿。号码相同但内容被改过，同样是"看着同步了"。
$d7 = Get-Item -LiteralPath $Root
$skelCheck7 = $null
for ($i7 = 0; $i7 -lt 4 -and $null -ne $d7; $i7++) {
    $cand7 = Join-Path $d7.FullName 'LSP骨架\tools\check.ps1'
    if (Test-Path -LiteralPath $cand7) { $skelCheck7 = $cand7; break }
    $d7 = $d7.Parent
}
$selfCheck7 = Join-Path $PSScriptRoot 'check.ps1'
if ($skelCheck7 -and ((Resolve-Path -LiteralPath $skelCheck7).Path -ne (Resolve-Path -LiteralPath $selfCheck7).Path)) {
    $rx7 = '^# suite:\s*(\d+)'
    $nSkel = 0; $nSelf = 0
    $m7 = Select-String -LiteralPath $skelCheck7 -Pattern $rx7 | Select-Object -First 1
    if ($m7) { $nSkel = [int]$m7.Matches[0].Groups[1].Value }
    $m8 = Select-String -LiteralPath $selfCheck7 -Pattern $rx7 | Select-Object -First 1
    if ($m8) { $nSelf = [int]$m8.Matches[0].Groups[1].Value }
    if ($nSelf -lt $nSkel) {
        $warn.Add("检测套件落后于 LSP骨架（模块 $nSelf / 骨架 $nSkel）：新判据没进这个模块，用骨架 tools\check.ps1 覆盖")
    } elseif ($nSelf -gt $nSkel) {
        $warn.Add("检测套件比 LSP骨架 还新（模块 $nSelf / 骨架 $nSkel）：该把改动回抬骨架")
    } elseif ((Get-FileHash -LiteralPath $selfCheck7 -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $skelCheck7 -Algorithm SHA256).Hash) {
        $warn.Add("套件号相同（$nSelf），但 check.ps1 内容与 LSP骨架 不同：私有判据应放 tools\check.local.ps1")
    }
}

# ---------- 私有判据（扩展点） ----------
#     模块自己的判据不能写进这份文件：骨架一升级整份被覆盖，私有判据静默消失，
#     而且删完检查照样是绿的。所以约定写 tools\check.local.ps1，这里 dot-source 它。
#     dot-source 在同一作用域执行，里面可以直接用 $Root、$fail、$warn。
#     骨架升级只覆盖 check.ps1，check.local.ps1 永不覆盖。
$localCheck = Join-Path $PSScriptRoot 'check.local.ps1'
if (Test-Path -LiteralPath $localCheck) {
    . $localCheck
}

# ---------- 输出 ----------
$RootName = Split-Path $Root -Leaf
if ($fail.Count -eq 0 -and $warn.Count -eq 0) {
    Write-Output "[LSP检查] $RootName 全部通过"
} else {
    $fail | ForEach-Object { Write-Output "[失败] $_" }
    $warn | ForEach-Object { Write-Output "[警告] $_" }
    Write-Output ("[LSP检查] 失败 {0} 项，警告 {1} 项" -f $fail.Count, $warn.Count)
}
# 统一汇总行：tools\run-3x.ps1 只认这一种格式，缺了就等于三遍检测空转
Write-Output ("--- 检查结束: {0} 项失败, {1} 项警告 ---" -f $fail.Count, $warn.Count)
if ($fail.Count -gt 0) { exit 1 }
exit 0
