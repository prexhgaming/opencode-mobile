import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/core/utils/formatters.dart';

void main() {
  test('bytes picks a readable unit', () {
    expect(Formatters.bytes(0), '0 B');
    expect(Formatters.bytes(812), '812 B');
    expect(Formatters.bytes(1024), '1 KB');
    expect(Formatters.bytes(1536), '1.5 KB');
    expect(Formatters.bytes(5 * 1024 * 1024 + 512 * 1024), '5.5 MB');
    expect(Formatters.bytes(-5), '0 B');
  });

  test('counts are pluralised', () {
    expect(Formatters.fileCount(1), '1 file');
    expect(Formatters.fileCount(0), '0 files');
    expect(Formatters.fileCount(3), '3 files');
    expect(Formatters.branchCount(2), '2 branches');
    expect(Formatters.projectCount(4), '4 projects');
  });

  test('relativeTime covers the recent window', () {
    final DateTime value = DateTime.utc(2024, 5, 12, 10);
    expect(
      Formatters.relativeTime(value, now: value.add(const Duration(seconds: 30))),
      'just now',
    );
    expect(
      Formatters.relativeTime(value, now: value.add(const Duration(minutes: 5))),
      '5 min ago',
    );
    expect(
      Formatters.relativeTime(value, now: value.add(const Duration(hours: 3))),
      '3 h ago',
    );
    expect(
      Formatters.relativeTime(value, now: value.add(const Duration(days: 2))),
      '2 d ago',
    );
  });

  test('older dates fall back to a full timestamp', () {
    final DateTime value = DateTime(2024, 5, 12, 10);
    expect(
      Formatters.relativeTime(value, now: value.add(const Duration(days: 10))),
      '2024-05-12',
    );
    expect(Formatters.dateTime(value), '2024-05-12 10:00');
    expect(Formatters.time(value), '10:00');
  });

  test('slugify produces safe folder names', () {
    expect(Formatters.slugify('My Cool App!'), 'my-cool-app');
    expect(Formatters.slugify('   '), 'project');
    expect(Formatters.slugify('Hello---World'), 'hello-world');
  });
}
