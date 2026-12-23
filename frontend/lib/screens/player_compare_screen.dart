import 'dart:async';
import 'package:flutter/material.dart';
import '../models/player.dart';
import '../services/api_service.dart';
import '../widgets/category_toggle_bar.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/ranking_graph.dart';

class PlayerCompareScreen extends StatefulWidget {
  final Player? playerA;
  const PlayerCompareScreen({super.key, this.playerA});

  @override
  State<PlayerCompareScreen> createState() => _PlayerCompareScreenState();
}

class _PlayerCompareScreenState extends State<PlayerCompareScreen>
    with TickerProviderStateMixin {
  Player? _playerA;
  Player? _playerB;
  String _selectedGender = 'M';

  bool _searchingA = false;
  bool _searchingB = false;
  bool _comparing = false;

  List<Player> _resultsA = [];
  List<Player> _resultsB = [];

  bool _noResultsA = false;
  bool _noResultsB = false;

  final TextEditingController _ctrlA = TextEditingController();
  final TextEditingController _ctrlB = TextEditingController();

  Timer? _debounceA;
  Timer? _debounceB;

  bool _showComparison = false;
  H2HResponse? _h2h;
  String _activeSearch = 'A';

  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  int _defaultsGen = 0;

  @override
  void initState() {
    super.initState();
    _playerA = widget.playerA;
    if (_playerA != null) {
      _ctrlA.text = _playerA!.name;
      _selectedGender =
          (_playerA!.gender ?? 'M').toUpperCase() == 'F' ? 'F' : 'M';
    }

    _fadeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _loadDefaults();
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _ctrlA.dispose();
    _ctrlB.dispose();
    _debounceA?.cancel();
    _debounceB?.cancel();
    super.dispose();
  }

  Future<void> _loadDefaults() async {
    final gen = ++_defaultsGen;
    final requestedGender = _selectedGender;
    try {
      final res = await ApiService().searchPlayers(
        '',
        size: 3,
        gender: requestedGender,
      );
      if (!mounted || gen != _defaultsGen || _selectedGender != requestedGender) {
        return;
      }
      final items = res.items;
      if (items.isEmpty) return;

      final a = _playerA ?? items.first;
      final b = _playerB ??
          items.where((p) => p.id != a.id).cast<Player?>().firstOrNull;
      if (b == null) return;

      setState(() {
        _playerA = a;
        _playerB = b;
        _ctrlA.text = a.name;
        _ctrlB.text = b.name;
      });
      await _compare();
    } catch (_) {}
  }

  void _setGender(String nextGender) {
    if (_selectedGender == nextGender) return;
    _debounceA?.cancel();
    _debounceB?.cancel();
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedGender = nextGender;
      _playerA = null;
      _playerB = null;
      _ctrlA.clear();
      _ctrlB.clear();
      _resultsA = [];
      _resultsB = [];
      _noResultsA = false;
      _noResultsB = false;
      _searchingA = false;
      _searchingB = false;
      _comparing = false;
      _showComparison = false;
    });
    _loadDefaults();
  }

  void _onSearchA(String q) {
    setState(() {
      _activeSearch = 'A';
    });
    if (_debounceA?.isActive ?? false) _debounceA!.cancel();
    _debounceA = Timer(const Duration(milliseconds: 400), () {
      if (q.trim().isNotEmpty) {
        _doSearch(q.trim(), true);
      } else {
        setState(() {
          _resultsA = [];
          _noResultsA = false;
        });
      }
    });
  }

  void _onSearchB(String q) {
    setState(() {
      _activeSearch = 'B';
    });
    if (_debounceB?.isActive ?? false) _debounceB!.cancel();
    _debounceB = Timer(const Duration(milliseconds: 400), () {
      if (q.trim().isNotEmpty) {
        _doSearch(q.trim(), false);
      } else {
        setState(() {
          _resultsB = [];
          _noResultsB = false;
        });
      }
    });
  }

  Future<void> _doSearch(String q, bool isA) async {
    final requestedGender = _selectedGender;
    setState(() {
      if (isA) {
        _searchingA = true;
      } else {
        _searchingB = true;
      }
    });
    try {
      final res =
          await ApiService().searchPlayers(q, size: 5, gender: requestedGender);
      if (!mounted || requestedGender != _selectedGender) return;
      setState(() {
        if (isA) {
          _resultsA = res.items.where((p) => p.id != _playerB?.id).toList();
          _noResultsA = _resultsA.isEmpty;
        } else {
          _resultsB = res.items.where((p) => p.id != _playerA?.id).toList();
          _noResultsB = _resultsB.isEmpty;
        }
      });
    } catch (e) {
      // Handle error
    } finally {
      if (mounted) {
        setState(() {
          if (isA) {
            _searchingA = false;
          } else {
            _searchingB = false;
          }
        });
      }
    }
  }

  void _selectA(Player p) {
    if ((p.gender ?? 'M').toUpperCase() != _selectedGender) return;
    setState(() {
      _playerA = p;
      _resultsA = [];
      _noResultsA = false;
      _ctrlA.text = p.name;
      _showComparison = false;
    });
    FocusScope.of(context).unfocus();
    if (_playerB != null) _compare();
  }

  void _selectB(Player p) {
    if ((p.gender ?? 'M').toUpperCase() != _selectedGender) return;
    setState(() {
      _playerB = p;
      _resultsB = [];
      _noResultsB = false;
      _ctrlB.text = p.name;
      _showComparison = false;
    });
    FocusScope.of(context).unfocus();
    if (_playerA != null) _compare();
  }

  Future<void> _compare() async {
    if (_playerA != null && _playerB != null) {
      setState(() {
        _comparing = true;
        _showComparison = false;
        _h2h = null;
      });
      try {
        final detailedA = await ApiService().getPlayerDetail(_playerA!.id);
        final detailedB = await ApiService().getPlayerDetail(_playerB!.id);
        H2HResponse? h2h;
        try {
          h2h = await ApiService().getH2H(detailedA.id, detailedB.id);
        } catch (_) {}
        setState(() {
          _playerA = detailedA;
          _playerB = detailedB;
          _h2h = h2h;
          _showComparison = true;
        });
        _fadeCtrl.forward(from: 0);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to fetch comparison details: $e')),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _comparing = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    const SizedBox(height: 30),
                    const Text(
                      'Player Comparison',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                        color: Color(0xFF1D1D1F),
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Compare athletes side-by-side',
                      style: TextStyle(color: Colors.grey, fontSize: 16),
                    ),
                    const SizedBox(height: 20),
                    _buildSelectionArea(),
                    const SizedBox(height: 20),
                    if (_comparing)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 60),
                        child: Center(
                          child: CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.indigo),
                          ),
                        ),
                      )
                    else if (_showComparison)
                      _buildComparisonResults()
                    else
                      _buildPlaceholder(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionArea() {
    return GlassContainer(
      borderRadius: 24,
      opacity: 0.08,
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          CategoryToggleBar(
            selectedValue: _selectedGender,
            options: CategoryToggleBar.atpWtaOptions,
            accentColor: Colors.indigo,
            onChanged: _setGender,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _playerA != null
                    ? _buildSelectedCard(_playerA!, true)
                    : _buildSearchBox(_ctrlA, _onSearchA, true),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.04),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black.withOpacity(0.06)),
                  ),
                  child: const Center(
                    child: Text(
                      'VS',
                      style: TextStyle(
                        color: Colors.grey,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _playerB != null
                    ? _buildSelectedCard(_playerB!, false)
                    : _buildSearchBox(_ctrlB, _onSearchB, false),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: (_playerA != null && _playerB != null)
                    ? const LinearGradient(
                        colors: [Colors.indigo, Colors.indigoAccent],
                      )
                    : null,
                color: (_playerA == null || _playerB == null)
                    ? Colors.black.withOpacity(0.05)
                    : null,
                boxShadow: (_playerA != null && _playerB != null)
                    ? [
                        BoxShadow(
                          color: Colors.indigo.withOpacity(0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        )
                      ]
                    : [],
              ),
              child: ElevatedButton(
                onPressed:
                    (_playerA != null && _playerB != null && !_comparing) ? _compare : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: (_playerA != null && _playerB != null)
                      ? Colors.white
                      : Colors.grey[400],
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.bolt_rounded, size: 20),
                    SizedBox(width: 8),
                    Text(
                      'COMPARE ATHLETES',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_resultsA.isNotEmpty ||
              _resultsB.isNotEmpty ||
              _noResultsA ||
              _noResultsB)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Builder(
                builder: (context) {
                  final showA = _resultsA.isNotEmpty || (_noResultsA && _ctrlA.text.isNotEmpty);
                  final showB = _resultsB.isNotEmpty || (_noResultsB && _ctrlB.text.isNotEmpty);
                  if (showA && showB) {
                    if (_activeSearch == 'B') {
                      return _resultsB.isNotEmpty
                          ? _buildResultList(_resultsB, _selectB)
                          : _buildNoResults();
                    } else {
                      return _resultsA.isNotEmpty
                          ? _buildResultList(_resultsA, _selectA)
                          : _buildNoResults();
                    }
                  } else if (showA) {
                    return _resultsA.isNotEmpty
                        ? _buildResultList(_resultsA, _selectA)
                        : _buildNoResults();
                  } else if (showB) {
                    return _resultsB.isNotEmpty
                        ? _buildResultList(_resultsB, _selectB)
                        : _buildNoResults();
                  }
                  return const SizedBox();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedCard(Player p, bool isA) {
    final accentColor = isA ? Colors.indigo : Colors.pink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accentColor.withOpacity(0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: accentColor.withOpacity(0.05),
            blurRadius: 10,
            spreadRadius: 1,
          )
        ],
      ),
      child: Row(
        children: [
          _Avatar(
            imageUrl: p.imageUrl,
            name: p.name,
            size: 40,
            accent: accentColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF1D1D1F),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${p.country ?? 'Unknown'} • ${(p.gender ?? 'M').toUpperCase() == 'F' ? 'WTA' : 'ATP'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, color: Colors.grey[400], size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () {
              setState(() {
                if (isA) {
                  _playerA = null;
                  _ctrlA.clear();
                  _resultsA = [];
                  _noResultsA = false;
                } else {
                  _playerB = null;
                  _ctrlB.clear();
                  _resultsB = [];
                  _noResultsB = false;
                }
                _showComparison = false;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBox(TextEditingController ctrl, Function(String) onChanged, bool isA) {
    final accentColor = isA ? Colors.indigo : Colors.pink;
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.08)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: Colors.grey[400], size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: ctrl,
              onChanged: onChanged,
              style: const TextStyle(
                color: Color(0xFF1D1D1F),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: isA ? 'Search Player 1' : 'Search Player 2',
                hintStyle: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if ((isA && _searchingA) || (!isA && _searchingB))
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: accentColor,
              ),
            )
          else if (ctrl.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                setState(() {
                  ctrl.clear();
                  if (isA) {
                    _resultsA = [];
                    _noResultsA = false;
                  } else {
                    _resultsB = [];
                    _noResultsB = false;
                  }
                });
              },
              child: Icon(Icons.clear_rounded, color: Colors.grey[400], size: 16),
            ),
        ],
      ),
    );
  }

  Widget _buildNoResults() {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off_rounded, color: Colors.grey[400], size: 16),
          const SizedBox(width: 8),
          const Text(
            'No results found',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildResultList(List<Player> results, Function(Player) onSelect) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Column(
        children: results.map((p) {
          final isLast = results.last == p;
          return Container(
            decoration: BoxDecoration(
              border: isLast
                  ? null
                  : Border(
                      bottom: BorderSide(
                        color: Colors.black.withOpacity(0.05),
                        width: 0.5,
                      ),
                    ),
            ),
            child: Material(
              color: Colors.transparent,
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    top: results.first == p ? const Radius.circular(16) : Radius.zero,
                    bottom: isLast ? const Radius.circular(16) : Radius.zero,
                  ),
                ),
                hoverColor: Colors.black.withOpacity(0.03),
                leading: _Avatar(
                  imageUrl: p.imageUrl,
                  name: p.name,
                  size: 32,
                  accent: Colors.indigo,
                ),
                title: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF1D1D1F),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  '${p.country ?? 'Unknown'} • ${(p.gender ?? 'M').toUpperCase() == 'F' ? 'WTA' : 'ATP'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: 10,
                  ),
                ),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    (p.ranking == null || p.ranking! >= 9999) ? 'Unranked' : '#${p.ranking}',
                    style: const TextStyle(
                      color: Colors.indigo,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
                onTap: () => onSelect(p),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTimelineComparison(Player a, Player b) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('RANKING TIMELINE COMPARISON',
            style: TextStyle(
                color: Color(0xFF1D1D1F),
                fontWeight: FontWeight.bold,
                letterSpacing: 1)),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: 20,
          opacity: 0.1,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF0F9D58),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    a.name,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 24),
                  Container(
                    width: 12,
                    height: 12,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF5856D6),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    b.name,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ComparisonRankingGraph(
                pointsA: a.rankingHistory ?? [],
                pointsB: b.rankingHistory ?? [],
                nameA: a.name,
                nameB: b.name,
                colorA: const Color(0xFF0F9D58),
                colorB: const Color(0xFF5856D6),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildComparisonResults() {
    final a = _playerA!;
    final b = _playerB!;
    final hasHistory = _h2h != null && _h2h!.history.isNotEmpty;

    return FadeTransition(
      opacity: _fadeAnim,
      child: Column(
        children: [
          _buildH2HHero(a, b),
          const SizedBox(height: 20),
          _buildBioTable(a, b),
          const SizedBox(height: 20),
          if (hasHistory) ...[
            _buildEventBreakdown(a),
            const SizedBox(height: 20),
          ],
          _buildTimelineComparison(a, b),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  static const _colorA = Colors.indigo;
  static const _colorB = Colors.pink;
  static const _ink = Color(0xFF1D1D1F);

  Widget _sectionTitle(String text) => Text(text,
      style: const TextStyle(
          color: _ink, fontWeight: FontWeight.bold, letterSpacing: 1));

  // ── Hero: photos, names, H2H win count ─────────────────────────
  Widget _buildH2HHero(Player a, Player b) {
    final h = _h2h?.stats;
    return GlassContainer(
      borderRadius: 20,
      opacity: 0.1,
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeroPlayer(a, _colorA),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildWinCount(h?.player1Wins, _colorA,
                            h != null && h.player1Wins > h.player2Wins),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('VS',
                              style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold)),
                        ),
                        _buildWinCount(h?.player2Wins, _colorB,
                            h != null && h.player2Wins > h.player1Wins),
                      ],
                    ),
                    const Text('WINS',
                        style: TextStyle(
                            color: Colors.grey,
                            fontSize: 10,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              _buildHeroPlayer(b, _colorB),
            ],
          ),
          if (h != null && h.matchesPlayed > 0) ...[
            const SizedBox(height: 16),
            _buildWinShareBar(h),
          ],
        ],
      ),
    );
  }

  Widget _buildWinCount(int? wins, Color color, bool leads) {
    return Text(wins?.toString() ?? '-',
        style: TextStyle(
            color: leads ? color : _ink,
            fontSize: 38,
            height: 1.1,
            fontWeight: FontWeight.w800));
  }

  Widget _buildHeroPlayer(Player p, Color accent) {
    final rank = _validRank(p.ranking);
    final meta = [
      if (p.country != null) p.country!,
      if (rank != null) 'Rank #$rank',
    ].join(' · ');
    return Expanded(
      child: Column(
        children: [
          _Avatar(imageUrl: p.imageUrl, name: p.name, size: 76, accent: accent),
          const SizedBox(height: 10),
          Text(p.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: _ink, fontSize: 15, fontWeight: FontWeight.bold)),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(meta,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: accent, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }

  Widget _buildWinShareBar(H2HStats h) {
    TextStyle pct(Color c) =>
        TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                if (h.player1Wins > 0)
                  Expanded(
                      flex: h.player1Wins, child: Container(color: _colorA)),
                if (h.player2Wins > 0)
                  Expanded(
                      flex: h.player2Wins, child: Container(color: _colorB)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('${h.player1WinPct.toStringAsFixed(0)}%', style: pct(_colorA)),
            const Spacer(),
            Text('${h.matchesPlayed} matches played',
                style: const TextStyle(color: Colors.grey, fontSize: 11)),
            const Spacer(),
            Text('${h.player2WinPct.toStringAsFixed(0)}%', style: pct(_colorB)),
          ],
        ),
      ],
    );
  }

  // ── Bio table: value | LABEL | value ───────────────────────────
  int? _validRank(int? r) => (r == null || r >= 9999) ? null : r;

  String? _stylepart(Player p, int i) {
    final parts = (p.playingStyle ?? '').split(',');
    if (parts.length <= i) return null;
    final s = parts[i].trim();
    return s.isEmpty ? null : s;
  }

  num? _money(String? s) =>
      s == null ? null : num.tryParse(s.replaceAll(RegExp(r'[^0-9.]'), ''));

  double? _winPct(Player p) {
    final total = p.wins + p.losses;
    return total > 0 ? p.wins / total * 100 : null;
  }

  Widget _buildBioTable(Player a, Player b) {
    final rankA = _validRank(a.ranking), rankB = _validRank(b.ranking);
    final highA = _validRank(a.highestRanking ?? a.careerHighRank);
    final highB = _validRank(b.highestRanking ?? b.careerHighRank);
    final pctA = _winPct(a), pctB = _winPct(b);
    String wl(Player p) =>
        (p.wins + p.losses) > 0 ? '${p.wins}/${p.losses}' : '-';

    final rows = <_BioRow>[
      _BioRow('Rank', rankA != null ? '#$rankA' : '-',
          rankB != null ? '#$rankB' : '-',
          aNum: rankA, bNum: rankB, lowerIsBetter: true),
      _BioRow('Age', a.age?.toString() ?? '-', b.age?.toString() ?? '-'),
      _BioRow('Height', a.height ?? '-', b.height ?? '-'),
      _BioRow('Weight', a.weight ?? '-', b.weight ?? '-'),
      _BioRow('Plays', _stylepart(a, 0) ?? '-', _stylepart(b, 0) ?? '-'),
      _BioRow('Backhand', _stylepart(a, 1) ?? '-', _stylepart(b, 1) ?? '-'),
      _BioRow('Turned Pro', a.turnedPro ?? '-', b.turnedPro ?? '-'),
      _BioRow('Career High', highA != null ? '#$highA' : '-',
          highB != null ? '#$highB' : '-',
          aNum: highA, bNum: highB, lowerIsBetter: true),
      _BioRow('Career W/L', wl(a), wl(b),
          aNum: a.wins + a.losses > 0 ? a.wins : null,
          bNum: b.wins + b.losses > 0 ? b.wins : null),
      _BioRow(
          'Win %',
          pctA != null ? '${pctA.toStringAsFixed(1)}%' : '-',
          pctB != null ? '${pctB.toStringAsFixed(1)}%' : '-',
          aNum: pctA,
          bNum: pctB),
      _BioRow('Career Prize Money', a.prizeMoney ?? '-', b.prizeMoney ?? '-',
          aNum: _money(a.prizeMoney), bNum: _money(b.prizeMoney)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('PLAYER BIO'),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: 16,
          opacity: 0.1,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++)
                _buildStatRow(rows[i], shaded: i.isOdd),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatRow(_BioRow r, {bool shaded = false}) {
    bool aWins = false, bWins = false;
    if (r.aNum != null && r.bNum != null) {
      aWins = r.lowerIsBetter ? r.aNum! < r.bNum! : r.aNum! > r.bNum!;
      bWins = r.lowerIsBetter ? r.bNum! < r.aNum! : r.bNum! > r.aNum!;
    }
    TextStyle value(bool wins, Color accent) => TextStyle(
        color: wins ? accent : _ink,
        fontSize: 13,
        fontWeight: wins ? FontWeight.w800 : FontWeight.w600);

    return Container(
      color: shaded ? Colors.black.withOpacity(0.025) : null,
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(r.aVal,
                textAlign: TextAlign.start, style: value(aWins, _colorA)),
          ),
          Expanded(
            flex: 4,
            child: Text(r.label.toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 10,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.bold)),
          ),
          Expanded(
            flex: 5,
            child: Text(r.bVal,
                textAlign: TextAlign.end, style: value(bWins, _colorB)),
          ),
        ],
      ),
    );
  }

  // ── Event breakdown: past meetings ─────────────────────────────
  Widget _buildEventBreakdown(Player a) {
    const hdr = TextStyle(
        color: Colors.grey,
        fontSize: 10,
        letterSpacing: 0.8,
        fontWeight: FontWeight.bold);
    final history = _h2h!.history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('EVENT BREAKDOWN'),
        const SizedBox(height: 12),
        GlassContainer(
          borderRadius: 16,
          opacity: 0.1,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(14, 6, 14, 8),
                child: Row(
                  children: [
                    SizedBox(width: 44, child: Text('YEAR', style: hdr)),
                    Expanded(child: Text('EVENT / ROUND', style: hdr)),
                    Text('WINNER / SCORE', style: hdr),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.black.withOpacity(0.06)),
              for (var i = 0; i < history.length; i++)
                _buildMatchRow(history[i], a, shaded: i.isOdd),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMatchRow(H2HMatch m, Player a, {bool shaded = false}) {
    final winColor = m.winnerId == a.id ? _colorA : _colorB;
    final parts = m.winnerName.trim().split(' ');
    final shortName = parts.length > 1
        ? '${parts.first[0]}. ${parts.sublist(1).join(' ')}'
        : m.winnerName;

    return Container(
      color: shaded ? Colors.black.withOpacity(0.025) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text('${m.year}',
                style: const TextStyle(
                    color: _ink, fontSize: 13, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.event,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: _ink, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Row(
                  children: [
                    _buildSurfaceChip(m.surface),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(m.round,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(color: Colors.grey, fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(shortName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: winColor,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 3),
                Text(m.score,
                    style: const TextStyle(
                        color: Colors.black54, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSurfaceChip(String surface) {
    final color = switch (surface.toLowerCase()) {
      'clay' => const Color(0xFFC0622F),
      'grass' => const Color(0xFF2E7D32),
      _ => const Color(0xFF1E6FD9),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(surface,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      height: 300,
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.compare_arrows,
              color: Colors.grey.withOpacity(0.3), size: 100),
          const SizedBox(height: 20),
          Text(
              'Select two players and press COMPARE\nto see the player comparison analysis',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.withOpacity(0.5))),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final Color accent;
  const _Avatar(
      {required this.imageUrl,
      required this.name,
      required this.size,
      required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: accent.withOpacity(0.3), width: 2),
        color: accent.withOpacity(0.1),
      ),
      child: ClipOval(
        child: imageUrl != null
            ? Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => _initials(),
              )
            : _initials(),
      ),
    );
  }

  Widget _initials() {
    final parts = name.trim().split(' ');
    final text = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'
        : name.isNotEmpty
            ? name[0]
            : '?';
    return Center(
        child: Text(text.toUpperCase(),
            style: TextStyle(
                color: accent,
                fontWeight: FontWeight.bold,
                fontSize: size * 0.4)));
  }
}

class _BioRow {
  final String label;
  final String aVal;
  final String bVal;
  final num? aNum;
  final num? bNum;
  final bool lowerIsBetter;
  const _BioRow(this.label, this.aVal, this.bVal,
      {this.aNum, this.bNum, this.lowerIsBetter = false});
}
