import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';

/// Reads each subscription's own config, never the currently active proxy list.
class ProfileSubscriptionInfoView extends StatefulWidget {
  final Profile profile;

  const ProfileSubscriptionInfoView({super.key, required this.profile});

  @override
  State<ProfileSubscriptionInfoView> createState() =>
      _ProfileSubscriptionInfoViewState();
}

class _ProfileSubscriptionInfoViewState
    extends State<ProfileSubscriptionInfoView> {
  late Future<String> _nodeCount;

  @override
  void initState() {
    super.initState();
    _nodeCount = _loadNodeCount();
  }

  @override
  void didUpdateWidget(covariant ProfileSubscriptionInfoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.id != widget.profile.id ||
        oldWidget.profile.lastUpdateDate != widget.profile.lastUpdateDate) {
      _nodeCount = _loadNodeCount();
    }
  }

  Future<String> _loadNodeCount() async {
    final config = await coreController.getConfig(widget.profile.id);
    if (config.isEmpty) return '节点 —';
    final proxies = config['proxies'];
    var count = proxies is List ? proxies.length : 0;
    var hasExternalProviders = false;
    final providers = config['proxy-providers'];
    if (providers is Map) {
      for (final provider in providers.values) {
        if (provider is! Map) continue;
        final payload = provider['payload'];
        if (provider['type'] == 'inline' && payload is List) {
          count += payload.length;
        } else {
          // Remote/file providers may not have been downloaded for this profile.
          hasExternalProviders = true;
        }
      }
    }
    return hasExternalProviders ? '节点 ≥ $count' : '节点 $count';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _nodeCount,
      builder: (context, snapshot) => SubscriptionInfoView(
        subscriptionInfo: widget.profile.subscriptionInfo,
        nodeCountLabel: snapshot.connectionState != ConnectionState.done
            ? '节点 …'
            : snapshot.hasError
            ? '节点 —'
            : snapshot.data ?? '节点 —',
      ),
    );
  }
}

class SubscriptionInfoView extends StatelessWidget {
  final SubscriptionInfo? subscriptionInfo;
  final String? nodeCountLabel;

  const SubscriptionInfoView({
    super.key,
    this.subscriptionInfo,
    this.nodeCountLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (subscriptionInfo == null || subscriptionInfo?.total == 0) {
      return nodeCountLabel == null
          ? const SizedBox.shrink()
          : Text(
              nodeCountLabel!,
              style: context.textTheme.labelMedium?.toLight,
            );
    }
    final use = subscriptionInfo!.upload + subscriptionInfo!.download;
    final total = subscriptionInfo!.total;
    final progress = use / total;

    final useShow = use.traffic.show;
    final totalShow = total.traffic.show;
    final expireShow =
        subscriptionInfo?.expire != null && subscriptionInfo!.expire != 0
        ? DateTime.fromMillisecondsSinceEpoch(
            subscriptionInfo!.expire * 1000,
          ).show
        : context.appLocalizations.infiniteTime;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          minHeight: 6,
          value: progress,
          backgroundColor: context.colorScheme.primary.opacity15,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '$useShow / $totalShow · $expireShow',
                style: context.textTheme.labelMedium?.toLight,
              ),
              if (nodeCountLabel != null)
                Tooltip(
                  message: '统计订阅配置中的节点，不含代理组；≥ 表示另有外部节点源',
                  child: Text(
                    nodeCountLabel!,
                    style: context.textTheme.labelMedium?.toLight,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
