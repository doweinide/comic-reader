part of 'online_page.dart';

const _pill = BorderRadius.all(Radius.circular(32));

// Keep the scrollbar at the viewport edge, with header and content aligned.
double _gutter(BuildContext context, double width, double limit) =>
    ((width - limit) / 2).clamp(
      appPageHorizontalGutter(context),
      double.infinity,
    );

class _PageInset extends StatelessWidget {
  const _PageInset({required this.child, this.limit = 1200});
  final Widget child;
  final double limit;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _gutter(context, constraints.maxWidth, limit),
      ),
      child: child,
    ),
  );
}

class _OnlineScroll extends StatelessWidget {
  const _OnlineScroll({
    super.key,
    this.controller,
    this.limit = 1200,
    required this.slivers,
  });
  final ScrollController? controller;
  final double limit;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final inset = _gutter(context, constraints.maxWidth, limit);
      return CustomScrollView(
        controller: controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 6, inset, 36),
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
        ],
      );
    },
  );
}

class _OnlineFrame extends StatelessWidget {
  const _OnlineFrame({
    required this.title,
    required this.child,
    this.action,
    this.search,
    this.limit = 1200,
  });
  final String title;
  final Widget child;
  final Widget? action, search;
  final double limit;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width <= appCompactNavigationWidth;
    final inline =
        search != null &&
        width >= 800 &&
        MediaQuery.textScalerOf(context).scale(16) <= 22;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PageInset(
              limit: limit,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: compact ? 0 : 6),
                child: AppPageHeader(
                  title: title,
                  showSearch: false,
                  showTheme: false,
                  leading: Tooltip(
                    message: '返回',
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.arrowLeft),
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go(AppRoutes.library),
                    ),
                  ),
                  actions: [
                    if (inline)
                      SizedBox(
                        width: (width * .42).clamp(300, 500),
                        child: search,
                      ),
                    ?action,
                  ],
                ),
              ),
            ),
            if (!inline && search != null)
              _PageInset(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: search,
                ),
              ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _OnlineSearch extends StatelessWidget {
  const _OnlineSearch({
    required this.controller,
    required this.hint,
    required this.onSearch,
    this.focus,
  });
  final TextEditingController controller;
  final FocusNode? focus;
  final String hint;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      Expanded(
        child: UiSearchField(
          hint: hint,
          compactHint: '书名',
          focusNode: focus,
          backgroundGradient: UiSearchField.libraryGradient(context),
          control: FTextFieldControl.managed(controller: controller),
          onSubmitted: (_) => onSearch?.call(),
        ),
      ),
      UiButton(
        onPressed: onSearch,
        borderRadius: _pill,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: const Text('搜索'),
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    this.expanded = false,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final bool selected, expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: UiButton.ghost(
        size: UiControlSize.compact,
        expands: expanded,
        padding: expanded
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 5)
            : null,
        foregroundColor: selected ? colors.primary : colors.onSurfaceVariant,
        backgroundColor: selected
            ? colors.primary.withValues(alpha: .09)
            : null,
        borderRadius: _pill,
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.backdrop});
  final Widget? backdrop;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return AppSurface(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          if (backdrop != null)
            Positioned.fill(child: IgnorePointer(child: backdrop)),
          Padding(
            padding: EdgeInsets.all(
              MediaQuery.sizeOf(context).width <= appCompactNavigationWidth
                  ? 16
                  : 24,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.action, this.count});
  final String text;
  final int? count;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stack =
                action != null &&
                constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(290);
            final label = Row(
              spacing: 8,
              children: [
                Flexible(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (count != null)
                  Text(
                    '$count',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            );
            return stack
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [label, action!],
                  )
                : Row(
                    spacing: 8,
                    children: [
                      Expanded(child: label),
                      ?action,
                    ],
                  );
          },
        ),
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Column(
          spacing: 10,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.colorScheme.primary.withValues(alpha: .07),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Icon(icon, size: 32, color: theme.colorScheme.primary),
              ),
            ),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: UiLoading()),
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry(this.error, this.retry);
  final String error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(error)),
          UiButton.outline(onPressed: retry, child: const Text('重试')),
        ],
      ),
    ),
  );
}
