import 'package:flutter/widgets.dart';

// Flutter web already maps the browser / Android back button to
// Navigator.maybePop (single-entry browser history), so no extra history
// handling is needed here.
NavigatorObserver backButtonObserver() => NavigatorObserver();
