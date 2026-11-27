/// Number / byte / date formatting helpers used across the UI.
///
/// Kept dependency-free (no `intl`) so the app stays tiny and fully offline.
abstract final class Formatters {
  /// `FormatBytesResult`-free byte formatter: 0 B, 812 B, 12.4 KB, 3.1 MB.
  static String bytes(int value) {
    if (value <= 0) {
      return '0 B';
    }
    const List<String> units = <String>['B', 'KB', 'MB', 'GB'];
    double size = value.toDouble();
    int unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final bool isWholeNumber = size >= 100 || size == size.roundToDouble();
    final String text = isWholeNumber
        ? size.round().toString()
        : size.toStringAsFixed(1);
    return '$text ${units[unit]}';
  }

  /// `1 file` / `12 files`.
  static String fileCount(int count) =>
      count == 1 ? '1 file' : '$count files';

  /// `1 branch` / `3 branches`.
  static String branchCount(int count) =>
      count == 1 ? '1 branch' : '$count branches';

  /// `1 project` / `5 projects`.
  static String projectCount(int count) =>
      count == 1 ? '1 project' : '$count projects';

  /// Compact, human readable timestamp (`2024-05-12 14:07`).
  static String dateTime(DateTime value) {
    final DateTime local = value.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  /// Time-only label used by chat bubbles (`14:07`).
  static String time(DateTime value) {
    final DateTime local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  /// `42 s`, `1 m 42 s`, `1 h 05 m` — the elapsed labels in agent activity.
  static String duration(int milliseconds) {
    if (milliseconds <= 0) {
      return '0 s';
    }
    final int totalSeconds = (milliseconds / 1000).round();
    if (totalSeconds < 60) {
      return '${totalSeconds < 1 ? 1 : totalSeconds} s';
    }
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    if (minutes < 60) {
      return seconds == 0 ? '$minutes m' : '$minutes m $seconds s';
    }
    final int hours = minutes ~/ 60;
    final int remainingMinutes = minutes % 60;
    return remainingMinutes == 0
        ? '$hours h'
        : '$hours h $remainingMinutes m';
  }

  /// `just now`, `5 min ago`, `3 h ago`, `2 d ago`, else the full date.
  static String relativeTime(DateTime value, {DateTime? now}) {
    final DateTime reference = (now ?? DateTime.now()).toUtc();
    final Duration diff = reference.difference(value.toUtc());
    if (diff.isNegative || diff.inMinutes < 1) {
      return 'just now';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} min ago';
    }
    if (diff.inHours < 24) {
      return '${diff.inHours} h ago';
    }
    if (diff.inDays < 7) {
      return '${diff.inDays} d ago';
    }
    return dateTime(value).split(' ').first;
  }

  /// Turns a free-form project name into a safe folder-ish slug.
  static String slugify(String value) {
    final String lowered = value.trim().toLowerCase();
    final String replaced = lowered.replaceAll(
      RegExp('[^a-z0-9]+'),
      '-',
    );
    final String trimmed = replaced.replaceAll(RegExp('(^-+)|(-+\$)'), '');
    if (trimmed.isEmpty) {
      return 'project';
    }
    return trimmed.length > 32 ? trimmed.substring(0, 32) : trimmed;
  }
}
