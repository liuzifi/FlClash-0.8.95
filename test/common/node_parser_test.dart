import 'package:fl_clash/common/node_parser.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

const String _chainYaml = '''
proxies:
  - name: 前置
    type: ss
    server: 1.1.1.1
    port: 443
    cipher: aes-128-gcm
    password: secret
  - name: 落地
    type: ss
    server: 2.2.2.2
    port: 443
    cipher: aes-128-gcm
    password: secret
    dialer-proxy: 前置
''';

void main() {
  group('parseNodes yaml', () {
    test('derives landing role and front from dialer-proxy', () {
      final result = parseNodes(_chainYaml);
      expect(result.errors, isEmpty);
      expect(result.nodes, hasLength(2));

      final regular = result.nodes[0];
      expect(regular.name, '前置');
      expect(regular.role, NodeRole.regular);
      expect(regular.front, '');

      final landing = result.nodes[1];
      expect(landing.name, '落地');
      expect(landing.role, NodeRole.landing);
      expect(landing.front, '前置');
    });

    test('remaps front when node names are renamed', () {
      final result = parseNodes(
        _chainYaml,
        reservedNames: <String>{'前置'},
      );
      expect(result.errors, isEmpty);
      expect(result.nodes, hasLength(2));

      final regular = result.nodes[0];
      expect(regular.name, '前置 2');
      expect(regular.role, NodeRole.regular);

      final landing = result.nodes[1];
      expect(landing.name, '落地');
      expect(landing.role, NodeRole.landing);
      expect(landing.front, '前置 2');
    });
  });
}
