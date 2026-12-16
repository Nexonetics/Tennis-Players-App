import 'package:app_settings/app_settings.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../services/notification_service.dart';

const Color _kBrandPink = Color(0xFFFA2E72);
const Color _kBrandPinkLight = Color(0xFFFDF2F4);
const Color _kSlate900 = Color(0xFF0F172A);
const Color _kSlate600 = Color(0xFF475569);

/// Shows a standards-compliant pre-permission primer bottom sheet before
/// triggering the OS notification permission dialog.
Future<void> showNotificationPrimerSheet(BuildContext context) async {
  final shouldEnable = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _NotificationPrimerContent(),
  );

  if (shouldEnable == true) {
    final status =
        await NotificationService.instance.requestPermissionAndSetup();
    if (context.mounted &&
        status != AuthorizationStatus.authorized &&
        status != AuthorizationStatus.provisional) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are off. You can enable them anytime from the bell icon.',
          ),
        ),
      );
    }
  } else {
    await NotificationService.instance.markPrimerDismissed();
  }
}

/// Shows the notification settings & topic consent sheet from the AppBar bell.
Future<void> showNotificationPreferencesSheet(BuildContext context) async {
  await NotificationService.instance.refreshPermissionStatus();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _NotificationPreferencesContent(),
  );
}

class _NotificationPrimerContent extends StatelessWidget {
  const _NotificationPrimerContent();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 60,
              height: 60,
              decoration: const BoxDecoration(
                color: _kBrandPinkLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.notifications_active_rounded,
                color: _kBrandPink,
                size: 30,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Never Miss a Ranking Shift',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: _kSlate900,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Get timely updates when official sports rankings and college odds refresh.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: _kSlate600,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            const _BenefitRow(
              icon: Icons.leaderboard_rounded,
              title: 'Latest World Rankings',
              subtitle: 'Tennis, Table Tennis, Football & Basketball movers',
            ),
            const SizedBox(height: 12),
            const _BenefitRow(
              icon: Icons.paid_rounded,
              title: 'College Odds Updates',
              subtitle: 'Instant alerts when fresh lines and odds go live',
            ),
            const SizedBox(height: 12),
            const _BenefitRow(
              icon: Icons.tune_rounded,
              title: 'Full Control',
              subtitle: 'Choose which sports to follow or mute anytime',
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _kBrandPink,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(
                  'Enable Notifications',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(
                  'Not Now',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _kSlate600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _BenefitRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Icon(icon, color: _kBrandPink, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _kSlate900,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 12.5, color: _kSlate600),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NotificationPreferencesContent extends StatefulWidget {
  const _NotificationPreferencesContent();

  @override
  State<_NotificationPreferencesContent> createState() =>
      _NotificationPreferencesContentState();
}

class _NotificationPreferencesContentState
    extends State<_NotificationPreferencesContent> with WidgetsBindingObserver {
  static const List<({String topic, String label, String subtitle})> _topics = [
    (
      topic: 'rankings_tennis',
      label: 'Tennis Rankings',
      subtitle: 'ATP & WTA weekly ranking updates',
    ),
    (
      topic: 'rankings_table_tennis',
      label: 'Table Tennis Rankings',
      subtitle: 'ITTF world ranking updates',
    ),
    (
      topic: 'rankings_football',
      label: 'Football Rankings',
      subtitle: 'FIFA national team ranking updates',
    ),
    (
      topic: 'rankings_basketball',
      label: 'Basketball Rankings',
      subtitle: 'FIBA national & club ranking updates',
    ),
    (
      topic: 'college_odds_updates',
      label: 'College Basketball Odds',
      subtitle: 'Daily odds refresh & line alerts',
    ),
    (
      topic: 'all_updates',
      label: 'General Sports Updates',
      subtitle: 'Major announcements and highlights',
    ),
  ];

  Set<String> _enabledTopics = NotificationService.defaultTopics.toSet();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTopics();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotificationService.instance.refreshPermissionStatus();
    }
  }

  Future<void> _loadTopics() async {
    final topics = await NotificationService.instance.getEnabledTopics();
    if (!mounted) return;
    setState(() {
      _enabledTopics = topics;
      _loading = false;
    });
  }

  Future<void> _toggleTopic(String topic, bool value) async {
    setState(() {
      if (value) {
        _enabledTopics.add(topic);
      } else {
        _enabledTopics.remove(topic);
      }
    });
    await NotificationService.instance.setTopicEnabled(topic, value);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Notification Preferences',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _kSlate900,
              ),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<AuthorizationStatus>(
              valueListenable: NotificationService.instance.permissionStatus,
              builder: (context, status, _) {
                final isGranted = status == AuthorizationStatus.authorized ||
                    status == AuthorizationStatus.provisional;
                if (isGranted) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF059669),
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Push notifications are enabled on this device.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final isDenied = status == AuthorizationStatus.denied;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _kBrandPinkLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _kBrandPink.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.notifications_off_rounded,
                        color: _kBrandPink,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isDenied
                              ? 'Notifications are blocked in device settings.'
                              : 'Enable notifications to receive live updates.',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _kSlate900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _kBrandPink,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () async {
                          if (isDenied) {
                            await AppSettings.openAppSettings(
                              type: AppSettingsType.notification,
                            );
                          } else {
                            await NotificationService.instance
                                .requestPermissionAndSetup();
                          }
                        },
                        child: Text(isDenied ? 'Settings' : 'Enable'),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _topics.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = _topics[index];
                    return SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: _kBrandPink,
                      title: Text(
                        item.label,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _kSlate900,
                        ),
                      ),
                      subtitle: Text(
                        item.subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _kSlate600,
                        ),
                      ),
                      value: _enabledTopics.contains(item.topic),
                      onChanged: (val) => _toggleTopic(item.topic, val),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
