# 模块基线

基于 **MMT-Extended v3.7** 的模块骨架，只解决"结构正确"，不含任何业务逻辑。
上游原样副本在仓库根目录的 `_上游参考\MMT-Extended`（只存在本地，被 `.gitignore` 排除、不入库；新 clone 下来没有这份，需要时从上游取），查 Wiki 用法时看那边。

## 目录说明

```
模块基线/
├─ META-INF/com/google/android/   安装器（update-binary / updater-script），别动
├─ common/functions.sh            MMT 核心逻辑（安装/挂载/权限/卸载回收），别动
├─ customize.sh                   安装期配置：REPLACE 列表、MINAPI、set_permissions()
├─ module.prop                    模块身份：id/name/version/versionCode/author/description
├─ uninstall.sh                   卸载时回收文件，别动
├─ verify.sh                      效果验收脚本，按「名称|OK|说明」报告结果（每个模块必须改）
├─ selfcheck.sh                   模块自证：开机自跑一遍检测，结论落 run/selfcheck.txt（执行者只读不代跑，§38）
├─ features.md                    功能清单：模块提供哪些功能、由谁保证，check.ps1 拿它对账
├─ system/                        要覆盖到 /system 的文件（systemless）
├─ zygisk/                        Zygisk 模块文件（不用就留 placeholder）
├─ build.ps1                      一键打包
└─ tools/
    ├─ check.ps1                  打包前静态检查（只看本地文件，不碰设备）
    ├─ deploy.ps1                 一键装机（走 Magisk 官方安装器）
    ├─ restart.ps1                热重启入口进程并探活一次，秒级返回
    └─ verify.ps1                 装机后运行时检测（只看设备状态，不读源码）
```

## 新建一个模块

1. 在仓库根目录跑 `.\new-module.ps1 -Id <模块名>` 建（它负责查重、复制、改清单、跑自检），不要手动整目录复制；
2. 改 `module.prop` 的 name / author / description（`id` 由脚本写入，必须小写、无空格）；
3. 业务脚本直接放模块根目录，Magisk/KSU 会自动执行：
   - `post-fs-data.sh`：开机早期，/data 已挂载，阻塞启动，别放耗时操作
   - `service.sh`：late_start，适合起常驻进程
   - `boot-completed.sh`：开机完成后再跑；同时负责把 `selfcheck.sh` 拉一次（同一开机只跑一次，`boot_id` 去重）
   - `selfcheck.sh`：模块自证检测，按模块自己规定的顺序跑完、结论落 `<数据目录>/run/selfcheck.txt`，跑完即退、非常驻（规则见 `执行者约束.md` §38）
   - `lib/ratelimit.sh`：目标级令牌桶。同一 host/IP 短窗口内重发才拒绝，跨目标并行不受影响（口径见 `执行者约束.md` §16）。`service.sh` 已自动 source 并在启动时跑一次 `rl_gc`；探测脚本用 `rl_allow <host> <ip>` 判放行，返回 1 就跳过该目标，不要据此判死节点
4. 要覆盖系统文件就放 `system/` 下对应路径；
5. 跑 `.\build.ps1`，产物在 `dist\`。

## 打包

```powershell
.\build.ps1            # 打包；在 modules\<模块名>\ 下自动递增版本
.\build.ps1 -Bump      # 强制递增版本
.\build.ps1 -NoBump    # 版本不变，只重打包
```

> 骨架模板目录（`模块基线\`）自身打包不会改 `module.prop`，保证模板源永远是干净的原版本。

打包时会自动：
- 先跑 `tools\check.ps1`，失败直接中止；
- 按 Unix 权限写 zip（模块内文件统一 0755），避免刷入后脚本 / 文件不可执行；
- 排除 `dist/`、`tools/`、`build.ps1`、`README.md` 等非模块文件。

## 检查项

| 检查 | 说明 |
|---|---|
| module.prop 字段 | id/name/version/versionCode/author/description 缺一即失败 |
| id 格式 | 必须 `^[a-z][a-z0-9._-]*$` |
| version 分段 | 除最高位外每段只能一位数字，超 9 向高位进（最高位例外：9.9.9 → 10.0.0） |
| version 后缀 | `version` 写成 `1.0.0 (N)`，`N` 必须等于 `versionCode`（＝历史验收过的版本数），不等直接失败、不带后缀只告警；包名 `<id>-v1.0.0 (N).zip` 同步对账 |
| 安装器 | `update-binary`、`updater-script` 必须存在 |
| customize.sh | 末尾必须挂 `common/functions.sh` |
| 换行符 | 任何 `.sh` 出现 CRLF 直接失败（Windows 最常见的坑） |
| BOM | `.sh` 带 UTF-8 BOM 直接失败 |
| updateJson | 存在则警告，确认指向自己的更新源 |
| description | 出现模块自己的版本号即失败；超过 120 字符失败（卡片读不全） |
| 根目录脚本 | `test`/`debug`/`hotload`/`pack` 类脚本进包即失败（`.ps1`/`.py` 为警告） |
| 散落安装包 | 模块根目录出现 `.zip` 警告，安装包只放 `dist/` |
| action.sh | 有 `webroot/` 却没 `action.sh` 直接失败（页面没有入口等于没做）；有则校验首行 shebang，非 shebang 也失败 |
| 页面体检 | 有 `webroot/` 时逐条扫页面：禁缩放、`transition: all`、`ease-in`、`scale(0)`、外链资源判失败；缺 `viewport-fit=cover`、用 `100vh`、`:hover` 未包进能力查询、`backdrop-filter`、缺 `-webkit-tap-highlight-color`、`action.sh` 用 `file://` 判警告 |
| verify.sh | 缺文件、或一条符合 `名称\|OK\|说明` 格式的行都没有即失败；仍是骨架模板只给警告 |
| features.md | 标记为 `verify` 的功能，必须在 `verify.sh` 里有同名检查项，否则失败；整份缺失只给警告 |
| 自检链（§38） | 缺 `selfcheck.sh`、开机钩子（`boot-completed.sh` / `service.sh`）里没有真实调用行、结论没落 `run/selfcheck`、没有 `结论\|` 行、没用 `boot_id` 去重、没有单项超时、写成常驻循环，任一即失败；判的是「调用」不判「提到」，见 `check.ps1` 第 39 段 |
| 规范铁律对账 | `发布规范.md` 的「铁律」表必须存在、编号从 R01 连续、条数与标题声明一致；「谁保证」只许 机器 / 机器+人 / 只能人守；标「机器」的必须在判据脚本里真找得到，见 `check.ps1` 第 20 段 |
| 双栈对账 | 专门处理流量的模块必须 IPv4 与 IPv6 成对：只接管一边判失败；上游/设备确实不支持 v6 时须显式关闭或声明（`仅 IPv4` / `不支持 IPv6` 一类），沉默不处理同样判失败；不承载流量的模块整条不适用，见 `check.ps1` 第 25 段 |
| 单一真源对账 | 索引里不许复述套件号（出现 `# suite 数字` 即失败）、仓库根 `.md` 必须进 `大纲.md`、目录不许同名套层、`CHANGELOG.md` 日期严格倒序（同一天不许两段）且单行不超 300 字符；仓库目录里出现临时产物命名（`.tmp_*`/`*.bak`/`*.orig`/`*~`）或未跟踪未忽略的散落物即失败；`tools\*.ps1` 里出现 2 秒以上的 `Start-Sleep`（空等周期）即失败；模块 `tools\check.ps1` 的 `# suite` 落后于骨架即警告，提示用 `tools\sync-to-module.ps1` 同步；`versionCode` 距 `.upload-baseline` 满 5 个即提醒上传仓库，无基线时提示跑 `tools\mark-uploaded.ps1`；本次检查还有未清 FAIL 时闸门压下提醒、不催上传 |

## 约定

**包的内容**

- 包内只放本体脚本：`post-fs-data.sh`、`service.sh`、`boot-completed.sh`、`customize.sh`、`action.sh`、`uninstall.sh`、`verify.sh` 以及业务 `.sh`。测试、调试、热更、打包脚本一律不进包，也不上传云端。
- 安装包只放 `dist/`，不在桌面建快捷方式。
- 打包必须整包重打 zip，禁止只热替换包内单个文件。

**身份与描述**

- `description` 只写功能，不写版本号（版本在 `version` / `versionCode` 里），**不超过 120 字符**，超了打包失败。
- 默认不加 WebUI（不放 `webroot/`）；需要页面时再单独加，并同时补 `action.sh`。**页面入口只能是模块管理器里的「操作」按钮**，不许再挂 APK、桌面快捷方式或外部页面。细则见根 `发布规范.md` 第一节第 13 条，起手模板在根 `templates\webui\`（`index.html` + `action.sh`，整对拷）。

**代码**

- 改法落在原生实现里，不在外面加层：改动落在导致问题的那几行、那一段，与改动大小无关——条件写错就改那个条件，结构承载不住就在原生实现里把那段重写到位（判据见根仓库 `执行者约束.md` 第 3.4 条）；被替换的那段旧逻辑删干净，不留兼容分支。零缺陷指：静态检查无 FAIL、`verify.sh` 验收无 FAIL、测试期发现的缺陷全部修完，不是"主要功能能用"就算完。
- 检测套件自身出缺陷只改套件，不因此给模块加版本号、不重新打包。
- 生命周期脚本里「动态检测打点」那两段不要删：删了之后 `verify.ps1` 只能判断"没在跑"，无法定位"卡在哪一步"。

**仓库**

- 私有库是唯一真源，本地是 clone 副本；改完不自动推送，需要时再推。
- 提交前必须静态检查通过，装完必须实机复测。
- 部署、热更产生的临时文件（`/data/local/tmp` 下的备份与暂存目录）用完即清。

## 打包不会带进去的东西

- 三个 `placeholder` 不进包：`system/`、`zygisk/`、`common/addon/` 下的占位文件只是为了让空目录能
  入库。`build.ps1` 按文件名 `placeholder` 排除，所以 `system/placeholder` 不会落到设备的 `/system/` 下。
- `post-fs-data.sh` / `boot-completed.sh` 用不到就删掉，别留空壳：注释会被
  `common/functions.sh:265` 的 `sed -i "/^#/d"` 连正文一起清掉（`install_script` 会把 shebang 补回去，
  所以不会坏，但空脚本每次开机仍会白执行一次）。
- `changelog.md` 是模块自己的版本记录，**不要保留 MMT 上游那份日志**（Magisk/KSU 支持史属于框架）。

## 装机

```powershell
.\tools\deploy.ps1             # 装最新包，走 Magisk 官方安装器
.\tools\deploy.ps1 -Activate   # 装完立刻生效（无 system 替换时）
.\tools\deploy.ps1 -Zip x.zip  # 指定包
.\tools\restart.ps1             # 热重启本模块入口进程并探活一次
```

只调两次 adb，但安装流程一步不省：`customize.sh`、权限、`modules_update` 中转、`update` 标记全按 Magisk 原生逻辑走，与手动刷 zip 完全一致。实测 0.7–1.3 秒。

Magisk 装完是进 `modules_update`，重启才合并。`-Activate` 对无实质 `system/` 替换的模块直接合并、删 `update` 标记、拉起 `service.sh`，当场生效；有 system 替换则拒绝并提示必须重启。**脚本绝不重启设备。**

`restart.ps1` 只停掉本模块入口进程、后台脱离重拉 `service.sh` 并探活一次，路径上不空等、不挂长等待；它只看进程回没回来，功能验收仍走 `verify.ps1`。

## 覆盖安装

装新版本是把旧版本的模块目录整个换掉，不是往上面叠。Magisk 原生安装会先清空 `modules_update/<id>`，重启合并时旧目录整个删除；`deploy.ps1 -Activate` 走的是 `rm -rf` 再搬过去，同样干净。

只有一种文件不在这套替换里：`boot-completed.sh` 在 Magisk 上会被装成 `/data/adb/service.d/<id>-boot-completed.sh`，从此脱离模块目录，既不跟着升级走，也不跟着卸载走。骨架在两端都做了按 id 的精确清理——`customize.sh` 安装开始前删一次，`uninstall.sh` 卸载时再删一次。

这里有一条硬约定：自己往 `service.d` 里加脚本，文件名必须以 `<id>-` 开头并且由安装流程生成，否则骨架清不到，升级或卸载之后会一直留着开机跑。

运行数据（配置、日志、缓存）同样不能放在模块目录里——目录会被整体替换，放里面的升级就没了。统一放模块自己的数据目录 `/data/adb/<id>/`：打点进 `run/`，日志进 `log/`，模块目录里只留代码。卸载时 `uninstall.sh` 把整个数据目录删掉，模块目录外不留任何东西。

`check.ps1` 会拦下面这几类散落写法：往 `/sdcard`、`/storage/emulated` 写文件，直接写 `/system`；`/data/local/tmp` 用了不删、打点又写回模块目录，给警告。

## 装机后：动态检测

`check.ps1` 管的是"包做得对不对"，`verify.ps1` 管的是"装上到底有没有跑"。两者边界很硬，互不调用、互不依赖——静态通过不代表能跑，能跑也不代表包是对的。

```powershell
.\tools\verify.ps1                    # 自动选唯一在线设备
.\tools\verify.ps1 -Device 192.168.1.60:5555
.\tools\verify.ps1 -NoProbe           # 跳过功能探针
.\tools\verify.ps1 -Json              # 机器可读
.\tools\verify.ps1 -Save              # 结果留档到 dist\verify-<id>-<时间戳>.json
```

检测六段：

| 段 | 判什么 | 判定依据 |
|---|---|---|
| 安装 | 模块在不在设备上 | `/data/adb/modules/<id>/module.prop`，并比对版本 |
| 启用 | 有没有被禁用或卡在待重启 | `disable` / `remove` / `update` 三个标记文件 |
| 执行 | 生命周期脚本跑没跑、卡在哪一步 | 数据目录下的打点 `/data/adb/<id>/run/<stage>.start` 与 `.end`，按打点里的 `boot_id` 认本次开机 |
| 进程 | daemon 是否存活 | `ps` 里名字含 id 的进程（仅参考，改名或秒退属正常） |
| 功能 | 功能到底可不可用 | 根目录 `verify.sh` 输出的「名称\|OK\|说明」 |
| 日志 | 最近有没有异常 | `logcat` 过滤 + `/data/adb/<id>/run\|log/*.log` 尾部 |

**打点机制**：三个生命周期脚本在进入和退出时各写一个打点文件到 `/data/adb/<id>/run/`，不写模块目录。文件首字段是 `boot_id`（`/proc/sys/kernel/random/boot_id`，每次重启都会换），第二字段是开机秒数（`/proc/uptime`），`.end` 后面再跟退出码。

- 一个 `.start` 都没有 → 本次开机从未执行（没重启、被禁用、或目录不可写）
- `boot_id` 与本次开机不符 → 那是上一次开机留下的，本次没跑
- 有 `.start` 没有 `.end` → 中途退出，或被 `post-fs-data` 的 10 秒上限强杀

**为什么打点不写时钟时间**：`post-fs-data` 阶段系统时钟还没和网络 / RTC 对齐，`date +%s` 会落一个 1971 年的脏值（实测 `pfd.end` 内容是 `48137274`），拿它跟"本次开机时刻"比就永远判成"本次没跑过"，真跑过也看不见。`boot_id` 不受时钟摆布，是唯一干净的开机标识。

**boot-completed 的落地路径**：KernelSU / APatch 有原生 `/data/adb/boot-completed.d/`，安装器把 `boot-completed.sh` 放过去；Magisk 没有这个通道（v26.2 起连 `service.d` / `post-fs-data.d` 都不再执行，往那儿放就是永不运行的死文件），所以 Magisk 侧脚本留在模块目录，由 `service.sh` 在 `sys.boot_completed=1` 之后拉起来——一份脚本两种管理器共用，安装器不再"先复制到别处、再删源文件"。

光看进程判断不了这些：脚本执行完就退出，进程常常秒退，`ps` 抓不到。时序只能靠打点。所以**生命周期脚本里那两段打点不要删**，删了 `verify.ps1` 只能报"未见执行记录"，说不出卡在哪一步。

**效果验收**：骨架不知道你的模块"功能正常"长什么样，只有你知道。所以模块根目录必须有 `verify.sh`，按固定格式报告结果：

```sh
#!/system/bin/sh
# 每行一个检查项：名称|OK|说明   或   名称|FAIL|说明
# 退出码：0 = 全部通过；非 0 = 有失败

if [ -r "$MODDIR/module.prop" ]; then
    echo "模块文件|OK|module.prop 可读"
else
    echo "模块文件|FAIL|module.prop 读不到"
fi
exit 0
```

`verify.ps1` 会把它推到 `/data/local/tmp` 执行，注入 `MODDIR` / `MODPATH` / `MODID`，跑完删除。**检查什么内容骨架不管**——什么在不在、什么值对不对、请求通不通，只要能得出是/否就行，骨架只认格式。

缺这个文件，或者一条符合格式的输出都没有，`check.ps1` 判失败、直接打不出包，`verify.ps1` 判"功能未验收"。

**功能清单**：`features.md` 是一张三列表，写明模块每个功能由谁保证——`verify`（`verify.sh` 里要有同名检查项）、`lifecycle`（生命周期脚本加打点，比如开机拉起）、`manual`（只能人工看）。`check.ps1` 拿它对账：标了 `verify` 却在 `verify.sh` 里找不到同名输出的，直接判失败。

这一条防的是**沉默通过**。模块加了新功能，检查套件没跟着加，`check.ps1` 不会自己发现，结果一路全绿，可那条功能从来没被验证过。功能清单把这个缺口显性化：要加功能，就得同时说清楚它靠什么证明自己能用。

结论只给一句人话，例如「模块已安装、已启用，本次开机正常执行，功能验收通过」，或直接指出「`service.sh` 未执行」。
