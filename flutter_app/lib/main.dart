import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'data/datasources/flixbox_http_client.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/playback_repository.dart';
import 'data/repositories/storage_repository.dart';
import 'presentation/providers/app_provider.dart';
import 'presentation/providers/home_provider.dart';
import 'presentation/providers/live_tv_provider.dart';
import 'presentation/providers/ott_platform_provider.dart';
import 'presentation/screens/main_shell_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.bgDark,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // SOLID Dependency Injection root
  final httpClient = FlixBoxHttpClient();
  final IStorageRepository storageRepo = SharedPreferencesStorageRepository();
  final ICatalogRepository catalogRepo = CatalogRepositoryImpl(httpClient);
  final IPlaybackRepository playbackRepo = PlaybackRepositoryImpl(httpClient);

  runApp(
    MultiProvider(
      providers: [
        Provider<IStorageRepository>.value(value: storageRepo),
        Provider<ICatalogRepository>.value(value: catalogRepo),
        Provider<IPlaybackRepository>.value(value: playbackRepo),
        ChangeNotifierProvider<AppProvider>(
          create: (_) => AppProvider(storageRepo, catalogRepo),
        ),
        ChangeNotifierProvider<HomeProvider>(
          create: (_) => HomeProvider(catalogRepo),
        ),
        ChangeNotifierProvider<OttPlatformProvider>(
          create: (_) => OttPlatformProvider(catalogRepo),
        ),
        ChangeNotifierProvider<LiveTvProvider>(
          create: (_) => LiveTvProvider(catalogRepo),
        ),
      ],
      child: const FlixBoxApp(),
    ),
  );
}

class FlixBoxApp extends StatelessWidget {
  const FlixBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      // Android TV & Desktop D-pad remote Select key mapping
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
      },
      child: MaterialApp(
        title: 'FlixBox',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.buildDarkTheme(),
        home: const MainShellScreen(),
      ),
    );
  }
}
