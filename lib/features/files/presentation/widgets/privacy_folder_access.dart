import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:go_router/go_router.dart';

/// Opens the private folder for the lifetime of its route.
Future<void> openPrivacyFolder(BuildContext context, WidgetRef ref) async {
  final store = ref.read(privacyPasswordStoreProvider);
  final setup = !store.hasPassword;
  final password = await showUiDialog<String>(
    context: context,
    builder: (_) => _PrivacyPasswordDialog(setup: setup),
  );
  if (password == null || !context.mounted) return;

  if (setup && !store.hasPassword) {
    try {
      await store.setPassword(password);
    } catch (_) {
      if (context.mounted) AppToast.error(context, '保存隐私密码失败');
      return;
    }
  } else if (!store.verify(password)) {
    AppToast.error(context, '密码错误，无法进入隐私文件夹');
    return;
  }
  if (!context.mounted) return;

  final access = ref.read(privacyFolderUnlockedProvider.notifier);
  access.unlock();
  try {
    await context.push<void>(AppRoutes.privacyFolder);
  } finally {
    if (access.mounted) access.lock();
  }
}

/// Verifies access for one action without unlocking the private folder.
Future<bool> verifyPrivacyPassword(
  BuildContext context,
  PrivacyPasswordStore store, {
  required String message,
}) async {
  if (!store.hasPassword) return true;
  final password = await showUiDialog<String>(
    context: context,
    builder: (_) =>
        _PrivacyPasswordDialog(setup: false, title: '验证隐私密码', message: message),
  );
  if (password == null || !context.mounted) return false;
  if (store.verify(password)) return true;
  AppToast.error(context, '隐私密码错误');
  return false;
}

class _PrivacyPasswordDialog extends StatefulWidget {
  const _PrivacyPasswordDialog({required this.setup, this.title, this.message});

  final bool setup;
  final String? title;
  final String? message;

  @override
  State<_PrivacyPasswordDialog> createState() => _PrivacyPasswordDialogState();
}

class _PrivacyPasswordDialogState extends State<_PrivacyPasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit(String password) {
    if (password.isNotEmpty) Navigator.pop(context, password);
  }

  @override
  Widget build(BuildContext context) {
    final setup = widget.setup;
    return Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Text(widget.title ?? (setup ? '启用隐私文件夹' : '隐私文件夹')),
        constraints: const BoxConstraints(maxWidth: 400),
        actions: [
          UiButton.secondary(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          UiButton(
            onPressed: () => _submit(_password.text),
            child: Text(setup ? '启用' : '验证'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.message ?? (setup ? '首次使用请设置隐私密码。' : '输入密码以查看隐私文件夹内容。'),
            ),
            const SizedBox(height: 8),
            UiInput(
              controller: _password,
              obscureText: true,
              autofocus: true,
              onSubmitted: _submit,
              label: Text(setup ? '设置隐私密码' : '隐私密码'),
            ),
          ],
        ),
      ),
    );
  }
}
