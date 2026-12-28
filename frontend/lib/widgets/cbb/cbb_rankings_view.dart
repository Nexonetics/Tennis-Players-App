/// Tennis ATP/WTA top-150 rankings view with search by player or country.
///
/// Mirrors `RankingsView` in `web/src/components/odds/OddsBoard.tsx`.
library;

import 'package:flutter/material.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_shared_widgets.dart';

class CbbRankingsView extends StatefulWidget {
  final CollegeBasketballProvider provider;

  const CbbRankingsView({super.key, required this.provider});

  @override
  State<CbbRankingsView> createState() => _CbbRankingsViewState();
}

class _CbbRankingsViewState extends State<CbbRankingsView> {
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
    final players = provider.filteredTeams;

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
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: CbbColors.slate200),
          ),
          child: TextField(
            controller: _searchController,
            onChanged: provider.setStandingsQuery,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14, color: CbbColors.slate900),
            decoration: InputDecoration(
              hintText: 'Search player or country',
              hintStyle:
                  const TextStyle(fontSize: 14, color: CbbColors.slate500),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 18,
                color: CbbColors.slate500,
              ),
              suffixIcon: provider.standingsQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchController.clear();
                        provider.setStandingsQuery('');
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
        ),
        const SizedBox(height: 12),
        CbbCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: CbbColors.slate50,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(22)),
                  border: Border(bottom: BorderSide(color: CbbColors.slate100)),
                ),
                child: const Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        'RANK',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                          color: CbbColors.slate500,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'PLAYER',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                          color: CbbColors.slate500,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        'POINTS',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                          color: CbbColors.slate500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (players.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No players match “${provider.standingsQuery}”.',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: CbbColors.slate500,
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: players.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: CbbColors.slate100),
                  itemBuilder: (context, index) {
                    final p = players[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(
                              p.rank != null ? '${p.rank}' : '—',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: CbbColors.slate500,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                CbbTeamLogo(
                                  src: p.logo,
                                  name: p.name,
                                  size: 26,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                          color: CbbColors.slate900,
                                        ),
                                      ),
                                      if (p.conference.isNotEmpty)
                                        Text(
                                          p.conference,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: CbbColors.slate500,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 72,
                            child: Text(
                              p.points != null
                                  ? '${p.points!.round()}'
                                  : '—',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: CbbColors.slate900,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
