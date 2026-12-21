# FlClash 自定义增强功能摘要

> 本文件维护各版本通过 editor-fixes.patch 引入的功能特性，CI 构建时会自动附加到 GitHub Release 说明中。
> 每次发布新版本前更新本文件，只保留当版本新增与修改的内容。

---

## v0.9.14（补丁合并 + 快捷切换与通知栏节点修复）

### 修复
- **完整合并 flclash-0.9.5 补丁**：此前 `flclash-0.9.5.patch` 与 `editor-fixes.patch` 并存，CI 只应用后者导致大量功能缺失。现已将两者合并进单一 `editor-fixes.patch`，并重写 `patch-manifest.json`（85 个文件、17 项功能、106 个标记，新增 `arb/` 多语言目录），CI 应用后由 `node tool/patch.cjs verify` 严格校验，防止再次遗漏。
- **桌面快捷方式切换节点真实生效**：先刷新核心策略组，按当前模式解析实际生效的策略组（托管默认组 / GLOBAL / 顶层选择器，不再误切被引用的子组），优先以核心返回的 `now` 计算当前节点与下一个节点；执行 `changeProxy` 后重新读取核心 `now` 校验，未生效时自动重试一次，仍失败则提示“切换节点失败”并记录日志，不再误报成功。
- **通知栏（下拉菜单）显示当前真实节点**：`currentNodeNameProvider` 改为优先使用核心返回的真实节点（`preferCore`），切换节点后通知栏标题随之更新，不再停留在本地 `selectedMap` 的旧值。

### 功能
- 保留并合并原有全部功能：托管模式独立配置与托管节点注入、节点解析、配置/节点滑动切换、订阅信息、WebDAV 多来源备份、恢复快照撤销、YAML 编辑器（大纲 / 折叠 / 跳转到行 / 草稿恢复 / 错误提示）、DNS 校验、收藏节点、仪表盘卡片（当前配置 / 添加配置 / 收藏节点）、Geo 镜像预设、浅色模式定时切换、拼音搜索与设置搜索、多语言（en / ja / ru / zh_CN）。

### 测试
- 新增“优先使用核心 `now` 而非本地 `selectedMap`”与“优先切换顶层选择器而非被引用子组”的回归用例，覆盖 `computeCurrentNodeName`、`computeSwitchProxyPlan` 及核心切换校验路径。
- 合并后补丁已在干净 HEAD 上通过 `git apply --check`、实际应用与反向校验。
