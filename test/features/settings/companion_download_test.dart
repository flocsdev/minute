/// A speaker model is not downloaded alone.
///
/// Cutting an utterance where the voice changes needs the segmentation model
/// too, and nothing used to fetch it: it sat on the Models screen waiting to
/// be found.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/settings/settings_controller.dart';

import 'settings_fixtures.dart';

class _Transfers implements ModelTransfers {
  _Transfers({this.failing});

  final ModelSpec? failing;
  final List<String> requested = [];

  @override
  Future<Result<void>> download(ModelSpec spec) async {
    requested.add(spec.id);
    return spec.id == failing?.id
        ? const Err(
            AppFailure(FailureKind.networkUnavailable, 'No connection.'),
          )
        : const Ok(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// The real download path over a fixed state, so no database is read.
class _Controller extends SettingsController {
  @override
  Future<SettingsState> build() async => settingsState(statuses: const []);
}

void main() {
  Future<_Transfers> downloading(ModelSpec spec, {ModelSpec? failing}) async {
    final transfers = _Transfers(failing: failing);
    final container = ProviderContainer(
      overrides: [
        modelTransfersProvider.overrideWithValue(transfers),
        settingsControllerProvider.overrideWith(_Controller.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(settingsControllerProvider.notifier).download(spec);
    return transfers;
  }

  test('a speaker model brings the segmentation model', () async {
    for (final spec in [camPlusPlusZhEn, titaNetSmall]) {
      expect((await downloading(spec)).requested, [
        spec.id,
        pyannoteSegmentation.id,
      ]);
    }
  });

  test('the segmentation model, and any other, comes alone', () async {
    for (final spec in [pyannoteSegmentation, moonshineTinyEnInt8]) {
      expect((await downloading(spec)).requested, [spec.id]);
    }
  });

  test('the companion failing does not fail the speaker model', () async {
    final transfers = await downloading(
      camPlusPlusZhEn,
      failing: pyannoteSegmentation,
    );
    expect(transfers.requested, hasLength(2));
  });
}
