# 骨架变更记录

只记骨架本身（`模块基线\`、`LSP骨架\`、根文档），不记具体业务模块。

**已建好的模块不会自动同步。** 骨架改动只改骨架，模块要跟就自己把对应文件拷过去——共享一份 `check.ps1` 看着省事，但那份一旦改坏，所有模块会同时打不出包。看这里判断某个改动跟自己有没有关系。

## 2026-12-11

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