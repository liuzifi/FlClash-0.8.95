import 'package:fl_clash/common/compute.dart';
import 'package:fl_clash/common/managed_config.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

Group _selector(
  String name, {
  required List<String> proxies,
  String? now,
  bool? hidden,
}) {
  return Group(
    name: name,
    type: GroupType.Selector,
    now: now,
    hidden: hidden,
    all: proxies.map((proxy) => Proxy(name: proxy, type: 'ss')).toList(),
  );
}

void main() {
  group('computeSwitchProxyPlan', () {
    test('returns null when no groups exist', () {
      expect(
        computeSwitchProxyPlan(
          groups: [],
          selectedMap: {},
          mode: Mode.rule,
        ),
        isNull,
      );
    });

    test('returns null when no selector group exists', () {
      final groups = [
        Group(
          name: managedAutoGroupName,
          type: GroupType.URLTest,
          now: 'HK-01',
          all: [
            Proxy(name: 'HK-01', type: 'ss'),
            Proxy(name: 'HK-02', type: 'ss'),
          ],
        ),
      ];
      expect(
        computeSwitchProxyPlan(
          groups: groups,
          selectedMap: {},
          mode: Mode.rule,
        ),
        isNull,
      );
    });

    test('cycles to next node inside manual group of managed profile', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: [managedManualGroupName, 'DIRECT'],
        ),
        _selector(
          managedManualGroupName,
          proxies: ['HK-01', 'HK-02', 'HK-03'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {
          managedDefaultGroupName: managedManualGroupName,
          managedManualGroupName: 'HK-02',
        },
        mode: Mode.rule,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'HK-03');
      expect(plan.steps.length, 1);
      expect(plan.steps.first.groupName, managedManualGroupName);
      expect(plan.steps.first.proxyName, 'HK-03');
    });

    test('wraps around and promotes default group to manual selection', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: [managedAutoGroupName, managedManualGroupName, 'DIRECT'],
        ),
        Group(
          name: managedAutoGroupName,
          type: GroupType.URLTest,
          now: 'HK-02',
          all: [
            Proxy(name: 'HK-01', type: 'ss'),
            Proxy(name: 'HK-02', type: 'ss'),
          ],
        ),
        _selector(
          managedManualGroupName,
          proxies: ['HK-01', 'HK-02'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {
          managedDefaultGroupName: managedAutoGroupName,
          managedAutoGroupName: 'HK-02',
          managedManualGroupName: 'HK-02',
        },
        mode: Mode.rule,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'HK-01');
      expect(plan.steps.map((step) => step.groupName).toList(), [
        managedManualGroupName,
        managedDefaultGroupName,
      ]);
      expect(plan.steps.first.proxyName, 'HK-01');
      expect(plan.steps.last.proxyName, managedManualGroupName);
    });

    test('returns null when manual group has only the current node', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: [managedAutoGroupName, managedManualGroupName],
        ),
        Group(
          name: managedAutoGroupName,
          type: GroupType.URLTest,
          now: 'HK-01',
          all: [Proxy(name: 'HK-01', type: 'ss')],
        ),
        _selector(
          managedManualGroupName,
          proxies: ['HK-01'],
        ),
      ];
      expect(
        computeSwitchProxyPlan(
          groups: groups,
          selectedMap: {
            managedDefaultGroupName: managedAutoGroupName,
            managedAutoGroupName: 'HK-01',
          },
          mode: Mode.rule,
        ),
        isNull,
      );
    });

    test('cycles real nodes and wraps around in generic selector', () {
      final groups = [
        _selector(
          '节点选择',
          proxies: ['HK-01', 'HK-02', 'DIRECT'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {'节点选择': 'HK-02'},
        mode: Mode.rule,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'HK-01');
      expect(plan.steps.single.groupName, '节点选择');
      expect(plan.steps.single.proxyName, 'HK-01');
    });

    test('starts from first node when selector currently points to a group', () {
      final groups = [
        _selector(
          '节点选择',
          proxies: ['地区组', 'HK-01', 'HK-02'],
        ),
        _selector(
          '地区组',
          proxies: ['HK-01', 'HK-02'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {'节点选择': '地区组'},
        mode: Mode.rule,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'HK-01');
      expect(plan.steps.single.proxyName, 'HK-01');
    });

    test('prefers GLOBAL selector in global mode', () {
      final groups = [
        _selector(
          'GLOBAL',
          proxies: ['HK-01', 'JP-01'],
        ),
        _selector(
          managedDefaultGroupName,
          proxies: ['HK-01'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {'GLOBAL': 'HK-01'},
        mode: Mode.global,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'JP-01');
      expect(plan.steps.single.groupName, 'GLOBAL');
    });

    test('prefers managed default group over first visible selector', () {
      final groups = [
        _selector(
          '节点选择',
          proxies: ['HK-01', 'HK-02'],
        ),
        _selector(
          managedDefaultGroupName,
          proxies: ['JP-01', 'JP-02'],
        ),
      ];
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: {
          '节点选择': 'HK-01',
          managedDefaultGroupName: 'JP-01',
        },
        mode: Mode.rule,
      );
      expect(plan, isNotNull);
      expect(plan!.proxyName, 'JP-02');
      expect(plan.steps.single.groupName, managedDefaultGroupName);
    });

    test('returns null when single candidate is already selected', () {
      final groups = [
        _selector(
          '节点选择',
          proxies: ['HK-01', 'DIRECT'],
        ),
      ];
      expect(
        computeSwitchProxyPlan(
          groups: groups,
          selectedMap: {'节点选择': 'HK-01'},
          mode: Mode.rule,
        ),
        isNull,
      );
    });

    test('returns null when selector has only built-in targets', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: ['DIRECT', 'REJECT'],
        ),
      ];
      expect(
        computeSwitchProxyPlan(
          groups: groups,
          selectedMap: {managedDefaultGroupName: 'DIRECT'},
          mode: Mode.rule,
        ),
        isNull,
      );
    });
  });
}
