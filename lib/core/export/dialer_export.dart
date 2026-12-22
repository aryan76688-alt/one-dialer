import 'dart:convert';

import '../../features/recents/call_log.dart';
import '../contacts/contacts_repository.dart';

/// Pure exporters for call logs, per-contact history + notes, and vCards.
class DialerExport {
  static String _csvCell(String raw) {
    final escaped = raw.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Formats [calls] (plus optional call notes lookup) as UTF-8 CSV.
  static String callsToCsv(
    Iterable<CallLogEntry> calls, {
    String? Function(CallLogEntry call)? noteFor,
  }) {
    final out = StringBuffer('id,date_iso,type,name,number,duration_seconds,sim_id,note\n');
    for (final c in calls) {
      final note = noteFor?.call(c) ?? '';
      out
        ..write(c.id)
        ..write(',')
        ..write(_csvCell(c.date.toIso8601String()))
        ..write(',')
        ..write(_csvCell(c.type.name))
        ..write(',')
        ..write(_csvCell(c.name ?? ''))
        ..write(',')
        ..write(_csvCell(c.number))
        ..write(',')
        ..write(c.duration.inSeconds)
        ..write(',')
        ..write(_csvCell(c.simId ?? ''))
        ..write(',')
        ..write(_csvCell(note))
        ..writeln();
    }
    return out.toString();
  }

  /// Formats [calls] as pretty-printed JSON.
  static String callsToJson(
    Iterable<CallLogEntry> calls, {
    String? Function(CallLogEntry call)? noteFor,
  }) {
    final rows = [
      for (final c in calls)
        {
          'id': c.id,
          'date': c.date.toIso8601String(),
          'type': c.type.name,
          'name': c.name,
          'number': c.number,
          'durationSeconds': c.duration.inSeconds,
          'simId': c.simId,
          if (noteFor?.call(c) case final n? when n.isNotEmpty) 'note': n,
        },
    ];
    return const JsonEncoder.withIndent('  ').convert(rows);
  }

  /// Generates a standard vCard 3.0 string for [contact] and optional extra [emails] / [note].
  static String contactToVCard(
    DialerContact contact, {
    List<String> emails = const [],
    String? note,
  }) {
    final out = StringBuffer()
      ..writeln('BEGIN:VCARD')
      ..writeln('VERSION:3.0')
      ..writeln('FN:${_escapeVCard(contact.name)}');
    for (var i = 0; i < contact.numbers.length; i++) {
      final label = i < contact.labels.length ? contact.labels[i].toUpperCase() : 'CELL';
      out.writeln('TEL;TYPE=$label:${contact.numbers[i]}');
    }
    for (final email in emails) {
      if (email.trim().isNotEmpty) out.writeln('EMAIL:${_escapeVCard(email.trim())}');
    }
    if (note != null && note.trim().isNotEmpty) {
      out.writeln('NOTE:${_escapeVCard(note.trim())}');
    }
    out.writeln('END:VCARD');
    return out.toString();
  }

  static String _escapeVCard(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll('\n', r'\n').replaceAll(';', r'\;').replaceAll(',', r'\,');
}
