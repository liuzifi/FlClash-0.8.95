import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';

import 'nodes.dart';

class AddProfileView extends StatelessWidget {
  final BuildContext context;

  const AddProfileView({super.key, required this.context});

  Future<void> _handleAddProfileFormFile() async {
    globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormFile();
  }

  Future<void> _handleAddProfileFormClipboard() async {
    globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormClipboard();
  }

  Future<void> _handleAddProfileFormURL(String url) async {
    globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormURL(url);
  }

  Future<void> _handleAddProfileFormPath(String path) async {
    globalState.container
        .read(profilesActionProvider.notifier)
        .addProfileFormPath(path);
  }

  Future<void> _toScan() async {
    if (system.isDesktop) {
      globalState.container
          .read(profilesActionProvider.notifier)
          .addProfileFormQrCode();
      return;
    }
    final url = await BaseNavigator.push(context, const ScanPage());
    if (url != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleAddProfileFormURL(url);
      });
    }
  }

  /// 打开 URL 导入对话框。
  ///
  /// 输入框接受 http/https/ftp 远程地址，也支持 file:// 本地文件 URI
  /// （[String.isUrl] 验证器对 file 协议直接放行）。
  Future<void> _toAdd() async {
    final appLocalizations = context.appLocalizations;
    final url = await globalState.showCommonDialog<String>(
      child: InputDialog(
        autovalidateMode: AutovalidateMode.onUnfocus,
        title: appLocalizations.importFromURL,
        labelText: appLocalizations.url,
        value: '',
        inputFormatters: TextInputLimits.limit(TextInputLimits.url),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip('').trim();
          }
          if (!value.isUrl) {
            return appLocalizations.urlTip('').trim();
          }
          return null;
        },
      ),
    );
    if (url != null) {
      _handleAddProfileFormURL(url);
    }
  }

  Future<void> _toAddByPath() async {
    final appLocalizations = context.appLocalizations;
    if (system.isAndroid) {
      final granted = await app?.isManageStorageGranted() ?? false;
      if (!granted) {
        final confirmed = await globalState.showMessage(
          message: TextSpan(
            text: appLocalizations.storagePermissionMessage,
          ),
          title: appLocalizations.storagePermissionTitle,
          confirmText: appLocalizations.storagePermissionSettings,
        );
        if (confirmed == true) {
          await app?.requestManageStorage();
        }
        return;
      }
    }
    final path = await globalState.showCommonDialog<String>(
      child: InputDialog(
        autovalidateMode: AutovalidateMode.onUnfocus,
        title: appLocalizations.pathImport,
        labelText: appLocalizations.filePathLabel,
        value: '',
        inputFormatters: TextInputLimits.limit(TextInputLimits.fileName),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return appLocalizations.emptyTip('').trim();
          }
          if (!value.startsWith('/') && !value.contains(RegExp(r'^[A-Za-z]:'))) {
            return appLocalizations.filePathTip.trim();
          }
          return null;
        },
      ),
    );
    if (path != null) {
      _handleAddProfileFormPath(path);
    }
  }

  @override
  Widget build(context) {
    final appLocalizations = context.appLocalizations;
    return ListView(
      children: [
        ListItem(
          leading: const Icon(Icons.qr_code_sharp),
          title: Text(appLocalizations.qrcode),
          subtitle: Text(appLocalizations.qrcodeDesc),
          onTap: _toScan,
        ),
        ListItem(
          leading: const Icon(Icons.upload_file_sharp),
          title: Text(appLocalizations.file),
          subtitle: Text(appLocalizations.fileDesc),
          onTap: _handleAddProfileFormFile,
        ),
        ListItem(
          leading: const Icon(Icons.drive_folder_upload_sharp),
          title: Text(appLocalizations.pathImport),
          subtitle: Text(appLocalizations.pathImportDesc),
          onTap: _toAddByPath,
        ),
        ListItem(
          leading: const Icon(Icons.content_paste_sharp),
          title: Text(appLocalizations.clipboardImport),
          subtitle: Text(appLocalizations.clipboardImportDesc),
          onTap: _handleAddProfileFormClipboard,
        ),
        ListItem(
          leading: const Icon(Icons.cloud_download_sharp),
          title: Text(appLocalizations.url),
          subtitle: Text(appLocalizations.urlDesc),
          onTap: _toAdd,
        ),
        ListItem(
          leading: const Icon(Icons.hub_outlined),
          title: const Text('添加节点'),
          subtitle: const Text('从剪贴板、二维码、文件或手动输入添加节点'),
          onTap: () {
            showExtend(
              context,
              props: const ExtendProps(forceFull: true),
              builder: (_) => const AddNodeView(),
            );
          },
        ),
      ],
    );
  }
}

class URLFormDialog extends StatefulWidget {
  const URLFormDialog({super.key});

  @override
  State<URLFormDialog> createState() => _URLFormDialogState();
}

class _URLFormDialogState extends State<URLFormDialog> {
  final _urlController = TextEditingController();

  Future<void> _handleAddProfileFormURL() async {
    final url = _urlController.value.text;
    if (url.isEmpty) return;
    Navigator.of(context).pop<String>(url);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: appLocalizations.importFromURL,
      actions: [
        TextButton(
          onPressed: _handleAddProfileFormURL,
          child: Text(appLocalizations.submit),
        ),
      ],
      child: SizedBox(
        width: 300,
        child: Wrap(
          runSpacing: 16,
          children: [
            TextField(
              keyboardType: TextInputType.url,
              minLines: 1,
              maxLines: 5,
              inputFormatters: TextInputLimits.limit(TextInputLimits.url),
              onSubmitted: (_) {
                _handleAddProfileFormURL();
              },
              onEditingComplete: _handleAddProfileFormURL,
              controller: _urlController,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: appLocalizations.url,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
