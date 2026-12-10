/// Team records / Division I standings view with search, conference filter,
/// sticky rank/team columns, and paginated "Show more" loading.
///
/// Mirrors `StandingsView` in `web/src/app/college-basketball/page.tsx`.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/college_basketball.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_shared_widgets.dart';

class CbbStandingsView extends StatefulWidget {
  final CollegeBasketballProvider provider;

  const CbbStandingsView({super.key, required this.provider});

  @override
  State<CbbStandingsView> createState() => _CbbStandingsViewState();
}

class _CbbStandingsViewState extends State<CbbStandingsView> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController =
        TextEditingController(text: widget.provider.standingsQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final conferences = provider.conferences;
    final selectedConf = conferences.contains(provider.standingsConference)
        ? provider.standingsConference
        : 'All';
    final filtered = provider.filteredTeams;
    final visible = filtered.take(provider.standingsLimit).toList();
    final remaining = filtered.length - visible.length;

    if (_searchController.text != provider.standingsQuery) {
      _searchController.value = TextEditingValue(
        text: provider.standingsQuery,
        selection:
            TextSelection.collapsed(offset: provider.standingsQuery.length),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search + Conference filter
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 580;
            final searchField = _StandingsSearchBox(
              controller: _searchController,
              query: provider.standingsQuery,
              onChanged: provider.setStandingsQuery,
            );
            final confDropdown = _ConferenceDropdown(
              value: selectedConf,
              conferences: conferences,
              onChanged: (v) {
                if (v != null) provider.setStandingsConference(v);
              },
            );

            if (wide) {
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 12),
                  SizedBox(width: 210, child: confDropdown),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchField,
                const SizedBox(height: 8),
                confDropdown,
              ],
            );
          },
        ),
        const SizedBox(height: 12),

        // Standings table
        CbbCard(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: visible.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'No teams match your search.',
                        style: TextStyle(
                          fontSize: 13,
                          color: CbbColors.slate500,
                        ),
                      ),
                    ),
                  )
                : _StandingsTable(teams: visible),
          ),
        ),

        if (remaining > 0) ...[
          const SizedBox(height: 14),
          Center(
            child: OutlinedButton(
              onPressed: provider.loadMoreStandings,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: CbbColors.slate700,
                minimumSize: const Size(48, 48),
                side: const BorderSide(color: CbbColors.slate200),
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              child: Text(
                'Show more ($remaining left)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StandingsSearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;

  const _StandingsSearchBox({
    required this.controller,
    required this.query,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CbbColors.slate200),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 14, color: CbbColors.slate900),
        decoration: InputDecoration(
          hintText: 'Search team or conference',
          hintStyle: const TextStyle(fontSize: 14, color: CbbColors.slate500),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 18,
            color: CbbColors.slate500,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: CbbColors.slate500,
                  ),
                )
              : null,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }
}

class _ConferenceDropdown extends StatelessWidget {
  final String value;
  final List<String> conferences;
  final ValueChanged<String?> onChanged;

  const _ConferenceDropdown({
    required this.value,
    required this.conferences,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Filter by conference',
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: CbbColors.slate200),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            isExpanded: true,
            borderRadius: BorderRadius.circular(16),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: CbbColors.slate700,
            ),
            items: [
              for (final c in conferences)
                DropdownMenuItem<String>(
                  value: c,
                  child: Text(
                    c == 'All' ? 'All conferences' : c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _StandingsTable extends StatelessWidget {
  final List<CbbTeam> teams;

  const _StandingsTable({required this.teams});

  static const double _headerHeight = 40;
  static const double _rowHeight = 56;
  static const double _rankWidth = 42;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final teamColWidth = wide ? 220.0 : 162.0;
        final leftWidth = _rankWidth + teamColWidth;
        const minRightWidth = 440.0;
        final availableRight = math.max(0.0, constraints.maxWidth - leftWidth);
        final rightWidth = math.max(minRightWidth, availableRight);
        final scale = rightWidth / minRightWidth;

        final colW = 62.0 * scale;
        final oppColW = 68.0 * scale;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Sticky Rank + Team columns
            Container(
              width: leftWidth,
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: CbbColors.slate900.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(3, 0),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    height: _headerHeight,
                    color: CbbColors.slate50,
                    padding: const EdgeInsets.only(left: 12, right: 6),
                    child: const Row(
                      children: [
                        SizedBox(
                          width: _rankWidth - 12,
                          child: Text(
                            '#',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: CbbColors.slate500,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'TEAM',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                              color: CbbColors.slate500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < teams.length; i++)
                    Container(
                      height: _rowHeight,
                      padding: const EdgeInsets.only(left: 12, right: 6),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: CbbColors.slate100),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: _rankWidth - 12,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: CbbColors.slate400,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          CbbTeamLogo(
                            src: teams[i].logo,
                            name: teams[i].shortName,
                            size: 28,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  teams[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: CbbColors.slate900,
                                  ),
                                ),
                                Text(
                                  teams[i].conference,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: CbbColors.slate400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // Horizontally scrollable stats columns
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: rightWidth,
                  child: Column(
                    children: [
                      Container(
                        height: _headerHeight,
                        color: CbbColors.slate50,
                        child: Row(
                          children: [
                            _StatHeader('W-L', colW),
                            _StatHeader('Home', colW),
                            _StatHeader('Away', colW),
                            _StatHeader('Conf', colW),
                            _StatHeader('Streak', colW),
                            _StatHeader('PPG', colW),
                            _StatHeader('Opp PPG', oppColW),
                          ],
                        ),
                      ),
                      for (final t in teams)
                        Container(
                          height: _rowHeight,
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: CbbColors.slate100),
                            ),
                          ),
                          child: Row(
                            children: [
                              _StatCell(
                                width: colW,
                                child: Text(
                                  t.record ?? '${t.wins}-${t.losses}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: CbbColors.slate900,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              _StatCell(
                                width: colW,
                                child: _PlainStatText(t.homeRecord ?? '—'),
                              ),
                              _StatCell(
                                width: colW,
                                child: _PlainStatText(t.awayRecord ?? '—'),
                              ),
                              _StatCell(
                                width: colW,
                                child:
                                    _PlainStatText(t.conferenceRecord ?? '—'),
                              ),
                              _StatCell(
                                width: colW,
                                child: CbbStreakBadge(streak: t.streak),
                              ),
                              _StatCell(
                                width: colW,
                                child: _PlainStatText(
                                  t.ppg != null ? t.ppg!.toStringAsFixed(1) : '—',
                                ),
                              ),
                              _StatCell(
                                width: oppColW,
                                child: _PlainStatText(
                                  t.oppPpg != null
                                      ? t.oppPpg!.toStringAsFixed(1)
                                      : '—',
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatHeader extends StatelessWidget {
  final String text;
  final double width;

  const _StatHeader(this.text, this.width);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Text(
        text.toUpperCase(),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.4,
          color: CbbColors.slate500,
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  final double width;
  final Widget child;

  const _StatCell({required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Center(child: child),
    );
  }
}

class _PlainStatText extends StatelessWidget {
  final String text;
  const _PlainStatText(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        color: CbbColors.slate700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}
