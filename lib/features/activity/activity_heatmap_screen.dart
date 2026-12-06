import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/models/photo_entry.dart';

/// 52-week tactile contribution heatmap, shooting streak metrics, favorite
/// film style / lens analytics, and recent daily darkroom breakdown.
class ActivityHeatmapScreen extends StatefulWidget {
  const ActivityHeatmapScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  @override
  State<ActivityHeatmapScreen> createState() => _ActivityHeatmapScreenState();
}

class _ActivityHeatmapScreenState extends State<ActivityHeatmapScreen> {
  String? _selectedDayKey;

  static const List<String> _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _dayKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseUtcDay(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  static String _formatDisplayDate(DateTime dt) {
    return '${_monthNames[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  _ActivityStats _computeStats(
    Map<String, int> counts,
    List<PhotoEntry> filmRoll,
    DateTime todayUtc,
  ) {
    var totalShots = 0;
    final activeDays = <DateTime>[];

    for (final entry in counts.entries) {
      if (entry.value <= 0) continue;
      totalShots += entry.value;
      final parsed = _parseUtcDay(entry.key);
      if (parsed != null) {
        activeDays.add(parsed);
      }
    }

    activeDays.sort();

    // Longest consecutive daily streak across history
    var longestStreak = 0;
    var run = 0;
    DateTime? prevDay;
    for (final day in activeDays) {
      if (prevDay != null && day.difference(prevDay).inDays == 1) {
        run++;
      } else if (prevDay == null || day.difference(prevDay).inDays > 1) {
        run = 1;
      }
      if (run > longestStreak) {
        longestStreak = run;
      }
      prevDay = day;
    }

    // Current daily streak ending today (or yesterday if today hasn't been shot yet)
    var currentStreak = 0;
    DateTime cursor = todayUtc;
    if ((counts[_dayKey(cursor)] ?? 0) <= 0) {
      cursor = todayUtc.subtract(const Duration(days: 1));
    }
    while ((counts[_dayKey(cursor)] ?? 0) > 0) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // Favorite style & most used lens from film roll
    final styleFreq = <String, int>{};
    final lensFreq = <String, int>{};
    for (final photo in filmRoll) {
      final styleName = photo.recipe.styleName.trim();
      if (styleName.isNotEmpty) {
        styleFreq[styleName] = (styleFreq[styleName] ?? 0) + 1;
      }
      final lensLabel = photo.lensLabel.trim();
      if (lensLabel.isNotEmpty) {
        lensFreq[lensLabel] = (lensFreq[lensLabel] ?? 0) + 1;
      }
    }

    String topKey(Map<String, int> freq) {
      if (freq.isEmpty) return '—';
      String best = freq.keys.first;
      var bestCount = freq[best]!;
      for (final e in freq.entries) {
        if (e.value > bestCount) {
          best = e.key;
          bestCount = e.value;
        }
      }
      return best;
    }

    return _ActivityStats(
      totalShots: totalShots,
      currentStreak: currentStreak,
      longestStreak: longestStreak,
      favoriteStyle: topKey(styleFreq),
      mostUsedLens: topKey(lensFreq),
    );
  }

  Color _cellColor({
    required int count,
    required int maxCount,
    required Color accent,
    required Color emptyColor,
    required bool isFuture,
  }) {
    if (isFuture) return emptyColor.withValues(alpha: 0.35);
    if (count <= 0) return emptyColor;

    final ratio = maxCount <= 1 ? 1.0 : (count / maxCount).clamp(0.0, 1.0);
    final double alpha;
    if (ratio <= 0.25) {
      alpha = 0.28;
    } else if (ratio <= 0.55) {
      alpha = 0.50;
    } else if (ratio <= 0.80) {
      alpha = 0.74;
    } else {
      alpha = 1.0;
    }
    return Color.lerp(emptyColor, accent, alpha)!;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final colorway = widget.controller.activeColorway;
        final accent = colorway.accentColor;
        final counts = widget.controller.activityCounts;
        final filmRoll = widget.controller.filmRoll;

        final now = DateTime.now();
        final todayUtc = DateTime.utc(now.year, now.month, now.day);
        final stats = _computeStats(counts, filmRoll, todayUtc);

        final daysFromSunday = todayUtc.weekday % 7;
        final endOfCurrentWeek =
            todayUtc.add(Duration(days: 6 - daysFromSunday));
        final gridStart =
            endOfCurrentWeek.subtract(const Duration(days: 52 * 7 - 1));

        var maxDayCount = 1;
        for (final v in counts.values) {
          if (v > maxDayCount) maxDayCount = v;
        }

        final selectedKey = _selectedDayKey ?? _dayKey(todayUtc);
        final selectedCount = counts[selectedKey] ?? 0;
        final selectedDate = _parseUtcDay(selectedKey) ?? todayUtc;

        // Recent active days sorted descending
        final recentDays = counts.entries
            .where((e) => e.value > 0 && _parseUtcDay(e.key) != null)
            .map((e) => _DayActivity(
                  key: e.key,
                  date: _parseUtcDay(e.key)!,
                  count: e.value,
                ))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));

        // Group roll items by day key for quick context tags in breakdown
        final entriesByDay = <String, List<PhotoEntry>>{};
        for (final p in filmRoll) {
          final k = _dayKey(p.capturedAt);
          entriesByDay.putIfAbsent(k, () => []).add(p);
        }

        return Scaffold(
          backgroundColor: const Color(0xFF0C0D10),
          appBar: AppBar(
            backgroundColor: const Color(0xFF121418),
            foregroundColor: const Color(0xFFF3F4F6),
            elevation: 0,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SHOOTING LOG & STREAKS',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  '52-Week Tactile Shutter Activity',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            children: [
              // 1. 52-Week Tactile Contribution Heatmap
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF15171D),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        const Text(
                          '52-WEEK CONTRIBUTION GRID',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: Color(0xFFE5E7EB),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${_formatDisplayDate(selectedDate)} · $selectedCount ${selectedCount == 1 ? 'shot' : 'shots'}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Weekday legend column
                        Padding(
                          padding: const EdgeInsets.only(top: 18, right: 6),
                          child: Column(
                            children: List.generate(7, (d) {
                              final label = switch (d) {
                                1 => 'M',
                                3 => 'W',
                                5 => 'F',
                                _ => '',
                              };
                              return SizedBox(
                                height: 14,
                                width: 14,
                                child: Center(
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Month markers row
                                Row(
                                  children: List.generate(52, (w) {
                                    final colStart = gridStart
                                        .add(Duration(days: w * 7));
                                    final prevCol = gridStart
                                        .add(Duration(days: (w - 1) * 7));
                                    final showMonth = w == 0 ||
                                        colStart.month != prevCol.month;
                                    return SizedBox(
                                      width: 14,
                                      height: 16,
                                      child: showMonth
                                          ? OverflowBox(
                                              maxWidth: 32,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                _monthNames[colStart.month - 1],
                                                style: const TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF9CA3AF),
                                                ),
                                              ),
                                            )
                                          : null,
                                    );
                                  }),
                                ),
                                const SizedBox(height: 2),
                                // 52 week columns x 7 day cells
                                Row(
                                  children: List.generate(52, (w) {
                                    return Column(
                                      children: List.generate(7, (d) {
                                        final cellDate = gridStart.add(
                                          Duration(days: w * 7 + d),
                                        );
                                        final isFuture =
                                            cellDate.isAfter(todayUtc);
                                        final key = _dayKey(cellDate);
                                        final count =
                                            isFuture ? 0 : (counts[key] ?? 0);
                                        final isSelected = key == selectedKey;
                                        final bg = _cellColor(
                                          count: count,
                                          maxCount: maxDayCount,
                                          accent: accent,
                                          emptyColor: const Color(0xFF20242D),
                                          isFuture: isFuture,
                                        );
                                        return GestureDetector(
                                          onTap: isFuture
                                              ? null
                                              : () {
                                                  setState(() {
                                                    _selectedDayKey = key;
                                                  });
                                                },
                                          child: Container(
                                            width: 11,
                                            height: 11,
                                            margin: const EdgeInsets.all(1.5),
                                            decoration: BoxDecoration(
                                              color: bg,
                                              borderRadius:
                                                  BorderRadius.circular(2.5),
                                              border: Border.all(
                                                color: isSelected
                                                    ? Colors.white
                                                    : (count > 0
                                                        ? Colors.white
                                                            .withValues(
                                                                alpha: 0.16)
                                                        : Colors.white
                                                            .withValues(
                                                                alpha: 0.04)),
                                                width: isSelected ? 1.3 : 0.6,
                                              ),
                                            ),
                                          ),
                                        );
                                      }),
                                    );
                                  }),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const Text(
                          'Less',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                        const SizedBox(width: 6),
                        for (final alpha in [0.0, 0.28, 0.50, 0.74, 1.0])
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: alpha == 0.0
                                  ? const Color(0xFF20242D)
                                  : Color.lerp(
                                      const Color(0xFF20242D),
                                      accent,
                                      alpha,
                                    ),
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          ),
                        const SizedBox(width: 6),
                        const Text(
                          'More',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Summary Metric Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final cardW = math.max(
                    136.0,
                    (constraints.maxWidth - 10) / 2,
                  );
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _MetricCard(
                        width: cardW,
                        label: 'TOTAL SHOTS',
                        value: '${stats.totalShots}',
                        icon: Icons.camera_alt_outlined,
                        accentColor: accent,
                      ),
                      _MetricCard(
                        width: cardW,
                        label: 'CURRENT STREAK',
                        value:
                            '${stats.currentStreak} ${stats.currentStreak == 1 ? 'day' : 'days'}',
                        icon: Icons.local_fire_department_outlined,
                        accentColor: accent,
                      ),
                      _MetricCard(
                        width: cardW,
                        label: 'LONGEST STREAK',
                        value:
                            '${stats.longestStreak} ${stats.longestStreak == 1 ? 'day' : 'days'}',
                        icon: Icons.emoji_events_outlined,
                        accentColor: accent,
                      ),
                      _MetricCard(
                        width: cardW,
                        label: 'FAVORITE STYLE',
                        value: stats.favoriteStyle,
                        icon: Icons.palette_outlined,
                        accentColor: accent,
                      ),
                      _MetricCard(
                        width: constraints.maxWidth,
                        label: 'MOST USED LENS',
                        value: stats.mostUsedLens,
                        icon: Icons.camera_outlined,
                        accentColor: accent,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 22),

              // 3. Recent Daily Breakdown List
              const Text(
                'RECENT DAILY BREAKDOWN',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  color: Color(0xFFE5E7EB),
                ),
              ),
              const SizedBox(height: 10),
              if (recentDays.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF15171D),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        Icons.shutter_speed_outlined,
                        size: 32,
                        color: Color(0xFF6B7280),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'No frames logged yet',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFE5E7EB),
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Capture photos or videos on the viewfinder to track daily streaks and film stock trends.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...recentDays.take(30).map((day) {
                  final dayShots = entriesByDay[day.key] ?? const [];
                  final uniqueStyles = dayShots
                      .map((e) => e.recipe.styleName)
                      .toSet()
                      .take(3)
                      .join(' · ');
                  final barFraction =
                      (day.count / math.max(1, maxDayCount)).clamp(0.08, 1.0);
                  final isToday = day.key == _dayKey(todayUtc);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15171D),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: day.key == selectedKey
                            ? accent
                            : Colors.white.withValues(alpha: 0.07),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    _formatDisplayDate(day.date),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFF3F4F6),
                                    ),
                                  ),
                                  if (isToday)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        'TODAY',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${day.count} ${day.count == 1 ? 'shot' : 'shots'}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: barFraction,
                            minHeight: 5,
                            backgroundColor: const Color(0xFF222631),
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                        if (uniqueStyles.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            uniqueStyles,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF9CA3AF),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}

class _ActivityStats {
  const _ActivityStats({
    required this.totalShots,
    required this.currentStreak,
    required this.longestStreak,
    required this.favoriteStyle,
    required this.mostUsedLens,
  });

  final int totalShots;
  final int currentStreak;
  final int longestStreak;
  final String favoriteStyle;
  final String mostUsedLens;
}

class _DayActivity {
  const _DayActivity({
    required this.key,
    required this.date,
    required this.count,
  });

  final String key;
  final DateTime date;
  final int count;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.width,
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
  });

  final double width;
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: const Color(0xFF15171D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: accentColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: Color(0xFFF9FAFB),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
