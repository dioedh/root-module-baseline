# 骨架变更记录

只记骨架本身（`模块基线\`、`LSP骨架\`、根文档），不记具体业务模块。

**已建好的模块不会自动同步。** 骨架改动只改骨架，模块要跟就自己把对应文件拷过去——共享一份 `check.ps1` 看着省事，但那份一旦改坏，所有模块会同时打不出包。看这里判断某个改动跟自己有没有关系。

## 2026-12-16

- **新增 §24 检测以功能为主：围绕模块核心功能验收，影响核心功能就修、不论 bug 长在哪层**
  - 起因：检测容易滑向"把代码里能查的都查一遍、能挑的毛病都挑一遍"，结果是 bug 修不完、交付无限往后拖，而模块本来要干的事未必真的通了。
  - 改法：新增 §24——每个模块先认核心功能（它存在的唯一理由），检测围绕它定功能域与判据；判据要落在使用路径上，能得出"用户实际能不能用"；静态检查只算门槛，验收结论只由功能检测给出；缺陷按"会不会少干一件承诺的事"分：会影响核心功能的必修，**不论 bug 长在哪一层（公共函数、启动脚本、依赖都不免责）**，修到功能恢复即止、不顺手重写无关代码；不影响核心功能的记录不阻塞；检测面跟着功能域走，对不上功能域的检测项按噪音删掉，且检测面不扩不等于修复面不跨层。
  - 边界：不豁免静态检查门槛（红了先修进门），也不豁免上传发布人工确认；§3 根因解决的对象是影响核心功能的缺陷，不是每处代码瑕疵。
  - 同步：§5 借口表补"代码里还有能改的地方，先不能交付""这个 bug 不在功能代码里，先不管""检测项多加几条更保险"三行；`大纲.md` 职责摘要与第 2 节摘要、`AGENTS.md` 索引补"检测以功能为主"。纯人守口径条款，无机器判据。
  - 后续修正（002e785）：24.3 的原措辞容易被读成"别处的 bug 不管"，改为按影响判、不按位置判——只要会拖垮核心功能，长在公共函数、启动脚本、依赖里也必修；并补"修到核心功能恢复即止""检测面不扩不等于修复面不跨层"两条边界。
  - 影响面：只动 `执行者约束.md`、`大纲.md`、`AGENTS.md`、`CHANGELOG.md`；`check.ps1` 零改动。

- **新增 §23 自主决策：把模块做到位，不把拍板抛给用户**
  - 起因：执行者遇到常规问题也停下来反问"要不要修 / 选哪个 / 要不要打包"，把定位和方案选择外包给用户；目标应是让模块做到它该做的事，不是让人来拍板。
  - 改法：新增 §23——根因修法、搬/写取舍、方案择优、常规执行（改文件、检查、打包、装机复测）、工具链补齐都由执行者自己定，直接做到验收；只有三类交回用户：上传/Release 等红线动作、对话指令与规范冲突、目标本身缺失。交回时先给现状、根因、建议，不甩空白问题。
  - 边界：自主决策不豁免上传/发布人工确认与禁真重启设备；§3.2 只堵"修不修"，本节扩到全流程决策权。
  - 同步：§5 借口表补"两个方案选哪个""要不要打包/装机"两行；`大纲.md` 职责摘要与第 2 节摘要、`AGENTS.md` 索引补"自主决策"。纯人守过程条款，无机器判据。
  - 影响面：只动 `执行者约束.md`、`大纲.md`、`AGENTS.md`、`CHANGELOG.md`；`check.ps1` 零改动。

- **§3.3 去掉许可证门槛：仓库上有可用源码、可照搬就直接搬**
  - 起因：旧条文按许可证把"能不能搬"分三档，又在结论表留了"直接用"档，自相矛盾；能照搬的东西被推着重写。
  - 改法：不再查许可证、不留版权 / 许可声明条款。判据只留两条技术前提——可考证（仓库 URL + commit 号或版本号仍能打开，查不到出处不入库）、口径兼容（PS 5.1 / API 级别 / `sh` 非 `bash` / 编码换行，对不上就必须改）。两条都过就直接搬，不为重写而重写；检索不到现成的才自己写。
  - 出处仍要记：`templates\` README「参考来源」小节写 URL + commit/版本 + 取用方式；整段搬进来连出处都不写，仍然不算检索。
  - 同步：`templates\ca-cert\README.md` 去掉"取不到许可文件就不放原样"的判断，小节标题改「来源」；§3.3 标题与借口表措辞对齐"搬还是写"。
  - 影响面：只动 `执行者约束.md`、`templates\ca-cert\README.md`、`CHANGELOG.md`；无机器判据要改，两条线 `check.ps1` 零改动。

- **新增 R34 + 约束 §22：工具先落本地再调用，本地缺才回源**
  - 起因：工具一直在平台侧现取现用——每次都要重新拉，看不到本地仓库、改不了本地文件、断网就停；本地缺了也只能手工往工具链目录里塞文件，塞完没有任何记录说明这批文件哪来的。
  - 口径：工具一律下到本地再调用；本地在就用本地，本地缺才回源，回源后落在本地继续。三类工具分别落位——仓库脚本随 clone、编译链在 `D:\AndroidToolchain`（`$env:ANDROID_TOOLCHAIN` 可覆盖）、上游依赖在各线 `deps\`。
  - 回源账本：新增 `tools\toolchain.manifest.json`，记 id / 官方 url / size / SHA1 / SHA256 / 落位目录 / 探针文件；`officialHosts` 白名单只收 `dl.google.com`、`github.com`、`objects.githubusercontent.com`、`release-assets.githubusercontent.com`。
  - 校验基准是实测得来的，不是照抄：本地四个 zip 的 SHA1 全部对上 Google SDK 清单（`repository2-1.xml` / `repository2-3.xml`），Temurin JDK 的 SHA256 对上官方 `.sha256.txt`。`platform-34` 的官方文件名是 `platform-34-ext7_r03.zip`（rev3），按 `platform-34_r03.zip` 猜是 404。
  - 实现：`tools\build.ps1` 新增 `-FetchMissing`（按清单补本地缺项，`-AllTools` 连可选工具一起补）、`-CacheDir`（默认 `%LOCALAPPDATA%\root-module-baseline\toolchain-cache`）。顺序是 本地探针 → 本地缓存（大小 + SHA256 都对才算命中）→ 回源下载 → 校验 → 解压到临时目录再整体换位；任一步不符就删半截、报错、不落盘。缺工具链时输出补齐命令，不再只报缺就算完。
  - 判据：`check.ps1` 新增第 32 段——清单存在且字段全、url 只收官方域名、sha256 必须 64 位、`build.ps1` 必须带 `-FetchMissing` 且读清单、除 `build.ps1` 外不许有第二处「下载 + 解压」、仓库里出现 `android-14` / `android-34` / `jdk-17*` / `.inflate_*` 判 FAIL。
  - 实测（临时工具链根 + 临时缓存，非真实环境）：① 本地齐 → 三件全部 `action=local`、不回源、exit 0；② 空工具链不带 `-FetchMissing` → 列 6 项缺失 + 给补齐命令 + exit 2；③ 缺 build-tools 带 `-FetchMissing` → 真实下载 58 MB、SHA256 通过、解压落位、四个探针到位、exit 0（3.4 秒）；④ 复跑同缓存 → `action=cache`，不再下载；⑤ 把缓存包尾追 7 字节 → 判「缓存不认」、删掉重拉、校验通过后落位。
  - 顺带修掉的缺陷：`Say` 原来用 `Write-Output`，函数里调用时日志会被调用方的 `$x += (函数)` 收进变量、凭空消失（实测非 `-Json` 模式缓存命中那段日志整段丢了）。现改为直写控制台，`-Json` 仍走 stderr。
  - 顺带修的过期数字：约束 §5 借口表写着「31 条铁律里纯机器能拦的有 16 条」，实际早已 33 条；现改为不写死条数的表述，并对齐真实统计（34 条中纯机器 18 条）。`AGENTS.md`、`大纲.md` 的「33 条」「十二类 / 十九个探针」同步改为 34 条、25 个。
  - 探针：`selftest-check.ps1` 加 5 个（镜像域名、校验值残缺、缺补齐能力、工具本体入仓、合规不误伤），25 探针 0 漏检。
  - 影响面：`执行者约束.md`、`发布规范.md`（R34，铁律 33→34）、`tools\toolchain.manifest.json`（新增）、`tools\build.ps1`、`模块基线\tools\check.ps1`、`tools\selftest-check.ps1`、`AGENTS.md`、`大纲.md`、`.gitattributes`。模块侧要跟就各自拷 `check.ps1`；两条线的 `build.ps1` 零改动。

- **约束 §1 补过程透出节奏：做完一个问题就贴一块，再做下一个**
  - 起因：体感"操作做完了才一次性贴上来，中间过程看不见"。查现行 §1 只约束了最终记录块要完整可复现，没写阶段间逐步透出；执行上又把多阶段攒到最后倒出。
  - 改动：§1 第 9 行改为做完一个问题即贴、再进下一个；第 16 行明确块内合并、块间逐步透出、不等全部跑完；禁止项补"把过程攒到全部完成才贴出"。§16 第 272 行去掉"只回关键结果"，补明批量合并的只是同一问题内多条命令，命令与原始结果不许省。
  - 边界保留：不是每条命令发一条消息；同一问题内多条命令仍合并成一块。
  - 影响面：只动 `执行者约束.md`，判据脚本零改动；两线三遍 0 失败，19 探针 0 漏检。
  - 顺带补记上一轮漏提交的判据修正：第 23b 段 bashism 黑名单先屏蔽单/双引号内程序体（awk 脚本里的 `==`、`function` 是合法语法，不是 shell bashism），引号外的真 bashism 仍命中；临时副本验证：引号内 `==` 不误报，引号外 `==` 照常 FAIL。配套 `selftest-check.ps1` 加负向探针（awk 程序体应放行，被判据点名即误伤），共 20 个探针。

- **新增 R33 + 约束 §21：权限位、SELinux 上下文与 mksh 方言判据补齐**
  - 起因：之前全仓扫过，SELinux / 权限 / mksh 语义差异没有任何静态判据；`sh -n` 走 Git bash，拦不住 bash 专属语法。
  - 检索（§3.3，对照上游）：`topjohnwu/Magisk` `scripts/util_functions.sh` 的 `set_perm()` 口径为 chown → chmod → chcon，上下文缺省 `u:object_r:system_file:s0`；权限位目录/二进制 0755、文件 0644。来源 `https://raw.githubusercontent.com/topjohnwu/Magisk/master/scripts/util_functions.sh`。
  - 判据：`check.ps1` 第 31 段拦世界可写（other 位含写位）与半截 SELinux 上下文；第 23b 段拦八类 bashism（`==`、`function`、`<<<`、`mapfile/readarray`、`declare -A`、`source`、`echo -e`、`&>`）。
  - 顺手修骨架：`functions.sh` 8 处、`uninstall.sh` 1 处 `[ ... == ... ]` 改成 POSIX `=`，`sh -n` 0 错；`$(( ))`、`local`、`[[ ]]` mksh 支持，不拦。
  - 探针：`selftest-check.ps1` 加 3 个（bashism 比较、世界可写、SELinux 上下文错），共 19 个，0 漏检。
  - 静态判不了的：`bin/` 二进制有没有在 customize.sh 里 `set_perm 0755` 关联不准，留装机后人工复核，§21.3 写明。
  - 影响面：`模块基线\tools\check.ps1`、`tools\selftest-check.ps1` 改动；模块要跟就各自拷一份，两条线 `build.ps1` 零改动。

- **新增 R32 + `执行者约束.md` §20：编译只走统一入口，AI 调得动才算数**
  - 起因：`build.ps1` 有了，但没有规范说"谁必须用它、怎么用、什么样算编对了"，换一个对话进来照样自己拼 `aapt2/d8/apksigner`。
  - 检索（§3.3，借鉴重写）：机器可读的构建契约（preflight + 单 JSON + 退出码 + 产物摘要）在 GitHub Actions runner、`cargo --message-format=json`、`docker build --progress=plain` 里是通行做法，无单一仓库可搬，按约定自写。
  - 落地：`执行者约束.md` §20（唯一入口、依赖清单、三步调用、正确性只证明"包合规"、超时与并发、只编译不装机不上传）；`发布规范.md` R32（机器判据）；`AGENTS.md` 常用命令首行加预检与编译。
  - 判据：`check.ps1` 第 30 段查三件——入口在位、`-Json/-PreflightOnly/退出码` 契约齐全、非 `build*.ps1` 不许造包。
  - 改判据时踩到的真问题：第一版把 `IO.Compression.ZipFile` 整类当"手写打包"，结果误报 `deploy.ps1:97` —— 它用 `OpenRead` 读已知 zip 做校验，是读不是写。已改为只认造包写入，`OpenRead` 行跳过。
  - 探针：`selftest-check.ps1` 加第 16 个探针（建 stub 入口 + `bad-pack.ps1`），16 探针 0 漏检。
  - 影响面：`模块基线\tools\check.ps1`、`tools\selftest-check.ps1` 改了，模块要跟就各自拷一份；两条线 `build.ps1` 零改动。

- **新增 `tools\build.ps1`：统一编译入口，AI 可直接调用**
  - 起因：两条线的 `build.ps1` 输出是给人看的中文日志，失败只抛一句 `throw`。AI 调一次得自己猜"成没成、包在哪、缺不缺工具链"。
  - 检索（§3.3，借鉴重写，不搬代码）：`--json` 单对象到 stdout、进度走 stderr、退出码表达成败、先 `--dry-run` 再真跑，是 TeamCity CLI、BWorlds CLI、Ovellum、`claude -p --output-format json` 共用的一套约定。
  - 检索来源：`https://www.jetbrains.com/help/teamcity/teamcity-cli-scripting.html`、`https://docs.bworlds.co/docs/guides/automation`、`https://ovellum.oss.oinam.com/docs/guides/automation/`、`https://aiparabellum.com/claude-code-headless-mode/`。四个都是别家的产品文档，无仓库代码可取，故按约定自写实现。
  - 形态：`-Json` 时 stdout 只有一个 JSON 对象（`tool / schema / ts / repo / mode / exitCode / targets[]`），每个 target 带 `preflight.ok+missing`、`build.exit/seconds/timeout/failLines/warnLines/tail/errTail`、`artifacts[].path/sizeBytes/sha256`；进度一律走 stderr。
  - 退出码：0 全通过 / 1 编译或静态检查失败 / 2 缺工具链（不进入编译，先列缺失清单）。`-PreflightOnly` 等价 dry-run，只查工具链不落包。
  - 认线：`-Root` 时按结构判断（有 `module.prop` → zip 线，有 `AndroidManifest.xml` 或 `*.java` → lsp 线）；工具链路径默认 `D:\AndroidToolchain`，可用 `$env:ANDROID_TOOLCHAIN` 覆盖。
  - 顺手修掉的一个坑：`-Clean` 只在 lsp 线追加，zip 线的 `build.ps1` 没有这个参数，乱传会被参数绑定拒掉。
  - 验证（临时副本 `%TEMP%\bt_*`，跑完已删；未在仓库内落包、未装机、未上传）：
  - 正向：`模块基线` 出包 `modbaseline-v1.0.0.zip` 21670B，JSON 里的 sha256 `54258198…` 与 build 自己打印的 `[SHA256]` 一致，exit=0。
  - 反向：删掉 `uninstall.sh` 后 `failLines` 首条即 `[FAIL] 缺少 uninstall.sh…`、artifacts=0、exit=1。
  - 缺工具链：`ANDROID_TOOLCHAIN` 指到空目录 → `verdict=no-toolchain`、`missing` 6 项、exit=2。
  - 影响面：只在 `tools\` 新增一个文件 + `大纲.md` 两处索引，两条线的 `build.ps1`、`check.ps1` 零改动，不需要同步到模块。

- **执行者约束新增 3.3：根因定完后先到 GitHub 找现成实现，再决定自己写**
  - 起因：实际处理里出现过"根因还没定就问修不修"（已由 3.1/3.2 堵住）；同类缺口还有一条——根因定了就直接从零写，没先看 GitHub / 上游官方仓库里有没有人已经解决过，重复造且踩别人已经踩完的坑。用户要求把"先去 GitHub 仓库找方法"写成规范。
  - 改法：第 3 条新增 3.3——检索顺序（GitHub 代码搜索 → 上游官方源 AOSP/Chromium/Mozilla/Magisk/LSPosed → Issue/PR）、检索词口径（现象词 + 平台词，至少 2 组表述，须能指到具体文件与 commit）、三条可用判据（许可证 / 可考证出处 / 口径兼容 PS 5.1·API 级别·sh 非 bash·编码换行）、结论三选一（直接用带 URL+commit+许可证 / 借鉴重写说明改动 / 自研须留检索记录）、落地位置（`templates\` 新目录 README 必须有「参考来源」小节）、四条"不算检索"。
  - 衔接：第 5 条借口表补两行（"现成的都不合场景，自己写更快"、"凭经验就能写"）。
  - 影响面：只改根文档 `执行者约束.md`，两条骨架线代码零改动，无需同步、无需重新打包。索引 `AGENTS.md` / `大纲.md` 未复述条款内容，保持 §7 单一真源。

- **修复 LSP 线三遍检测空转：`run-3x.ps1` 解析不到汇总行时不再假绿**
  - 现象：对 `LSP骨架` 跑 `tools\run-3x.ps1`，三遍都打印「静态 -1 失败 / -1 警告」，最后仍报「三遍检测通过」。
  - 证据：判定代码 `tools\run-3x.ps1` 第 28–33 行的 `Get-Counts` 只认 `检查结束: N 项失败, M 项警告`；第 39 行解析失败时兜底 `Fail = -1`；第 53 行判据是 `静态失败 -gt 0`，`-1` 永远不满足，于是放过。而 `LSP骨架\tools\check.ps1` 收尾只输出 `[LSP检查] …` 那一行，从没有汇总行。
  - 根因：一处是输出契约不统一（LSP 的 check 没按母版格式收尾），另一处是判据把「解析不到」当成了「没问题」——兜底值 -1 与 `> 0` 组合成假绿；且第 37 行只取输出文本、不取退出码，LSP 就算 `exit 1` 也看不见。
  - 改法一：`LSP骨架\tools\check.ps1` 收尾统一补输出 `--- 检查结束: N 项失败, M 项警告 ---`，与母版同格式，原有 `[LSP检查]` 行保留。
  - 改法二：`tools\run-3x.ps1` 增加两条拦截——解析不到汇总行直接按失败处理并写明「判据失效」，不再用占位数字冒充；汇总写 0 失败但退出码非 0 时按失败处理。
  - 验证正向：`LSP骨架` 三遍均为 `静态 0 失败 / 0 警告`，`模块基线` 三遍均为 `0 失败 / 1 警告`（那条 WARN 是 `verify.sh` 仍是骨架模板）。
  - 验证反向（R30 探针）：复制一份 LSP 骨架、抽掉汇总行，`run-3x` 三遍均报「check.ps1 没有可解析的汇总行（exit=0），判据失效 → 按失败处理」，`exit=1`，探针命中。
  - 影响面：`tools\run-3x.ps1` 母版唯一一份、两条线共用，改完即覆盖；`LSP骨架\tools\check.ps1` 只影响 LSP 线。历史影响：此前 LSP 线所有「三遍通过」的结论都不可信，需重跑。

- **执行者约束新增 3.1 / 3.2：问题处理先出根因，未出根因不许动手、不许反问"修不修"**
  - 起因：实际处理里出现过"报个现象 → 直接问要不要修 / 直接改"，从没写清这个 bug 为什么发生。用户明确要求先查原因、从根上处理。
  - 改法一：第 3 条新增 3.1 五段式——现象 / 证据 / 根因 / 修法 / 影响面，并写明"缺根因那一段等于没做"，只写"这里写错了"不算根因。
  - 改法二：新增 3.2 两条禁令——根因没出来之前不许动手改（哪怕一行），也不许问"要不要我修"；把"修不修"抛回去等于把定位工作外包给用户。只报现象不报成因同属不合格。
  - 衔接：第 2 条第 2 步改为"当场改，但先过 3.1 的五段式"；第 5 条借口表补两行（"先修了再说，原因回头再查"、"要不要我修"）。
  - 例外：用户明说"别查了直接修"时按 4.1 执行，但须在同一段写明"放弃根因定位，只做症状修复"。

- **新增 `templates\ca-cert\`：CA 证书生成与系统库安装的可复用实现**
  - 起因：多个模块（`ghcert`、`github-sni-bypass\lib\fftrust.sh`）各自写了一份证书处理，逻辑重复且没有 14+ 的 APEX 路径，新模块要用只能再抄一遍。
  - 做法：按公开技术思路重写四个脚本，不复制上游原码——`NVISOsecurity/MagiskTrustUserCerts`、`nccgroup/ConscryptTrustUserCerts` 两个仓库的 `LICENSE` / `LICENSE.md` 均取不到，许可未标注，原样存档有污染风险。
  - 内容一：`ca-gen.sh` 生成 RSA4096 自签根 CA，`pathlen:0`，一次产出 PEM / DER / `<subject_hash_old>.0`。
  - 内容二：`ca-install.sh` 做 PEM/DER 归一、解析校验后按哈希命名落库；设备无 openssl 时只接受已按 `<hash>.0` 命名的文件。
  - 内容三：`certs-to-system.sh` 走 7–13，先清后拷，把系统原库与多用户证书合并进 overlay。
  - 内容四：`certs-to-apex.sh` 走 14+，等 `boot_completed` → tmpfs 顶 `/system/etc/security/cacerts` → chcon → `nsenter` 注入 zygote 及其子进程。
  - 边界：脚本一律用目录存在性判断版本（`[ -d /apex/com.android.conscrypt/cacerts ]`），不读 `ro.build.version.sdk`；两个脚本互斥，`certs-to-system.sh` 检测到 APEX 就直接退出并记日志。
  - 文档：`README.md` 写明版本矩阵、三条硬规矩（`<hash_old>.0` 命名、PEM 非 DER、多用户遍历）、失败排查，并说明 Firefox 走 NSS 自带库（`cert9.db`），装系统证书对它无效。
  - 索引：`大纲.md` 第 2.1 节模板表新增一行。
  - 验证：`sh -n` 四个脚本全通过；文件均 LF 无 BOM。

- **补 Chrome / Chromium 线：`chrome-win.ps1`（策略，不弹窗）、`chrome-nss.sh`（Linux NSS）**
  - 事实依据（官方文档，非推测）：Chromium 在 Android 走 `X509Util` → 平台 `TrustManagerImpl`，读 Android 系统库；Windows / macOS 的 Chrome Certificate Verifier 明确消费系统证书库里的本地根；Linux 用 NSS 共享库，M146 起默认 `$HOME/.local/share/pki/nssdb`，老库 `$HOME/.pki/nssdb` 存在时优先沿用。
  - 做法一：`chrome-win.ps1` 默认写策略 `CACertificates`（字符串列表，每项 base64(DER)），只碰注册表，不写系统证书库，因此不触发系统确认窗口；`-Method SystemStore` 保留给「要全系统信任」的场景，并在文档里明说会弹一次 Windows 确认。
  - 做法二：`chrome-nss.sh` 按库存在性选路径，`certutil -A -t "C,,"` 导入，导入前先删同名昵称保证幂等。
  - 修复记录：`chrome-win.ps1` 初版解析 `certutil -dump` 的文本，中文系统输出为「主题:」「证书哈希(sha1):」且控制台 GBK，正则按英文字段名匹配全部抓空，导入直接失败。改为用 .NET 读证书、用 `X509Store` 回读校验，`certutil` 只保留静默 add/del；PEM 输入另导出临时 DER 再导入，绕开 certutil 对 PEM 返回 `ERROR_CANCELLED` 的问题。
  - 已知限制：`CACertificates` 在 Chrome 侧支持较新，写完须在 `chrome://policy` 确认；QUIC 连接只采纳「取消信任」，本地 CA 在 HTTP/3 上不生效。
  - 验证：策略模式在临时注册表键上跑通「写入 → 幂等不重复 → 撤销 → 键清空」，真实 Chrome 策略键与 `Cert:\CurrentUser\Root` 全程零写入；PEM / DER 两种输入均通过。
  - 索引：`大纲.md` 第 2.1 节模板表该行补上两个浏览器脚本。

- **补 Firefox 线：`firefox-policy.ps1`（桌面策略）、`firefox-nss.sh`（Linux / Android 直写 NSS 库）**
  - 起因：上一轮 Chrome 线做完了，Firefox 只有 README 一句「不在本模板覆盖范围」，等于没实现；而 `ghcert`、`github-sni-bypass\lib\fftrust.sh` 里各有一份私有写法，都不入库。
  - 事实依据（逐字取自 `mozilla/policy-templates` 官方文档），三点：
    - `Certificates → Install` 是字符串数组，Firefox 64 起支持，DER 与 PEM 均可，装入信任串固定 `CT,CT,`。
    - 只写文件名时按 `%USERPROFILE%\AppData\Local\Mozilla\Certificates`、`~/.mozilla/certificates`、`/usr/lib/mozilla/certificates` 查找；Firefox 65 起可用绝对路径，`policies.json` 内 Windows 反斜杠须转义成 `\\`。
    - `Certificates → ImportEnterpriseRoots` 对应 `security.enterprise_roots.enabled`，仅 Windows / macOS 有效，Linux 不支持（Mozilla bug 1600509）；它只搬系统库已有证书，不新增信任。
  - 做法一：`firefox-policy.ps1` 把证书导出成 `<指纹>.cer` 落到 `%LOCALAPPDATA%\Mozilla\Certificates`，策略里只写裸文件名，绕开反斜杠转义坑；读现有 `policies.json` 后摊平成有序字典再改，别人的策略键原样保留；写完回读确认；写前留 `.bak`。安装目录从 `App Paths\firefox.exe` 注册表项探测，再退到三个常见路径。
  - 做法二：`firefox-nss.sh` 自动扫 `~/.mozilla/firefox`、snap、librewolf、waterfox 与 Android `/data/data/org.mozilla.firefox/files/mozilla` 下所有含 `cert9.db` 的 profile，`certutil -A -t "C,,"` 导入，导入前先删同名保证幂等；缺 `certutil` 时明确报缺依赖而不是静默跳过。
  - 边界写明：Android 版 Firefox 不读 APK 外的 `policies.json`，改它等于重签安装包，所以移动端只走 `cert9.db`；写库前必须完全退出 Firefox，库被占用会失败或写坏。
  - 验证：`firefox-policy.ps1` 在临时目录跑三段——预置含他人策略键的 `policies.json` → 首次写入（他人键 `DisableTelemetry`、`other.der` 均保留，追加本证书，回读确认）→ 二次执行不重复增加 → `-Remove` 只删自己那条并删落地证书，他人键不动；`firefox-nss.sh` 过 `sh -n`。
  - 索引：`大纲.md` 第 2.1 节模板表该行补两个 Firefox 脚本；`README.md` 文件清单由六个脚本改为八个，新增「Firefox 这条线」整节，并把「常见失败」里原来那句「不在本模板覆盖范围」改成两条可操作的排查项。
  - 未验证项（如实标注）：`firefox-nss.sh` 未在真实 Linux / Android profile 上跑过，本机无 `certutil`；只在语法层通过。

## 2026-12-15

- **LSP 线没有合法同步入口（R24 对它等于空文）；run-3x 默认根指错**
  - 现象 1：`modules\fx-abdm` 是 LSPosed 模块，`tools\check.ps1` 停在套件 3，LSP 骨架已是 5。`sync-to-module.ps1` 因目标没有 `module.prop` 直接 throw，手工 Copy-Item 又被 R24 明令禁止——这条线没有可走的同步路径，只能放着落后。
  - 改法 1：`sync-to-module.ps1` 增加 `-Line auto|zip|lsp`，与 zip 线共用同一个入口（R24 只认这一个脚本，不再抄第二份）。auto 看目标 `tools\check.ps1` 首行是否 `# LSP骨架`；LSP 线骨架取 `LSP骨架`，目标按 Xposed 工程特征认（`AndroidManifest.xml` / `xposed_init` / `tools` 任一存在），`build.ps1` 差异比对只对 zip 线执行。
  - 验证 1：`fx-abdm` 由 check 3 / verify 3 同步到 5 / 6，`[LSP检查] fx-abdm 全部通过`；zip 线 `autoegress` DryRun 仍判 `线别 zip（Magisk/KSU）`、骨架指向 `模块基线`，未受影响。
  - 现象 2：`tools\run-3x.ps1` 默认 `-Root` 取仓库根，而 `check.ps1` 在 `模块基线\tools` 下，不带参数直接抛「缺少 D:\...\tools\check.ps1」，三遍校验等于跑不起来。
  - 改法 2：默认根改为自动探测——仓库根若有 `tools\check.ps1` 就用它，否则依次试 `模块基线`、`LSP骨架`。
  - 验证 2：不带 `-Root` 直跑，`第 1/2/3 遍：静态 0 失败 / 1 警告`，`三遍检测通过：3 遍结果一致，无 FAIL`。
  - 文档：`执行者约束.md` §10、`发布规范.md` R24、`大纲.md` 的工具说明/工具表/run-3x 用法同步为"两条线同一入口""默认根自动探测"。
- **⑧ 上传提醒与 ⑦ 套件比对被错挂进「索引对账」分支，独立模块上整段不执行**
  - 现象：模块单独一个 git、根目录没有 `大纲.md` 时，`检查结束` 里永远不出现"已升 N 个版本未上传仓库"，本模块基线 82 → versionCode 90 差 8 也一声不响。
  - 根因：`check.ps1` 第 741–923 行把「依赖 大纲.md 的索引对账」（①②③④⑤⑥）和「跟索引无关的判据」（⑦⑧）捆在同一个 `if ($null -eq $idxPath) {} else {}` 里，`$repoRoot` 也只在 else 内定义。索引不在 → else 整段跳过 → ⑦⑧ 陪葬，且没有任何提示。
  - 改法：`$repoRoot` 独立求解——从 `$Root` 向上找同时含 `大纲.md` 与 `模块基线\tools\check.ps1` 的目录；找不到再依次试 `$env:MODULE_SKELETON`、固定 clone 候选路径。⑦⑧ 搬出 else，与索引对账平级；⑦ 在骨架三个来源都找不到时显式报 WARN「套件比对做不了」，不再静默。
  - 边界：回退到的骨架 clone 只用于套件比对与"骨架自身"判定，不许顶替本模块索引——否则会拿骨架的 大纲.md 去核一个独立模块（本改动第一版就踩了，已修）。
  - 验证：临时造一个无 `大纲.md` 的独立模块（versionCode 999 / 基线 990），⑧ 报「已升 9 个版本未上传仓库」；`modules\autoegress` 复检 ⑧ 报「距上次上传升了 0 个版本」，⑦ 报「检测套件与骨架同步（26，内容一致）」。
  - 自检：`tools\selftest-check.ps1` 新增探针「独立模块上传提醒」（临时仓库删掉 大纲.md 后 ⑧ 仍须点名），全量 15 探针 0 漏检。
  - 连带：`# suite` 25 → 26；`sync-to-module.ps1` 已同步 autoegress / dns-filter / ghcert / github-sni-bypass；`执行者约束.md` §10/§11、`发布规范.md` R24/R25、`大纲.md` 的"第 21 段⑦/⑧"措辞改为"独立段"。
  - 遗留：`modules\fx-abdm` 属 LSP 线（套件 3，LSP 骨架 5），LSP 线没有像 `sync-to-module.ps1` 的同步工具，未动。
- **新增「每步动手前重读仓库」条款**
  - 现象：仓库实时更新，但执行者常沿用会话里读到的旧版规范，出现过按已作废条款施工（例如"改完只报告"与"整包重打装机"并存）。
  - 改法：`执行者约束.md` §1 末尾新增一段——每个问题的第一条命令前先 `git pull --ff-only` 并记 `HEAD`，`执行者约束.md` 或本次涉及条款的字节数/哈希与上次不同就整份重读；记忆、技能、`AGENTS.md` 都是镜象，冲突以仓库为准。
  - 同步位置：`执行者约束.md` 第 27 行新增段；技能 `magisk-module-baseline\SKILL.md` 第 0 步、`D:\工作流目录\AGENTS.md` 的 `REALTIME-RULE` 段。
  - 不变项：§1 的粒度与判定标准（按问题贴、别人能复现）不变；铁律条数不变。

- **"过程透明"从「每步一贴」改为「按问题贴出」**
  - 现象：旧条款要求"任何操作都必须实时贴出、一步一贴、不分类别不分大小"，执行时把一个问题的十几条命令拆成十几段刷屏，反而看不清这个问题到底做了什么。
  - 改法：`执行者约束.md` 第 1 条重写为按问题贴出——一个问题开头说明目标与命令参数，该问题内全部命令与原始结果合并成一块贴完，结尾一句给结论；失败与静默重试必须留在同一块里；长输出截断须留文件名、行号与 FAIL/WARN 原文。
  - 粒度定义：一个问题 = 有独立目标、能单独判成败的最小处理单元；跨多文件时按阶段拆成两三个问题，禁止多个问题糊成一段，也禁止一个问题拆成几十条消息。
  - 同步位置：`执行者约束.md` 第 7–27 行、`大纲.md` 第 216 行、`发布规范.md` 第 215 行、`D:\工作流目录\AGENTS.md` 的 `REALTIME-RULE` 段。
  - 不变项：判定标准仍是"别人只看记录就能复现"，禁止只给结论；铁律条数不变（31 条），本改动只涉及执行者约束正文。
- **`verify.ps1` 第 [6] 段"内存"判据静默失效，永远退化成 SKIP**
  - 现象：`-Root` 指向被测模块、设备上 4 个常驻进程都在，`[5] 单实例` 命中 4 个，但 `[6] 内存` 报「取不到 VmRSS（进程已退出或 /proc 不可读）」。
  - 根因：该段用 `($ln -split '\s+')[0]` 取 `ps -A -o pid,args` 的 PID 列。ps 的 PID 是右对齐输出，行首带空格，`-split` 后第一个元素是空串，`^\d+$` 把每一行都判成非数字，整段 `$rssRows` 恒空。同一批数据在 `[5]` 段用的是 `^\s*(\d+)\s+(.+)$` 正则匹配，所以只有内存段掉。
  - 修法：PID 改用 `[regex]::Match($ln,'^\s*(\d+)').Groups[1].Value` 提取，与 `[5]` 段一致。修后同一设备报「常驻进程合计 11 MB，上限 512 MB」。
  - 影响面：所有带常驻进程的模块，内存看护这条判据在此之前一直没真正生效过（只会 SKIP，不会 FAIL），因此拿不到"进程涨到 GB 级"的拦截。

- **6 个 `.ps1` 编码不合规，PS 5.1 下直接语法报错**
  - 涉及：`模块基线\tools\check.ps1`（70,710 B）、`LSP骨架\tools\check.ps1`、`modules\github-sni-bypass\tools\check.ps1`、`modules\github-sni-bypass\tools\check.local.ps1`、`modules\autoegress\install-adb.ps1`、`modules\ghcert\src\build-src.ps1`。
  - 问题：或缺 BOM、或 CRLF 与 LF 混用，违反骨架自己定的「`.ps1` → UTF-8 BOM + CRLF」（`sync-to-module.ps1` L16 就是这个口径）。
  - 后果：PowerShell 5.1 读无 BOM 文件按系统 ANSI(GBK) 解析，中文注释与正则全部乱码。实测 `check.ps1:98` 的 `'^\s*([A-Za-z0-9_.-]+)\s*=(.*)$'` 被拆成 `Missing ] at end of attribute or type literal`，同文件 L244 / L272 连带炸；`selftest-check.ps1` 与 `detect\run.ps1` 调它时表现为「层执行异常」，看起来像模块缺陷。
  - 修法：6 个文件统一为 UTF-8 BOM + CRLF，**逻辑一字未改**。修后 PS 5.1 与 pwsh 7 双端都能跑，基线 30 项 0 失败。
  - 影响面：`sync-to-module.ps1` 拷到模块时会重写成 BOM+CRLF，所以已同步过的模块不受影响；只有直接用骨架那份的调用方（反向自检、模块外检测套件）才踩坑。

- **`check.ps1` 修两处判据失效（误判/漏判）**：
  - `Get-ChildItem -LiteralPath ... -Include *.sh,*.ps1`：`-Include` 只作用于 `-Path`，配 `-LiteralPath` 时完全不生效，扩展名过滤等于没做，把 `.md`/`.txt`/`.json` 也纳进了零引用扫描——文档会被当成"零引用代码"误判。改为取全集后在 `Where-Object` 里按扩展名判定。
  - 设备命令传递段的 shell 行识别原为 `\bshell\b`，变量拼接写法（`$adb -s <设备> shell "..."`）漏检。改为匹配 `adb` / `$adb` / `$S` 后跟可选 `-s <device>`、`@var` 再 `shell` 的形态。
  - 影响面：只改骨架 `模块基线\tools\check.ps1`，模块各自那份不自动同步；`selftest-check.ps1` 的 14 个反向探针仍全命中。

- **`check.ps1` 第 23 段补一路 sh 探测（注册表）**：原来只认 PATH 里的 git 与 `Program Files\Git`，Git 装在非默认盘（本机 `D:\实用软件\Git`）时整段 shell 语法检查被静默跳过，报「本机没有 sh」——最贵的一类缺陷（语法错装到手机才暴露）等于没检。改为再读 `HKLM/HKCU\SOFTWARE\GitForWindows` 的 `InstallPath` 再找 `bin\sh.exe` / `usr\bin\sh.exe`。补后本机 20 个 `.sh` 全部 `sh -n` 通过。

## 2026-12-13

- **新增 §19 设备侧命令传递**：`adb shell` 到设备要过 PowerShell / adb 参数 / sh / su 四层，引号、`$`、重定向、heredoc 必被其中一层吃掉，表现是"打印成功但没执行"。
- 设备命令只走 base64 通道（`echo <b64> | base64 -d | su -c sh`）；超长命令（base64 > 24 KB）退化成 push `/data/local/tmp/devcmd.sh`，执行后删除。
- `deploy.ps1` / `verify.ps1` / LSP `verify.ps1` 的 `Dev()` 已内置回退，套件 24→25。
- 新增 `check.ps1` 第 29 段：`tools\*.ps1` 直拼 `su -c '` 或 shell 行带变量/重定向/管道即 FAIL；`selftest-check.ps1` 加反向探针（14 个全命中）。

- **骨架新增 `lib/ratelimit.sh`（目标级令牌桶）**：把 §16 的口径落成代码，`service.sh` 启动时 source 并跑一次 `rl_gc`，探测脚本用 `rl_allow <host> <ip>` 判放行（1 就跳过该目标，不判死）。同目标 2 秒内不重复、每分钟 ≤4 次；跨目标并行不受限，只受带宽保护值约束。账本写 `$STATE_DIR/ratelimit`，7 天未更新由 `rl_gc` 清掉。只进骨架，不同步到现有模块。

- **限流口径改为目标级（§16 澄清，不新增铁律编号）**：原文「探测令牌桶 ≤6/s、禁止连打与瞬发高并发」把跨目标并发也算成连打，7 个不同域各发 1 次同样被卡。现明确「连打」只指同一 host / 同一 IP 的重复请求（同目标 ≥2 次/2 秒、或 ≥4 次/分钟即拦），跨目标并发只受带宽保护值约束（默认 ≤8 路，可配）；`发布规范.md` 0.1 补同口径，模块侧判据放 `tools\check.local.ps1`（校验 `lib/ratelimit.sh` 的 `rl_allow` 存在且被 `probe.sh`、`lib/hint.sh` 调用）。

- **check.ps1 第二轮逐行审计（套件 23→24）**：①「换行/BOM 通过」不再依赖全局失败计数，改局部计数；②报错文案里的真实制表符改成 `<TAB>`；③后台派生检测加 `(?m)`，写在行中的 `cmd &` 不再漏判；④同套件号但内容与骨架不同判 WARN；⑤卸载判据要求真有 `rm -rf` 指向 `/data/adb/<id>`；⑥`Start-Sleep -s` 别名同判空等。
- **verify.ps1（zip 线）**：`/proc/uptime` 为空给明确报错；补 `-Encoding UTF8`；`-Save` 落 JSON 无 BOM。
- **deploy.ps1**：修主目录 prop 为空时的倒序切片；`setsid` 缺失回退 `nohup`。
- **release-check.ps1 / run-3x.ps1**：单段版本号不再静默跳过；源码扫描补编码；无 `verify.ps1` 时显示「跳过」。
- **LSP 线**：构造器判据补包级私有；`check.ps1` 新增第 7 段「套件不许落后于骨架」；`verify.ps1` 不强转 `enabledModuleStates`、协议名允许空格、留档无 BOM；`build.ps1` 设备运行时解析。
- **自检 13 个探针**：新增「后台派生单实例」「卸载不清数据」；文档「九类」统一改「十二类」。

- **全域审计（逐行三遍）**：按 `发布规范.md` 铁律 31 条逐条对锚点，修掉 9 类文档/代码对不上；骨架三遍静态 0 失败 / 1 警告，LSP 与两模块静态 0 失败，自检 11/11。
- **R24 行制表符第二次修**：上一轮修的是 R25（`mark-uploaded.ps1`），真正的坏行是 R24（`tools\sync-to-module.ps1` 前一个 tab 被渲染成 `ools`）。现 R24 已改正，且 `check.ps1` 第 20 段新增判据：铁律行含制表符或反引号不成对直接 FAIL，同类不会再漏。
- **第 20 段对账加严**：原来只判「≥20 条」，删掉 11 条也不红。改为解析标题里的 `## 铁律（N 条`，要求表内行数与声明一致、编号从 R01 连续；新增探针「铁律表制表符」验证它抓得住。
- **发布规范 §15 归位**：`### 15. 产物留存（R31）` 原在文末「附：令牌使用」之后，属一、发布前却被挂到附录；已移到 §14 之后，正文五章顺序恢复。
- **包名口径统一**：`build.ps1` 原来直接拼 `module.prop` 的 version，清单写 `1.0.0` 就产出 `<id>-1.0.0.zip`，而 R31 / check 第 27 段只认 `-v`，一条规则把另一条堵死。现统一归一为 `<id>-v<版本>.zip`；`release-check.ps1` 同步收窄，只认这一个名字，不再兼容无 `v` 旧名。实测骨架 `version=1.0.0` 打包产出 `modbaseline-v1.0.0.zip` 且检查通过。
- **README 与 R24 打架**：「骨架升级」整节教人手工 `Copy-Item` 拷 check/verify/build，直接违反 R24。改为 `tools\sync-to-module.ps1`（含 `-DryRun` 与 `-Files` 示例），并说明 build.ps1 为何只报差异。
- **版本/条数类手抄值清理**：`执行者约束.md` 借口表「41 条 / 机器 5 条」改为「31 条 / 16 条」；错引「第 9 节那张表」改指 `check.ps1` 第 20 段；`大纲.md` 八类→九类、发布前 1–13→1–15、四列补「编号」；`模块基线\README.md` 与 `check.ps1` 注释的「不少于 20 条」改为与标题声明一致；`LSP骨架\README.md` 去掉 `# suite: 2` 字面量。
- **空等判据补洞**：`Start-Sleep 8`（位置参数）原来漏检，现与 `-Seconds 8` 同判；`-Seconds $变量` 判 WARN 提示。`modules\autoegress\install-adb.ps1` 的 `Start-Sleep -Seconds $WaitSec` 改为装完即查、100ms 递进最多 1 秒的有界轮询。
- **退出码不再被吞**：`sync.ps1` 的 pull/push 原来不看 `$LASTEXITCODE`，失败也打印「同步完成」；现任一失败即 throw，不再假成功。`sync-to-module.ps1` 的 DryRun 状态由「已同步」改为「待同步」，套件列显示 `22→23`。
- **编码归一**：仓库内 `.md` 全部 CRLF→LF 无 BOM（与 `.gitattributes` 的 `*.md eol=lf` 一致），`.ps1` 保持 CRLF+BOM。
- **自检扩到 11 个探针**：新增「铁律表制表符」「Start-Sleep 位置参数」，判据改一处就必须有探针。
- **套件 22→23**：骨架 `check.ps1` / `verify.ps1` 升号，`autoegress`、`dns-filter` 经 `sync-to-module.ps1` 同步至 23，模块检查 0 失败（各留 1 条「无上传基线」提示）。- **新增铁律 R31「dist 只留最近 5 个版本包」**：`check.ps1` 新增第 27 段（套件 22，输出段顺延 28），按文件名语义版本排序，超过 5 个即 FAIL 并点名多余包；
- `build.ps1` 打完自动清到 5 个（新增 5.5 节）。命名只认 `<id>-v<主>.<次>.<修>.zip`；认不出命名的 zip 一律 FAIL 点名，不设兼容分支。
- 存量清完再收回兼容：旧包删净后不再认 `-1.2.3.zip` 这种无 `v` 命名，改为「认不出就报错」，避免包藏在规则外。反向实测：塞 `weird-name.zip` 后立即 FAIL 点名，删掉转 OK。
- 实测清理：`autoegress` 54→5 个（1.81 GB→约 168 MB）、`dns-filter` 41→5 个（263 MB→约 33 MB）。
- `tools\selftest-check.ps1` 增第 9 个探针「产物留存」（造 6 个假包，期望点名「只留最近 5 个」），自检 9/9 命中；R30 覆盖面关键词同步加「产物留存」，措辞改「十类探针」。
- `发布规范.md` 铁律 30→31、新增「### 15. 产物留存（R31）」；`执行者约束.md` 增 §18；`AGENTS.md` 改 31 条；两模块套件同步 22。

- **全局记忆全量迁入仓库**（26 条 → §15/§16/§17 + 既有条款）：本机执行、只热重启、打包装机不算发布、并发上限（令牌桶 ≤6/s、TCP 预筛 ≤8、矩阵 ≤6、补池 ≤2/s）、模块自带一键重拉/测速、复测只取最快几个、整包重打禁止只热替换 `aeui`、套件自身缺陷只改套件、先查 GitHub、「加速」= 稳定可用、单对话单任务、代理默认只做电脑版、链接用 Markdown——全部落到条款，记忆侧随后清空。
- 消歧 `发布规范.md` 红线第 1 条：「改完代码只报告改动」只约束上传与发布，不约束打包装机；原文被误读成「不许装机」，是会话之间行为不一致的直接原因。
- 检测面补全（R26–R30）：`check.ps1` 新增第 22–26 段（零引用死代码、`sh -n` 语法、单实例与资源看护、IPv6 与卸载残留、套件自检），原输出段顺延为第 27 段；套件 20→21。
- `verify.ps1` 新增第 5.5 段：同一命令行重复即双实例、`VmRSS` 合计超上限（默认 512 MB，`-RssLimitMB` 可调）、设备 IPv6 状态；套件 20→21。
- 第 8 段扩到子目录：`tools\` 下 test/debug/hotload/pack 命名的 `.sh` 同样判失败，补上原先只扫模块根的漏洞。
- 新增 `tools\selftest-check.ps1`：八类反向探针（零引用、语法、双实例、卸载、套层、`.tmp_`、逆序、`Start-Sleep`），漏一个即失败；首跑 8/8 命中。
- 新增 `tools\run-3x.ps1`（R15 机器化：串行三遍并比对新增问题）、`tools\verify-upload.ps1`（R18 机器化：状态码 / 大小 / SHA256）。
- 铁律 25→30 条；R15 / R18 判据改指脚本；`执行者约束.md` 增第 12–14 条；`大纲.md`、`AGENTS.md` 同步。
- 修 `发布规范.md` 的 R25 行笔误：`tools\mark-uploaded.ps1` 被写成 tab + `ools`。
- 修 `verify.ps1` 单实例误报：shell 服务脚本的主进程、`main` 子 shell、内存守护子进程 argv 完全相同，原判据「命令行重复即双实例」把 `dns-filter` 的 4 个正常父子进程判成 3 份实例。改为按 `PPID` 链判定——两份进程互不为祖先才算独立实例；实测两模块均转通过。
- 修 `check.ps1` 第 25 段 IPv6 探针漏检：原来只认小写 `ipv6`，`dns-filter` 用的是 `ip6tables` + `ENABLE_V6_HIJACK`，被判「没有任何 IPv6 处理」。判据扩到 `ipv6|ip6tables|disable_ipv6|ENABLE_V6|AAAA`。
- `verify.ps1` 第 5.5 段 IPv6 改为看模块自身：设备 `disable_ipv6=0` 但模块脚本已接管 v6 时判通过。常亮的提示等于没有提示。
- 教训写进规范：R28 补「同命令行的父子进程不算双实例」；R29 补「设备未关 v6 时先看模块是否已接管，别把模块自己的处理判成缺失」。

## 2026-12-12

- **新增铁律 R25「模块升满 5 个版本必须提醒上传仓库」+ `执行者约束.md` 第 11 条**：用户不说也要提醒；计数不靠人记，靠基线算
- **`tools\mark-uploaded.ps1`（新）+ `check.ps1` 第 21 段⑧，套件 19→20（`verify.ps1` 同步 20）**：模块目录 `.upload-baseline` 存上次上传时的 `versionCode`，⑧ 每次检查算差值，满 5 即 WARN 提醒上传、推完重记基线；无基线只提示先记起点，不瞎猜。骨架自身跳过这条（它随仓库一起传、版本不递增）
- **实测**：骨架自检报「骨架自身不做上传提醒」；`autoegress` 因套件仍是 18 被 ⑦ 点出「模块 18 / 骨架 20」，符合预期

- **`autoegress\build.ps1` 合并完成**：以骨架版为基础重写（保住 `-Bump`、`$inModule`、"骨架目录不写回版本"、超 9 进位），把模块私有的第 1.5 节"打包前先跑 `src\build-src.ps1` 重建二进制"插回原位，并在头注释里标死这段同步时不许覆盖。合并后 167 行，章节 1 / 1.5 / 2 / 3 / 4 / 5 顺序正确，语法解析 0 错误
- **`sync-to-module.ps1` 的 build.ps1 判定从"哈希相等"改为"骨架关键逻辑在不在"**：原判定会把"模块多一段私有阶段"误报成差异，真相是那种差异本就应该存在。现按 `-Bump`、`$inModule`、`$doBump`、`build-info.txt`、`versionCode=$code` 五个标记逐个核，缺哪个直接点名；齐全则报 OK 并注明"另有私有编译阶段"

- **新增 `tools\sync-to-module.ps1`（骨架 → 模块同步工具）**：手工 `Copy-Item -Destination <已存在目录>` 会把源目录塞进目标里变成 `X\X`，`autoegress` 的 `common\common`、`META-INF\META-INF`、`zygisk\zygisk` 就是这么来的。工具按白名单逐个文件拷（源文件 → 目标文件），目标若已是目录直接报错，拷完立刻扫套层与 `.ps1` 语法，并按扩展名归一编码（`.ps1` BOM+CRLF、`.md` 无 BOM+LF）
- **`build.ps1` 故意不在默认白名单里**：`autoegress` 的 `build.ps1` 比骨架多一段"先跑 `src\build-src.ps1` 重建二进制"，骨架那份又多 `-Bump` 与"骨架不写回版本"。整体覆盖会把编译阶段删掉，而删掉不报错、只会在下次打包时带旧二进制。工具对 `build.ps1` 只报差异，交人工合并
- **`check.ps1` 第 21 段新增 ⑦「检测套件不许落后于骨架」，套件 17→18（`verify.ps1` 同步 18）**：模块 `# suite` 小于骨架即 WARN 并点名两边版本；大于骨架则提示该回抬骨架。实测：骨架 18、模块仍 17 时确实报出落后
- **新增铁律 R24「骨架到模块只许走工具同步」+ `执行者约束.md` 第 10 条**：禁止手工 Copy-Item；模块套件落后必须当场同步。铁律 23→24
- **两个活模块用新工具完成同步**：`autoegress` 12→17、`dns-filter` 11→17（覆盖 `tools\check.ps1` 与 `tools\verify.ps1`，`check.local.ps1` 原样保留），各跑三遍 0 失败 0 警告，真机验收 6 项全过（功能 8 项 / 13 项）。覆盖前备份在仓库外 `%TEMP%\skeleton-sync-*`

- **去掉 `verify.ps1` 里 8 秒空等，改为触发一次入口再验**：首轮功能验收失败后原先是 `Start-Sleep -Seconds 8` 复测，那 8 秒没触发任何东西，纯粹赌时间，还把每台设备的验收拖长 8 秒。现改为：按 `service.sh` / `common/service.sh` / `start.sh` / `common/start.sh` 顺序找到入口，后台脱离执行一次（避免常驻进程把 adb 调用拖死），然后立刻复测，结论里写明触发了哪个入口
- **新增铁律 R23「检测段不许空等周期」+ `执行者约束.md` 第 9 条**：抓不到就触发一次代码路径再验；只允许小于 2 秒的等待用于落盘收尾。铁律 22→23
- **`check.ps1` 第 21 段新增 ⑥「不许空等」，套件 16→17（`verify.ps1` 同步 17）**：模块 `tools\*.ps1` 里 `Start-Sleep -Seconds ≥2` 或 `-MilliSeconds ≥2000` 判 FAIL。反向实测：临时插一个含 `Start-Sleep -Seconds 8` 的探针脚本，FAIL 同时点名 `_probe_sleep.ps1:1`；删掉后转 OK
- **`模块基线\README.md` 检查项表补 ⑥ 的判据说明**，与脚本一致

- **新增铁律 R22「仓库里只放仓库内容」+ `执行者约束.md` 第 8 条**：不进版本控制的东西（临时产物、抓包、备份、中间构建物、测试探针）一律删掉或挪到仓库外；这类东西也不写进变更记录——记录记的是仓库内容的变化。铁律 21→22
- **`check.ps1` 第 21 段新增 ⑤「只放仓库内容」，套件 15→16（`verify.ps1` 同步 16）**：仓库根出现 `.tmp_*` / `*.bak` / `*.orig` / `*~`（即使被忽略）判 FAIL；出现未跟踪也未忽略的散落物同样 FAIL。反向实测两条路径都命中：放 `.tmp_probe` 与 `散落测试.txt` 后报 FAIL 并点名两者，清掉后转 OK
- **`模块基线\README.md` 检查项表补 ⑤ 的判据说明**，与脚本保持一致

- **`check.ps1` 第 21 段③改扫两处根，套件 14→15（`verify.ps1` 同步 15）**：原判据只扫被检模块根，而真事出在仓库根，等于判据打在空处。现同时扫模块根与 `大纲.md` 所在仓库根，排除 `.git` / `dist` / `deps` / `node_modules` / `.tmp_*`。改完立刻报出三处套层，证明覆盖到位
- **`modules\autoegress` 三处套层已清除**：`common\common`、`META-INF\META-INF`、`zygisk\zygisk`。删前按文件名+SHA256 递归比对，三处与父目录逐字节一致（共 6 文件，含 2 个 0 字节占位），删掉不丢内容；删后套层 0 处。根因是 `Copy-Item -Destination` 指向已存在目录会多叠一层，骨架里没有同步工具，只能靠判据拦

- **抽出根 `执行者约束.md`（130 行），`README.md` 409→282 行**：README 原本既是"全流程总入口"又装着 133 行执行者约束，一个文件两个职责。现按板块拆开，README 原位置只留四行指针。5 处引用同步改指向（`大纲.md:192/193`、`发布规范.md:204`、`AGENTS.md:9/17`）；`大纲.md` 1.2 与 2.1 补收该文件。起因：板块混放，读 README 的人会被规范条款打断
- **新增铁律 R21「同一事实只许存在一处」+ `执行者约束.md` 第 7 条「单一真源」**：索引只许引用、不许复述；
  目录不许同名套层；
  变更记录不许逆序。
  三条都是本次实测出的真事——`大纲.md` 写 `# suite 4` 而脚本早到 13、索引漏收 `AGENTS.md` 与 `templates\webui\`、`CHANGELOG` 的 `2026-12-12` 被切成两段夹着 `12-11` 与「更早」；
  另有 `modules\autoegress` 里 `common\common`、`META-INF\META-INF`、`zygisk\zygisk` 三层套娃（`Copy-Item -Destination` 指向已存在目录的后果）。
  铁律节标题与 `AGENTS.md` 的条数同步 20→21
- **`模块基线\tools\check.ps1` 新增第 21 段「单一真源对账」，套件号 13→14（`verify.ps1` 同步 14）**：四条判据——① 索引出现 `# suite 数字` 判 FAIL；② 仓库根 `.md` 未进索引判 WARN；③ 同名目录套同名目录判 FAIL；④ 变更记录日期非严格倒序判 FAIL、单行超 300 字符判 WARN。反向实测：改完即刻报 `[FAIL] 变更记录日期没有严格倒序: 2026-12-11 → 2026-12-12`、1 项失败，不是永久绿
- **`大纲.md` 去掉两处手抄数字**：1.1 表格的 `# suite 4` / `# suite 2` 改为「套件号见脚本首行」；4.1 章节表的「20 条硬门槛（R01–R20）」改为「编号从 R01 连续排」。索引从此只指向，不复述
- **`CHANGELOG.md` 修正排序与格式**：原第 102 行 `## 2026-12-12 打包排除规则补漏` 被排在「更早」之后，同一天出现两段；已并入顶部 `2026-12-12` 段。8 条超长单行按分句拆行，最长行 714→297 字符

- **`模块基线\tools\check.ps1` 新增第 20 段「规范铁律对账」，套件号 12→13（`verify.ps1` 同步 13）**：解析 `发布规范.md` 的「铁律」表，判三条——表必须存在且不少于 20 条；「谁保证」只许 `机器` / `机器+人` / `只能人守` 三种写法；标「机器」的行，判据列必须真的指向 `check.ps1` / `release-check.ps1` / `verify.ps1` 之一。模块被单独拷出仓库时找不到规范文件则跳过，不算失败。反向实测：拿掉铁律表后判 `[FAIL] 发布规范.md 缺少「铁律」表`、退出码 1，不是永久绿
- **`发布规范.md` 新增「铁律（20 条）」节，位于正文之前**：一张四列表（编号 R01–R20 / 铁律 / 谁保证 / 判据），20 条硬门槛一条一行，写明任何规范文件超过 200 行就必须有这一节且不超过 40 行。理由是实测对照——同一份代码重构，只写「遵循某某规范」46/100，把判据逐条列出来 74/100；点名一份文件远不如把判据摊开写
- **`发布规范.md` 三、新增 0.2「日常小改动：可以只做针对性复测（阈值写死）」**：把「小改动只针对性复测」量化成三条硬阈值——改动 ≤2 个文件、diff <50 行、不碰入口与打包/发布/守卫/清单脚本，缺一条回第 0 条；免跑不等于不测，改动点必须实测并贴结果；要出包要上传一律走三遍
- **`发布规范.md` 三、新增 3.5「上传前必须写回滚计划」**：三要素——触发条件（什么现象回滚）、回滚步骤（具体命令/入口）、恢复时间目标；缺任一按 NO-GO 不许上传，验收有 FAIL 且无说得通的绕过方案默认 NO-GO。红线同步加一条「不发没有回滚计划的版本」
- **`README.md` 零栏新增第 4/5/6 条**：第 4 条「冲突裁决」拆成三条子判——4.1 对话指令最高、4.2 文件之间按链取（零栏 > 铁律节 > 规范正文 > 本线 README > 大纲）、4.3 同层取离被改文件最近的那份（照搬 `AGENTS.md` 开放格式的嵌套优先级）；第 5 条「常见借口与反驳」20 条两列表，左边每一句都是真出现过的推脱，右边写它为什么站不住；第 6 条「派活只许派一层」，子 agent 只回报告、不许再往下派，理由写的是「再派一层之后中间那层只剩转述，出错时还原不了过程」
- **新增根 `AGENTS.md`（纯索引，29 行）**：只写开工读的顺序（零栏 → 铁律节 → 规范正文 → 本线 README → 模块 `check.ps1`）、冲突裁决指向、四条常用命令、两条线不通用。明写「本文件不含任何规则，一旦开始写规则就是越界」，防它变成第二个真源

- **`README.md` 零栏新增第 3 条「一切问题都必须从根源上解决」**：判定标准是「改完之后同类问题还会不会从另一个地方长出来」。列明六种不算解决的做法（加特判/加 `catch` 绕过、把 `FAIL` 降 `WARN`、旧代码叠新逻辑两套并存、让调用方适配坏接口、记成待办、只修当前模块而根因在骨架），要求四步办：追到第一个出错处 → 改那一处并补拦截 → 报影响面 → 跨骨架与模块时先改骨架再同步模块。同一根因被绕过两次以上，回到第一步重来，不许叠第三层绕行
- **`LSP骨架\tools\check.ps1` 同步加同一个扩展点，套件号 2→3（`verify.ps1` 同步 3）**：LSP 线是独立一套套件，同样是「整份拷贝会冲掉模块私有判据」这个根因，只修 zip 线等于留一半。这份脚本没有 `Add-Result`，用的是 `$fail` / `$warn` 两个 List，所以约定里写明 `.check.local.ps1` 里直接用 `$Root`、`$fail`、`$warn`；跑不通时按 `$fail.Add(...)` 报失败
- **`README.md`「骨架升级」补一段**：明确模块私有判据写 `tools\check.local.ps1`，不许写进 `check.ps1`，并写明后果——写进去的私有判据同步一次就被删掉，删完检查还是绿的，没人会发现少了一项
- **`模块基线\tools\check.ps1` 新增第 19 段「模块私有判据（扩展点）」，套件号 11→12（`verify.ps1` 同步 12）**：内置判据跑完后，若 `tools\check.local.ps1` 存在就 dot-source 它（同一作用域，里面可直接用 `$Root`、`$out`、`Add-Result`），跑完比对失败计数，没新增失败才补一条 OK。
  起因是「骨架升级手动拷文件」这条规矩的前提不成立——`modules\autoegress\tools\check.ps1` 里混了 84 行模块私有判据（薄壳必须真的在包里、只许 `am start -n com.autoegress.shell/`、页面在根目录 `page.html` 而不是 `webroot/`），整份覆盖会把它们静默删掉，而且删完检查照样是绿的，套件自己发现不了。
  现在公共判据归骨架、私有判据归 `check.local.ps1`，升级只覆盖 `check.ps1`，私有判据永不丢失
- **`模块基线\tools\check.ps1` 把页面体检抽成 `Test-PageFile`**：第 12 段原来把手机基线判据内联在循环里，模块要扫自己的页面（`page.html` 不在 `webroot/`）就只能整段抄一份——同一套正则两份，改一处漏一处。
  现在抽成函数 `Test-PageFile -Path <文件> -Label <显示名>`，第 12 段与模块 `check.local.ps1` 共用，规则只有一份。
  `autoegress` 的私有文件随之从「抄 55 行」改成一行调用，那 55 行重复已删除；
  `README.md`「骨架升级」那段「改的是哪个文件就拷哪个」随之真正成立
- `README.md` 新增最前面一栏 **「零、执行者约束（最高优先级，必须执行）」**：把原「执行与汇报」「发现缺陷必须当场处理」两节合并上移，主体从「AI 助手或人」改成**所有 AI 与人**——豆包、ChatGPT、Claude、Gemini、Copilot、Cursor、任何 Agent、任何自动化脚本都适用，明写不因模型、客户端、会话、由谁发起而豁免，与本文其余部分冲突时以该栏为准。原两节整段删除、不留副本；`大纲.md` 第 4 节与 `发布规范.md` 第 9 节后的指向同步改到新栏名
- **13.0 修订（本版推翻上一版写法）**：上一版把「带常驻面板的模块不许 `am start`」写成了绝对禁令，结果等于把「点一下进界面」彻底封死——按那条执行只能退回纯函数入口，用户点「操作」到不了页面。
  现改为**放开一个受限例外**：模块可以自带一个极薄的 WebView 壳，但必须满足四条——① 壳不声明 `LAUNCHER`，桌面与应用列表里都找不到，用户能看到的入口仍只有面具的「操作」；
  ② 壳只接受一个 `http://127.0.0.1:<port>` 参数、只加载本机回流地址，不自己起服务、不自己带页面、不复制 `webroot/`；
  ③ 无常驻进程、退出即结束；
  ④ `action.sh` 用 `am start -n <包名>/<活动>` 拉起，不许用 `-a VIEW -d http://`（浏览器路径）。
  同时把 §13 标题从绝对句「带页面时，入口只能是……」收窄为「需要自带页面的模块，入口只能是……」，并补一句「判中 13.0 后 13.1–13.4 不再适用」，消掉标题与例外互相矛盾的外观。
  `check.ps1` 第 11 段判据跟着改：有面板时，带 `webroot/` 判 FAIL、`am start` 走浏览器（含 `-n` 点名浏览器包）判 FAIL、`am start -n` 拉起自带壳判 OK；
  无面板模块完全不受这条限制（`webroot/` + `action.sh` 仍是它们的正常形态）。
  判据口径变了，套件号 10→11（`verify.ps1` 同步 11）：同一个模块在 10 下会 FAIL、在 11 下可能 OK（用壳的），不升号就分不清手里是哪一套标准
- `发布规范.md` 第 13 条补 **13.0 适用前提**：`webroot/` + `action.sh` + busybox httpd + `am start` 这套只是「模块自身没有常驻界面」时的兜底入口，不是必做项；
  模块已自带常驻面板（自己起服务、自己直服页面）就不要再叠第二入口，「操作」按钮只做状态动作、不弹界面。
  判据只认自己直服页面的 UI 程序（如 `aeui`），mihomo、mosdns 这类只处理数据面的常驻服务不算面板；
  同时写明「用户显式偏好优先于本规范」。
  配套把 `模块基线\tools\check.ps1` 第 11 段由单向改双向：新增反向检测——已有常驻面板却又出现 `webroot/*.html` 或 `action.sh` 里的 `am start` 判 **FAIL**（只有多余静态页面、没有 `am start` 判 WARN），套件号 9→10（`verify.ps1` 同步 10）；
  `templates\webui\README.md` 顶部加「先确认该不该用」。
  起因：给自带 aeui 的模块照抄第 13 条装上重复入口，而旧检测只查「有 webroot 必须配 action.sh」这一个方向，不会报重复入口
- `templates\webui\action.sh`：改成守护式启动（不带 `-f`，脚本起完即返回、不挂住终端），启动前按 `/proc/<pid>/cmdline` 里是否挂着本模块 webroot 识别并回收上一次遗留的 httpd（原来按 PIDFILE 记 PID 的那段写法已整段删除，不保留旧逻辑）；
  端口从 18080-18089 逐个探测，读 `/proc/net/tcp` 的 LISTEN 判断占用，确认真的在监听才 `am start`。
  发布规范第 13 条补 13.4「端口不能写死」并同步改 sh 示例（原示例 `PORT=$p` 无条件赋值 + `&` 的写法会「起不来也照样打开」，一并改掉）；
  `templates\webui\README.md` 端口说明同步；
  `模块基线\tools\check.ps1` 第 12 段新增 FAIL：action.sh 用 httpd 却只写得出一个端口字面量即判没做递推探测，套件号 8→9（`verify.ps1` 同步 9）；
  顺带修 `verify.ps1` 套件号停在 8、与 check 不同号的问题
- 新增 `templates\webui\`：模块页面起手模板（`index.html` + `action.sh` + 说明）。页面按手机基线写（安全区、明暗 theme-color、点击不闪灰块、`touch-action`、`dvh`、`:hover` 能力查询、等宽数字），`action.sh` 用 busybox httpd 起在 127.0.0.1 再打开——`file://` 在 Android 7+ 跨应用被拦、浏览器也不认，点了没反应
- 发布规范第 13 条补 13.1 页面基线 / 13.2 动效与数值 / 13.3 明确禁止，并把示例从 `file://` 改成本地 httpd；`模块基线\tools\check.ps1` 新增第 12 段「页面体检」，五项判 FAIL（禁缩放、`transition: all`、`ease-in`、`scale(0)`、外链资源）、六项判 WARN，套件号 7→8（`verify.ps1` 同步 8）；顺带清掉第 12 段重复的旧注释
- `tools\release-check.ps1` 的「提交信息」判据改为按模块路径取提交：骨架母版（仓库根下的 `模块基线` / `LSP骨架`）直接跳过，仓库内没入库的活模块（`modules\*`）按路径过滤历史、查不到属于它的提交就跳过，只有模块自己的提交才校验 `<模块名>: 说明` 格式。此前一律取仓库 HEAD，导致每在骨架仓库里提交一次就多一条恒定 WARN 误报
- 发布规范第一节新增第 13 条「带页面时，入口只能是面具的『操作』按钮」：模块带页面时 `action.sh` 必须存在、首行 shebang、点下去真能打开页面；页面离线自包含（单 HTML、内联 CSS/JS、不引 CDN）。禁止 KSU WebUI、独立 APK、桌面快捷方式、通知栏常驻入口、外部域名页面、手输地址。第 9 节对照表补一行。配套把 `模块基线\tools\check.ps1` 第 11 段两项判级由 WARN 升为 FAIL（页面没入口等于没做，不该只是提示），套件号 6→7；`模块基线\README.md` 的检查项表与「身份与描述」同步改口径
- `模块基线\tools\check.ps1`：「`/data/local/tmp` 用了却没清理」这条判据改成通用规则。原来只认字面量，三类误报会挂在每个模块上：注释里提到路径算「用了」；`${任意变量:-/data/local/tmp}` 这种变量写法认不出（清理也走变量，`rm -f "$pf"`）；已删除的脚本名还在点名。现在只统计非注释行里**直接写死字面路径**的情况，且该脚本内没有任何 `rm`/`trap` 才 WARN；不存在的文件跳过。用不同变量名（`TMPDIR` 等）实测四种情形全部符合预期。套件号 5→6

- `tools\release-check.ps1`：「提交信息格式」由二态改三态。
  原实现只有 OK / WARN 两档，模块目录不在任何 git 仓库里时，「查不到提交」被算成要处理的警告——独立目录开发（打完包就交付、不挂仓库）每次检测都恒定多一条 WARN，会把真警告淹掉。
  现在先判断有没有仓库：目录自带 `.git`，或 `rev-parse --show-toplevel` 能读到仓库根，才做格式检查；
  完全在仓库外就 `[SKIP]` 并说明原因，不计失败也不计警告。
  `Add-Result` 增加 `SKIP` 档。
  原文案那句「或该目录不在仓库内」同步改准——目录不在仓库内已单独处理，剩下这条只表示仓库里还没有提交。
  只改套件，不动模块，不加版本号、不重打包
- **打包排除规则补漏（build.ps1）**：`模块基线\build.ps1` 的 `$excludeDirs` 没有 `_history`、`$excludeExt` 只有 `.ps1/.md`，模块根存在 `_history\*.zip` 时历史旧包会被打进新包（实测 dns-filter v1.3.6 首包 19.2 MB，其中 13.4 MB 是 v1.1.7/v1.1.8 两个旧 zip）
- 修复：`$excludeDirs` 加 `_history`，`$excludeExt` 加 `.zip`、`.sha256`
- 影响面：所有从骨架拷 `build.ps1` 的模块；已建模块需手动同步该文件

## 2026-12-11

- 发布规范「二、主页文案」新增第 5 条：主页只讲功能和原理，不堆更新记录。篇幅一屏半以内；写问题、功能、核心原理、最短安装路径；不写版本号、不写"本版新增/修复"这类更新记录（归 CHANGELOG）、不写提交历史与调试过程、不堆参数表和截图墙；细节多就拆到单独文档只留链接。两个判断信号：超过一屏半、正文出现"本版/本次/修复/优化了"。第 9 节对照表补一行执行者（只能人守）

- README「开发约定」新增回退规则：决定不要这次更新时，直接用版本控制整版还原（整次作废 `git revert <提交>`，只撤单文件 `git checkout <上一版提交> -- <路径>`），禁止手工删掉新加代码再把旧代码敲回去——手工改出来的不是上一版而是印象里的上一版，且工作树与上一版 blob 对不上、查不出退到哪一版。补一条收尾：还原后照样重跑 `check.ps1`（涉及行为加 `verify.ps1`），旧代码在现骨架现设备上未必还成立；版本号按第 11 条继续往前挪，已发出去的号不许写回

- 发布规范新增第三节 `### 0.1 出口类模块（节点池、代理内核）的例外`：这类模块的动态全量要遍历上千个外部节点（实测 1900+ 节点、单轮 16 分钟），按第 0 条连跑三遍等于把探测频次乘三，既拖时间，也有触发上游节点风控封节点/封 IP 的风险。
  明确四条默认规则在此不适用（动态三遍、三遍无新问题才上传、复测铺全量、静态可少跑），改判为「动态每轮只跑一遍 + 改动后必须再完整跑一遍 + 静态三遍照旧」，检测面不缩水（不许用 `-NoProbe` 裁剪）。
  另补三条硬要求：出口能力必须经代理口验证（`su` 执行的 uid0 直连会被守护放行，测到的只是墙内直连能力，本仓库踩过同一站点代理 3/3 返回 204、uid0 直连稳定 000）、手动重测/定时全量/一键重拉共用一把真闸门串行、结果不可信整轮丢弃不许重排池表。
  第 9 节对照表补两行「节点池的动态三遍例外」「出口能力验证走代理口」

- 发布规范新增第一节第 12 条「本地可以攒多个版本，推之前对齐一次」：模块更新不必每次推平台，攒几个版本再推是正常节奏；平台比本地少几个提交不算错误，推一次把整串补齐即可；要防的是分叉——攒版本期间别处推过，直接 push 会被拒并盖掉别人的提交。所以对齐时机绑在推之前（`git fetch` 看分叉、有则 rebase 到最新、冲突按实际代码解），不是每次更新之前。第三节三步链开头补前提引用，第 9 节对照表补一行

- 格式归一：按 `.editorconfig` 的 `[*] insert_final_newline = true` / `trim_trailing_whitespace = true` 全仓补齐——22 个文本文件补文件末尾换行，`common/functions.sh`、`customize.sh` 各 3 行行尾空白清掉，`LICENSE` 由 CRLF 转 LF；`META-INF/com/google/android` 两个安装器按规范保持无结尾换行。复扫 48 个受管文本文件，违规项 0。改动只有空白，`git diff --ignore-all-space` 为空
- `README.md` 新增「发现缺陷必须当场处理」：途中发现骨架仓库有缺陷、写错或对不上的地方，必须当场说清文件与行号并改掉，不许绕开或记成待办。列了六类必须报的情形（文档与代码不符、代码之间打架、注释骗人、残留与重复、配置自相矛盾、写着禁止但拦不住），规定发现后先讲清再当场改、报影响面、记进 CHANGELOG；拿不准的按"疑似"报出并把决定权交回。这条同样约束执行者本身，不是模块条款；`大纲.md` 第 4 节同步加指向

- zip 线 `verify.ps1` 修"静默少算还报全绿"：功能段只按正则抓 `名称|OK|说明`，输出经后台作业/非 UTF-8 控制台时中文被转成乱码，名字后面的第一个 `|` 会被并进多字节字符（实测 `三进程|OK` 变成 `涓夎繘绋媩OK`），该行匹配不上就被静默丢掉——模块明明打了 7 行，只解析出 5 行，仍然报"5 项全部通过"。
  现在按"看着像结果、却不符合完整协议的行"判 FAIL 并附原行，逐条结果不可信。
  判据不用总数相减：协议允许模块随便打调试信息，调试文本里带 `OK|` 时按总数减会误判成本身出错。
  同一条命令在同一台设备上连跑三次，正常控制台下三次都是 7 项全通过，Job 管道下三次都稳定报这条 FAIL，属环境问题而不是模块缺陷，可区分
- 两个 `check.ps1` / `verify.ps1` 套件号升到 `# suite: 5`：套件行为变了就升号
- 补回 zip 线 `check.ps1` / `verify.ps1` 被清掉的 UTF-8 BOM：上一次编辑后两文件首字节变成 `35,32,230`，违反 `.editorconfig` 的 `[*.ps1] charset = utf-8-bom`；LSP 线两个同名文件 BOM 仍在，说明只坏了 zip 线这两个。已按字节补回 `EF BB BF`，换行仍为 CRLF、裸 LF 为 0

- `tools\release-check.ps1` 修中文提交信息乱码：原来直接 `& git log`，输出由 PowerShell 按当前控制台编码解码，在 Job、CI 或控制台为 GBK 的宿主里变乱码，同一份仓库在不同调用方式下文案不一致。改为落盘取原始字节再按 UTF-8 读（`Get-GitUtf8Line`），并把"git 返回非零"和"输出为空"分开成不同提示。此项属检测套件自身缺陷，不加模块版本号、不重新打包

- 澄清"每一步实时展示"的适用对象：它约束的是**执行者本身（AI 助手或人）**，不是模块代码。从发布规范第 9 节对照表移除该行，改写进 `README.md` 的「执行与汇报」，并把范围从"模块开发流程"扩到**任何操作**——读文件、改文件、跑命令、连设备、调接口、等待重试全部都算，不分大小；失败与重试同样要贴，静默重试等于隐瞒；长输出可截断但必须留可定位的行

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
- zip 线 `check.ps1` / `verify.ps1` 的 `# suite` 由 3 升到 4：随 15 项缺陷修复一起改了检查项（生命周期脚本兜底取路径、`post-fs-data.sh` 阻塞检查、进程段改查 `ARGS`），旧模块不同步新版就读不到对应结论
- 发布规范"三、上传"增加三步链总则：**先三遍检测 → 上传 → 传完整体三遍**，顺序不可换、步不可省；判据是"连续三遍没有新问题"，任一遍翻出东西就计数归零
- 发布规范新增第 0 条"上传前：缺陷检测跑三遍"与第 4 条"上传后：仓库整体复核三遍"（文件层 / 内容层 / 结构层）。第 0 条已改为：**每一遍都是静态全量 + 动态全量**，三遍互相不顶替、不吃上一遍结论；并附"稳、快、准、零缺陷"四条要求（结论可复现、靠少往返压时间、FAIL 必须可定位、不许靠放宽阈值转绿）
- 发布规范新增第 11 节"版本号只往前挪一位"：除最高位外每段一位，超 9 进位，`9.9.9` 进位为 `10.0.0`、段数不变；第 9 节对照表补"版本号格式"一行
- 新增 `大纲.md`：按 1–5 五类（构成 / 文件职责 / 工具链 / 规范 / 流程）索引全仓库，覆盖全部入库文件

## 更早

- 协议化验收：两条线各自定义 `名称|OK|说明` / `名称|FAIL|说明`，缺 `verify.sh` 直接打不出包
- LSP 线改为入口类输出协议日志，`verify.ps1` 从 `modules_*.log` 捞取判定
- `check.ps1` 补打点完整性、日志完整性检查，打包排除 `run/`