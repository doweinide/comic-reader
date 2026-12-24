import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/files/presentation/providers/privacy_providers.dart';
import '../../features/library/presentation/providers/library_providers.dart';
import 'app_router.dart';
import 'route_names.dart';

final appNavigationHistoryProvider = Provider<AppNavigationHistory>((ref) {
  final history = AppNavigationHistory(
    ref.watch(goRouterProvider),
    canRecord: () => !ref.read(privacyFolderUnlockedProvider),
    canRestore: (matches) async {
      final ids = <int>{};
      var privateFolder = false;
      void visit(List<RouteMatchBase> routes, Map<String, String> parameters) {
        for (final match in routes) {
          switch (match) {
            case ImperativeRouteMatch(:final matches):
              visit(matches.matches, matches.pathParameters);
            case ShellRouteMatch(:final matches):
              visit(matches, parameters);
            case RouteMatch(:final route):
              privateFolder |= route.path == AppRoutes.privacyFolder;
              for (final key in ['comicId', 'resultId']) {
                if (int.tryParse(parameters[key] ?? '') case final id?) {
                  ids.add(id);
                }
              }
          }
        }
      }

      visit(matches.matches, matches.pathParameters);
      if (privateFolder) return false;
      for (final id in ids) {
        final book = await ref.read(comicRepositoryProvider).getComic(id);
        if (book.dataOrNull?.isPrivate != false) return false;
      }
      return true;
    },
  );
  ref.listen(privacyFolderUnlockedProvider, (_, _) => history.clear());
  ref.onDispose(history.dispose);
  return history;
});

/// Keeps a session history of committed routes, including pushed routes and
/// their arguments. Dialogs remain on the Navigator's own stack.
class AppNavigationHistory {
  AppNavigationHistory(
    this._router, {
    required this._canRecord,
    required this._canRestore,
  }) : _current = _router.routerDelegate.currentConfiguration {
    _reset();
    _router.routerDelegate.addListener(_routeChanged);
  }

  final GoRouter _router;
  final bool Function() _canRecord;
  final Future<bool> Function(RouteMatchList) _canRestore;
  static const _capacity = 80;
  final _entries = <RouteMatchList>[];
  RouteMatchList _current;
  int _index = -1;
  ({int index, RouteMatchList configuration})? _restore;
  bool _busy = false;
  bool _disposed = false;

  bool get canGoBack => _index > 0;

  void _reset() {
    _entries.clear();
    _index = -1;
    if (_current.isNotEmpty && !_current.isError && _canRecord()) {
      _entries.add(_current);
      _index = 0;
    }
  }

  void clear() {
    _restore = null;
    _reset();
  }

  void dispose() {
    _disposed = true;
    _router.routerDelegate.removeListener(_routeChanged);
    _entries.clear();
  }

  void _routeChanged() {
    final previous = _current;
    final next = _router.routerDelegate.currentConfiguration;
    if (next == previous) return;
    _current = next;
    final restore = _restore;
    _restore = null;
    if (next.isError || !_canRecord()) {
      _reset();
      return;
    }
    if (restore != null && next == restore.configuration) {
      _index = restore.index;
      _entries[_index] = next;
      return;
    }
    final last = previous.lastOrNull;
    if (_index >= 0 && last != null && previous.remove(last) == next) {
      // A normal Navigator pop also makes the visited page available to Forward.
      final previousIndex = _index == 0
          ? -1
          : _entries.lastIndexWhere(
              (entry) => _samePage(entry, next),
              _index - 1,
            );
      if (previousIndex != -1) {
        _index = previousIndex;
        _entries[_index] = next;
      } else {
        _entries.insert(_index, next);
        if (_entries.length > _capacity) {
          _entries.removeAt(_index == 0 ? _entries.length - 1 : 0);
          if (_index > 0) _index--;
        }
      }
      return;
    }
    if (_index + 1 < _entries.length) {
      _entries.removeRange(_index + 1, _entries.length);
    }
    if (_entries.length == _capacity) _entries.removeAt(0);
    _entries.add(next);
    _index = _entries.length - 1;
  }

  Future<bool> back() => _navigate(() async {
    final route = _focusedRoute;
    if (route != null && route.settings is! Page) {
      return await route.navigator?.maybePop() ?? false;
    }
    final canPop = _router.canPop();
    if (canPop &&
        (!canGoBack ||
            route?.popDisposition == RoutePopDisposition.doNotPop ||
            _samePage(_entries[_index - 1], _current.remove(_current.last))) &&
        await _router.routerDelegate.popRoute()) {
      return true;
    }
    if (await _restoreAt(-1)) return true;
    return canPop && await _router.routerDelegate.popRoute();
  });

  Future<bool> forward() => _navigate(() async {
    final route = _focusedRoute;
    if (route != null &&
        (route.settings is! Page ||
            route.popDisposition == RoutePopDisposition.doNotPop)) {
      return false;
    }
    return _restoreAt(1);
  });

  ModalRoute<Object?>? get _focusedRoute {
    final context = FocusManager.instance.primaryFocus?.context;
    final route = context != null ? ModalRoute.of(context) : null;
    return route?.isCurrent == true ? route : null;
  }

  static bool _samePage(RouteMatchList first, RouteMatchList second) {
    final firstLeaf = first.lastOrNull;
    final secondLeaf = second.lastOrNull;
    if (firstLeaf?.pageKey != secondLeaf?.pageKey || first.uri != second.uri) {
      return false;
    }
    if (firstLeaf is ImperativeRouteMatch &&
        secondLeaf is ImperativeRouteMatch) {
      return firstLeaf.matches == secondLeaf.matches;
    }
    return first.extra == second.extra;
  }

  Future<bool> _navigate(Future<bool> Function() action) async {
    if (_disposed || _busy || _restore != null || _current.isEmpty) return true;
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

  Future<bool> _restoreAt(int direction) async {
    final origin = _current;
    var target = _index + direction;
    while (_canRecord() && target >= 0 && target < _entries.length) {
      final saved = _entries[target];
      final allowed = await _canRestore(saved);
      if (_disposed ||
          origin != _current ||
          !_canRecord() ||
          target >= _entries.length ||
          !identical(saved, _entries[target])) {
        return true;
      }
      if (allowed) {
        final configuration = _reopenCompletedRoutes(saved);
        final restore = (index: target, configuration: configuration);
        _restore = restore;
        _router.restore(configuration);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (restore == _restore) _restore = null;
        });
        return true;
      }
      _entries.removeAt(target);
      if (target < _index) _index--;
      target = _index + direction;
    }
    return false;
  }

  // A route brought back with Forward needs a fresh push completion future.
  // Keep the page keys and the other routes in the stack intact.
  RouteMatchList _reopenCompletedRoutes(RouteMatchList configuration) {
    final active = <ValueKey<String>, ImperativeRouteMatch>{};
    void collect(List<RouteMatchBase> routes) {
      for (final route in routes) {
        if (route is ImperativeRouteMatch) {
          active[route.pageKey] = route;
        } else if (route is ShellRouteMatch) {
          collect(route.matches);
        }
      }
    }

    collect(_current.matches);
    RouteMatchBase reopen(RouteMatchBase match) {
      if (match is ImperativeRouteMatch && match.completer.isCompleted) {
        final existing = active[match.pageKey];
        if (existing != null && existing.matches == match.matches) {
          return existing;
        }
        return ImperativeRouteMatch(
          pageKey: match.pageKey,
          matches: match.matches,
          completer: Completer<Object?>(),
        );
      }
      if (match is ShellRouteMatch) {
        final routes = match.matches.map(reopen).toList();
        return ShellRouteMatch(
          route: match.route,
          matches: routes,
          matchedLocation: match.matchedLocation,
          pageKey: match.pageKey,
          navigatorKey: match.navigatorKey,
        );
      }
      return match;
    }

    return RouteMatchList(
      matches: configuration.matches.map(reopen).toList(),
      uri: configuration.uri,
      pathParameters: configuration.pathParameters,
      extra: configuration.extra,
      error: configuration.error,
    );
  }
}
