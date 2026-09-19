import 'package:flutter/material.dart';
import 'package:tidistockmobileapp/service/ApiService.dart';
import 'package:tidistockmobileapp/components/home/market/moon_phases_data.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Theme.of(context).primaryColor,
          unselectedLabelColor: Colors.grey.shade600,
          indicatorColor: Theme.of(context).primaryColor,
          tabs: const [
            Tab(text: 'Moon Phases'),
            Tab(text: 'Market Holidays'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _MoonPhasesTab(),
          _MarketHolidaysTab(),
        ],
      ),
    );
  }
}

// ============== Market Holidays Tab ==============
class _MarketHolidaysTab extends StatefulWidget {
  const _MarketHolidaysTab();

  @override
  State<_MarketHolidaysTab> createState() => _MarketHolidaysTabState();
}

class _MarketHolidaysTabState extends State<_MarketHolidaysTab>
    with AutomaticKeepAliveClientMixin {
  List<dynamic> _data = [];
  bool _loading = true;
  String? _error;
  int? _nextHolidayIndex;
  final ScrollController _scrollController = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await ApiService().getCachedMarketHolidays(
        onData: (data, {required fromCache}) {
          if (!mounted) return;
          final list = data is List ? data : <dynamic>[];
          final now = DateTime.now();
          int? nextIdx;
          for (int i = 0; i < list.length; i++) {
            try {
              final d = DateTime.parse(list[i]['date']);
              if (d.isAfter(now)) {
                nextIdx = i;
                break;
              }
            } catch (_) {}
          }
          setState(() {
            _data = list;
            _nextHolidayIndex = nextIdx;
            _loading = false;
            _error = null;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (nextIdx != null && _scrollController.hasClients) {
              _scrollController.animateTo(
                (nextIdx * 90).toDouble(),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeInOut,
              );
            }
          });
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load holidays. Please check your connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: Colors.red.shade400, size: 48),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _load();
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_data.isEmpty) {
      return const Center(child: Text('No holidays available'));
    }

    final now = DateTime.now();
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: _data.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final h = _data[index];
        DateTime date;
        try {
          date = DateTime.parse(h['date']);
        } catch (_) {
          return const SizedBox.shrink();
        }
        final formatted =
            "${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year} (${h['day'] ?? ''})";

        final isToday = date.year == now.year &&
            date.month == now.month &&
            date.day == now.day;
        final isUpcoming = index == _nextHolidayIndex && !isToday;

        Color bg = Colors.grey.shade50;
        Color borderColor = Colors.grey.shade200;
        Color textColor = Colors.black87;
        Color iconColor = Colors.grey.shade700;

        if (isToday) {
          bg = Colors.green.shade50;
          borderColor = Colors.green.shade400;
          textColor = Colors.green.shade800;
          iconColor = Colors.green.shade700;
        } else if (isUpcoming) {
          bg = Colors.orange.shade50;
          borderColor = Colors.orange.shade400;
          textColor = Colors.orange.shade800;
          iconColor = Colors.orange.shade700;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: borderColor.withOpacity(0.25),
                child: Icon(Icons.event, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h['occasion'] ?? '',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: (isToday || isUpcoming)
                            ? FontWeight.bold
                            : FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(formatted,
                        style: TextStyle(
                            fontSize: 12,
                            color: textColor.withOpacity(0.75))),
                  ],
                ),
              ),
              if (isToday) _Tag(text: 'Today', color: Colors.green.shade600),
              if (isUpcoming)
                _Tag(text: 'Next', color: Colors.orange.shade600),
            ],
          ),
        );
      },
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color, width: 1),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.bold, color: color)),
    );
  }
}

// ============== Moon Phases Tab ==============
class _MoonPhasesTab extends StatefulWidget {
  const _MoonPhasesTab();

  @override
  State<_MoonPhasesTab> createState() => _MoonPhasesTabState();
}

class _MoonPhasesTabState extends State<_MoonPhasesTab>
    with AutomaticKeepAliveClientMixin {
  late DateTime _displayMonth;

  static const List<String> _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const List<String> _monthShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  // Theme-consistent monochrome palette with a single warm accent for the moon.
  static const Color _ink = Color(0xFF111827);        // primary dark text
  static const Color _muted = Color(0xFF6B7280);      // secondary text
  static const Color _hairline = Color(0xFFE5E7EB);   // borders
  static const Color _surface = Color(0xFFF9FAFB);    // soft card bg
  static const Color _moonGold = Color(0xFFF59E0B);   // full moon accent
  static const Color _night = Color(0xFF1F2937);      // new moon

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _displayMonth = DateTime(now.year, now.month);
  }

  void _goPrev() {
    setState(() {
      _displayMonth =
          DateTime(_displayMonth.year, _displayMonth.month - 1);
    });
  }

  void _goNext() {
    setState(() {
      _displayMonth =
          DateTime(_displayMonth.year, _displayMonth.month + 1);
    });
  }

  // First full/new moon (UTC) that falls within the currently displayed month.
  // Returns null if the displayed month has no such phase (rare for full moons,
  // doesn't happen for new moons within our data range).
  DateTime? _phaseInDisplayMonth(bool isFull) {
    final list = isFull ? kFullMoonsUtc : kNewMoonsUtc;
    for (final iso in list) {
      final dUtc = DateTime.parse(iso);
      if (dUtc.year == _displayMonth.year &&
          dUtc.month == _displayMonth.month) {
        return dUtc;
      }
    }
    return null;
  }

  String _formatPhaseDate(DateTime? d) {
    if (d == null) return '—';
    return '${d.day} ${_monthShort[d.month - 1]}';
  }

  // Convert UTC to IST (UTC+5:30) and format as "h:mm a IST" (12-hour clock).
  String _formatPhaseTimeIst(DateTime? utcDt) {
    if (utcDt == null) return '';
    final ist = utcDt.add(const Duration(hours: 5, minutes: 30));
    int h = ist.hour;
    final m = ist.minute;
    final period = h >= 12 ? 'PM' : 'AM';
    h = h % 12;
    if (h == 0) h = 12;
    return '$h:${m.toString().padLeft(2, '0')} $period IST';
  }

  int? _daysFromToday(DateTime? d) {
    if (d == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dDay = DateTime(d.year, d.month, d.day);
    return dDay.difference(today).inDays;
  }

  Set<int> _phaseDaysOfMonth(List<String> table) {
    final yy = _displayMonth.year;
    final mm = _displayMonth.month;
    final result = <int>{};
    for (final iso in table) {
      final dUtc = DateTime.parse(iso);
      if (dUtc.year == yy && dUtc.month == mm) {
        result.add(dUtc.day);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final newMoonDays = _phaseDaysOfMonth(kNewMoonsUtc);
    final fullMoonDays = _phaseDaysOfMonth(kFullMoonsUtc);

    final firstOfMonth =
        DateTime(_displayMonth.year, _displayMonth.month, 1);
    final daysInMonth =
        DateTime(_displayMonth.year, _displayMonth.month + 1, 0).day;
    final firstWeekdayOffset = firstOfMonth.weekday % 7;

    final today = DateTime.now();
    final isCurrentMonth = today.year == _displayMonth.year &&
        today.month == _displayMonth.month;

    final monthFull = _phaseInDisplayMonth(true);
    final monthNew = _phaseInDisplayMonth(false);

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          _buildSummaryCard(monthFull, monthNew),
          _buildMonthHeader(),
          _buildWeekdayRow(),
          const SizedBox(height: 4),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: 0.85,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemCount: 42,
              itemBuilder: (context, index) {
                final dayNum = index - firstWeekdayOffset + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const SizedBox.shrink();
                }
                final isNew = newMoonDays.contains(dayNum);
                final isFull = fullMoonDays.contains(dayNum);
                final isToday = isCurrentMonth && dayNum == today.day;
                return _DayCell(
                  day: dayNum,
                  isNewMoon: isNew,
                  isFullMoon: isFull,
                  isToday: isToday,
                );
              },
            ),
          ),
          _buildLegend(),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(DateTime? monthFull, DateTime? monthNew) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF111827), Color(0xFF1F2937)],
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _summaryItem(
              icon: _MoonGlyph(filled: true, color: _moonGold, size: 22),
              label: 'Full Moon',
              date: _formatPhaseDate(monthFull),
              time: _formatPhaseTimeIst(monthFull),
              days: _daysFromToday(monthFull),
            ),
          ),
          Container(
            width: 1,
            height: 56,
            color: Colors.white.withOpacity(0.12),
          ),
          Expanded(
            child: _summaryItem(
              icon: const _MoonGlyph(
                  filled: false, color: Color(0xFFE5E7EB), size: 22),
              label: 'New Moon',
              date: _formatPhaseDate(monthNew),
              time: _formatPhaseTimeIst(monthNew),
              days: _daysFromToday(monthNew),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryItem({
    required Widget icon,
    required String label,
    required String date,
    required String time,
    required int? days,
  }) {
    String trail;
    if (days == null) {
      trail = '';
    } else if (days == 0) {
      trail = 'Today';
    } else if (days == 1) {
      trail = 'Tomorrow';
    } else if (days == -1) {
      trail = 'Yesterday';
    } else if (days > 1) {
      trail = 'in $days days';
    } else {
      trail = '${-days} days ago';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withOpacity(0.65),
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  date,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
                if (time.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    time,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withOpacity(0.85),
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
                if (trail.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    trail,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withOpacity(0.55),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          _navButton(icon: Icons.chevron_left, onTap: _goPrev),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _monthNames[_displayMonth.month - 1],
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                      letterSpacing: 0.2,
                    ),
                  ),
                  Text(
                    '${_displayMonth.year}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: _muted,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _navButton(icon: Icons.chevron_right, onTap: _goNext),
        ],
      ),
    );
  }

  Widget _navButton({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: _surface,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _hairline, width: 1),
          ),
          child: Icon(icon, size: 20, color: _ink),
        ),
      ),
    );
  }

  Widget _buildWeekdayRow() {
    const days = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: days
            .map(
              (d) => Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _muted,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildLegend() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _LegendChip(
            icon: _MoonGlyph(filled: true, color: _moonGold, size: 14),
            label: 'Full Moon',
          ),
          const SizedBox(width: 10),
          const _LegendChip(
            icon: _MoonGlyph(filled: false, color: _night, size: 14),
            label: 'New Moon',
          ),
        ],
      ),
    );
  }

}

class _DayCell extends StatelessWidget {
  final int day;
  final bool isNewMoon;
  final bool isFullMoon;
  final bool isToday;
  const _DayCell({
    required this.day,
    required this.isNewMoon,
    required this.isFullMoon,
    required this.isToday,
  });

  @override
  Widget build(BuildContext context) {
    final isPhase = isFullMoon || isNewMoon;

    Color textColor;
    BoxDecoration decoration;

    if (isFullMoon) {
      textColor = const Color(0xFF78350F);
      decoration = BoxDecoration(
        gradient: const RadialGradient(
          center: Alignment(-0.2, -0.2),
          radius: 0.95,
          colors: [Color(0xFFFEF3C7), Color(0xFFFCD34D)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFF59E0B).withOpacity(0.55),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF59E0B).withOpacity(0.18),
            blurRadius: 8,
            spreadRadius: 0,
            offset: const Offset(0, 2),
          ),
        ],
      );
    } else if (isNewMoon) {
      textColor = Colors.white;
      decoration = BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1F2937), Color(0xFF111827)],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      );
    } else if (isToday) {
      textColor = const Color(0xFF111827);
      decoration = BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF111827), width: 1.5),
      );
    } else {
      textColor = const Color(0xFF374151);
      decoration = BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      );
    }

    return Container(
      decoration: decoration,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '$day',
            style: TextStyle(
              fontSize: 14,
              fontWeight:
                  (isPhase || isToday) ? FontWeight.w700 : FontWeight.w500,
              color: textColor,
              height: 1.0,
            ),
          ),
          if (isPhase) ...[
            const SizedBox(height: 3),
            _MoonGlyph(
              filled: isFullMoon,
              color: isFullMoon
                  ? const Color(0xFF78350F)
                  : Colors.white.withOpacity(0.85),
              size: 9,
            ),
          ],
        ],
      ),
    );
  }
}

class _MoonGlyph extends StatelessWidget {
  final bool filled;
  final Color color;
  final double size;
  const _MoonGlyph({
    required this.filled,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: size * 0.18),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  final Widget icon;
  final String label;
  const _LegendChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
            ),
          ),
        ],
      ),
    );
  }
}
