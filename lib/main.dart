// Bey Arena test app: local data, simulated parts, no sign-in, no uploads.
import 'package:beyblade_simulator/feautres/bey_arena/bey_arena.dart';
import 'package:beyblade_simulator/feautres/bey_arena/test_env/fixture_parts_source.dart';
import 'package:beyblade_simulator/feautres/bey_arena/test_env/hive_arena_key_value.dart';
import 'package:beyblade_simulator/feautres/bey_arena/test_env/local_arena_store.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  BeyArenaDependencies.init(
    BeyArenaSetup(
      environment: ArenaEnvironment.test,
      partsSource: fixturePartsSource,
      profileStore: (_) => LocalArenaStore(HiveArenaKeyValue()),
    ),
  );
  runApp(const ArenaTestApp());
}

class ArenaTestApp extends StatelessWidget {
  const ArenaTestApp({super.key});

  static final _router = GoRouter(
    initialLocation: BeyArenaRoutes.hub,
    routes: [...BeyArenaRoutes.routes],
  );

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Bey Arena Test',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.indigo,
      brightness: Brightness.dark,
      useMaterial3: true,
    ),
    routerConfig: _router,
  );
}
