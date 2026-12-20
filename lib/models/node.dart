import 'dart:math';

/// 节点用途。
///
/// - [regular]：常规节点，直接连接目标服务器，参与自动选择与地区分组。
/// - [landing]：落地节点，通过前置代理（[ProxyNode.front]）中转后访问目标，
///   对应 Mihomo 的 `dialer-proxy`，不参与自动选择与地区分组。
enum NodeRole {
  regular,
  landing;

  String get label {
    switch (this) {
      case NodeRole.regular:
        return '常规节点';
      case NodeRole.landing:
        return '落地节点';
    }
  }

  String get description {
    switch (this) {
      case NodeRole.regular:
        return '直接连接目标服务器，可参与自动选择与地区分组';
      case NodeRole.landing:
        return '通过前置代理中转后访问目标，适合链式代理场景';
    }
  }

  static NodeRole parse(Object? value) {
    switch (value?.toString()) {
      case 'landing':
        return NodeRole.landing;
      default:
        return NodeRole.regular;
    }
  }
}

/// 单个节点的持久化模型。
///
/// [proxy] 保存的是 Mihomo 配置中的代理条目（不含 `name`），
/// 渲染为配置时再通过 [toProxyMap] 补回节点名。
class ProxyNode {
  final String id;
  final String name;
  final Map<String, dynamic> proxy;
  final bool enabled;

  /// 节点用途，决定是否注入 `dialer-proxy` 以及参与哪些策略组。
  final NodeRole role;

  /// 前置代理名称，仅 [NodeRole.landing] 生效；为空表示直连。
  final String front;

  const ProxyNode({
    required this.id,
    required this.name,
    required this.proxy,
    this.enabled = true,
    this.role = NodeRole.regular,
    this.front = '',
  });

  factory ProxyNode.create({
    required String name,
    required Map<String, dynamic> proxy,
    bool enabled = true,
    NodeRole role = NodeRole.regular,
    String front = '',
  }) {
    return ProxyNode(
      id: generateNodeId(),
      name: name,
      proxy: proxy,
      enabled: enabled,
      role: role,
      front: role == NodeRole.landing ? front.trim() : '',
    );
  }

  factory ProxyNode.fromProxyMap(
    Map<String, dynamic> map, {
    String? id,
    bool enabled = true,
    NodeRole role = NodeRole.regular,
    String front = '',
  }) {
    final proxy = Map<String, dynamic>.from(map);
    final name = proxy.remove('name')?.toString() ?? '';
    final dialer = proxy.remove('dialer-proxy')?.toString() ?? '';
    final resolvedRole =
        role == NodeRole.regular && dialer.isNotEmpty ? NodeRole.landing : role;
    final resolvedFront =
        front.trim().isNotEmpty ? front.trim() : dialer.trim();
    return ProxyNode(
      id: id ?? generateNodeId(),
      name: name,
      proxy: proxy,
      enabled: enabled,
      role: resolvedRole,
      front: resolvedRole == NodeRole.landing ? resolvedFront : '',
    );
  }

  factory ProxyNode.fromJson(Map<String, dynamic> json) {
    final role = NodeRole.parse(json['role']);
    return ProxyNode(
      id: json['id']?.toString() ?? generateNodeId(),
      name: json['name']?.toString() ?? '',
      proxy: Map<String, dynamic>.from(
        (json['proxy'] as Map?) ?? const <String, dynamic>{},
      ),
      enabled: json['enabled'] as bool? ?? true,
      role: role,
      front: role == NodeRole.landing
          ? (json['front']?.toString() ?? '').trim()
          : '',
    );
  }

  String get type => proxy['type']?.toString() ?? '';

  String get typeLabel {
    switch (type) {
      case 'ss':
        return 'Shadowsocks';
      case 'ssr':
        return 'ShadowsocksR';
      case 'vmess':
        return 'VMess';
      case 'vless':
        return 'VLESS';
      case 'trojan':
        return 'Trojan';
      case 'hysteria':
        return 'Hysteria';
      case 'hysteria2':
        return 'Hysteria2';
      case 'tuic':
        return 'TUIC';
      case 'anytls':
        return 'AnyTLS';
      case 'socks5':
        return 'SOCKS5';
      case 'http':
        return 'HTTP';
      default:
        return type.isEmpty ? '未知' : type.toUpperCase();
    }
  }

  String get server => proxy['server']?.toString() ?? '';

  int get port {
    final value = proxy['port'];
    if (value is int) {
      return value;
    }
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String get serverLabel {
    if (server.isEmpty) {
      return typeLabel;
    }
    return '$typeLabel · $server:$port';
  }

  bool get isLanding => role == NodeRole.landing;

  /// 落地节点且已配置前置代理时才显示链式信息。
  String get frontLabel {
    if (!isLanding) {
      return '';
    }
    return front.isEmpty ? '直连（未设置前置）' : '前置：$front';
  }

  /// 渲染为 Mihomo 代理条目。
  ///
  /// 落地节点会注入 `dialer-proxy`，由 Mihomo 通过前置代理建立连接。
  Map<String, dynamic> toProxyMap() {
    final map = <String, dynamic>{...proxy, 'name': name};
    if (isLanding && front.isNotEmpty) {
      map['dialer-proxy'] = front;
    }
    return map;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'proxy': proxy,
      'enabled': enabled,
      'role': role.name,
      'front': front,
    };
  }

  ProxyNode copyWith({
    String? name,
    Map<String, dynamic>? proxy,
    bool? enabled,
    NodeRole? role,
    String? front,
  }) {
    final nextRole = role ?? this.role;
    final nextFront = (front ?? this.front).trim();
    return ProxyNode(
      id: id,
      name: name ?? this.name,
      proxy: proxy ?? this.proxy,
      enabled: enabled ?? this.enabled,
      role: nextRole,
      front: nextRole == NodeRole.landing ? nextFront : '',
    );
  }

  static final Random _random = Random();

  static String generateNodeId() {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final salt = _random.nextInt(0xFFFFFF);
    return '$timestamp${salt.toRadixString(16).padLeft(6, '0')}';
  }
}

/// 托管模式选项。持久化在 `nodes.json` 中。
class ManagedOptions {
  final bool autoGroup;
  final bool manualGroup;
  final bool directGroup;
  final bool regionGroups;
  final bool ruleRouting;
  final Map<String, bool> rules;

  const ManagedOptions({
    this.autoGroup = true,
    this.manualGroup = true,
    this.directGroup = true,
    this.regionGroups = true,
    this.ruleRouting = true,
    this.rules = const <String, bool>{},
  });

  factory ManagedOptions.fromJson(Map<String, dynamic> json) {
    final rawRules = (json['rules'] as Map?) ?? const <String, dynamic>{};
    return ManagedOptions(
      autoGroup: json['autoGroup'] as bool? ?? true,
      manualGroup: json['manualGroup'] as bool? ?? true,
      directGroup: json['directGroup'] as bool? ?? true,
      regionGroups: json['regionGroups'] as bool? ?? true,
      ruleRouting: json['ruleRouting'] as bool? ?? true,
      rules: <String, bool>{
        for (final entry in rawRules.entries)
          entry.key.toString(): entry.value as bool? ?? true,
      },
    );
  }

  bool isRuleEnabled(String key) => rules[key] ?? true;

  ManagedOptions copyWith({
    bool? autoGroup,
    bool? manualGroup,
    bool? directGroup,
    bool? regionGroups,
    bool? ruleRouting,
    Map<String, bool>? rules,
  }) {
    return ManagedOptions(
      autoGroup: autoGroup ?? this.autoGroup,
      manualGroup: manualGroup ?? this.manualGroup,
      directGroup: directGroup ?? this.directGroup,
      regionGroups: regionGroups ?? this.regionGroups,
      ruleRouting: ruleRouting ?? this.ruleRouting,
      rules: rules ?? this.rules,
    );
  }

  ManagedOptions withRule(String key, bool enabled) {
    return copyWith(rules: <String, bool>{...rules, key: enabled});
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'autoGroup': autoGroup,
      'manualGroup': manualGroup,
      'directGroup': directGroup,
      'regionGroups': regionGroups,
      'ruleRouting': ruleRouting,
      'rules': rules,
    };
  }
}
