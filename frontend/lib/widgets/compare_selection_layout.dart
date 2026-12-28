/// Shared responsive layout helpers for side-by-side player and team
/// comparison selection cards.
library;

import 'package:flutter/material.dart';

/// Arranges two selection inputs with a centered "VS" badge: stacked
/// vertically on compact screens so full names remain readable, and
/// side-by-side on wider tablet/desktop viewports.
class CompareVersusLayout extends StatelessWidget {
  final Widget first;
  final Widget second;

  const CompareVersusLayout({
    super.key,
    required this.first,
    required this.second,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 520;
        if (wide) {
          return Row(
            children: [
              Expanded(child: first),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: _VsBadge(),
              ),
              Expanded(child: second),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: _VsBadge(),
                  ),
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ),
                ],
              ),
            ),
            second,
          ],
        );
      },
    );
  }
}

class _VsBadge extends StatelessWidget {
  const _VsBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.04),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: const Center(
        child: Text(
          'VS',
          style: TextStyle(
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w800,
            fontSize: 10.5,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

/// Compact clear button that preserves horizontal space for player/team names
/// while keeping a clean accessible tap target.
class CompareClearButton extends StatelessWidget {
  final VoidCallback onPressed;

  const CompareClearButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Clear selection',
      icon: const Icon(Icons.close_rounded, color: Color(0xFF94A3B8), size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
    );
  }
}
