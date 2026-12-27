# LSP 骨架

LSPosed 模块的骨架，产出 `.apk`。

- **装法**：普通 APK 安装，在 LSPosed 管理器里勾作用域后启用
- **构建**：aapt2 → javac → d8 → zipalign → apksigner
- **生效**：勾好作用域后重启目标进程
- **入口**：`META-INF/xposed/java_init.list` 里登记的类

这个目录自成一套：自己的 `build.ps1`、自己的 `tools\`、自己的验收机制。不要从这里往外复制文件，也不要把别处的骨架文件搬进来。

---

## 用的哪套 API

**Modern Xposed API 102**（官方 `io.github.libxposed:api`），不是老的 XposedBridge 82。

理由：

- LSPosed 官方把 Modern API 定义为 legacy 的重构替代，新能力只在这边：动态申请 scope、跨进程共享、`Invoker` 直接调用、方法去优化、模块与框架双向通信。
- legacy 的 `de.robv.android.xposed.*` 只保留兼容，不再演进。
- 本机 LSPosed `v2.2.2 (7958)` 的框架 API 等级实测为 **102**，与 `META-INF/xposed/module.prop` 里的 `minApiVersion` / `targetApiVersion` 完全对齐。

`framework.dex` 里两套 API 是**并存**的，legacy 模块不会被淘汰，但新模块没有理由从 legacy 起步。

### Modern API 的硬边界（框架决定，不是骨架取舍）

- **没有 `XposedHelpers`**。方法要自己 `getDeclaredMethod`，钩子靠 `Hooker.intercept(Chain)` 实现。要便利层就自己引 `libxposed:helper`，骨架刻意不带。
- **没有资源 hook**。改文案、图标、布局这类资源替换在 Modern API 里做不了，只能 hook 代码逻辑。
- **模块 App 不再被自己 hook**。原来靠自我 hook 判断"激活状态"的做法失效，要用 service 通信。
- **必须声明 `minApiVersion` / `targetApiVersion`**，框架按这个决定加不加载。

---

## 目录

```
LSP骨架/
├─ AndroidManifest.xml        模块名用 android:label，描述用 android:description
├─ java/com/baseline/lsp/
│   └─ MainHook.java          入口类，继承 io.github.libxposed.api.XposedModule
├─ res/values/strings.xml     模块名与描述
├─ META-INF/xposed/
│   ├─ java_init.list         入口类全名，一行一个
│   ├─ module.prop            minApiVersion / targetApiVersion / staticScope
│   └─ scope.list             作用域包名，一行一个
├─ features.md               功能清单：模块提供哪些功能、由谁保证，check.ps1 拿它对账
├─ build.ps1                  完整构建链
├─ tools/
│   ├─ check.ps1              打包前静态检查（manifest / 入口 / API / scope 一致性）
│   └─ verify.ps1             装机后运行时检测（框架状态 / 入库 / 加载证据）
├─ deps/                      api aar 与解出的 classes.jar（不入库，首次构建自动下载）
└─ dist/                      产物 lsp-baseline.apk（不入库）
```

---

## 构建

```powershell
cd D:\工作流目录\模块开发基线\LSP骨架
.\build.ps1            # 完整重建
.\build.ps1 -Clean     # 先清 build\
.\build.ps1 -Run       # 构建完直接 adb install
```

依赖 `D:\AndroidToolchain`（aapt2 / d8 / zipalign / apksigner、JDK 17、android-34 的 android.jar）。用别的路径就加 `-Toolchain`。

首次构建会自动从 Maven Central 拉 `api-102.0.0.aar` 到 `deps\`，解出 `classes.jar` 只用于编译期，**不进 APK**——运行时用的是框架注入的那份。

签名密钥 `lspbaseline.jks` 首次构建自动生成，口令默认 `lspbaseline`，不入库。正式模块务必换掉。

---

## 装与启用

```powershell
adb install -r dist\lsp-baseline.apk
```

然后在 LSPosed 管理器里启用模块、勾选 `scope.list` 里的包名，重启目标进程。

`scope.list` 默认是 `com.android.settings`，只为了让骨架能立刻验证链路，改模块时换成自己的目标。

---

## 装完怎么验

LSPosed 没有 shell 生命周期，判断不了"脚本跑没跑"，只能读框架自身状态和日志。

```powershell
.\tools\verify.ps1                  # 自动选唯一在线设备
.\tools\verify.ps1 -Login           # 额外查作用域内的目标应用是否在跑
.\tools\verify.ps1 -Json            # 机器可读
.\tools\verify.ps1 -Save            # 结果留档到 dist\verify-<包名>-<时间戳>.json
```

六段看下来：

| 段 | 判什么 | 依据 |
|---|---|---|
| 框架 | LSPosed 守护进程在不在、API 够不够 | `lspctl --json status` |
| 安装 | APK 是否真装到设备 | `pm list packages` |
| 登记 | 框架有没有扫到并记入配置 | 只读 grep `modules_config.db`（库是 WAL 模式，不写不碰） |
| 执行 | 模块有没有在某个进程里真的跑过 | `/data/adb/lspd/log/modules_*.log` 里按包名检索 |
| 功能 | 模块自报的效果到底成没成 | 日志里的「名称\|OK\|说明」协议行 |
| 目标 | 作用域内的应用是否正在运行 | `pidof`（`-Login` 才做） |

**一条容易误判的区分**：日志里没有记录，通常不是模块坏了，而是作用域内的应用从上次开机后就没启动过。LSP 模块只在目标进程创建时被注入，进程不在就一行日志都没有，属正常。`verify.ps1` 遇到这种情况判"提示"而不是"失败"，并提示你打开一次目标应用再看。

骨架里这几行 `log()` 是判断依据，不要删：

- `加载|OK|进程 <进程> api=<等级>` —— 框架注入成功，同时把真实 API 等级写进日志，可与 `module.prop` 的 `targetApiVersion` 对账
- `注入|OK|已就绪 <包名>` —— 走完整个加载链。只有 `加载` 没有 `注入`，说明注入成功但后续 hook 装配中途抛了异常

**效果验收靠协议**：任何 `名称|OK|说明` / `名称|FAIL|说明` 格式的日志行都会被 `verify.ps1` 收走当作验收结果。骨架只认格式，不预设检查什么内容——你的模块干了什么，就在哪里多打一行。没有协议行时 `verify.ps1` 判"功能未验收"，`check.ps1` 也会拦着不让构建。

**功能清单**：`features.md` 是一张三列表，写明模块每个功能由谁保证——`log`（入口类里要有同名协议输出）、`manual`（只能人工看）。`check.ps1` 拿它对账：标了 `log` 却在入口类里找不到同名协议串的，直接判失败。这里没有 `lifecycle` 这一档，LSPosed 模块没有 shell 生命周期。

这一条防的是**沉默通过**。模块加了新功能，没补协议行，`check.ps1` 不会自己发现，验证一路全绿，可那条功能从来没被验证过。功能清单把这个缺口显性化：加功能就得同时说清它靠哪一行日志证明自己能用。

### 检查套件自己的版本（`# suite`）

`tools\check.ps1` 与 `tools\verify.ps1` 第 2 行是 `# suite: <号>`（以脚本实际内容为准，本文不复述具体数字）。这不是模块版本，是这两个检查脚本的版本：

- 检查项或判据有变化（加一条、删一条、口径改了）就把数字 +1，两个脚本各自独立编号，其余文件不用跟着动；
- 发布前对一眼这个数字——对不上当前骨架，说明这份模块的检查脚本是从旧骨架复制的，可能漏了后来补的检查项；
- 只改检查脚本不升模块版本，两者不是一回事。

zip 线（`模块基线\`）用同一套约定，编号自成一套，两边互不参照。

---

## 自检链：模块自己证明自己（§38）

手机侧 zip 线是「开机钩子拉 `selfcheck.sh`」，apk 线没有开机钩子，但**检测不能退回成「靠人敲 `verify.ps1`」**——交付出去以后没有执行者。本线按宿主生命周期取等价时机：

| 项 | 本线口径 |
|---|---|
| 跑的时间点 | 模块被框架加载、作用域首次生效后跑一轮（`MainHook` 初始化完成、`scope.list` 里的目标进程第一次进来时） |
| 只跑一次 | 同一模块进程生命周期只跑一次，用进程内静态标记去重；目标进程重启算新的一次 |
| 跑什么 | 入口类能被框架解析、`scope.list` 非空且包名存在、`module.prop` 的 API 版本与框架不冲突、自己的配置可读 |
| 结论落哪 | 模块自有数据目录的 `run/selfcheck.txt`（骨架默认 `/data/adb/<id>/run/selfcheck.txt`；改用别的路径要在本 README 与 `verify.ps1` 同提交写清），格式与 zip 线同一口径：首行 `<启动标识> <启动秒数> <版本>`、逐项 `名称|OK 或 FAIL|说明`、末行 `结论|OK|…` 或 `结论|FAIL|…` |
| 执行者只读 | `verify.ps1` 是深度验收（可重复、可更重），不得替代自检；读结论只看模块写出来的那份，不替模块跑 |
| 有界 | 单项有超时、跑完即退，不常驻、不周期巡检（§26 / §36 订正口径） |
| 判据 | 落自检入口的同一提交里，本线 `tools\check.ps1` 补对应判据；当前骨架尚未实现自检入口，判据随实现一起进 |

---
## 换成自己的模块，改这几处

1. `AndroidManifest.xml` 的 `package`
2. `java\` 下包目录和类名
3. `META-INF\xposed\java_init.list` —— 必须是入口类的**全名**
4. `META-INF\xposed\scope.list` —— 目标包名
5. `res\values\strings.xml` —— 模块名和描述（`module_desc` 硬限 120 字符，超了 `check.ps1` 判失败）
6. `build.ps1` 顶部的 `PKG` / `ENTRY` / `OUT_NAME`

改包名时，第 1、2、3 处必须同时改，只改一处框架会找不到入口类，且**不会报错**，只是静默不加载。

---

## 开发约定

- **改法落在原生实现里，不在外面加层**。改动落在导致问题的那几行、那一段，与改动大小无关：条件写错就改那个条件，结构承载不住就在原生实现里把那段重写到位（判据见根仓库 `执行者约束.md` 第 3.4 条）；新版跑通后删干净被替换的那段，不留两套实现。零缺陷指：静态检查无 FAIL、协议日志验收无 FAIL、测试期发现的缺陷全部修完，不是"能加载就算完"。
- 运行期不要往 `/sdcard`、`/storage/emulated` 写文件，用模块自己的 app 数据目录；确实要放公共位置时，路径必须带包名，卸载时自己清掉。
- 私有库是唯一真源，本地只是副本；改完不自动推送。

---

## 骨架本身不做什么

- 不挂任何目标包，只打 `加载|OK|` / `注入|OK|` 两行协议日志
- 不带 Activity、不带设置界面、不带资源文件
- 不带 helper、不带防腐、不带作用域自动申请

这些是业务层的事，骨架只保证"能编译、能被框架识别、能加载"。

---

## 已知限制

- **lambda 不可用**。`android.jar` 里没有 `java.lang.invoke.LambdaMetafactory`，`javac -bootclasspath android.jar` 直接编译失败。钩子一律用匿名内部类，`MainHook.hookMethod` 就是范例。
- 无版本号以外的签名保护，`apksigner` 输 v1+v2+v3，装哪都行。
