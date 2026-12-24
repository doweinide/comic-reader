import 'package:flutter/material.dart';

import '../../../../core/result/result.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/comic_collection.dart';
import '../../domain/repositories/collection_repository.dart';

Future<ComicCollection?> showCollectionNameDialog(
  BuildContext context,
  CollectionRepository repository, {
  ComicCollection? collection,
  bool showSuccessMessage = true,
}) async {
  final saved = await showUiDialog<ComicCollection>(
    context: context,
    useRootNavigator: true,
    enableDrag: false,
    builder: (_) =>
        _CollectionNameDialog(repository: repository, collection: collection),
  );
  if (showSuccessMessage && context.mounted && saved != null) {
    AppToast.success(
      context,
      collection == null ? '已创建收藏夹「${saved.name}」' : '已修改收藏夹名称',
    );
  }
  return saved;
}

class _CollectionNameDialog extends StatefulWidget {
  const _CollectionNameDialog({required this.repository, this.collection});

  final CollectionRepository repository;
  final ComicCollection? collection;

  @override
  State<_CollectionNameDialog> createState() => _CollectionNameDialogState();
}

class _CollectionNameDialogState extends State<_CollectionNameDialog> {
  late final _name = TextEditingController(text: widget.collection?.name);
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _name.text.length,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave {
    final name = _name.text.trim();
    return !_saving && name.isNotEmpty && name != widget.collection?.name;
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final name = _name.text.trim();
    final collection = widget.collection;
    setState(() => _saving = true);
    final result = collection == null
        ? await widget.repository.createCollection(name)
        : (await widget.repository.renameCollection(collection.id, name)).when(
            onSuccess: (_) =>
                Result.success(ComicCollection(id: collection.id, name: name)),
            onFailure: Result<ComicCollection>.failure,
          );
    if (!mounted) return;
    result.when(
      onSuccess: (saved) => Navigator.pop(context, saved),
      onFailure: (failure) => setState(() {
        _saving = false;
        _error = failure.displayMessage;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final creating = widget.collection == null;
    final buttonRadius = BorderRadius.circular(24);
    final buttonSize = useUiBottomSheet(context)
        ? UiControlSize.prominent
        : UiControlSize.regular;
    final buttonWidth = MediaQuery.textScalerOf(context).scale(14) > 24
        ? null
        : 84.0;
    return PopScope(
      canPop: !_saving,
      child: Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: Row(
            spacing: 10,
            children: [
              Icon(
                creating ? AppIcons.folderPlusFill : AppIcons.folderFill,
                color: colors.primary,
                size: 23,
              ),
              Expanded(child: Text(creating ? '新建收藏夹' : '编辑收藏夹名称')),
            ],
          ),
          constraints: const BoxConstraints(maxWidth: 400),
          actions: [
            UiButton.secondary(
              width: buttonWidth,
              size: buttonSize,
              borderRadius: buttonRadius,
              enabled: !_saving,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            UiButton(
              width: buttonWidth,
              size: buttonSize,
              borderRadius: buttonRadius,
              enabled: _canSave,
              onPressed: _save,
              child: Text(creating ? '创建' : '保存'),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              UiInput(
                controller: _name,
                filled: true,
                controlSize: UiControlSize.prominent,
                style: Theme.of(context).textTheme.bodyLarge,
                autofocus: true,
                placeholder: const Text('收藏夹名称'),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _save(),
              ),
              if (_error case final message?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
