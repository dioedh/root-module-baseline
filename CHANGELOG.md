# 骨架变更记录

只记骨架本身（`模块基线\`、`LSP骨架\`、根文档），不记具体业务模块。

**已建好的模块不会自动同步。** 骨架改动只改骨架，模块要跟就自己把对应文件拷过去——共享一份 `check.ps1` 看着省事，但那份一旦改坏，所有模块会同时打不出包。看这里判断某个改动跟自己有没有关系。

## 2026-12-11

- 落位规范：模块所有运行期产物收进 `/data/adb/<id>/`——打点进 `run/`、日志进 `log/`、缓存和配置同理，模块目录只放代码。三个生命周期脚本的打点从 `$MODDIR/run` 迁到 `/data/adb/<id>/run`，`verify.ps1` 跟着改读取位置；`uninstall.sh` 卸载时把整个数据目录删掉，带保留名护栏，防止 id 取空时误删系统目录
- `check.ps1` 新增落位检查：往 `/sdcard`、`/storage/emulated` 写文件或建目录、直接写 `/system` 判失败；`/data/local/tmp` 用了不删、打点仍写回模块目录给警告
- 发布规范第 8 节重写为"文件落位：一个模块一个数据目录"，写明两个位置各放什么、哪几类写法直接被拦；第 9 节对照表补一行
- zip 线 `suite` 升到 3：打点位置变了，旧模块不同步新版 `verify.ps1` 就读不到打点

- zip 线 `verify.ps1` 执行段修两处误报：① 常驻模块的 `service.sh` 永远不写 `svc.end`（模板注释自己写着"这是设计如此"），旧实现把它算"中途退出"降级为提示，导致每个常驻模块每次检测都白挂一条警告；现在 `svc` 缺结束标记按"常驻运行"正常处理，只对 `post-fs-data` / `boot-completed` 判中途退出。② 模块按需只保留 `service.sh` 是合法形态，旧实现却把它没写的 `post-fs-data.sh` / `boot-completed.sh` 也算进"本次未执行"，现在只判模块里确实存在的阶段
- 修 `MODDIR` 前提错误：README 原写"三个脚本里不要自己声明 MODDIR，MMT 会注入"，但实测 Magisk 原生模式启动时**不注入**（`/proc/<pid>/environ` 里只有 `PWD=/`），而骨架三个模板自己用的就是兜底写法 `: "${MODDIR:=${0%/*}}"`，文档否掉了自己的模板。README 改为按 MMT / 原生两种模式分别说明，模板不动；`check.ps1` 第 12 项把兜底写法判 OK，裸赋值 `MODDIR=${0%/*}` 仍判 WARN（会把注入值覆盖掉）并提示改成兜底，硬编码绝对路径仍判 FAIL
- zip 线 `verify.ps1` 进程段改查 `ARGS`：原来只查 `ps -A -o PID,NAME`，而 zip 型模块的常驻进程 NAME 是 `sh` / `busybox`，模块名只在命令行里，导致这一段对这类模块**永远 SKIP**，等于没测。现在先查 `PID,ARGS`，取不到再退回 `PID,NAME`
- zip 线 `verify.ps1` 日志段补扫 `/data/adb/<id>/log/*.log` 与 `/data/adb/<id>/*.log`：发布规范要求持久数据放 `/data/adb/<id>/`，而旧实现只扫模块目录的 `run/*.log`，日志放在规范位置反而一条都读不到
- `check.ps1` 功能清单对账放宽：原来只认 `名称|OK|` 字面串，逼着模块把每个检查拆成多行重复 `echo`；现在同时接受 `ok "名称" "说明"` 这类封装函数写法（`ok|ng|fail|pass` 任一）
- `check.ps1` id 唯一性检查不再静默跳过：原来只在"父目录叫 modules"时才做，用 `-Root` 指向仓库外时一声不响略过；现在向上找 `modules\` 目录，找到就查，确实不在骨架仓库内的独立模块报 OK 并说明"没查、但无覆盖风险"
- 发布规范第 8 节补日志位置约定，与 `verify.ps1` 的扫描路径对齐
- 两个 `check.ps1` / `verify.ps1` 套件号升到 `# suite: 2`：套件改了就升号，模块看第二行判断自己那份是不是旧的

- 修编码：`LSP骨架\build.ps1` 与 `LSP骨架\tools\check.ps1` 此前是无 BOM UTF-8，而 `.editorconfig` 要求 `.ps1` 带 BOM + CRLF。Windows PowerShell 5.1 读无 BOM 文件会按 GBK 解析中文注释，直接 ParserError 崩掉；PowerShell 7 不报错，所以一直没暴露。两个文件已补回 BOM 并统一 CRLF
- `build.ps1` 版本递增支持 `v` 前缀：`check.ps1` 一直允许 `v1.2.3` 这种写法，但递增时 `[int]'v1'` 会直接抛异常，带 v 的模块根本打不了包。现在前缀原样保留，只在裸数字上进位
- zip 线 `verify.ps1` 补一处漏判：以前只把"跑过的阶段"列出来，`service.sh` 该跑没跑也会判通过；现在某阶段本次开机没执行（文件不存在或时间戳早于本次开机）会写进结论并降为提示。同时删掉一条从未创建过文件的 `logtail` 清理命令
- LSP 线 `verify.ps1` 修误报：目标应用没启动过、日志为空时，功能段原本判失败，与执行段"这属正常"的说法自相矛盾。现在日志为空给提示，只有"有日志却没有协议行"才判功能未验收
- `new-module.ps1` 自检改用子进程跑 `check.ps1`：直接 `&` 调用时，`check.ps1` 结尾的 `exit` 会把新建脚本一起退出，自检失败只看得到退出码、看不到是哪一项没过
- 文档修正：`模块基线\README.md` 上游副本路径（实际在仓库根内，且不入库）、`features.md` 里"上面/下面"与"三种/两种"的指代、包内留用清单补 `verify.sh`、新建模块改为走 `new-module.ps1`（原文教"整份复制"，与根 README 的"不要手动复制骨架"直接冲突）
- 模块描述硬限 120 字符：zip 线查 `module.prop` 的 `description`（原 240 字符 WARN 收紧为 120 FAIL），apk 线查 `strings.xml` 的 `module_desc`（新增，同时拦描述里写版本号），超过打不出包
- 发布规范明确 `release-check.ps1` 只管 zip 型：apk 型的凭证扫描、README 文案核对只有人工，不再含糊成"两条线都拦"
- LSP 侧 `check.ps1` 输出统一改成 `Write-Output`：原来用 `Write-Host`，重定向到文件或管道捕获时内容会丢，与 zip 线不一致
- 发布规范新增"上传前：介绍对齐"步骤，Release 说明 / 卡片描述 / 仓库 README 三处对着 `features.md` 过一遍再传
- 发布规范 2.1 核对基准换成 `features.md`，`release-check.ps1` 新增反向对账：清单里的功能 README 没提就给警告
- 新增 `features.md` 功能清单（两条线各一份）：标 `verify`（zip）/ `log`（apk）的功能，必须有同名协议输出，`check.ps1` 对不上判失败；整份缺失只警告，不破存量
- 四个脚本加 `# suite: 1` 版本标记，套件版本从此可追踪
- 两个 `verify.ps1` 新增 `-Save`，结果留档到 `dist\verify-<id>-<时间戳>.json`
- 发布规范补齐：验收结果判定（FAIL 清零、模板不算验收、协议格式冻结）、第 9 节条款执行者对照表、存量模块过渡说明
- 红线增加"验收有 FAIL 不发""Release 不可撤回"
- 根 README 开发约定增加自查三问；骨架升级清单补 `tools\verify.ps1` 与 `features.md` 补缺规则
- 发布规范第 8 节：升级和卸载不能在模块目录外留残留
- `customize.sh` / `uninstall.sh`：安装开始前与卸载时各清一次 `service.d` 里的 `<id>-boot-completed.sh` 与 `<id>-uninstall.sh`
- 三条文档（根 README、发布规范、LSP 骨架 README）补"在原有实现上重构、不打补丁"

## 更早

- 协议化验收：两条线各自定义 `名称|OK|说明` / `名称|FAIL|说明`，缺 `verify.sh` 直接打不出包
- LSP 线改为入口类输出协议日志，`verify.ps1` 从 `modules_*.log` 捞取判定
- `check.ps1` 补打点完整性、日志完整性检查，打包排除 `run/`
- 两条线文档去耦合，互不引用