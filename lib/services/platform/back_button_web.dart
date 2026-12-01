import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

NavigatorObserver backButtonObserver() => _HistoryObserver();

class _HistoryObserver extends NavigatorObserver {
  _HistoryObserver() {
    web.window.addEventListener('popstate', _onPopState.toJS);
  }

  /// Routes above the first screen that have a history entry.
  int _depth = 0;

  /// The browser already went back; do not go back again when the route pops.
  bool _poppingFromBrowser = false;

  /// We called history.back() ourselves; ignore the popstate it causes.
  int _ignorePops = 0;

  void _onPopState(web.Event _) {
    if (_ignorePops > 0) {
      _ignorePops--;
      return;
    }
    if (_depth == 0) return; // first screen: let the browser leave the app
    final nav = navigator;
    if (nav == null) return;
    _poppingFromBrowser = true;
    nav.maybePop().then((popped) {
      if (!popped) {
        // The screen refused to close (e.g. unsaved work): restore the entry.
        _poppingFromBrowser = false;
        web.window.history.pushState(null, '', null);
      }
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) return; // the app's first screen
    _depth++;
    web.window.history.pushState(null, '', null);
  }

  void _closed() {
    if (_depth == 0) return;
    _depth--;
    if (_poppingFromBrowser) {
      _poppingFromBrowser = false;
    } else {
      // Closed inside the app (back arrow, Simpan, swipe down): drop its entry.
      _ignorePops++;
      web.window.history.back();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed();
}
