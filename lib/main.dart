import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/constants.dart';
import 'app/demo_preview.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'firebase_options.dart';

bool _firebaseInitFailed = false;
bool _supabaseInitFailed = false;

bool get useDemoMode =>
    AppConstants.demoPreview || _firebaseInitFailed || _supabaseInitFailed;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!AppConstants.demoPreview) {
    await _initServices();
  }

  runApp(
    ProviderScope(
      overrides: useDemoMode ? demoPreviewOverrides : const [],
      child: const DiuReportBoxApp(),
    ),
  );
}

Future<void> _initServices() async {
  // 1. Firebase
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint('[Firebase] Initialized successfully.');
  } catch (e) {
    debugPrint('[Firebase] Initialization failed: $e');
    debugPrint('[App] Falling back to demo preview mode.');
    _firebaseInitFailed = true;
    return;
  }

  // 2. Supabase
  if (AppConstants.supabaseUrl.isEmpty ||
      AppConstants.supabaseAnonKey.isEmpty) {
    debugPrint(
      '[Supabase] Not configured; pass SUPABASE_URL and SUPABASE_ANON_KEY.',
    );
    debugPrint('[App] Falling back to demo preview mode.');
    _supabaseInitFailed = true;
    return;
  }

  try {
    await Supabase.initialize(
      url: AppConstants.supabaseUrl,
      publishableKey: AppConstants.supabaseAnonKey,
      accessToken: () async {
        return await FirebaseAuth.instance.currentUser?.getIdToken();
      },
    );
    debugPrint('[Supabase] Initialized successfully.');
  } catch (e) {
    debugPrint('[Supabase] Initialization failed: $e');
    debugPrint('[App] Falling back to demo preview mode.');
    _supabaseInitFailed = true;
  }
}

class DiuReportBoxApp extends ConsumerWidget {
  const DiuReportBoxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
