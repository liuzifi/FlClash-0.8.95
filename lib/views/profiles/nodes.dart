import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/node_manager.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// 托管配置同步失败时，如果托管模式已开启则提示错误。
void _notifySyncError() {
  final error = nodeManager.lastSyncError;
  if (!nodeManager.managedEnabled || error == null || error.isEmpty) {
    return;
  }
  globalState.showNotifier(error);
}

/// 解析并添加节点文本，失败时提示可读错误。
Future<void> addNodesFromText(
  String text, {
  NodeRole role = NodeRole.regular,
  String? front,
}) async {
  try {
    final count = await nodeManager.addFromText(
      text,
      role: role,
      front: front,
    );
    globalState.showNotifier(
      role == NodeRole.landing ? '已添加 $count 个落地节点' : '已添加 $count 个节点',
    );
    _notifySyncError();
  } catch (error) {
    globalState.showNotifier(error.toString());
  }
}

/// 打开节点编辑器，返回编辑后的内容；取消或未修改时返回 null。
Future<String?> _openNodeEditor(
  BuildContext context, {
  required String title,
  required String initialContent,
  Set<String> reservedNames = const <String>{},
}) async {
  if (!context.mounted) {
    return null;
  }
  final editorPage = EditorPage(
    title: title,
    content: initialContent,
    onSave: (editorContext, _, content) {
      final result = parseNodes(content, reservedNames: reservedNames);
      if (result.isEmpty) {
        globalState.showNotifier(
          result.errors.isNotEmpty ? result.errors.first : '未识别到有效节点',
        );
        return;
      }
      if (editorContext.mounted) {
        Navigator.of(editorContext).pop(content);
      }
    },
    onPop: (editorContext, _, content) async {
      if (content.trim() == initialContent.trim()) {
        return true;
      }
      final result = parseNodes(content, reservedNames: reservedNames);
      if (result.isEmpty) {
        final confirmed = await globalState.showMessage(
          title: title,
          message: const TextSpan(text: '内容无法解析为有效节点，确定放弃编辑吗？'),
          confirmText: '放弃',
        );
        return confirmed == true;
      }
      final res = await globalState.showMessage(
        title: title,
        message: const TextSpan(text: '内容已修改，是否保存修改？'),
        confirmText: '保存',
      );
      if (res == true) {
        if (editorContext.mounted) {
          Navigator.of(editorContext).pop(content);
        }
        return false;
      }
      return true;
    },
  );
  final result = await BaseNavigator.push<String>(context, editorPage);
  if (result == null || result.trim() == initialContent.trim()) {
    return null;
  }
  return result;
}

/// 打开添加节点页面。
Future<void> showAddNodeView(BuildContext context) async {
  await showExtend(
    context,
    props: const ExtendProps(forceFull: true),
    builder: (_) => const AddNodeView(),
  );
}

/// 打开托管模式设置页面。
Future<void> showManagedOptionsView(BuildContext context) async {
  await showExtend(
    context,
    props: const ExtendProps(forceFull: true),
    builder: (_) => const ManagedOptionsView(),
  );
}

/// 节点操作中的通用忙碌状态与错误提示。
mixin _NodeActionStateMixin<T extends StatefulWidget> on State<T> {
  bool _handling = false;

  Future<void> runNodeAction(Future<void> Function() action) async {
    if (_handling) {
      return;
    }
    setState(() => _handling = true);
    try {
      await action();
    } catch (error) {
      globalState.showNotifier(error.toString());
    } finally {
      if (mounted) {
        setState(() => _handling = false);
      }
    }
  }
}

/// 节点管理内容：托管模式开关、托管设置入口与节点列表。
///
/// 不包含独立 AppBar，可嵌入配置页等任意页面。
class NodesBody extends StatefulWidget {
  const NodesBody({super.key});

  @override
  State<NodesBody> createState() => _NodesBodyState();
}

class _NodesBodyState extends State<NodesBody>
    with _NodeActionStateMixin<NodesBody> {
  Future<void> _handleToggleManaged(bool value) async {
    await runNodeAction(() async {
      await nodeManager.setManagedEnabled(value);
      final error = nodeManager.lastSyncError;
      if (value && error != null && error.isNotEmpty) {
        globalState.showNotifier(error);
        return;
      }
      globalState.showNotifier(value ? '已启用托管模式' : '已关闭托管模式');
    });
  }

  Future<void> _handleSyncManaged() async {
    await runNodeAction(() async {
      await nodeManager.syncManagedProfile();
      final error = nodeManager.lastSyncError;
      if (error != null && error.isNotEmpty) {
        globalState.showNotifier(error);
        return;
      }
      globalState.showNotifier('托管配置已更新');
    });
  }

  Future<void> _handleToggleNode(ProxyNode node, bool enabled) async {
    await runNodeAction(() async {
      await nodeManager.setNodeEnabled(node.id, enabled);
      _notifySyncError();
    });
  }

  Future<void> _handleRemoveNode(ProxyNode node) async {
    final confirmed = await globalState.showMessage(
      title: '删除节点',
      message: TextSpan(text: '确定删除节点「${node.name}」吗？'),
      confirmText: '删除',
    );
    if (confirmed != true) {
      return;
    }
    await runNodeAction(() async {
      await nodeManager.removeNode(node.id);
      _notifySyncError();
    });
  }

  Future<void> _handleEditNode(ProxyNode node) async {
    if (_handling) {
      return;
    }
    final initialContent = yaml.encode(<String, dynamic>{
      'proxies': <Map<String, dynamic>>[node.toProxyMap()],
    });
    final reservedNames = nodeManager.nodes
        .where((item) => item.id != node.id)
        .map((item) => item.name)
        .toSet();
    final content = await _openNodeEditor(
      context,
      title: '编辑节点',
      initialContent: initialContent,
      reservedNames: reservedNames,
    );
    if (content == null) {
      return;
    }
    final result = parseNodes(content, reservedNames: reservedNames);
    if (result.isEmpty) {
      globalState.showNotifier(
        result.errors.isNotEmpty ? result.errors.first : '未识别到有效节点',
      );
      return;
    }
    final edited = result.nodes.first;
    await runNodeAction(() async {
      await nodeManager.updateNode(
        node.id,
        name: edited.name,
        proxy: edited.proxy,
        role: edited.role,
        front: edited.front,
      );
      _notifySyncError();
    });
  }

  Future<void> _handleEditNodeRole(ProxyNode node) async {
    if (_handling) {
      return;
    }
    var role = node.role;
    var front = node.front;
    final initialCandidates = nodeManager.frontCandidates
        .where((name) => name != node.name)
        .toList();
    if (!initialCandidates.contains(front)) {
      front = '';
    }
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final candidates = nodeManager.frontCandidates
                .where((name) => name != node.name)
                .toList();
            final selectedFront = candidates.contains(front) ? front : '';
            return AlertDialog(
              title: const Text('节点类型'),
              content: SizedBox(
                width: 360,
                child: SingleChildScrollView(
                  child: _NodeRoleSelector(
                    role: role,
                    front: selectedFront,
                    frontCandidates: candidates,
                    onRoleChanged: (value) => setDialogState(() {
                      role = value;
                      if (role == NodeRole.regular) {
                        front = '';
                      }
                    }),
                    onFrontChanged: (value) => setDialogState(() {
                      front = value;
                    }),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result != true) {
      return;
    }
    await runNodeAction(() async {
      await nodeManager.updateNode(
        node.id,
        role: role,
        front: role == NodeRole.landing ? front : '',
      );
      _notifySyncError();
      globalState.showNotifier('已更新节点类型');
    });
  }

  Widget _buildManagedCard(BuildContext context) {
    final error = nodeManager.lastSyncError;
    final options = nodeManager.options;
    final enabledRules = managedRuleSets
        .where((ruleSet) => options.isRuleEnabled(ruleSet.key))
        .length;
    return CommonCard(
      type: CommonCardType.filled,
      radius: 18,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListItem.toggle(
            leading: const Icon(Icons.auto_awesome_motion_outlined),
            title: const Text('托管模式'),
            subtitle: Text(
              nodeManager.managedEnabled
                  ? '使用 ${nodeManager.enabledCount} 个启用节点生成「$managedProfileLabel」配置'
                  : '开启后自动生成并应用「$managedProfileLabel」配置',
            ),
            value: nodeManager.managedEnabled,
            onChanged: _handling ? null : _handleToggleManaged,
          ),
          const Divider(height: 1),
          ListItem(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('托管模式设置'),
            subtitle: Text(
              '策略组与规则集 · 已启用 $enabledRules/${managedRuleSets.length} 项规则',
            ),
            onTap: _handling ? null : () => showManagedOptionsView(context),
          ),
          const Divider(height: 1),
          ListItem(
            leading: const Icon(Icons.sync),
            title: const Text('更新托管配置'),
            subtitle: Text(
              error != null && error.isNotEmpty
                  ? error
                  : '重新生成并校验「$managedProfileLabel」配置',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: _handling ? null : _handleSyncManaged,
          ),
        ],
      ),
    );
  }

  Widget _buildNodeCard(BuildContext context, ProxyNode node) {
    final roleLabel = node.isLanding
        ? '落地节点 · ${node.frontLabel}'
        : '常规节点';
    return CommonCard(
      type: CommonCardType.filled,
      radius: 18,
      child: ListItem(
        leading: Icon(
          node.isLanding
              ? Icons.layers_outlined
              : (node.enabled ? Icons.cloud_queue : Icons.cloud_off_outlined),
        ),
        title: Text(node.name),
        subtitle: Text('${node.serverLabel}\n$roleLabel'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: node.enabled,
              onChanged: _handling
                  ? null
                  : (value) => _handleToggleNode(node, value),
            ),
            IconButton(
              tooltip: '节点类型',
              onPressed: _handling ? null : () => _handleEditNodeRole(node),
              icon: const Icon(Icons.tune),
            ),
            IconButton(
              tooltip: '删除节点',
              onPressed: _handling ? null : () => _handleRemoveNode(node),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        onTap: _handling ? null : () => _handleEditNode(node),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: nodeManager,
      builder: (context, _) {
        final nodes = nodeManager.nodes;
        return ListView(
          key: const PageStorageKey<String>('managedNodes'),
          padding: const EdgeInsets.only(top: 8, bottom: 88),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              child: _buildManagedCard(context),
            ),
            if (nodes.isEmpty)
              const SizedBox(
                height: 320,
                child: NullStatus(label: '暂无节点，点击右上角 + 添加节点'),
              )
            else ...[
              const ListHeader(title: '节点'),
              ...nodes.map(
                (node) => Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: _buildNodeCard(context, node),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 节点管理页：以独立弹层形式展示托管模式开关与节点列表。
class NodesView extends StatelessWidget {
  const NodesView({super.key});

  @override
  Widget build(BuildContext context) {
    return AdaptiveSheetScaffold(
      title: '节点管理',
      actions: [
        IconButtonData(
          icon: Icons.add,
          onPressed: () => showAddNodeView(context),
        ),
        IconButtonData(
          icon: Icons.tune,
          onPressed: () => showManagedOptionsView(context),
        ),
      ],
      body: const NodesBody(),
    );
  }
}

/// 节点类型选择器：常规节点 / 落地节点，落地节点可选择前置代理。
class _NodeRoleSelector extends StatelessWidget {
  final NodeRole role;
  final String front;
  final List<String> frontCandidates;
  final ValueChanged<NodeRole> onRoleChanged;
  final ValueChanged<String> onFrontChanged;

  const _NodeRoleSelector({
    required this.role,
    required this.front,
    required this.frontCandidates,
    required this.onRoleChanged,
    required this.onFrontChanged,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = context.textTheme;
    final colorScheme = context.colorScheme;
    final selectedFront = frontCandidates.contains(front) ? front : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<NodeRole>(
          segments: const [
            ButtonSegment<NodeRole>(
              value: NodeRole.regular,
              icon: Icon(Icons.dns_outlined),
              label: Text('常规节点'),
            ),
            ButtonSegment<NodeRole>(
              value: NodeRole.landing,
              icon: Icon(Icons.layers_outlined),
              label: Text('落地节点'),
            ),
          ],
          selected: <NodeRole>{role},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              onRoleChanged(selection.first);
            }
          },
        ),
        const SizedBox(height: 8),
        Text(
          role.description,
          style: textTheme.bodySmall?.copyWith(color: colorScheme.outline),
        ),
        if (role == NodeRole.landing) ...[
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: '前置代理',
              helperText: '落地节点会通过该前置代理建立连接（dialer-proxy）',
              helperMaxLines: 2,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: selectedFront,
                items: <DropdownMenuItem<String>>[
                  const DropdownMenuItem<String>(
                    value: '',
                    child: Text('直连（不设置前置）'),
                  ),
                  for (final name in frontCandidates)
                    DropdownMenuItem<String>(value: name, child: Text(name)),
                ],
                onChanged: (value) => onFrontChanged(value ?? ''),
              ),
            ),
          ),
          if (frontCandidates.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '暂无可用前置代理，请先添加并启用常规节点。',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// 添加节点页：剪贴板、二维码、文件与手动输入。
class AddNodeView extends StatefulWidget {
  const AddNodeView({super.key});

  @override
  State<AddNodeView> createState() => _AddNodeViewState();
}

class _AddNodeViewState extends State<AddNodeView>
    with _NodeActionStateMixin<AddNodeView> {
  NodeRole _role = NodeRole.regular;
  String _front = '';

  Future<void> _handleClipboard() async {
    await runNodeAction(() async {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        globalState.showNotifier('剪贴板为空');
        return;
      }
      await addNodesFromText(text, role: _role, front: _front);
    });
  }

  Future<void> _handleScan() async {
    if (system.isDesktop) {
      await _handleScanFromImage();
      return;
    }
    final content = await BaseNavigator.push<String>(
      context,
      const NodeScanPage(),
    );
    if (content == null || content.trim().isEmpty) {
      return;
    }
    await runNodeAction(
      () => addNodesFromText(content, role: _role, front: _front),
    );
  }

  Future<void> _handleScanFromImage() async {
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (error) {
      globalState.showNotifier('识别二维码失败：$error');
      return;
    }
    if (picked == null) {
      return;
    }
    final path = picked.path;
    await runNodeAction(() async {
      MobileScannerController? controller;
      try {
        controller = MobileScannerController();
        final capture = await controller.analyzeImage(
          path,
          formats: const [BarcodeFormat.qrCode],
        );
        final barcodes = capture?.barcodes ?? const <Barcode>[];
        final content = barcodes.isEmpty
            ? ''
            : barcodes.first.rawValue?.trim() ?? '';
        if (content.isEmpty) {
          globalState.showNotifier('未识别到二维码内容');
          return;
        }
        await addNodesFromText(content, role: _role, front: _front);
      } catch (error) {
        globalState.showNotifier('识别二维码失败：$error');
      } finally {
        final scanner = controller;
        if (scanner != null) {
          await scanner.dispose();
        }
      }
    });
  }

  Future<void> _handleFile() async {
    await runNodeAction(() async {
      final platformFile = await picker.pickerFile();
      if (platformFile == null) {
        return;
      }
      final bytes = await platformFile.readBytes();
      final text = utf8.decode(bytes, allowMalformed: true).trim();
      if (text.isEmpty) {
        globalState.showNotifier('文件内容为空');
        return;
      }
      await addNodesFromText(text, role: _role, front: _front);
    });
  }

  Future<void> _handleManual() async {
    final content = await _openNodeEditor(
      context,
      title: '添加节点',
      initialContent: '',
    );
    if (content == null) {
      return;
    }
    await runNodeAction(
      () => addNodesFromText(content, role: _role, front: _front),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = context.textTheme;
    final colorScheme = context.colorScheme;
    return AdaptiveSheetScaffold(
      title: '添加节点',
      body: Column(
        children: [
          if (_handling) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                const ListHeader(title: '节点类型'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CommonCard(
                    type: CommonCardType.filled,
                    radius: 18,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _NodeRoleSelector(
                        role: _role,
                        front: _front,
                        frontCandidates: nodeManager.frontCandidates,
                        onRoleChanged: (value) => setState(() {
                          _role = value;
                          if (_role == NodeRole.regular) {
                            _front = '';
                          }
                        }),
                        onFrontChanged: (value) => setState(() {
                          _front = value;
                        }),
                      ),
                    ),
                  ),
                ),
                const ListHeader(title: '导入方式'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CommonCard(
                    type: CommonCardType.filled,
                    radius: 18,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListItem(
                          leading: const Icon(Icons.content_paste_sharp),
                          title: const Text('从剪贴板导入'),
                          subtitle: const Text('支持分享链接、订阅内容与 Clash 配置片段'),
                          onTap: _handling ? null : _handleClipboard,
                        ),
                        const Divider(height: 1),
                        ListItem(
                          leading: const Icon(Icons.qr_code_scanner),
                          title: const Text('扫码导入'),
                          subtitle: Text(
                            system.isDesktop ? '从本地图片识别二维码' : '使用相机扫描二维码',
                          ),
                          onTap: _handling ? null : _handleScan,
                        ),
                        const Divider(height: 1),
                        ListItem(
                          leading: const Icon(Icons.upload_file_sharp),
                          title: const Text('从文件导入'),
                          subtitle: const Text('选择包含节点或订阅内容的文本文件'),
                          onTap: _handling ? null : _handleFile,
                        ),
                        const Divider(height: 1),
                        ListItem(
                          leading: const Icon(Icons.edit_note),
                          title: const Text('手动输入'),
                          subtitle: const Text('在编辑器中粘贴或编写节点内容'),
                          onTap: _handling ? null : _handleManual,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    '支持的格式：Clash YAML（proxies）、Base64 订阅，以及 ss / vmess / vless / trojan / hysteria / hysteria2 / tuic / anytls 分享链接。\n落地节点会注入 dialer-proxy 走前置代理，不参与自动选择与地区分组。',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.outline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 扫码页，识别任意二维码文本后返回。
class NodeScanPage extends StatefulWidget {
  const NodeScanPage({super.key});

  @override
  State<NodeScanPage> createState() => NodeScanPageState();
}

class NodeScanPageState extends State<NodeScanPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  StreamSubscription<Object?>? _subscription;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = _controller.barcodes.listen(_handleBarcode);
    unawaited(_controller.start());
  }

  void _handleBarcode(BarcodeCapture capture) {
    if (_handled) {
      return;
    }
    final content = capture.barcodes.first.rawValue?.trim() ?? '';
    if (content.isEmpty) {
      return;
    }
    _handled = true;
    Navigator.of(context).pop<String>(content);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        return;
      case AppLifecycleState.resumed:
        _subscription = _controller.barcodes.listen(_handleBarcode);
        unawaited(_controller.start());
      case AppLifecycleState.inactive:
        unawaited(_subscription?.cancel());
        _subscription = null;
        unawaited(_controller.stop());
    }
  }

  @override
  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    _subscription = null;
    await _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MobileScanner(controller: _controller),
          AppBar(
            backgroundColor: Colors.transparent,
            automaticallyImplyLeading: false,
            leading: IconButton(
              style: IconButton.styleFrom(
                iconSize: 32,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}

/// 托管模式设置页：策略组、规则分流与规则集开关。
class ManagedOptionsView extends StatelessWidget {
  const ManagedOptionsView({super.key});

  Future<void> _updateOptions(
    ManagedOptions options,
  ) async {
    try {
      await nodeManager.setOptions(options);
      _notifySyncError();
    } catch (error) {
      globalState.showNotifier(error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = context.textTheme;
    final colorScheme = context.colorScheme;
    return AnimatedBuilder(
      animation: nodeManager,
      builder: (context, _) {
        final options = nodeManager.options;
        return AdaptiveSheetScaffold(
          title: '托管模式设置',
          body: ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 32),
            children: [
              const ListHeader(title: '策略组'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CommonCard(
                  type: CommonCardType.filled,
                  radius: 18,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListItem.toggle(
                        title: const Text(managedAutoGroupName),
                        subtitle: const Text('自动选择延迟最低的常规节点'),
                        value: options.autoGroup,
                        onChanged: (value) => _updateOptions(
                          options.copyWith(autoGroup: value),
                        ),
                      ),
                      const Divider(height: 1),
                      ListItem.toggle(
                        title: const Text(managedManualGroupName),
                        subtitle: const Text('手动切换节点'),
                        value: options.manualGroup,
                        onChanged: (value) => _updateOptions(
                          options.copyWith(manualGroup: value),
                        ),
                      ),
                      const Divider(height: 1),
                      ListItem.toggle(
                        title: const Text(managedDirectGroupName),
                        subtitle: const Text('固定直连的策略组'),
                        value: options.directGroup,
                        onChanged: (value) => _updateOptions(
                          options.copyWith(directGroup: value),
                        ),
                      ),
                      const Divider(height: 1),
                      ListItem.toggle(
                        title: const Text('地区分组'),
                        subtitle: const Text('按节点名称与地址自动生成地区策略组（不含落地节点）'),
                        value: options.regionGroups,
                        onChanged: (value) => _updateOptions(
                          options.copyWith(regionGroups: value),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const ListHeader(title: '规则'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CommonCard(
                  type: CommonCardType.filled,
                  radius: 18,
                  child: ListItem.toggle(
                    title: const Text('规则分流'),
                    subtitle: const Text('按规则集分流，关闭后全部流量走默认代理'),
                    value: options.ruleRouting,
                    onChanged: (value) => _updateOptions(
                      options.copyWith(ruleRouting: value),
                    ),
                  ),
                ),
              ),
              const ListHeader(title: '规则集'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CommonCard(
                  type: CommonCardType.filled,
                  radius: 18,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < managedRuleSets.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListItem.toggle(
                          title: Text(
                            managedRuleSets[i].direct
                                ? '${managedRuleSets[i].label}（直连）'
                                : managedRuleSets[i].label,
                          ),
                          subtitle: Text(
                            managedRuleSets[i].tags
                                .map((tag) => 'GEOSITE,$tag')
                                .join('  '),
                          ),
                          value: options.isRuleEnabled(managedRuleSets[i].key),
                          onChanged: options.ruleRouting
                              ? (value) => _updateOptions(
                                  options.withRule(
                                    managedRuleSets[i].key,
                                    value,
                                  ),
                                )
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  '规则集基于 Mihomo 内置 GEOSITE，修改后会自动重新生成托管配置。',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.outline,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
