import 'dart:convert';

import 'package:fl_clash/common/managed_config.dart';
import 'package:fl_clash/models/models.dart';
import 'package:yaml/yaml.dart';

/// 节点解析结果。[errors] 只包含脱敏后的错误描述，不会暴露链接内容。
class NodeParseResult {
  final List<ProxyNode> nodes;
  final List<String> errors;

  const NodeParseResult({this.nodes = const [], this.errors = const []});

  bool get isEmpty => nodes.isEmpty;
  int get count => nodes.length;
}

/// 解析节点文本，支持：
/// - Clash 配置片段（含 `proxies:` 的 YAML）
/// - 分享链接（ss / vmess / vless / trojan / hysteria / hysteria2 / tuic / anytls）
/// - 上述分享链接的 base64 订阅内容
///
/// [reservedNames] 用于避免新节点与已存在节点重名。
NodeParseResult parseNodes(
  String input, {
  Set<String> reservedNames = const <String>{},
}) {
  final errors = <String>[];
  final nodes = <ProxyNode>[];
  final usedNames = <String>{...reservedNames, ...managedReservedNames};
  final text = input.trim();
  if (text.isEmpty) {
    return NodeParseResult(errors: errors);
  }

  final yamlProxies = _tryParseYamlProxies(text);
  if (yamlProxies != null && yamlProxies.isNotEmpty) {
    final renames = <String, String>{};
    for (final map in yamlProxies) {
      final node = ProxyNode.fromProxyMap(map);
      final desired = node.name.isEmpty ? _fallbackName(node) : node.name;
      final uniqueName = makeUniqueNodeName(desired, usedNames);
      if (node.name.isNotEmpty) {
        renames[node.name] = uniqueName;
      }
      nodes.add(node.copyWith(name: uniqueName));
    }
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final mappedFront = renames[node.front];
      if (mappedFront != null && mappedFront != node.front) {
        nodes[i] = node.copyWith(front: mappedFront);
      }
    }
    return NodeParseResult(nodes: nodes, errors: errors);
  }

  var body = text;
  if (!body.contains('://')) {
    final decoded = _tryDecodeBase64(body);
    if (decoded != null && decoded.contains('://')) {
      body = decoded;
    }
  }

  final links = <String>[];
  for (final line in const LineSplitter().convert(body)) {
    final value = line.trim();
    if (value.isEmpty || value.startsWith('#')) {
      continue;
    }
    if (value.contains('://')) {
      links.add(value);
    }
  }

  for (final link in links) {
    final node = _parseLink(link, errors);
    if (node == null) {
      continue;
    }
    final desired = node.name.isEmpty ? _fallbackName(node) : node.name;
    nodes.add(node.copyWith(name: makeUniqueNodeName(desired, usedNames)));
  }

  return NodeParseResult(nodes: nodes, errors: errors);
}

/// 生成不重复的节点名。
String makeUniqueNodeName(String desired, Set<String> usedNames) {
  var base = desired.trim();
  if (base.isEmpty) {
    base = '节点';
  }
  var name = base;
  var index = 2;
  while (usedNames.contains(name)) {
    name = '$base $index';
    index++;
  }
  usedNames.add(name);
  return name;
}

String _fallbackName(ProxyNode node) {
  if (node.server.isEmpty) {
    return node.typeLabel;
  }
  return '${node.server}:${node.port}';
}

String? _tryDecodeBase64(String input) {
  var text = input.trim().replaceAll(RegExp(r'\s'), '');
  if (text.isEmpty) {
    return null;
  }
  text = text.replaceAll('-', '+').replaceAll('_', '/');
  final remainder = text.length % 4;
  if (remainder == 1) {
    return null;
  }
  if (remainder == 2) {
    text += '==';
  } else if (remainder == 3) {
    text += '=';
  }
  try {
    return utf8.decode(base64.decode(text), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

Map<String, String> _parseQuery(String? query) {
  final result = <String, String>{};
  if (query == null || query.isEmpty) {
    return result;
  }
  for (final part in query.split('&')) {
    if (part.isEmpty) {
      continue;
    }
    final index = part.indexOf('=');
    if (index < 0) {
      result[_safeDecode(part)] = '';
    } else {
      result[_safeDecode(part.substring(0, index))] = _safeDecode(
        part.substring(index + 1),
      );
    }
  }
  return result;
}

String _safeDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

String _nameFromUri(Uri uri) {
  final fragment = uri.fragment;
  if (fragment.isEmpty) {
    return '';
  }
  return _safeDecode(fragment);
}

String _hostPortName(Uri uri) {
  if (uri.host.isEmpty) {
    return '';
  }
  return '${uri.host}:${uri.port}';
}

/// 解析 `host:port` / `[ipv6]:port`，失败返回 null。
(String, int)? _splitHostPort(String value) {
  var text = value.trim();
  if (text.isEmpty) {
    return null;
  }
  if (text.startsWith('[')) {
    final end = text.indexOf(']');
    if (end < 0) {
      return null;
    }
    final host = text.substring(1, end);
    final rest = text.substring(end + 1);
    if (!rest.startsWith(':')) {
      return null;
    }
    final port = int.tryParse(rest.substring(1));
    if (port == null) {
      return null;
    }
    return (host, port);
  }
  final index = text.lastIndexOf(':');
  if (index <= 0) {
    return null;
  }
  final host = text.substring(0, index);
  final port = int.tryParse(text.substring(index + 1));
  if (port == null) {
    return null;
  }
  return (host, port);
}

Map<String, dynamic>? _toPlainMap(dynamic value) {
  if (value is! Map) {
    return null;
  }
  final result = <String, dynamic>{};
  value.forEach((key, item) {
    result[key.toString()] = _toPlainValue(item);
  });
  return result;
}

dynamic _toPlainValue(dynamic value) {
  if (value is Map) {
    return _toPlainMap(value);
  }
  if (value is List) {
    return value.map(_toPlainValue).toList();
  }
  return value;
}

List<Map<String, dynamic>>? _tryParseYamlProxies(String text) {
  if (!text.contains('proxies')) {
    return null;
  }
  dynamic doc;
  try {
    doc = loadYaml(text);
  } catch (_) {
    return null;
  }
  if (doc is! Map) {
    return null;
  }
  final proxies = doc['proxies'];
  if (proxies is! List) {
    return null;
  }
  final result = <Map<String, dynamic>>[];
  for (final item in proxies) {
    final map = _toPlainMap(item);
    if (map == null) {
      continue;
    }
    if (map['name'] == null || map['type'] == null || map['server'] == null) {
      continue;
    }
    result.add(map);
  }
  return result;
}

ProxyNode? _parseLink(String link, List<String> errors) {
  final lower = link.toLowerCase();
  try {
    if (lower.startsWith('ss://')) {
      return _parseShadowsocks(link, errors);
    }
    if (lower.startsWith('vmess://')) {
      return _parseVmess(link, errors);
    }
    if (lower.startsWith('vless://')) {
      return _parseVless(link, errors);
    }
    if (lower.startsWith('trojan://')) {
      return _parseTrojan(link, errors);
    }
    if (lower.startsWith('hysteria2://') || lower.startsWith('hy2://')) {
      return _parseHysteria2(link, errors);
    }
    if (lower.startsWith('hysteria://')) {
      return _parseHysteria(link, errors);
    }
    if (lower.startsWith('tuic://')) {
      return _parseTuic(link, errors);
    }
    if (lower.startsWith('anytls://')) {
      return _parseAnyTls(link, errors);
    }
    errors.add('暂不支持的链接类型：${_schemeOf(link)}');
  } catch (_) {
    errors.add('解析 ${_schemeOf(link)} 链接失败');
  }
  return null;
}

String _schemeOf(String link) {
  final index = link.indexOf('://');
  if (index <= 0) {
    return '未知';
  }
  return link.substring(0, index).toUpperCase();
}

ProxyNode? _parseShadowsocks(String link, List<String> errors) {
  var body = link.substring('ss://'.length);
  String name = '';
  final hashIndex = body.indexOf('#');
  if (hashIndex >= 0) {
    name = _safeDecode(body.substring(hashIndex + 1));
    body = body.substring(0, hashIndex);
  }
  String? query;
  final queryIndex = body.indexOf('?');
  if (queryIndex >= 0) {
    query = body.substring(queryIndex + 1);
    body = body.substring(0, queryIndex);
  }
  body = body.replaceAll(RegExp(r'/+$'), '');

  String userInfo;
  String hostPort;
  final atIndex = body.lastIndexOf('@');
  if (atIndex >= 0) {
    userInfo = body.substring(0, atIndex);
    hostPort = body.substring(atIndex + 1);
    final decoded = _tryDecodeBase64(userInfo);
    if (decoded != null && decoded.contains(':')) {
      userInfo = decoded;
    }
  } else {
    final decoded = _tryDecodeBase64(body);
    if (decoded == null) {
      errors.add('解析 SS 链接失败');
      return null;
    }
    final index = decoded.lastIndexOf('@');
    if (index < 0) {
      errors.add('解析 SS 链接失败');
      return null;
    }
    userInfo = decoded.substring(0, index);
    hostPort = decoded.substring(index + 1);
  }

  final colonIndex = userInfo.indexOf(':');
  if (colonIndex <= 0) {
    errors.add('解析 SS 链接失败');
    return null;
  }
  final method = userInfo.substring(0, colonIndex);
  final password = userInfo.substring(colonIndex + 1);
  final hostAndPort = _splitHostPort(hostPort);
  if (hostAndPort == null) {
    errors.add('解析 SS 链接失败');
    return null;
  }
  final (host, port) = hostAndPort;

  final proxy = <String, dynamic>{
    'type': 'ss',
    'server': host,
    'port': port,
    'cipher': method,
    'password': password,
    'udp': true,
  };
  if (query != null) {
    final params = _parseQuery(query);
    final plugin = params['plugin'];
    if (plugin != null && plugin.isNotEmpty) {
      _applySsPlugin(proxy, plugin);
    }
  }
  return ProxyNode.create(name: name, proxy: proxy);
}

void _applySsPlugin(Map<String, dynamic> proxy, String plugin) {
  final parts = plugin.split(';');
  final pluginName = parts.first.trim();
  final opts = <String, String>{};
  for (final part in parts.skip(1)) {
    final index = part.indexOf('=');
    if (index < 0) {
      final key = part.trim();
      if (key.isNotEmpty) {
        opts[key] = 'true';
      }
    } else {
      opts[part.substring(0, index).trim()] = part.substring(index + 1).trim();
    }
  }
  if (pluginName.startsWith('obfs')) {
    proxy['plugin'] = 'obfs';
    proxy['plugin-opts'] = <String, dynamic>{
      'mode': opts['obfs'] ?? 'http',
      if ((opts['obfs-host'] ?? '').isNotEmpty) 'host': opts['obfs-host'],
    };
    return;
  }
  if (pluginName.startsWith('v2ray-plugin')) {
    proxy['plugin'] = 'v2ray-plugin';
    proxy['plugin-opts'] = <String, dynamic>{
      'mode': opts['mode'] ?? 'websocket',
      if (opts.containsKey('tls')) 'tls': true,
      if ((opts['host'] ?? '').isNotEmpty) 'host': opts['host'],
      if ((opts['path'] ?? '').isNotEmpty) 'path': opts['path'],
    };
  }
}

void _applyTransport(
  Map<String, dynamic> proxy,
  String network, {
  String host = '',
  String path = '',
  String serviceName = '',
}) {
  final type = network.isEmpty ? 'tcp' : network;
  switch (type) {
    case 'ws':
      proxy['network'] = 'ws';
      final opts = <String, dynamic>{};
      if (path.isNotEmpty) {
        opts['path'] = path;
      }
      if (host.isNotEmpty) {
        opts['headers'] = <String, dynamic>{'Host': host};
      }
      if (opts.isNotEmpty) {
        proxy['ws-opts'] = opts;
      }
      break;
    case 'grpc':
      proxy['network'] = 'grpc';
      final value = serviceName.isNotEmpty ? serviceName : path;
      if (value.isNotEmpty) {
        proxy['grpc-opts'] = <String, dynamic>{'grpc-service-name': value};
      }
      break;
    case 'h2':
      proxy['network'] = 'h2';
      final opts = <String, dynamic>{};
      if (path.isNotEmpty) {
        opts['path'] = path;
      }
      if (host.isNotEmpty) {
        opts['host'] = host
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
      }
      if (opts.isNotEmpty) {
        proxy['h2-opts'] = opts;
      }
      break;
    case 'http':
      proxy['network'] = 'http';
      final opts = <String, dynamic>{};
      if (path.isNotEmpty) {
        opts['path'] = <String>[path];
      }
      if (host.isNotEmpty) {
        opts['headers'] = <String, dynamic>{'Host': <String>[host]};
      }
      if (opts.isNotEmpty) {
        proxy['http-opts'] = opts;
      }
      break;
    default:
      break;
  }
}

ProxyNode? _parseVmess(String link, List<String> errors) {
  final content = _tryDecodeBase64(link.substring('vmess://'.length));
  if (content == null) {
    errors.add('解析 VMess 链接失败');
    return null;
  }
  dynamic json;
  try {
    json = jsonDecode(content);
  } catch (_) {
    errors.add('解析 VMess 链接失败');
    return null;
  }
  if (json is! Map) {
    errors.add('解析 VMess 链接失败');
    return null;
  }
  final map = Map<String, dynamic>.from(json);
  final host = (map['add'] ?? '').toString().trim();
  final port = int.tryParse((map['port'] ?? '').toString()) ?? 0;
  final uuid = (map['id'] ?? '').toString().trim();
  if (host.isEmpty || port == 0 || uuid.isEmpty) {
    errors.add('解析 VMess 链接失败');
    return null;
  }
  final cipher = (map['scy'] ?? 'auto').toString().trim();
  final network = (map['net'] ?? 'tcp').toString().trim();
  final tls = (map['tls'] ?? '').toString().trim().toLowerCase();
  final proxy = <String, dynamic>{
    'type': 'vmess',
    'server': host,
    'port': port,
    'uuid': uuid,
    'alterId': int.tryParse((map['aid'] ?? '0').toString()) ?? 0,
    'cipher': cipher.isEmpty ? 'auto' : cipher,
    'udp': true,
  };
  if (tls == 'tls' || tls == 'reality' || tls == 'xtls') {
    proxy['tls'] = true;
    final sni = (map['sni'] ?? '').toString().trim();
    final hostHeader = (map['host'] ?? '').toString().trim();
    final servername = sni.isNotEmpty ? sni : hostHeader;
    if (servername.isNotEmpty) {
      proxy['servername'] = servername;
    }
    if ((map['fp'] ?? '').toString().trim().isNotEmpty) {
      proxy['client-fingerprint'] = (map['fp'] ?? '').toString().trim();
    }
  }
  _applyTransport(
    proxy,
    network,
    host: (map['host'] ?? '').toString().trim(),
    path: (map['path'] ?? '').toString().trim(),
    serviceName: (map['path'] ?? '').toString().trim(),
  );
  return ProxyNode.create(name: (map['ps'] ?? '').toString(), proxy: proxy);
}

ProxyNode? _parseVless(String link, List<String> errors) {
  final uri = Uri.tryParse(link);
  if (uri == null) {
    errors.add('解析 VLESS 链接失败');
    return null;
  }
  final uuid = _safeDecode(uri.userInfo).trim();
  if (uuid.isEmpty || uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 VLESS 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final proxy = <String, dynamic>{
    'type': 'vless',
    'server': uri.host,
    'port': uri.port,
    'uuid': uuid,
    'udp': true,
  };
  final flow = (params['flow'] ?? '').trim();
  if (flow.isNotEmpty) {
    proxy['flow'] = flow;
  }
  final security = (params['security'] ?? 'none').trim().toLowerCase();
  if (security == 'tls' || security == 'reality' || security == 'xtls') {
    proxy['tls'] = true;
    final sni = (params['sni'] ?? params['host'] ?? '').trim();
    if (sni.isNotEmpty) {
      proxy['servername'] = sni;
    }
    final fingerprint = (params['fp'] ?? '').trim();
    if (fingerprint.isNotEmpty) {
      proxy['client-fingerprint'] = fingerprint;
    }
    if (security == 'reality') {
      final publicKey = (params['pbk'] ?? '').trim();
      final shortId = (params['sid'] ?? '').trim();
      if (publicKey.isNotEmpty) {
        proxy['reality-opts'] = <String, dynamic>{
          'public-key': publicKey,
          if (shortId.isNotEmpty) 'short-id': shortId,
        };
      }
    }
    if (params['allowInsecure'] == '1' || params['insecure'] == '1') {
      proxy['skip-cert-verify'] = true;
    }
    final alpn = (params['alpn'] ?? '').trim();
    if (alpn.isNotEmpty) {
      proxy['alpn'] = alpn
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
  }
  _applyTransport(
    proxy,
    (params['type'] ?? 'tcp').trim(),
    host: (params['host'] ?? '').trim(),
    path: (params['path'] ?? '').trim(),
    serviceName: (params['serviceName'] ?? '').trim(),
  );
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}

ProxyNode? _parseTrojan(String link, List<String> errors) {
  final uri = Uri.tryParse(link);
  if (uri == null) {
    errors.add('解析 Trojan 链接失败');
    return null;
  }
  final password = _safeDecode(uri.userInfo).trim();
  if (password.isEmpty || uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 Trojan 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final proxy = <String, dynamic>{
    'type': 'trojan',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  final sni = (params['sni'] ?? params['peer'] ?? '').trim();
  if (sni.isNotEmpty) {
    proxy['sni'] = sni;
  }
  if (params['allowInsecure'] == '1' || params['insecure'] == '1') {
    proxy['skip-cert-verify'] = true;
  }
  final alpn = (params['alpn'] ?? '').trim();
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  _applyTransport(
    proxy,
    (params['type'] ?? 'tcp').trim(),
    host: (params['host'] ?? '').trim(),
    path: (params['path'] ?? '').trim(),
    serviceName: (params['serviceName'] ?? '').trim(),
  );
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}

ProxyNode? _parseHysteria2(String link, List<String> errors) {
  final normalized = link.toLowerCase().startsWith('hy2://')
      ? 'hysteria2://${link.substring('hy2://'.length)}'
      : link;
  final uri = Uri.tryParse(normalized);
  if (uri == null) {
    errors.add('解析 Hysteria2 链接失败');
    return null;
  }
  final password = _safeDecode(uri.userInfo).trim();
  if (uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 Hysteria2 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final proxy = <String, dynamic>{
    'type': 'hysteria2',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  final sni = (params['sni'] ?? params['peer'] ?? '').trim();
  if (sni.isNotEmpty) {
    proxy['sni'] = sni;
  }
  if (params['insecure'] == '1' ||
      params['allowInsecure'] == '1' ||
      params['insecure'] == 'true') {
    proxy['skip-cert-verify'] = true;
  }
  final obfs = (params['obfs'] ?? '').trim();
  if (obfs.isNotEmpty) {
    proxy['obfs'] = obfs;
    final obfsPassword = (params['obfs-password'] ?? params['obfs_password'] ?? '')
        .trim();
    if (obfsPassword.isNotEmpty) {
      proxy['obfs-password'] = obfsPassword;
    }
  }
  final alpn = (params['alpn'] ?? '').trim();
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final up = (params['up'] ?? '').trim();
  if (up.isNotEmpty) {
    proxy['up'] = up;
  }
  final down = (params['down'] ?? '').trim();
  if (down.isNotEmpty) {
    proxy['down'] = down;
  }
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}

ProxyNode? _parseHysteria(String link, List<String> errors) {
  final uri = Uri.tryParse(link);
  if (uri == null) {
    errors.add('解析 Hysteria 链接失败');
    return null;
  }
  if (uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 Hysteria 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final auth = (params['auth'] ?? _safeDecode(uri.userInfo)).trim();
  final proxy = <String, dynamic>{
    'type': 'hysteria',
    'server': uri.host,
    'port': uri.port,
    'auth-str': auth,
    'udp': true,
  };
  final sni = (params['peer'] ?? params['sni'] ?? '').trim();
  if (sni.isNotEmpty) {
    proxy['sni'] = sni;
  }
  if (params['insecure'] == '1' || params['insecure'] == 'true') {
    proxy['skip-cert-verify'] = true;
  }
  final protocol = (params['protocol'] ?? '').trim();
  if (protocol.isNotEmpty) {
    proxy['protocol'] = protocol;
  }
  final obfs = (params['obfs'] ?? '').trim();
  if (obfs.isNotEmpty) {
    proxy['obfs'] = obfs;
  }
  final upMbps = (params['upmbps'] ?? '').trim();
  if (upMbps.isNotEmpty) {
    proxy['up'] = '$upMbps Mbps';
  }
  final downMbps = (params['downmbps'] ?? '').trim();
  if (downMbps.isNotEmpty) {
    proxy['down'] = '$downMbps Mbps';
  }
  final alpn = (params['alpn'] ?? '').trim();
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}

ProxyNode? _parseTuic(String link, List<String> errors) {
  final uri = Uri.tryParse(link);
  if (uri == null) {
    errors.add('解析 TUIC 链接失败');
    return null;
  }
  final userInfo = _safeDecode(uri.userInfo);
  final index = userInfo.indexOf(':');
  if (index <= 0 || uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 TUIC 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final proxy = <String, dynamic>{
    'type': 'tuic',
    'server': uri.host,
    'port': uri.port,
    'uuid': userInfo.substring(0, index).trim(),
    'password': userInfo.substring(index + 1),
    'udp': true,
  };
  final sni = (params['sni'] ?? '').trim();
  if (sni.isNotEmpty) {
    proxy['sni'] = sni;
  }
  final alpn = (params['alpn'] ?? '').trim();
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final congestion = (params['congestion_control'] ?? params['congestion-controller'] ?? '')
      .trim();
  if (congestion.isNotEmpty) {
    proxy['congestion-controller'] = congestion;
  }
  final relayMode = (params['udp_relay_mode'] ?? params['udp-relay-mode'] ?? '')
      .trim();
  if (relayMode.isNotEmpty) {
    proxy['udp-relay-mode'] = relayMode;
  }
  if (params['allow_insecure'] == '1' ||
      params['allowInsecure'] == '1' ||
      params['insecure'] == '1') {
    proxy['skip-cert-verify'] = true;
  }
  if (params['disable_sni'] == '1' || params['disable-sni'] == '1') {
    proxy['disable-sni'] = true;
  }
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}

ProxyNode? _parseAnyTls(String link, List<String> errors) {
  final uri = Uri.tryParse(link);
  if (uri == null) {
    errors.add('解析 AnyTLS 链接失败');
    return null;
  }
  final password = _safeDecode(uri.userInfo).trim();
  if (password.isEmpty || uri.host.isEmpty || uri.port == 0) {
    errors.add('解析 AnyTLS 链接失败');
    return null;
  }
  final params = _parseQuery(uri.query);
  final proxy = <String, dynamic>{
    'type': 'anytls',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  final sni = (params['sni'] ?? params['peer'] ?? '').trim();
  if (sni.isNotEmpty) {
    proxy['sni'] = sni;
  }
  if (params['insecure'] == '1' ||
      params['allowInsecure'] == '1' ||
      params['insecure'] == 'true') {
    proxy['skip-cert-verify'] = true;
  }
  final alpn = (params['alpn'] ?? '').trim();
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return ProxyNode.create(name: _nameFromUri(uri), proxy: proxy);
}
