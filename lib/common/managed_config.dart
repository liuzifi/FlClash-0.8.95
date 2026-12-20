import 'package:fl_clash/models/models.dart';

/// 托管模式生成的配置文件名（同时作为配置标签）。
const String managedProfileLabel = '托管模式';

const String managedDefaultGroupName = '默认代理';
const String managedAutoGroupName = '自动选择';
const String managedManualGroupName = '手动选择';
const String managedDirectGroupName = '直连';

const String managedTestUrl = 'https://www.gstatic.com/generate_204';
const int managedTestInterval = 300;
const int managedTestTolerance = 50;

/// 生成配置时不允许被节点占用的名称，避免与策略组 / 内置策略冲突。
const Set<String> managedReservedNames = <String>{
  managedDefaultGroupName,
  managedAutoGroupName,
  managedManualGroupName,
  managedDirectGroupName,
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
};

/// 地区分组定义，关键词匹配节点名与服务地址。
class ManagedRegion {
  final String label;
  final List<String> keywords;

  const ManagedRegion(this.label, this.keywords);
}

const List<ManagedRegion> managedRegions = <ManagedRegion>[
  ManagedRegion('香港', ['香港', 'hk', 'hongkong', 'hong kong']),
  ManagedRegion('台湾', ['台湾', '台灣', 'tw', 'taiwan']),
  ManagedRegion('日本', ['日本', 'jp', 'japan', '东京', '大阪']),
  ManagedRegion('新加坡', ['新加坡', '狮城', 'sg', 'singapore']),
  ManagedRegion('美国', ['美国', 'us', 'usa', 'united states', '洛杉矶', '硅谷']),
  ManagedRegion('韩国', ['韩国', '韓國', 'kr', 'korea', '首尔']),
  ManagedRegion('英国', ['英国', 'uk', 'gb', 'united kingdom', 'london']),
  ManagedRegion('德国', ['德国', 'de', 'germany', 'frankfurt']),
  ManagedRegion('法国', ['法国', 'fr', 'france', 'paris']),
  ManagedRegion('加拿大', ['加拿大', 'ca', 'canada']),
  ManagedRegion('澳大利亚', ['澳大利亚', 'au', 'australia', 'sydney']),
  ManagedRegion('荷兰', ['荷兰', 'nl', 'netherlands', 'amsterdam']),
  ManagedRegion('俄罗斯', ['俄罗斯', 'ru', 'russia', 'moscow']),
  ManagedRegion('印度', ['印度', 'in', 'india', 'mumbai']),
  ManagedRegion('土耳其', ['土耳其', 'tr', 'turkey', 'istanbul']),
  ManagedRegion('巴西', ['巴西', 'br', 'brazil']),
  ManagedRegion('泰国', ['泰国', 'th', 'thailand', 'bangkok']),
  ManagedRegion('越南', ['越南', 'vn', 'vietnam']),
  ManagedRegion('马来西亚', ['马来西亚', 'my', 'malaysia']),
  ManagedRegion('菲律宾', ['菲律宾', 'ph', 'philippines']),
  ManagedRegion('印尼', ['印尼', '印度尼西亚', 'id', 'indonesia']),
  ManagedRegion('澳门', ['澳门', '澳門', 'mo', 'macao', 'macau']),
  ManagedRegion('其他', ['其他', 'other']),
];

/// 规则集定义，`tags` 为 Mihomo 内置 GEOSITE 名称。
class ManagedRuleSet {
  final String key;
  final String label;
  final List<String> tags;
  final bool direct;

  const ManagedRuleSet({
    required this.key,
    required this.label,
    required this.tags,
    this.direct = false,
  });
}

const List<ManagedRuleSet> managedRuleSets = <ManagedRuleSet>[
  ManagedRuleSet(
    key: 'ai',
    label: 'AI 服务',
    tags: ['openai', 'anthropic', 'gemini', 'claude'],
  ),
  ManagedRuleSet(key: 'youtube', label: 'YouTube', tags: ['youtube']),
  ManagedRuleSet(key: 'google', label: 'Google', tags: ['google']),
  ManagedRuleSet(key: 'telegram', label: 'Telegram', tags: ['telegram']),
  ManagedRuleSet(key: 'github', label: 'GitHub', tags: ['github']),
  ManagedRuleSet(
    key: 'microsoft',
    label: '微软 / OneDrive',
    tags: ['microsoft', 'onedrive'],
  ),
  ManagedRuleSet(key: 'apple', label: 'Apple', tags: ['apple']),
  ManagedRuleSet(key: 'steam', label: 'Steam', tags: ['steam']),
  ManagedRuleSet(key: 'tiktok', label: 'TikTok', tags: ['tiktok']),
  ManagedRuleSet(
    key: 'meta',
    label: 'Meta / 社交',
    tags: ['facebook', 'instagram', 'twitter'],
  ),
  ManagedRuleSet(key: 'netflix', label: 'Netflix', tags: ['netflix']),
  ManagedRuleSet(key: 'spotify', label: 'Spotify', tags: ['spotify']),
  ManagedRuleSet(key: 'paypal', label: 'PayPal', tags: ['paypal']),
  ManagedRuleSet(key: 'discord', label: 'Discord', tags: ['discord']),
  ManagedRuleSet(key: 'reddit', label: 'Reddit', tags: ['reddit']),
  ManagedRuleSet(key: 'pinterest', label: 'Pinterest', tags: ['pinterest']),
  ManagedRuleSet(key: 'twitch', label: 'Twitch', tags: ['twitch']),
  ManagedRuleSet(key: 'bilibili', label: '哔哩哔哩', tags: ['bilibili']),
  ManagedRuleSet(key: 'gfw', label: '被墙站点', tags: ['gfw']),
  ManagedRuleSet(key: 'cn', label: '国内直连', tags: ['cn'], direct: true),
];

final RegExp _regionTokenSplitter = RegExp(r'[^a-z0-9\u4e00-\u9fa5]+');

bool _isShortCode(String keyword) {
  return keyword.length <= 3 && RegExp(r'^[a-z0-9]+$').hasMatch(keyword);
}

bool _matchRegion(ProxyNode node, ManagedRegion region) {
  final source = '${node.name} ${node.server}'.toLowerCase();
  final tokens = source
      .split(_regionTokenSplitter)
      .where((token) => token.isNotEmpty)
      .toSet();
  final compact = source.replaceAll(_regionTokenSplitter, '');
  for (final keyword in region.keywords) {
    final value = keyword.toLowerCase();
    if (_isShortCode(value)) {
      if (tokens.contains(value)) {
        return true;
      }
      continue;
    }
    if (source.contains(value) || compact.contains(value)) {
      return true;
    }
  }
  return false;
}

/// 校验落地节点的前置代理，返回可用的前置代理名称集合。
///
/// 规则：前置代理必须是已启用、且为常规节点的其他节点；
/// 落地节点不配置前置（空字符串）时按直连处理。
void _validateLandingFronts(List<ProxyNode> enabledNodes) {
  final byName = <String, ProxyNode>{
    for (final node in enabledNodes) node.name: node,
  };
  for (final node in enabledNodes) {
    if (!node.isLanding || node.front.isEmpty) {
      continue;
    }
    final front = byName[node.front];
    if (front == null) {
      throw StateError('落地节点「${node.name}」的前置代理「${node.front}」不存在或未启用');
    }
    if (front.isLanding) {
      throw StateError('落地节点「${node.name}」的前置代理「${node.front}」不能是落地节点');
    }
  }
}

/// 根据节点列表与托管选项生成完整的 Mihomo 配置。
///
/// 生成结果包含 `proxies` / `proxy-groups` / `rules` 三部分，
/// 其余配置项（DNS、TUN 等）由 FlClash 的覆盖配置负责。
///
/// 落地节点会注入 `dialer-proxy`，只进入手动选择组与默认代理组，
/// 不参与自动选择与地区分组（避免链式节点被当作出口直接测速）。
Map<String, dynamic> buildManagedConfig({
  required List<ProxyNode> nodes,
  required ManagedOptions options,
}) {
  final enabledNodes = nodes.where((node) => node.enabled).toList();
  _validateLandingFronts(enabledNodes);
  final regularNodes =
      enabledNodes.where((node) => !node.isLanding).toList();
  final regularNames = regularNodes.map((node) => node.name).toList();
  final allNames = enabledNodes.map((node) => node.name).toList();
  final proxies = enabledNodes.map((node) => node.toProxyMap()).toList();

  final groups = <Map<String, dynamic>>[];
  final regionGroupNames = <String>[];

  if (options.regionGroups) {
    for (final region in managedRegions) {
      final names = regularNodes
          .where((node) => _matchRegion(node, region))
          .map((node) => node.name)
          .toList();
      if (names.isEmpty) {
        continue;
      }
      groups.add(<String, dynamic>{
        'name': region.label,
        'type': 'url-test',
        'proxies': names,
        'url': managedTestUrl,
        'interval': managedTestInterval,
        'tolerance': managedTestTolerance,
      });
      regionGroupNames.add(region.label);
    }
  }

  if (options.autoGroup) {
    groups.add(<String, dynamic>{
      'name': managedAutoGroupName,
      'type': 'url-test',
      'proxies': regularNames,
      'url': managedTestUrl,
      'interval': managedTestInterval,
      'tolerance': managedTestTolerance,
    });
  }

  if (options.manualGroup) {
    groups.add(<String, dynamic>{
      'name': managedManualGroupName,
      'type': 'select',
      'proxies': allNames,
    });
  }

  if (options.directGroup) {
    groups.add(<String, dynamic>{
      'name': managedDirectGroupName,
      'type': 'select',
      'proxies': <String>['DIRECT'],
    });
  }

  final defaultProxies = <String>[
    if (options.autoGroup) managedAutoGroupName,
    if (options.manualGroup) managedManualGroupName,
    ...regionGroupNames,
    if (options.directGroup) managedDirectGroupName,
    'DIRECT',
  ];

  groups.insert(0, <String, dynamic>{
    'name': managedDefaultGroupName,
    'type': 'select',
    'proxies': defaultProxies,
  });

  final rules = <String>[];
  if (options.ruleRouting) {
    for (final ruleSet in managedRuleSets) {
      if (!options.isRuleEnabled(ruleSet.key)) {
        continue;
      }
      final target = ruleSet.direct ? 'DIRECT' : managedDefaultGroupName;
      for (final tag in ruleSet.tags) {
        rules.add('GEOSITE,$tag,$target');
      }
    }
    rules.add('GEOIP,CN,DIRECT,no-resolve');
  }
  rules.add('MATCH,$managedDefaultGroupName');

  return <String, dynamic>{
    'proxies': proxies,
    'proxy-groups': groups,
    'rules': rules,
  };
}
