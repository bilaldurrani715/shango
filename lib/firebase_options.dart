import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

/// Web Firebase configuration for ShanGo (project: shango-46a70).
/// Android continues to use `android/app/google-services.json` automatically.
class WebFirebaseOptions {
  static FirebaseOptions get web => const FirebaseOptions(
        apiKey: 'AIzaSyDJKD0c-Ty0Nrn0nPBSNAWQ6DyzonCXB_w',
        appId: '1:40070742970:web:0950ba17eb84b2b1c71383',
        messagingSenderId: '40070742970',
        projectId: 'shango-46a70',
        authDomain: 'shango-46a70.firebaseapp.com',
        storageBucket: 'shango-46a70.firebasestorage.app',
      );

  static FirebaseOptions? get currentPlatformOrNull => kIsWeb ? web : null;
}
