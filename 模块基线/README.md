# 模块基线

基于 **MMT-Extended v3.7** 的模块骨架，只解决"结构正确"，不含任何业务逻辑。
上游原样副本在 `..\_上游参考\MMT-Extended`，需要查 Wiki 用法时看那边。

## 目录说明

```
模块基线/
├─ META-INF/com/google/android/   安装器（update-binary / updater-script），别动
├─ common/functions.sh            MMT 核心逻辑（安装/挂载/权限/卸载回收），别动
├─ customize.sh                   安装期配置：REPLACE 列表、MINAPI、set_permissions()
├─ module.prop                    模块身份：id/name/version/versionCode/author/description
├─ uninstall.sh                   卸载时回收文件，别动
├─ system/                        要覆盖到 /system 的文件（systemless）
├─ zygisk/                        Zygisk 模块文件（不用就留 placeholder）
├─ build.ps1                      一键打包
└─ tools/check.ps1                打包前静态检查
```

## 新建一个模块

1. 整份 `模块基线` 复制一份，目录名改成模块名；
2. 改 `module.prop`（`id` 必须小写、无空格）；
3. 业务脚本直接放模块根目录，Magisk/KSU 会自动执行：
   - `post-fs-data.sh`：开机早期，/data 已挂载，阻塞启动，别放耗时操作
   - `service.sh`：late_start，适合起常驻进程
   - `boot-completed.sh`：开机完成后再跑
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
- 按 Unix 权限写 zip（`*.sh` 与安装器 0755，其余 0644），避免刷入后脚本不可执行；
- 排除 `dist/`、`tools/`、`build.ps1`、`README.md` 等非模块文件。

## 检查项

| 检查 | 说明 |
|---|---|
| module.prop 字段 | id/name/version/versionCode/author/description 缺一即失败 |
| id 格式 | 必须 `^[a-z][a-z0-9._-]*$` |
| version 分段 | 每段只能一位数字，超 9 必须进位 |
| 安装器 | `update-binary`、`updater-script` 必须存在 |
| customize.sh | 末尾必须挂 `common/functions.sh` |
| 换行符 | 任何 `.sh` 出现 CRLF 直接失败（Windows 最常见的坑） |
| BOM | `.sh` 带 UTF-8 BOM 直接失败 |
| updateJson | 存在则警告，确认指向自己的更新源 |
| description | 出现模块自己的版本号即失败；超过 240 字符警告 |
| 根目录脚本 | `test`/`debug`/`hotload`/`pack` 类脚本进包即失败（`.ps1`/`.py` 为警告） |
| 散落安装包 | 模块根目录出现 `.zip` 警告，安装包只放 `dist/` |
| action.sh | 有 `webroot/` 却没 `action.sh` 警告；有则校验首行 shebang |

## 约定

**包的内容**

- 包内只放本体脚本：`post-fs-data.sh`、`service.sh`、`boot-completed.sh`、`customize.sh`、`action.sh`、`uninstall.sh` 以及业务 `.sh`。测试、调试、热更、打包脚本一律不进包，也不上传云端。
- 安装包只放 `dist/`，不在桌面建快捷方式。
- 打包必须整包重打 zip，禁止只热替换包内单个文件。

**身份与描述**

- `description` 只写功能，不写版本号（版本在 `version` / `versionCode` 里），控制在 4–5 行内。
- 默认不加 WebUI（不放 `webroot/`）；需要页面时再单独加，并同时补 `action.sh`，否则「操作」按钮没有入口。

**代码**

- 改动一律在原有脚本上重构，不打补丁；新版可用后删掉旧代码与兼容分支。
- 检测套件自身出缺陷只改套件，不因此给模块加版本号、不重新打包。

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
```

只调两次 adb，但安装流程一步不省：`customize.sh`、权限、`modules_update` 中转、`update` 标记全按 Magisk 原生逻辑走，与手动刷 zip 完全一致。实测 0.7–1.3 秒。

Magisk 装完是进 `modules_update`，重启才合并。`-Activate` 对无实质 `system/` 替换的模块直接合并、删 `update` 标记、拉起 `service.sh`，当场生效；有 system 替换则拒绝并提示必须重启。**脚本绝不重启设备。**
