import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/app_info.dart';
import 'core/theme.dart';
import 'models/app_settings.dart';
import 'state/app_controller.dart';
import 'ui/pages/shell_page.dart';

/// 应用根：主题、中文 Material 本地化、Provider 与 Shell。
class Mg07App extends StatefulWidget {
  const Mg07App({super.key, this.controller});

  /// 用于测试/预览时注入；正常启动为 null，由 App 自己创建并在销毁时释放。
  final AppController? controller;

  @override
  State<Mg07App> createState() => _Mg07AppState();
}

class _Mg07AppState extends State<Mg07App> {
  late final AppController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.init();
    });
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppController>.value(
      value: _controller,
      child: Consumer<AppController>(
        builder: (context, controller, _) {
          final pref = controller.settings.theme;
          final themeMode = switch (pref) {
            AppThemePreference.system => ThemeMode.system,
            AppThemePreference.dark => ThemeMode.dark,
            AppThemePreference.light => ThemeMode.light,
          };
          return MaterialApp(
            title: AppInfo.name,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: themeMode,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const <Locale>[
              Locale('zh', 'CN'),
              Locale('en', 'US'),
            ],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const ShellPage(),
          );
        },
      ),
    );
  }
}
