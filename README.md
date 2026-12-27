# Root 模块基础仓库

Magisk / KernelSU / APatch 模块与 LSPosed 模块的地基。不装任何业务，只解决五件事：**骨架对不对、检查拦不拦得住、装机快不快、装上跑不跑得起来、发布合不合规**。

真源是仓库：`github.com/dioedh/root-module-baseline`（私有）。本地目录只是 clone 副本，删了、换机器都能 clone 回来。

```powershell
git clone https://github.com/dioedh/root-module-baseline.git "D:\工作流目录\模块开发基线"
```

规矩：**开工前 `git pull`，收工跑 `.\sync.ps1`**。不推就等于没存。

---

## 零、执行者约束（最高优先级，必须执行）

**这一栏已单独成篇：见 `执行者约束.md`，开工前先读它。**

要点：约束对象是所有 AI 与人，不属发布条款；与仓库其余部分冲突时，以那一篇为准。

## 这个仓库是什么

四块拼起来，构成一个模块从创建到发布的完整链路：

| 块 | 位置 | 作用 |
|---|---|---|
| **骨架** | `模块基线\`、`LSP骨架\`、`PC骨架\` | 结构正确的最小产物：zip（Magisk/KSU/APatch）、apk（LSPosed）、Windows 桌面托盘程序包 |
| **工具** | `tools\`、`模块基线\tools\`、根目录脚本 | 建模块、检查、打包、装机、发布前检查 |
| **规范** | 本文件 + `发布规范.md` | 开发约定、发布口径、红线 |
| **模块** | `modules\` | 实际开发中的模块，每个独立版本号，`modules\*` 不入库 |

三条骨架线产物不同、构建链不同、检查点不同、**验收协议也不同**，完全互不复用：

- `模块基线\` —— zip + 生命周期脚本，效果验收靠模块根目录的 `verify.sh` 输出
- `LSP骨架\` —— apk + aapt2/javac/d8 构建链，效果验收靠入口类 `log()` 落到 LSPosed 日志
- `PC骨架\` —— Windows 桌面程序（只做托盘，无主窗口 UI），效果验收靠解包真跑 `-SelfTest` + 真写一次自启键

各自的检查脚本、检测脚本、验收协议都只属于自己那一侧，互相误用会直接报错（找不到对方的必备文件）。别把一边的文件复制到另一边。

一句话：**新模块别从零想结构，直接从这里的骨架起步，照这里的规则检查、装机、发布。**

---

## 结构

```
模块开发基线/
├─ .editorconfig         编辑器规则：.sh 强制 LF 无 BOM，.ps1 强制 UTF-8 BOM
├─ new-module.ps1        从一个 id 建出完整模块（查重 + 复制 + 改清单）
├─ build-all.ps1         批量打包 modules\ 下所有模块
├─ sync.ps1              本地与远端同步
├─ 发布规范.md           发布口径：包内容、主页文案、上传流程、红线
├─ tools\
│   └─ release-check.ps1 发布前检查（版本一致性、主页、包体、完整性校验、凭证、资产命名）
├─ 模块基线\            ← 骨架模板，不要直接改（改了就影响以后所有新模块）
│   ├─ META-INF\        安装器
│   ├─ common\          MMT 核心逻辑
│   ├─ customize.sh     安装期配置
│   ├─ module.prop      模块身份
│   ├─ post-fs-data.sh  开机最早期（阻塞，上限约 10 秒）
│   ├─ service.sh       开机后期常驻
│   ├─ boot-completed.sh 开机完成之后
│   ├─ verify.sh        效果验收脚本，按「名称|OK|说明」报告结果
│   ├─ build.ps1        单模块打包
│   └─ tools\
│       ├─ check.ps1    打包前检查（每个模块各一份，互不影响）
│       ├─ deploy.ps1   一键装机（推包 + 安装 + 回读校验）
│       └─ verify.ps1   装机后动态检测（落位/启用/执行/进程/功能/日志）
├─ modules\             ← 所有实际模块
│   └─ <模块名>\        每个模块独立版本号、独立 dist\、独立 tools\check.ps1
├─ LSP骨架\             ← LSPosed 模块骨架，产出 apk，细节见 LSP骨架\README.md
│   ├─ java\            入口类，继承 io.github.libxposed.api.XposedModule
│   ├─ META-INF\xposed\ 入口清单 java_init.list、作用域 scope.list、API 等级 module.prop
│   ├─ build.ps1        aapt2 → javac → d8 → zipalign → apksigner
│   ├─ tools\            check.ps1 静态检查 · verify.ps1 运行时检测
│   └─ dist\            产物 lsp-baseline.apk（不入库）
├─ PC骨架\             ← Windows 桌面托盘程序骨架，产出 dist\pc-<id>-<version>.zip，细节见 PC骨架\README.md
│   ├─ pc.json         这条线的清单（id/name/version/entry/feature）
│   ├─ src\             App.ps1 入口 · Core.ps1 底座 · State.ps1 状态还原 · Tray.ps1 托盘 · Feature.ps1 业务占位
│   ├─ Start.cmd       启动器（-SelfTest 前台跑自检）
│   ├─ build.ps1       出包
│   ├─ tools\           check.ps1 静态 14 段 · verify.ps1 成品 8 项
│   └─ dist\           产物 pc-<id>-<version>.zip（不入库）
└─ _上游参考\           MMT-Extended 上游副本（不入库）
```

---

## 从零到一个已发布的模块

下面这条是 **zip 型模块**（Magisk / KSU / APatch）的流程，apk 型（LSPosed）见下一节。

| 步骤 | 命令 | 说明 |
|---|---|---|
| 1. 建模块 | `.\new-module.ps1 -Id mymod -Name "我的模块" ...` | 查重、复制骨架、改清单、跑自检 |
| 2. 写业务 | 改 `customize.sh`、业务 `.sh`、`system\`、`verify.sh` | 生命周期脚本按需删；`verify.sh` 必须改成你自己的检查——留模板照样能打包，但 `check.ps1` 会一直挂警告，那等于拿示例当验收，发布前必须消失 |
| 3. 检查 | `.\tools\check.ps1` | 打包时也会自动跑，不通过不出包 |
| 4. 装机 | `.\tools\deploy.ps1 -Activate` | 走 Magisk 官方安装器，约 1 秒 |
| 5. 验证 | `.\tools\verify.ps1` | 动态检测：到底跑了没、卡在哪一步、功能可用否 |
| 6. 发布 | `.\tools\release-check.ps1` → 人工上传 | 口径见 `发布规范.md` |

---

## 做 LSPosed 模块

LSPosed 模块不是 zip 而是 apk，构建链和生效方式都不同，单独走 `LSP骨架\`：

```powershell
cd .\LSP骨架
.\build.ps1            # 出 dist\lsp-baseline.apk
.\build.ps1 -Run       # 构建完直接装机
.\build.ps1 -Clean     # 先清 build\
.\tools\verify.ps1     # 装完验：框架状态 / 是否入库 / 加载证据 / 功能验收
```

用的是官方 **Modern Xposed API 102**，与本机 LSPosed v2.2.x 的框架 API 等级对齐，不是老的 XposedBridge 82。改包名时必须同时改 `AndroidManifest.xml`、`java\` 包目录、`META-INF\xposed\java_init.list` 三处——少改一处框架会**静默不加载**，不报错。

Modern API 的边界也写在那份说明里：没有 `XposedHelpers`、没有资源 hook、模块 App 不再被自己 hook。完整内容见 [`LSP骨架\README.md`](LSP骨架/README.md)。

---

## 做 PC 端托盘程序

手机侧做完的模块要搬到 Windows 电脑上，走 `PC骨架\`：手机侧专属的（生命周期脚本、`/data/adb`、面具页、adb 装机、真重启验收、iptables/SNI 分片/证书注入）一律删净，业务内核原样搬；PC 端不做主窗口 UI，只做一个托盘，托盘里固定四项——状态行、开机自启、启动后自动启动 `<功能名>`、手动关闭。

```powershell
cd .\PC骨架
.\tools\check.ps1            # 静态 14 段
.\build.ps1                  # 出包到 dist\
.\tools\verify.ps1           # 成品 8 项（解包真跑 -SelfTest + 真写一次自启键）
.\Start.cmd                  # 起托盘；-SelfTest 只看装配，-Restart 自我重启
```

裁剪口径、权限模型（提权组件）、系统状态快照与残留复位、日志与崩溃兜底、更新校验、环境事件、判据与检查清单，全在 [`PC骨架\README.md`](PC骨架/README.md)。

## 新建一个模块

```powershell
cd D:\工作流目录\模块开发基线
.\new-module.ps1 -Id mymod -Name "我的模块" -Desc "做什么用的" -Author "dioedh"
```

脚本会拦三种情况：id 不合法（必须小写字母开头）、仓库里已有同 id（会互相覆盖）、目标目录已存在。建完自动跑一次自检，不通过直接失败。

**不要手动复制骨架**——手复制最容易忘改 id，两个模块同 id 会装进同一个 `/data/adb/modules/<id>`，后装的把前一个覆盖掉。

---

## 打包

```powershell
cd .\modules\<模块名>
.\build.ps1              # 打包；在 modules\<模块名>\ 下自动递增版本
.\build.ps1 -Bump        # 强制递增版本
.\build.ps1 -NoBump      # 版本不变，原样打包

cd ..\..
.\build-all.ps1          # 全部模块
```

产物在模块自己的 `dist\` 下：

- `<id>-v<版本>.zip` 安装包
- `<id>-v<版本>.zip.sha256` 完整性校验
- zip 内附 `build-info.txt`：id / 版本 / 打包时间 / 机器名 / commit，排错时一眼定位

---

## 装机

```powershell
cd .\modules\<模块名>
.\tools\deploy.ps1                 # 装最新包，走 Magisk 官方安装器
.\tools\deploy.ps1 -Activate       # 装完立刻生效（无 system 替换时）
.\tools\deploy.ps1 -Zip 路径.zip   # 指定包
```

全程只调两次 adb（一次 push、一次 shell），安装流程一步不省：`customize.sh`、`set_perm_recursive`、`modules_update` 中转、`update` 标记全按 Magisk 原生逻辑走，与你在 Magisk 里手动刷 zip 完全同一条路径。实测 0.7–1.3 秒。

Magisk 的标准语义是装进 `/data/adb/modules_update`，重启才合并。加 `-Activate` 会先判断模块有没有实质 `system/` 替换：没有就直接合并到 `modules`、删 `update` 标记、拉起 `service.sh`，当场生效；有则拒绝热激活并说明必须重启。**脚本本身绝不重启设备。**
安装收尾只到这一次热激活拉起为止，之后不主动跑验收、不弹面板、不附加动作、不重复重启；动态验收只在正式检测或回退确认时再跑。

---

## 装上之后：动态检测

静态检查和动态检测是两条独立的线，边界很硬，互不调用：

| | `check.ps1` | `verify.ps1` |
|---|---|---|
| 时机 | 打包前 | 装机后 |
| 看什么 | 本地文件 | 设备状态 |
| 能答什么 | 包做得对不对 | 到底跑没跑、卡在哪、功能可用否 |

```powershell
cd .\modules\<模块名>
.\tools\verify.ps1              # 六段：安装 / 启用 / 执行 / 进程 / 功能 / 日志
.\tools\verify.ps1 -NoProbe     # 跳过效果验收段
```

**为什么必须靠打点**：shell 脚本执行完就退出，进程常常秒退，`ps` 抓不到。所以骨架在三个生命周期脚本的进入和退出各写一个时间戳到 `/data/adb/<id>/run/`——一个都没有＝本次开机从没执行；有 `.start` 没 `.end`＝中途退出或被 10 秒上限强杀。只靠进程和日志，永远说不出"卡在第几步"。打点写在数据目录而不是模块目录，是因为模块目录升级时整体替换，写里面的等于每次升级都丢一次。

**效果验收靠协议，不靠猜**：骨架不知道你的模块功能正常长什么样，所以不预设任何检查项，只要求模块按固定格式自报——`verify.sh` 每行输出 `名称|OK|说明` 或 `名称|FAIL|说明`，退出码 0 表示全部通过。缺这个文件、或一条格式行都没有，`check.ps1` 判失败直接打不出包，`verify.ps1` 判"功能未验收"。

LSP 型的验证逻辑不同（没有 shell 生命周期），读的是框架状态和 LSPosed 自己的模块日志，见 [`LSP骨架\README.md`](LSP骨架/README.md)。

---

## 发布

```powershell
cd D:\工作流目录\模块开发基线
.\tools\release-check.ps1 -Module .\modules\<模块名>
```

检查四类东西：

- `update.json` 与 `module.prop` 的 version / versionCode 是否一致，`zipUrl` 是否指向当前版本
- README 里有没有出现版本号（主页只写功能）
- `dist\` 里有没有与版本匹配的 `<id>-v<版本>.zip`
- 包内有没有订阅、节点、令牌类文件，有没有混进测试/热更脚本

**只检查，不上传。** 上传要动网络、令牌和 Release 资产，不可逆，一律人工确认后执行。完整的发布口径（主页文案要求、回读校验、红线）见 [`发布规范.md`](发布规范.md)。

---

## 生命周期脚本

三个脚本名写错就永远不执行，而且不报错，`check.ps1` 会拦 `boot-complete.sh` 这种拼写。

| 文件 | 时机 | 注意 |
|---|---|---|
| `post-fs-data.sh` | data 已挂载、zygote 未起 | **阻塞**，Magisk 上限约 10 秒，别在这里 sleep |
| `service.sh` | 开机后期，与系统并行 | 不是前台进程，要常驻得自己管循环 |
| `boot-completed.sh` | 系统完全开机后 | Magisk 下 MMT 会自动加开机等待，别再自己写等待循环 |

三个脚本里**不许把模块路径写死**（`/data/adb/modules/xxx` 这类，`check.ps1` 直接判失败）。`MODPATH`/`MODDIR`/`MODID` 的取法分两种情况：

- **MMT 模式**（自带 `common/functions.sh`）：安装与运行阶段都会注入，直接用注入值。
- **Magisk 原生模式**（只有 `customize.sh`，骨架默认形态）：**启动时不注入**——实测 `/proc/<pid>/environ` 里只有 `PWD=/`。所以必须自己兜底，骨架三个模板用的都是这一行：

```sh
: "${MODDIR:=${0%/*}}"
```

意思是"有注入用注入值，没有就按脚本路径自己算"。裸写 `MODDIR=${0%/*}` 也能跑，但会把安装期注入的值覆盖掉，`check.ps1` 给 WARN 并提示换成兜底写法。

---

## 版本与提交

- 每个模块版本号**独立递增**，互不影响；除最高位外每段只用一位数字，超 9 向高位进（1.9.9 → 2.0.0；最高位例外，9.9.9 → 10.0.0）
- 提交信息带模块名：`<模块名>: 修复 xxx`
- `dist\` 不入库（已 gitignore），要发版就传到 Release

---

## 开发约定

骨架层面管到底的几条，`check.ps1` 能强制的都已经写成检查项：

- **改法落在原生实现里，不在外面加层**。改动落在导致问题的那几行、那一段，与改动大小无关：条件写错就改那个条件，结构承载不住就在原生实现里把那段重写到位（判据见 `执行者约束.md` 第 3.4 条）。新版可用之后把被替换的那段旧逻辑删干净，不留兼容分支——留着两套实现，等于把缺陷藏进"看不出走了哪条"的那一半。零缺陷是收尾标准：静态检查无 FAIL、验收无 FAIL、测试期发现的缺陷全部修完再报完成。
- 动手前过三问：**改的是导致问题的那处判断吗**、**有没有留下 `if 旧 else 新` 这种并存分支**、**有没有 `_old` / `_v2` / `bak` 这类命名**。第一问答"是"、后两问答"没有"，才算修在原生实现里；否则就是在外层加了一层挡症状。
- **要回退就整版还原，不许手工往回改**。决定不要这次更新了，直接用版本控制把文件取回上一版——整次作废用 `git revert <提交>`（保留历史、可追溯），只撤某个文件用 `git checkout <上一版提交> -- <路径>`。不要在现有代码上手工删掉新加的东西、再把旧代码一行行敲回去：那样改出来的不是上一版，是你印象里的上一版，漏掉的、记错的、顺序不同都会悄悄留下；而且工作树和上一版的 blob 对不上，`git diff` 一片红，以后查不出"什么时候退的、退到了哪一版"。
- **包内只放本体脚本**：`post-fs-data.sh`、`service.sh`、`boot-completed.sh`、`customize.sh`、`action.sh`、`uninstall.sh`、`verify.sh` 加业务 `.sh`。测试、调试、热更、打包脚本不进包，也不上云。
- **运行期产物只进一个目录**：`/data/adb/<id>/` 放打点、日志、缓存、配置，模块目录只放代码。不许往 `/sdcard`、`/storage/emulated` 写，不许直接写 `/system`；`/data/local/tmp` 只准放一次性临时文件。卸载时 `uninstall.sh` 把整个数据目录删掉，`check.ps1` 拦前三类散落写法。
- **安装包只放 `dist\`**，桌面不建快捷方式；散落在模块根目录的 `.zip` 会被检查出来。
- **整包重打，禁止单文件热替换**。热替换能让包内文件与 `version` 脱钩，出问题时无法复现。
- **`description` 只写功能不写版本号**，不超过 120 字符，模块卡片超出会截断。
- **私有库是唯一真源**，本地只是 clone 副本；改完不自动推送。
- **检测套件自己出缺陷只改套件**，不因此给模块加版本号或重打包。
- **回退之后照样重验，版本号继续往前**。还原完要重跑 `check.ps1`，涉及行为的还要 `verify.ps1` 真机跑；不能因为"这是旧代码、以前验过"就跳过——退回去的那一版，在现在的骨架和现在的设备上未必还成立。版本号按发布规范第 11 条继续往前挪：已经对外发出去的号收不回来，不许写回旧号。
- **部署、热更的临时文件用完即清**，`/data/local/tmp` 下那堆备份目录就是这么来的。

---

## 骨架升级

骨架改动只改骨架目录本身（`模块基线\`、`LSP骨架\`、`PC骨架\`），已建好的模块**不会自动同步**。这是故意的：共享一份 `check.ps1` 看着省事，但那份一旦改坏，所有模块会同时打不出包。

需要同步时只许走工具，禁止手工 `Copy-Item`（R24）：手拷会把源目录塞进目标目录变成 `X\X`，也会把模块私有的编译阶段一起覆盖掉，而且覆盖完不报错。

```powershell
# 默认只同步 tools\check.ps1 与 tools\verify.ps1，按白名单逐文件写
.\tools\sync-to-module.ps1 -Module .\modules\<模块名>
# 先看计划，不落盘
.\tools\sync-to-module.ps1 -Module .\modules\<模块名> -DryRun
# 改过安装流程时，显式点名要跟的文件
.\tools\sync-to-module.ps1 -Module .\modules\<模块名> -Files tools\check.ps1,tools\verify.ps1,customize.sh,uninstall.sh
```

`build.ps1` 故意不在默认白名单：模块常在它上面加私有阶段（先跑 `src\build-src.ps1` 重建二进制），整体覆盖会把那段删掉且不报错，工具只报差异，交人工合并。`features.md` 只在模块没有时补模板，已有的表是模块自己的内容。LSP 线用 `-From .\LSP骨架` 指向另一条骨架，两条线的文件互不通用。

**模块自己的判据写在 `tools\check.local.ps1`，不要写进 `check.ps1`。** 同步工具之所以敢整份覆盖，前提就是 `check.ps1` 里只有公共判据。模块专属的（本模块壳叫什么、页面放在哪、哪个包里必须有什么）放 `check.local.ps1`：骨架第 19 段会 dot-source 它，同一作用域，里面可以直接用 `$Root`、`$out`、`Add-Result`，不需要自己解析参数；LSP 线那份用的是 `$fail` / `$warn` 两个 List，按 `$fail.Add(...)` 报失败。把私有判据写进 `check.ps1` 的后果很隐蔽——同步一次就被删掉，而且删完检查照样是绿的，没人会发现少了一项。

公共判据也不要抄一份进私有文件。页面基线体检直接调 `Test-PageFile -Path <文件> -Label <显示名>`（骨架已定义），写 `$fail.Add(...)` 之外不要复制那几十行正则——抄一份的结果是两边规则各自漂移，改了骨架模块那份还是旧的。

哪次改了什么、要不要跟，看 `CHANGELOG.md`。

**判断某个模块的套件是不是旧的**：看它 `tools\check.ps1` 第二行的 `# suite: N`，跟骨架目录里的比。号不一样就说明骨架在它之后改过，该考虑同步；改了哪一档去 `CHANGELOG.md` 对。
