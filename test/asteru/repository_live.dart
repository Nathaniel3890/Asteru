// Run separately when updating provider adapters. Network outages must not
// change the deterministic offline suite or block unrelated builds.
import 'package:dartotsu/Screen/Extension/Data/RepositoryCatalog.dart';
import 'package:dartotsu/Screen/Extension/Data/RepositoryDirectory.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live repository pages can be read without the fallback assets', () async {
    final directory = RepositoryDirectory(
      read: (_) => null,
      write: (_, _) {},
    );
    await directory.refresh(force: true);
    final rows = directory.listings;
    final providers = DirectorySource.values.map((s) => s.label).toSet();
    for (final provider in providers) {
      final count = rows.where((r) => r.fromDirectory(provider)).length;
      debugPrint('Live directory $provider · $count listings');
    }
    for (final kind in repositoryKinds) {
      final count = rows.where((r) => r.type == kind).length;
      debugPrint('Live directory ${kind.name} · $count unique listings');
      expect(count, greaterThan(0));
    }
    expect(directory.failed, isEmpty);
    for (final provider in providers) {
      expect(rows.any((r) => r.fromDirectory(provider)), isTrue);
    }
  });
}
