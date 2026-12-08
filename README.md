# 模块开发基线 · 单仓多模块

**真源是仓库**：`github.com/dioedh/magisk-module-baseline`（私有）。本地目录只是 clone 副本，删了、换机器都能 clone 回来。

```powershell
git clone https://github.com/dioedh/magisk-module-baseline.git "D:\工作流目录\模块开发基线"
```

规矩：**开工前 `git pull`，收工跑 `.\sync.ps1`**。不推就等于没存。

一个私有仓库管所有模块。`模块基线\` 是骨架（复制它），`modules\` 是实际模块，每个模块一个子目录，各自独立版本号。

## 结构

```
模块开发基线/
├─ 模块基线\            ← 骨架模板，不要直接改（改了就影响以后所有新模块）
│   ├─ META-INF\        安装器
│   ├─ common\          MMT 核心逻辑
│   ├─ customize.sh     安装期配置
│   ├─ module.prop      模块身份
│   ├─ build.ps1        单模块打包
│   └─ tools\check.ps1  打包前检查
├─ modules\             ← 所有实际模块
│   └─ <模块名>\        每个模块独立版本号、独立 dist\
├─ build-all.ps1        批量打包 modules\ 下所有模块
└─ _上游参考\           MMT-Extended 上游副本（不入库）
```

## 新建一个模块

```powershell
cd D:\工作流目录\模块开发基线
Copy-Item -LiteralPath ".\模块基线" -Destination ".\modules\<模块名>" -Recurse
```

然后改 `modules\<模块名>\module.prop`，写业务脚本，单独打包。

## 打包

```powershell
# 单个模块
cd .\modules\<模块名>
.\build.ps1

# 全部模块
.\build-all.ps1
```

产物在各模块自己的 `dist\` 下：`<id>-<version>.zip`。

## 版本与提交

- 每个模块版本号**独立递增**，互不影响；
- 提交信息带模块名：`<模块名>: 修复 xxx`；
- `dist\` 不入库（已 gitignore），要发版就传到 Release。

## 骨架升级

骨架改动只改 `模块基线\`，已建好的模块**不会自动同步**——需要手动把 `build.ps1`、`tools\check.ps1` 拷过去，业务脚本不动。
