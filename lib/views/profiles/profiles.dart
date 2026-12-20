import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'add.dart';
import 'edit.dart';
import 'nodes.dart';
import 'preview.dart';

class ProfilesView extends StatefulWidget {
  const ProfilesView({super.key});

  @override
  State<ProfilesView> createState() => _ProfilesViewState();
}

class _ProfilesViewState extends State<ProfilesView>
    with TickerProviderStateMixin {
  Function? applyConfigDebounce;
  bool _isUpdating = false;

  late final PageController _pageController = PageController();
  late final AnimationController _flashController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  static final Animatable<double> _flashCurve = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 0, end: 1).chain(
        CurveTween(curve: Curves.easeOut),
      ),
      weight: 25,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0).chain(
        CurveTween(curve: Curves.easeIn),
      ),
      weight: 75,
    ),
  ]);

  bool _showNodes = false;

  @override
  void dispose() {
    _pageController.dispose();
    _flashController.dispose();
    super.dispose();
  }

  void _handleSlideChanged(int index) {
    final showNodes = index == 1;
    if (_showNodes == showNodes) {
      return;
    }
    _flashController.forward(from: 0);
    setState(() => _showNodes = showNodes);
  }

  void _handleToggleMode() {
    _flashController.forward(from: 0);
    _switchMode(!_showNodes);
  }

  void _switchMode(bool showNodes) {
    if (_showNodes == showNodes) {
      return;
    }
    setState(() => _showNodes = showNodes);
    final page = showNodes ? 1 : 0;
    if (!_pageController.hasClients) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(page);
      return;
    }
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  // final GlobalKey _targetKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // WidgetsBinding.instance.addPostFrameCallback((_) {
    //   final context = _targetKey.currentContext;
    //   if (context == null) {
    //     return;
    //   }
    //   Scrollable.ensureVisible(
    //     context,
    //     duration: commonDuration,
    //     alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    //   );
    // });
  }

  void _handleShowAddExtendPage() {
    showExtend(
      globalState.navigatorKey.currentState!.context,
      builder: (_) {
        return AdaptiveSheetScaffold(
          body: AddProfileView(
            context: globalState.navigatorKey.currentState!.context,
          ),
          title: context.appLocalizations.addProfile,
        );
      },
    );
  }

  Future<void> _updateProfiles(List<Profile> profiles) async {
    if (_isUpdating == true) {
      return;
    }
    _isUpdating = true;
    final List<UpdatingMessage> messages = [];
    final updateProfiles = profiles.map<Future>((profile) async {
      if (profile.type == ProfileType.file) return;
      try {
        await globalState.container
            .read(profilesActionProvider.notifier)
            .updateProfile(profile, showLoading: true);
      } catch (e) {
        messages.add(
          UpdatingMessage(label: profile.realLabel, message: e.toString()),
        );
      }
    });
    await Future.wait(updateProfiles);
    if (messages.isNotEmpty) {
      globalState.showAllUpdatingMessagesDialog(messages);
    }
    _isUpdating = false;
  }

  Widget _buildModeSwitchAction() {
    return AnimatedBuilder(
      animation: _flashController,
      builder: (context, _) {
        final highlight = _flashCurve.evaluate(_flashController);
        return IconButton(
          onPressed: _handleToggleMode,
          tooltip: _showNodes ? '配置' : '节点',
          style: IconButton.styleFrom(
            backgroundColor: context.colorScheme.secondaryContainer.withValues(
              alpha: highlight,
            ),
          ),
          icon: Icon(
            _showNodes ? Icons.description_outlined : Icons.hive_outlined,
          ),
        );
      },
    );
  }

  List<Widget> _buildActions(List<Profile> profiles) {
    return [
      _buildModeSwitchAction(),
      if (_showNodes) ...[
        IconButton(
          onPressed: () {
            showAddNodeView(context);
          },
          tooltip: '添加节点',
          icon: const Icon(Icons.add),
        ),
        IconButton(
          onPressed: () {
            showManagedOptionsView(context);
          },
          tooltip: '托管模式设置',
          icon: const Icon(Icons.tune),
        ),
      ] else if (profiles.isNotEmpty) ...[
        IconButton(
          onPressed: () {
            _updateProfiles(profiles);
          },
          icon: const Icon(Icons.sync),
        ),
        IconButton(
          onPressed: () {
            showExtend(
              context,
              props: const ExtendProps(forceFull: true),
              builder: (_) {
                return ReorderableProfilesSheet(profiles: profiles);
              },
            );
          },
          icon: const Icon(Icons.sort),
          iconSize: 26,
        ),
      ],
    ];
  }

  Widget _buildFAB() {
    if (_showNodes) {
      return CommonFloatingActionButton(
        onPressed: () {
          showAddNodeView(context);
        },
        icon: const Icon(Icons.add),
        label: '添加节点',
      );
    }
    return CommonFloatingActionButton(
      onPressed: _handleShowAddExtendPage,
      icon: const Icon(Icons.add),
      label: context.appLocalizations.addProfile,
    );
  }

  Widget _buildProfilesBody(WidgetRef ref, ProfilesState state) {
    final appLocalizations = context.appLocalizations;
    if (state.profiles.isEmpty) {
      return NullStatus(
        label: appLocalizations.nullProfileDesc,
        illustration: const ProfileEmptyIllustration(),
      );
    }
    final spacing = 14.mAp;
    return LayoutBuilder(
      builder: (_, constraints) {
        const horizontalPadding = 16.0;
        final columns = utils.getProfilesColumns(
          constraints.maxWidth - horizontalPadding * 2,
        );
        return Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            key: profilesStoreKey,
            padding: const EdgeInsets.only(
              left: horizontalPadding,
              right: horizontalPadding,
              top: 16,
              bottom: 88,
            ),
            child: Grid(
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              crossAxisCount: columns,
              children: [
                for (int i = 0; i < state.profiles.length; i++)
                  GridItem(
                    child: ProfileItem(
                      profile: state.profiles[i],
                      groupValue: state.currentProfileId,
                      onChanged: (profileId) {
                        ref
                            .read(currentProfileIdProvider.notifier)
                            .value = profileId;
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, _) {
        final appLocalizations = context.appLocalizations;
        final isLoading = ref.watch(loadingProvider(LoadingTag.profiles));
        final state = ref.watch(profilesStateProvider);
        return CommonScaffold(
          isLoading: isLoading,
          title: _showNodes ? '节点' : appLocalizations.profiles,
          floatingActionButton: _buildFAB(),
          actions: _buildActions(state.profiles),
          body: PageView(
            controller: _pageController,
            onPageChanged: _handleSlideChanged,
            children: [
              _buildProfilesBody(ref, state),
              const NodesBody(),
            ],
          ),
        );
      },
    );
  }
}

class ProfileItem extends StatelessWidget {
  final Profile profile;
  final int? groupValue;
  final void Function(int? value) onChanged;

  const ProfileItem({
    super.key,
    required this.profile,
    required this.groupValue,
    required this.onChanged,
  });

  Future<void> _handleDeleteProfile(BuildContext context) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.profile),
      ),
    );
    if (res != true) {
      return;
    }
    await globalState.container
        .read(profilesActionProvider.notifier)
        .deleteProfile(profile.id);
  }

  Future<void> _handlePreview(BuildContext context) async {
    BaseNavigator.push<String>(context, PreviewProfileView(profile: profile));
  }

  Future<void> _handleEditFile(BuildContext context) async {
    String? rawText;
    final profilePath = await appPath.getProfilePath(profile.id.toString());
    final file = File(profilePath);
    if (await file.exists()) {
      rawText = await file.readAsString();
    } else {
      rawText = '';
    }
    if (!context.mounted) return;
    final title = profile.label.takeFirstValid([profile.id.toString()]);
    final editorPage = EditorPage(
      title: title,
      content: rawText,
      onSave: (context, _, content) async {
        final message = await globalState.safeRun<String>(() async {
          return await coreController.validateConfigWithData(content);
        }, silence: false);
        if (message?.isNotEmpty == true) {
          globalState.showMessage(
            title: currentAppLocalizations.tip,
            message: TextSpan(text: message),
          );
          return;
        }
        if (context.mounted) {
          Navigator.of(context).pop(content);
        }
      },
      onPop: (context, _, content) async {
        if (content == rawText) {
          return true;
        }
        final res = await globalState.showMessage(
          title: title,
          message: TextSpan(text: context.appLocalizations.hasCacheChange),
        );
        if (res == true && context.mounted) {
          final message = await globalState.safeRun<String>(() async {
            return await coreController.validateConfigWithData(content);
          }, silence: false);
          if (message?.isNotEmpty == true) {
            globalState.showMessage(
              title: currentAppLocalizations.tip,
              message: TextSpan(text: message),
            );
          } else if (context.mounted) {
            Navigator.of(context).pop(content);
          }
        } else {
          return true;
        }
        return false;
      },
    );
    final data = await BaseNavigator.push<String>(context, editorPage);
    if (data == null || data == rawText) {
      return;
    }
    final bytes = Uint8List.fromList(utf8.encode(data));
    await globalState.loadingRun(() async {
      final updatedProfile = await profile.saveFile(bytes);
      globalState.container
          .read(profilesActionProvider.notifier)
          .putProfile(updatedProfile);
    }, tag: LoadingTag.profiles);
  }

  Future updateProfile() async {
    if (profile.type == ProfileType.file) return;
    await globalState.loadingRun(() async {
      await globalState.container
          .read(profilesActionProvider.notifier)
          .updateProfile(profile, showLoading: true);
    }, tag: LoadingTag.profiles);
  }

  void _handleShowEditExtendPage(BuildContext context) {
    showExtend(
      context,
      builder: (_) {
        return AdaptiveSheetScaffold(
          body: EditProfileView(profile: profile, context: context),
          title: context.appLocalizations.edit,
        );
      },
    );
  }

  List<Widget> _buildUrlProfileInfo(BuildContext context) {
    return [
      const SizedBox(height: 8),
      ProfileSubscriptionInfoView(profile: profile),
      LastUpdateTimeText(
        lastUpdateDate: profile.lastUpdateDate,
        style: context.textTheme.labelMedium?.toLighter,
      ),
    ];
  }

  List<Widget> _buildFileProfileInfo(BuildContext context) {
    return [
      const SizedBox(height: 8),
      LastUpdateTimeText(
        lastUpdateDate: profile.lastUpdateDate,
        style: context.textTheme.labelMedium?.toLight,
      ),
    ];
  }

  Future<void> _handleCopyLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: profile.url));
    if (context.mounted) {
      context.showNotifier(context.appLocalizations.copySuccess);
    }
  }

  Future<void> _handleExportFile(BuildContext context) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.safeRun<bool>(() async {
      final mFile = await profile.file;
      final value = await picker.saveFile(
        profile.realLabel,
        mFile.readAsBytesSync(),
      );
      if (value == null) return false;
      return true;
    }, title: appLocalizations.tip);
    if (res == true && context.mounted) {
      context.showNotifier(appLocalizations.exportSuccess);
    }
  }

  void _handlePushGenProfilePage(BuildContext context, int id) {
    BaseNavigator.push(context, OverwriteView(profileId: id));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonCard(
      enterActionsOnRight: true,
      isSelected: profile.id == groupValue,
      onPressed: () {
        onChanged(profile.id);
      },
      child: ListItem(
        key: Key(profile.id.toString()),
        horizontalTitleGap: 16,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        trailing: SizedBox(
          height: 40,
          width: 40,
          child: Consumer(
            builder: (_, ref, _) {
              final isUpdating = ref.watch(
                isUpdatingProvider(profile.updatingKey),
              );
              return FadeThroughBox(
                child: isUpdating
                    ? const Padding(
                        key: ValueKey('loading'),
                        padding: EdgeInsets.all(8),
                        child: CommonCircleLoading(),
                      )
                    : CommonPopupBox(
                        key: const ValueKey('menu'),
                        popup: CommonPopupMenu(
                          items: [
                            PopupMenuItemData(
                              icon: Icons.edit_outlined,
                              label: appLocalizations.edit,
                              onPressed: () {
                                _handleShowEditExtendPage(context);
                              },
                            ),
                            PopupMenuItemData(
                              icon: Icons.description_outlined,
                              label: '编辑文件',
                              onPressed: () {
                                _handleEditFile(context);
                              },
                            ),
                            PopupMenuItemData(
                              icon: Icons.visibility_outlined,
                              label: appLocalizations.preview,
                              onPressed: () {
                                _handlePreview(context);
                              },
                            ),
                            if (profile.type == ProfileType.url) ...[
                              PopupMenuItemData(
                                icon: Icons.sync_alt_sharp,
                                label: appLocalizations.sync,
                                onPressed: () {
                                  updateProfile();
                                },
                              ),
                            ],
                            PopupMenuItemData(
                              icon: Icons.emergency_outlined,
                              label: appLocalizations.more,
                              subItems: [
                                PopupMenuItemData(
                                  icon: Icons.extension_outlined,
                                  label: appLocalizations.override,
                                  onPressed: () {
                                    _handlePushGenProfilePage(
                                      context,
                                      profile.id,
                                    );
                                  },
                                ),
                                if (profile.type == ProfileType.url) ...[
                                  PopupMenuItemData(
                                    icon: Icons.copy,
                                    label: appLocalizations.copyLink,
                                    onPressed: () {
                                      _handleCopyLink(context);
                                    },
                                  ),
                                ],
                                PopupMenuItemData(
                                  icon: Icons.file_copy_outlined,
                                  label: appLocalizations.exportFile,
                                  onPressed: () {
                                    _handleExportFile(context);
                                  },
                                ),
                              ],
                            ),
                            PopupMenuItemData(
                              danger: true,
                              icon: Icons.delete_outlined,
                              label: appLocalizations.delete,
                              onPressed: () {
                                _handleDeleteProfile(context);
                              },
                            ),
                          ],
                        ),
                        targetBuilder: (open) {
                          return IconButton(
                            onPressed: () {
                              open();
                            },
                            icon: const Icon(Icons.more_vert),
                          );
                        },
                      ),
              );
            },
          ),
        ),
        title: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                profile.realLabel,
                style: context.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ...switch (profile.type) {
                    ProfileType.file => _buildFileProfileInfo(context),
                    ProfileType.url => _buildUrlProfileInfo(context),
                  },
                ],
              ),
            ],
          ),
        ),
        tileTitleAlignment: ListTileTitleAlignment.titleHeight,
      ),
    );
  }
}

class LastUpdateTimeText extends StatelessWidget {
  final DateTime? lastUpdateDate;
  final TextStyle? style;

  const LastUpdateTimeText({
    super.key,
    required this.lastUpdateDate,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    if (lastUpdateDate == null) {
      return Text('', style: style);
    }
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) {
        return Text(
          lastUpdateDate!.getLastUpdateTimeDesc(context),
          style: style,
        );
      },
    );
  }
}

class ReorderableProfilesSheet extends StatefulWidget {
  final List<Profile> profiles;

  const ReorderableProfilesSheet({super.key, required this.profiles});

  @override
  State<ReorderableProfilesSheet> createState() =>
      _ReorderableProfilesSheetState();
}

class _ReorderableProfilesSheetState extends State<ReorderableProfilesSheet> {
  late List<Profile> profiles;

  @override
  void initState() {
    super.initState();
    profiles = List.from(widget.profiles);
  }

  void _moveTo(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    setState(() {
      profiles = profiles.copyAndReorder(oldIndex, newIndex);
    });
    globalState.container.read(profilesProvider.notifier).reorder(profiles);
  }

  Widget _buildItem(int index) {
    final position = ItemPosition.get(index, profiles.length);
    final profile = profiles[index];
    final isFirst = index == 0;
    final isLast = index == profiles.length - 1;
    return ItemPositionProvider(
      key: Key(profile.id.toString()),
      position: position,
      child: DecorationListItem(
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '置顶',
              onPressed: isFirst ? null : () => _moveTo(index, 0),
              icon: const Icon(Icons.vertical_align_top),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: '置底',
              onPressed: isLast ? null : () => _moveTo(index, profiles.length - 1),
              icon: const Icon(Icons.vertical_align_bottom),
              visualDensity: VisualDensity.compact,
            ),
            ReorderableDelayedDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_handle),
              ),
            ),
          ],
        ),
        title: Text(profile.realLabel),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return AdaptiveSheetScaffold(
      sheetTransparentToolBar: true,
      body: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ).copyWith(top: context.sheetTopPadding),
          proxyDecorator: (child, index, animation) {
            return commonProxyDecorator(_buildItem(index), index, animation);
          },
          onReorderItem: _moveTo,
          itemBuilder: (_, index) {
            return _buildItem(index);
          },
          itemCount: profiles.length,
        ),
      ),
      title: appLocalizations.profilesSort,
    );
  }
}
