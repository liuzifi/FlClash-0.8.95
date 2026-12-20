import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

List<Group> computeSort({
  required List<Group> groups,
  required ProxiesSortType sortType,
  required DelayMap delayMap,
  required Map<String, String> selectedMap,
  required String defaultTestUrl,
}) {
  List<Proxy> sortOfDelay({
    required List<Group> groups,
    required List<Proxy> proxies,
    required DelayMap delayMap,
    required Map<String, String> selectedMap,
    required String testUrl,
  }) {
    return List.from(proxies)..sort((a, b) {
      final aDelayState = computeProxyDelayState(
        proxyName: a.name,
        testUrl: testUrl,
        groups: groups,
        selectedMap: selectedMap,
        delayMap: delayMap,
      );
      final bDelayState = computeProxyDelayState(
        proxyName: b.name,
        testUrl: testUrl,
        groups: groups,
        selectedMap: selectedMap,
        delayMap: delayMap,
      );
      return aDelayState.compareTo(bDelayState);
    });
  }

  List<Proxy> sortOfName(List<Proxy> proxies) {
    return List.of(proxies)..sort((a, b) => a.name.compareTo(b.name));
  }

  return groups.map((group) {
    final proxies = group.all;
    final newProxies = switch (sortType) {
      ProxiesSortType.none => proxies,
      ProxiesSortType.delay => sortOfDelay(
        groups: groups,
        proxies: proxies,
        delayMap: delayMap,
        selectedMap: selectedMap,
        testUrl: group.testUrl.takeFirstValid([defaultTestUrl]),
      ),
      ProxiesSortType.name => sortOfName(proxies),
    };
    return group.copyWith(all: newProxies);
  }).toList();
}

SelectedProxyState getRealSelectedProxyState(
  SelectedProxyState state, {
  required List<Group> groups,
  required Map<String, String> selectedMap,
}) {
  if (state.proxyName.isEmpty) return state;
  final index = groups.indexWhere((element) => element.name == state.proxyName);
  final newState = state.copyWith(group: true);
  if (index == -1) return newState;
  final group = groups[index];
  final currentSelectedName = group.getCurrentSelectedName(
    selectedMap[newState.proxyName] ?? '',
  );
  if (currentSelectedName.isEmpty) {
    return newState;
  }
  return getRealSelectedProxyState(
    newState.copyWith(proxyName: currentSelectedName, testUrl: group.testUrl),
    groups: groups,
    selectedMap: selectedMap,
  );
}

SelectedProxyState computeRealSelectedProxyState(
  String proxyName, {
  required List<Group> groups,
  required Map<String, String> selectedMap,
}) {
  return getRealSelectedProxyState(
    SelectedProxyState(proxyName: proxyName),
    groups: groups,
    selectedMap: selectedMap,
  );
}

const Set<String> _builtInProxyNames = <String>{
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
};

/// 解析当前实际生效的节点名称（用于通知栏标题）。
///
/// - 全局模式优先解析 `GLOBAL` 组；
/// - 其余模式优先解析托管默认组 [managedDefaultGroupName]，
///   不存在时回退到第一个可见的策略组。
/// 选中的是内置目标（DIRECT 等）或无法解析时返回空字符串。
String computeCurrentNodeName({
  required List<Group> groups,
  required Map<String, String> selectedMap,
  required Mode mode,
}) {
  if (groups.isEmpty) {
    return '';
  }
  Group? target;
  if (mode == Mode.global) {
    target = _findGroup(groups, 'GLOBAL');
  }
  target ??= _findGroup(groups, managedDefaultGroupName);
  if (target == null) {
    for (final group in groups) {
      if (!group.hidden && group.type == GroupType.Selector) {
        target = group;
        break;
      }
    }
  }
  if (target == null) {
    for (final group in groups) {
      if (!group.hidden && group.name != 'GLOBAL') {
        target = group;
        break;
      }
    }
  }
  if (target == null) {
    return '';
  }
  final state = computeRealSelectedProxyState(
    target.name,
    groups: groups,
    selectedMap: selectedMap,
  );
  final name = state.proxyName;
  if (name.isEmpty || _builtInProxyNames.contains(name)) {
    return '';
  }
  return name;
}

class ProxySwitchStep {
  final String groupName;
  final String proxyName;

  const ProxySwitchStep({
    required this.groupName,
    required this.proxyName,
  });
}

class ProxySwitchPlan {
  final List<ProxySwitchStep> steps;
  final String proxyName;

  const ProxySwitchPlan({
    required this.steps,
    required this.proxyName,
  });
}

/// 计算"切换到下一个可用节点"的操作计划。
///
/// - 全局模式优先使用 `GLOBAL` 策略组；
/// - 其余模式优先使用托管默认组 [managedDefaultGroupName]，
///   不存在时回退到第一个可见的 Selector 策略组；
/// - 托管模式下若默认组包含手动选择组 [managedManualGroupName]，
///   则直接切换到手动选择组中的下一个节点，并确保默认组指向手动选择组；
/// - 其他情况在策略组的真实节点之间循环切换。
/// 没有可用策略组、没有候选目标或仅有一个且已是当前节点时返回 null。
ProxySwitchPlan? computeSwitchProxyPlan({
  required List<Group> groups,
  required Map<String, String> selectedMap,
  required Mode mode,
}) {
  Group? selector;
  if (mode == Mode.global) {
    selector = _findGroup(groups, 'GLOBAL');
  }
  selector ??= _findGroup(groups, managedDefaultGroupName);
  if (selector == null || selector.type != GroupType.Selector) {
    selector = null;
    for (final group in groups) {
      if (group.hidden != true && group.type == GroupType.Selector) {
        selector = group;
        break;
      }
    }
  }
  if (selector == null) {
    return null;
  }

  final groupNames = groups.map((group) => group.name).toSet();

  if (mode != Mode.global && selector.name == managedDefaultGroupName) {
    final manual = _findGroup(groups, managedManualGroupName);
    final hasManualTarget = selector.all.any(
      (proxy) => proxy.name == managedManualGroupName,
    );
    if (manual != null &&
        manual.type == GroupType.Selector &&
        hasManualTarget) {
      final candidates = _realNodeNames(manual, groupNames);
      if (candidates.isNotEmpty) {
        final currentName = computeCurrentNodeName(
          groups: groups,
          selectedMap: selectedMap,
          mode: mode,
        );
        final index = candidates.indexOf(currentName);
        final next = index == -1
            ? candidates.first
            : candidates[(index + 1) % candidates.length];
        if (candidates.length == 1 && currentName == next) {
          return null;
        }
        final steps = <ProxySwitchStep>[
          ProxySwitchStep(groupName: manual.name, proxyName: next),
        ];
        final currentDefault = selector.getCurrentSelectedName(
          selectedMap[selector.name] ?? '',
        );
        if (currentDefault != managedManualGroupName) {
          steps.add(
            ProxySwitchStep(
              groupName: selector.name,
              proxyName: managedManualGroupName,
            ),
          );
        }
        return ProxySwitchPlan(steps: steps, proxyName: next);
      }
    }
  }

  var candidates = _realNodeNames(selector, groupNames);
  if (candidates.isEmpty) {
    candidates = <String>[];
    for (final proxy in selector.all) {
      final name = proxy.name;
      if (name.isNotEmpty &&
          !_builtInProxyNames.contains(name) &&
          !candidates.contains(name)) {
        candidates.add(name);
      }
    }
  }
  if (candidates.isEmpty) {
    return null;
  }
  final currentName = selector.getCurrentSelectedName(
    selectedMap[selector.name] ?? '',
  );
  final index = candidates.indexOf(currentName);
  final next = index == -1
      ? candidates.first
      : candidates[(index + 1) % candidates.length];
  if (next == currentName) {
    return null;
  }
  return ProxySwitchPlan(
    steps: [
      ProxySwitchStep(groupName: selector.name, proxyName: next),
    ],
    proxyName: next,
  );
}

List<String> _realNodeNames(Group group, Set<String> groupNames) {
  final names = <String>[];
  for (final proxy in group.all) {
    final name = proxy.name;
    if (name.isNotEmpty &&
        !groupNames.contains(name) &&
        !_builtInProxyNames.contains(name) &&
        !names.contains(name)) {
      names.add(name);
    }
  }
  return names;
}

Group? _findGroup(List<Group> groups, String name) {
  for (final group in groups) {
    if (group.name == name) {
      return group;
    }
  }
  return null;
}

DelayState computeProxyDelayState({
  required String proxyName,
  required String testUrl,
  required List<Group> groups,
  required Map<String, String> selectedMap,
  required DelayMap delayMap,
}) {
  final state = computeRealSelectedProxyState(
    proxyName,
    groups: groups,
    selectedMap: selectedMap,
  );
  final currentDelayMap =
      delayMap[state.testUrl.takeFirstValid([testUrl])] ?? {};
  final delay = currentDelayMap[state.proxyName];
  return DelayState(delay: delay ?? 0, group: state.group);
}
