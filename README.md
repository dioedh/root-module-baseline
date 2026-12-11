# Root 模块基础仓库

Magisk / KernelSU / APatch 模块与 LSPosed 模块的地基。不装任何业务，只解决五件事：**骨架对不对、检查拦不拦得住、装机快不快、装上跑不跑得起来、发布合不合规**。

真源是仓库：`github.com/dioedh/root-module-baseline`（私有）。本地目录只是 clone 副本，删了、换机器都能 clone 回来。

```powershell
git clone https://github.com/dioedh/root-module-baseline.git "D:\工作流目录\模块开发基线"
```

规矩：**开工前 `git pull`，收工跑 `.\sync.ps1`**。不推就等于没存。

---

## 这个仓库是什么

四块拼起来，构成一个模块从创建到发布的完整链路：

| 块 | 位置 | 作用 |
|---|---|---|
| **骨架** | `模块基线\`、`LSP骨架\` | 结构正确的最小模块：前者产出 zip（Magisk/KSU/APatch），后者产出 apk（LSPosed） |
| **工具** | `tools\`、`模块基线\tools\`、根目录脚本 | 建模块、检查、打包、装机、发布前检查 |
| **规范** | 本文件 + `发布规范.md` | 开发约定、发布口径、红线 |
| **模块** | `modules\` | 实际开发中的模块，每个独立版本号，`modules\*` 不入库 |

两条骨架线产物不同、构建链不同、检查点不同、**验收协议也不同**，完全互不复用：

- `模块基线\` —— zip + 生命周期脚本，效果验收靠模块根目录的 `verify.sh` 输出
- `LSP骨架\` —— apk + aapt2/javac/d8 构建链，效果验收靠入口类 `log()` 落到 LSPosed 日志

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

- `<id>-<version>.zip` 安装包
- `<id>-<version>.zip.sha256` 完整性校验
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
- `dist\` 里有没有与版本匹配的 `<id>-<version>.zip`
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

- **改动在原有实现上重构，不打补丁，重构后零缺陷**。旧逻辑本来就不对，才需要改；正确做法是直接改写它，而不是在外面套一层 if 把新行为挡在前面。新版跑通之后把旧代码删干净，不留兼容分支——留着两套实现，等于把缺陷藏进"看不出走了哪条"的那一半。零缺陷是收尾标准：静态检查无 FAIL、验收无 FAIL、测试期发现的缺陷全部修完再报完成。
- 动手前过三问：**旧的那段代码删了吗**、**有没有留下 `if 旧 else 新` 这种并存分支**、**有没有 `_old` / `_v2` / `bak` 这类命名**。三个都答"没有"才算重构，否则就是补丁。
- **包内只放本体脚本**：`post-fs-data.sh`、`service.sh`、`boot-completed.sh`、`customize.sh`、`action.sh`、`uninstall.sh`、`verify.sh` 加业务 `.sh`。测试、调试、热更、打包脚本不进包，也不上云。
- **运行期产物只进一个目录**：`/data/adb/<id>/` 放打点、日志、缓存、配置，模块目录只放代码。不许往 `/sdcard`、`/storage/emulated` 写，不许直接写 `/system`；`/data/local/tmp` 只准放一次性临时文件。卸载时 `uninstall.sh` 把整个数据目录删掉，`check.ps1` 拦前三类散落写法。
- **安装包只放 `dist\`**，桌面不建快捷方式；散落在模块根目录的 `.zip` 会被检查出来。
- **整包重打，禁止单文件热替换**。热替换能让包内文件与 `version` 脱钩，出问题时无法复现。
- **`description` 只写功能不写版本号**，不超过 120 字符，模块卡片超出会截断。
- **私有库是唯一真源**，本地只是 clone 副本；改完不自动推送。
- **检测套件自己出缺陷只改套件**，不因此给模块加版本号或重打包。
- **部署、热更的临时文件用完即清**，`/data/local/tmp` 下那堆备份目录就是这么来的。

---

## 执行与汇报

**这一节约束的是执行者本身（AI 助手或人），不是模块代码，也不属于发布条款。** 它和模块质量无关，只看过程透不透明。

**不论什么操作，只要有操作就必须实时贴出来。** 范围是全部，不分类别、不分大小：

- 读文件、查目录、看状态、看日志
- 改文件、写文件、删文件、改配置
- 跑命令、跑脚本、起进程、杀进程
- 连设备、连平台、调接口、上传下载
- 等待、重试、回滚、清理

每一步怎么贴：

- **动手前**：说明这一步做什么、为什么做，把要跑的命令、要改的文件路径、要传的参数原样贴出来。
- **执行后**：立刻贴关键结果——原始输出的关键几行、退出码、命中了什么、报了什么错，不要只说"已完成"。
- **一步一贴，按顺序**。不许攒到最后合并成"我都做了"。
- **失败同样要贴**，包括重试：第一次怎么失败的、改了什么再试、结果如何。静默重试等于隐瞒。
- **长输出可以截断，但必须留下能定位的行**：文件名、行号、FAIL/WARN 原文。只留结论等于没贴。

判定：别人只看对话记录，就能把整个过程照着复现一遍，才算贴到位。

简单任务可以少说话，但不能省步骤——"简单"不是跳过的理由。过程不透明的操作，出问题时无法复现，也无法判断是命令错了还是判断错了。

---

## 发现缺陷必须当场处理

这条和「执行与汇报」一样，约束的是执行者本身，不是模块条款。

在做任何事情的途中——读文档、跑检查、改代码、推平台——只要发现骨架仓库里有缺陷、写错的地方、对不上的地方，必须当场提出来并改掉。不许绕过去，不许记成"以后再说"，不许心里明白嘴上不讲。

要当场报的几类：

- **文档与代码不符**：规范里写的检查项脚本里没有；脚本做了的事规范没记；路径、文件名、参数名、默认值、行为描述对不上真实代码
- **代码之间打架**：两处逻辑对同一情况给出不同结果；一个函数假设 A 成立，调用方却按 B 传参
- **注释骗人**：注释说在调用 X，实际调的是 Y；注释写"不会发生"，代码里却没拦
- **残留与重复**：同一段逻辑抄了两份；检查项还在验已经删掉的功能；留着上一版的兼容分支
- **配置自相矛盾**：`.editorconfig` 与 `.gitattributes` 打架；`.gitignore` 说排除、实际却入库
- **写着禁止但拦不住**：文档明令不许，却没有任何检查能发现，谁都能悄悄犯

发现之后按这个顺序办：

1. **先讲清楚**：是什么、在哪个文件哪一行、为什么不对、会造成什么后果。不写"某处有点问题"这种没法下手的描述
2. **当场改**，不留待办。改的时候按"重构不打补丁"办，不要为了让当前这一步先过去而在旁边加特判
3. **报影响面**：会波及其他模块的说清是哪些、要不要同步；只影响骨架自身的，说明不会外溢
4. **记进 `CHANGELOG.md`**：顺手改的也要记，否则下一个人看不出这里被动过

分寸：拿不准是不是缺陷时，按"疑似"报出来并给判断依据，把决定权交回去，不要沉默；不要为了让检查变绿把缺陷解释成设计，也不要因为改起来费劲就绕开；与当前任务无关的缺陷照样要报，是否这次一起修由你定，但发现了不说不行。

## 骨架升级

骨架改动只改骨架目录本身（`模块基线\`、`LSP骨架\`），已建好的模块**不会自动同步**。这是故意的：共享一份 `check.ps1` 看着省事，但那份一旦改坏，所有模块会同时打不出包。

需要同步时手动拷过去，业务脚本不动。改的是哪个文件就拷哪个，别整目录覆盖：

```powershell
# 检查与打包
Copy-Item .\模块基线\tools\check.ps1  .\modules\<模块名>\tools\check.ps1
Copy-Item .\模块基线\tools\verify.ps1 .\modules\<模块名>\tools\verify.ps1
Copy-Item .\模块基线\build.ps1        .\modules\<模块名>\build.ps1
# 安装期脚本：改过 service.d 清理或安装流程时，这两个必须跟
Copy-Item .\模块基线\customize.sh    .\modules\<模块名>\customize.sh
Copy-Item .\模块基线\uninstall.sh    .\modules\<模块名>\uninstall.sh
# 功能清单：只在模块还没有这份文件时拷模板，已有的表是你的内容，别覆盖
if (-not (Test-Path .\modules\<模块名>\features.md)) {
    Copy-Item .\模块基线\features.md .\modules\<模块名>\features.md
}
```

LSP 线同理，把 `模块基线` 换成 `LSP骨架`：`tools\check.ps1`、`tools\verify.ps1`、`build.ps1` 直接拷，`features.md` 只补缺。

哪次改了什么、要不要跟，看 `CHANGELOG.md`。

**判断某个模块的套件是不是旧的**：看它 `tools\check.ps1` 第二行的 `# suite: N`，跟骨架目录里的比。号不一样就说明骨架在它之后改过，该考虑同步；改了哪一档去 `CHANGELOG.md` 对。
