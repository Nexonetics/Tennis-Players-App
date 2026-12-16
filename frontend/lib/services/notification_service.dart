import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueNotifier, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import 'api_service.dart';
import 'logging_http_client.dart';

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
  static const String _prefsPrimerDismissedKey = 'fcm_primer_dismissed';
  static const String _prefsTopicsKey = 'fcm_enabled_topics';

  /// Default FCM broadcast topics subscribed when notifications are enabled.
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

  /// Emits the latest OS notification authorization status for UI indicators.
  final ValueNotifier<AuthorizationStatus> permissionStatus =
      ValueNotifier<AuthorizationStatus>(AuthorizationStatus.notDetermined);

  bool _initialized = false;
  bool _fcmRegistered = false;
  String? _currentToken;
  Map<String, dynamic>? _pendingInitialData;
  void Function(Map<String, dynamic> data)? _onNotificationTap;

  String? get currentToken => _currentToken;

  bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Initializes local notifications, message listeners, and tap handlers
  /// WITHOUT triggering the OS permission popup on app launch.
  Future<void> initialize({
    void Function(Map<String, dynamic> data)? onNotificationTap,
  }) async {
    _onNotificationTap = onNotificationTap;

    if (!isSupportedPlatform || _initialized) return;
    _initialized = true;

    try {
      await _setupLocalNotifications();

      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _dispatchTap(message.data);
      });

      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null && initialMessage.data.isNotEmpty) {
        _dispatchTap(initialMessage.data);
      }

      _messaging.onRegistered.listen((token) {
        debugPrint('FCM Token: $token');
        _registerTokenWithBackend(token);
      });

      // Check existing OS permission status without prompting.
      final settings = await _messaging.getNotificationSettings();
      permissionStatus.value = settings.authorizationStatus;

      if (_isAuthorized(settings.authorizationStatus)) {
        await _completeFcmSetup();
      }
    } catch (e) {
      debugPrint('NotificationService initialization error: $e');
    }
  }

  bool _isAuthorized(AuthorizationStatus status) {
    return status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
  }

  /// Returns true if the user has not yet decided at the OS level and hasn't
  /// previously dismissed the in-app pre-permission primer.
  Future<bool> shouldShowPrePermissionPrompt() async {
    if (!isSupportedPlatform) return false;
    try {
      final settings = await _messaging.getNotificationSettings();
      permissionStatus.value = settings.authorizationStatus;
      if (settings.authorizationStatus != AuthorizationStatus.notDetermined) {
        return false;
      }
      final prefs = await SharedPreferences.getInstance();
      return !(prefs.getBool(_prefsPrimerDismissedKey) ?? false);
    } catch (_) {
      return false;
    }
  }

  /// Records that the user tapped "Not Now" on the pre-permission primer.
  Future<void> markPrimerDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsPrimerDismissedKey, true);
  }

  /// Refreshes and returns the current OS notification authorization status.
  Future<AuthorizationStatus> refreshPermissionStatus() async {
    if (!isSupportedPlatform) return AuthorizationStatus.denied;
    final settings = await _messaging.getNotificationSettings();
    permissionStatus.value = settings.authorizationStatus;
    if (_isAuthorized(settings.authorizationStatus) && !_fcmRegistered) {
      await _completeFcmSetup();
    }
    return settings.authorizationStatus;
  }

  /// Triggers the OS system permission prompt (called only after user
  /// explicitly opts in via the pre-permission primer or settings sheet).
  Future<AuthorizationStatus> requestPermissionAndSetup() async {
    if (!isSupportedPlatform) return AuthorizationStatus.denied;

    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }

    permissionStatus.value = settings.authorizationStatus;
    if (_isAuthorized(settings.authorizationStatus)) {
      await _completeFcmSetup();
    }
    return settings.authorizationStatus;
  }

  Future<void> _completeFcmSetup() async {
    if (_fcmRegistered) return;
    _fcmRegistered = true;
    try {
      await _messaging.register();
      final enabledTopics = await getEnabledTopics();
      for (final topic in enabledTopics) {
        await subscribeToTopic(topic);
      }
    } catch (e) {
      _fcmRegistered = false;
      debugPrint('FCM registration error: $e');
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
      final enabledTopics = await getEnabledTopics();

      final platform =
          defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
      final uri =
          Uri.parse('${ApiService.baseUrl}/api/notifications/register-token');

      await LoggingHttpClient.instance
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'token': token,
              'platform': platform,
              'topics': enabledTopics.toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('FCM token backend sync skipped/failed: $e');
    }
  }

  Future<Set<String>> getEnabledTopics() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsTopicsKey);
    if (saved == null) {
      return defaultTopics.toSet();
    }
    return saved.toSet();
  }

  Future<void> setTopicEnabled(String topic, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final topics = await getEnabledTopics();
    if (enabled) {
      topics.add(topic);
      await subscribeToTopic(topic);
    } else {
      topics.remove(topic);
      await unsubscribeFromTopic(topic);
    }
    await prefs.setStringList(_prefsTopicsKey, topics.toList());
    if (_currentToken != null) {
      await _registerTokenWithBackend(_currentToken!);
    }
  }

  Future<void> subscribeToTopic(String topic) async {
    if (!isSupportedPlatform) return;
    try {
      await _messaging.subscribeToTopic(topic);
    } catch (e) {
      debugPrint('Failed to subscribe to topic "$topic": $e');
    }
  }

  Future<void> unsubscribeFromTopic(String topic) async {
    if (!isSupportedPlatform) return;
    try {
      await _messaging.unsubscribeFromTopic(topic);
    } catch (e) {
      debugPrint('Failed to unsubscribe from topic "$topic": $e');
    }
  }
}
