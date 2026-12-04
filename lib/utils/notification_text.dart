import '../models/app_notification.dart';

/// What a notification shows, as opposed to what it stores. The stored
/// message of a request carries lines the app reads back (the requester's
/// email ID, the approval level); people only need the name.
abstract final class NotificationText {
  static final _email = RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$');

  /// Lines kept for the app, never shown.
  static const _hiddenLabels = {'requested by email', 'level'};

  static bool _hidden(String line) {
    final i = line.indexOf(':');
    if (i <= 0) return false;
    final label = line.substring(0, i).trim().toLowerCase();
    final value = line.substring(i + 1).trim();
    // "Employee ID: devaraj@…" and any other "label: email" line.
    return _hiddenLabels.contains(label) || _email.hasMatch(value);
  }

  /// The message without email IDs and internal lines.
  static String message(AppNotification n) => [
        for (final line in n.message.split('\n'))
          if (!_hidden(line)) line,
      ].join('\n').trim();

  /// "Lead #26 · Kannivakkam- 200000 Sqft JV" — the name only when the
  /// notification does not already say it. '' when it is not about a lead.
  /// [nameOf] gives the lead's name ('Lead #26' or '' when unknown).
  static String lead(AppNotification n, String Function(String id) nameOf) {
    final id = n.leadId?.trim() ?? '';
    if (id.isEmpty) return '';
    final name = nameOf(id).trim();
    final known = name.isNotEmpty && name != 'Lead #$id';
    final mentioned =
        known && (n.title.contains(name) || n.message.contains(name));
    return known && !mentioned ? 'Lead #$id · $name' : 'Lead #$id';
  }

  /// One line for the bell and the pop-up: the lead, then the message.
  static String summary(AppNotification n, String Function(String id) nameOf) =>
      [
        lead(n, nameOf),
        message(n).replaceAll('\n', ' · '),
      ].where((s) => s.isNotEmpty).join(' · ');
}
