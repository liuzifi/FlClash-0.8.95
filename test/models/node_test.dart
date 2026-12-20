import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

Map<String, dynamic> _proxy({String type = 'ss', String server = '1.1.1.1'}) {
  return <String, dynamic>{
    'type': type,
    'server': server,
    'port': 443,
    'cipher': 'aes-128-gcm',
    'password': 'secret',
  };
}

void main() {
  group('NodeRole.parse', () {
    test('parses landing role', () {
      expect(NodeRole.parse('landing'), NodeRole.landing);
    });

    test('falls back to regular for unknown values', () {
      expect(NodeRole.parse('regular'), NodeRole.regular);
      expect(NodeRole.parse(null), NodeRole.regular);
      expect(NodeRole.parse(1), NodeRole.regular);
    });
  });

  group('ProxyNode.create', () {
    test('keeps front only for landing nodes', () {
      final regular = ProxyNode.create(
        name: 'regular',
        proxy: _proxy(),
        front: ' front-a ',
      );
      expect(regular.role, NodeRole.regular);
      expect(regular.front, '');
      expect(regular.isLanding, isFalse);

      final landing = ProxyNode.create(
        name: 'landing',
        proxy: _proxy(),
        role: NodeRole.landing,
        front: ' front-a ',
      );
      expect(landing.role, NodeRole.landing);
      expect(landing.front, 'front-a');
      expect(landing.isLanding, isTrue);
    });
  });

  group('ProxyNode.fromProxyMap', () {
    test('strips name and dialer-proxy from proxy payload', () {
      final node = ProxyNode.fromProxyMap(<String, dynamic>{
        ..._proxy(),
        'name': 'HK-01',
        'dialer-proxy': '前置-A',
      });
      expect(node.name, 'HK-01');
      expect(node.proxy.containsKey('name'), isFalse);
      expect(node.proxy.containsKey('dialer-proxy'), isFalse);
      expect(node.role, NodeRole.landing);
      expect(node.front, '前置-A');
    });

    test('keeps regular role when no dialer-proxy exists', () {
      final node = ProxyNode.fromProxyMap(<String, dynamic>{
        ..._proxy(),
        'name': 'HK-02',
      });
      expect(node.role, NodeRole.regular);
      expect(node.front, '');
    });

    test('uses explicit front when provided', () {
      final node = ProxyNode.fromProxyMap(
        <String, dynamic>{..._proxy(), 'name': '落地'},
        role: NodeRole.landing,
        front: ' 前置-B ',
      );
      expect(node.role, NodeRole.landing);
      expect(node.front, '前置-B');
    });

    test('ignores front for regular role', () {
      final node = ProxyNode.fromProxyMap(
        <String, dynamic>{..._proxy(), 'name': '常规'},
        front: '前置-B',
      );
      expect(node.role, NodeRole.regular);
      expect(node.front, '');
    });
  });

  group('ProxyNode.toProxyMap', () {
    test('injects dialer-proxy for landing nodes with front', () {
      final node = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
        front: '前置-A',
      );
      final map = node.toProxyMap();
      expect(map['name'], '落地');
      expect(map['dialer-proxy'], '前置-A');
    });

    test('does not inject dialer-proxy for direct landing nodes', () {
      final node = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
      );
      final map = node.toProxyMap();
      expect(map.containsKey('dialer-proxy'), isFalse);
    });

    test('never injects dialer-proxy for regular nodes', () {
      final node = ProxyNode.create(
        name: '常规',
        proxy: _proxy(),
        front: '前置-A',
      );
      expect(node.toProxyMap().containsKey('dialer-proxy'), isFalse);
    });
  });

  group('ProxyNode json', () {
    test('round trips role and front', () {
      final node = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        enabled: false,
        role: NodeRole.landing,
        front: '前置-A',
      );
      final restored = ProxyNode.fromJson(node.toJson());
      expect(restored.id, node.id);
      expect(restored.name, '落地');
      expect(restored.enabled, isFalse);
      expect(restored.role, NodeRole.landing);
      expect(restored.front, '前置-A');
      expect(restored.proxy, node.proxy);
    });

    test('treats legacy json without role as regular', () {
      final restored = ProxyNode.fromJson(<String, dynamic>{
        'id': 'legacy',
        'name': '旧节点',
        'proxy': _proxy(),
        'enabled': true,
      });
      expect(restored.role, NodeRole.regular);
      expect(restored.front, '');
    });

    test('defaults front to empty when landing json has no front', () {
      final restored = ProxyNode.fromJson(<String, dynamic>{
        'id': 'landing',
        'name': '落地',
        'proxy': _proxy(),
        'role': 'landing',
      });
      expect(restored.role, NodeRole.landing);
      expect(restored.front, '');
    });
  });

  group('ProxyNode.copyWith', () {
    test('clears front when switching to regular', () {
      final landing = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
        front: '前置-A',
      );
      final regular = landing.copyWith(role: NodeRole.regular);
      expect(regular.role, NodeRole.regular);
      expect(regular.front, '');
    });

    test('sets and trims front when switching to landing', () {
      final regular = ProxyNode.create(name: '节点', proxy: _proxy());
      final landing = regular.copyWith(
        role: NodeRole.landing,
        front: ' 前置-B ',
      );
      expect(landing.role, NodeRole.landing);
      expect(landing.front, '前置-B');
    });

    test('keeps front when no role change happens', () {
      final landing = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
        front: '前置-A',
      );
      expect(landing.copyWith(enabled: false).front, '前置-A');
    });
  });

  group('ProxyNode.frontLabel', () {
    test('is empty for regular nodes', () {
      expect(ProxyNode.create(name: '常规', proxy: _proxy()).frontLabel, '');
    });

    test('describes direct landing nodes', () {
      final node = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
      );
      expect(node.frontLabel, '直连（未设置前置）');
    });

    test('describes chained landing nodes', () {
      final node = ProxyNode.create(
        name: '落地',
        proxy: _proxy(),
        role: NodeRole.landing,
        front: '前置-A',
      );
      expect(node.frontLabel, '前置：前置-A');
    });
  });
}
