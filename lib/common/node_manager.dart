import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:flutter/foundation.dart';
import 'package:fl_clash/common/managed_config.dart';
import 'package:fl_clash/common/node_parser.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:path/path.dart' show join;

/// 节点与托管模式的本地管理器。
///
/// 数据保存在 `<homeDir>/nodes.json`，不写入 FlClash 的数据库与配置文件，
/// 因此不会影响原有配置的持久化结构。
class NodeManager extends ChangeNotifier {
  static const String fileName = 'nodes.json';
  static const int _version = 1;

  List<ProxyNode> _nodes = const [];
  ManagedOptions _options = const ManagedOptions();
  int? _managedProfileId;
  bool _managedEnabled = false;
  bool _initialized = false;
  bool _syncing = false;
  String? _lastSyncError;

  List<ProxyNode> get nodes => List<ProxyNode>.unmodifiable(_nodes);

  List<ProxyNode> get enabledNodes =>
      _nodes.where((node) => node.enabled).toList();

  /// 可作为前置代理的节点名称（已启用且为常规节点）。
  List<String> get frontCandidates => _nodes
      .where((node) => node.enabled && !node.isLanding)
      .map((node) => node.name)
      .toList();

  ManagedOptions get options => _options;

  int? get managedProfileId => _managedProfileId;

  bool get managedEnabled => _managedEnabled;

  bool get initialized => _initialized;

  bool get syncing => _syncing;

  String? get lastSyncError => _lastSyncError;

  int get nodeCount => _nodes.length;

  int get enabledCount => _nodes.where((node) => node.enabled).length;

  Future<String> get _filePath async => join(await appPath.homeDirPath, fileName);

  Future<void> init() async {
    if (_initialized) {
      return;
    }
    try {
      final file = File(await _filePath);
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is Map) {
            final map = Map<String, dynamic>.from(data);
            _managedProfileId = int.tryParse(
              map['managedProfileId']?.toString() ?? '',
            );
            _managedEnabled = map['managedEnabled'] as bool? ?? false;
            final rawOptions = map['options'];
            _options = rawOptions is Map
                ? ManagedOptions.fromJson(Map<String, dynamic>.from(rawOptions))
                : const ManagedOptions();
            final rawNodes = map['nodes'];
            _nodes = rawNodes is List
                ? rawNodes
                      .whereType<Map>()
                      .map(
                        (item) =>
                            ProxyNode.fromJson(Map<String, dynamic>.from(item)),
                      )
                      .toList()
                : const <ProxyNode>[];
          }
        }
      }
    } catch (error) {
      commonPrint.log(
        'load nodes failed: $error',
        logLevel: LogLevel.warning,
      );
    }
    _initialized = true;
    _notify();
  }

  Future<void> _save() async {
    try {
      final file = File(await _filePath);
      final content = jsonEncode(<String, dynamic>{
        'version': _version,
        'managedProfileId': _managedProfileId,
        'managedEnabled': _managedEnabled,
        'options': _options.toJson(),
        'nodes': _nodes.map((node) => node.toJson()).toList(),
      });
      await file.safeWriteAsString(content);
    } catch (error) {
      commonPrint.log(
        'save nodes failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  void _notify() {
    notifyListeners();
  }

  /// 校验前置代理名称，返回规范化后的值。
  ///
  /// 空字符串表示直连；非空时必须指向已启用且为常规节点的其他节点。
  String _validateFront(String? front, {String? excludeId}) {
    final value = front?.trim() ?? '';
    if (value.isEmpty) {
      return '';
    }
    ProxyNode? target;
    for (final node in _nodes) {
      if (node.id == excludeId) {
        continue;
      }
      if (node.name == value) {
        target = node;
        break;
      }
    }
    if (target == null) {
      throw StateError('前置代理「$value」不存在');
    }
    if (!target.enabled) {
      throw StateError('前置代理「$value」未启用');
    }
    if (target.isLanding) {
      throw StateError('前置代理「$value」不能是落地节点');
    }
    return value;
  }

  /// 清除所有指向指定节点的前置引用，避免生成配置时校验失败。
  void _clearFrontReferences(String name, {String? excludeId}) {
    _nodes = _nodes.map((node) {
      if (node.id == excludeId || node.front != name) {
        return node;
      }
      return node.copyWith(front: '');
    }).toList();
  }

  /// 重命名节点时同步更新指向它的前置引用。
  void _renameFrontReferences(
    String oldName,
    String newName, {
    String? excludeId,
  }) {
    _nodes = _nodes.map((node) {
      if (node.id == excludeId || node.front != oldName) {
        return node;
      }
      return node.copyWith(front: newName);
    }).toList();
  }

  /// 添加节点文本（分享链接 / 订阅 / Clash YAML 片段）。
  ///
  /// [role] / [front] 用于把本批节点统一标记为常规节点或落地节点；
  /// 解析出的条目若自带 `dialer-proxy`，会保留其落地语义。
  /// 返回成功添加的节点数量；解析失败时抛出可展示的中文错误。
  Future<int> addFromText(
    String text, {
    NodeRole role = NodeRole.regular,
    String? front,
  }) async {
    final result = parseNodes(
      text,
      reservedNames: _nodes.map((node) => node.name).toSet(),
    );
    if (result.nodes.isEmpty) {
      if (result.errors.isNotEmpty) {
        throw result.errors.first;
      }
      throw '未识别到有效节点';
    }
    final resolvedFront =
        role == NodeRole.landing ? _validateFront(front) : '';
    final incoming = result.nodes.map((node) {
      if (node.isLanding || role != NodeRole.landing) {
        return node;
      }
      return node.copyWith(role: NodeRole.landing, front: resolvedFront);
    }).toList();
    _nodes = <ProxyNode>[..._nodes, ...incoming];
    await _save();
    _notify();
    await _syncIfManaged();
    return incoming.length;
  }

  Future<void> updateNode(
    String id, {
    String? name,
    Map<String, dynamic>? proxy,
    bool? enabled,
    NodeRole? role,
    String? front,
  }) async {
    final index = _nodes.indexWhere((node) => node.id == id);
    if (index < 0) {
      return;
    }
    var node = _nodes[index];
    final nextName = name?.trim();
    if (nextName != null && nextName.isNotEmpty && nextName != node.name) {
      final usedNames = _nodes
          .where((item) => item.id != id)
          .map((item) => item.name)
          .toSet();
      final uniqueName = makeUniqueNodeName(nextName, usedNames);
      _renameFrontReferences(node.name, uniqueName, excludeId: id);
      node = node.copyWith(name: uniqueName);
    }
    if (proxy != null) {
      node = node.copyWith(proxy: proxy);
    }
    if (enabled != null) {
      node = node.copyWith(enabled: enabled);
      if (!enabled) {
        _clearFrontReferences(node.name, excludeId: id);
      }
    }
    final nextRole = role ?? node.role;
    if (role != null || front != null) {
      final resolvedFront = nextRole == NodeRole.landing
          ? _validateFront(front ?? node.front, excludeId: id)
          : '';
      node = node.copyWith(role: nextRole, front: resolvedFront);
    }
    final nextNodes = <ProxyNode>[..._nodes];
    nextNodes[index] = node;
    _nodes = nextNodes;
    await _save();
    _notify();
    await _syncIfManaged();
  }

  Future<void> setNodeEnabled(String id, bool enabled) async {
    final index = _nodes.indexWhere((node) => node.id == id);
    if (index < 0 || _nodes[index].enabled == enabled) {
      return;
    }
    final nextNodes = <ProxyNode>[..._nodes];
    nextNodes[index] = nextNodes[index].copyWith(enabled: enabled);
    _nodes = nextNodes;
    if (!enabled) {
      _clearFrontReferences(nextNodes[index].name, excludeId: id);
    }
    await _save();
    _notify();
    await _syncIfManaged();
  }

  Future<void> removeNode(String id) async {
    final index = _nodes.indexWhere((node) => node.id == id);
    if (index < 0) {
      return;
    }
    final removedName = _nodes[index].name;
    _nodes = _nodes.where((node) => node.id != id).toList();
    _clearFrontReferences(removedName);
    await _save();
    _notify();
    await _syncIfManaged();
  }

  Future<void> setManagedEnabled(bool enabled) async {
    if (_managedEnabled == enabled) {
      return;
    }
    _managedEnabled = enabled;
    await _save();
    _notify();
    if (!enabled) {
      return;
    }
    await syncManagedProfile(apply: true);
  }

  Future<void> setOptions(ManagedOptions options) async {
    _options = options;
    await _save();
    _notify();
    await _syncIfManaged();
  }

  Future<void> _syncIfManaged() async {
    if (!_managedEnabled) {
      return;
    }
    try {
      await syncManagedProfile(apply: false);
    } catch (error) {
      commonPrint.log(
        'sync managed profile failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  /// 依据当前节点与选项重新生成「托管模式」配置。
  ///
  /// [apply] 为 true 时会把当前配置切换到「托管模式」并立即应用。
  Future<void> syncManagedProfile({bool apply = false}) async {
    if (_syncing) {
      return;
    }
    if (enabledNodes.isEmpty) {
      _lastSyncError = '没有启用的节点，无法生成托管配置';
      _notify();
      return;
    }
    _syncing = true;
    _lastSyncError = null;
    _notify();
    try {
      final config = buildManagedConfig(nodes: _nodes, options: _options);
      final content = yaml.encode(config);
      final container = globalState.container;
      final profiles = container.read(profilesProvider);
      var profile = _findManagedProfile(profiles);
      final isNew = profile == null;
      if (profile == null) {
        profile = Profile.normal(label: managedProfileLabel);
      }
      if (!isNew && await _isFileMatched(profile, content)) {
        _managedProfileId = profile.id;
        await _save();
        return;
      }
      final bytes = Uint8List.fromList(utf8.encode(content));
      final saved = await profile.saveFile(bytes);
      _managedProfileId = saved.id;
      await _save();
      final notifier = container.read(profilesActionProvider.notifier);
      if (isNew) {
        notifier.putProfile(saved);
      }
      if (apply) {
        final currentId = container.read(currentProfileIdProvider);
        if (currentId != saved.id) {
          container.read(currentProfileIdProvider.notifier).value = saved.id;
        }
      }
      notifier.setProfileAndAutoApply(saved);
    } catch (error) {
      _lastSyncError = error.toString();
      commonPrint.log(
        'sync managed profile failed: $error',
        logLevel: LogLevel.warning,
      );
      rethrow;
    } finally {
      _syncing = false;
      _notify();
    }
  }

  Future<bool> _isFileMatched(Profile profile, String content) async {
    try {
      final file = await profile.file;
      if (!await file.exists()) {
        return false;
      }
      final old = await file.readAsString();
      return old == content;
    } catch (_) {
      return false;
    }
  }

  Profile? _findManagedProfile(List<Profile> profiles) {
    final id = _managedProfileId;
    if (id != null) {
      for (final profile in profiles) {
        if (profile.id == id) {
          return profile;
        }
      }
    }
    for (final profile in profiles) {
      if (profile.realLabel == managedProfileLabel) {
        return profile;
      }
    }
    return null;
  }
}

final nodeManager = NodeManager();
