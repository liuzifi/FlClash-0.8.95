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
  group('computeCurrentNodeName', () {
    test('returns empty string when no groups exist', () {
      expect(
        computeCurrentNodeName(
          groups: [],
          selectedMap: {},
          mode: Mode.rule,
        ),
        '',
      );
    });

    test('resolves the default managed group chain in rule mode', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: [managedManualGroupName, 'DIRECT'],
        ),
        _selector(
          managedManualGroupName,
          proxies: ['HK-01', 'HK-02'],
        ),
      ];
      expect(
        computeCurrentNodeName(
          groups: groups,
          selectedMap: {
            managedDefaultGroupName: managedManualGroupName,
            managedManualGroupName: 'HK-02',
          },
          mode: Mode.rule,
        ),
        'HK-02',
      );
    });

    test('resolves the GLOBAL group in global mode', () {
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
      expect(
        computeCurrentNodeName(
          groups: groups,
          selectedMap: {'GLOBAL': 'JP-01'},
          mode: Mode.global,
        ),
        'JP-01',
      );
    });

    test('falls back to the first visible selector group', () {
      final groups = [
        _selector(
          '隐藏组',
          proxies: ['HK-01'],
          hidden: true,
        ),
        _selector(
          '节点选择',
          proxies: ['JP-01'],
        ),
      ];
      expect(
        computeCurrentNodeName(
          groups: groups,
          selectedMap: {'节点选择': 'JP-01'},
          mode: Mode.rule,
        ),
        'JP-01',
      );
    });

    test('returns empty string when the selected target is built-in', () {
      final groups = [
        _selector(
          managedDefaultGroupName,
          proxies: ['DIRECT'],
        ),
      ];
      expect(
        computeCurrentNodeName(
          groups: groups,
          selectedMap: {managedDefaultGroupName: 'DIRECT'},
          mode: Mode.rule,
        ),
        '',
      );
    });

    test('prefers realNow of computed groups over selectedMap', () {
      final groups = [
        Group(
          name: managedDefaultGroupName,
          type: GroupType.Selector,
          all: [Proxy(name: managedAutoGroupName, type: 'url-test')],
        ),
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
        computeCurrentNodeName(
          groups: groups,
          selectedMap: {
            managedDefaultGroupName: managedAutoGroupName,
            managedAutoGroupName: 'HK-02',
          },
          mode: Mode.rule,
        ),
        'HK-01',
      );
    });
  });
}
