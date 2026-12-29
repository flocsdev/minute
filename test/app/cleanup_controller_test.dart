/// What an on-demand clean-up tells the screen that asked for it.
///
/// A re-clean has no lifecycle state of its own, and its early failures came
/// back as a `Result` nothing read — so tapping *Clean up* could change
/// nothing visible at all (`docs/design/02-minute-detail-status.md` §1.3).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';

void main() {
  ProviderContainer containerWithoutModel() {
    final container = ProviderContainer(
      overrides: [cleanupServiceProvider.overrideWith((ref) async => null)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('is running from the tap until it returns', () async {
    final container = containerWithoutModel();
    final controller = container.read(cleanupControllerProvider.notifier);

    final run = controller.reclean(1);
    expect(container.read(cleanupRunningProvider(1)), isTrue);

    await run;
    expect(container.read(cleanupRunningProvider(1)), isFalse);
  });

  test('an early failure lands where the screen can show it', () async {
    final container = containerWithoutModel();

    final result = await container
        .read(cleanupControllerProvider.notifier)
        .reclean(1);

    expect(result.failureOrNull?.kind, FailureKind.modelMissing);
    expect(
      container.read(cleanupStatusProvider(1))?.failure?.kind,
      FailureKind.modelMissing,
    );
  });

  test('a new run clears the last run\'s failure', () async {
    final container = containerWithoutModel();
    final controller = container.read(cleanupControllerProvider.notifier);
    controller.state = {
      1: const CleanupProgress(
        recordingId: 1,
        done: 2,
        total: 7,
        failure: AppFailure(FailureKind.engineFailed, 'Old.'),
      ),
    };

    final run = controller.reclean(1);
    expect(container.read(cleanupStatusProvider(1)), isNull);
    await run;
  });
}
