import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'backend_config.dart';
import 'screens/login_screen.dart';
import 'services/backend.dart';
import 'services/platform/back_button.dart';
import 'screens/shell.dart';
import 'store.dart';
import 'theme.dart';

/// The demo (example company, data kept on the device) opens with `?demo`
/// in the address, or when built with --dart-define=DEMO=true.
bool get demoMode => Uri.base.queryParameters.containsKey('demo') || const bool.fromEnvironment('DEMO');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Backend? backend;
  if (!demoMode) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabasePublishableKey);
    backend = SupabaseBackend(Supabase.instance.client);
  }
  final store = HrStore(backend: backend);
  await store.load();
  // Catch up with changes made on other phones while this one was asleep.
  AppLifecycleListener(onResume: () => store.refresh());
  runApp(PejabatHrApp(store: store));
}

class PejabatHrApp extends StatelessWidget {
  PejabatHrApp({super.key, required this.store});
  final HrStore store;
  final NavigatorObserver _back = backButtonObserver();

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: store,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => MaterialApp(
          title: 'Amin Studio HR',
          themeMode: switch (store.themeChoice) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          debugShowCheckedModeBanner: false,
          navigatorObservers: [_back],
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: const _Root(),
        ),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (!store.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: store.me == null
          ? const LoginScreen()
          : Shell(key: ValueKey(store.currentUserId)),
    );
  }
}
