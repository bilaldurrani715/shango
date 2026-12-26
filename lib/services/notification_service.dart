import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/vehicle_catalog.dart';
import '../screens/admin_panel.dart';
import '../screens/incoming_ride_screen.dart';
import '../screens/intercity_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/rider.dart';

/// Top-level background message handler for FCM (invoked by OS in background and terminated states)
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  debugPrint('FCM Background message received: ${message.messageId}, data: ${message.data}');

  final type = message.data['type'];
  final rideId = message.data['ride_request_id'] ?? message.data['rideId'];

  final localNotifications = FlutterLocalNotificationsPlugin();
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosInit = DarwinInitializationSettings();
  const initSettings = InitializationSettings(android: androidInit, iOS: iosInit);
  await localNotifications.initialize(initSettings);

  final androidPlugin = localNotifications.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (androidPlugin != null) {
    await androidPlugin.createNotificationChannel(NotificationService.rideRequestChannel);
  }

  if (type == 'NEW_RIDE_REQUEST' && rideId != null) {
    final reqVehicle = (message.data['vehicle_type'] ?? message.data['requested_vehicle_type'])?.toString();
    final isMatchingRider = await NotificationService.isCurrentUserMatchingRider(reqVehicle);
    if (!isMatchingRider) {
      debugPrint('FCM Background: Ignoring NEW_RIDE_REQUEST (vehicle mismatch or not a rider).');
      return;
    }
    final fare = message.data['estimated_fare'] ?? '300';
    final pickup = message.data['pickup_address'] ?? 'Nearby Pickup';
    final drop = message.data['drop_address'] ?? 'Destination';
    final distKm = message.data['distance_km'] ?? '2.0';
    final vehicle = (message.data['vehicle_label'] ?? message.data['vehicle_type'] ?? 'Ride').toString();
    final notifId = (rideId.hashCode.abs()) % 1000000;

    final androidDetails = NotificationService.buildRideRequestAndroidDetails(
      vehicleLabel: vehicle,
      pickup: pickup,
      drop: drop,
      fare: fare,
      distanceKm: distKm,
    );

    await localNotifications.show(
      notifId,
      'NEW ${vehicle.toUpperCase()} REQUEST! (PKR $fare)',
      'A passenger nearby is requesting a $vehicle. Tap to view and accept.',
      NotificationDetails(android: androidDetails),
      payload: 'ride:$rideId',
    );
  } else if ((type == 'RIDE_CANCELLED' || type == 'RIDE_NO_LONGER_AVAILABLE') && rideId != null) {
    final notifId = (rideId.hashCode.abs()) % 1000000;
    await localNotifications.cancel(notifId);
  }
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  /// Global navigator key for notification click routing from any app state
  static GlobalKey<NavigatorState>? navigatorKey;

  /// Stream for foreground incoming ride alerts
  static final StreamController<Map<String, dynamic>> incomingRideStream =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Stream for live web in-browser admin alert banners
  static final StreamController<Map<String, dynamic>> webAlertStream =
      StreamController<Map<String, dynamic>>.broadcast();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  /// Standard app alert channel (v3 ensures fresh sound settings on existing installs)
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'shango_alerts_v3',
    'ShanGo Ride & Trip Alerts',
    description: 'High priority push alerts for bookings, assignments, and account status.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    audioAttributesUsage: AudioAttributesUsage.notification,
  );

  /// Dedicated high-priority ride requests notification channel with custom sound & strong vibration (v3)
  static final AndroidNotificationChannel rideRequestChannel = AndroidNotificationChannel(
    'shango_ride_requests_v3',
    'Shango Ride Requests',
    description: 'Urgent incoming passenger ride requests with high priority alert sound and vibration.',
    importance: Importance.max,
    playSound: true,
    sound: const RawResourceAndroidNotificationSound('ride_request'),
    enableVibration: true,
    vibrationPattern: Int64List.fromList([0, 1000, 500, 1000, 500, 1500]),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  );

  bool _isInitialized = false;
  StreamSubscription? _liveNotifSub;
  final Set<String> _shownNotificationIds = {};

  static AndroidNotificationDetails buildRideRequestAndroidDetails({
    required String vehicleLabel,
    required String pickup,
    required String drop,
    required String fare,
    required String distanceKm,
  }) {
    return AndroidNotificationDetails(
      rideRequestChannel.id,
      rideRequestChannel.name,
      channelDescription: rideRequestChannel.description,
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: const RawResourceAndroidNotificationSound('ride_request'),
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 1000, 500, 1000, 500, 1500]),
      category: AndroidNotificationCategory.call,
      visibility: NotificationVisibility.public,
      fullScreenIntent: true,
      timeoutAfter: 90000,
      icon: '@mipmap/ic_launcher',
      color: const Color(0xFFF4C20D),
      styleInformation: BigTextStyleInformation(
        'Vehicle: $vehicleLabel\nPickup: $pickup\nDestination: $drop\nFare: PKR $fare (Cash) • $distanceKm km\nTap to view and accept.',
      ),
    );
  }

  /// Check whether the currently authenticated user is an active driver (`role == 'rider'`).
  /// Uses a short server timeout with local Firestore cache fallback so Doze/lock-screen
  /// background isolates do not silently drop ride requests when network wakes slowly.
  static Future<bool> isCurrentUserRider() async {
    try {
      var uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        try {
          final user = await FirebaseAuth.instance
              .authStateChanges()
              .firstWhere((u) => u != null)
              .timeout(const Duration(milliseconds: 2500));
          uid = user?.uid;
        } catch (_) {}
      }
      if (uid == null) return false;
      final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
      DocumentSnapshot<Map<String, dynamic>> snap;
      try {
        snap = await docRef
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(const Duration(milliseconds: 2500));
      } catch (_) {
        snap = await docRef.get(const GetOptions(source: Source.cache));
      }
      if (!snap.exists) return false;
      final data = snap.data();
      return data?['role'] == 'rider' && data?['isSuspended'] != true;
    } catch (_) {
      return false;
    }
  }

  /// Check whether the currently authenticated user is an active driver whose vehicle matches [requestedVehicleType].
  static Future<bool> isCurrentUserMatchingRider(String? requestedVehicleType) async {
    try {
      var uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        try {
          final user = await FirebaseAuth.instance
              .authStateChanges()
              .firstWhere((u) => u != null)
              .timeout(const Duration(milliseconds: 2500));
          uid = user?.uid;
        } catch (_) {}
      }
      if (uid == null) return false;
      final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
      DocumentSnapshot<Map<String, dynamic>> snap;
      try {
        snap = await docRef
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(const Duration(milliseconds: 2500));
      } catch (_) {
        snap = await docRef.get(const GetOptions(source: Source.cache));
      }
      if (!snap.exists) return false;
      final data = snap.data();
      if (data?['role'] != 'rider' || data?['isSuspended'] == true) return false;
      final driverVehicle = data?['vehicleType']?.toString();
      return VehicleCatalog.matches(driverVehicle, requestedVehicleType);
    } catch (_) {
      return false;
    }
  }

  static String? _pendingType;
  static String? _pendingRef;
  static String? _pendingRawPayload;

  static bool get hasPendingNavigation =>
      (_pendingRawPayload != null && _pendingRawPayload!.isNotEmpty) ||
      (_pendingType != null && _pendingType!.isNotEmpty);

  static Future<void> consumePendingNavigation() async {
    final raw = _pendingRawPayload;
    final t = _pendingType;
    final r = _pendingRef;
    _pendingRawPayload = null;
    _pendingType = null;
    _pendingRef = null;

    if (raw != null && raw.isNotEmpty) {
      handleNotificationPayload(raw);
    } else if (t != null && t.isNotEmpty) {
      await navigateByNotificationData(type: t, referenceId: r);
    }
  }

  static String? activeIncomingRideScreenId;
  static String? _lastNavKey;
  static DateTime? _lastNavAt;
  static const MethodChannel _nativeIntentChannel =
      MethodChannel('com.jabirulabs.shango/notification_intent');

  static void _handleNativeIntentMap(Map<dynamic, dynamic>? rawMap, {required bool queueIfCold}) {
    if (rawMap == null || rawMap.isEmpty) return;
    final payload = rawMap['payload']?.toString();
    if (payload != null && payload.trim().isNotEmpty) {
      if (queueIfCold && navigatorKey?.currentState == null) {
        _pendingRawPayload = payload.trim();
      } else {
        handleNotificationPayload(payload.trim());
      }
      return;
    }
    final type = rawMap['type']?.toString();
    final refId = (rawMap['ride_request_id'] ??
            rawMap['rideId'] ??
            rawMap['booking_id'] ??
            rawMap['reference_id'] ??
            rawMap['referenceId'])
        ?.toString();
    if ((type != null && type.isNotEmpty) || (refId != null && refId.isNotEmpty)) {
      final resolvedType = (type != null && type.isNotEmpty)
          ? type
          : ((rawMap['ride_request_id'] != null || rawMap['rideId'] != null) ? 'NEW_RIDE_REQUEST' : 'general');
      if (queueIfCold && navigatorKey?.currentState == null) {
        _pendingType = resolvedType;
        _pendingRef = refId;
      } else {
        navigateByNotificationData(type: resolvedType, referenceId: refId);
      }
    }
  }

  /// Route user to the appropriate screen based on notification type & referenceId
  static Future<void> navigateByNotificationData({String? type, String? referenceId}) async {
    final t = (type ?? '').trim();
    final ref = (referenceId ?? '').trim();
    final dedupKey = '$t:$ref';
    final now = DateTime.now();
    if (_lastNavKey == dedupKey &&
        _lastNavAt != null &&
        now.difference(_lastNavAt!).inMilliseconds < 2500) {
      return;
    }
    _lastNavKey = dedupKey;
    _lastNavAt = now;

    var nav = navigatorKey?.currentState;
    for (int i = 0; i < 8 && nav == null; i++) {
      await Future.delayed(const Duration(milliseconds: 350));
      nav = navigatorKey?.currentState;
    }
    if (nav == null) {
      // Queue for HomeShell postFrameCallback if Navigator wasn't mounted yet
      _pendingType = t;
      _pendingRef = ref;
      return;
    }

    if (t == 'NEW_RIDE_REQUEST' || t == 'ride') {
      if (ref.isNotEmpty) {
        if (activeIncomingRideScreenId == ref) return;
        var uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid == null) {
          try {
            final u = await FirebaseAuth.instance
                .authStateChanges()
                .firstWhere((x) => x != null)
                .timeout(const Duration(milliseconds: 2500));
            uid = u?.uid;
          } catch (_) {}
        }
        if (uid != null && activeIncomingRideScreenId != ref) {
          activeIncomingRideScreenId = ref;
          nav
              .push(MaterialPageRoute(builder: (_) => IncomingRideRequestScreen(rideId: ref)))
              .whenComplete(() {
            if (activeIncomingRideScreenId == ref) {
              activeIncomingRideScreenId = null;
            }
          });
        }
      }
      return;
    }

    if (t == 'intercity_booking' || t == 'INTERCITY_NEW_BOOKING' || t == 'driver_declined_intercity') {
      nav.push(MaterialPageRoute(builder: (_) => const AdminPanelScreen(initialTabIndex: 4)));
      return;
    }

    if (t == 'driver_registered' || t == 'vehicle_change_request' || t == 'wallet_recharge_request') {
      nav.push(MaterialPageRoute(builder: (_) => const AdminPanelScreen(initialTabIndex: 1)));
      return;
    }

    if (t == 'role_switch_request') {
      nav.push(MaterialPageRoute(builder: (_) => const AdminPanelScreen(initialTabIndex: 3)));
      return;
    }

    if (t == 'admin' || t == 'trip_cancelled') {
      nav.push(MaterialPageRoute(builder: (_) => const NotificationsScreen(isAdminView: true)));
      return;
    }

    if (t == 'trip_assigned') {
      nav.push(MaterialPageRoute(builder: (_) => const RiderAssignedIntercityScreen()));
      return;
    }

    if (t == 'fare_confirmed' || t == 'trip_confirmed' || t == 'price_offer' || t == 'price_accepted') {
      nav.push(MaterialPageRoute(builder: (_) => const IntercityBookingScreen(initialTabIndex: 1)));
      return;
    }

    if (ref.isNotEmpty) {
      nav.push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    }
  }

  /// Parse encoded payload string ('type:referenceId') from local notifications and route
  static void handleNotificationPayload(String? rawPayload) {
    if (rawPayload == null || rawPayload.trim().isEmpty) return;
    final clean = rawPayload.trim();
    final colonIdx = clean.indexOf(':');
    if (colonIdx > 0) {
      final type = clean.substring(0, colonIdx);
      final ref = clean.substring(colonIdx + 1);
      navigateByNotificationData(type: type, referenceId: ref);
    } else {
      // Legacy bare ID defaults to incoming ride request
      navigateToIncomingRide(clean);
    }
  }

  /// Route user directly to IncomingRideRequestScreen when notification is clicked
  static void navigateToIncomingRide(String rideId) {
    if (rideId.isEmpty) return;
    final nav = navigatorKey?.currentState;
    if (nav != null) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => IncomingRideRequestScreen(rideId: rideId),
        ),
      );
    }
  }

  /// Initialize Push Notifications (FCM + Flutter Local Notifications)
  Future<void> initialize({GlobalKey<NavigatorState>? navKey}) async {
    if (navKey != null) {
      navigatorKey = navKey;
    }
    if (_isInitialized) return;
    if (kIsWeb) {
      _isInitialized = true;
      debugPrint('NotificationService initialized in Web mode (Firestore live alerts enabled).');
      return;
    }

    try {
      // 1. Request Push Notification permissions (Android 13+ & iOS)
      final settings = await _fcm.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: true,
        provisional: false,
        sound: true,
      );
      debugPrint('FCM Notification permission status: ${settings.authorizationStatus}');

      // 2. Setup Android & iOS local notification settings
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const initSettings = InitializationSettings(android: androidInit, iOS: iosInit);

      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          debugPrint('Notification clicked with payload: ${response.payload}');
          handleNotificationPayload(response.payload);
        },
      );

      // 3. Create high importance Android notification channels and request permission
      final androidPlugin = _localNotifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        try {
          await androidPlugin.deleteNotificationChannel('shango_ride_requests');
          await androidPlugin.deleteNotificationChannel('shango_ride_requests_v2');
          await androidPlugin.deleteNotificationChannel('shango_high_importance_channel');
        } catch (_) {}
        await androidPlugin.createNotificationChannel(_channel);
        await androidPlugin.createNotificationChannel(rideRequestChannel);
        await androidPlugin.requestNotificationsPermission();
        await androidPlugin.requestFullScreenIntentPermission();
      }

      // Listen for native Android MainActivity onNewIntent / launch notification taps
      _nativeIntentChannel.setMethodCallHandler((call) async {
        if (call.method == 'onNotificationIntent' && call.arguments is Map) {
          _handleNativeIntentMap(call.arguments as Map, queueIfCold: false);
        }
      });
      try {
        final initialNative = await _nativeIntentChannel.invokeMethod<Map>('consumeInitialIntent');
        _handleNativeIntentMap(initialNative, queueIfCold: true);
      } catch (_) {}

      // 4. Foreground FCM message listener
      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        final type = message.data['type'];
        final rideId = message.data['ride_request_id'] ?? message.data['rideId'];
        final refId = message.data['referenceId'] ?? message.data['reference_id'] ?? message.data['booking_id'] ?? rideId;

        if (type == 'NEW_RIDE_REQUEST' && rideId != null) {
          final reqVehicle = (message.data['vehicle_type'] ?? message.data['requested_vehicle_type'])?.toString();
          final isMatchingRider = await isCurrentUserMatchingRider(reqVehicle);
          if (!isMatchingRider) {
            debugPrint('Ignoring foreground NEW_RIDE_REQUEST (vehicle mismatch or not a rider).');
            return;
          }
          // Broadcast to active UI
          incomingRideStream.add(message.data);

          // Show heads-up notification with custom sound
          showRideRequestNotification(
            rideId: rideId,
            fare: message.data['estimated_fare'] ?? '300',
            pickup: message.data['pickup_address'] ?? 'Nearby Pickup',
            drop: message.data['drop_address'] ?? 'Destination',
            distanceKm: message.data['distance_km'] ?? '2.0',
            vehicleLabel: message.data['vehicle_label'] ?? message.data['vehicle_type'],
          );
        } else if ((type == 'RIDE_CANCELLED' || type == 'RIDE_NO_LONGER_AVAILABLE') && rideId != null) {
          cancelRideNotification(rideId);
          incomingRideStream.add({'type': type, 'rideId': rideId});
        } else {
          final notification = message.notification;
          if (notification != null) {
            final payload = (type != null && type.toString().isNotEmpty)
                ? '$type:${refId ?? ''}'
                : refId?.toString();
            showLocalNotification(
              title: notification.title ?? 'ShanGo Alert',
              body: notification.body ?? '',
              payload: payload,
            );
          }
        }
      });

      // 5. Setup top-level background message handler
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // 6. Monitor Token refresh
      _fcm.onTokenRefresh.listen((newToken) {
        final curUid = FirebaseAuth.instance.currentUser?.uid;
        if (curUid != null) {
          saveUserFcmToken(curUid, customToken: newToken);
        }
      });

      // Save token immediately on app launch if user is signed in
      final curUid = FirebaseAuth.instance.currentUser?.uid;
      if (curUid != null) {
        saveUserFcmToken(curUid);
      }

      // Automatically sync token on any auth state changes (login, switch account)
      FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user != null) {
          saveUserFcmToken(user.uid);
        }
      });

      // 7. Handle notification tap when app was opened from background
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final type = message.data['type']?.toString();
        final refId = (message.data['ride_request_id'] ??
                message.data['rideId'] ??
                message.data['booking_id'] ??
                message.data['reference_id'] ??
                message.data['referenceId'])
            ?.toString();
        navigateByNotificationData(type: type, referenceId: refId);
      });

      // 8. Queue notification tap when app was launched from terminated state via FCM
      final initialMessage = await _fcm.getInitialMessage();
      if (initialMessage != null) {
        _pendingType = initialMessage.data['type']?.toString();
        _pendingRef = (initialMessage.data['ride_request_id'] ??
                initialMessage.data['rideId'] ??
                initialMessage.data['booking_id'] ??
                initialMessage.data['reference_id'] ??
                initialMessage.data['referenceId'])
            ?.toString();
      }

      // 9. Queue notification tap when app was launched from terminated state via local notification
      final launchDetails = await _localNotifications.getNotificationAppLaunchDetails();
      if (launchDetails != null && launchDetails.didNotificationLaunchApp) {
        final payload = launchDetails.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          _pendingRawPayload = payload;
        }
      }

      _isInitialized = true;
      debugPrint('NotificationService initialized successfully with Push Channels & Ride Alert Audio!');
    } catch (e) {
      debugPrint('NotificationService initialization error: $e');
    }
  }

  /// Show dedicated high-priority incoming ride alert notification with custom sound
  Future<void> showRideRequestNotification({
    required String rideId,
    required String fare,
    required String pickup,
    required String drop,
    required String distanceKm,
    String? vehicleLabel,
  }) async {
    if (kIsWeb) return;
    try {
      final notifId = (rideId.hashCode.abs()) % 1000000;
      final vLabel = (vehicleLabel != null && vehicleLabel.isNotEmpty) ? vehicleLabel : 'Ride';
      final androidDetails = buildRideRequestAndroidDetails(
        vehicleLabel: vLabel,
        pickup: pickup,
        drop: drop,
        fare: fare,
        distanceKm: distanceKm,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBadge: true,
          sound: 'ride_request.wav',
        ),
      );

      await _localNotifications.show(
        notifId,
        'NEW ${vLabel.toUpperCase()} REQUEST! (PKR $fare)',
        'A passenger nearby is requesting a $vLabel. Tap to view and accept.',
        details,
        payload: 'ride:$rideId',
      );
    } catch (e) {
      debugPrint('Error displaying incoming ride notification: $e');
    }
  }

  /// Cancel active notification for a specific ride
  Future<void> cancelRideNotification(String rideId) async {
    try {
      final notifId = (rideId.hashCode.abs()) % 1000000;
      await _localNotifications.cancel(notifId);
    } catch (e) {
      debugPrint('Error cancelling ride notification: $e');
    }
  }

  /// Save FCM Device Token to Firestore users, deduplicate across accounts on the same phone,
  /// and keep online_riders clean for non-rider accounts.
  Future<void> saveUserFcmToken(String uid, {String? customToken}) async {
    if (kIsWeb) return;
    try {
      final token = customToken ?? await _fcm.getToken();
      if (token != null && token.isNotEmpty) {
        final batch = _firestore.batch();

        // Check current user role
        final userDoc = await _firestore.collection('users').doc(uid).get();
        final role = (userDoc.data()?['role'] as String?) ?? 'customer';

        // Remove this device token from any previous account that used this phone
        final staleUsers = await _firestore
            .collection('users')
            .where('fcmToken', isEqualTo: token)
            .get();
        for (final doc in staleUsers.docs) {
          if (doc.id != uid) {
            batch.set(
              doc.reference,
              {'fcmToken': FieldValue.delete()},
              SetOptions(merge: true),
            );
          }
        }

        final staleOnline = await _firestore
            .collection('online_riders')
            .where('fcmToken', isEqualTo: token)
            .get();
        for (final doc in staleOnline.docs) {
          if (doc.id != uid) {
            batch.set(
              doc.reference,
              {
                'fcmToken': FieldValue.delete(),
              },
              SetOptions(merge: true),
            );
          }
        }

        batch.set(
          _firestore.collection('users').doc(uid),
          {
            'fcmToken': token,
            'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        final onlineDoc = await _firestore.collection('online_riders').doc(uid).get();
        if (onlineDoc.exists) {
          if (role == 'rider') {
            batch.set(
              _firestore.collection('online_riders').doc(uid),
              {
                'fcmToken': token,
                'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true),
            );
          } else {
            batch.set(
              _firestore.collection('online_riders').doc(uid),
              {
                'isOnline': false,
                'fcmToken': FieldValue.delete(),
              },
              SetOptions(merge: true),
            );
          }
        }

        await batch.commit();
        debugPrint('Saved FCM Token for user $uid (role=$role): $token');
      }
    } catch (e) {
      debugPrint('Error saving FCM Token: $e');
    }
  }

  /// Show instant native status bar notification banner on device
  Future<void> showLocalNotification({
    int? id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb) return;
    try {
      final notifId = id ?? DateTime.now().millisecondsSinceEpoch.remainder(100000);
      final androidDetails = AndroidNotificationDetails(
        _channel.id,
        _channel.name,
        channelDescription: _channel.description,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        icon: '@mipmap/ic_launcher',
        styleInformation: BigTextStyleInformation(body),
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      final details = NotificationDetails(android: androidDetails, iOS: iosDetails);

      await _localNotifications.show(
        notifId,
        title,
        body,
        details,
        payload: payload,
      );
    } catch (e) {
      debugPrint('Error displaying local status bar notification: $e');
    }
  }

  /// Start live listener for instant status bar popups when new notifications are written to Firestore
  void startLiveNotificationListener(String uid, {bool isAdmin = false}) {
    _liveNotifSub?.cancel();
    final stream = isAdmin ? streamAdminNotifications() : streamUserNotifications(uid);
    final initTime = DateTime.now().subtract(const Duration(seconds: 10));

    _liveNotifSub = stream.listen((notifs) {
      for (final n in notifs) {
        final id = n['id'] as String?;
        final isRead = n['isRead'] == true;
        final createdAt = (n['createdAt'] as Timestamp?)?.toDate();

        if (id != null && !isRead && !_shownNotificationIds.contains(id)) {
          _shownNotificationIds.add(id);
          // Only pop up status bar if notification is newly created
          if (createdAt == null || createdAt.isAfter(initTime)) {
            final nType = (n['type'] ?? (isAdmin ? 'admin' : 'general')).toString();
            final refId = (n['referenceId'] ?? '').toString();
            final title = (n['title'] ?? 'ShanGo Alert').toString();
            final body = (n['body'] ?? '').toString();
            if (kIsWeb) {
              webAlertStream.add({
                'title': title,
                'body': body,
                'type': nType,
                'referenceId': refId,
              });
            } else {
              showLocalNotification(
                title: title,
                body: body,
                payload: '$nType:$refId',
              );
            }
          }
        }
      }
    });
  }

  /// Stop live notification listener
  void stopLiveNotificationListener() {
    _liveNotifSub?.cancel();
    _liveNotifSub = null;
  }

  // =========================================================================
  // FIRESTORE STREAMS & DATA METHODS
  // =========================================================================

  /// 1. Stream all notifications for a specific user sorted newest first
  Stream<List<Map<String, dynamic>>> streamUserNotifications(String uid) {
    return _firestore
        .collection('notifications')
        .where('recipientUid', isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
      list.sort((a, b) {
        final tA = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2020);
        final tB = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2020);
        return tB.compareTo(tA);
      });
      return list;
    });
  }

  /// 2. Stream unread count for badge indicators
  Stream<int> streamUnreadCount(String uid) {
    return _firestore
        .collection('notifications')
        .where('recipientUid', isEqualTo: uid)
        .where('isRead', isEqualTo: false)
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }

  /// 2b. Stream admin unread count
  Stream<int> streamAdminUnreadCount() {
    return _firestore
        .collection('notifications')
        .where('recipientRole', isEqualTo: 'admin')
        .where('isRead', isEqualTo: false)
        .snapshots()
        .map((snapshot) => snapshot.docs.length);
  }

  /// 3. Stream admin notifications
  Stream<List<Map<String, dynamic>>> streamAdminNotifications() {
    return _firestore
        .collection('notifications')
        .where('recipientRole', isEqualTo: 'admin')
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();
      list.sort((a, b) {
        final tA = (a['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2020);
        final tB = (b['createdAt'] as Timestamp?)?.toDate() ?? DateTime(2020);
        return tB.compareTo(tA);
      });
      return list;
    });
  }

  /// 4. Core send notification method
  Future<void> sendNotification({
    required String recipientUid,
    required String recipientRole, // 'rider', 'customer', 'admin'
    required String title,
    required String body,
    required String type, // 'trip_assigned', 'trip_confirmed', 'price_offer', 'role_switch', 'account_approved', 'general'
    String? referenceId,
    Map<String, dynamic>? extraData,
  }) async {
    try {
      await _firestore.collection('notifications').add({
        'recipientUid': recipientUid,
        'recipientRole': recipientRole,
        'title': title,
        'body': body,
        'type': type,
        'referenceId': referenceId,
        'extraData': extraData ?? {},
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error sending notification: $e');
    }
  }

  /// 5. Mark single notification as read
  Future<void> markAsRead(String notifId) async {
    try {
      await _firestore.collection('notifications').doc(notifId).update({'isRead': true});
    } catch (e) {
      debugPrint('Error marking notification read: $e');
    }
  }

  /// 6. Mark all notifications as read for a user or admin
  Future<void> markAllAsRead(String uid, {bool isAdmin = false}) async {
    try {
      final query = isAdmin
          ? await _firestore
              .collection('notifications')
              .where('recipientRole', isEqualTo: 'admin')
              .where('isRead', isEqualTo: false)
              .get()
          : await _firestore
              .collection('notifications')
              .where('recipientUid', isEqualTo: uid)
              .where('isRead', isEqualTo: false)
              .get();

      final batch = _firestore.batch();
      for (final doc in query.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error marking all notifications read: $e');
    }
  }

  // =========================================================================
  // HELPER TRIGGER METHODS FOR DRIVERS, PASSENGERS & ADMIN
  // =========================================================================

  /// Notify Driver: Scheduled Trip Assigned with Route, Fare, Commission & Net Payout
  Future<void> notifyDriverTripAssigned({
    required String driverUid,
    required String fromCity,
    required String toCity,
    required String date,
    required String time,
    required int fare,
    required double commissionPercent,
    required String bookingId,
    String? customerName,
    String? customerPhone,
  }) async {
    final double commAmount = fare * (commissionPercent / 100);
    final double netPayout = fare - commAmount;

    final title = '📅 New Scheduled Trip: $fromCity ➔ $toCity';
    final body = 'Departure: $date at $time\n'
        '• Total Fare: PKR $fare\n'
        '${commissionPercent <= 0 ? "• ShanGo Fee: PKR 0 (0% Promo - Zero Commission)" : "• ShanGo Fee (${commissionPercent.toInt()}%): PKR ${commAmount.toStringAsFixed(0)}"}\n'
        '• Your Net Earnings: PKR ${netPayout.toStringAsFixed(0)}\n'
        '${customerName != null ? "• Passenger: $customerName ($customerPhone)" : ""}';

    await sendNotification(
      recipientUid: driverUid,
      recipientRole: 'rider',
      title: title,
      body: body,
      type: 'trip_assigned',
      referenceId: bookingId,
      extraData: {
        'fromCity': fromCity,
        'toCity': toCity,
        'fare': fare,
        'commissionPercent': commissionPercent,
        'netPayout': netPayout,
        'bookingId': bookingId,
      },
    );
  }

  /// Notify Passenger: Driver Assigned & Trip Confirmed
  Future<void> notifyPassengerTripConfirmed({
    required String passengerUid,
    required String driverName,
    required String driverPhone,
    required String fromCity,
    required String toCity,
    required int fare,
    required String bookingId,
  }) async {
    final title = '🚖 Trip Confirmed: $fromCity ➔ $toCity';
    final body = 'Driver $driverName ($driverPhone) has been assigned for your journey.\nConfirmed Fare: PKR $fare.';

    await sendNotification(
      recipientUid: passengerUid,
      recipientRole: 'customer',
      title: title,
      body: body,
      type: 'trip_confirmed',
      referenceId: bookingId,
      extraData: {
        'fromCity': fromCity,
        'toCity': toCity,
        'fare': fare,
        'driverName': driverName,
        'driverPhone': driverPhone,
      },
    );
  }

  /// Notify Passenger: Admin Countered Price Offer
  Future<void> notifyPassengerCounterOffer({
    required String passengerUid,
    required int counterFare,
    required String fromCity,
    required String toCity,
    required String bookingId,
    String? adminMessage,
  }) async {
    final title = '🏷️ Price Offer: PKR $counterFare for $fromCity ➔ $toCity';
    final body = 'Admin proposed PKR $counterFare for your route.${adminMessage != null && adminMessage.isNotEmpty ? "\nNote: \"$adminMessage\"" : "\nOpen City to City to accept or decline."}';

    await sendNotification(
      recipientUid: passengerUid,
      recipientRole: 'customer',
      title: title,
      body: body,
      type: 'price_offer',
      referenceId: bookingId,
      extraData: {
        'counterFare': counterFare,
        'fromCity': fromCity,
        'toCity': toCity,
      },
    );
  }

  /// Notify Driver: Account Approved
  Future<void> notifyDriverAccountApproved({
    required String driverUid,
    required String driverName,
  }) async {
    final title = '🎉 Driver Account Approved!';
    final body = 'Hello $driverName, your ShanGo Driver Partner account is now verified. You can go online to receive rides and scheduled intercity trips.';

    await sendNotification(
      recipientUid: driverUid,
      recipientRole: 'rider',
      title: title,
      body: body,
      type: 'account_approved',
    );
  }

  /// Notify User: Role Switch Approved
  Future<void> notifyUserSwitchApproved({
    required String uid,
    required String newRole,
  }) async {
    final roleName = newRole == 'rider' ? 'Driver Partner' : 'Passenger';
    final title = '🔄 Account Switch Approved!';
    final body = 'Your request to switch to $roleName account has been approved by ShanGo Admin.';

    await sendNotification(
      recipientUid: uid,
      recipientRole: newRole,
      title: title,
      body: body,
      type: 'role_switch',
    );
  }

  /// Notify Admin: New Driver Registration Pending Verification
  Future<void> notifyAdminNewDriverRegistered({
    required String driverName,
    required String vehicleModel,
    required String driverPhone,
    required String uid,
  }) async {
    final title = '📝 New Driver Registration: $driverName';
    final body = 'Driver $driverName ($driverPhone) registered with $vehicleModel. Verification required in Admin Panel.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'driver_registered',
      referenceId: uid,
    );
  }

  /// Notify Admin: Role Switch Request Submitted
  Future<void> notifyAdminRoleSwitchRequest({
    required String userName,
    required String requestedRole,
    required String uid,
  }) async {
    final targetName = requestedRole == 'rider' ? 'Driver' : 'Passenger';
    final title = '🔄 Switch Request: $userName ➔ $targetName';
    final body = '$userName has applied to switch their account to $targetName mode. Review in Admin Console.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'role_switch_request',
      referenceId: uid,
    );
  }

  /// Notify Admin: New Intercity Booking Request Submitted
  Future<void> notifyAdminNewIntercityBooking({
    required String passengerName,
    required String fromCity,
    required String toCity,
    int? fare,
    int? estimatedSeatFare,
    String? vehicleType,
    String? seatSelection,
    required String bookingId,
  }) async {
    final vInfo = VehicleCatalog.byKey(vehicleType ?? 'Car');
    String emoji = '🚘';
    switch (vInfo.key) {
      case 'Ambulance':
        emoji = '🚑';
        break;
      case 'Truck':
        emoji = '🚛';
        break;
      case 'Bus':
        emoji = '🚌';
        break;
      case 'Wagon':
        emoji = '🚐';
        break;
      default:
        emoji = '🚘';
    }
    final seatTag = (seatSelection != null && seatSelection.trim().isNotEmpty) ? ' ($seatSelection)' : '';
    final title = '$emoji ${vInfo.displayName}$seatTag: $fromCity ➔ $toCity';

    String fareNote;
    if (fare != null && fare > 0) {
      fareNote = ' • Final Fare: PKR $fare.';
    } else if (estimatedSeatFare != null && estimatedSeatFare > 0) {
      fareNote = ' • Est. Seat Price: PKR $estimatedSeatFare.';
    } else {
      fareNote = ' • Final fare & driver assignment needed.';
    }
    final body = '$passengerName booked ${vInfo.displayName}$seatTag ($fromCity ➔ $toCity)$fareNote Tap to confirm booking & assign driver.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'intercity_booking',
      referenceId: bookingId,
      extraData: {
        'fromCity': fromCity,
        'toCity': toCity,
        'vehicleType': vInfo.key,
        'vehicleLabel': vInfo.displayName,
        if (seatSelection != null) 'seatSelection': seatSelection,
        if (estimatedSeatFare != null) 'estimatedSeatFare': estimatedSeatFare,
        'bookingId': bookingId,
      },
    );
  }

  /// Notify Passenger: Admin Confirmed Booking & Set Final Amount
  Future<void> notifyPassengerFareConfirmed({
    required String passengerUid,
    required String fromCity,
    required String toCity,
    required int finalFare,
    required String bookingId,
    String? adminNote,
  }) async {
    final title = '✅ Booking Confirmed • Final Fare PKR $finalFare';
    final body = 'Your City-to-City booking ($fromCity ➔ $toCity) is confirmed by Admin.\nFinal Amount: PKR $finalFare.${adminNote != null && adminNote.isNotEmpty ? "\nNote: $adminNote" : ""}';

    await sendNotification(
      recipientUid: passengerUid,
      recipientRole: 'customer',
      title: title,
      body: body,
      type: 'fare_confirmed',
      referenceId: bookingId,
      extraData: {
        'fromCity': fromCity,
        'toCity': toCity,
        'fare': finalFare,
        'bookingId': bookingId,
      },
    );
  }

  /// Notify Admin: Assigned Driver Declined Intercity Trip (Out of City / Busy)
  Future<void> notifyAdminDriverDeclinedIntercity({
    required String driverName,
    required String fromCity,
    required String toCity,
    required String reason,
    required String bookingId,
  }) async {
    final title = '⚠️ Driver Declined: $fromCity ➔ $toCity';
    final body = '$driverName declined the booking ($fromCity ➔ $toCity). Reason: $reason. Tap to reassign another driver.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'driver_declined_intercity',
      referenceId: bookingId,
    );
  }

  /// Notify Admin: Driver requested to change vehicle details
  Future<void> notifyAdminVehicleChangeRequest({
    required String driverName,
    required String driverPhone,
    required String oldVehicle,
    required String newVehicle,
    required String uid,
  }) async {
    final title = '🚘 Vehicle Change Request: $driverName';
    final body = '$driverName ($driverPhone) requested to change vehicle from [$oldVehicle] to [$newVehicle]. Approve in Admin Panel.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'vehicle_change_request',
      referenceId: uid,
    );
  }

  /// Notify Driver: Vehicle change request Approved or Rejected by Admin
  Future<void> notifyDriverVehicleChangeResult({
    required String driverUid,
    required bool approved,
    required String vehicleSummary,
    String? reason,
  }) async {
    final title = approved ? '✅ Vehicle Change Approved!' : '❌ Vehicle Change Declined';
    final body = approved
        ? 'Admin approved your new vehicle details ($vehicleSummary). Your driver profile is now updated!'
        : 'Admin declined your vehicle change request ($vehicleSummary).${reason != null && reason.isNotEmpty ? " Reason: $reason" : ""}';

    await sendNotification(
      recipientUid: driverUid,
      recipientRole: 'rider',
      title: title,
      body: body,
      type: approved ? 'vehicle_change_approved' : 'vehicle_change_rejected',
      referenceId: driverUid,
    );
  }

  /// D3: Notify User (Driver or Passenger): Promoted to Admin or Admin Revoked
  Future<void> notifyUserAdminStatusChanged({
    required String uid,
    required bool isAdmin,
    String? role,
  }) async {
    final title = isAdmin ? '👑 Promoted to Admin!' : '🛡️ Admin Access Updated';
    final body = isAdmin
        ? 'You have been granted Admin privileges by ShanGo Management. You can now access the Admin Console and manage rides.'
        : 'Your Admin privileges have been revoked by ShanGo Management.';

    await sendNotification(
      recipientUid: uid,
      recipientRole: role ?? 'customer',
      title: title,
      body: body,
      type: 'admin_status',
    );
  }

  /// D4: Notify User: Account Suspended or Reactivated
  Future<void> notifyUserAccountSuspension({
    required String uid,
    required bool isSuspended,
    String? reason,
    String? role,
  }) async {
    final title = isSuspended ? '🚫 Account Suspended' : '✅ Account Reactivated';
    final body = isSuspended
        ? 'Your ShanGo account has been suspended by Admin.${reason != null && reason.isNotEmpty ? " Reason: $reason" : " Contact support for details."}'
        : 'Your ShanGo account has been reactivated! You can now use all services normally.';

    await sendNotification(
      recipientUid: uid,
      recipientRole: role ?? 'customer',
      title: title,
      body: body,
      type: 'account_suspension',
    );
  }

  /// P3: Notify Passenger: Price Offer Accepted by Admin
  Future<void> notifyPassengerPriceAccepted({
    required String passengerUid,
    required String fromCity,
    required String toCity,
    required int acceptedFare,
    required String bookingId,
  }) async {
    final title = '✅ Price Offer Accepted: PKR $acceptedFare!';
    final body = 'Admin has accepted your offered fare of PKR $acceptedFare for $fromCity ➔ $toCity. Driver is being assigned now.';

    await sendNotification(
      recipientUid: passengerUid,
      recipientRole: 'customer',
      title: title,
      body: body,
      type: 'price_accepted',
      referenceId: bookingId,
      extraData: {
        'fromCity': fromCity,
        'toCity': toCity,
        'fare': acceptedFare,
      },
    );
  }

  /// A5: Notify Parties & Admin: Trip Cancelled
  Future<void> notifyTripCancelled({
    required String fromCity,
    required String toCity,
    required String cancelledBy,
    String? passengerUid,
    String? driverUid,
    String? bookingId,
    String? reason,
  }) async {
    final title = '⚠️ Trip Cancelled: $fromCity ➔ $toCity';
    final body = 'Trip ($fromCity ➔ $toCity) was cancelled by $cancelledBy.${reason != null && reason.isNotEmpty ? " Reason: $reason" : ""}';

    // 1. Notify Admin
    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'trip_cancelled',
      referenceId: bookingId,
    );

    // 2. Notify Passenger if driver cancelled
    if (passengerUid != null && passengerUid.isNotEmpty && cancelledBy != 'Passenger') {
      await sendNotification(
        recipientUid: passengerUid,
        recipientRole: 'customer',
        title: title,
        body: 'Your scheduled trip from $fromCity to $toCity was cancelled. We are arranging another driver for you.',
        type: 'trip_cancelled',
        referenceId: bookingId,
      );
    }

    // 3. Notify Driver if passenger cancelled
    if (driverUid != null && driverUid.isNotEmpty && cancelledBy != 'Driver') {
      await sendNotification(
        recipientUid: driverUid,
        recipientRole: 'rider',
        title: title,
        body: 'Scheduled trip ($fromCity ➔ $toCity) was cancelled by the passenger. You are now free for other trips.',
        type: 'trip_cancelled',
        referenceId: bookingId,
      );
    }
  }

  /// Notify Driver: Wallet balance credited, adjusted, or deducted by Admin
  Future<void> notifyDriverWalletUpdated({
    required String driverUid,
    required int newBalance,
    required String actionSummary,
    String? note,
  }) async {
    final bool hasBalance = newBalance > 0;
    final title = hasBalance
        ? '💳 Wallet Updated: PKR $newBalance'
        : '⚠️ Wallet Balance PKR 0 — Charge Account';
    final body = '$actionSummary. Current Account Balance: PKR $newBalance.'
        '${!hasBalance ? " Please charge your account to receive ride requests." : ""}'
        '${(note != null && note.isNotEmpty) ? "\nNote: $note" : ""}';

    await sendNotification(
      recipientUid: driverUid,
      recipientRole: 'rider',
      title: title,
      body: body,
      type: 'wallet_updated',
      referenceId: driverUid,
    );
  }

  /// Notify Admin: Driver requested a manual wallet recharge
  Future<void> notifyAdminWalletManualRequest({
    required String driverUid,
    required String driverName,
    required String driverPhone,
    int? requestedAmount,
  }) async {
    final amtStr = (requestedAmount != null && requestedAmount > 0) ? ' (PKR $requestedAmount)' : '';
    final title = '💰 Wallet Recharge Request$amtStr: $driverName';
    final body = '$driverName ($driverPhone) requested a manual account recharge$amtStr. Open Riders & Approval to update their wallet balance.';

    await sendNotification(
      recipientUid: 'admin',
      recipientRole: 'admin',
      title: title,
      body: body,
      type: 'wallet_recharge_request',
      referenceId: driverUid,
    );
  }
}
