import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/dav_client.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/fade_box.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/loading.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class BackupAndRestore extends ConsumerStatefulWidget {
  const BackupAndRestore({super.key});

  @override
  ConsumerState<BackupAndRestore> createState() => _BackupAndRestoreState();
}

class _BackupAndRestoreState extends ConsumerState<BackupAndRestore>
    with UniqueKeyStateMixin {
  final _davConnection = DAVConnectionController();
  List<DAVSource> _davSources = const [];
  bool _sourcesLoaded = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(davSettingProvider, (_, _) {
      _updateDAVClient();
    }, fireImmediately: true);
    unawaited(_loadDAVSources());
  }

  Future<void> _loadDAVSources() async {
    final saved = await preferences.getDavSettings();
    if (!mounted) return;
    final active = ref.read(davSettingProvider);
    final sources = [...saved];
    if (active != null && !sources.any((source) => _sameDAV(source.props, active))) {
      final baseName = _defaultDAVSourceName(active);
      var name = baseName;
      var suffix = 2;
      while (sources.any((source) => source.name == name)) {
        name = '$baseName (${suffix++})';
      }
      sources.add(DAVSource(name: name, props: active));
      await preferences.saveDavSettings(sources);
    }
    if (!mounted) return;
    setState(() {
      _davSources = sources;
      _sourcesLoaded = true;
    });
    if (active == null && sources.isNotEmpty) {
      await _selectDAVSource(sources.first);
    }
  }

  bool _sameDAV(DAVProps first, DAVProps second) =>
      first.uri == second.uri &&
      first.user == second.user &&
      first.password == second.password &&
      first.fileName == second.fileName;

  String _defaultDAVSourceName(DAVProps dav) {
    final value = dav.user.trim().isNotEmpty ? dav.user.trim() : dav.uri.trim();
    return value.isEmpty ? 'WebDAV' : value;
  }

  Future<bool> _saveDAVSources(List<DAVSource> sources) async {
    try {
      if (!await preferences.saveDavSettings(sources)) {
        throw StateError('WebDAV settings unavailable');
      }
      if (!mounted) return false;
      setState(() => _davSources = List.unmodifiable(sources));
      return true;
    } catch (_) {
      globalState.showMessage(
        title: 'WebDAV',
        message: const TextSpan(text: '无法保存备份源配置，请重试'),
      );
      return false;
    }
  }

  Future<void> _selectDAVSource(DAVSource source) async {
    ref.read(davSettingProvider.notifier).update((_) => source.props);
  }

  void _updateDAVClient() {
    unawaited(_davConnection.update(ref.read(davSettingProvider)));
  }

  @override
  void dispose() {
    _davConnection.dispose();
    super.dispose();
  }

  Future<void> _showAddWebDAV([DAVSource? source]) async {
    if (!_sourcesLoaded) return;
    final result = await globalState.showCommonDialog<DAVSource>(
      child: WebDAVFormDialog(
        source: source,
        existingNames: [
          for (final item in _davSources)
            if (!identical(item, source)) item.name,
        ],
      ),
    );
    if (result == null || !mounted) return;
    final sources = [..._davSources];
    final index = source == null ? -1 : sources.indexOf(source);
    if (index < 0) {
      sources.add(result);
    } else {
      sources[index] = result;
    }
    if (!await _saveDAVSources(sources) || !mounted) return;
    await _selectDAVSource(result);
  }

  Future<void> _removeDAVSource(DAVSource source) async {
    final active = ref.read(davSettingProvider);
    final wasActive = active != null && _sameDAV(active, source.props);
    final confirmed = await globalState.showCommonDialog<bool>(
      child: CommonDialog(
        title: context.appLocalizations.delete,
        child: Text(source.displayName),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.appLocalizations.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.appLocalizations.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final next = _davSources.where((item) => !identical(item, source)).toList();
    if (!await _saveDAVSources(next) || !mounted) return;
    if (wasActive) {
      ref.read(davSettingProvider.notifier).update((_) => next.isEmpty ? null : next.first.props);
    }
  }

  Future<void> _backupOnWebDAV() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () async {
        final client = _davConnection.client;
        if (client == null) {
          return false;
        }
        final path = await globalState.container
            .read(backupActionProvider.notifier)
            .backup();
        if (path.isEmpty) {
          return false;
        }
        return client.backup(path);
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.backup,
    );
    if (res != true) return;
    globalState.showMessage(
      title: appLocalizations.backup,
      message: TextSpan(text: appLocalizations.backupSuccess),
    );
  }

  Future<void> _restoreOnWebDAV(RestoreOption option) async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () async {
        final client = _davConnection.client;
        if (client == null) {
          return false;
        }
        await client.restore();
        await globalState.container
            .read(backupActionProvider.notifier)
            .restore(option);
        return true;
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.restore,
    );
    if (res != true || !mounted) return;
    await _loadDAVSources();
    globalState.showMessage(
      title: appLocalizations.restore,
      message: TextSpan(text: appLocalizations.restoreSuccess),
    );
  }

  Future<void> _handleRestoreOnWebDAV() async {
    final restoreOption = await globalState.showCommonDialog<RestoreOption>(
      child: const RestoreOptionsDialog(),
    );
    if (restoreOption == null || !context.mounted) return;
    _restoreOnWebDAV(restoreOption);
  }

  Future<void> _backupOnLocal() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () async {
        final path = await globalState.container
            .read(backupActionProvider.notifier)
            .backup();
        if (path.isEmpty) {
          return false;
        }
        final value = await picker.saveFileWithPath(
          utils.getBackupFileName(),
          path,
        );
        if (value == null) return false;
        return true;
      },
      title: appLocalizations.backup,
      tag: LoadingTag.backup_restore,
    );
    if (res != true) return;
    globalState.showMessage(
      title: appLocalizations.backup,
      message: TextSpan(text: appLocalizations.backupSuccess),
    );
  }

  Future<void> _restoreOnLocal(RestoreOption option) async {
    final appLocalizations = context.appLocalizations;
    final file = await picker.pickerFile();
    final path = file?.path;
    if (path == null) return;
    await File(path).safeCopy(await appPath.backupFilePath);
    final res = await globalState.loadingRun<bool>(
      () async {
        await globalState.container
            .read(backupActionProvider.notifier)
            .restore(option);
        return true;
      },
      tag: LoadingTag.backup_restore,
      title: appLocalizations.restore,
    );
    if (res != true || !mounted) return;
    await _loadDAVSources();
    globalState.showMessage(
      title: appLocalizations.restore,
      message: TextSpan(text: appLocalizations.restoreSuccess),
    );
  }

  Future<void> _handleRestoreOnLocal() async {
    final option = await globalState.showCommonDialog<RestoreOption>(
      child: const RestoreOptionsDialog(),
    );
    if (option == null || !mounted) return;
    _restoreOnLocal(option);
  }

  Future<void> _handleChange(String? value, WidgetRef ref) async {
    if (value == null) return;
    final current = ref.read(davSettingProvider);
    if (current == null) return;
    final updated = current.copyWith(fileName: value);
    final index = _davSources.indexWhere(
      (source) => _sameDAV(source.props, current),
    );
    if (index >= 0) {
      final sources = [..._davSources];
      sources[index] = DAVSource(name: sources[index].name, props: updated);
      if (!await _saveDAVSources(sources) || !mounted) return;
    }
    ref.read(davSettingProvider.notifier).update((_) => updated);
  }

  Future<void> _handleUpdateRestoreStrategy() async {
    final restoreStrategy = ref.read(
      appSettingProvider.select((state) => state.restoreStrategy),
    );
    final res = await globalState.showCommonDialog(
      child: OptionsDialog<RestoreStrategy>(
        title: currentAppLocalizations.restoreStrategy,
        options: RestoreStrategy.values,
        textBuilder: (mode) => Intl.message('restoreStrategy_${mode.name}'),
        value: restoreStrategy,
      ),
    );
    if (res == null) {
      return;
    }
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(restoreStrategy: res));
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final dav = ref.watch(davSettingProvider);
    final activeSource = dav == null
        ? null
        : _davSources.where((source) => _sameDAV(source.props, dav)).firstOrNull;
    final isLoading = ref.watch(loadingProvider(LoadingTag.backup_restore));
    return CommonScaffold(
      isLoading: isLoading,
      title: appLocalizations.backupAndRestore,
      body: ListView(
        children: [
          ListHeader(
            title: appLocalizations.remote,
            actions: [
              IconButton(
                tooltip: appLocalizations.add,
                onPressed: () => _showAddWebDAV(),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (_davSources.isEmpty)
            ListItem(
              leading: const Icon(Icons.account_box),
              title: Text(appLocalizations.noInfo),
              subtitle: Text(appLocalizations.pleaseBindWebDAV),
              trailing: FilledButton.tonal(
                onPressed: _sourcesLoaded ? () => _showAddWebDAV() : null,
                child: Text(appLocalizations.bind),
              ),
            )
          else ...[
            for (final source in _davSources)
              ListItem(
                onTap: () => _selectDAVSource(source),
                leading: Icon(
                  activeSource?.name == source.name
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: TooltipText(
                  text: Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                subtitle: Text(source.props.uri, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: appLocalizations.edit,
                      onPressed: () => _showAddWebDAV(source),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: appLocalizations.delete,
                      onPressed: () => _removeDAVSource(source),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            if (dav != null) ...[
              ListItem(
                leading: const Icon(Icons.account_box),
                title: Text(dav.user),
                subtitle: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Text(appLocalizations.connectivity),
                      const SizedBox(width: 8),
                      ValueListenableBuilder(
                        valueListenable: _davConnection,
                        builder: (_, isConnected, _) => FadeThroughBox(
                          child: isConnected == null
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CommonCircleLoading(),
                                )
                              : Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: !isConnected
                                        ? context.colorScheme.error
                                        : Colors.green.harmonizeWith(
                                            context.colorScheme.primary,
                                          ),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ListItem.input(
                title: Text(appLocalizations.file),
                subtitle: Text(dav.fileName),
                dialogTitle: appLocalizations.file,
                value: dav.fileName,
                resetValue: defaultDavFileName,
                maxLength: TextInputLimits.fileName,
                onChanged: (value) => _handleChange(value, ref),
              ),
              ListItem(
                onTap: _backupOnWebDAV,
                title: Text(appLocalizations.backup),
                subtitle: Text(appLocalizations.remoteBackupDesc),
              ),
              ListItem(
                onTap: _handleRestoreOnWebDAV,
                title: Text(appLocalizations.restore),
                subtitle: Text(appLocalizations.restoreFromWebDAVDesc),
              ),
            ]
          ],
          ListHeader(title: appLocalizations.local),
          ListItem(
            onTap: () {
              _backupOnLocal();
            },
            title: Text(appLocalizations.backup),
            subtitle: Text(appLocalizations.localBackupDesc),
          ),
          ListItem(
            onTap: () {
              _handleRestoreOnLocal();
            },
            title: Text(appLocalizations.restore),
            subtitle: Text(appLocalizations.restoreFromFileDesc),
          ),
          ListHeader(title: appLocalizations.options),
          Consumer(
            builder: (_, ref, _) {
              final restoreStrategy = ref.watch(
                appSettingProvider.select((state) => state.restoreStrategy),
              );
              return ListItem(
                onTap: () {
                  _handleUpdateRestoreStrategy();
                },
                title: Text(appLocalizations.restoreStrategy),
                trailing: FilledButton(
                  onPressed: () {
                    _handleUpdateRestoreStrategy();
                  },
                  child: Text(
                    Intl.message('restoreStrategy_${restoreStrategy.name}'),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class RestoreOptionsDialog extends StatefulWidget {
  const RestoreOptionsDialog({super.key});

  @override
  State<RestoreOptionsDialog> createState() => _RestoreOptionsDialogState();
}

class _RestoreOptionsDialogState extends State<RestoreOptionsDialog> {
  void _handleOnTab(RestoreOption? option) {
    if (option == null) return;
    Navigator.of(context).pop(option);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: appLocalizations.restore,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      child: Wrap(
        children: [
          ListItem(
            onTap: () {
              _handleOnTab(RestoreOption.onlyProfiles);
            },
            title: Text(appLocalizations.restoreOnlyConfig),
          ),
          ListItem(
            onTap: () {
              _handleOnTab(RestoreOption.all);
            },
            title: Text(appLocalizations.restoreAllData),
          ),
        ],
      ),
    );
  }
}

class WebDAVFormDialog extends StatefulWidget {
  final DAVSource? source;
  final List<String> existingNames;

  const WebDAVFormDialog({
    super.key,
    this.source,
    this.existingNames = const [],
  });

  @override
  State<WebDAVFormDialog> createState() => _WebDAVFormDialogState();
}

class _WebDAVFormDialogState extends State<WebDAVFormDialog> {
  late TextEditingController _nameController;
  late TextEditingController _uriController;
  late TextEditingController _userController;
  late TextEditingController _passwordController;
  final _obscureController = ValueNotifier<bool>(true);
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.source?.name);
    _uriController = TextEditingController(text: widget.source?.props.uri);
    _userController = TextEditingController(text: widget.source?.props.user);
    _passwordController = TextEditingController(text: widget.source?.props.password);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      DAVSource(
        name: _nameController.text.trim(),
        props: DAVProps(
          uri: _uriController.text.trim(),
          user: _userController.text.trim(),
          password: _passwordController.text,
          fileName: widget.source?.props.fileName ?? defaultDavFileName,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _obscureController.dispose();
    _nameController.dispose();
    _uriController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: appLocalizations.webDAVConfiguration,
      actions: [
        TextButton(onPressed: _submit, child: Text(appLocalizations.save)),
      ],
      child: Form(
        key: _formKey,
        child: Wrap(
          runSpacing: 16,
          children: [
            TextFormField(
              controller: _nameController,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.label_outline),
                border: const OutlineInputBorder(),
                labelText: appLocalizations.name,
              ),
              maxLength: 80,
              validator: (value) {
                final name = value?.trim() ?? '';
                if (name.isEmpty) {
                  return appLocalizations.emptyTip(appLocalizations.name);
                }
                if (widget.existingNames.contains(name)) {
                  return '备份源名称已存在';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _uriController,
              inputFormatters: TextInputLimits.limit(TextInputLimits.uri),
              maxLines: 5,
              minLines: 1,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.link),
                border: const OutlineInputBorder(),
                labelText: appLocalizations.address,
                helperText: appLocalizations.addressHelp,
              ),
              validator: (String? value) {
                if (value == null || value.isEmpty || !value.isUrl) {
                  return appLocalizations.addressTip;
                }
                return null;
              },
            ),
            TextFormField(
              controller: _userController,
              inputFormatters: TextInputLimits.limit(TextInputLimits.userName),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.account_circle),
                border: const OutlineInputBorder(),
                labelText: appLocalizations.account,
              ),
              validator: (String? value) {
                if (value == null || value.isEmpty) {
                  return appLocalizations.emptyTip(appLocalizations.account);
                }
                return null;
              },
            ),
            ValueListenableBuilder(
              valueListenable: _obscureController,
              builder: (_, obscure, _) {
                return TextFormField(
                  controller: _passwordController,
                  inputFormatters: TextInputLimits.limit(
                    TextInputLimits.password,
                  ),
                  obscureText: obscure,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.password),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () {
                        _obscureController.value = !obscure;
                      },
                    ),
                    labelText: appLocalizations.password,
                  ),
                  validator: (String? value) {
                    if (value == null || value.isEmpty) {
                      return appLocalizations.emptyTip(
                        appLocalizations.password,
                      );
                    }
                    return null;
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
