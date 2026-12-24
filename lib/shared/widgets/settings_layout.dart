import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'app_content_row.dart';
import 'app_icons.dart';
import 'app_page_layout.dart';
import 'app_ui.dart';

/// Fixed title above the scroll viewport. Desktop uses the shell's back button.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.backRoute,
    this.onBack,
    this.actions,
  });

  final String title;
  final Widget body;
  final String? backRoute;
  final VoidCallback? onBack;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mobile =
        AppNavigationScope.maybeOf(context) != AppNavigationLayout.desktop;
    final background = mobile ? theme.colorScheme.surface : Colors.transparent;
    final fallback = backRoute;
    void navigateBack() {
      if (context.canPop()) {
        context.pop();
      } else if (fallback != null) {
        context.go(fallback);
      }
    }

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        toolbarHeight: math.max(
          56,
          MediaQuery.textScalerOf(context).scale(19) * 1.4 + 12,
        ),
        leadingWidth: 48,
        leading: mobile
            ? IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(AppIcons.chevronLeft, size: 20),
                onPressed: onBack ?? (fallback == null ? null : navigateBack),
              )
            : null,
        actions: actions,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      body: body,
    );
  }
}

/// Flat, clipped surface shared by settings lists and their detail pages.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.child,
    this.title,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.color,
  });

  final Widget child;
  final String? title;
  final EdgeInsetsGeometry padding, margin;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = Material(
      color: color ?? theme.cardColor,
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
    return Padding(
      padding: margin,
      child: title == null
          ? group
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
                  child: Semantics(
                    header: true,
                    child: Text(title!, style: theme.textTheme.bodySmall),
                  ),
                ),
                group,
              ],
            ),
    );
  }
}

class SettingsGroupHeader extends StatelessWidget {
  const SettingsGroupHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 12,
                height: 1.5,
                color: colors.onSurfaceVariant.withValues(alpha: .83),
              ),
            ),
          ),
        ),
        Divider(height: 1, thickness: 0.5, color: colors.outlineVariant),
      ],
    );
  }
}

class SettingsMenuRow extends StatelessWidget {
  const SettingsMenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppContentRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      leading: Icon(icon, size: 20, color: colors.onSurface),
      title: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 15,
          height: 1.35,
          fontWeight: FontWeight.w400,
        ),
      ),
      subtitle: subtitle,
      trailing: Icon(
        AppIcons.chevronRight,
        size: 14,
        color: colors.onSurfaceVariant.withValues(alpha: .55),
      ),
      onTap: onTap,
    );
  }
}

class SettingsLink extends StatelessWidget {
  const SettingsLink(
    this.label, {
    super.key,
    required this.onTap,
    this.value,
    this.subtitle,
  });

  final String label;
  final String? value, subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => AppContentRow(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        borderRadius: BorderRadius.zero,
        enabled: onTap != null,
        title: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 15,
            height: 1.4,
          ),
        ),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value != null) ...[
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .45,
                ),
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Icon(
              AppIcons.chevronRight,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .6),
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Select a value from the entire row, keeping the current value in the list.
class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice(
    this.label, {
    super.key,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Iterable<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => UiMenu(
    menuAnchor: AlignmentDirectional.topEnd,
    childAnchor: AlignmentDirectional.bottomEnd,
    items: [
      for (final option in values)
        UiMenuItem(
          child: Text(labelOf(option)),
          selected: option == value,
          onPressed: onChanged == null ? null : () => onChanged!(option),
        ),
    ],
    builder: (_, menu) => SettingsLink(
      label,
      value: labelOf(value),
      onTap: onChanged == null ? null : menu.toggle,
    ),
  );
}
