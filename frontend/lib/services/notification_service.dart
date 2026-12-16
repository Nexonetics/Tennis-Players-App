import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import 'api_service.dart';

/// Top-level background message handler required by Firebase Messaging.
/// Runs in its own isolate when the app is in the background or terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  debugPrint('FCM background message received: ${message.messageId}');
}

/// Manages Firebase Cloud Messaging (FCM) initialization, permissions,
/// topic subscriptions, token registration, and notification tap routing.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String _channelId = 'sports_updates_channel';
  static const String _channelName = 'Sports Rankings & Updates';
  static const String _channelDescription =
      'Notifications for latest sports rankings, odds updates, and alerts.';
  static const String _prefsTokenKey = 'fcm_device_token';

  /// Default FCM broadcast topics subscribed on startup.
  static const List<String> defaultTopics = [
    'all_updates',
    'rankings_tennis',
    'rankings_table_tennis',
    'rankings_football',
    'rankings_basketball',
    'college_odds_updates',
  ];

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  String? _currentToken;
  Map<String, dynamic>? _pendingInitialData;
  void Function(Map<String, dynamic> data)? _onNotificationTap;

  String? get currentToken => _currentToken;

  bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Initializes FCM, local notifications, permissions, and topic subscriptions.
  Future<void> initialize({
    void Function(Map<String, dynamic> data)? onNotificationTap,
  }) async {
    _onNotificationTap = onNotificationTap;

    if (!_isSupportedPlatform || _initialized) return;
    _initialized = true;

    try {
      await _requestPermissions();
      await _setupLocalNotifications();

      // Ensure iOS displays notifications while app is in foreground.
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // Foreground messages: show a local heads-up notification on Android.
      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

      // Background -> user taps notification.
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _dispatchTap(message.data);
      });

      // Terminated -> user taps notification to launch app.
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null && initialMessage.data.isNotEmpty) {
        _dispatchTap(initialMessage.data);
      }

      // Listen for FCM registration tokens (initial + refreshes) and register.
      _messaging.onRegistered.listen((token) {
        debugPrint('FCM Token: $token');
        _registerTokenWithBackend(token);
      });
      await _messaging.register();

      // Subscribe to default ranking/update topics.
      await _subscribeDefaultTopics();
    } catch (e) {
      debugPrint('NotificationService initialization error: $e');
    }
  }

  /// Registers a tap handler after UI mounts and replays any cold-start tap.
  void setOnNotificationTap(void Function(Map<String, dynamic> data) handler) {
    _onNotificationTap = handler;
    final pending = _pendingInitialData;
    if (pending != null) {
      _pendingInitialData = null;
      handler(pending);
    }
  }

  Future<void> _requestPermissions() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    debugPrint('FCM permission status: ${settings.authorizationStatus}');

    if (defaultTargetPlatform == TargetPlatform.android) {
      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
  }

  Future<void> _setupLocalNotifications() async {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            _dispatchTap(decoded);
          }
        } catch (e) {
          debugPrint('Failed to decode notification payload: $e');
        }
      },
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      const channel = AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      );
      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    debugPrint('FCM foreground message: ${message.messageId}');
    final notification = message.notification;
    final title =
        notification?.title ?? message.data['title']?.toString() ?? 'Sports Update';
    final body =
        notification?.body ?? message.data['body']?.toString() ?? '';

    // On iOS, setForegroundNotificationPresentationOptions already renders
    // the system banner for notification payloads; only show local notification
    // on Android or when it's a data-only message.
    if (defaultTargetPlatform == TargetPlatform.android || notification == null) {
      await _localNotifications.show(
        id: message.hashCode,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    }
  }

  void _dispatchTap(Map<String, dynamic> data) {
    if (data.isEmpty) return;
    if (_onNotificationTap != null) {
      _onNotificationTap!(data);
    } else {
      _pendingInitialData = Map<String, dynamic>.from(data);
    }
  }

  Future<void> _registerTokenWithBackend(String token) async {
    _currentToken = token;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsTokenKey, token);

      final platform =
          defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
      final uri =
          Uri.parse('${ApiService.baseUrl}/api/notifications/register-token');

      await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'token': token,
              'platform': platform,
              'topics': defaultTopics,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      // Non-fatal: backend endpoint may not be deployed or device may be offline.
      debugPrint('FCM token backend sync skipped/failed: $e');
    }
  }

  Future<void> _subscribeDefaultTopics() async {
    for (final topic in defaultTopics) {
      await subscribeToTopic(topic);
    }
  }

  Future<void> subscribeToTopic(String topic) async {
    if (!_isSupportedPlatform) return;
    try {
      await _messaging.subscribeToTopic(topic);
    } catch (e) {
      debugPrint('Failed to subscribe to topic "$topic": $e');
    }
  }

  Future<void> unsubscribeFromTopic(String topic) async {
    if (!_isSupportedPlatform) return;
    try {
      await _messaging.unsubscribeFromTopic(topic);
    } catch (e) {
      debugPrint('Failed to unsubscribe from topic "$topic": $e');
    }
  }
}
