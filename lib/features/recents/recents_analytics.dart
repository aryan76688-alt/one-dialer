import 'call_log.dart';

enum CallDirectionFilter { all, missed, outgoing, incoming }

enum CallDateRangeFilter { all, today, week, month }

class RecentsFilterCriteria {
  const RecentsFilterCriteria({
    this.direction = CallDirectionFilter.all,
    this.simId,
    this.dateRange = CallDateRangeFilter.all,
    this.hasNoteOnly = false,
    this.appsOnly = false,
  });

  final CallDirectionFilter direction;
  final String? simId;
  final CallDateRangeFilter dateRange;
  final bool hasNoteOnly;
  final bool appsOnly;

  bool get hasExtraFilters =>
      simId != null || dateRange != CallDateRangeFilter.all || hasNoteOnly || appsOnly;
}

class ContactCallStat {
  const ContactCallStat({required this.key, required this.label, required this.count, required this.duration});

  final String key;
  final String label;
  final int count;
  final Duration duration;
}

class RecentsSummary {
  const RecentsSummary({
    required this.totalCalls,
    required this.totalDuration,
    required this.outgoingDuration,
    required this.incomingDuration,
    required this.missedCount,
    required this.perSimDurations,
    required this.topContacts,
  });

  static const empty = RecentsSummary(
    totalCalls: 0,
    totalDuration: Duration.zero,
    outgoingDuration: Duration.zero,
    incomingDuration: Duration.zero,
    missedCount: 0,
    perSimDurations: {},
    topContacts: [],
  );

  final int totalCalls;
  final Duration totalDuration;
  final Duration outgoingDuration;
  final Duration incomingDuration;
  final int missedCount;
  final Map<String, Duration> perSimDurations;
  final List<ContactCallStat> topContacts;
}

/// Pre-computes Recents filtering & talk-time statistics outside `build()`.
class RecentsAnalytics {
  static List<CallLogEntry> filterCalls(
    List<CallLogEntry> source, {
    required RecentsFilterCriteria criteria,
    required bool hideBlocked,
    required bool Function(String number) isBlocked,
    required bool Function(CallLogEntry call) hasNote,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final startOfToday = DateTime(clock.year, clock.month, clock.day);
    final cutoff = switch (criteria.dateRange) {
      CallDateRangeFilter.all => null,
      CallDateRangeFilter.today => startOfToday,
      CallDateRangeFilter.week => startOfToday.subtract(const Duration(days: 6)),
      CallDateRangeFilter.month => startOfToday.subtract(const Duration(days: 29)),
    };

    return [
      for (final c in source)
        if ((!hideBlocked || (c.type != CallType.blocked && !isBlocked(c.number))) &&
            (!criteria.appsOnly || c.isApp) &&
            (criteria.simId == null || c.simId == criteria.simId) &&
            (cutoff == null || !c.date.isBefore(cutoff)) &&
            (!criteria.hasNoteOnly || hasNote(c)) &&
            switch (criteria.direction) {
              CallDirectionFilter.all => true,
              CallDirectionFilter.missed => c.isMissed,
              CallDirectionFilter.outgoing => c.type == CallType.outgoing,
              CallDirectionFilter.incoming => c.type == CallType.incoming,
            })
          c,
    ];
  }

  static RecentsSummary summarize(
    Iterable<CallLogEntry> calls, {
    required String Function(CallLogEntry call) labelOf,
    required String Function(CallLogEntry call) keyOf,
  }) {
    var totalCalls = 0;
    var totalSeconds = 0;
    var outgoingSeconds = 0;
    var incomingSeconds = 0;
    var missedCount = 0;
    final perSimSeconds = <String, int>{};
    final contactCounts = <String, int>{};
    final contactSeconds = <String, int>{};
    final contactLabels = <String, String>{};

    for (final c in calls) {
      totalCalls++;
      final secs = c.duration.inSeconds;
      totalSeconds += secs;
      if (c.type == CallType.outgoing) {
        outgoingSeconds += secs;
      } else if (c.type == CallType.incoming) {
        incomingSeconds += secs;
      } else if (c.isMissed) {
        missedCount++;
      }
      if (c.simId case final sim? when sim.isNotEmpty) {
        perSimSeconds[sim] = (perSimSeconds[sim] ?? 0) + secs;
      }
      final key = keyOf(c);
      if (key.isNotEmpty) {
        contactCounts[key] = (contactCounts[key] ?? 0) + 1;
        contactSeconds[key] = (contactSeconds[key] ?? 0) + secs;
        contactLabels.putIfAbsent(key, () => labelOf(c));
      }
    }

    final top = [
      for (final k in contactCounts.keys)
        ContactCallStat(
          key: k,
          label: contactLabels[k] ?? k,
          count: contactCounts[k]!,
          duration: Duration(seconds: contactSeconds[k] ?? 0),
        ),
    ]..sort((a, b) {
      final byDur = b.duration.compareTo(a.duration);
      return byDur != 0 ? byDur : b.count.compareTo(a.count);
    });

    return RecentsSummary(
      totalCalls: totalCalls,
      totalDuration: Duration(seconds: totalSeconds),
      outgoingDuration: Duration(seconds: outgoingSeconds),
      incomingDuration: Duration(seconds: incomingSeconds),
      missedCount: missedCount,
      perSimDurations: {for (final e in perSimSeconds.entries) e.key: Duration(seconds: e.value)},
      topContacts: top.take(5).toList(),
    );
  }
}
