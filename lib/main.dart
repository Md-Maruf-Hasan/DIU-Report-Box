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

bool get useDemoMode => AppConstants.demoPreview;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  debugPrint('[App] demoPreview = ${AppConstants.demoPreview}');

  if (!AppConstants.demoPreview) {
    final error = await _initServices();
    if (error != null) {
      debugPrint('[App] $error');
      runApp(StartupErrorApp(message: error));
      return;
    }
  }

  runApp(
    ProviderScope(
      overrides: useDemoMode ? demoPreviewOverrides : const [],
      child: const DiuReportBoxApp(),
    ),
  );
}

/// Returns null on success, or a description of what failed.
Future<String?> _initServices() async {
  // 1. Firebase
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint('[Firebase] Initialized successfully.');
  } catch (e) {
    return 'Firebase initialization failed:\n$e';
  }

  // 2. Supabase
  if (AppConstants.supabaseUrl.isEmpty ||
      AppConstants.supabaseAnonKey.isEmpty) {
    return 'Supabase URL or key is empty. Check constants.dart.';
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
    return 'Supabase initialization failed:\n$e';
  }

  return null;
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SelectableText(message),
          ),
        ),
      ),
    );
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

  Future<void> checkSupabaseAuth() async {
    try {
      final result = await Supabase.instance.client.rpc('get_auth_info');

      debugPrint('========== AUTH DIAGNOSTIC ==========');
      debugPrint('UID: ${result['uid']}');
      debugPrint('ROLE: ${result['role']}');
      debugPrint('ISSUER: ${result['issuer']}');
      debugPrint('=====================================');
    } catch (e) {
      debugPrint('[Auth Diagnostic Error] $e');
    }
  }
}
