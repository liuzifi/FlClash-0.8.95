# FlClash 自定义增强功能摘要

> 本文件维护各版本通过 editor-fixes.patch 引入的功能特性，CI 构建时会自动附加到 GitHub Release 说明中。
> 每次发布新版本前更新本文件，只保留当版本新增与修改的内容。

---

## v0.9.12（托管模式独立配置修复 + 补丁守卫）

### 修复
- **托管模式独占应用**：开启托管模式后立即生成并切换到独立的「托管模式」配置并应用（不再停留在订阅配置的节点上）；启动时若托管模式开启会自动应用；节点/选项变化时自动重建并保持应用；关闭托管模式后恢复启用前的配置并重新应用；生成失败会回滚开关状态并提示错误。
- **补丁遗漏守卫**：新增 `patch-manifest.json`（7 项功能、32 个源码标记）与 `tool/patch.cjs`（generate / verify / fingerprint / release）。CI 应用补丁后执行 `node tool/patch.cjs verify`，校验补丁文件与清单一致、功能标记齐全、补丁可反向应用；发布说明写入补丁指纹与文件数，避免再次出现提交未推送就构建导致功能缺失。

### 功能（v0.9.11 提交但上次构建遗漏，本次 v0.9.12 一并发布）
- **配置页节点/配置切换**：Bettbox 交互风格的节点/配置切换按钮（700ms 高亮闪烁动画），配置页与节点页通过快照分页 `SlidePages` 支持左右滑动切页，保留滚动位置。
- **模式联动**：标题在「配置」/「节点」间切换；右上操作项与右下悬浮按钮随模式变化；节点管理拆分为可嵌入的 `NodesBody` 与独立弹层 `NodesView`，新增 `showAddNodeView()` / `showManagedOptionsView()`。
- **托管节点注入**：节点管理导入链接解析（ss / vmess / vless / trojan / hysteria / hysteria2 / tuic / anytls / yaml），节点角色与前缀、唯一命名；可将启用的托管节点注入到任意配置（`injectManagedNodesIntoConfig`，含策略组与规则集选项）。
- **当前节点与快捷切换**：`currentNodeNameProvider`、`computeSwitchProxyPlan`、`computeCurrentNodeName`，Android 快捷方式/插件分发（切换节点、扫码）与通知栏标题/停止文案。
- **订阅信息与备份**：配置页订阅节点数量展示（含 `proxy-providers` 统计）；WebDAV 多来源备份/恢复（`DAVSource` 列表与表单）。

### 测试
- 新增 `managed_config_test.dart`（含注入逻辑 5 项用例）、`node_parser_test.dart`、`node_test.dart`、`proxy_switch_test.dart`、`current_node_test.dart`。
