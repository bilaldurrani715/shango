import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'firebase_options.dart';
import 'services/notification_service.dart';
import 'services/connectivity_service.dart';
import 'services/app_version_service.dart';
import 'theme.dart';
import 'screens/auth.dart';
import 'screens/web_admin_gate.dart';
import 'widgets/app_update_gate.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: WebFirebaseOptions.currentPlatformOrNull,
    );
    if (!kIsWeb) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    }
    await FirebaseAnalytics.instance.logAppOpen();
    await NotificationService().initialize(navKey: appNavigatorKey);
    ConnectivityService().initialize();
    await AppVersionService.initialize();
    debugPrint('Firebase & App Services successfully initialized!');
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }
  runApp(const ShanGoApp());
}

class ShanGoApp extends StatelessWidget {
  const ShanGoApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ShanGo',
        debugShowCheckedModeBanner: false,
        navigatorKey: appNavigatorKey,
        theme: appTheme(),
        builder: (context, child) => AppUpdateGate(
          child: child ?? const SizedBox.shrink(),
        ),
        home: kIsWeb ? const WebAdminGate() : const SplashScreen(),
      );
}
