/// Shared visual primitives, color tokens, and formatting helpers for the
/// College Basketball Odds feature.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CbbColors {
  static const Color pink = Color(0xFFFA2E72);
  static const Color pinkDark = Color(0xFFE02263);
  static const Color pinkLight = Color(0xFFFDF2F4);
  static const Color pinkBorder = Color(0xFFFBCFE8);

  static const Color slate900 = Color(0xFF0F172A);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate600 = Color(0xFF475569);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate300 = Color(0xFFCBD5E1);
  static const Color slate200 = Color(0xFFE2E8F0);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate50 = Color(0xFFF8FAFC);

  static const Color emerald700 = Color(0xFF047857);
  static const Color emerald600 = Color(0xFF059669);
  static const Color emerald950 = Color(0xFF022C22);
  static const Color emerald100 = Color(0xFFD1FAE5);
  static const Color emerald50 = Color(0xFFECFDF5);

  static const Color rose700 = Color(0xFFBE123C);
  static const Color rose600 = Color(0xFFE11D48);
  static const Color rose50 = Color(0xFFFFF1F2);

  static const Color amber900 = Color(0xFF78350F);
  static const Color amber800 = Color(0xFF92400E);
  static const Color amber700 = Color(0xFFB45309);
  static const Color amber600 = Color(0xFFD97706);
  static const Color amber200 = Color(0xFFFDE68A);
  static const Color amber100 = Color(0xFFFEF3C7);
  static const Color amber50 = Color(0xFFFFFBEB);

  static const Color red700 = Color(0xFFB91C1C);
  static const Color red600 = Color(0xFFDC2626);
  static const Color red100 = Color(0xFFFEE2E2);
  static const Color red50 = Color(0xFFFEF2F2);

  static const Color teal700 = Color(0xFF0F766E);
  static const Color teal500 = Color(0xFF14B8A6);
}

final DateFormat _tipoffFormat = DateFormat('EEE, MMM d, h:mm a');
final DateFormat _shortTipoffFormat = DateFormat('EEE h:mm a');

String formatTipoff(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  final tz = local.timeZoneName;
  final formatted = _tipoffFormat.format(local);
  return tz.isNotEmpty ? '$formatted $tz' : formatted;
}

String formatShortTipoff(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  return _shortTipoffFormat.format(parsed.toLocal());
}

class CbbCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool isLive;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;

  const CbbCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.isLive = false,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = 24,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: isLive ? null : (backgroundColor ?? Colors.white.withValues(alpha: 0.92)),
        gradient: isLive
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [CbbColors.pinkLight, Colors.white],
              )
            : null,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isLive
              ? CbbColors.pink.withValues(alpha: 0.6)
              : (borderColor ?? Colors.white.withValues(alpha: 0.7)),
          width: isLive ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isLive
                ? CbbColors.pink.withValues(alpha: 0.14)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: isLive ? 18 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class CbbTeamLogo extends StatelessWidget {
  final String? src;
  final String name;
  final double size;

  const CbbTeamLogo({
    super.key,
    required this.src,
    required this.name,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF472B6), CbbColors.rose600],
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : '?',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: size * 0.4,
          ),
        ),
      ),
    );

    final url = src?.trim();
    if (url == null || url.isEmpty) {
      return fallback;
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.contain,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}

class CbbStreakBadge extends StatelessWidget {
  final String? streak;

  const CbbStreakBadge({super.key, required this.streak});

  @override
  Widget build(BuildContext context) {
    final value = streak?.trim();
    if (value == null || value.isEmpty || value == '-') {
      return const SizedBox.shrink();
    }
    final won = value.startsWith('W');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: won ? CbbColors.emerald50 : CbbColors.rose50,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        value,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: won ? CbbColors.emerald700 : CbbColors.rose700,
        ),
      ),
    );
  }
}
