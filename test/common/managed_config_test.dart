import 'package:fl_clash/common/managed_config.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

Map<String, dynamic> _proxy(String server) {
  return <String, dynamic>{
    'type': 'ss',
    'server': server,
    'port': 443,
    'cipher': 'aes-128-gcm',
    'password': 'secret',
  };
}

ProxyNode _regular(String name, {bool enabled = true}) {
  return ProxyNode.create(
    name: name,
    proxy: _proxy('$name.example.com'),
    enabled: enabled,
  );
}

ProxyNode _landing(String name, {String front = '', bool enabled = true}) {
  return ProxyNode.create(
    name: name,
    proxy: _proxy('$name.example.com'),
    enabled: enabled,
    role: NodeRole.landing,
    front: front,
  );
}

List<Map<String, dynamic>> _proxies(Map<String, dynamic> config) {
  return (config['proxies'] as List).cast<Map<String, dynamic>>();
}

Map<String, dynamic>? _group(Map<String, dynamic> config, String name) {
  final groups = (config['proxy-groups'] as List).cast<Map<String, dynamic>>();
  for (final group in groups) {
    if (group['name'] == name) {
      return group;
    }
  }
  return null;
}

List<String> _groupProxies(Map<String, dynamic> config, String name) {
  final group = _group(config, name);
  expect(group, isNotNull, reason: '策略组 $name 应存在');
  return (group!['proxies'] as List).cast<String>();
}

void main() {
  group('buildManagedConfig landing nodes', () {
    test('injects dialer-proxy and excludes landing from auto groups', () {
      final config = buildManagedConfig(
        nodes: [
          _regular('HK-01'),
          _landing('HK-落地', front: 'HK-01'),
        ],
        options: const ManagedOptions(),
      );

      final proxies = _proxies(config);
      expect(proxies, hasLength(2));
      final landingProxy = proxies.firstWhere(
        (proxy) => proxy['name'] == 'HK-落地',
      );
      expect(landingProxy['dialer-proxy'], 'HK-01');
      final regularProxy = proxies.firstWhere(
        (proxy) => proxy['name'] == 'HK-01',
      );
      expect(regularProxy.containsKey('dialer-proxy'), isFalse);

      expect(_groupProxies(config, managedAutoGroupName), <String>['HK-01']);
      expect(_groupProxies(config, '香港'), <String>['HK-01']);
      expect(
        _groupProxies(config, managedManualGroupName),
        <String>['HK-01', 'HK-落地'],
      );
    });

    test('keeps direct landing nodes without dialer-proxy', () {
      final config = buildManagedConfig(
        nodes: [
          _regular('JP-01'),
          _landing('JP-落地'),
        ],
        options: const ManagedOptions(),
      );

      final landingProxy = _proxies(
        config,
      ).firstWhere((proxy) => proxy['name'] == 'JP-落地');
      expect(landingProxy.containsKey('dialer-proxy'), isFalse);
      expect(_groupProxies(config, managedAutoGroupName), <String>['JP-01']);
      expect(
        _groupProxies(config, managedManualGroupName),
        <String>['JP-01', 'JP-落地'],
      );
    });

    test('default group still exposes landing nodes via manual group', () {
      final config = buildManagedConfig(
        nodes: [
          _regular('HK-01'),
          _landing('HK-落地', front: 'HK-01'),
        ],
        options: const ManagedOptions(),
      );
      final defaultGroup = _group(config, managedDefaultGroupName);
      expect(defaultGroup, isNotNull);
      expect(
        (defaultGroup!['proxies'] as List).cast<String>(),
        containsAll(<String>[
          managedAutoGroupName,
          managedManualGroupName,
          '香港',
          managedDirectGroupName,
          'DIRECT',
        ]),
      );
    });
  });

  group('buildManagedConfig validation', () {
    test('throws when front proxy does not exist', () {
      expect(
        () => buildManagedConfig(
          nodes: [_landing('落地', front: '不存在')],
          options: const ManagedOptions(),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('不存在或未启用'),
          ),
        ),
      );
    });

    test('throws when front proxy is disabled', () {
      expect(
        () => buildManagedConfig(
          nodes: [
            _regular('HK-01', enabled: false),
            _landing('落地', front: 'HK-01'),
          ],
          options: const ManagedOptions(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('throws when front proxy is another landing node', () {
      expect(
        () => buildManagedConfig(
          nodes: [
            _landing('前置落地', front: ''),
            _landing('目标落地', front: '前置落地'),
          ],
          options: const ManagedOptions(),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('不能是落地节点'),
          ),
        ),
      );
    });

    test('ignores disabled landing nodes during validation', () {
      final config = buildManagedConfig(
        nodes: [
          _regular('HK-01'),
          _landing('落地', front: '不存在', enabled: false),
        ],
        options: const ManagedOptions(),
      );
      expect(_proxies(config), hasLength(1));
    });
  });

  group('buildManagedConfig options', () {
    test('omits disabled groups and keeps rules targeting default group', () {
      final config = buildManagedConfig(
        nodes: [_regular('HK-01')],
        options: const ManagedOptions(
          autoGroup: false,
          manualGroup: false,
          directGroup: false,
          regionGroups: false,
        ),
      );
      expect(_group(config, managedAutoGroupName), isNull);
      expect(_group(config, managedManualGroupName), isNull);
      expect(_group(config, managedDirectGroupName), isNull);
      expect(_group(config, '香港'), isNull);
      expect(
        _groupProxies(config, managedDefaultGroupName),
        <String>['DIRECT'],
      );
      final rules = (config['rules'] as List).cast<String>();
      expect(rules.last, 'MATCH,$managedDefaultGroupName');
    });
  });
}
