# AGENTS.md

**本文件只做索引，不含任何规则。** 规则都在下面列的文件里；这里一旦开始写规则，就已经越界了。

## 开工读的顺序

| 序 | 文件 | 管什么 |
|---|---|---|
| 1 | `执行者约束.md` | 过程透明、缺陷当场改、从根源解决、冲突裁决链、借口表、派活边界、环境与设备、业务口径、交付与表达、自主决策、检测以功能为主、执行脚本当场盯过程、修 bug 先普查后一次装、不默认执行一步一落地、一切问题都是机制问题只在机制上修、主页介绍一次定稿写完不再动、一切产物（Magisk / LSP / 电脑软件）单实例同时只能有一个 |
| 2 | `发布规范.md` 的「铁律」节 | 35 条硬门槛，一条一行，标「机器」的都有判据 |
| 3 | `发布规范.md` 正文 | 每条的理由、边界与例外 |
| 4 | `模块基线\README.md` / `LSP骨架\README.md` / `PC骨架\README.md` | 这条线的结构、构建链、检测口径（PC 线还含移植裁剪口径） |
| 5 | 目标模块的 `tools\check.ps1` | 这个模块实际拦什么 |

## 冲突时看这里

优先级链写在 `执行者约束.md` 第 4 条，按那张表取，不要自己定。

## 常用命令

```powershell
.\tools\build.ps1 -PreflightOnly -Json       # 编译前先查工具链（缺什么列出来）
.\tools\build.ps1 -FetchMissing -Json        # 本地缺的工具按清单回源补齐（R34），校验不过不落盘
.\tools\build.ps1 -Json                      # 统一编译入口：三条线都编，产物带 SHA256（R32）
.\模块基线\tools\check.ps1                   # 静态全量检查
.\PC骨架\tools\check.ps1                    # PC 线静态检查（14 段）
.\PC骨架\build.ps1                          # PC 线出包，产物进 PC骨架\dist\
.\PC骨架\tools\verify.ps1                   # PC 线成品验收（8 项，含真跑 -SelfTest）
.\模块基线\tools\verify.ps1                  # 设备端验收结果
.\tools\release-check.ps1 -Module .\modules\<id>   # 发布前对账
.\模块基线\build.ps1                         # 打包，产物只进 dist\
.\tools\run-3x.ps1 -Root .\modules\<id>      # 上传前三遍（R15）
.\tools\selftest-check.ps1                   # 判据反向探针（R30）
adb shell cat /data/adb/<id>/run/selfcheck.txt   # 模块自跑出来的检测结论（§38，执行者只读不代跑）
.\tools\verify-upload.ps1 -Url <链接> -File <zip>  # 上传后回读（R18）
```

## 三条线不通用

`模块基线\` 出 zip（Magisk / KernelSU / APatch），`LSP骨架\` 出 apk（LSPosed），`PC骨架\` 出 Windows 桌面托盘程序包（`dist\pc-<id>-<version>.zip`）。脚本、协议、验收机制互不复用，别把一边的文件拷到另一边。