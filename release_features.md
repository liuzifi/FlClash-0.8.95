# FlClash 自定义增强功能摘要

> 本文件维护各版本通过 editor-fixes.patch 引入的功能特性，CI 构建时会自动附加到 GitHub Release 说明中。
> 每次发布新版本前更新本文件，只保留当版本新增与修改的内容。

---

## v0.9.15（后台切换节点、节点填表编辑与节点批量工具）

### 新增
- **后台直接切换节点**：桌面快捷方式“切换节点”由 `QuickActionActivity` 在后台直接调用 `NodeSwitcher`（核心 `changeProxy` + 回读 `now` 校验），无需打开主界面；切换结果写入原生偏好并由 Flutter 端 `consumeNativeSelection` 同步到当前配置 `selectedMap`，界面与通知栏保持一致。
- **填表编辑节点**：节点管理新增 `NodeFormResult` 表单结果模型（类型 / 服务器 / 端口 / 必填字段 / YAML 模式），配合 `checkNodeFields` 在保存前检查协议类型、服务器地址、1-65535 端口、加密方式/密码/UUID 等必填项及 REALITY public-key。
- **节点批量工具**：`node_tools` 支持节点备份导出（复制到剪贴板 / 保存 `nodes.yaml`，提示含密码请勿公开分享）、批量测速（`validateLoadedProxies` 校验核心已加载后测速）、排序与批量删除。

### 修复
- **补丁文件末尾缺少换行**：`editor-fixes.patch` 末尾无换行导致 `git apply` 报 `corrupt patch at line 12823`，已补齐换行并校验可正常应用。
- **补丁与清单同步**：`patch-manifest.json` 更新为 95 个文件、19 项功能、116 个标记，新增 `background-switch-node-form`（后台切换节点与填表编辑节点）与 `node-backup-test-sort`（节点备份导出、测速、排序、批量删除与保存前检查）两项功能校验。

### 功能
- 保留 v0.9.14 全部功能：托管模式独立配置与托管节点注入（含内置 `GEOSITE.dat` 规则集标签校验 `managed_geosite_test`）、通知栏显示核心真实节点并随切换更新、快捷切换结果校验、YAML 编辑器增强、DNS 校验、收藏节点、仪表盘卡片、Geo 镜像预设、浅色模式、拼音/设置搜索与多语言。

### 测试
- 新增 `test/common/managed_geosite_test.dart`：校验托管模式使用的全部规则标签均存在于内置 `assets/data/GEOSITE.dat`；新增 `lib/common/node_check.dart` 配套节点字段校验逻辑。
- 补丁已在干净 HEAD 上通过 `git apply --check`、实际应用、反向校验与 `node tool/patch.cjs verify`（95 文件 / 19 功能 / 116 标记）。
